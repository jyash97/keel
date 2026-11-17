// AppModel+Subagents.swift
// Layer: Features. "Tell me when a subagent may be stuck": reads the small state files `keel-subagent.sh` keeps for
// each running subagent, decides with the pure rules (`SubagentRules`, in Sources/KeelCore/Sessions) which ones may
// be stuck, shows them on the Now tab and in the menu bar, and sends one notification per stuck episode.
//
// Tick     tick -> evaluateSubagents (work queue: read the folder, apply the rules) -> TickResult.subagents
//          apply -> applySubagents (main: `subagents`, the episode memory, the notification)
// Wake     macDidWake -> noteWakeForSubagents (work queue): the time asleep never counts as silence
// Click    openFromNotification handles "stuck:<pid>:<start>:<agent id>" like "needs:" (the session's terminal)
//
// Threading: `workLastWake` is work queue only. `subagents` and `subagentEpisodes` are main thread only. The
// folder is read on the work queue (a listing and a few tiny files; the subagents' logs are only stat-ed).
import Foundation
import KeelCore

extension AppModel {

    /// Work queue (called from the tick). The subagents of the running sessions, judged now.
    /// - holdActive: Keel is holding agents itself (a limit pause, the memory pause or frozen commands); a silent
    ///   subagent is then not stuck, it was told to wait.
    func evaluateSubagents(sessions: [AgentSession], config cfg: Config, holdActive: Bool,
                           now: Date) -> [String: [SubagentReport]] {
        dispatchPrecondition(condition: .onQueue(workQueue))
        // Time held counts like time asleep: when the hold ends, silence and a tool's age start again, so a subagent
        // that waited for Keel is not reported the moment it is let go.
        if holdActive { workLastWake = now }
        let activities = subagentFiles.read(now: now, isAlive: { pid in kill(pid, 0) == 0 || errno == EPERM })
        guard !activities.isEmpty else { return [:] }
        return SubagentRules.reports(activities: activities, sessions: sessions,
                                     thresholdMinutes: cfg.stuckAfterMinutes, lastWake: workLastWake,
                                     holdActive: holdActive, now: now)
    }

    /// Main thread (called from `apply`). Shows the reports and announces each new stuck episode once. With the
    /// switch off nothing is announced (the Now-tab line stays).
    func applySubagents(_ reports: [String: [SubagentReport]]) {
        dispatchPrecondition(condition: .onQueue(.main))
        if subagents != reports { subagents = reports }
        let all = reports.values.flatMap { $0 }
        let fresh = subagentEpisodes.step(all, announce: config.notifyStuck)
        for report in fresh {
            platform.notify(id: SubagentText.notificationId(for: report),
                            title: SubagentText.notificationTitle,
                            body: SubagentText.notificationBody(report), cooldown: 0)
        }
    }

    /// Main thread (from `macDidWake`): the Mac was asleep, so what happened while it slept is not silence.
    func noteWakeForSubagents(at date: Date) {
        workQueue.async { [weak self] in self?.workLastWake = date }
    }

    /// The subagents of one session, for its row (empty when it has none).
    func subagentReports(forSessionKey key: String) -> [SubagentReport] {
        subagents[key] ?? []
    }
}
