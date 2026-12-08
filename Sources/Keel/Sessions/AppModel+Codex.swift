// AppModel+Codex.swift
// Layer: Features. Works out what each running Codex session is doing from its rollout log.
// Codex has no hook events like Claude Code, so a session that waits for approval used to look
// idle (no CPU). The log says better: a command that was asked for and has no result yet is a
// command waiting for the user (CodexTurnRules has the exact rules).
//
// Codex writes a tool call to the log before it is approved or run (checked against the Codex source;
// see CodexTurnRules), which is what makes the "call without an output yet" rule possible.
//
// Two ways a session reaches its log:
//   - Codex without the background service (`--no-daemon` and a few other cases): the session's own
//     process holds the file open and starts the commands. CodexRolloutReader finds the file.
//   - Codex with the background service (the default for a terminal `codex`): the SERVICE holds the
//     file open and starts the commands; the terminal process does neither. CodexServiceIndex lists the
//     service's open files, CodexServiceRouting picks the services a session may be paired with (the daemon of
//     its CODEX_HOME, never an editor extension's or an app's own server when a daemon runs), CodexThreadMatcher
//     pairs them with the sessions, and the commands are
//     recognised by the two environment variables Codex gives each of them (CodexCommandProbe,
//     CodexCommandRules). When the pairing is only a guess, or the command cannot be told, the session
//     is shown as Working with a calm line and NO notification: a guess never becomes "Needs you".
//
// Privacy: the log holds prompts and outputs. CodexRolloutReader parses each line in memory and
// keeps five short fields (event type, payload type, call id, tool name, timestamp) plus, from a
// token_count line, four token counts (Session limits' per-conversation budget, and the usage-credits and
// token-burn readings with the file's last change time); the first line
// of a file gives the thread id, folder, start time and whether it is a sub-agent's. The probe keeps
// two environment values (CODEX_THREAD_ID, CODEX_TOOL_CALL_ID) and a folder per process. Nothing is
// stored, logged or sent anywhere.
//
// Runs on the work queue, once per tick; the reader only touches a file when it changed.
import Foundation
import KeelCore

private func codexKey(_ agent: AgentSession) -> ProcKey {
    ProcKey(pid: agent.pid, startSec: agent.startSec)
}

extension AppModel {

    /// What the rollout says for each Codex session, keyed like `SessionActivity.key`. A session
    /// without an entry (no file found, or nothing conclusive) falls back to the CPU rule.
    /// - services: the Codex background services of this tick (`ProcessReport.codexServices`).
    /// - keepProbed: processes the probe must not forget although no session or service lists them (the
    ///   roots of the service's command trees).
    /// Also records which session owns each conversation and which tool calls are still waiting for
    /// their output (`workThreadOwners`, `workPendingCalls`, `workBusyThreads`). Work queue only.
    func codexTurnVerdicts(agents: [AgentSession], services: [CodexServiceUsage], now: Date,
                           keepProbed: Set<ProcKey> = []) -> [String: CodexVerdict] {
        dispatchPrecondition(condition: .onQueue(workQueue))
        let sessions = agents.filter { $0.kind == .codex }
        var alive = Set<ProcKey>()
        for agent in sessions { alive.insert(codexKey(agent)) }
        codexCommandProbe.beginTick()

        // 1. Sessions that hold their rollout file themselves. The root may be a node wrapper; the
        //    native codex it starts holds the file (the request lists its agent processes).
        var ownFiles: [ProcKey: String] = [:]
        for agent in sessions {
            if let path = codexRollouts.ownOpenFile(codexRequest(agent), now: now) {
                ownFiles[codexKey(agent)] = path
            }
        }
        let claimed = Set(ownFiles.values)

        // 2. What the background services hold open. Looked at every 30 seconds, and at once for a
        //    session that has no conversation yet (asked once per session).
        let waiting = sessions.map { codexKey($0) }.filter { ownFiles[$0] == nil && codexAssignments[$0] == nil }
        let fresh = waiting.filter { !codexIndexAsked.contains($0) }
        codexIndexAsked.formUnion(fresh)
        codexIndexAsked = codexIndexAsked.filter { alive.contains($0) }
        codexServiceIndex.refresh(servers: services.map { $0.key }, now: now, force: !fresh.isEmpty)
        codexServiceThreadCounts = codexServiceIndex.openThreadCounts

        // 3. Pair the other sessions with the conversations of the services of their CODEX_HOME (~/.codex for a
        //    session without one, like the tick and the credits step). Only the terminal daemon (`--listen unix://`)
        //    serves terminal sessions: a server an editor extension or an app started holds that app's own chats.
        //    A home without a daemon offers all its services, as before (CodexServiceRouting).
        let defaultHome = paths.defaultCodexDir
        var threadsByServer: [Int32: [CodexThreadFile]] = [:]
        for service in services { threadsByServer[service.pid] = codexServiceIndex.threads(forServer: service.pid) }
        let routedClients = sessions.filter { ownFiles[codexKey($0)] == nil }.map { agent in
            CodexRoutedClient(client: CodexClient(key: codexKey(agent), cwd: agent.cwd, resumeId: agent.codexResumeId),
                              codexHome: agent.codexHome)
        }
        let routing = CodexServiceRouting.route(clients: routedClients, services: services, threads: threadsByServer,
                                                previous: codexAssignments, claimed: claimed, defaultHome: defaultHome)
        let assignments = routing.assignments
        let serviceOf = routing.serviceOf
        codexAssignments = assignments

        // 4. One verdict per session.
        var verdicts: [String: CodexVerdict] = [:]
        var owners: [String: String] = [:]
        var conversations: [String: CodexConversationFacts] = [:]
        var rolloutTimes: [String: Date] = [:]
        var pendingCalls = Set<String>()
        var busyThreads = Set<String>()
        for agent in sessions {
            let key = codexKey(agent)
            let sessionKey = agent.sessionKey
            let request = codexRequest(agent)
            var read: CodexRolloutRead?
            var observable = true
            var threadId: String?
            var probeKeys = agent.commandKeys

            if let path = ownFiles[key] {
                read = codexRollouts.read(request, now: now, pathHint: path)
                threadId = read?.threadId
            } else if let assignment = assignments[key] {
                read = codexRollouts.read(request, now: now, pathHint: assignment.path,
                                          hintConfidence: assignment.confidence)
                threadId = assignment.threadId
                observable = assignment.confidence != .guessed
                probeKeys = serviceOf[key]?.commandKeys ?? []
            } else if routing.daemonHomes.contains(CodexServiceRouting.homeKey(agent.codexHome, defaultHome: defaultHome)) {
                // The daemon has the conversation, but none could be paired with this session: say nothing
                // (the CPU rule decides) rather than guess.
                continue
            } else {
                // No daemon to ask: the last resort is a guess from the files in the session's folder, never one of
                // the chats an editor extension's or an app's Codex server holds.
                read = codexRollouts.read(request, now: now, excluding: routing.heldOutsideDaemons)
                observable = false
            }
            guard let found = read else { continue }
            if let id = threadId?.lowercased(), !id.isEmpty {
                owners[id] = sessionKey
            }
            if case .folderGuess = found.source { observable = false }
            // Session limits: the conversation and its token total, but ONLY when it is certain which
            // conversation belongs to this session (its own file, or a match that is anchored or exact).
            // A budget pause is written under this id, so a guess must never reach it.
            // The cumulative usage rides along for the token-burn weight, and the file's last change says when those
            // numbers were true (usage credits and token burn, Usage/AppModel+Spend.swift).
            if observable, let id = threadId?.lowercased(), !id.isEmpty {
                conversations[sessionKey] = CodexConversationFacts(threadId: id, tokens: found.conversationTokens,
                                                                   usage: found.conversationUsage)
                rolloutTimes[sessionKey] = found.modified
            }
            // A file nobody has written since this process started is from an earlier run (a resumed
            // session reopens its old file, and a kill during an approval leaves a call without an
            // output in it). It says nothing about this process yet: the CPU rule decides.
            guard CodexTurnRules.fileCoversProcess(modified: found.modified, startSec: agent.startSec) else { continue }
            let pendingHere = CodexTurnRules.pendingCallIds(events: found.events)
            pendingCalls.formUnion(pendingHere)
            // A conversation with a call still waiting (for example `write_stdin` polling a command that
            // exec_command started earlier) is using its commands right now.
            if !pendingHere.isEmpty, let id = threadId?.lowercased(), !id.isEmpty { busyThreads.insert(id) }

            // Is the command of the waiting call running? Asked only if a call that could be an approval
            // is waiting, and answered from the two environment variables Codex gives its commands.
            let probe = codexCommandProbe
            let keys = probeKeys
            let thread = threadId
            let folder = agent.cwd
            let command: (CodexPendingCall) -> CodexCommandState = { call in
                CodexCommandRules.state(call: call, threadId: thread, sessionCwd: folder, procs: probe.probe(keys))
            }
            // The old fallback inputs: a command the agent started for the waiting call, not a server
            // that has been running for hours.
            let newestChildStart = agent.newestCommandChildStart.map { Date(timeIntervalSince1970: TimeInterval($0)) }
            let verdict = CodexTurnRules.evaluate(events: found.events, hasRunningChild: agent.commandChildren > 0,
                                                  fileModified: found.modified, now: now,
                                                  newestChildStart: newestChildStart,
                                                  command: command, observable: observable,
                                                  priorBoundary: found.carriedBoundary)
            if let result = verdict {
                verdicts[sessionKey] = result
            }
        }

        // Forget what belongs to sessions and processes that are gone.
        codexRollouts.prune(alive: alive)
        var liveProcs = Set<ProcKey>()
        for agent in agents { liveProcs.formUnion(agent.commandKeys) }
        for service in services { liveProcs.formUnion(service.commandKeys) }
        liveProcs.formUnion(keepProbed)
        codexCommandProbe.prune(alive: liveProcs)
        workThreadOwners = owners
        workCodexConversations = conversations
        workCodexRolloutTimes = rolloutTimes
        workPendingCalls = pendingCalls
        workBusyThreads = busyThreads
        return verdicts
    }

    // MARK: - The command trees of the Codex background service

    /// The roots of the command trees in this report (one per direct child of the service).
    func serviceTreeRootKeys(_ report: ProcessReport) -> Set<ProcKey> {
        var keys = Set<ProcKey>()
        for usage in report.aiApps + report.otherApps {
            for tree in usage.trees { keys.insert(tree.key) }
        }
        return keys
    }

    /// Fills in, for each tree, the conversation and tool call that started it and its folder (read once
    /// from the root command's CODEX_THREAD_ID, CODEX_TOOL_CALL_ID and working folder; no other value),
    /// and whether a running Codex call waits for it. Work queue only.
    func attachServiceTreeFacts(to report: inout ProcessReport) {
        let roots = serviceTreeRootKeys(report).sorted { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }
        guard !roots.isEmpty else { return }
        var byKey: [ProcKey: CodexProbedProc] = [:]
        for probed in codexCommandProbe.probe(roots) { byKey[probed.key] = probed }
        let pending = workPendingCalls
        let busy = workBusyThreads
        for index in report.aiApps.indices where !report.aiApps[index].trees.isEmpty {
            report.aiApps[index].trees = CommandTreeRules.applyFacts(
                to: report.aiApps[index].trees, probes: byKey, pendingCallIds: pending, busyThreads: busy)
        }
        for index in report.otherApps.indices where !report.otherApps[index].trees.isEmpty {
            report.otherApps[index].trees = CommandTreeRules.applyFacts(
                to: report.otherApps[index].trees, probes: byKey, pendingCallIds: pending, busyThreads: busy)
        }
    }

    /// The idle command trees as "Idle for a while" candidates.
    func serviceQuietProcesses(_ report: ProcessReport, thresholdSeconds: TimeInterval) -> [QuietProcess] {
        var trees: [CommandTree] = []
        for usage in report.aiApps + report.otherApps { trees.append(contentsOf: usage.trees) }
        return CommandTreeRules.quietProcesses(trees, thresholdSeconds: thresholdSeconds)
    }

    /// The Memory tab ids of the trees ("tree:<pid>:<start>").
    func serviceTreeIds(_ report: ProcessReport) -> [String] {
        var ids: [String] = []
        for usage in report.aiApps + report.otherApps {
            for tree in usage.trees { ids.append(tree.viewId) }
        }
        return ids
    }

    private func codexRequest(_ agent: AgentSession) -> CodexRolloutRequest {
        CodexRolloutRequest(pid: agent.pid, startSec: agent.startSec, cwd: agent.cwd,
                            codexHome: agent.codexHome, filePids: agent.agentPids)
    }
}
