# Memory (KeelCore side)

This folder is the engine of the Memory tab and of the memory half of the Now tab: how much RAM the
Mac uses and how stressed it is, which processes hold it, which of them are AI agents, MCP servers
or apps, whether an agent is growing fast, and how to stop a process safely. It has no UI. The
screen is in `Sources/Keel/Memory/` (read its README for how it reaches the glass). Which processes
are leftovers or idle is decided in `Sources/KeelCore/Leftovers/`; the scan in this folder calls it.

**Flow:** how the data moves, step by step: [one tick](../../../docs/flows/tick.md), [leftovers](../../../docs/flows/leftovers.md).

Written for a senior React/TypeScript developer who is new to Swift. No file here imports SwiftUI
or AppKit.

## What, why, how

**What.** Two readings and one list.

- `MemoryMonitor.sample()` returns a `MemorySnapshot`: installed RAM, app, wired, compressed and
  cached memory, swap in use, and the kernel's pressure word (Normal, Elevated, Critical).
- `ProcessScanner.scan(...)` returns a `ProcessReport`: every AI agent session with its process
  tree, MCP servers that lost their session, "AI apps", the biggest "Other apps", the leftovers and
  quiet processes (decided by `LeftoverEngine`), the Docker VM's memory and the Codex background
  services.
- `LeakDetector` watches each agent's memory and raises a `LeakAlert` when one grew by more than
  the threshold (default 2 GB) in the last 11 minutes.

**Why.** The person runs several agents at once on one Mac. A session, its MCP servers and the
helpers it started are one unit, so memory is reported per unit, and stopping is offered per unit.
Decisions from `docs/DECISIONS.md` that live here:

- *Stable row order (oldest first)*: nothing in `ReportBuilder` is sorted by size. Sessions and
  processes are ordered by `(start time, pid)`, which never changes while a process lives. Size
  only chooses which "other apps" are carried (the 8 biggest candidates), and those are then put in
  name order.
- *Stopping is SIGTERM, then a separate Force quit after 3 s; identity (pid + start time + uid +
  name) is re-checked right before every signal.* `StopPlan` and `ProcessStopper`.
- *Command lines are redacted* before they are shown or stored: `ProcessClassifier.redactedCommandLine`
  masks `--token abc`, `API_KEY=abc`, `https://user:pass@host`, `Authorization:` / `Bearer` headers,
  and for agents everything after `-p` / `--print` plus any argument with spaces (the prompt). The
  raw arguments are used only to classify and then dropped.
- *The Codex service is never part of a session*: `ReportBuilder.descendants(stopAt:)` cuts every
  agent tree at the service, so "Stop this session" and a session's memory never include it.
- *Low memory*: arguments and environment are read once per process lifetime, only for candidates,
  and only six environment keys are kept (see `ProcArgsParser.defaultEnvKeys`).

**How (kernel to screen).**

```
every tick (AppModel.tick, workQueue; 2 s open, 5 s or 15 s closed)
  MemoryMonitor.sample()          host_statistics64(HOST_VM_INFO64), sysctl vm.swapusage,
                                  sysctl kern.memorystatus_vm_pressure_level
  ProcessScanner.scan()           Libproc.listPids -> per pid: bsdInfo (uid, ppid, start, zombie, tty),
        |                         usage (footprint, CPU ticks), cwd (agents only)
        |   candidates only:      Libproc.rawArgs (KERN_PROCARGS2) -> ProcArgsParser -> ProcessClassifier
        |   every 4th scan:       SocketInspector for candidate servers (Leftovers folder)
        v   [ProcInfo]
  LeftoverEngine.update(...)      -> [Leftover], quiet [QuietProcess]       (Leftovers folder)
  ReportBuilder.build(...)        -> ProcessReport (sessions, orphans, aiApps, otherApps, ...)
  LeakDetector.update(...)        -> [LeakAlert]
        |  TickResult, DispatchQueue.main.async
        v
  AppModel.apply -> @Published memory, report, leakAlerts -> MemoryViewModel -> MemoryView
```

In React terms: `MemoryMonitor` and `ProcessScanner` are polling data sources, `ReportBuilder` is a
pure `select(processes)` that groups a flat array into a tree of view-ready data, and `LeakDetector`
is a reducer with a small sliding window kept in a `useRef`.

## Files in reading order

| File | What it is |
| --- | --- |
| `MemorySnapshot.swift` | `Pressure` (kernel level 1 / 2 / 4 to Normal / Elevated / Critical) and `MemorySnapshot` (`used` = app + wired + compressed, the way Activity Monitor counts). A plain value. |
| `MemoryMonitor.swift` | The reader behind the `MemorySampling` protocol. App memory is internal pages minus purgeable; cached is external plus purgeable pages. On a failed call it returns an empty snapshot with the real total and pressure. |
| `ProcArgsParser.swift` | Parses the `KERN_PROCARGS2` byte buffer (argc, exec path, argv, environment). Keeps only the environment keys named: `CLAUDE_CONFIG_DIR`, `CODEX_HOME`, `TERM_PROGRAM`, `__CFBundleIdentifier`, `CLAUDECODE`, `VSCODE_PID`. |
| `ProcessClassifier.swift` | Which processes are worth reading arguments for (`isArgsCandidate`; inside an app bundle only the Codex or ChatGPT app's own `Contents/Resources/codex`, `isBundledCodex`, which is the Codex service when it runs `app-server`), what kind a process is (`classify`: Claude Code, Codex, Gemini, opencode, MCP, the Codex service, other), whether a Codex server is the terminal daemon (`codexListensUnix`: `--listen unix://`), the short label (`shortCommand`), the display name (native Claude installs are named by version, shown as "claude"), the Codex modes (`app-server`, `mcp-server`, `daemon pid-update-loop`), `isStreamJsonDriven` (an app drives the agent through Claude Code's SDK: `--input-format stream-json` or `--output-format stream-json`, read from every argument because the stored command line is cut at 160 characters), and the redaction. |
| `ProcessScanner.swift` | The libproc loop described above. Caches per-process facts by pid (valid while the start time and name match, so a reused pid or an `exec` is noticed), CPU percent from the difference of CPU time between two scans (a reading less than 1 s after the last one reuses the earlier value), socket inspection on every 4th scan. Keeps `sdkDriven`, `envBundleId` (`__CFBundleIdentifier`) and `envTermProgram` (`TERM_PROGRAM`) on each `ProcInfo` for the host table, and for Claude Code `claudeSessionId` and `spareWorker` (Leftovers `EditorChatArgs`, from the full arguments) for the editor chats left behind. Also `userCwds()` / `userCwdOwners()` for the Workspace "in use" check. Not thread safe: one serial queue only. |
| `QuitRules.swift` | Pure: `canOfferQuit(bundlePath:bundleId:hasMainApp:)` decides which app groups get a Quit button (a real .app with a main process; never macOS itself, XPC services, helper apps or groups of helpers only), and the Terminal / iTerm2 helpers for the "Sessions running in it will end" warning. `AppUsage.mainAppPid` is the executable in `<bundle>/Contents/MacOS/` that is named like the bundle (oldest first), else the oldest process running from that folder (Docker's `com.docker.backend` is not Docker); `AppUsage.mainApps` lists every such process with its identity (pid, start time, name), uncapped, for the Force quit re-check. `sessionHost` knows Terminal and iTerm2 by bundle identifier too. |
| `ReportBuilder.swift` | Pure: flat `[ProcInfo]` to `ProcessReport`. Finds agent roots (agent processes whose parent is not an agent), walks their descendants, drops nested agents, computes memory, "work" CPU (root plus non-MCP helpers younger than 30 min) and "turn" CPU (any age), the 50-member cap with `hiddenTargets` beyond it, the host app (`hostInfo(of:byPid:)`: the parent chain and environment read by `HostRules.resolve`, Sessions folder; `AgentSession.host` keeps its name) with `rootPpid`, `rootHasTTY` and `sdkDriven` (so `ownerGone` can tell a session its app let go of), `claudeSessionId` and `spareWorker`, the Codex services, orphaned MCP servers (parent is launchd, no agent owns them), app groups by bundle name, and the Docker VM sum. The group's `.app` is the bundle of its oldest main-app process (`preferredBundle`), not whichever process came first. For the "Codex background service" group it also builds the command trees (`CommandTreeBuilder.swift` in the Codex folder), given the per-process activity and the listening ports from the leftover engine. |
| `MemoryBreakdown.swift` | Pure: splits used memory by owner for the bar (the 4 largest apps, AI agents, Leftovers, everything else), the size level of a group (2 GB amber, 4 GB red) and the caption line under the bar. |
| `PressureAlertRules.swift` | Pure: when the "Memory is getting tight / very tight" notification goes out. `PressureAlertRules.step(state:level:warnAt:now:)` is fed the polled pressure (the one the screen shows) once per tick and returns the next `PressureAlertState` and nothing or a `PressureAlert`. A rise into an alerting level alerts (also the first reading after launch), Elevated to Critical always alerts, each level has its own 10 minute cooldown, staying at a level never repeats, and a new rise counts again after about a minute at Normal (or sooner when it goes above every alert of that episode: Elevated, a short dip, then Critical). Not the kernel's pressure event: that arrives unreliably (never for a level that was already there at launch). Also `Pressure.severity`. |
| `LeakDetector.swift` | Pure state machine: per agent, an 11 minute history of "the agent plus its MCP servers" (not the whole tree: a build that grows by 2 GB and ends is not a leak). Raises an alert at or above the threshold; forgets agents that are gone. `LeakAdvice` says how to resume (`claude --continue`, `codex resume`). |
| `StopPlan.swift` | Pure: which targets may be stopped (never zombies, protected processes, Keel itself or pid 1 and below), whether a pid is still the process the user confirmed, and the result sentences ("Stopped 5 · freed 1.2 GB"). |
| `FreezeRules.swift` | Pure: "Also freeze running commands", the choice of WHAT. `FreezeProc` (one process: pid, parent, start time or nil, owner, name, path, kind, "runs a Keel script", zombie, stopped), `FreezeExclusion` (why not), `FreezeRules.select(procs:sessions:myUid:ownPid:alreadyFrozen:)`: every process below the working sessions, oldest first, minus the agent, MCP servers, the Codex service, Keel and its `keel-*.sh` scripts (status line, event hook, guard, ask and subagent scripts, each with everything below it; the ask script waits for your answer, so freezing it would hold the answer back until the thaw), other users' processes, zombies, already stopped processes, `.app` bundles, macOS's own folders, and anything without a start time; `descendantPids`, `isKeelScript`. An agent process below a session is skipped but its commands are not (npm-installed Codex). |
| `FreezeSchedule.swift` | Pure: the timing, one `step` per tick. Begin only while a memory hold is active AND the pressure is Critical; thaw on setting off, hold lifted, 90 s (then 30 s rest) or 10 s below Critical; `manualThaw` (Resume now), `shutdown` (quit), `watchdogDelay`. `FreezeThawReason`, `FreezeState`, `FreezeAction`, `FreezeOutcome`. |
| `FreezeSnapshotReader.swift` | libproc: every pid's parent, then path and (shells, MCP and agent candidates) arguments only for the processes below the sessions, classified with `ProcessClassifier` and cached by (pid, start time, name). Used only while a freeze stretch is on. |
| `ProcessFreezer.swift` | The signals. `freeze` verifies (pid, start time), writes the record (`FreezeRecordFile`, `frozen-commands.json`, pids and start times only, atomic, 0600) first, starts the watchdog (`FreezeWatchdog`: a detached `sleep N; kill -CONT <pids>`; if it cannot be started nothing is frozen and the record is put back), then SIGSTOP; `thawAll` and `thawLeftovers` (launch) send SIGCONT only to identities that still match and delete the record. The signal, start-time reader and watchdog are injectable. |
| `TickPacing.swift` | Pure: how the tick behaves when memory is very tight (Critical). `timerFireShouldRun` (skip the timer fire merged during a slow tick), `selfStorageDue`, `profilesDue`, `dockerInterval`; the tick rhythm (`openInterval`, `pressureInterval`, `closedInterval`) and `leewayMillis(forInterval:)`; and `PendingFlag`, the lock-guarded "one extra tick queued at most" behind `refreshSoon`. See docs/flows/tick.md. |
| `ProcessStopper.swift` | Sends the signal behind the `ProcessStopping` protocol: `terminate` (SIGTERM), `survivors`, `forceKill` (SIGKILL). Re-verifies identity before every signal and again immediately before each `kill`. |

## Permissions, safety and privacy

- Only the user's own processes are listed (`bsd.uid == getuid()`); Keel's own pid is skipped.
- Freezing (opt-in, see `FreezeRules`) sends SIGSTOP only below a working Claude Code or Codex session, never to the agent, MCP servers or Keel's scripts, checks (pid, start time, owner) before every signal, records what it froze before the first signal and always continues it (thaw, record at launch, detached watchdog). Flow: [memory-pause.md](../../../docs/flows/memory-pause.md#also-freeze-running-commands-opt-in).
- No root, no `ps`, no `lsof`. Everything is libproc, sysctl and Mach calls.
- Stopping never happens from here without a target list that the view model built from a confirm
  card. Never offered: zombies, guarded processes, an app's main process (use Quit, which is
  `NSRunningApplication.terminate()` in the App layer), Keel itself, pid <= 1.
- SIGTERM first. Survivors after 3 s (checked by the app side) get a separate Force quit, which
  re-verifies again. Nothing is stopped from a notification.
- Command lines are cut to 160 characters and masked before they are kept; environment values other
  than the six named keys are never copied.

## Performance and memory

- One `proc_listpids`, then per process `proc_pidinfo` and `proc_pid_rusage` (cheap). Arguments cost
  a `sysctl` and are read once per process, only for names that look like agents, MCP servers or
  dev tools. Java and Kotlin command lines use an 8192 character window, everything else 1024.
- Caches (`staticCache`, `previousCPU`) are pruned for dead pids on every scan (only the dead entries
  are removed from `staticCache`; it is not rebuilt). Only the current report is kept.
- The tick rhythm (2 s open, 5 s closed under pressure, 15 s closed) and the timer's leeway (0.5 s open,
  2 s closed, never zero) are in `TickPacing`; `TickPacingTests` checks that the slowest tick plus its
  leeway fits SessionAssembler's 17 s CPU sample window. Measuring Keel itself: docs/PERFORMANCE.md.
- Each expanded group keeps at most 50 `ProcMember` values; the rest are `StopTarget` identity
  records, so "Stop this session" still reaches every process.
- `LeakDetector` keeps at most 11 minutes of points per agent.

## Limits and next steps

- The pressure word is the kernel's own; the numbers around it follow Activity Monitor's rules but
  are not guaranteed to match to the megabyte. Compare them by hand: [Manual tests](../../../docs/MANUAL_TESTS.md#memory-tab).
- `ProcessScanner` is a single class with mutable caches; it must stay on one serial queue.
- Classification is by name and arguments, so a renamed binary is "Process". A folder or user name
  that contains "mcp" can look like an MCP server (Go, Rust and JVM tools are excluded from that
  rule on purpose).
- The 50-member cap and the "8 other-app candidates" are fixed numbers.

## Tests

`ProcArgsParserTests`, `ProcessClassifierTests`, `ReportBuilderTests`, `ReportOrderTests`,
`CommandLineRedactionTests` in `ProcessTests.swift`; `ReportMembersTests` in
`ProtectedRemovalTests.swift`; `StopPlanTests` and `MemoryBreakdownTests` in
`LeftoverRulesTests.swift`; `LeakDetectorTests` in `RulesTests.swift`; `PressureAlertRulesTests` in `PressureAlertRulesTests.swift`; `TickPacingTests` in `TickPacingTests.swift`; `FreezeRulesTests`, `FreezeScheduleTests`, `ProcessFreezerTests` (including one that freezes and continues a real `sleep` child and reads its state with `ps`) and `FreezeSettingTests` in `FreezeTests.swift`; the Codex service parts of
classification and reports in `CodexAppServerTests.swift`.

```
swift test --filter ProcessClassifierTests
swift test --filter ReportBuilderTests
swift test --filter ReportOrderTests
swift test --filter CommandLineRedactionTests
swift test --filter StopPlanTests
swift test --filter LeakDetectorTests
swift test --filter MemoryBreakdownTests
swift test --filter PressureAlertRulesTests
swift test --filter FreezeRulesTests
swift test --filter FreezeScheduleTests
swift test --filter ProcessFreezerTests
swift test --filter CodexAppServerReportTests
```

`MemoryMonitor`, `ProcessScanner` and `ProcessStopper` read or signal the live system and have no
unit tests; `StopPlan` takes the process table as a closure so the rules around them are tested.
