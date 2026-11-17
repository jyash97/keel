# Flow: Codex "Needs you"

A terminal `codex` talks to the shared background service (`codex app-server --listen unix://`), which
runs the conversation, holds the rollout file open and starts the commands. Codex without the service
(`--no-daemon`, older builds) does all of that in the session's own process. The flow handles both:

```
 AppModel.codexTurnVerdicts(agents, services, now)       (workQueue, Codex sessions only)
   1. own file:  CodexRolloutReader.ownOpenFile(request)   the .jsonl under a `sessions` folder that the
        root process or one of the agent processes below it (AgentSession.agentPids, at most 8 in all: an
        npm Codex is a node wrapper over the native `codex`; the Homebrew cask installs the binary as
        `codex-<arch>-apple-darwin` under Caskroom/codex, which the classifier knows too) has open
        (libproc), at most every 30 s;
        sub-agent files are skipped, the most recently written of the rest wins
   2. service:   CodexServiceIndex.refresh(servers)         what each service has open (every 30 s, and
        at once for a session with no conversation yet); the first line of each NEW rollout (<= 256 KB)
        gives CodexRolloutMeta: thread id, folder, start time, sub-agent?, forked-from
   3. match:     CodexThreadMatcher.match(clients, threads, previous, claimed) for the sessions whose
        CODEX_HOME is the service's: kept > /new (the only session of its folder follows a newer
        conversation) > exact (`codex resume|fork <id>`) > anchored (created -5 s to +300 s around the
        session start, same folder) > guessed (one session, one unclaimed conversation, written to since
        the start). Every conversation goes to at most one session.
   4. read:      CodexRolloutReader.read(request, pathHint:, hintConfidence:) -> events + source
        (.ownFile / .service(confidence) / .folderGuess). With no service to ask, the last resort is
        one guess from the files of the last 3 day folders (.folderGuess). With a service and no match
        there is no opinion (the CPU rule decides). Read the last 64 KB when size or date changed; each
        line -> CodexEventExtractor -> CodexEvent (type, payload type, call id, tool name, timestamp;
        nothing else exists in the struct)
   a file nobody wrote since the process started is from an earlier run: no opinion (CPU rule)
   5. command:   only for a waiting call that could be an approval, ONCE: CodexCommandProbe.probe(keys)
        reads CODEX_THREAD_ID and CODEX_TOOL_CALL_ID (ProcArgsParser keepEnv) and the folder of the
        processes below the session (or below the service, for a daemon session), once per process,
        at most 64 new per tick; CodexCommandRules.state(call, threadId, sessionCwd, procs) answers
        .running (a process carries the call's id; for write_stdin the conversation's id) /
        .notStarted (everything that started since the call is somebody else's, or nothing started) /
        .unknown (a process that started since could not be told apart)
   CodexTurnRules.evaluate(events, hasRunningChild, fileModified, now, newestChildStart,
                           command: <the closure above>, observable: <confidence is not a guess>)
     a call without an output (matched by call_id; a call without an id is not tracked):
       - request_user_input / request_permissions: the model asks you -> Needs you after 3 s,
         "Waiting for your answer"; request_user_input is a question (CodexVerdict.asksQuestion), so the
         banner reads "Codex in <folder> is asking you a question"
       - Codex's own waiting tools (wait_agent, spawn_agent, update_plan, view_image, sleep ...):
         Working, whatever the time
       - can ask for approval (function_call shell / shell_command / exec_command / local_shell /
         container.exec / apply_patch / write_stdin, local_shell_call, custom_tool_call apply_patch):
         .running -> Working "Running a command"; .notStarted and observable and the file quiet for 3 s ->
         Needs you ("Waiting for approval to run a command" / "... to apply changes"); .unknown, or not
         observable (the conversation is a guess) -> Working, and after 30 s of quiet the same state with
         "Running a command or waiting for approval". Never Needs you when it cannot be told.
       - any other tool (MCP ...): Working, then after 30 s the same state with
         "Waiting on <tool> · may need approval". Never Needs you, so never a notification.
       - web_search_call / image_generation_call / tool_search_call: never pending
     task_complete / turn_complete is the last real event -> Idle, "Finished · your turn" (only this
       ends a turn; messages and reasoning after it do not hide it, a lone agent_message is not an end)
     a turn is open (task_started / user_message) and the file changed in the last 15 min -> Working
       (the opening event may be older than the 64 KB tail: the reader looks back, at most 1 MB, for the
       newest turn boundary and passes it as priorBoundary, so a long turn does not flicker to Idle)
     a call Keel cannot classify that has waited over 10 min still reads Working but does not count as
       work (CodexVerdict.countsAsWork false), so Agent Awake can let go before its 4 h cap
     a write in the last 10 s -> Working; otherwise no opinion (the CPU rule decides)
     task_started / user_message / task_complete / turn_aborted void older calls
        │ [String: CodexVerdict] keyed like SessionActivity.key
        ▼
 SessionAssembler.assemble(... codexVerdicts:)  → status, statusNote, statusToken (the call id), finishedToken
        ▼
 AppModel.apply → AgentNoticeRules: one "needs you" per statusToken; "finished" (Settings, off by default)
                  when an Idle session carries a finishedToken that is new (once per turn, at most every
                  2 minutes per session; the token is recorded on every refresh)
```

The report side: `ReportBuilder` cuts every agent tree at the service (`descendants(stopAt:)`), so a
session's members and "Stop this session" targets never include the service or what it started, and
builds one `CodexServiceUsage` per server (memory of the server, its updater and everything below it, the
identities of its live children for the probe, `inUse`, open conversations). The service is listed in
"AI apps" ("Codex background service", or inside the Codex app's group), always carried, so the
top-5 rule of the other apps cannot hide it; its row has no stop action while it is in use.

Why "inferred": the Codex source (`codex-rs/core/src/stream_events_utils.rs`, `codex-rs/rollout/src/{policy,recorder}.rs`) writes a tool call to the rollout when the model emits it, before approval, and flushes every write; it never writes the approval request itself. So a call with no output yet, no command process started for it and a quiet file is the best signal there is. The assumptions this rests on are checked by hand: [Manual tests](../MANUAL_TESTS.md#codex-sessions).
