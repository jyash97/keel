// AppModel+Subagents.swift
// Layer: Features. "Tell me when a subagent may be stuck": reads the small state files `keel-subagent.sh` keeps for
// each running subagent, decides with the pure rules (`SubagentRules`, in Sources/KeelCore/Sessions) which ones may
// be stuck, shows them on the Now tab and in the menu bar, and sends one notification per stuck episode.
//
// Tick     tick -> evaluateSubagents (work queue: notice a sleep, note who Keel holds, read the folder, apply the
//          rules) -> TickResult.subagents
//          apply -> applySubagents (main: `subagents`, the episode memory, the notification)
// Wake     macDidWake -> noteWakeForSubagents (work queue): the time asleep never counts as silence. The tick also
//          notices a sleep by itself (wall clock against system uptime), in case it runs before that arrives.
// Holds    the memory pause and frozen commands hold every session; a limit pause holds only the sessions it
//          applies to (`SubagentRules.limitHeldSessionKeys`). The time held counts like time asleep.
// Click    openFromNotification handles "stuck:<pid>:<start>:<agent id>" like "needs:" (the session's terminal)
//
// Threading: `workSubagentClock` is work queue only. `subagents` and `subagentEpisodes` are main thread only. The
// folder is read on the work queue (a listing and a few tiny files; the subagents' logs are only stat-ed).
import Foundation
import KeelCore

extension AppModel {

    /// Work queue (called from the tick). The subagents of the running sessions, judged now.
    /// - holdActive: Keel holds every agent (the memory pause or frozen commands); a silent subagent is then not
    ///   stuck, it was told to wait.
    /// - limitPauses: this tick's limit pauses. Each holds only the sessions it applies to, so a weekly pause on one
    ///   account (it can last days) never stops the judgement of the subagents of another.
    func evaluateSubagents(sessions: [AgentSession], config cfg: Config, holdActive: Bool,
                           limitPauses: [LimitPause], now: Date) -> [String: [SubagentReport]] {
        dispatchPrecondition(condition: .onQueue(workQueue))
        // A sleep the wake notification has not reported yet: the wall clock moved further than the system uptime
        // (which stands still while the Mac sleeps). Both are read together, here, so the time the tick spent
        // before this point does not matter.
        workSubagentClock.noteTick(wall: Date(), uptime: ProcessInfo.processInfo.systemUptime)
        // Time held counts like time asleep: when the hold ends, silence and a tool's age start again, so a subagent
        // that waited for Keel is not reported the moment it is let go.
        let limitHeld = SubagentRules.limitHeldSessionKeys(sessions: sessions, pauses: limitPauses,
                                                           defaultClaudeDir: paths.defaultClaudeDir,
                                                           defaultCodexHome: paths.defaultCodexDir)
        let live = Set(sessions.map { $0.sessionKey })
        workSubagentClock.noteHolds(all: holdActive, sessionKeys: limitHeld, liveKeys: live, now: now)
        let activities = subagentFiles.read(now: now, isAlive: AppModel.isProcessAlive)
        guard !activities.isEmpty else { return [:] }
        return SubagentRules.reports(activities: activities, sessions: sessions,
                                     thresholdMinutes: cfg.stuckAfterMinutes,
                                     lastWake: workSubagentClock.lastResume, holdActive: holdActive,
                                     heldSessions: limitHeld, heldUntil: workSubagentClock.heldSessions, now: now)
    }

    /// Main thread (called from `apply`). Shows the reports and announces each new stuck episode once. With the
    /// switch off nothing is announced (the Now-tab line stays).
    func applySubagents(_ reports: [String: [SubagentReport]]) {
        dispatchPrecondition(condition: .onQueue(.main))
        if subagents != reports { subagents = reports }
        let all = reports.values.flatMap { $0 }
        let fresh = subagentEpisodes.step(all, announce: config.notifyStuck)
        for report in fresh {
            // Later (silent, summed up, held at night) through the one sending path; taken back once it is not stuck.
            notice(id: SubagentText.notificationId(for: report), title: SubagentText.notificationTitle,
                   body: SubagentText.notificationBody(report))
        }
    }

    /// Main thread (from `macDidWake`): the Mac was asleep, so what happened while it slept is not silence.
    func noteWakeForSubagents(at date: Date) {
        workQueue.async { [weak self] in self?.workSubagentClock.noteWake(at: date) }
    }

    /// The subagents of one session, for its row (empty when it has none).
    func subagentReports(forSessionKey key: String) -> [SubagentReport] {
        subagents[key] ?? []
    }
}
