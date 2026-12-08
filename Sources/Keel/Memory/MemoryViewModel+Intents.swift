// MemoryViewModel+Intents.swift
// Layer: Features. What the buttons on the Memory tab do: the stop icon on a process row, the
// icon at the end of a group header (stop all / quit app) and "Stop N processes" under "Left running by
// agents". Every stop or quit goes through AppModel.requestConfirm first; the action closures capture the
// long-lived AppModel, never this view model (the panel can close while a confirm card is pending).
// A confirm card is one plain question with the count and the memory in it ("Stop 3 processes using
// 1.2 GB?"), one sentence under it, and the process list under Details (open when there are 5 or fewer,
// see ConfirmRequest.listDetails). What Keel really sends (SIGTERM, the 3 second check) is the last Details line.
import Foundation
import KeelCore

extension MemoryViewModel {

    // MARK: - Expand

    /// "What's using memory": open or closed (kept in PanelUIState, so it stays as left when the panel reopens).
    var explorerOpen: Bool { app.panelUI.memoryExplorerExpanded }

    func toggleExplorer() {
        objectWillChange.send()
        app.panelUI.memoryExplorerExpanded.toggle()
    }

    func toggleExpanded(_ id: String) {
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
    }

    func showTerminal(pid: Int32) {
        app.jumpToSession(pid: pid)
    }

    /// The Jump icon on an agent group header ("agent:<pid>"): bring that session's terminal or editor
    /// to the front. Anything that is not an agent group is ignored.
    func jump(toGroup groupId: String) {
        guard groupId.hasPrefix("agent:"), let pid = Int32(groupId.dropFirst("agent:".count)) else { return }
        app.jumpToSession(pid: pid)
    }

    // MARK: - Stop one process (the stop icon on a row)

    func requestStopProcess(pid: Int32) {
        // A chat an editor left behind (its row under "Left running by agents"): the whole chat, with its own card.
        if let chat = leftBehindChat(pid: pid) {
            requestStopLeftBehind(host: chat.host, key: chat.key)
            return
        }
        for agent in report.agents {
            if let m = agent.members.first(where: { $0.pid == pid && $0.isSelectable }) {
                present(targets: [StopTarget(m, detail: m.tag.label)], notes: sessionNotes(agent, [m]))
                return
            }
        }
        for usage in report.aiApps + report.otherApps {
            // A process inside one of the Codex service's command trees (the list of the group itself
            // holds only the 50 biggest).
            for tree in usage.trees {
                if let m = tree.members.first(where: { $0.pid == pid && $0.isSelectable }) {
                    let word = Fmt.plural(tree.kindWord, count: 1)
                    present(targets: [StopTarget(m, detail: m.kindWord ?? m.tag.label)],
                            notes: ["This is part of \(CommandTreeRules.article(for: tree.kindWord)) \(word) the Codex helper started. If a Codex turn is using it, stopping it ends that command or tool."])
                    return
                }
            }
            if let m = usage.members.first(where: { $0.pid == pid && $0.isSelectable }) {
                var notes: [String] = []
                if usage.name == ReportBuilder.codexServiceGroup {
                    // No app to quit here: the service is a background process, started again by Codex.
                    notes = ["This is part of the Codex helper. If a Codex turn is using it, stopping it ends that command or tool."]
                } else if canQuit(usage) {
                    notes = ["Stopping a helper can make \(usage.name) misbehave; quitting the app is safer."]
                } else {
                    notes = ["Stopping a helper can make \(usage.name) misbehave."]
                }
                present(targets: [StopTarget(m, detail: m.tag.label)], notes: notes)
                return
            }
        }
        if let l = report.leftovers.first(where: { $0.pid == pid && !$0.isZombie }) {
            present(targets: [StopTarget(l)], notes: [])
        }
    }

    // MARK: - The icon at the end of a group header

    func requestGroupAction(groupId: String) {
        if groupId.hasPrefix("agent:") {
            guard let agent = report.agents.first(where: { "agent:\($0.pid)" == groupId }) else { return }
            let members = agent.members.filter { $0.isSelectable }
            // Every selectable process of the tree: the 50 listed ones plus the ones beyond the cap.
            present(targets: members.map { StopTarget($0, detail: $0.tag.label) } + agent.hiddenTargets,
                    notes: sessionNotes(agent, members), scope: .session)
        } else if groupId.hasPrefix("app:") {
            let name = String(groupId.dropFirst(4))
            guard let usage = (report.aiApps + report.otherApps).first(where: { $0.name == name }) else { return }
            // The Codex background service is shared by every Codex session: no "stop all" while it is in use.
            if name == ReportBuilder.codexServiceGroup && codexServiceInUse { return }
            if canQuit(usage) {
                requestQuit(groupId: groupId)
            } else {
                let members = usage.members.filter { $0.isSelectable }
                present(targets: members.map { StopTarget($0, detail: $0.tag.label) } + usage.hiddenTargets, notes: [])
            }
        } else if groupId.hasPrefix("editor:") {
            // Every chat one editor left behind (MemoryViewModel+LeftBehind.swift).
            requestStopLeftBehind(host: String(groupId.dropFirst("editor:".count)))
        } else if groupId.hasPrefix("origin:") {
            let origin = String(groupId.dropFirst(7))
            // Same set as the header icon offers: not zombies.
            let list = report.leftovers.filter { $0.origin == origin && !$0.isZombie && $0.isIdle }
            guard !list.isEmpty else { return }
            present(targets: list.map { StopTarget($0) }, notes: [], scope: .origin)
        }
    }

    /// Extra warning when the agent process itself is among the targets.
    private func sessionNotes(_ agent: AgentSession, _ members: [ProcMember]) -> [String] {
        guard members.contains(where: { $0.isSessionRoot }) else { return [] }
        var line = "This ends the \(agent.kind.label) session in \(agent.folderName)."
        var notes: [String] = []
        switch agent.kind {
        case .claudeCode: line += " You can resume it later with claude --continue."
        case .codex: line += " You can resume it later with codex resume."
        default: break
        }
        notes.append(line)
        // Codex keeps a turn that is already running in its background service when the terminal
        // session goes away; the service ends it only when the turn is done (or is stopped itself).
        if agent.kind == .codex && !report.codexServices.isEmpty {
            notes.append("If it uses the Codex helper, a turn already running may finish there.")
        }
        return notes
    }

    /// "Stop 3 processes · 1.2 GB": every stale (idle and left running) non-zombie process.
    func requestCleanUpAll() {
        let list = report.staleLeftovers
        guard !list.isEmpty else { return }
        let bytes = list.reduce(UInt64(0)) { $0 + $1.footprint }
        let targets = list.map { StopTarget($0) }
        app.requestConfirm(ConfirmRequest(
            title: "Stop \(MemoryWords.processes(list.count)) using \(Fmt.bytes(bytes))?",
            message: "They are quiet and no longer needed.",
            details: ConfirmRequest.listDetails(targets.map { detail($0) }, extra: [MemoryWords.stopMechanics]),
            confirmLabel: "Stop \(MemoryWords.processes(list.count)) \u{00B7} \(Fmt.bytes(bytes))",
            onConfirm: { [app = self.app] in app.stopTargets(targets, scope: .allLeftovers) },
            isDestructive: true,
            shownEvent: .stopConfirmShown(scope: .allLeftovers, count: list.count),
            cancelEvent: .stopCancelled(scope: .allLeftovers)))
    }

    // MARK: - Quit an app

    /// The confirm card for Quit. Quit only ASKS the app (like Cmd-Q): five seconds after the confirm,
    /// Keel checks whether the app is gone and, if not, offers Force quit (see AppModel+Stop).
    /// The main process is the one macOS lists for the app's bundle identifier when that is one of the app's
    /// own executables, else the one the scan picked; the app is then found by that pid.
    func requestQuit(groupId: String) {
        let name = String(groupId.dropFirst(4))
        guard let usage = (report.aiApps + report.otherApps).first(where: { $0.name == name }),
              canQuit(usage), let bundle = usage.bundlePath else { return }
        let bundleId = app.platform.bundleIdentifier(atPath: bundle)
        // The main process: the one macOS lists for the app when it is one of the app's own executables, else
        // the one the scan picked. Its pid, start time and name are re-checked before Force quit.
        let registered = app.platform.runningAppPid(bundleId: bundleId, bundlePath: bundle)
        let main = usage.mainApps.first(where: { $0.pid == registered })
            ?? usage.mainApps.first(where: { $0.pid == usage.mainAppPid })
        guard let mainTarget = main else {
            app.showToast("Keel can't find \(name)'s main process. Quit it from its own menu or the Dock.", isError: true)
            return
        }

        var message = "Keel asks \(name) to quit the normal way, like pressing Cmd-Q. It may ask you to save first."
        var lines = ["\(Fmt.bytes(usage.bytes)) \u{00B7} \(name) \u{00B7} \(MemoryWords.processes(usage.processCount))"]
        var sessionLines: [String] = []
        let sessionHost = QuitRules.sessionHost(forApp: name, bundleId: bundleId)
        if let host = sessionHost {
            message += " " + QuitRules.terminalWarning
            for agent in report.agents where agent.host == host {
                sessionLines.append("Session ends: \(agent.kind.label) in \(agent.folderName)")
            }
        }
        lines.append(contentsOf: sessionLines)
        var everyProcess = usage.members.map { StopTarget($0, detail: "") } + usage.hiddenTargets
        // The main process may sit beyond the 50 listed members (hidden targets hold only stoppable ones):
        // add it, so "freed" counts the app itself.
        if !everyProcess.contains(where: { $0.pid == mainTarget.pid }) { everyProcess.append(mainTarget) }
        let request = AppQuitRequest(
            name: name, target: AppQuitTarget(bundlePath: bundle, bundleId: bundleId, mainPid: mainTarget.pid),
            main: mainTarget, bytes: usage.bytes, members: everyProcess,
            isTerminal: sessionHost != nil, sessionLines: sessionLines)
        app.requestConfirm(ConfirmRequest(
            title: "Quit \(name), using \(Fmt.bytes(usage.bytes))?",
            message: message,
            details: ConfirmRequest.listDetails(lines, extra: ["If it is still running after 5 seconds, Keel offers Force quit."]),
            confirmLabel: "Quit \(name)",
            onConfirm: { [app = self.app] in app.quitApplication(request) }))
    }

    // MARK: - Shared

    /// "412 MB · node · PID 4812 · Its agent has closed · quiet for 1h 36m": the amount leads.
    private func detail(_ t: StopTarget) -> String {
        "\(Fmt.bytes(t.footprint)) \u{00B7} \(t.displayName) \u{00B7} PID \(t.pid) \u{00B7} \(t.detail)"
    }

    func present(targets: [StopTarget], notes: [String], scope: AnalyticsStopScope = .process) {
        let ok = StopPlan.stoppable(targets, ownPid: ProcessInfo.processInfo.processIdentifier)
        guard !ok.isEmpty else { return }
        let bytes = ok.reduce(UInt64(0)) { $0 + $1.footprint }
        // One plain question with the count and the memory in it. The first note (what ending it means) is
        // the one sentence under it; the list, the other notes and what Keel really sends are under Details.
        let title = ok.count == 1
            ? "Stop \(ok[0].displayName), using \(Fmt.bytes(bytes))?"
            : "Stop \(MemoryWords.processes(ok.count)) using \(Fmt.bytes(bytes))?"
        let message = notes.first ?? "Keel checks each one is still the same process before asking it to quit."
        app.requestConfirm(ConfirmRequest(
            title: title,
            message: message,
            details: ConfirmRequest.listDetails(ok.map { detail($0) }, extra: Array(notes.dropFirst()) + [MemoryWords.stopMechanics]),
            confirmLabel: "Stop \(MemoryWords.processes(ok.count)) \u{00B7} \(Fmt.bytes(bytes))",
            onConfirm: { [app = self.app] in app.stopTargets(ok, scope: scope) },
            isDestructive: true,
            shownEvent: .stopConfirmShown(scope: scope, count: ok.count),
            cancelEvent: .stopCancelled(scope: scope)))
    }
}
