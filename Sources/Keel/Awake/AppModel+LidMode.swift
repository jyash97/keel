// AppModel+LidMode.swift
// Layer: Features. Lid-closed mode for Agent Awake: keep a MacBook running with the lid closed while
// agents work. It needs root (`pmset disablesleep`), so it asks for the admin password through
// macOS, and a watchdog running as root always puts normal sleep back.
//
// The pieces, in the order a run goes:
//   1. Settings: the switch ("Keep running with the lid closed"), off by default. The first time it is
//      turned on, a confirm card explains the risk. The password prompt can only appear after that.
//   2. refreshLidMode (called at the end of every refreshAwake): when every condition holds (Agent Awake
//      on, an agent working, power or a battery above the floor, not hot) and nothing is running, Keel OFFERS
//      a run: the footer shows "Start lid-closed mode" and one Later notification goes out per burst of work.
//      Only that click (`startLidRunNow`) creates the request file and shows the macOS password prompt; it
//      never opens by itself and takes no keyboard focus from a terminal (UX review 5, N4).
//   3. The command (KeelCore LidModeCommand) writes a constant startup plist that restores sleep at the
//      next boot, then starts a detached root watchdog. The watchdog stops by itself when the deadline
//      passes, the request file is deleted, Keel is gone, the battery is at or below the floor, the Mac
//      records heat, or 8 hours have passed since it started. A normal end removes the plist.
//   4. Keel withdraws the request (deletes the file) when Agent Awake turns off or lets go, when the
//      setting is turned off, when the time limit, heat or a low battery say so, and when Keel quits.
//      The footer then reads "Restoring normal sleep…" until `pmset -g` reports SleepDisabled 0.
//   5. Leftover state: sleep switched off with no live watchdog (a crash, a reboot mid-run). Checked at
//      launch and every 60 s while the panel is open. `config.lidRunOpen` remembers that a run was
//      started and sleep has not been seen back on: with it the card is firm (a notification, no
//      "Not now"), without it the card is soft (sleep may have been turned off by someone else). The
//      card offers a one-time password prompt that runs only the constant restore command.
// All of this state is main-thread state. `pmset` reads run on `lidQueue` and come back to main.
import Foundation
import KeelCore

/// Bookkeeping that no view reads. Main thread only.
struct LidRuntime {
    /// When the current run ends (the deadline given to the watchdog).
    var deadline: Date? = nil
    /// True after a cancelled or failed prompt, a safety stop, or "Restore normal sleep now": no new
    /// password prompt until agents have been idle for 10 minutes, or the setting is toggled.
    var suppressed = false
    /// The sentence shown while suppressed.
    var note: String? = nil
    /// Bumped whenever a run starts or ends, so a late callback from an older run is ignored.
    var generation = 0
    var statusBusy = false
    var lastStatusRead = Date.distantPast
    var leftoverBusy = false
    var lastLeftoverCheck = Date.distantPast
    /// "Not now" on the soft warning card: hidden until Keel is launched again. The firm card ignores it.
    var leftoverDismissed = false
    /// Reads in a row that found the watchdog gone. Keel acts only on the second one.
    var livenessMisses = 0
    /// Cancelled password prompts in a row (for the sentence only: the prompt opens from a click, so a cancel
    /// holds nothing back).
    var cancelCount = 0
    /// No new prompt until the setting is turned off and on (a start that failed).
    var heldUntilToggle = false
    /// Every condition for a run holds and nothing runs: the footer offers "Start lid-closed mode".
    var offerReady = false
    /// The offer's notification went out for this burst of work (again only after agents were idle 10 minutes).
    var offerNotified = false
    /// Normal sleep is on, yet the startup file of an earlier run is still in /Library/LaunchDaemons (a crash and a
    /// restart). The soft card offers to remove it; "Not now" hides it until the next launch.
    var startupFileLeft = false
    var startupFileDismissed = false
    /// The last `pmset -g` read while active and when it arrived (the lid check reads it).
    var lastGuardStatus: SleepGuardStatus? = nil
    var lastGuardAt = Date.distantPast
}

extension AppModel {

    // MARK: - What the views read

    /// How long one Agent Awake window lasts: 4 hours, or the lid-closed hours when that is on and asks for more.
    /// While lid-closed mode is on the window starts over instead of switching Agent Awake off (refreshAwake), so
    /// the lid-closed "Longest run" is the only cap on a run.
    var awakeLimitHours: Int {
        if config.lidModeEnabled {
            return max(AwakeRules.defaultMaxHours, LidModeRules.clampHours(config.lidModeHours))
        }
        return AwakeRules.defaultMaxHours
    }

    /// Replaces the Agent Awake line while lid-closed mode is asking, active or restoring.
    var lidFooterLine: String? {
        switch lidMode.phase {
        case .active:
            return lidActiveLine
        case .asking:
            return LidModeRules.askingLine
        case .restoring:
            return LidModeRules.restoringLine
        case .off, .waiting:
            return nil
        }
    }

    /// "Keeping your Mac awake with the lid closed until 14:30 · stops at 20% battery" for an active run (the footer
    /// and Settings say the same).
    private var lidActiveLine: String {
        var until = "the time limit"
        if let end = lidMode.until { until = LidModeRules.clockText(end) }
        return LidModeRules.activeLine(untilText: until, floor: lidMode.floor)
    }

    /// True while lid-closed mode is on, Agent Awake is on and the only thing missing is an agent at work: the
    /// footer then shows the one short "armed" line.
    var lidArmed: Bool {
        config.lidModeEnabled && awakeEnabled && lidMode.phase == .waiting
            && lidMode.reason == LidModeRules.line(for: .noAgentWork)
    }

    /// The footer line that replaces the Agent Awake line while lid-closed mode is asking, active, restoring or
    /// armed (nil otherwise).
    var lidFooterLineOrArmed: String? {
        if let line = lidFooterLine { return line }
        return lidArmed ? LidModeRules.armedLine : nil
    }

    /// One extra footer line while the setting is on but lid-closed mode is waiting for something other than an
    /// agent: the reason (heat, battery, ...). Nil in the armed state, whose line says it all.
    var lidFooterExtra: String? {
        if lidMode.phase == .waiting && !lidArmed { return lidMode.reason }
        return nil
    }

    /// The state line in Settings.
    var lidSettingsLine: String {
        switch lidMode.phase {
        case .off:
            return "Off"
        case .waiting:
            return lidMode.reason ?? "Waiting"
        case .asking:
            return LidModeRules.askingLine
        case .active:
            return lidActiveLine
        case .restoring:
            return LidModeRules.restoringLine
        }
    }

    /// The firm card (an unfinished run) cannot be dismissed; the soft one can.
    var lidLeftoverShown: Bool { lidLeftover && (lidLeftoverFirm || !lidRuntime.leftoverDismissed) }

    /// The footer's button while a run could start ("Start lid-closed mode"), nil otherwise. Its click is the only
    /// way the password prompt opens. (PanelView passes it to AwakeFooter's `actionTitle`.)
    var lidOfferTitle: String? {
        lidRuntime.offerReady && config.lidModeEnabled && lidMode.phase == .waiting ? LidModeRules.offerButton : nil
    }

    /// The soft "startup file left" card (PanelView draws it like the leftover card: `LidModeRules.startupFileMessage`,
    /// `startupFileButton`, "Not now"). Never while sleep is off: the leftover card says more then.
    var lidStartupFileShown: Bool {
        lidRuntime.startupFileLeft && !lidRuntime.startupFileDismissed && !lidLeftover && lidMode.phase != .active
    }

    /// Intent: "Remove it". The same constant restore command as the leftover card (it also removes the file).
    func removeLidStartupFile() {
        guard lidRuntime.startupFileLeft else { return }
        restoreLeftoverSleep()
    }

    /// Intent: "Not now" on the startup file card.
    func dismissLidStartupFile() {
        lidRuntime.startupFileDismissed = true
        objectWillChange.send()
    }

    /// Intent: the footer's (or Settings') "Start lid-closed mode". Opens the macOS password prompt now, if every
    /// condition still holds.
    func startLidRunNow() {
        guard lidRuntime.offerReady, config.lidModeEnabled, lidMode.phase == .waiting else { return }
        lidRuntime.offerReady = false
        takeBackNotice(id: "lid-offer")
        startLidMode(now: Date())
    }

    // MARK: - Intents (Settings and the cards)

    /// The setting's switch. The first time it is turned on, a confirm card comes first.
    func setLidModeEnabled(_ on: Bool) {
        if !on {
            if config.lidModeEnabled { trackFeature(.lidMode, on: false, source: .settings) }
            updateConfig { $0.lidModeEnabled = false }
            resetLidHold()
            refreshAwake(now: Date())
            return
        }
        if config.lidModeWarned {
            turnLidModeOn()
            return
        }
        requestConfirm(ConfirmRequest(
            title: "Keep running with the lid closed?",
            message: LidModeRules.warningText(floor: config.awakeBatteryFloor, hours: config.lidModeHours),
            details: [],
            confirmLabel: "Turn on",
            onConfirm: { [weak self] in
                self?.updateConfig { $0.lidModeWarned = true }
                self?.turnLidModeOn()
            },
            isDestructive: false,
            shownEvent: .lidModeWarningShown))
    }

    private func turnLidModeOn() {
        if !config.lidModeEnabled { trackFeature(.lidMode, on: true, source: .settings) }
        updateConfig { $0.lidModeEnabled = true }
        // Lid-closed mode needs Agent Awake and keeps it on across launches, so switching it on arms Agent Awake too.
        armAwakeForLidMode()
        resetLidHold()
        refreshAwake(now: Date())
    }

    /// Toggling the setting clears every "no new prompt" state.
    private func resetLidHold() {
        lidRuntime.offerReady = false
        lidRuntime.offerNotified = false
        lidRuntime.suppressed = false
        lidRuntime.note = nil
        lidRuntime.cancelCount = 0
        lidRuntime.heldUntilToggle = false
    }

    /// The stepper: 1 through 8 hours.
    func setLidModeHours(_ hours: Int) {
        updateConfig { $0.lidModeHours = LidModeRules.clampHours(hours) }
        refreshAwake(now: Date())
    }

    /// Settings: "Restore normal sleep now". Withdraws the request; no admin password is needed.
    func restoreSleepNow() {
        guard lidMode.phase == .active else { return }
        track(.sleepRestoreClicked)
        stopLidMode(reason: nil)
        lidRuntime.suppressed = true
        lidRuntime.note = LidModeRules.restoredNote
    }

    /// The warning card's button: one password prompt, then only `pmset -a disablesleep 0`.
    func restoreLeftoverSleep() {
        if lidRestoreBusy { return }
        lidRestoreBusy = true
        track(.sleepRestoreClicked)
        platform.runAdminShell(LidModeCommand.restoreCommand, prompt: LidModeCommand.restorePrompt) { [weak self] result in
            guard let self = self else { return }
            self.lidRestoreBusy = false
            switch result {
            case .success:
                self.lidLeftover = false
                self.lidLeftoverFirm = false
                self.clearRunOpen()
                self.showToast("Normal sleep is back on.")
                self.runLeftoverCheck(now: Date())
            case .failure(let error):
                switch error {
                case .cancelled:
                    self.showToast("Normal sleep was not restored (password cancelled).", isError: true)
                case .busy:
                    self.showToast("A password prompt is already open.")
                case .failed:
                    self.showToast("Could not restore normal sleep. In Terminal, run: sudo pmset -a disablesleep 0", isError: true)
                }
            }
        }
    }

    /// "Not now" on the soft warning card (the firm card has no such button).
    func dismissLidLeftover() {
        if lidLeftoverFirm { return }
        lidRuntime.leftoverDismissed = true
        // The card is drawn from lidLeftoverShown, which reads this runtime flag: nudge SwiftUI.
        objectWillChange.send()
    }

    // MARK: - Launch and quit

    /// At launch: drop a request file left by a run that crashed (an old watchdog then ends within 20
    /// seconds), and look once for sleep that is turned off with nobody managing it.
    func startLidChecks() {
        lidRequest.remove()
        runLeftoverCheck(now: Date())
    }

    /// At quit: withdraw the request, so the root watchdog restores sleep within 20 seconds (it also
    /// notices by itself that Keel's process is gone).
    func lidShutdown() {
        lidRuntime.generation += 1
        lidRequest.remove()
        platform.cancelAdminShell()   // a password prompt left open is closed with Keel
    }

    // MARK: - The decision (every tick)

    /// Called at the end of refreshAwake, after `awake` was updated.
    func refreshLidMode(now: Date) {
        let working = sessions.contains(where: { $0.status == .working && $0.countsAsWork })
        // Agents idle for Agent Awake's grace period (10 minutes) re-arm the offer and drop the "stopped"
        // sentence. A short gap, such as a tool approval, does not. A failed start holds the offer until the
        // setting is toggled.
        let idle = lastAgentWork.map { now.timeIntervalSince($0) > AwakeRules.idleGrace } ?? true
        if idle && lidRuntime.suppressed && !lidRuntime.heldUntilToggle {
            lidRuntime.suppressed = false
            lidRuntime.note = nil
        }
        // A new burst of work may notify about the offer again; a cancelled prompt's sentence goes too.
        if idle {
            lidRuntime.offerNotified = false
            lidRuntime.cancelCount = 0
            if lidRuntime.note == LidModeRules.cancelledNote || lidRuntime.note == LidModeRules.cancelledTwiceNote {
                lidRuntime.note = nil
            }
        }
        let inputs = LidModeInputs(settingOn: config.lidModeEnabled,
                                   awakeOn: awakeEnabled,
                                   awakeHolding: awake.hold,
                                   agentWorking: working,
                                   onAC: lastPower.onAC,
                                   batteryPercent: lastPower.batteryPercent,
                                   floor: config.awakeBatteryFloor,
                                   thermal: lastPower.thermal,
                                   now: now,
                                   deadline: lidRuntime.deadline)
        switch lidMode.phase {
        case .off, .waiting:
            refreshIdleLidMode(inputs, now: now)
        case .asking:
            // The prompt is open. A switch turned off, or Agent Awake letting go, ends the wait: the
            // request is withdrawn and the prompt is closed; a late answer is ignored.
            if !inputs.settingOn || !inputs.awakeOn || !inputs.awakeHolding { abandonAsking() }
        case .active:
            if let reason = LidModeRules.stop(inputs) {
                stopLidMode(reason: reason)
            } else {
                pollActiveStatus(now: now)
            }
        case .restoring:
            break   // the restore check (scheduleRestoreCheck) decides when this is over
        }
        lidPeriodicCheck(now: now)
    }

    private func refreshIdleLidMode(_ inputs: LidModeInputs, now: Date) {
        guard inputs.settingOn else {
            publishLid(LidModeState.off)
            return
        }
        switch LidModeRules.engage(inputs) {
        case .engage:
            if lidRuntime.suppressed {
                lidRuntime.offerReady = false
                publishLid(waitingState(reason: lidRuntime.note ?? LidModeRules.nextTurnLine))
            } else {
                offerLidRun(now: now)
            }
        case .blocked(let block):
            if lidRuntime.offerReady {
                lidRuntime.offerReady = false
                takeBackNotice(id: "lid-offer")
            }
            publishLid(waitingState(reason: lidRuntime.note ?? LidModeRules.line(for: block)))
        }
    }

    /// Every condition holds: the footer offers the run (the password prompt opens only from that click), and one
    /// Later notification says so per burst of work. A leftover card or a watchdog still running wins (no offer).
    private func offerLidRun(now: Date) {
        // The same three waits as startLidMode, said in the footer instead of offering a run.
        var wait: String?
        if lidLeftover {
            wait = LidModeRules.leftoverLine
            // The card may be stale (sleep turned back on by hand): look again, at most once a minute.
            if now.timeIntervalSince(lidRuntime.lastLeftoverCheck) >= 60 { runLeftoverCheck(now: now) }
        } else if lidRestoreBusy {
            wait = LidModeRules.restoringLine
        } else if sleepStatusReader.watchdogAlive() {
            wait = LidModeRules.previousRunLine
        }
        if let wait = wait {
            lidRuntime.offerReady = false
            publishLid(waitingState(reason: wait))
            return
        }
        if !lidRuntime.offerReady {
            lidRuntime.offerReady = true
            // lidRuntime is not published: the footer's button reads it.
            objectWillChange.send()
        }
        publishLid(waitingState(reason: lidRuntime.note ?? LidModeRules.offerLine))
        if !lidRuntime.offerNotified {
            lidRuntime.offerNotified = true
            notice(id: "lid-offer", title: LidModeRules.offerNoticeTitle, body: LidModeRules.offerNoticeBody)
        }
    }

    private func waitingState(reason: String?) -> LidModeState {
        return LidModeState(phase: .waiting, until: nil, floor: config.awakeBatteryFloor, reason: reason)
    }

    private func publishLid(_ state: LidModeState) {
        if lidMode != state { lidMode = state }
    }

    // MARK: - Starting

    /// Creates the request file and shows the macOS password prompt (once). Everything handed to
    /// root is built by LidModeCommand.build, which returns nil for any value out of range.
    private func startLidMode(now: Date) {
        // Not while a card says sleep is still off from before, while the restore prompt is open, or
        // while a watchdog from the last run is still there (the script would refuse with exit 5).
        if lidLeftover {
            publishLid(waitingState(reason: LidModeRules.leftoverLine))
            // The card may be stale (sleep turned back on by hand): look again, at most once a minute.
            if now.timeIntervalSince(lidRuntime.lastLeftoverCheck) >= 60 { runLeftoverCheck(now: now) }
            return
        }
        if lidRestoreBusy {
            publishLid(waitingState(reason: LidModeRules.restoringLine))
            return
        }
        if sleepStatusReader.watchdogAlive() {
            publishLid(waitingState(reason: LidModeRules.previousRunLine))
            return
        }
        let hours = LidModeRules.clampHours(config.lidModeHours)
        let seconds = min(hours * 3600, LidModeCommand.hardCapSeconds)
        let deadline = now.addingTimeInterval(TimeInterval(seconds))
        // Agent Awake's own time limit does not cap a run: while this setting is on, Agent Awake's window starts
        // over instead of ending (refreshAwake), so "Longest run" is the only limit.
        guard deadline.timeIntervalSince(now) >= TimeInterval(LidModeRules.minRunSeconds) else {
            publishLid(waitingState(reason: LidModeRules.awakeEndsSoonLine))
            return
        }
        guard let startEpoch = LidModeProcess.ownStartEpoch(),
              let command = LidModeCommand.build(deadline: Int(deadline.timeIntervalSince1970),
                                                 batteryFloor: config.awakeBatteryFloor,
                                                 keelPid: Int(getpid()),
                                                 keelStart: startEpoch,
                                                 requestPath: paths.lidRequestFile,
                                                 home: paths.home,
                                                 now: Int(now.timeIntervalSince1970))
        else {
            lidCouldNotStart()
            return
        }
        guard lidRequest.create(now: now) else {
            lidCouldNotStart()
            return
        }
        lidRuntime.deadline = deadline
        lidRuntime.generation += 1
        lidRuntime.livenessMisses = 0
        let generation = lidRuntime.generation
        publishLid(LidModeState(phase: .asking, until: deadline, floor: config.awakeBatteryFloor, reason: nil))
        // Remember the run before the prompt is answered: if Keel or the Mac dies between the root
        // script and the callback, the next launch still knows a run was started.
        updateConfig { $0.lidRunOpen = true }
        platform.runAdminShell(command, prompt: LidModeCommand.prompt) { [weak self] result in
            self?.adminFinished(result, generation: generation)
        }
    }

    private func lidCouldNotStart() {
        trackError(.lidMode, .unknown)
        lidRequest.remove()
        lidRuntime.deadline = nil
        lidRuntime.suppressed = true
        lidRuntime.note = LidModeRules.failedNote
        publishLid(waitingState(reason: lidRuntime.note))
    }

    /// The password prompt is over.
    private func adminFinished(_ result: Result<Void, AdminError>, generation: Int) {
        guard generation == lidRuntime.generation, lidMode.phase == .asking else { return }
        switch result {
        case .success:
            track(.lidPasswordResult(.approved))
            track(.lidRunStarted)
            lidRuntime.cancelCount = 0
            lidRuntime.livenessMisses = 0
            publishLid(LidModeState(phase: .active, until: lidRuntime.deadline,
                                    floor: config.awakeBatteryFloor, reason: nil))
            // Look at the system right away: SleepDisabled must read 1 and the watchdog must be alive.
            lidRuntime.lastStatusRead = Date.distantPast
            refreshLidMode(now: Date())
        case .failure(let error):
            lidRequest.remove()
            lidRuntime.deadline = nil
            switch error {
            case .busy:
                // A watchdog from an earlier run is still running (the script changed nothing). That
                // run's marker stays. Wait for sleep to be back before anything starts again.
                publishLid(LidModeState(phase: .restoring, until: nil, floor: lidMode.floor, reason: nil))
                lidRuntime.livenessMisses = 0
                scheduleRestoreCheck(attempt: 0)
            case .cancelled:
                // The prompt opened from a click, so a cancel holds nothing back: the offer stays (the next tick
                // shows Start again), with the sentence; no new notification until agents were idle 10 minutes.
                track(.lidPasswordResult(.cancelled))
                clearRunOpen()
                lidRuntime.cancelCount += 1
                lidRuntime.note = lidRuntime.cancelCount >= 2 ? LidModeRules.cancelledTwiceNote : LidModeRules.cancelledNote
                publishLid(waitingState(reason: lidRuntime.note))
            case .failed(let code, _):
                NSLog("Keel: lid-closed mode could not start (error \(code))")
                track(.lidPasswordResult(.failed))
                trackError(.lidMode, .commandFailed)
                clearRunOpen()
                lidRuntime.suppressed = true
                lidRuntime.heldUntilToggle = true
                lidRuntime.note = LidModeRules.failedNote
                publishLid(waitingState(reason: lidRuntime.note))
            }
        }
    }

    /// The setting or Agent Awake was turned off while the prompt was open. The request is withdrawn
    /// first, so even if the password is typed later the root script finds no request and does nothing,
    /// and the prompt is closed. The run marker stays until a read shows normal sleep.
    private func abandonAsking() {
        lidRequest.remove()
        lidRuntime.deadline = nil
        lidRuntime.generation += 1
        platform.cancelAdminShell()
        if config.lidModeEnabled {
            let reason = awakeEnabled ? LidModeRules.line(for: .noAgentWork) : LidModeRules.line(for: .awakeOff)
            publishLid(waitingState(reason: reason))
        } else {
            publishLid(LidModeState.off)
        }
    }

    // MARK: - Stopping and restoring

    /// Withdraws the request (deletes the file). The watchdog restores sleep within 20 seconds; the
    /// footer says so until `pmset -g` agrees. A stop for heat, battery or the time limit also holds off
    /// a new prompt until agents have been idle for 10 minutes.
    private func stopLidMode(reason: LidModeStop?) {
        track(.lidRunEnded(reason: AnalyticsRules.lidEnd(reason)))
        lidRequest.remove()
        lidRuntime.deadline = nil
        lidRuntime.generation += 1
        lidRuntime.livenessMisses = 0
        if let reason = reason, let note = LidModeRules.stopNote(reason) {
            lidRuntime.suppressed = true
            lidRuntime.note = note
        }
        publishLid(LidModeState(phase: .restoring, until: nil, floor: lidMode.floor, reason: nil))
        scheduleRestoreCheck(attempt: 0)
    }

    private func scheduleRestoreCheck(attempt: Int) {
        let generation = lidRuntime.generation
        // Every 3 seconds at first, then every 15: the watchdog looks every 20 seconds.
        let delay: TimeInterval = attempt < 25 ? 3 : 15
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.runRestoreCheck(generation: generation, attempt: attempt)
        }
    }

    private func runRestoreCheck(generation: Int, attempt: Int) {
        guard generation == lidRuntime.generation, lidMode.phase == .restoring else { return }
        let reader = sleepStatusReader
        lidQueue.async { [weak self] in
            let status = reader.read()
            DispatchQueue.main.async {
                self?.restoreCheckArrived(status, generation: generation, attempt: attempt)
            }
        }
    }

    private func restoreCheckArrived(_ status: SleepGuardStatus?, generation: Int, attempt: Int) {
        guard generation == lidRuntime.generation, lidMode.phase == .restoring else { return }
        guard let status = status else {
            scheduleRestoreCheck(attempt: attempt + 1)   // pmset could not be read: ask again
            return
        }
        if !status.sleepDisabled {
            // Normal sleep is back.
            clearRunOpen()
            lidRuntime.livenessMisses = 0
            publishLid(config.lidModeEnabled ? waitingState(reason: lidRuntime.note) : LidModeState.off)
            refreshLidMode(now: Date())
            return
        }
        if LidModeRules.isLeftover(status) {
            // Sleep is still off and no watchdog is there. Act on the second read in a row: one read
            // can be wrong, and a watchdog that is just ending needs a moment.
            lidRuntime.livenessMisses += 1
            if lidRuntime.livenessMisses >= 2 {
                lidRuntime.livenessMisses = 0
                markLidLeftoverFirm()
                publishLid(config.lidModeEnabled ? waitingState(reason: LidModeRules.leftoverLine) : LidModeState.off)
                return
            }
        } else {
            lidRuntime.livenessMisses = 0
        }
        scheduleRestoreCheck(attempt: attempt + 1)   // the watchdog is still counting down
    }

    // MARK: - Looking at the system while active

    /// Every 20 seconds while active: is sleep still off, and is the watchdog still there?
    private func pollActiveStatus(now: Date) {
        if lidRuntime.statusBusy { return }
        if now.timeIntervalSince(lidRuntime.lastStatusRead) < 20 { return }
        lidRuntime.statusBusy = true
        lidRuntime.lastStatusRead = now
        let generation = lidRuntime.generation
        let reader = sleepStatusReader
        lidQueue.async { [weak self] in
            let status = reader.read()
            DispatchQueue.main.async {
                self?.activeStatusArrived(status, generation: generation)
            }
        }
    }

    private func activeStatusArrived(_ status: SleepGuardStatus?, generation: Int) {
        lidRuntime.statusBusy = false
        guard generation == lidRuntime.generation, lidMode.phase == .active, let status = status else { return }
        lidRuntime.lastGuardStatus = status
        lidRuntime.lastGuardAt = Date()
        if status.sleepDisabled && status.watchdogAlive {
            lidRuntime.livenessMisses = 0
            return
        }
        // One odd read does not end a healthy run: look again on the next tick, and act on the second
        // read in a row.
        lidRuntime.livenessMisses += 1
        if lidRuntime.livenessMisses < 2 {
            lidRuntime.lastStatusRead = Date.distantPast
            return
        }
        lidRuntime.livenessMisses = 0
        track(.lidRunEnded(reason: .ended))
        lidRequest.remove()
        lidRuntime.deadline = nil
        lidRuntime.generation += 1
        lidRuntime.suppressed = true
        if !status.sleepDisabled {
            // The watchdog ended on its own (deadline, battery, heat, 8 hours) or never started.
            clearRunOpen()
            lidRuntime.note = LidModeRules.endedNote
            publishLid(waitingState(reason: lidRuntime.note))
        } else {
            // Sleep is off and the watchdog is gone: it was killed or is stuck. Go through restoring, so
            // a new run waits for SleepDisabled 0; the restore check then raises the firm card.
            publishLid(LidModeState(phase: .restoring, until: nil, floor: lidMode.floor, reason: nil))
            scheduleRestoreCheck(attempt: 0)
        }
    }

    // MARK: - Leftover state

    /// While the panel is open, once a minute, and only when Keel itself is not managing lid-closed mode.
    private func lidPeriodicCheck(now: Date) {
        guard panelOpen else { return }
        guard lidMode.phase == .off || lidMode.phase == .waiting else { return }
        if now.timeIntervalSince(lidRuntime.lastLeftoverCheck) < 60 { return }
        runLeftoverCheck(now: now)
    }

    private func runLeftoverCheck(now: Date) {
        if lidRuntime.leftoverBusy { return }
        lidRuntime.leftoverBusy = true
        lidRuntime.lastLeftoverCheck = now
        let reader = sleepStatusReader
        lidQueue.async { [weak self] in
            let status = reader.read()
            DispatchQueue.main.async {
                self?.leftoverCheckArrived(status)
            }
        }
    }

    private func leftoverCheckArrived(_ status: SleepGuardStatus?) {
        lidRuntime.leftoverBusy = false
        guard let status = status else { return }
        // While Keel runs lid-closed mode itself, the state is not a leftover.
        guard lidMode.phase == .off || lidMode.phase == .waiting else { return }
        if !status.sleepDisabled { clearRunOpen() }
        // Sleep is normal, the person has used lid-closed mode, and the startup file is still there.
        let fileLeft = !status.sleepDisabled && config.lidModeWarned && !sleepStatusReader.watchdogAlive()
            && (FileManager.default.fileExists(atPath: LidModeCommand.restorePlistPath)
                || FileManager.default.fileExists(atPath: LidModeCommand.legacyRestorePlistPath))
        if lidRuntime.startupFileLeft != fileLeft {
            lidRuntime.startupFileLeft = fileLeft
            objectWillChange.send()
        }
        let leftover = LidModeRules.isLeftover(status)
        // Firm: a run was started and sleep was never seen back on. Soft: nobody remembers a run, but the
        // user has used this mode; sleep may have been turned off by hand or by another tool. Without
        // either, nothing is shown (a Mac whose owner never used lid-closed mode is left alone).
        let firm = leftover && config.lidRunOpen
        let soft = leftover && !config.lidRunOpen && config.lidModeWarned
        let shown = firm || soft
        if lidLeftover != shown { lidLeftover = shown }
        if lidLeftoverFirm != firm { lidLeftoverFirm = firm }
        if firm { notifyLidLeftover() }
    }

    /// An unfinished run: show the firm card and tell the user once an hour.
    private func markLidLeftoverFirm() {
        if !lidLeftover { lidLeftover = true }
        if !lidLeftoverFirm { lidLeftoverFirm = true }
        lidRuntime.leftoverDismissed = false
        notifyLidLeftover()
    }

    /// Right away (the Mac will not sleep, even on a low battery), at most once an hour.
    private func notifyLidLeftover() {
        notice(id: "lid-leftover", title: LidModeRules.leftoverNoticeTitle, body: LidModeRules.leftoverNoticeBody,
               cooldown: NotificationCooldown.lidLeftover)
    }

    /// Normal sleep has been seen back on (or the run was refused): forget the unfinished run. "Sleep is still turned
    /// off" is no longer true: it is taken back at once.
    private func clearRunOpen() {
        if config.lidRunOpen { updateConfig { $0.lidRunOpen = false } }
        takeBackNotice(id: "lid-leftover")
    }
}
