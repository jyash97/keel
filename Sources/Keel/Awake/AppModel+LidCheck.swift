// AppModel+LidCheck.swift
// Layer: Features. The lid check: after every lid-closed period that was worth checking, did the Mac
// really stay awake? Keel notes evidence while it runs (it keeps running if the Mac stays awake) and
// judges it when the lid opens. The verdict itself is KeelCore (LidCheckRules); this file only gathers
// the readings and shows the outcome.
//
// Evidence, all read locally and never sent anywhere:
//   - the lid: IOKit `AppleClamshellState`, read on every tick while a reading can matter (a lid-closed run,
//     Agent Awake or the lid-closed setting on, or a closed period open; every 15 s with the panel closed, so
//     never more than 30 s apart while a lid-closed run is active) and at every sleep and wake;
//   - sleep: NSWorkspace will-sleep and did-wake (PlatformActions.startSleepWatch, wired in
//     AppModel+Awake), plus the hole rule: two readings further apart than 3 ticks (45 s at least)
//     mean the Mac slept or Keel was suspended;
//   - whether lid-closed mode was holding: its phase, and the last `pmset -g` read of the run;
//   - agent work: the working sessions at each reading (their count and folder names, which the panel
//     already shows; process CPU time is not carried per session, so a working status is what counts).
//
// Outcome: a "Lid check" card on the Now tab (until Dismiss), the line in Settings, a notification for a
// failed check only, one analytics event, and a small file (LidCheckStore). All state is main-thread state;
// the file is written on `lidQueue`.
import Foundation
import KeelCore

/// Bookkeeping that no view reads. Main thread only.
struct LidCheckRuntime {
    var recorder = LidCheckRecorder()
    /// Held while a lid-closed run is active or the lid is closed, so macOS does not slow Keel's timer
    /// down (App Nap). It does not keep the Mac awake.
    var activity: NSObjectProtocol? = nil
}

extension AppModel {

    // MARK: - Launch and quit

    /// At launch: the last result for Settings, and the marker of a period that was open when the last
    /// Keel quit (the first reading then closes it as "inconclusive").
    func loadLidCheck() {
        let saved = lidCheckStore.load()
        lastLidCheck = saved.last
        lidCheck.recorder = LidCheckRecorder(restoredClosedAt: saved.pending?.closedAt)
    }

    /// At quit: let go of the timer hold. The marker stays on disk when a period is open.
    func lidCheckShutdown() {
        if let token = lidCheck.activity {
            ProcessInfo.processInfo.endActivity(token)
            lidCheck.activity = nil
        }
    }

    // MARK: - Readings

    /// Every tick (called at the end of `apply`). The lid is read only when a reading can matter
    /// (`LidCheckRules.readsLidOnTick`): with no lid-closed run, Agent Awake and the lid-closed setting off, and no
    /// period open, there is nothing to check, and the IOKit read on the main thread is skipped.
    func lidCheckTick() {
        guard LidCheckRules.readsLidOnTick(phase: lidMode.phase, awakeOn: awakeEnabled,
                                           settingOn: config.lidModeEnabled,
                                           periodOpen: lidCheck.recorder.inProgress,
                                           restoredPending: lidCheck.recorder.awaitsRestoredReading) else {
            lidCheckUpdateActivity()
            return
        }
        lidCheckObserve(now: Date())
    }

    /// The Mac is about to sleep. The lid is read first: a lid closed by this sleep starts a period now,
    /// and the notification is noted as the start of a sleep inside it.
    func lidCheckWillSleep() {
        let now = Date()
        lidCheckObserve(now: now)
        lidCheck.recorder.note(LidSleepEvent(at: now, kind: .willSleep))
    }

    /// The Mac woke. The wake is noted first, then the lid is read (an open lid ends the period).
    func lidCheckDidWake() {
        let now = Date()
        lidCheck.recorder.note(LidSleepEvent(at: now, kind: .didWake))
        lidCheckObserve(now: now)
    }

    private func lidCheckObserve(now: Date) {
        let sample = lidCheckSample(now: now)
        let step = lidCheck.recorder.observe(sample, expectedInterval: LidCheckRules.slowestTick)
        switch step.pending {
        case .none:
            break
        case .set(let closedAt):
            let store = lidCheckStore
            lidQueue.async { store.setPending(closedAt) }
        case .clear:
            // A finished check writes the file itself (below); only a period with no verdict clears alone.
            if step.result == nil {
                let store = lidCheckStore
                lidQueue.async { store.setPending(nil) }
            }
        }
        if let result = step.result { lidCheckFinished(result) }
        lidCheckUpdateActivity()
    }

    /// One look at everything the verdict needs.
    private func lidCheckSample(now: Date) -> LidSample {
        let working = sessions
            .filter { $0.status == .working && $0.countsAsWork }
            .sorted { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }
        let names = working.map { LidCheckText.agentName(tool: $0.kind.label, folder: $0.folderName) }
        let agentWorking = !working.isEmpty
        let inputs = LidModeInputs(settingOn: config.lidModeEnabled,
                                   awakeOn: awakeEnabled,
                                   awakeHolding: awake.hold,
                                   agentWorking: agentWorking,
                                   onAC: lastPower.onAC,
                                   batteryPercent: lastPower.batteryPercent,
                                   floor: config.awakeBatteryFloor,
                                   thermal: lastPower.thermal,
                                   now: now,
                                   deadline: lidRuntime.deadline)
        // The `pmset -g` read of the active run counts for 90 seconds (it is taken every 20).
        var guardStatus: SleepGuardStatus? = nil
        if let status = lidRuntime.lastGuardStatus, now.timeIntervalSince(lidRuntime.lastGuardAt) < 90 {
            guardStatus = status
        }
        let phase = lidMode.phase
        let cause = LidCheckRules.notHoldingCause(phase: phase, engage: LidModeRules.engage(inputs),
                                                  note: lidRuntime.note, guardStatus: guardStatus)
        let relevant = LidCheckRules.isRelevant(phase: phase, agentWorking: agentWorking,
                                                awakeOn: awakeEnabled, settingOn: config.lidModeEnabled)
        return LidSample(at: now, lidClosed: lidReader.isLidClosed(), holding: cause == nil, cause: cause,
                         batteryPercent: lastPower.batteryPercent, relevant: relevant, agents: names)
    }

    /// Keep Keel's timer on time while a lid-closed run is active or the lid is closed (App Nap would
    /// stretch it). `.userInitiatedAllowingIdleSystemSleep` does not hold the Mac awake.
    private func lidCheckUpdateActivity() {
        let wanted = lidMode.phase == .active || lidCheck.recorder.inProgress
        if wanted && lidCheck.activity == nil {
            lidCheck.activity = ProcessInfo.processInfo.beginActivity(
                options: [ProcessInfo.ActivityOptions.userInitiatedAllowingIdleSystemSleep],
                reason: "Checking whether the Mac stays awake with the lid closed")
        } else if !wanted, let token = lidCheck.activity {
            ProcessInfo.processInfo.endActivity(token)
            lidCheck.activity = nil
        }
    }

    // MARK: - Outcome

    private func lidCheckFinished(_ result: LidCheckResult) {
        lastLidCheck = result
        lidCheckNotice = result
        let store = lidCheckStore
        lidQueue.async { store.record(result) }
        track(.lidCheck(result: result.verdict, durationSeconds: result.duration), at: result.openedAt)
        if result.verdict == .failed {
            // The lid check says more than "your Mac slept": it replaces that notice.
            sleepNotice = nil
            platform.removeNotification(id: "awake-slept")
            platform.notifySleep(id: "lid-check", title: LidCheckText.notificationTitle,
                                 body: LidCheckText.notificationBody(result),
                                 cooldown: NotificationCooldown.lidCheck)
        }
    }

    /// True when a failed lid check finished a moment ago (for the same wake): the "your Mac slept"
    /// notice would only repeat it.
    func lidCheckExplainsSleep(now: Date) -> Bool {
        guard let check = lidCheckNotice, check.verdict == .failed else { return false }
        return now.timeIntervalSince(check.openedAt) < 120
    }

    /// Intent: Dismiss on the card.
    func dismissLidCheckNotice() {
        if lidCheckNotice != nil { lidCheckNotice = nil }
    }
}
