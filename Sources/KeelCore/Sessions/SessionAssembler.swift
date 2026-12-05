// SessionAssembler.swift
// Layer: KeelCore / Sessions / rules (pure).
// Joins process-scan sessions with Claude Code hook events and status-line snapshots to fill in
// status and context percentage.
//
// Matching an event to a session:
//   - Events carry the pids of the Claude process that ran the hook script. If an event has
//     pids, it belongs only to the session whose process tree contains one of them. This keeps
//     two sessions in the same folder apart.
//   - Events from older scripts have no pids. They are matched by folder + profile, and only
//     when exactly one session runs in that folder for that profile (otherwise it is ambiguous
//     and the CPU fallback is used).
import Foundation

public enum SessionAssembler {
    /// - lastBusy: from `SessionActivity.update`, keyed by `SessionActivity.key`.
    /// - lastTurnBusy: the same, built from `turnCpuPercent`; used while the newest hook event says
    ///   a turn is running (prompt submitted or a tool used).
    /// - codexVerdicts: for Codex sessions, what the rollout log says (see CodexTurnRules), keyed
    ///   like `SessionActivity.key`. A Codex session without an entry uses the CPU rule.
    /// - codexConversations: for Codex sessions whose conversation is certain, its thread id and
    ///   token total, keyed like `SessionActivity.key` (see AppModel+Codex).
    public static func assemble(agents: [AgentSession], statuses: [StatusSnapshot], events: [SessionEvent],
                                defaultConfigDir: String, lastBusy: [String: Date] = [:],
                                lastTurnBusy: [String: Date] = [:],
                                codexVerdicts: [String: CodexVerdict] = [:],
                                codexConversations: [String: CodexConversationFacts] = [:],
                                now: Date) -> [AgentSession] {
        // How many Claude sessions share each folder + profile (for the no-pid fallback).
        var folderCount: [String: Int] = [:]
        for agent in agents where agent.kind == .claudeCode {
            if let cwd = agent.cwd { folderCount[folderKey(cwd, agent.configDir ?? defaultConfigDir), default: 0] += 1 }
        }

        return agents.map { agent -> AgentSession in
            var session = agent
            let started = Date(timeIntervalSince1970: TimeInterval(agent.startSec))
            var event: SessionEvent?
            var snapshot: StatusSnapshot?

            // Hooks and the status line only exist for Claude Code.
            if agent.kind == .claudeCode {
                var treePids = Set(agent.members.map { $0.pid })
                treePids.insert(agent.pid)
                let profile = agent.configDir ?? defaultConfigDir
                let uniqueInFolder = agent.cwd.map { folderCount[folderKey($0, profile)] == 1 } ?? false

                func belongs(pids: [Int32], cwd: String?, configDir: String?) -> Bool {
                    if !pids.isEmpty { return pids.contains(where: { treePids.contains($0) }) }
                    guard uniqueInFolder, let mine = agent.cwd else { return false }
                    return cwd == mine && sameProfile(configDir, profile, defaultConfigDir)
                }
                event = events
                    .filter { belongs(pids: $0.pids, cwd: $0.cwd, configDir: $0.configDir) }
                    .max { $0.time < $1.time }
                snapshot = statuses
                    .filter { belongs(pids: $0.pids, cwd: $0.cwd, configDir: $0.configDir) }
                    .max { $0.capturedAt < $1.capturedAt }
            }
            let busyKey = agent.sessionKey
            // The newest event, only when it belongs to this process (an older one is from an earlier session in
            // the same folder; the resolver ignores it too).
            let current: SessionEvent? = event.flatMap { $0.time >= started ? $0 : nil }
            // While a hook event says a turn is running, every non-MCP process in the tree counts, however
            // old (a long tool); otherwise the stricter work CPU (root + young helpers) decides.
            // See AgentSession.workCpuPercent / turnCpuPercent.
            let inTurn = current.map { SessionStateResolver.turnEvents.contains($0.name) } ?? false
            let cpu = inTurn ? agent.turnCpuPercent : agent.workCpuPercent
            let busy = inTurn ? lastTurnBusy[busyKey] : lastBusy[busyKey]
            // A "Needs you" prompt that was approved fires no hook of its own. If something started
            // after the prompt, the user answered it (see toolStartedAfterPrompt).
            // A question (AskUserQuestion) is never "approved" this way: answering it fires PostToolUse.
            var approved = false
            if let latest = current, SessionStateResolver.isApprovablePrompt(latest) {
                approved = toolStartedAfterPrompt(agent: agent, promptTime: latest.time,
                                                  lastTurnBusy: lastTurnBusy[busyKey], now: now)
            }
            let resolved = SessionStateResolver.resolveDetailed(event: event, processStart: started,
                                                                cpuPercent: cpu, lastBusy: busy,
                                                                toolStartedAfterPrompt: approved, now: now)
            session.status = resolved.status
            session.statusSince = resolved.since
            // Needs you from a hook event that is a question: the notification says so.
            if resolved.status.isNeedsYou, let latest = current {
                session.asksQuestion = SessionStateResolver.isQuestion(latest)
            }
            session.contextPercent = snapshot?.contextPercent
            // The model name the status line reported (Claude Code only; Codex has no status line).
            if let name = snapshot?.model, !name.isEmpty { session.model = name }
            // Session limits: the conversation and what it has cost so far.
            if let snap = snapshot {
                session.conversationId = snap.sessionId
                session.conversationAmount = snap.costUSD
            }

            // Claude Code: a Stop hook that ended the turn names it, so "finished" is sent once.
            if let latest = event, latest.name == "Stop", resolved.status == SessionStatus.idle,
               resolved.since != nil {
                session.finishedToken = "stop:\(Int(latest.time.timeIntervalSince1970))"
            }
            // Codex: the conversation and its token total, when the rollout certainly belongs to the session.
            if agent.kind == .codex, let facts = codexConversations[busyKey] {
                session.conversationId = facts.threadId
                session.conversationAmount = facts.tokens.map { Double($0) }
            }
            // Codex: the rollout log, when it said something. Its Needs you has no hook time, so the
            // waiting call's id names the event (statusToken).
            if agent.kind == .codex, let verdict = codexVerdicts[busyKey] {
                session.status = verdict.status
                session.statusSince = nil
                session.statusNote = verdict.note
                session.statusToken = verdict.callId
                session.finishedToken = verdict.finishedToken
                session.countsAsWork = verdict.countsAsWork
                session.asksQuestion = verdict.status.isNeedsYou && verdict.asksQuestion
            }
            return session
        }
    }

    /// True when a prompt (the newest hook event, a Notification that is not "idle") has been answered
    /// and the approved tool is running. Claude Code sends no hook when the user approves; the next
    /// event, PostToolUse, only comes when the tool FINISHES. Two signs, either is enough:
    ///   (a) a process of the session's tree, other than the root, an MCP server or Keel's own hook
    ///       and status line scripts, started at least `approvalMargin` seconds after the prompt and
    ///       is alive now (the approved Bash command's shell). A server that was already running
    ///       before the prompt cannot match, because it started earlier;
    ///   (b) the turn CPU was above the threshold after the prompt, and within `quietHold` of now.
    ///       A CPU sample is the average since the previous one (up to `cpuSampleWindow` with the panel
    ///       closed), so a sample taken shortly after the prompt mostly measures the work that SHOWED it
    ///       (the model's answer, the hooks). Only a sample whose whole window lies after the prompt counts.
    /// A denied prompt starts nothing, so the session stays "Needs you" as before.
    static func toolStartedAfterPrompt(agent: AgentSession, promptTime: Date, lastTurnBusy: Date?,
                                       now: Date) -> Bool {
        let after = promptTime.timeIntervalSince1970 + SessionStateResolver.approvalMargin
        func isKeelScript(_ text: String) -> Bool { MigrationRules.isKeelScriptCommand(text) }
        for member in agent.members {
            if member.pid == agent.pid || member.isSessionRoot || member.tag == .mcp || member.isZombie { continue }
            if isKeelScript(member.name) || isKeelScript(member.displayName) || isKeelScript(member.shortCommand) { continue }
            if Double(member.startSec) >= after { return true }
        }
        for target in agent.hiddenTargets {
            // A hidden target's `detail` is its tag label ("MCP server", "Helper" ...).
            if target.pid == agent.pid || target.isZombie || target.detail == MemberTag.mcp.label { continue }
            if isKeelScript(target.name) || isKeelScript(target.displayName) { continue }
            if Double(target.startSec) >= after { return true }
        }
        if let busy = lastTurnBusy,
           busy.timeIntervalSince1970 >= after + cpuSampleWindow,
           now.timeIntervalSince(busy) <= SessionStateResolver.quietHold {
            return true
        }
        return false
    }

    /// The longest a CPU sample can reach back: the tick rhythm with the panel closed (15 s) plus the
    /// timer's leeway (2 s). See `AppModel.TickRhythm`.
    static let cpuSampleWindow: TimeInterval = 17

    private static func folderKey(_ cwd: String, _ profile: String) -> String { ProfileDiscovery.matchKey(profile) + "\u{0}" + cwd }

    /// True when the event's folder is the agent's. Two spellings of one folder ("/a/b/", "/a//b") match
    /// (`ProfileDiscovery.matchKey`, the same rule as account matching).
    static func sameProfile(_ eventDir: String?, _ agentDir: String, _ defaultDir: String) -> Bool {
        let e = (eventDir ?? "").isEmpty ? defaultDir : (eventDir ?? defaultDir)
        return ProfileDiscovery.matchKey(e) == ProfileDiscovery.matchKey(agentDir)
    }
}
