// AppModel+Stop.swift
// Layer: Features. Stopping processes: SIGTERM first, then a separate Force quit. Call these only AFTER the confirm card.
//   1. SIGTERM only (the stopper re-verifies pid + start time + owner + name first).
//   2. After 3 seconds, look at who is still alive (same identity).
//   3. Toast "Stopped 5 · freed 1.2 GB"; survivors get a persistent card with "Force quit N",
//      which re-verifies again and sends SIGKILL.
// Never offered for zombies, protected processes, Keel itself or pid <= 1 (see StopPlan).
// Quitting an app is different: Quit only ASKS (like Cmd-Q). Five seconds later Keel looks whether the
// app is gone; if not, a card offers "Force quit <app>" (with a confirm step) and "Leave it".
import Foundation
import KeelCore

extension AppModel {

    /// SIGTERM now, then the 3-second check.
    func stopTargets(_ targets: [StopTarget], scope: AnalyticsStopScope = .process) {
        let ownPid = ProcessInfo.processInfo.processIdentifier
        let stoppable = StopPlan.stoppable(targets, ownPid: ownPid)
        guard !stoppable.isEmpty, !isStoppingProcesses else { return }
        isStoppingProcesses = true
        // The card of an app that did not quit is its own question: a process stop does not close it.
        if survivorCard?.quitApp == nil { survivorCard = nil }
        let skipped = targets.count - stoppable.count

        actionQueue.async { [weak self] in
            guard let self = self else { return }
            let sent = self.processStopper.terminate(stoppable)
            let notSent = stoppable.count - sent.count
            // Wait without blocking the queue: check again in 3 seconds.
            self.actionQueue.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self = self else { return }
                let alive = self.processStopper.survivors(of: sent)
                let aliveIds = Set(alive.map { $0.pid })
                let gone = sent.filter { !aliveIds.contains($0.pid) }
                let freed = gone.reduce(UInt64(0)) { $0 + $1.footprint }
                DispatchQueue.main.async {
                    self.finishStop(goneCount: gone.count, freed: freed, survivors: alive,
                                    skipped: skipped + notSent, scope: scope)
                }
            }
        }
    }

    private func finishStop(goneCount: Int, freed: UInt64, survivors: [StopTarget], skipped: Int,
                            scope: AnalyticsStopScope) {
        isStoppingProcesses = false
        track(.processesStopped(scope: scope, count: goneCount, force: false))
        var text = StopPlan.resultText(stopped: goneCount, freedText: Fmt.bytes(freed))
        if skipped > 0 { text += " · \(skipped) skipped (changed or protected)" }
        showToast(text)
        if !survivors.isEmpty {
            survivorCard = SurvivorCard(
                title: StopPlan.survivorTitle(count: survivors.count),
                lines: survivors.map { $0.name },
                buttonLabel: "Force quit \(survivors.count)",
                targets: survivors,
                analyticsScope: scope)
        }
        refreshSoon()
    }

    /// "Force quit N": SIGKILL for the processes that ignored SIGTERM (re-verified first).
    func forceQuitSurvivors() {
        guard let card = survivorCard else { return }
        // An app that did not quit: the card stays until the confirm step is answered.
        if let quit = card.quitApp {
            confirmForceQuitApp(quit)
            return
        }
        guard !isStoppingProcesses else { return }
        survivorCard = nil
        isStoppingProcesses = true
        actionQueue.async { [weak self] in
            guard let self = self else { return }
            let sent = self.processStopper.forceKill(card.targets)
            self.actionQueue.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self = self else { return }
                let aliveIds = Set(self.processStopper.survivors(of: sent).map { $0.pid })
                let gone = sent.filter { !aliveIds.contains($0.pid) }
                let freed = gone.reduce(UInt64(0)) { $0 + $1.footprint }
                DispatchQueue.main.async {
                    self.isStoppingProcesses = false
                    self.track(.processesStopped(scope: card.analyticsScope, count: gone.count, force: true))
                    var text = "Force quit \(gone.count) · freed \(Fmt.bytes(freed))"
                    if !aliveIds.isEmpty { text += " · \(aliveIds.count) could not be stopped" }
                    self.showToast(text)
                    self.refreshSoon()
                }
            }
        }
    }

    func dismissSurvivors() {
        survivorCard = nil
    }

    // MARK: - Quit an app

    /// How long Keel waits after asking before it looks whether the app quit.
    static let quitCheckSeconds: TimeInterval = 5

    /// Asks the app to quit (like Cmd-Q; it may ask to save first), then checks after 5 seconds.
    /// Call this only AFTER the confirm card. The App layer finds the app by the pid of its main process
    /// (picked on the Memory tab using the bundle identifier). Each request gets a token, so the check
    /// of an older request never replaces the card of a newer one.
    func quitApplication(_ request: AppQuitRequest) {
        track(.appQuitClicked)
        let name = request.name
        quitCheckId += 1
        let token = quitCheckId
        switch platform.askToQuit(request.target) {
        case .notFound:
            showToast("Couldn't find \(name)'s main app to quit.", isError: true)
            return
        case .refused:
            showToast("\(name) did not take the request to quit.", isError: true)
            finishQuit(request, token: token)
        case .sent:
            showToast("Asked \(name) to quit. Checking in a few seconds.")
            DispatchQueue.main.asyncAfter(deadline: .now() + AppModel.quitCheckSeconds) { [weak self] in
                self?.finishQuit(request, token: token)
            }
        }
        refreshSoon()
    }

    /// Is the app's main process still there (the same process by pid, start time and name)? Without an
    /// identity to check, whether macOS still lists the pid.
    private func appStillRunning(_ request: AppQuitRequest) -> Bool {
        if let main = request.main { return !processStopper.survivors(of: [main]).isEmpty }
        return platform.isRunning(request.target)
    }

    /// What quitting freed: the listed processes of the app that are gone now.
    private func freedText(_ request: AppQuitRequest) -> String {
        guard !request.members.isEmpty else { return Fmt.bytes(request.bytes) }
        let alive = Set(processStopper.survivors(of: request.members).map { $0.pid })
        let freed = request.members.filter { !alive.contains($0.pid) }.reduce(UInt64(0)) { $0 + $1.footprint }
        return Fmt.bytes(freed)
    }

    private func finishQuit(_ request: AppQuitRequest, token: Int) {
        let name = request.name
        if !appStillRunning(request) {
            showToast("\(name) quit \u{00B7} freed \(freedText(request))")
            refreshSoon()
            return
        }
        // A newer Quit was asked meanwhile, a stop is running, or another app's card is up: don't replace it.
        if token != quitCheckId || isStoppingProcesses
            || (survivorCard != nil && survivorCard?.quitApp?.target != request.target) {
            showToast("\(name) is still running.")
            refreshSoon()
            return
        }
        var lines: [String] = []
        if let main = request.main { lines.append(main.displayName) }
        survivorCard = SurvivorCard(
            title: "\(name) is still running. It may keep running in the menu bar, or be waiting for you to save something.",
            lines: lines,
            buttonLabel: "Force quit \(name) \u{00B7} \(Fmt.bytes(request.bytes))",
            targets: [],
            dismissLabel: "Leave it",
            quitApp: request)
        refreshSoon()
    }

    /// Called on every tick: a "still running" card for an app that has quit since is replaced by a toast.
    func dropQuitCardIfGone() {
        guard let quit = survivorCard?.quitApp, !appStillRunning(quit) else { return }
        survivorCard = nil
        showToast("\(quit.name) quit")
    }

    /// "Force quit <app>": the confirm step. Force quit ends the app at once; unsaved work is lost.
    private func confirmForceQuitApp(_ request: AppQuitRequest) {
        let name = request.name
        var details = ["\(name) \u{00B7} \(Fmt.bytes(request.bytes))"]
        if let main = request.main { details.append("Main process \(main.displayName) \u{00B7} PID \(main.pid)") }
        var message = "\(name) closes right away, without asking. Anything it has not saved is lost."
        if request.isTerminal { message += " " + QuitRules.terminalWarning }
        message += " Keel checks it is still the same app first."
        details.append(contentsOf: request.sessionLines)
        requestConfirm(ConfirmRequest(
            title: "Force quit \(name)?",
            message: message,
            details: details,
            confirmLabel: "Force quit \(name) \u{00B7} \(Fmt.bytes(request.bytes))",
            onConfirm: { [weak self] in self?.forceQuitApp(request) },
            isDestructive: true))
    }

    /// Re-checks that the main process is the one Keel offered, then force terminates the app.
    private func forceQuitApp(_ request: AppQuitRequest) {
        let name = request.name
        if survivorCard?.quitApp?.target == request.target { survivorCard = nil }
        guard let main = request.main else {
            showToast("Keel can't confirm it is the same app. Nothing was force quit.", isError: true)
            return
        }
        if processStopper.survivors(of: [main]).isEmpty {
            // Not the same process any more: it quit, or something else runs under that pid.
            if platform.isRunning(request.target) {
                showToast("\(name) changed since you looked. Nothing was force quit.")
            } else {
                showToast("\(name) already quit.")
            }
            refreshSoon()
            return
        }
        switch platform.forceQuit(request.target) {
        case .notFound:
            showToast("Couldn't find \(name)'s main app to force quit.", isError: true)
            refreshSoon()
            return
        case .refused:
            showToast("\(name) could not be force quit.", isError: true)
            refreshSoon()
            return
        case .sent:
            break
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self = self else { return }
            if self.appStillRunning(request) {
                self.showToast("\(name) is still running after Force quit.", isError: true)
            } else {
                self.showToast("\(name) force quit \u{00B7} freed \(self.freedText(request))")
            }
            self.refreshSoon()
        }
    }
}
