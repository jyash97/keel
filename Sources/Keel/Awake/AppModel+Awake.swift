// AppModel+Awake.swift
// Layer: Features. The Agent Awake feature: the switch, re-evaluating the safety rules on every
// tick, and the "your Mac slept" notice. The rules themselves live in KeelCore (AwakeRules); this
// file only wires them up. Agent Awake holds an assertion against idle sleep only: closing the lid
// of a MacBook still sleeps it (except in clamshell mode, or in the opt-in lid-closed mode, which
// AppModel+LidMode.swift runs after this decision), and nothing in this file changes that.
import Foundation
import KeelCore

/// What was true at the moment the Mac went to sleep. Kept in memory only, until the Mac wakes.
struct SleepSnapshot {
    var wasOn: Bool
    /// "Claude Code in dunder" (`NoticeNames.session`): the first working session, or nil when none was working.
    var workingName: String?
    /// A MacBook (it has a battery): only then can the lid be the cause.
    var hasLid: Bool = true
    /// Agent Awake had already let go (heat, battery, its time limit): the reason, else nil.
    var letGoReason: String? = nil
}

extension AppModel {

    /// Lid-closed mode on at launch: Agent Awake starts on too (it is otherwise never remembered), so a lid-closed
    /// run can begin when an agent works without anyone opening the panel. Called once from `start()`.
    func armAwakeForLidMode() {
        guard config.lidModeEnabled, !awakeEnabled else { return }
        awakeEnabled = true
        awakeEnabledAt = Date()
    }

    /// Intent: the footer switch was flipped.
    /// - source: where the switch was flipped, for usage stats (the footer unless the first-launch setup did it).
    func setAwake(_ on: Bool, source: AnalyticsToggleSource = .footer) {
        if on != awakeEnabled { trackFeature(.agentAwake, on: on, source: source) }
        awakeEnabled = on
        awakeEnabledAt = on ? Date() : nil
        awakeAutoOffNote = nil
        awakePausedNotified = false
        if on, sessions.contains(where: { $0.status == .working && $0.countsAsWork }) { lastAgentWork = Date() }
        refreshAwake(now: Date())
    }

    /// Decides whether to hold the sleep assertion, and updates the footer line.
    func refreshAwake(now: Date) {
        // The clamshell hint is for a MacBook: a Mac without a battery has no lid. PowerInfo reports
        // such a Mac as "on AC" with no battery percentage, so it is left out here.
        let isLaptop = lastPower.batteryPercent != nil
        let clamshell = awakeEnabled && isLaptop
            && AwakeRules.clamshellPossible(onAC: lastPower.onAC, hasExternalDisplay: platform.hasExternalDisplay())

        func decide() -> AwakeDecision {
            AwakeRules.decide(enabled: awakeEnabled,
                              lastAgentWork: lastAgentWork,
                              onAC: lastPower.onAC,
                              batteryPercent: lastPower.batteryPercent,
                              floor: config.awakeBatteryFloor,
                              thermal: lastPower.thermal,
                              enabledAt: awakeEnabledAt,
                              now: now,
                              clamshell: clamshell,
                              maxHours: awakeLimitHours)
        }
        var decision = decide()

        if decision.autoDisable && config.lidModeEnabled {
            // Lid-closed mode keeps Agent Awake armed (it is switched on again at every launch), so the time
            // limit does not silently disarm it: the window starts over. Each lid-closed run is still capped by
            // its own "Longest run" hours (see startLidMode).
            awakeEnabledAt = now
            decision = decide()
        }

        if decision.autoDisable {
            // The time limit (4 hours, or the lid-closed hours when that is on) turns the switch off;
            // keep the explanation visible.
            awakeEnabled = false
            awakeEnabledAt = nil
            awakeAutoOffNote = decision.line
        } else if !awakeEnabled, let note = awakeAutoOffNote {
            decision.line = note
        }

        if decision.hold {
            awakeController.hold()
        } else {
            awakeController.release()
        }

        if let letGo = AwakeRules.letGoNotice(decision) {
            if !awakePausedNotified {
                awakePausedNotified = true
                // Later: nothing waits for the person. Taken back once Agent Awake holds again or is turned on
                // (reconcileNotices).
                notice(id: "awake-paused", title: letGo.title, body: letGo.body,
                       cooldown: NotificationCooldown.awakePaused)
            }
        } else {
            awakePausedNotified = false
        }

        if awake.hold && !decision.hold {
            track(.awakeEnded(reason: AnalyticsRules.awakeEndReason(
                autoDisable: decision.autoDisable, hasSafetyReason: decision.safetyReason != nil,
                thermal: lastPower.thermal, enabled: awakeEnabled)), at: now)
        }
        if awake != decision { awake = decision }

        // Lid-closed mode follows this decision (see AppModel+LidMode.swift). It is a no-op while the
        // setting is off.
        refreshLidMode(now: now)
    }

    // MARK: - Sleep and wake

    /// Starts watching for sleep and wake (the AppKit observers live in the App layer, behind
    /// PlatformActions). Called once from `start()`; `shutdown()` stops it.
    func startSleepWatch() {
        platform.startSleepWatch(
            onWillSleep: { [weak self] in self?.macWillSleep() },
            onDidWake: { [weak self] in self?.macDidWake() })
    }

    /// The Mac is about to sleep (main thread): remember whether a session was working and whether
    /// Agent Awake was on. Memory only.
    func macWillSleep() {
        // The lid check first: a lid closed by this very sleep is read now and noted as the start.
        lidCheckWillSleep()
        let working = sessions
            .filter { $0.status == .working }
            .sorted { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }
        var name: String? = nil
        if let first = working.first {
            name = NoticeNames.session(first, title: sessionDetails[first.sessionKey]?.title)
        }
        sleepSnapshot = SleepSnapshot(wasOn: awakeEnabled, workingName: name,
                                      hasLid: lastPower.batteryPercent != nil,
                                      letGoReason: awakeEnabled && !awake.hold ? awake.safetyReason : nil)
    }

    /// The Mac woke up (main thread). If Agent Awake was on and a session was working when it went
    /// to sleep, say so once: a notification, and a card at the top of the Now tab.
    func macDidWake() {
        // The lid check first: it may finish a closed period and fail it, which explains the sleep better.
        lidCheckDidWake()
        noteWakeForSubagents(at: Date())
        let snapshot = sleepSnapshot
        sleepSnapshot = nil
        guard let before = snapshot,
              let notice = AwakeRules.sleepInterruptedWork(wasOn: before.wasOn, workingName: before.workingName,
                                                           hasLid: before.hasLid, letGoReason: before.letGoReason)
        else { return }
        // A failed lid check for this same sleep (its own card and notification) replaces this notice.
        if lidCheckExplainsSleep(now: Date()) { return }
        sleepNotice = notice
        track(.macSleptWhileWorking)
        self.notice(id: "awake-slept", title: notice.title, body: notice.body, category: .sleep)
    }

    /// Intent: the Dismiss button on the card.
    func dismissSleepNotice() {
        if sleepNotice != nil { sleepNotice = nil }
    }

    /// The notification's Review action: show the Now tab, where the card is.
    func reviewSleepNotice() {
        selectedTab = .now
        showingSettings = false
    }
}
