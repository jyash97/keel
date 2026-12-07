// AppModel+MemoryPause.swift
// Layer: Features. "Pause agents when memory is tight": while the polled memory pressure is at or above the
// level the person chose, Keel holds the agents that are working, and lets them carry on by itself when
// memory frees up. The decisions are KeelCore's (MemoryPauseRules); this file connects them to the tick,
// the guard file, the notification, the Now tab and the Settings choice.
//
// How a hold works, end to end:
//   1. Every tick (work queue) feeds the polled pressure to MemoryPauseRules. While it says "paused", the
//      single `memory` guard file is rewritten (it expires 2 minutes after each write); when it says "not
//      paused" the file is deleted.
//   2. Claude Code and Codex run `keel-guard.sh` before every tool call. With the memory file live the script
//      WAITS (polling every 2 seconds, at most 540) until the file is gone, then lets the step run. So a
//      working agent stops between two steps and carries on by itself. A prompt never waits.
//   3. The main thread shows the "Agents paused" block (Resume now) and sends one notification when a hold
//      begins (none when it lifts).
//   4. Resume now (main -> work queue): the rule lifts at once and will not hold again until memory has been
//      fine for 30 seconds once.
//   5. Opt-in "Also freeze running commands" (AppModel+Freeze.swift) builds on the hold: at Critical it also
//      freezes what the agents started, and Resume now continues it too.
//
// Honest limits: holding an agent stops it from starting new work (builds, tests, servers, more tool calls),
// so it stops adding to memory use. It does not free what the agent already holds. Only agents that are
// working are held (an idle agent runs no tool call), and only a memory pause resumes by itself: a pause near
// a limit still waits for Resume.
//
// Safety rails:
//   - Off by default. Choosing a level the first time shows the same confirm card as Session limits, because
//     the check has to be in the agents' files.
//   - The file expires 2 minutes after the last write, and is deleted at launch, at quit and when the option
//     is turned off, so a quit or a crash cannot leave an agent waiting.
//   - A hold never lasts more than 30 minutes in a row (MemoryPauseRules.maxHoldSeconds), and the script's
//     own wait is capped at 540 seconds per step.
//   - A hold is only made while at least one folder really has the guard (`workGuarded`).
//
// Threading: `memoryPause` and `pressureAlert` are main thread. `workMemoryPause` and `guardFiles` are work
// queue only.
import Foundation
import KeelCore

/// What one tick (or a Resume now) says about the memory pause. Built on the work queue, read on main.
struct MemoryPauseTick: Equatable {
    /// Non-nil while agents are held after this tick.
    var status: MemoryPauseStatus? = nil
    /// True when a hold began in this tick, and the pressure it began at.
    var started = false
    var startLevel: Pressure = .normal
    /// Set when a hold ended in this tick, and how long it had held.
    var ended: MemoryPauseEnd? = nil
    var heldSeconds = 0
}

extension AppModel {

    // MARK: - Every tick (work queue)

    /// Decides whether agents are held now and keeps the `memory` guard file in step. Called once per tick,
    /// after the limit step. Cheap: with nothing held it does no disk access.
    func evaluateMemoryPause(pressure: Pressure, config cfg: Config, now: Date) -> MemoryPauseTick {
        dispatchPrecondition(condition: .onQueue(workQueue))
        if workShuttingDown { return MemoryPauseTick() }
        // A hold nothing can enforce would be a lie: without the guard in any folder, the option is idle.
        let setting: MemoryPauseSetting = workGuarded.isEmpty ? .off : cfg.pauseOnMemory
        let before = workMemoryPause
        let outcome = MemoryPauseRules.step(state: before, setting: setting, pressure: pressure, now: now)
        return finishMemoryPause(outcome, before: before, pressure: pressure, now: now)
    }

    /// Stores the new state, writes or deletes the guard file and builds what the main thread needs.
    private func finishMemoryPause(_ outcome: MemoryPauseOutcome, before: MemoryPauseState, pressure: Pressure,
                                   now: Date) -> MemoryPauseTick {
        workMemoryPause = outcome.state
        var tick = MemoryPauseTick()
        if outcome.state.isPaused {
            let status = MemoryPauseStatus(isCritical: pressure == .critical)
            guardFiles.syncMemory(reason: MemoryPauseText.reason(status), now: now)
            tick.status = status
        } else {
            guardFiles.syncMemory(reason: nil, now: now)
        }
        if outcome.started {
            tick.started = true
            tick.startLevel = pressure
        }
        if let end = outcome.ended {
            tick.ended = end
            tick.heldSeconds = MemoryPauseRules.heldSeconds(state: before, now: now)
        }
        return tick
    }

    // MARK: - Main thread: showing and announcing

    /// Called from `apply` (and after Resume now): publishes the hold, and for a hold that just began sends
    /// one notification and one usage event. A hold that lifts is quiet (only a usage event).
    /// - Returns: true when the "Agents paused" notification went out now. Only then may the memory alert of the same
    ///   tick be left out (it would be replaced anyway); a hold that began while its notice is in its cooldown, or
    ///   while the option was being turned off, must not swallow a "Memory is very tight" alert.
    @discardableResult
    func applyMemoryPause(_ tick: MemoryPauseTick) -> Bool {
        dispatchPrecondition(condition: .onQueue(.main))
        // With the option off nothing is shown, even for a tick that started before it was turned off.
        let status = config.pauseOnMemory == .off ? nil : tick.status
        if memoryPause != status { memoryPause = status }
        var notified = false
        if tick.started, let started = status {
            // The notification first: on a struggling Mac it matters more than the usage event.
            notified = notifyMemoryPause(started)
            track(.memoryPauseStarted(level: AnalyticsRules.pressure(tick.startLevel)))
        }
        if let end = tick.ended, let reason = AnalyticsRules.memoryPauseEnd(end) {
            track(.memoryPauseLifted(reason: reason, durationSeconds: TimeInterval(tick.heldSeconds)))
        }
        return notified
    }

    /// "Agents paused: memory is very tight. They'll carry on when memory frees up." With leftovers the body
    /// also says how much they use and the Review action opens the panel; nothing is ever stopped from here.
    /// Returns false when the cooldown kept it back.
    private func notifyMemoryPause(_ status: MemoryPauseStatus) -> Bool {
        // A hold that comes and goes is shown on the Now tab; the notification is sent at most once per
        // NotificationCooldown.memoryPause.
        let now = Date()
        if let last = lastMemoryPauseNotice, now.timeIntervalSince(last) < NotificationCooldown.memoryPause { return false }
        lastMemoryPauseNotice = now
        // Same id as the memory alert for this level, so this replaces "Memory is very tight" instead of
        // adding a second notification. Cooldown 0: the check above already rate-limits it. Through `notice(...)`
        // (decision 5): its level follows the id (very tight is Right away) and it is taken back when the hold ends.
        let id = AppModel.pressureNotificationId(critical: status.isCritical)
        let title = MemoryPauseText.notificationTitle
        var body = MemoryPauseText.notificationBody(status)
        let freeable = report.staleLeftoverBytes
        if freeable > 0 {
            body += " Agents left things running that use \(Fmt.bytes(freeable)). Review them in Keel."
            notice(id: id, title: title, body: body, category: .leftovers)
        } else {
            notice(id: id, title: title, body: body)
        }
        return true
    }

    /// How many working Claude Code and Codex sessions the hold is keeping from their next step. Only a
    /// session that is working runs tool calls, so only those wait. A count, not a promise: a session in a
    /// folder without the guard is not held (see `workGuarded`).
    var heldSessionCount: Int {
        guard memoryPause != nil else { return 0 }
        return sessions.filter { session in
            guard session.status == .working else { return false }
            switch session.kind {
            case .claudeCode, .codex: return true
            case .gemini, .opencode, .mcp, .codexAppServer, .other: return false
            }
        }.count
    }

    // MARK: - Resume now

    /// The Resume now button. The block goes away at once; the work queue lifts the hold, deletes the file and
    /// will not hold again until memory has been fine for 30 seconds once.
    func resumeMemoryPause() {
        guard memoryPause != nil else { return }
        memoryPause = nil
        // Frozen commands continue too (below, on the work queue); the count goes at once, like the block.
        frozenCommandCount = 0
        let now = Date()
        workQueue.async { [weak self] in
            guard let self = self, !self.workShuttingDown else { return }
            let before = self.workMemoryPause
            let outcome = MemoryPauseRules.manualResume(state: before, now: now)
            let tick = self.finishMemoryPause(outcome, before: before, pressure: .normal, now: now)
            let freezeTick = self.manualThawFreeze(now: now)
            DispatchQueue.main.async { [weak self] in
                self?.applyMemoryPause(tick)
                self?.applyFreeze(freezeTick)
            }
        }
    }

    // MARK: - Settings: the choice

    /// Settings > Limits > "Pause agents when memory is tight": Off, Very tight, Getting tight.
    /// Off to a level asks first with the same card as Session limits (the check goes into the agents' files);
    /// a change between levels, or back to Off, is applied at once.
    func requestMemoryPause(_ setting: MemoryPauseSetting) {
        guard !guardBusy else { return }
        let was = config.pauseOnMemory
        if setting == was { return }
        if setting == .off {
            turnOffMemoryPause()
        } else if was != .off {
            updateConfig { $0.pauseOnMemory = setting }
            refreshSoon()
        } else {
            var details: [String] = [
                "Nothing is sent anywhere.",
                "Before each step a working agent checks a small guard. While memory is tight it waits, then carries on by itself.",
                "This stops agents starting new work. It does not free memory they already use.",
                "Resume now in Keel lets them go at once. If Keel is not running, the wait ends within 2 minutes."
            ]
            details += guardInstallDetails()
            requestConfirm(ConfirmRequest(
                title: "Pause agents when memory is tight?",
                message: "Keel will add a small check to Claude Code and Codex so working agents can wait for memory.",
                details: ConfirmCard.folded(details),
                confirmLabel: "Turn on",
                onConfirm: { [weak self] in self?.turnOnMemoryPause(setting) }))
        }
    }

    private func turnOnMemoryPause(_ setting: MemoryPauseSetting) {
        settingsError = nil
        updateConfig { $0.pauseOnMemory = setting }
        trackFeature(.memoryPause, on: true, source: .settings)
        // Adds the hooks where they are missing and raises the timeout of entries from an earlier Keel.
        reconcileGuards()
        refreshSoon()
    }

    private func turnOffMemoryPause() {
        settingsError = nil
        updateConfig { $0.pauseOnMemory = .off }
        trackFeature(.memoryPause, on: false, source: .settings)
        memoryPause = nil
        // The hooks also carry Session limits and the credits pause: they stay while either is on.
        if !guardWanted { removeGuards() }
        refreshSoon()
    }
}
