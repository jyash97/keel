# Flow: one tick

What runs on every timer fire, on which queue, and how the result reaches the screen. A short version is in [ARCHITECTURE.md](../ARCHITECTURE.md#the-tick-in-short). What each step costs, and how to measure Keel itself, is in [PERFORMANCE.md](../PERFORMANCE.md).

```
 DispatchSourceTimer (`TickRhythm`: 2 s while the panel is open; closed: 5 s when memory is getting or very tight, 15 s when Normal)
   + `refreshSoon()` (a pressure event, a setting, an action): at most ONE extra tick queued (`PendingFlag`)
        │  runs on `workQueue` (serial, qos .utility); a timer fire less than 1 s after the last tick ended is skipped
        ▼
 AppModel.tick()
   MemoryMonitor.sample()            ── host_statistics64, sysctl
   ProcessScanner.scan()             ── libproc → [ProcInfo] → LeftoverEngine → ReportBuilder → ProcessReport
   LeakDetector.update()             ── pure, keeps ≤ 11 min of history per agent
   ClaudeIntegration.readState()     ── small JSON files written by the Keel scripts (only the ones that changed
                                        since the last tick are opened and parsed)
   CodexLimitsReader.readDetailed()  ── at most once a minute (or when the folder to read changes), reads a 256 KB tail
                                        of a rollout only when it changed since the last look
   ProfileDiscovery.discover()       ── at most every 10 s (60 s while memory is very tight; at once after a change)
   SessionActivity.update()          ── pure: last time each session's CPU was busy (live sessions only),
                                        twice: "work" CPU, and "turn" CPU (every non-MCP process, any age)
   CodexServiceIndex.refresh()       ── the files each Codex helper has open (every 30 s)
   CodexRolloutReader.read()         ── Codex sessions only: the last 64 KB of the session's rollout log,
                                        only when it changed; five short fields per line are kept, then
                                        CodexTurnRules turns the event types into a verdict (see
                                        [codex-needs-you.md](codex-needs-you.md))
   SessionAssembler.assemble()       ── pure: hook events (matched by the script's pid / gpid, folder
                                        fallback only when one session is in that folder) + CPU with a
                                        60 s quiet hold → working / idle / needs you. While the newest
                                        event says a turn is running (prompt / tool), the turn CPU is used,
                                        so one long tool is not read as idle. A Claude turn counts as running
                                        for 5 minutes after its newest working event, then the CPU decides.
                                        A permission prompt stays "Needs you" until the approved command
                                        starts (a process that began after the prompt, or turn CPU after
                                        it): then the row reads Working again (no hook fires on approval).
                                        A Codex verdict, when there is one, replaces the CPU rule (Needs
                                        you / Finished · your turn)
   evaluateSessionLimits             ── pure rules over the limits and costs just read → [LimitPause]; then
                                        the guard files are synced (see [session-limits.md](session-limits.md))
   evaluateMemoryPause               ── pure MemoryPauseRules over the polled pressure → hold or not; the
                                        `memory` guard file is written or deleted (see [memory-pause.md](memory-pause.md))
   IdleReportRules.updateQuietClocks / items ── pure: since when each session's tree CPU was quiet, then
                                        the "Quiet for a while" list (sessions + LeftoverEngine.quiet)
   AppModel.updateSessionDetails     ── only while the panel is open: git branch per session (.git/HEAD, 30 s
                                        cache) and, for sessions in Terminal / iTerm2, the tab title (see
                                        [session-details.md](session-details.md)); published as `sessionDetails`
   SelfUsage.memoryBytes()           ── Keel's own footprint; SelfUsage.storage() at most once a minute, never while
                                        memory is very tight
   PowerInfo.read()                  ── battery, AC, thermal
   spendSources                      ── copies for the credits and token-burn step: status snapshots, stop events,
                                        the Codex conversations with their rollout times (see
                                        [credits-and-burn.md](credits-and-burn.md))
        │  builds one TickResult
        ▼  DispatchQueue.main.async
 AppModel.apply(result)              ── @Published properties change (main thread only)
   first applyMemoryPause ("Agents paused"), applyFreeze and checkPressureAlert (the memory notification, from the
   polled level; left out only when "Agents paused" really went out in this tick), then observeLimitResets,
   recordUsageHistory, observeSpend (usage credits and sessions using tokens fast), analyticsTick, applySessionLimits, maintainGuards, updateTick (the update schedule, looked at most once a minute)
   notifications (with cooldowns; needs you once per event, "finished" if switched on, one batched
   quiet-for-a-while notice), Agent Awake decision, menu bar state
   (sleep and wake come in on their own: PlatformServices observes NSWorkspace, AppModel+Awake keeps
   a snapshot at sleep and shows the "your Mac slept" notice at wake; the lid check reads the lid at the end of `apply` and at each of those, see [lid-check.md](lid-check.md))
        │
        ├─► StatusItemController (Combine sink on $menuBar) redraws the menu bar icon
        └─► per-screen view models (ChangeForwarder) → SwiftUI views re-render, if the panel is open
```

Then, on `dockerQueue`, the Docker step runs if it is due (see [docker.md](docker.md)): every 30 s while the Memory tab is
open, every 120 s while memory is very tight.

## When memory is very tight

Under the kernel's Critical level (heavy swap, a slow disk, processes that may fail to start) Keel must stay responsive
and do the four things that matter on time: read the pressure, hold the agents, freeze their commands, notify. The
rules are `TickPacing` (KeelCore/Memory, tested in `TickPacingTests`):

- **No pile-up.** `refreshSoon` queues at most one extra tick however often it is asked (pressure events come in
  bursts); the flag is cleared when that tick starts. The timer queues at most one fire (a DispatchSource merges the
  fires that come due while a tick runs), and that merged fire is skipped when it arrives less than 1 s after the
  previous tick ended, so a slow tick is followed by a rest rather than an immediate second slow tick.
- **Nothing blocks the main thread on a process or a file read of the tick.** No subprocess runs in the tick at all:
  `docker` runs on `dockerQueue`, `git` on the worktree, action and library queues, `osascript` (tab titles) on its own
  queue, `pmset` on `lidQueue`; every `Shell.run` has a firm timeout (SIGTERM, SIGKILL a second later, the caller
  released two seconds after that), so a hung `git` / `pmset` / `docker` cannot stall its queue for good. A process
  that cannot be started returns exit code -1 and is treated as "not available". (Quit is the one place the main
  thread waits for the work queue, on purpose: it lets a running tick finish before the guard files are removed and
  frozen commands continued.)
- **Optional reads wait.** Keel's disk use is not measured (the last value stays), profile discovery runs every 60 s
  instead of 10 s, Docker every 120 s instead of 30 s, and the Cleanup tab's automatic refresh after launch waits
  (looked at again every minute; **Check again** still scans at once). Library scans run only when you open the
  tab or press Rescan.
- **The essential path first.** The pressure is the first reading of the tick. On main, the hold, the freeze and the
  memory notification are applied before reset detection, usage stats and everything else. The kernel's pressure
  event also hands Keel's free malloc pages back to macOS (`malloc_zone_pressure_relief`).
- **When Keel is slow anyway.** The `memory` guard file is renewed when less than 90 s of its 2 minutes remain, i.e.
  on the first tick 30 s after the last write (ticks are 2 to 5 s apart under pressure): a tick may be late by about
  85 s before the hold lapses, and a lapse only lets agents go. Frozen commands are continued by the detached
  watchdog 100 s after their stretch began even if no tick comes at all. A guard file that cannot be written (full
  disk) is logged once and tried again on every tick; a freeze record that cannot be written, or a watchdog that
  cannot be started, means nothing is frozen.

## Queues

Worktree scans, size measuring, Docker readings and destructive actions use their own serial queues (`worktreeQueue`, `sizeQueue`, `dockerQueue`, `libraryQueue`, `actionQueue`, `accountQueue` for the account files, the shell hook, `launchctl` and the Claude emails, and `accountCheckQueue` for `codex login status` alone, and `analyticsQueue` for the usage stats queue and its request when the person opted in) and publish results with `DispatchQueue.main.async`.
