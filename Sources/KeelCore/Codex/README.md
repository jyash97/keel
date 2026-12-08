# Codex (KeelCore side)

This folder answers one question for every running OpenAI Codex session: **is it working, finished, or
waiting for you to approve something?** Claude Code can tell Keel with hooks; Codex cannot, so Keel
reads Codex's own session log (the "rollout" file) and infers the answer. The code finds the right log
for each terminal session, reads the last few events, and applies a small set of rules. It has no UI.
The store side that calls it every tick is `Sources/Keel/Sessions/AppModel+Codex.swift`; the status
it feeds is assembled in `Sources/KeelCore/Sessions/` (`SessionAssembler`); the usage bars for Codex
are in `Sources/KeelCore/Usage/`.

**Flow:** how the data moves, step by step: [Codex "Needs you"](../../../docs/flows/codex-needs-you.md).

Written for a senior React/TypeScript developer who is new to Swift. No file here imports SwiftUI or
AppKit.

## What, why, how

**What the user sees.** A Codex row on the Now tab shows Working, Idle ("Finished · your turn") or
Needs you with one of these lines: "Waiting for approval to run a command", "Waiting for approval to
apply changes", "Waiting for your answer". When Keel cannot be sure it shows Working with a calm line
("Running a command or waiting for approval", or "Waiting on <tool> · may need approval") and sends no
notification.

**Why.** Before this folder a Codex session waiting for approval looked idle (no CPU) and nobody was
told. The log says better: Codex writes a tool call to the log the moment the model emits it, before
it is approved or run (checked against the Codex source), and every write is flushed. A call with no
output yet is a command waiting, or running. Decisions (from `docs/DECISIONS.md` and the code comments):

- *A guess never becomes Needs you.* "Needs you" and its notification need a conversation found for
  certain and a command known not to be running. Anything else is Working.
- *Five short fields per line, nothing else.* The log holds prompts, command arguments and outputs.
  `CodexEvent` has exactly five fields (event type, payload type, call id, tool name, timestamp, each
  cut to 80 characters), so there is no place to keep anything else. Lines are parsed in memory and
  dropped.
- *Environment ids, not guesses, tell whether a command runs.* Codex gives every command it starts two
  environment variables, `CODEX_THREAD_ID` and `CODEX_TOOL_CALL_ID`. Keel reads only those.
- *The background service is a boundary.* A plain terminal `codex` talks to a shared
  `codex app-server --listen unix://` process, which holds the log open and starts the commands.
  Keel asks the service which files it holds and pairs them with sessions. Only that daemon serves terminal
  sessions: Codex for Cursor / VS Code and the Codex and ChatGPT apps start a `codex app-server` of their own over
  stdio (no `--listen unix://`) for their own chats, and while a daemon runs for a CODEX_HOME a terminal session
  of that home is never paired with those (`CodexServiceRouting`).
- *Stable and cheap.* Nothing is read on a timer of its own; the tick drives it, files are read only
  when they changed, and everything is pruned when a session ends.

**How (per tick, work queue).**

```
sessions = running Codex agents                                (ProcessScanner / ReportBuilder)
1. own file?     CodexRolloutReader.ownOpenFile   the session's own process holds the rollout open
                 (libproc, PROC_PIDLISTFDS; at most 8 processes of its tree; looked up when unknown
                 and then at most every 30 s)  -> read it directly
2. service?      CodexServiceIndex.refresh   what each background service holds open
                 (every 30 s, or at once for a session with no conversation yet; head of each NEW
                 file read once through CodexRolloutMetaReader -> CodexRolloutMeta)
3. pairing       CodexServiceRouting.route  the daemons of the session's CODEX_HOME (every service of a home
                 that has no daemon), then
                 CodexThreadMatcher.match   kept > /new > exact > anchored > guessed
                 -> CodexAssignment { path, threadId, confidence }
4. read          CodexRolloutReader.read(request, pathHint, hintConfidence)
                 last 64 KB, only when size or date changed -> [CodexEvent] + carried turn boundary
5. command?      only if a call that could be an approval waits:
                 CodexCommandProbe.probe(keys)  -> [CodexProbedProc] (env ids + folder, once per process)
                 CodexCommandRules.state(call, threadId, sessionCwd, procs) -> running | notStarted | unknown
6. verdict       CodexTurnRules.evaluate(events, hasRunningChild, fileModified, now, command, observable,
                 priorBoundary) -> CodexVerdict? (nil = no answer, the CPU rule decides)
```

In React terms: this is a small data pipeline, `useRollout(session)` returning a verdict. Steps 1 to 3
are the "which resource is mine?" lookup (like finding the right WebSocket channel for a component),
step 4 a tail-the-log subscription, steps 5 and 6 a pure reducer with explicit "I don't know" outputs.

## The rules (CodexTurnRules, first match wins)

1. A call with no output yet (its call id has no `function_call_output` / `custom_tool_call_output`):
   - A tool that asks the user (`request_user_input`, `request_permissions`,
     `request_plugin_install`): Working for 3 seconds, then Needs you, "Waiting for your answer".
     `request_user_input` is a question (`CodexVerdict.asksQuestion`): its banner reads "Codex in
     <folder> is asking you a question".
   - A Codex-internal tool that waits on something else (`wait_agent`, `spawn_agent`, `sleep`,
     `update_plan`, `view_image` ...): Working however long it takes.
   - A call that can ask for approval (shell, `exec_command`, `local_shell`, `container.exec`,
     `apply_patch`, `write_stdin`): if its command is running, Working "Running a command". If it is
     not started, the conversation is certain and the file has been quiet for 3 seconds, Needs you
     (run or patch wording). If the file changed a moment ago, Working. If it cannot be told, Working,
     then after 30 quiet seconds the calm line, never Needs you.
   - Any other tool (an MCP tool): Working; after 30 quiet seconds "Waiting on <tool> · may need
     approval". Never Needs you.
2. The turn ended (`task_complete` / `turn_complete`): Idle, "Finished · your turn". A lone
   `agent_message` is not an end.
3. A turn is open (`task_started`, `turn_started`, `user_message`) and the file changed in the last 15
   minutes: Working. A model can think a long time without writing.
4. The file changed in the last 10 seconds: Working.
5. Otherwise: no answer; the caller uses the CPU rule.

A new turn, an interrupted turn (`turn_aborted`) or a finished one voids earlier calls, so a call that
never got an output (Esc pressed) does not look like an approval prompt for ever. A file nobody has
written since the process started belongs to an earlier run (`fileCoversProcess`) and says nothing.

## What the service started (command trees)

The shared Codex helper (background service) (`codex app-server`) starts the commands and MCP servers of every terminal
session, so its memory group would be a pile of "Process" rows. `ReportBuilder` hands the group's
processes to `CommandTreeBuilder` (`ReportBuilder.commandTrees`), which makes **one `CommandTree` per
direct child of the service** (`npm run dev` -> node -> next-server is one tree), sorted by the root's start
time and pid:

- the kind label: an MCP server is an MCP server; the root's own kind wins when it is specific (`npm run dev`
  is a dev server, `npm install` / `pnpm install` / `yarn` / `bun install` / `pip install` / `uv add|sync` is
  "Package install", `vitest` a test runner), whatever helpers run below it; otherwise the strongest kind
  among the processes (a dev server beats the `npm` script that started it). esbuild's `--service` helper
  is skipped, because it runs under vite, vitest, tsx and most build tools and says nothing about the
  command. With no kind the word is "Command";
- the port is the listening port of any process in the tree (`LeftoverEngine.listenPorts`, from
  `SocketInspector`, which now also looks at the processes below the service, 80 at most per look);
- the idle time is the shortest per-process time without CPU (1% or more) of `LeftoverEngine.serviceActivity`
  (nil when any process has no clock yet); `networkQuietSeconds` is how long the number of established
  connections of its processes has not changed (libproc has no byte counts);
- **facts from the root command** (`CommandTreeRules.applyFacts`, run on the work queue after the turn
  verdicts): `CODEX_THREAD_ID` (who started it), `CODEX_TOOL_CALL_ID` and the folder, read once through
  `CodexCommandProbe` (the same two names as above, nothing else), `factsRead` (the environment was read),
  and `runsCall` when the tool call id is a call without an output yet (`CodexTurnRules.pendingCallIds`) or
  the conversation has any such call (`busyThreads`: `write_stdin` polls a command that `exec_command`
  started earlier, with other call ids).
- **who started it** (checked against the Codex source): a model command (`exec_command`) carries both
  `CODEX_THREAD_ID` and `CODEX_TOOL_CALL_ID`; a user `!cmd` carries only the thread id; an MCP server from the
  config starts with a cleared environment and carries neither, and neither does the code-mode host. So
  `isToolCommand` (the call id was read) is the only sign of "a Codex task ran this", `isServiceOwned` (an
  MCP server, or a read root with neither id) is "the service started this itself" (kind word "Codex
  helper", never idle, never in bulk), and an unreadable environment (budget, permission) is neither.

`CommandTreeRules` (pure) also holds the rules the Memory tab shows: **idle** (no CPU for the idle
threshold), **possibly stuck** (a package install with no CPU and no change in connections for more than 30
minutes: "Possibly stuck: no CPU or network for 4 h"), **the idle list** (`idleTrees`: idle, not
service-owned, not `runsCall`, something stoppable; the service and its updater are never in a tree; it feeds
"Quiet for a while"), **the bulk-stop list** (`bulkTrees`, stricter: also started by a Codex tool call, with
nothing protected inside (`isFullyStoppable`), and only idle dev servers and installs that look stuck),
`bulkLabel` ("Stop 3 idle dev servers · 9.6 GB", "Stop 1 stuck install · 96 MB", "Stop 3 idle dev servers and 1
stuck install · 9.7 GB"), the header breakdown (`CodexServiceBreakdown.line` and `mostlyWord`),
`CodexStartedBy.text` ("Started by Codex in dunder · Fix login", or "Started by Codex · thread 019abcde…", the
first eight characters of the id) and `quietProcesses`, which turns idle trees into "Quiet for a while"
candidates. Nothing here stops anything; the stop is the usual `StopPlan` path after a confirm card, and the
Memory tab looks the trees up again in the current report when the card is answered.

## Pairing a session with a conversation (CodexThreadMatcher)

From most to least certain, the first that applies wins for each session:

1. **kept** the session already had a conversation and the service still holds it;
2. **/new** the session is the only one of this service in its folder and a newer conversation
   appeared: it moved on;
3. **exact** `codex resume <id>` or `codex fork <id>` names it;
4. **anchored** created 5 seconds before to 300 seconds after the session started, in its folder;
5. **guessed** one session without a conversation and one unclaimed conversation in a folder, written
   to since the session started.

A conversation goes to at most one session. A sub-agent's conversation, and one a session holds in its
own process, is never offered. The confidence travels with the assignment, and `guessed` makes the
rules treat the session as "cannot tell".

**Which service's conversations are offered (CodexServiceRouting).** Several servers can share one CODEX_HOME: the
terminal daemon (`codex app-server --listen unix://...`, `ProcInfo.codexListensUnix`, `CodexServiceUsage.isDaemon`)
and a server an editor extension or an app started over stdio for its own chats. Terminal sessions of a home are
offered the conversations of that home's daemons only (merged, oldest daemon first). The old rule let the OLDEST
service of a home take every terminal session, so with Cursor's extension started before the daemon, terminal rows
were paired with the extension's chats and read Idle. A home with no daemon keeps the old behaviour: all its
services are offered. A session left unpaired in a home with a daemon gets no guess (the CPU rule decides); elsewhere
the folder guess never picks a conversation a non-daemon server holds (`CodexRolloutReader.read(excluding:)`).

The Codex and ChatGPT apps ship their `codex` in `<App>.app/Contents/Resources/`. That one program inside a bundle
has its arguments and CODEX_HOME read (`ProcessClassifier.isBundledCodex`), and it is a Codex service only when it
runs `app-server`; it stays listed in its app's Memory group. Chats in the extensions and apps get no Now row of
their own (yet); their open conversations do count for which folder the Codex limits are read from
(`AccountRules.runningCodexHomes(serviceHomes:)`).

## Files in reading order

| File | What it is |
| --- | --- |
| `CodexTurnRules.swift` | `CodexEvent` (the five kept fields), `CodexVerdict` (status, note, the waiting call's id, finished token, counts-as-work), and the rules above with all their constants (3 s, 10 s, 30 s, 15 min, 400 events kept, the note strings, the sets of tool names that ask, never ask, or can need approval). Also timestamp parsing. Pure. |
| `CodexCommandRules.swift` | Pure: `CodexCommandState` and the decision "is the command of this waiting call running?" from `CodexProbedProc` values: running if a process carries the call's id (for `write_stdin`, the conversation's id); not started only if every process that started since the call can be told apart (2 s slack); otherwise unknown. |
| `CodexRolloutMeta.swift` | Pure: the facts of a rollout's first line (`session_meta`): thread id, folder, start time, sub-agent or not (four ways to say so), fork source; the file-name format `rollout-YYYY-MM-DDTHH-MM-SS-<id>.jsonl` (local time) as fallback. Nothing else of the line survives. |
| `CodexThreadMatcher.swift` | Pure: the five pairing rules above. Types: `CodexClient`, `CodexThreadFile`, `CodexAssignment`, `CodexMatchConfidence`. |
| `CodexRolloutMetaReader.swift` | Reads at most 256 KB from the start of a file and hands the first line to `CodexRolloutMeta`. |
| `CodexRolloutReader.swift` | Finds a session's own open rollout (libproc), or the folder guess, or reads a given path; tail of 64 KB when size or date changed; carries the newest turn boundary name across reads (earlier 64 KB chunks, 1 MB at most, are searched as plain text when the window lost it); sub-agent files skipped; caches per session and prunes ended ones. Result: `CodexRolloutRead` (events, modified, thread id, source, carried boundary, and since v0.7.0 `conversationTokens`). |
| `CodexTokenUsage.swift` | For Session limits: `CodexTokenUsage` (input, cached input, output, total from a `token_count` line's `info.total_token_usage`; `blended` = input minus cached plus output, a missing cached count is 0, only `total_tokens` is used when that is all there is, `info: null` gives nothing; `weight` = new input + 0.05 x cached + 5 x output, for the token-burn rules in `Usage/BurnRules`) and `CodexConversationFacts` (thread id + tokens + the cumulative `usage`). `CodexTokenAccumulator`: a total that FALLS is a reset, not less use. When a conversation overflows its context window Codex rewrites `total_token_usage` to {total_tokens: window, everything else 0}; the accumulator keeps the totals before the drop as a base and adds the new ones on top, so the budget amount never goes backwards. The reader feeds it every token_count line once, in file order (lines are told apart by the offset where they end; another file, or a file that shrank, starts again). Parsed from the tail Keel already reads: four numbers are kept, no text. |
| `CodexCommandProbe.swift` | Reads `CODEX_THREAD_ID` and `CODEX_TOOL_CALL_ID` (values cut to 80 characters) and the folder for processes below a session or service, once per process, at most 64 new per tick; a failed read is retried; forgets ended processes. |
| `CommandTree.swift` | `CommandTree` (one command the service started and everything below it: kind, port, size, idle and network-quiet times, member rows, thread id, tool call id, folder, `runsCall`, `factsRead`, `isServiceOwned`, `isToolCommand`) and `ProcessActivity` (per-process idle and network-quiet seconds). |
| `CommandTreeBuilder.swift` | `ReportBuilder.commandTrees`: groups the service's processes into trees, finds the root and service of each process, chooses the tree's kind. |
| `CommandTreeRules.swift` | Pure: idle, possibly stuck, the idle list and the stricter bulk-stop list (`bulkTrees`) and its label, the confirm line, `tildePath`, `applyFacts`, `quietProcesses`; `CodexServiceBreakdown` (the header line, "mostly dev servers"); `CodexSessionLabel` and `CodexStartedBy`. |
| `CodexServiceRouting.swift` | Pure: which services a terminal session may be paired with (`servicesServing`: the daemons of its home, else every service of that home), `route` (runs `CodexThreadMatcher` per home and says which service holds each match), `daemonHomes`, `pathsHeldOutsideDaemons` and `homeKey`. Types: `CodexRoutedClient`, `CodexRouting`. |
| `CodexServiceIndex.swift` | Which rollout files each background service holds open (libproc, every 30 s or on demand, at most 256 paths and 64 new head reads per refresh), the parsed meta per path, and `openThreadCounts` (a service that holds a conversation is in use, so it is not offered as a leftover). |

## Permissions, safety and privacy

- Reads only files and processes of your own account. No network, no write, nothing is signalled.
- Prompts, command arguments and outputs pass through memory only. Of the log, five short fields per
  line are kept; of the first line, folder, id, time and flags. Of a command's environment, two values.
  Nothing is saved, logged or sent.
- A "Needs you" from Codex is built only from facts, never a guess (see above), so a notification can
  not be a false alarm caused by a wrong pairing.

## Performance and memory

- Per tick: files are opened only when their size or date changed; at most
  64 KB per read. Looking for a session's own open file happens at most every 30 seconds per session.
- The service index costs one `PROC_PIDLISTFDS` per service every 30 seconds.
- All caches (events per session, meta per path at most 512 entries, probe per process) are pruned for
  sessions and processes that are gone.

## Limits and next steps

- Codex does not write its approval requests to the log, so "waiting for approval" is an inference
  from a call without an output. The rules were checked against the Codex source; a new Codex release
  could change what is written.
- With two sessions in one folder, `/new` cannot be attributed to either; both keep the conversation
  they had, which can be stale until the service lets go of it.
- Folder guesses are made once per session on purpose.
- Keel sees the chats of Codex for Cursor / VS Code and of the Codex app only through their server's open files: they
  have no Now row, and Keel cannot bring one specific chat forward in an editor.
- A command tree is idle only from when Keel first saw its processes (unless they are old and used almost
  no CPU), and "no network" is a count of connections, not traffic. The words say "possibly".
- Checks that need a real Codex (approval, `--no-daemon`, `codex resume`): [Manual tests](../../../docs/MANUAL_TESTS.md#codex-sessions).

## Tests

`CodexRolloutMetaTests`, `CodexThreadMatcherTests`, `CodexCommandRulesTests`, `CodexCommandProbeTests`
and `CodexServiceIndexTests` in `CodexServiceTests.swift`; `CodexServiceRoutingTests` (`CodexServiceRoutingTests.swift`:
the daemon, not an older extension server, serves terminal sessions); `CodexEventExtractorTests`,
`CodexTurnRulesTests`, `CodexRolloutReaderTests` and `CodexVerdictAssemblyTests` in
`CodexTurnTests.swift`; `CodexTokenUsageTests` and `CodexConversationTokensTests` (`CodexTokenUsageTests.swift`) and
`CodexTokenResetTests` (`SpendParsingTests.swift`: a total that falls after a context-window overflow, across reads); `CodexAppServerClassificationTests`, `CodexAppServerReportTests` and
`CodexAppServerLeftoverTests` in `CodexAppServerTests.swift` (the background service as a process);
`CodexServiceTreeGroupingTests`, `CodexServiceKindWordTests`, `CodexServiceTreePortTests`,
`CodexServiceActivityTests`, `CodexStartedByTests`, `CodexTreeFactsTests`, `CodexTreeIdleRulesTests` and
`CodexServiceBreakdownTests` in `CodexServiceTreeTests.swift` (command trees).

```
swift test --filter CodexTurnRulesTests
swift test --filter CodexRolloutReaderTests
swift test --filter CodexThreadMatcherTests
swift test --filter CodexServiceRoutingTests
swift test --filter CodexCommandRulesTests
swift test --filter CodexCommandProbeTests
swift test --filter CodexServiceIndexTests
swift test --filter CodexVerdictAssemblyTests
swift test --filter CodexServiceTreeGroupingTests
swift test --filter CodexTreeIdleRulesTests
```

The readers take their file and process lookups as closures in tests; the real libproc calls are
exercised by hand.
