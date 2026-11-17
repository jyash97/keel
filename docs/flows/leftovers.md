# Flow: leftovers (Left running by agents)

```
 ProcessScanner.scan(idleThreshold)                       (workQueue, every tick)
   libproc: pid list, bsdinfo (ppid, start, status, e_tdev), rusage (footprint, CPU ns)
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
   per candidate: origin (live parent chain, else env hint), agent link, IdleTracker (CPU ns changed?),
   ServerActivity (last ESTABLISHED), LeftoverGuards, AbandonRules (agent exited > terminal closed >
   parent exited > unused server), LeftoverReason text.
   Two special cases: an unused server whose parent is a live process on a terminal (a tab you still have
   open) is NOT a leftover (it is a quiet candidate below instead); the Codex helper (kind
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

Stopping: `MemoryViewModel` builds `[StopTarget]` and a confirm card → `AppModel.stopTargets` → `ProcessStopper.terminate` (identity re-check via `StopPlan`, SIGTERM) → 3 s later `survivors` → toast + `SurvivorCard` → `forceQuitSurvivors` → `forceKill` (re-check, SIGKILL).
