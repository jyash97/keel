// AppModel+LeftBehind.swift
// Layer: Features. Editor chats left behind: the Claude Code extension of Cursor or VS Code starts one agent per chat,
// and a new chat, a closed tab, Reload Window or an extension-host restart can leave the old one running with nothing to
// reach it. The pure rules are KeelCore `LeftBehindRules` (which sessions, how sure), `LeftBehindAutoStop` (which ones
// the opt-in automatic stop takes) and `LeftBehindText` (the words).
//
// Tick     tick -> evaluateLeftBehind (work queue: the quiet clocks, the busy marks, the transcripts' modification
//          times (stat only, TranscriptClock), the newest hook event of each session, who Keel holds, who runs a
//          subagent) -> TickResult.leftBehind; their keys are left out of "Quiet for a while"
//          -> autoStopLeftBehind (only with Settings > Memory > "Stop chats editors left behind" on: the certain ones
//          quiet for 10 minutes, each at most once, through the stopper on actionQueue; no toast, no notification)
//          apply -> AppModel.leftBehind (main); a finished automatic stop -> AppModel.leftBehindStopped (main)
// Screens  Memory tab: one group per editor under "Left running by agents" (MemoryViewModel+LeftBehind.swift), out of
//          "AI agents" and the agents' part of the memory bar, and one line about what was stopped automatically. Now
//          tab: out of the session rows and the "N idle" count, one folded line per editor, and the "Worth a look" line.
// Nothing else is stopped here: the Memory tab's confirm card does that (AppModel.stopTargets).
import Foundation
import KeelCore

/// What the left-behind step remembers between ticks. workQueue only.
final class LeftBehindWorkState {
    /// The last time each editor chat was seen busy (`LeftBehindRules.updateBusyMarks`).
    var busyMarks: [String: Date] = [:]
    /// The modification times of the chats' transcripts: stat only, cached per conversation (`TranscriptClock`).
    let transcripts = TranscriptClock()
    /// Keys of the chats the automatic stop has signalled. Each chat is signalled at most once; a key is forgotten
    /// when its process is gone (`LeftBehindAutoStop.prune`).
    var autoStopTried = Set<String>()
}

extension AppModel {

    /// Work queue (called from the tick). The editor chats left behind, judged now.
    /// - quietClocks: since when each session has been quiet (`IdleReportRules.updateQuietClocks`).
    /// - events: the hook events read this tick (the newest per Claude Code conversation).
    /// - limitPauses: this tick's limit pauses; each holds only the sessions it applies to.
    /// - holdAll: Keel holds every agent (the memory pause or frozen commands).
    /// - subagents: this tick's running subagents per session key.
    func evaluateLeftBehind(sessions: [AgentSession], quietClocks: [String: Date], events: [SessionEvent],
                            limitPauses: [LimitPause], holdAll: Bool, subagents: [String: [SubagentReport]],
                            now: Date) -> [LeftBehindSession] {
        dispatchPrecondition(condition: .onQueue(workQueue))
        let work = leftBehindWork
        // Every tick, so the marks forget the chats that are gone and the cache the conversations nobody uses.
        work.busyMarks = LeftBehindRules.updateBusyMarks(previous: work.busyMarks, sessions: sessions, now: now)
        let chats = sessions.filter { LeftBehindRules.isEditorChat($0) }
        work.transcripts.prune(keepingIds: Set(chats.compactMap { $0.claudeSessionId }), now: now)
        // Cheap way out: no session in an editor's chat panel, nothing to judge (the usual case in a terminal).
        guard !chats.isEmpty else { return [] }
        let held: Set<String>
        if holdAll {
            // A held session goes quiet because Keel holds it, so quiet says nothing then. A chat whose editor is gone
            // is not held by anything that matters: it stays listed, so memory can still be freed while it is tight.
            held = Set(sessions.filter { !$0.ownerGone }.map { $0.sessionKey })
        } else {
            held = SubagentRules.limitHeldSessionKeys(sessions: sessions, pauses: limitPauses,
                                                      defaultClaudeDir: paths.defaultClaudeDir,
                                                      defaultCodexHome: paths.defaultCodexDir)
        }
        let withSubagents = Set(subagents.filter { !$0.value.isEmpty }.map { $0.key })
        let lastEvents = LeftBehindRules.lastEventTimes(sessions: sessions, events: events)
        // The transcript of each idle chat whose conversation is known: when it last did something, also before Keel
        // started. A stat, at most once a minute per conversation; the file is never opened.
        var transcriptTimes: [String: Date] = [:]
        for chat in chats where chat.status == SessionStatus.idle {
            guard let id = chat.claudeSessionId else { continue }
            let configDir = chat.configDir.flatMap { $0.isEmpty ? nil : $0 } ?? paths.defaultClaudeDir
            if let date = work.transcripts.modifiedAt(sessionId: id, configDir: configDir, cwd: chat.cwd, now: now) {
                transcriptTimes[chat.sessionKey] = date
            }
        }
        let busyMarks = work.busyMarks
        return LeftBehindRules.judge(
            sessions: sessions,
            quietSeconds: { session in
                IdleReportRules.sessionIdleSeconds(session, clock: quietClocks[session.sessionKey], now: now)
                    .map { TimeInterval($0) }
            },
            lastEventAt: { lastEvents[$0.sessionKey] },
            now: now, held: held, withSubagents: withSubagents,
            transcriptModifiedAt: { transcriptTimes[$0.sessionKey] },
            lastBusyAt: { busyMarks[$0.sessionKey] })
    }

    /// Work queue (called from the tick, right after `evaluateLeftBehind`). Settings > Memory > "Stop chats editors
    /// left behind": stops the chats Keel is sure about once they have been quiet for 10 minutes
    /// (`LeftBehindAutoStop.select`), never a likely one, each at most once. The confirm card's path: only stoppable
    /// targets (`StopPlan.stoppable`), and the stopper re-checks pid, start time, owner and name right before each
    /// SIGTERM, so a reused pid is never signalled. No Force quit follows: a chat that ignores SIGTERM stays listed for
    /// the person. Three seconds later the chats that ended are added to `leftBehindStopped` (memory only; no toast, no
    /// notification).
    func autoStopLeftBehind(_ chats: [LeftBehindSession], sessions: [AgentSession], enabled: Bool) {
        dispatchPrecondition(condition: .onQueue(workQueue))
        let work = leftBehindWork
        work.autoStopTried = LeftBehindAutoStop.prune(tried: work.autoStopTried,
                                                      liveKeys: Set(sessions.map { $0.sessionKey }))
        guard enabled else { return }
        let picked = LeftBehindAutoStop.select(chats, tried: work.autoStopTried)
        guard !picked.isEmpty else { return }
        for chat in picked { work.autoStopTried.insert(chat.key) }
        let ownPid = ProcessInfo.processInfo.processIdentifier
        actionQueue.async { [weak self] in
            guard let self = self else { return }
            var sent: [StopTarget] = []
            for chat in picked {
                sent += self.processStopper.terminate(StopPlan.stoppable(chat.targets, ownPid: ownPid))
            }
            guard !sent.isEmpty else { return }
            self.actionQueue.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self = self else { return }
                let alive = Set(self.processStopper.survivors(of: sent).map { $0.pid })
                let gone = sent.filter { !alive.contains($0.pid) }
                let goneRoots = Set(gone.map { ProcKey(pid: $0.pid, startSec: $0.startSec) })
                let ended = picked.filter { goneRoots.contains(ProcKey(pid: $0.pid, startSec: $0.startSec)) }
                let freed = gone.reduce(UInt64(0)) { $0 + $1.footprint }
                let hosts = ended.map { $0.host }
                DispatchQueue.main.async {
                    self.leftBehindStopped = self.leftBehindStopped.adding(count: ended.count, bytes: freed,
                                                                           hosts: hosts)
                    self.refreshSoon()
                }
            }
        }
    }

    /// Main thread. Settings > Memory > "Stop chats editors left behind".
    func setStopLeftBehindAutomatically(_ on: Bool) {
        updateConfig { $0.stopLeftBehindAutomatically = on }
    }

    /// Main thread. The left-behind chats of one editor, oldest first.
    func leftBehindChats(host: String) -> [LeftBehindSession] {
        leftBehind.filter { $0.host == host }
    }

    /// Main thread. The keys of every left-behind chat (the Now and Memory tabs leave these sessions out of their lists).
    var leftBehindKeys: Set<String> {
        Set(leftBehind.map { $0.key })
    }
}
