// AppModel+Ask.swift
// Layer: Features. "Answer permission prompts in Keel": the permission requests agents leave in Keel's `ask`
// folder, the "Waiting for you" block on Now, the notification with Allow / Deny, and the switch that adds the
// PermissionRequest hook to Claude Code and Codex. The rules are in `Sources/KeelCore/Ask/` (read its README).
//
// Launch   start -> startAsk (delete leftovers; `active` when the setting is on)
// Tick     apply -> askTick (queue: heartbeat, watcher, read) -> main: applyAsk (rows, notifications, stats)
//          and maintainAsk (hook entries follow the connected profiles and Codex folders)
// New file DispatchSource on the folder -> read at once -> applyAsk
// Answer   answerAsk (main: row and notification go at once) -> queue: `<id>.answer`, then the request file goes
// Switch   requestAnswerPrompts -> confirm card -> turnOnAsk / turnOffAsk
// Quit     shutdown -> shutdownAsk (heartbeat and folder deleted)
//
// Threading: `askRequests`, `askBusy` and everything in `AskRuntime` marked main are main thread. The folder is
// read and written on `askRuntime.queue`; settings files are edited on `actionQueue`. Keel never answers on its
// own: an answer is written only from `answerAsk`, which only a button or a notification action calls.
import Foundation
import KeelCore

extension AppModel {

    // MARK: - Launch, tick, quit

    /// Called from `start()`: whatever an earlier run left in the folder is deleted before the first tick (those
    /// requests belong to agents Keel was not watching). Without the setting the folder is removed.
    func startAsk() {
        let rt = askRuntime
        rt.installed = Set(UserDefaults.standard.stringArray(forKey: AskRuntime.installedKey) ?? [])
        rt.codexRequestSeen = UserDefaults.standard.bool(forKey: AskRuntime.codexRequestSeenKey)
        rt.deliver = { [weak self] requests, now in
            DispatchQueue.main.async { self?.applyAsk(requests, now: now) }
        }
        let wanted = config.answerPromptsInKeel
        rt.queue.async {
            rt.folder.removeAll()
            if wanted { rt.active = true } else { rt.folder.removeEverything() }
        }
        // The setting is off but Keel's entry is still remembered in some file: taking it out failed earlier (a
        // read-only file, another copy of Keel holding the edit lock, Keel quit in the middle). Tried again once per
        // launch, so turning it off really leaves the files without it. A file without the entry is only read.
        if !wanted && !rt.installed.isEmpty { removeAskHooks() }
    }

    /// Called from `shutdown()`: no heartbeat, no request, no answer survives Keel (the hook then does nothing).
    func shutdownAsk() {
        let rt = askRuntime
        rt.queue.sync {
            rt.deliver = nil
            rt.stop()
            rt.folder.removeEverything()
        }
    }

    /// Called from `apply` on every tick. Cheap while the setting is off.
    func askTick(profiles: [ClaudeProfile]) {
        guard config.answerPromptsInKeel else { return }
        let rt = askRuntime
        let now = Date()
        rt.queue.async { rt.beat(now: now) }
        maintainAsk(profiles: profiles)
    }

    // MARK: - Requests (main thread)

    /// The folder was read: publish the live requests, tell about the new ones, notice the ones that ended
    /// without Keel (answered in the terminal, or the agent stopped).
    func applyAsk(_ requests: [AskRequest], now: Date) {
        dispatchPrecondition(condition: .onQueue(.main))
        let rt = askRuntime
        guard config.answerPromptsInKeel else { return }
        // An id Keel answered stays hidden until its file is gone.
        rt.answered.formIntersection(requests.map { $0.id })
        let alive = AskRules.live(requests, now: now, pidAlive: AppModel.isProcessAlive)
        let open = alive.filter { !rt.answered.contains($0.id) }
        // Answered in the terminal or the editor already: hidden like an id Keel answered (until its file is gone).
        for item in AskRules.pending(open, sessions: sessions) where AskRules.answeredElsewhere(item, sessions: sessions) {
            rt.answered.insert(item.id)
        }
        let pending = AskRules.pending(open.filter { !rt.answered.contains($0.id) }, sessions: sessions)
        // A request from Codex means Codex runs Keel's hook: the person trusted it, so the /hooks hint can go.
        if !rt.codexRequestSeen, requests.contains(where: { $0.agent == .codex }) {
            rt.codexRequestSeen = true
            UserDefaults.standard.set(true, forKey: AskRuntime.codexRequestSeenKey)
        }

        var current: [String: AskPending] = [:]
        for item in pending { current[item.id] = item }

        for item in pending where rt.known[item.id] == nil {
            let notice = AskRules.notice(for: item)
            platform.notifyAsk(id: notice.id, title: notice.title, body: notice.body, canAllow: notice.canAllow)
            if let agent = AnalyticsAgent(rawValue: item.request.agent.rawValue) {
                track(.askShown(tool: agent, kind: AnalyticsRules.askKind(item.request.summary.kind)))
            }
        }
        for (id, old) in rt.known where current[id] == nil {
            // It ended without an answer from Keel: the banner goes, and the stats say how it most likely ended.
            platform.removeNotification(id: AskRules.notificationId(for: id))
            let outcome = AskRules.vanishedOutcome(old.request, now: now)
            track(.askAnswered(answer: outcome, place: .panel, seconds: now.timeIntervalSince(old.request.time)))
            // It ran out unanswered: the agent now asks in its terminal, so the session's own "needs you" banner,
            // held back while Keel was asking, may go out (sendNotifications).
            if outcome == .timeout, let pid = old.sessionPid { rt.released.insert(pid) }
        }
        rt.known = current
        if askRequests != pending { askRequests = pending }
    }

    /// The pending request of a session (by its pid), for the pointer on its row.
    func askPending(forSessionPid pid: Int32) -> AskPending? {
        askRequests.first { $0.sessionPid == pid }
    }

    // MARK: - Answering

    /// Allow, Deny or "terminal" for one request, from the panel (`place == .panel`) or a notification action.
    /// The row and the banner go at once; the answer file is written on the ask queue.
    func answerAsk(id: String, answer: AskAnswer, place: AnalyticsAnswerPlace) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard AskRules.isValidId(id) else { return }
        let rt = askRuntime
        let pending = rt.known[id]
        // Allow is only ever given for a request Keel is showing, never for one it cannot show whole (cut, more lines
        // than the panel shows, hidden characters, or only part of it: a file edit, a web fetch, a tool's input; those
        // are answered in the terminal), and from a banner only when the whole command is in the banner (a long one
        // is reviewed in the panel). A refused Allow writes nothing: the request stays, and the person is told why.
        if answer == .allow {
            guard let shown = pending else { return }
            guard AskRules.mayAllow(summary: shown.request.summary, fromNotification: place == .notification) else {
                if place == .panel {
                    showToast(AskRules.caption(for: shown.request.summary) ?? AskText.reviewHint)
                }
                return
            }
        }
        rt.answered.insert(id)
        rt.known[id] = nil
        askRequests.removeAll { $0.id == id }
        platform.removeNotification(id: AskRules.notificationId(for: id))
        if let shown = pending {
            track(.askAnswered(answer: AskRules.analyticsAnswer(answer), place: place,
                               seconds: Date().timeIntervalSince(shown.request.time)))
        }
        rt.queue.async { [weak self] in
            let exists = rt.folder.currentNames().contains(id + ".json")
            let written = exists && rt.folder.writeAnswer(answer, forId: id)
            if exists { rt.folder.removeRequest(id: id) }
            guard exists, !written else { return }
            DispatchQueue.main.async {
                self?.showToast("Could not pass your answer on. The agent will ask in its terminal.", isError: true)
            }
        }
    }

    /// "Answer in Cursor" / "Answer in iTerm2" ("Answer in terminal" when no session matched; the words come from
    /// KeelCore `JumpText.answerLabel`): the agent asks as usual, and Keel brings forward where it runs, when there is
    /// somewhere to jump to.
    func answerAskInTerminal(id: String) {
        let pid = askRuntime.known[id]?.sessionPid
        answerAsk(id: id, answer: .terminal, place: .panel)
        if let pid = pid { jumpToSession(pid: pid) }
    }

    // MARK: - The switch

    /// Settings > Alerts and prompts. Turning it on asks first (the confirm card lists every file); turning it off
    /// takes Keel's entry out again at once.
    func requestAnswerPrompts(on: Bool) {
        guard !askBusy else { return }
        if on == config.answerPromptsInKeel { return }
        if !on {
            turnOffAsk()
            return
        }
        guard askHasTarget else {
            showToast(AskText.needsConnectToast)
            return
        }
        var details = AskText.cardLines
        details.append("Installs the check script: \(accountDisplayPath(paths.askScript))")
        for profile in profiles where profile.isConnected {
            details.append("Claude Code, \(profile.label): adds one hook to \(accountDisplayPath(profile.dir))/settings.json. Your other hooks stay.")
        }
        let codex = askCodexFolders()
        for folder in codex {
            details.append("Codex: adds one hook to \(accountDisplayPath(folder))/hooks.json (the file is created if it is missing).")
        }
        details.append("Backups are kept next to each file as .keel-backup, or in Keel's folder (without secret values) when the file is reached through a link. Only Keel's entry changes; the rest of each file stays as you wrote it.")
        if !codex.isEmpty { details.append(AskText.codexTrustCardLine) }
        details.append("To skip the check for one run, start the agent with KEEL_ASK_OFF=1.")
        requestConfirm(ConfirmRequest(
            title: AskText.cardTitle,
            message: AskText.cardMessage,
            details: ConfirmCard.folded(details),
            confirmLabel: "Turn on",
            onConfirm: { [weak self] in self?.turnOnAsk() }))
    }

    /// At least one agent the hook can go into: a Connected Claude Code profile or an existing Codex folder.
    var askHasTarget: Bool {
        profiles.contains { $0.isConnected } || !askCodexFolders().isEmpty
    }

    /// True once Keel has put its entry into a Codex folder.
    var askCodexInstalled: Bool {
        askRuntime.installed.contains { $0.hasPrefix("codex:") }
    }

    /// True while the Codex /hooks hint (`AskText.codexTrustHint`) is worth showing: Keel's entry is in a Codex folder
    /// and no request from Codex has reached Keel since it was added there (Keel cannot see Codex's trust itself; a
    /// request that arrives proves it). Settings shows the hint only while this is true.
    var showsCodexTrustHint: Bool {
        askCodexInstalled && !askRuntime.codexRequestSeen
    }

    private func askCodexFolders() -> [String] {
        codexGuardFolders().filter { folderExists($0) }
    }

    private func turnOnAsk() {
        settingsError = nil
        updateConfig { $0.answerPromptsInKeel = true }
        trackFeature(.answerPrompts, on: true, source: .settings)
        let rt = askRuntime
        rt.queue.async {
            rt.active = true
            rt.beat(now: Date())
        }
        reconcileAsk(profiles: profiles)
        refreshSoon()
    }

    private func turnOffAsk() {
        settingsError = nil
        updateConfig { $0.answerPromptsInKeel = false }
        trackFeature(.answerPrompts, on: false, source: .settings)
        let rt = askRuntime
        for id in rt.known.keys { platform.removeNotification(id: AskRules.notificationId(for: id)) }
        rt.known = [:]
        rt.answered = []
        // heldNeeds stays: a "needs you" held for a prompt that still waits goes out on the next tick
        // (sendNotifications treats it as released while the setting is off).
        rt.released = []
        askRequests = []
        rt.queue.async {
            rt.stop()
            rt.folder.removeEverything()
        }
        removeAskHooks()
        refreshSoon()
    }

    // MARK: - The hook entries in the files

    /// Keeps the entries in step with the accounts while the setting is on: called from the tick, it works only
    /// when the Connected Claude Code profiles or the Codex folders changed (also on the first tick of a launch).
    private func maintainAsk(profiles: [ClaudeProfile]) {
        guard !askBusy else { return }
        if askDesiredKey(profiles: profiles) != askRuntime.reconcileKey { reconcileAsk(profiles: profiles) }
    }

    private func askDesiredKey(profiles: [ClaudeProfile]) -> String {
        let claude = profiles.filter { $0.isConnected }.map { "c:" + $0.dir }.sorted()
        let codex = askCodexFolders().map { "x:" + $0 }.sorted()
        return (claude + codex).joined(separator: "|")
    }

    /// Installs the script and adds the entry to every Connected profile and existing Codex folder (nothing is
    /// written to a file that has it), and takes it from the folders Keel added it to earlier that are not on the
    /// list any more. Runs on `actionQueue`; problems are shown in Settings.
    private func reconcileAsk(profiles: [ClaudeProfile]) {
        let rt = askRuntime
        let connected = profiles.filter { $0.isConnected }
        let folders = askCodexFolders()
        let wanted = Set(connected.map { "claude:" + $0.dir } + folders.map { "codex:" + $0 })
        let before = rt.installed
        let appPaths = paths
        rt.reconcileKey = askDesiredKey(profiles: profiles)
        askBusy = true
        actionQueue.async { [weak self] in
            guard let self = self else { return }
            var problems: [String] = []
            var installed = Set<String>()
            var scriptOk = true
            do { try AskFolder.installScript(paths: appPaths) } catch {
                scriptOk = false
                problems.append("The check script: \(error.localizedDescription)")
            }
            if scriptOk {
                for profile in connected {
                    let id = "claude:" + profile.dir
                    do {
                        try self.claude.addAsk(profileDir: profile.dir)
                        installed.insert(id)
                    } catch {
                        problems.append("Claude Code, \(profile.label): \(error.localizedDescription)")
                        if before.contains(id) { installed.insert(id) }
                    }
                }
                for folder in folders {
                    let id = "codex:" + folder
                    do {
                        try self.codexHooks.addAsk(codexHome: folder)
                        installed.insert(id)
                    } catch {
                        problems.append("Codex, \(self.accountDisplayPath(folder)): \(error.localizedDescription)")
                        if before.contains(id) { installed.insert(id) }
                    }
                }
            } else {
                installed = before
            }
            for id in before.subtracting(wanted) {
                if let failure = self.removeAskHook(id: id) {
                    problems.append(failure)
                    installed.insert(id)
                }
            }
            DispatchQueue.main.async { self.finishAskEdit(installed: installed, problems: problems) }
        }
    }

    /// Takes Keel's entry out of everything it was added to (the remembered folders, every profile, every
    /// Codex folder it knows). A file without the entry is left alone.
    private func removeAskHooks() {
        let rt = askRuntime
        var ids = rt.installed
        for profile in profiles { ids.insert("claude:" + profile.dir) }
        for folder in codexGuardFolders() { ids.insert("codex:" + folder) }
        askBusy = true
        actionQueue.async { [weak self] in
            guard let self = self else { return }
            var problems: [String] = []
            var left = Set<String>()
            for id in ids {
                if let failure = self.removeAskHook(id: id) {
                    problems.append(failure)
                    left.insert(id)
                }
            }
            DispatchQueue.main.async {
                rt.reconcileKey = "?"
                self.finishAskEdit(installed: left, problems: problems)
            }
        }
    }

    /// Main thread, after a reconcile or a removal on `actionQueue`: remembers where the entry now is (saved, so a
    /// folder that stops being Keel's can still be cleaned after a relaunch) and shows any problem in Settings.
    private func finishAskEdit(installed: Set<String>, problems: [String]) {
        askBusy = false
        // A Codex folder that has Keel's entry for the first time: Codex asks the person to trust it there, so the
        // /hooks hint comes back until a request from Codex shows it was done.
        let newCodex = installed.contains { $0.hasPrefix("codex:") && !askRuntime.installed.contains($0) }
        if newCodex && askRuntime.codexRequestSeen {
            askRuntime.codexRequestSeen = false
            UserDefaults.standard.set(false, forKey: AskRuntime.codexRequestSeenKey)
        }
        askRuntime.installed = installed
        UserDefaults.standard.set(Array(installed).sorted(), forKey: AskRuntime.installedKey)
        if !problems.isEmpty { settingsError = problems.joined(separator: "\n") }
    }

    /// One folder by its id ("claude:<dir>" or "codex:<dir>"). Returns a problem text, or nil when it worked.
    /// Call on `actionQueue`.
    private func removeAskHook(id: String) -> String? {
        let folder = String(id.drop(while: { $0 != ":" }).dropFirst())
        do {
            if id.hasPrefix("claude:") {
                try claude.removeAsk(profileDir: folder)
            } else if id.hasPrefix("codex:") {
                try codexHooks.removeAsk(codexHome: folder)
            }
            return nil
        } catch {
            return "\(id.hasPrefix("claude:") ? "Claude Code" : "Codex"), \(accountDisplayPath(folder)): \(error.localizedDescription)"
        }
    }
}
