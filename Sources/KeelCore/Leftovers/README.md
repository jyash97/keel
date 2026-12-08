# Leftovers and quiet processes (KeelCore side)

This folder decides two lists on the Memory tab. **Left running by agents** is called *leftovers* in code: a
process that did nothing for a while *and* lost its owner, so it is safe to offer for stopping. **Quiet for a
while** is called *idle* in code (`IdleReportRules`): a process or an agent session that did nothing for a
while but still has a live owner, so it is only reported. It has no UI. The
rows are built in `Sources/Keel/Memory/` (read that README for the screen). The process list it
works on comes from `Sources/KeelCore/Memory/` (`ProcessScanner` calls `LeftoverEngine` on every
scan).

**Flow:** how the data moves, step by step: [leftovers](../../../docs/flows/leftovers.md), [Quiet for a while](../../../docs/flows/idle.md).

Written for a senior React/TypeScript developer who is new to Swift. No file here imports SwiftUI
or AppKit.

## What, why, how

**What the user sees.** On the Memory tab:

- **Left running by agents** (leftovers in code): groups by origin ("Claude Code · dunder",
  "Cursor", "Terminal"), each with rows such as "Dev server :3000", "Headless Chrome", "Connected tool",
  "Build daemon", "Finished". Every row says why in plain words ("Its agent has closed · quiet for 1h 36m").
  A stop icon per row and per group, and a "Stop N processes · X" button for the old ones. A calm note when
  something is "left running recently" and not quiet yet.
- **Quiet for a while** (idle in code): sessions and processes (dev servers, language servers, build daemons, MCP
  servers, scripts, headless Chrome, test runners) that did nothing for the idle threshold (30 min,
  1 h or 2 h in Settings) and hold at least 200 MB. One stop icon each, no "stop all".
- **Left behind by Cursor** (editor chats left behind, `LeftBehindRules`): at the top of "Left running by agents",
  one group per editor ("Left behind by Cursor" over "49 Claude Code chats · quiet 12 h"), one row per chat
  ("Cursor reloaded or closed its window · quiet 12 h", "Another copy of this chat took over · quiet 12 h", "A spare
  worker the extension never used · quiet 12 h", or "No activity for 12 h · may still be open in a tab"), one
  stop icon for the group and one per chat. These sessions are not in "Quiet for a while". With Settings > Memory >
  "Stop chats editors left behind" on (off by default), Keel stops the certain ones by itself after 10 quiet minutes
  and one line says so: "Keel stopped 12 chats Cursor left behind · 2.4 GB freed".
- One batched macOS notification for the second list (Settings > Alerts and prompts > "Something stays quiet for a while", on by default).

**Why.** Agents leave things behind: a dev server after the terminal closed, an MCP server whose
session ended, a headless Chrome from a test. They hold gigabytes and nobody remembers them.

Decisions from `docs/DECISIONS.md` that live here:

- *A leftover is idle AND abandoned.* Idle = the process's CPU time did not change for the threshold
  (`IdleTracker`), a listening server had no connection for the threshold, and nothing it started was
  busy or had a client (stopping a wrapper such as `npm run dev` also stops the dev server below it).
  Abandoned = its agent or parent is gone (`AbandonRules`), except an orphan in a terminal tab that is
  still open and an orphan launchd started (see "Orphans" below). One without the other is never a
  leftover; an abandoned process that is not idle shows as "Not quiet yet" with no quiet time and is not
  in the bulk stop. A guarded process (tmux, supervisors, Docker, known services,
  macOS, Keel) is never offered (`LeftoverGuards`).
- *"Quiet for a while" reports long-idle processes even when their parent is alive* (the user's
  request) at 200 MB or more; nothing is stopped automatically (`IdleReportRules`).
- *Go, Rust and Java/Kotlin added*; build daemons are labelled "Build daemon"; language servers only
  once their editor is gone (`LeftoverClassifier`).
- *Stable row order*: leftovers are sorted by `(start time, pid)`, groups alphabetically, the idle
  list by kind, name, pid. Never by size or idle time, because those change every refresh.
- *The Codex service is never a leftover while a Codex session, app, editor or open thread uses
  it* (details below).
- *Command lines are redacted* before they are kept (done in the Memory folder, before this code
  sees them).

**How (process list to rows).**

```
ProcessScanner.scan()                       libproc, every tick
   per candidate process: leftoverKind     (LeftoverClassifier.kind: "Dev server", "Build daemon", ...)
   every 4th scan, candidate servers:      SocketInspector.inspect(pid)
        PROC_PIDLISTFDS -> proc_pidfdinfo(PROC_PIDFDSOCKETINFO) -> listen port, # ESTABLISHED
        |
        v
LeftoverEngine.update(procs, sockets, idleThreshold, ownPid, now, codexServiceThreads)
   0. codexServicesInUse          which Codex services something still uses (guarded)
      clocks, for every candidate first:
        IdleTracker.update        CPU nanos changed? -> clock restarts (also for its parent)
        ServerActivity.update     last time a client was ESTABLISHED
   1. remember origin (OriginResolver.fromChain) and agent link while the parents are alive
   2. LeftoverGuards.reason       any guard -> skip
   3. AbandonRules.decide         agent exited > terminal unused > parent exited > unused server
                                  (orphan in an open tab, or launchd's: not abandoned)
   4. idle long enough?           own CPU clock, no recent client, quiet tree below
                                  -> Leftover (reason text), else "recently orphaned" or skipped
   5. findQuiet                   live parent, quiet tree, no client -> QuietProcess
   6. updateServiceActivity       clocks and ports below a Codex service (+ServiceActivity)
        |                         (ProcessReport.leftovers / .quiet)
        v
AppModel.tick (workQueue)
   IdleReportRules.updateQuietClocks -> IdleReportRules.items  ->  TickResult.idle
        v   main
AppModel.idleItems -> MemoryViewModel (+Rows, +Idle) -> MemoryView
IdleReportRules.notice -> one notification (category KEEL_IDLE, "Review")
```

In React terms: `LeftoverEngine` is a reducer with a bit of state kept between scans (a `useRef`
map keyed by process identity), `LeftoverGuards` and `AbandonRules` are predicate functions, and
`IdleReportRules` is a selector plus the notification de-duplication logic.

## Files in reading order

| File | What it is |
| --- | --- |
| `LeftoverModels.swift` | `ProcKey` (pid + start time, the identity of a process), `MemberTag` (the pill on a row), `ProcMember` (one row of an expanded group), `Leftover`, `StopTarget` (the identity record a stop is built from: pid, start time, name, footprint, protection). |
| `IdleModels.swift` | `IdleKind` (Session, Dev server, Language server, Build daemon, MCP server, Script, Headless Chrome, Test runner, in display order), `QuietProcess`, `IdleItem`, `IdleSummary`, `IdleNotice`. |
| `LeftoverClassifier.swift` | Which processes can ever be a leftover and their kind label. JS and Python dev tools, Headless Chrome, test runners, MCP servers, plus Go (`go run`, air, dlv, gopls), Rust (`cargo run` / `watch`, target/debug binaries, rust-analyzer) and JVM (Gradle / Kotlin daemons, Spring Boot, Maven, Quarkus, jdtls). `needsArgs` decides whose arguments are read; `canBeServer`; `needsSocketCheck` (servers and package installs); `memberWord` (the word on a row: "Dev server", "Package install", "Test runner", "Script" ...); package-install and dev-script recognition; `reasonNote` (a build daemon note says stopping only slows the next build). |
| `LeftoverGuards.swift` | The first matching guard wins: Keel itself, macOS (pid <= 1, system paths), a Codex service in use, tmux / screen / zellij ancestors, supervisors (pm2, nodemon, supervisord, foreman, overmind, forever), Docker, known services (postgres, redis, mysql, mongod, nginx, ollama ...), launchd-managed. Also used for the lock icon on any row in an expanded group. |
| `OriginResolver.swift` | Who started it: from the live parent chain ("Claude Code · folder", else the nearest .app), or from the environment hints read once (`CLAUDECODE`, `TERM_PROGRAM`, `__CFBundleIdentifier`, `VSCODE_PID`) when a process is first seen already orphaned, named through the host table (`HostRules`, Sessions folder): a known bundle id wins, so Cursor and Windsurf are not "VS Code or Cursor". The Codex service is a boundary. |
| `IdleTracker.swift` | `IdleState` and `IdleTracker` (CPU time unchanged = idle; a process older than the threshold with under 1 s of CPU counts as idle since its start; `wasBusyRecently` for the busy-parent check, 2 minutes), plus `SocketSnapshot`, `ServerActivity` (last ESTABLISHED) and `SocketMath` (ports are stored in network byte order). |
| `SocketInspector.swift` | The libproc socket check: `proc_pidinfo(PROC_PIDLISTFDS)` for the descriptors (at most 2048), `proc_pidfdinfo(PROC_PIDFDSOCKETINFO)` for each socket, TCP LISTEN port and ESTABLISHED count. No `lsof`. |
| `AbandonRules.swift` | `AbandonReason` and `AbandonRules.decide` (agent exited > terminal unused > parent exited > unused server; a busy live parent, an orphan in an open tab and an orphan launchd started mean "not abandoned"); `AbandonRules.terminalsInUse` (the terminals a tab still uses); `LeftoverReason` (the reason line, `1h 36m`, no time under a minute, the zombie sentence). |
| `LeftoverEngine.swift` | `LeftoverEngine.update` (above), `ProcessChain.ancestors` (up to 32 hops, loop safe), the Codex service in-use logic (`codexServicesInUse`), zombie listing after 5 s, the "is anything below it busy" check (`isQuiet`, shared by leftovers and `findQuiet`), and `findQuiet`. |
| `LeftoverEngine+ServiceActivity.swift` | The clocks and ports for what runs below a Codex service (`serviceActivity`, `listenPorts`), and saving / restoring them across a relaunch (`activityRecords`, `restoreActivity`). Its stored properties sit in `LeftoverEngine.swift`. |
| `IdleReportRules.swift` | Pure: the quiet clock per session, the list (kind, name, pid order; `excluding:` leaves out the editor chats left behind), the Now tab summary and line, the batched notification, and the notified-ids bookkeeping (each item once, a 6 hour pause, ids remembered 7 days). |
| `EditorChatArgs.swift` | Pure: from a Claude Code process's FULL arguments, the conversation it continues (`--resume=<id>` / `--resume <id>`, else `--session-id`; nothing with `--fork-session`; kept only when hex digits and dashes, 8 to 64 characters) and the spare-worker signature (`--model default` with `--max-thinking-tokens 0`, no id). `ProcessScanner` stores them as `ProcInfo.claudeSessionId` / `spareWorker`. |
| `TranscriptClock.swift` | The modification time of a chat's transcript, `<config>/projects/<encoded cwd>/<id>.jsonl` (stat only, never opened): cached per id, re-stat at most once a minute; when the encoded folder misses, the names in `<config>/projects` (listed at most once per 5 minutes per config folder) are tried, at most once per 5 minutes per id. The file system is injectable for tests. Work queue only. |
| `LeftBehindRules.swift` | Pure: the editor chats an editor left behind. Only an editor's chat panel (or a program in an editor's extension folder), Idle, not held, no running subagent. Certain after 10 quiet minutes: `.replaced` (another copy of a conversation whose newest copy the same editor still holds), `.ownerGone` (the editor let go of it: parent launchd, no terminal), `.spareWorker` (the spare-worker signature, no hook event ever, not the newest spare of its editor and folder). Likely: 2 h old, quiet 2 h, no hook event for 2 h (without a transcript, 6 h of quiet with no event known), and not the most recently active chat of its editor and folder (always kept: probably the open tab). Quiet comes from the transcript's time, the process start, the last hook event and the busy marks when the transcript is known (or for the two certain reasons it says nothing about), else from the quiet clock. `updateBusyMarks` (the last busy CPU reading per editor chat), `groups` (one per editor, id "editor:<host>") and `lastEventTimes` (the newest hook event per session, by the pids in its tree or its conversation id). |
| `LeftBehindAutoStop.swift` | Pure: the opt-in automatic stop. `select` (`stopsAutomatically`: only chats whose editor let go, quiet 10 min, not tried before), `prune` (forget the tried keys of chats that are gone) and `LeftBehindStopSummary` (what was stopped since launch, memory only). |
| `LeftBehindText.swift` | The words for them: group title and subtitle, row line and pill, the confirm card (title, the one sentence: calm for each certain reason, or with the /resume advice), the Now tab's folded line, the "Worth a look" title, the Settings row and the "Keel stopped 12 chats Cursor left behind · 2.4 GB freed" line. |

## Details worth knowing

- **Zombies** (status `SZOMB`) are listed only after they have been around for 5 seconds
  (`zombieMinSeconds`), because short-lived processes pass through that state for an instant and
  listing them made the section flicker. They have no memory and no stop action.
- **An unused server whose parent is a live process on a terminal** (a tab you still have open) is
  *not* a leftover. It is a quiet candidate and shows up in "Quiet for a while" instead.
- **Orphans (ppid 1), read from what macOS tells.** When a tab closes, its login shell (the session
  leader) exits and the kernel takes the terminal away from every process of that session (xnu
  `kern_exit.c` calls `session_clear_tty_locked`, which sets the session's tty device to `NODEV`;
  `proc_info.c` then reports `e_tdev = NODEV`). So:
  - no terminal: its tab (or whatever started it) is gone: "What started it has closed";
  - a terminal that a tab still uses (`AbandonRules.terminalsInUse`: a live process that is not an
    orphan, and not below an orphan of that terminal, sits on it; in practice the tab's shell, whose
    parent `login` belongs to root and is not scanned): started with `(cmd &)` or `nohup cmd &` in a tab
    that is open. Not a leftover; "Quiet for a while" lists it like a dev server in an open tab;
  - a terminal nobody else uses: "Nothing else runs in its terminal". Keel never says the terminal
    closed: it cannot know that;
  - no terminal and its own session leader (`PROC_FLAG_SLEADER` in `pbi_flags`, public `proc_bsdinfo`):
    launchd started it (a LaunchAgent, `brew services`; launchd calls `setsid()` for the jobs it spawns
    as pid 1). Managed by launchd: never a leftover, and not in "Quiet for a while" either. The same holds
    for everything such a job started (a LaunchAgent's `zsh -lc "npm run dev"` and the dev server below it:
    `LeftoverEngine.belowLaunchdJob`), unless Keel saw it under an agent that has closed. Apps are started
    the same way, so a farthest parent inside an `.app` does not count.
  "Claude Code has closed" (agent exited) is checked before all of these: an agent may start a command
  in a session of its own, and once the agent is gone that command looks like a launchd job.
- **The Codex helper (shown as "Codex helper"; the process is `codex app-server`)** (`codex app-server`, shared by every terminal Codex): its parent
  is launchd or the first session by design, so the normal rules do not apply. It is *in use* when
  it takes remote clients (`--remote-control`), a Codex session runs, a host app runs (Codex,
  ChatGPT, Cursor, VS Code, Windsurf and variants), its parent is a live process other than launchd,
  or it holds an open conversation (`codexServiceThreads`). An in-use service and its updater are
  guarded. Only after nothing used it for the whole idle threshold is it abandoned
  (`AbandonReason.codexServiceUnused`). Origin and agent walks stop at the service, so what it started
  has no "agent exited".
- **Idle for a session** needs the quiet clock (work CPU under 1 %, older helpers under 10 %
  together) and, with Connect, the hook's Idle status since the threshold. Sessions in tmux, screen
  or zellij are never listed. A leftover inside a session's tree is subtracted so each process is in
  one section only.
- **What the Codex service started** is not judged by the engine's leftover rules (a process below a
  Codex server is skipped before the abandon rules, unless the server belongs to the Codex desktop app),
  but it is clocked: every process below a Codex server gets an activity clock in `serviceActivity` (CPU of
  1% or more resets it; a trickle below that does not; so does a client connected to one of its own
  listening ports: `SocketSnapshot.inbound`, an ESTABLISHED socket on a LISTEN port, from the same socket
  loop, while outbound connections do not count) and, when sockets were looked at, a connection-count
  clock; the listening ports go to `listenPorts`. `ReportBuilder` turns them into command trees (see the
  Codex README), and idle trees reach "Quiet for a while" through `CommandTreeRules.quietProcesses`.
  The clocks survive a Keel relaunch: `activityRecords()` is saved once a minute and `restoreActivity` gives
  it back at the first scan, where a saved `lastActive` is kept only if the process's CPU time grew by
  under 1 s (`IdleTracker.negligibleCpuNanos`) since the save.
- **Package installs** (`npm install`, `pnpm install`, `yarn`, `bun install`, `pip install`, `uv add|sync`) are
  the kind "Package install" (an `IdleKind.script`); a dev script (`npm run dev`, `pnpm dev`, `yarn start`,
  `bun run dev` ...) is a "Dev server". Package managers run as `node`, so the command line decides.
  `pip install` under a framework Python (`.../Python.framework/.../Python.app/Contents/MacOS/Python`) is
  recognised too. Known limit: such a process is grouped under a "Python" app group (the bundle name wins
  in `ReportBuilder.groupName`), so under the Codex service it still does not join a command tree.
- **Nested candidates** fold into the outer row; a quiet process carries its tree's memory and at
  most 50 stop targets.

## Permissions, safety and privacy

- Reads only what libproc gives for your own processes: pid, parent, start, CPU time, open sockets.
  Environment is read once, six keys only (Memory folder). No network traffic is looked at, only the
  state of sockets.
- Nothing is stopped here. The lists feed confirm cards; the stop itself is `StopPlan` and
  `ProcessStopper` (Memory folder): an identity re-check right before each signal, SIGTERM first, then a
  separate Force quit button for what is still running 3 seconds later. The one exception is opt-in
  (`Config.stopLeftBehindAutomatically`): certain editor chats quiet for 10 minutes are stopped by the tick through the
  same stopper (SIGTERM only, each chat once).
- A chat's transcript is only stat-ed (`TranscriptClock`); its path is built from the config folder, the working folder
  and a checked id, never from anything else in the arguments.
- The idle notification carries counts and memory, never names or paths. The ids saved to
  `UserDefaults` are `proc:<pid>:<start>` and `session:<pid>:<start>`.

## Performance and memory

- Per candidate process a few small structs (`IdleState`, `ServerState`, an origin string, an agent
  link). All are pruned for dead `(pid, start)` keys on every `update` (`trackedCount` is what the
  tests check).
- Sockets are inspected on every 4th scan, only for candidate servers; results from other scans are
  not passed on, so "last seen a client" is never refreshed by stale data.
- The look at what a process started (`isQuiet`, for an idle leftover and in `findQuiet`) walks at most
  400 descendants.

## Limits and next steps

- A process you started on purpose with `nohup` in a tab you have since closed looks abandoned once it
  sits idle (while the tab is open it does not). The confirm card lists everything first.
- A program that daemonizes itself with a single `fork` + `setsid` (no second fork) leads its own
  session with no terminal, so it reads as launchd's and is never offered (the safe side). So does a
  command an agent started in its own session when Keel never saw the agent (Keel was not running).
- An orphan whose terminal is still in use only because of a process Keel does not list (another
  user's, or root's) reads as "Nothing else runs in its terminal" and is offered once idle.
- A tool that wakes every few seconds for a little CPU is never idle (any change of CPU time resets
  the clock).
- Idle tracking starts when Keel first sees a process (unless it is older than the threshold with
  under 1 s of CPU), so a freshly launched Keel needs up to one threshold to flag old
  busy-then-quiet processes. The quiet clocks restart on launch (a Stop hook seeds sessions). A
  listening server's connection clock always starts at the first socket look, so an orphaned server
  waits one threshold after launch before it is offered.
- Checks that need a Mac (a browser tab counts as a client, a Gradle daemon is a build daemon): [Manual tests](../../../docs/MANUAL_TESTS.md#memory-tab).

## Tests

`LeftoverRulesTests.swift` (`LeftoverClassifierTests`, `LeftoverGuardsTests`, `LeftoverGuardsSystemPathTests`,
`IdleTrackerTests`, `AbandonRulesTests`, `LeftoverReasonTests`, `OriginResolverTests`,
`LeftoverEngineTests`, `ConfigLeftoverTests`), `LanguageLeftoverTests.swift`
(`LanguageClassifierTests`, `LanguageLeftoverEngineTests`), `IdleReportTests.swift`
(`QuietCandidateTests`, `IdleReportRulesTests`, `IdleSettingsTests`), `LeftBehindRulesTests.swift`
(`LeftBehindRulesTests`, `LeftBehindTextTests`), `LeftBehindEvidenceTests.swift` (`EditorChatArgsTests`,
`TranscriptClockTests`, `LeftBehindEvidenceTests`, `LeftBehindAutoStopTests`, `LeftBehindAutoStopSettingTests`), and
the service cases in
`CodexAppServerTests.swift` (`CodexAppServerLeftoverTests`).

```
swift test --filter LeftoverEngineTests
swift test --filter LeftoverGuardsTests
swift test --filter AbandonRulesTests
swift test --filter IdleReportRulesTests
swift test --filter QuietCandidateTests
swift test --filter LeftBehindRulesTests
swift test --filter LeftBehindEvidenceTests
swift test --filter TranscriptClockTests
swift test --filter LanguageLeftoverEngineTests
swift test --filter CodexAppServerLeftoverTests
```

`SocketInspector` calls libproc on live processes and has no unit test; `ServerActivity` is
covered by `IdleTrackerTests`; `SocketMath` has no test of its own.
