# Flow: leftovers (Left running by agents)

```
 ProcessScanner.scan(idleThreshold)                       (workQueue, every tick)
   libproc: pid list, bsdinfo (ppid, start, status, e_tdev = which terminal, pbi_flags session leader),
   rusage (footprint, CPU ns)
   zombies (status 5) are passed on at once, no rusage (the engine lists one only after 5 s)
   candidates only: KERN_PROCARGS2 once per process (args + 6 env keys) → LeftoverClassifier kind
   (JS/Python dev tools; Go, Rust, Java/Kotlin tools: go run binaries, air, dlv, gopls, cargo, rust-analyzer,
    Gradle/Kotlin daemons, Spring Boot, Maven, Quarkus, jdtls. Java/Kotlin are candidates only after their
    arguments were read, and never inside a .app bundle. Build daemons carry a reason note that stopping
    one only slows the next build.)
   every 4th scan, candidate servers only: SocketInspector (PROC_PIDLISTFDS → socket_fdinfo)
        │
        ▼
 LeftoverEngine.update(procs, sockets, idleThreshold, ownPid, now)        (pure, value type)
   first, for every candidate: IdleTracker (CPU ns changed?), ServerActivity (last ESTABLISHED), and
   AbandonRules.terminalsInUse (terminals a tab still uses: a live non-orphan, such as the tab's shell, sits
   on it; an orphan's own children do not count)
   per candidate: origin (live parent chain, else env hint), agent link, LeftoverGuards, AbandonRules
   (agent exited > terminal unused > parent exited > unused server), idle check, LeftoverReason text.
   Idle = its CPU ns unchanged for the threshold AND no client on its port within the threshold AND
   nothing it started busy (CPU > 1 % now, CPU ns changed or a client within the threshold). The quiet time
   on the row is the shortest of those, so a wrapper whose dev server is busy shows "Not quiet yet" with
   no quiet time (the reason drops "quiet for" under a minute).
   Orphans (ppid 1), from what macOS tells: a closed tab's processes lose their terminal (the kernel
   clears it when the tab's login shell, the session leader, exits), so "What started it has closed".
   An orphan whose terminal a tab still uses (`(cmd &)`, `nohup cmd &` in an open tab) is NOT abandoned.
   An orphan with no terminal that leads its own session is launchd's (a LaunchAgent, `brew services`):
   NOT abandoned. "Claude Code has closed" (agent exited) is decided before both.
   Two special cases: an unused server whose parent is a live process on a terminal (a tab you still have
   open) is NOT a leftover (it is a quiet candidate below instead), and neither is an orphan in an open
   tab (findQuiet lists both); the Codex helper (kind
   "Codex helper", never a session, never part of one) is IN USE while a Codex session, the
   Codex / ChatGPT app or an editor that hosts Codex runs, its parent is a live process other than launchd,
   it holds an open conversation (codexServiceThreads) or it takes remote clients (--remote-control).
   An in-use service and its updater are guarded (LeftoverGuards.codexServiceInUse). Only after nothing
   has used it for the idle threshold, and while idle, it is abandoned (AbandonReason.codexServiceUnused),
   whatever its parent is. Processes below it have no "agent exited": the origin and agent-root walks
   stop at the service.
   state is pruned for dead (pid, start) keys on every call
        │
        ▼
 ReportBuilder.build(procs, now, leftovers, ownPid) → ProcessReport(agents + members, apps + members, leftovers)
        │
        ▼ AppModel.apply → MemoryViewModel (groups by origin, rows, labels) → MemoryView
```

Editor chats left behind (a second source of the section, sessions rather than processes):

```
ProcessScanner (full arguments, once per process) → EditorChatArgs: ProcInfo.claudeSessionId (--resume <id>, checked),
   ProcInfo.spareWorker (--model default + --max-thinking-tokens 0, no id) → ReportBuilder → AgentSession
AppModel.tick → evaluateLeftBehind (Memory/AppModel+LeftBehind.swift)
   quiet clocks (IdleReportRules), busy marks (LeftBehindRules.updateBusyMarks),
   transcript times (TranscriptClock: stat <config>/projects/<encoded cwd>/<id>.jsonl, cached, never read),
   newest hook event per session (LeftBehindRules.lastEventTimes),
   held sessions (limit pause, memory pause, frozen commands), sessions with a running subagent
   → LeftBehindRules.judge: certain (.replaced older copy, .ownerGone, .spareWorker; quiet 10 min) or likely
     → TickResult.leftBehind; their keys go to IdleReportRules.items(excluding:)
   → autoStopLeftBehind (only with Config.stopLeftBehindAutomatically): LeftBehindAutoStop.select (certain, quiet
     10 min, each chat once) → actionQueue: StopPlan.stoppable → ProcessStopper.terminate (identity re-check, SIGTERM)
     → 3 s later survivors → main: AppModel.leftBehindStopped ("Keel stopped 12 chats Cursor left behind · 2.4 GB freed")
        │
        ▼ AppModel.leftBehind → MemoryViewModel+LeftBehind (one group per editor, id "editor:<host>", first in
          the section; out of "AI agents" and the agents' part of the bar; the automatic stop's line) and NowViewModel
          (one folded line per editor, the "Worth a look" line; out of the session rows and the idle count)
```

Rows: `MemoryViewModel.leftoverRow` puts "Quiet for 1h 36m · port 3000" on line 2 (kind only under a minute),
the pill "Left running" when idle or "Not quiet yet", and the reason behind Details; only idle, non-zombie
leftovers are in the "Stop N processes" button (`ProcessReport.staleLeftovers`).

Stopping: `MemoryViewModel` builds `[StopTarget]` and a confirm card → `AppModel.stopTargets` → `ProcessStopper.terminate` (identity re-check via `StopPlan`, SIGTERM) → 3 s later `survivors` → toast + `SurvivorCard` → `forceQuitSurvivors` → `forceKill` (re-check, SIGKILL).
`terminate` / `forceKill` return only the targets that were really signalled (same identity right before
the signal and `kill` returned 0); the rest count as "skipped (changed or protected)" in the toast.
