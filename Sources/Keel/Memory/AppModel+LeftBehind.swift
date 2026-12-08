// AppModel+LeftBehind.swift
// Layer: Features. Editor chats left behind: the Claude Code extension of Cursor or VS Code starts one agent per chat,
// and a new chat, a closed tab or Reload Window can leave the old one running with nothing to reach it. The pure rules
// are KeelCore `LeftBehindRules` (which sessions, how sure) and `LeftBehindText` (the words).
//
// Tick     tick -> evaluateLeftBehind (work queue: the quiet clocks, the newest hook event of each session, who Keel
//          holds, who runs a subagent) -> TickResult.leftBehind; their keys are left out of "Quiet for a while"
//          apply -> AppModel.leftBehind (main)
// Screens  Memory tab: one group per editor under "Left running by agents" (MemoryViewModel+LeftBehind.swift), out of
//          "AI agents" and the agents' part of the memory bar. Now tab: out of the session rows and the "N idle" count,
//          one folded line per editor, and the "Worth a look" line.
// Nothing is stopped here: the Memory tab's confirm card does that (AppModel.stopTargets).
import Foundation
import KeelCore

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
        // Cheap way out: no session in an editor's chat panel, nothing to judge (the usual case in a terminal).
        guard sessions.contains(where: { LeftBehindRules.isEditorChat($0) }) else { return [] }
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
        return LeftBehindRules.judge(
            sessions: sessions,
            quietSeconds: { session in
                IdleReportRules.sessionIdleSeconds(session, clock: quietClocks[session.sessionKey], now: now)
                    .map { TimeInterval($0) }
            },
            lastEventAt: { lastEvents[$0.sessionKey] },
            now: now, held: held, withSubagents: withSubagents)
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
