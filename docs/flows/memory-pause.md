# Flow: Pause agents when memory is tight (and the memory notification)

On screen: Settings > Pause agents > "When memory is tight" (Off / When very tight / As soon as it gets tight), the "Paused for memory" block
on the Now tab with **Resume now**, and the "Memory is getting tight / very tight" and "Agents paused" notifications.
In code: `Config.pauseOnMemory`, `MemoryPauseRules`, the `memory` guard file, `PressureAlertRules`. The opt-in extra,
**Also freeze running commands** (`Config.freezeCommandsOnMemory`, `FreezeRules`, `FreezeSchedule`, `ProcessFreezer`), is the last section.

## The memory notification

```
 every tick  workQueue: MemoryMonitor.sample()  -> sysctl kern.memorystatus_vm_pressure_level (1 / 2 / 4)
        |  TickResult.memory
        v  main: AppModel.apply -> checkPressureAlert(level:now:)
 PressureAlertRules.step(state, level, warnAt, now)  -> (new state, nil | .gettingTight | .veryTight)
        |  alert?
        v  notifyPressure: platform.notify / notifyLeftovers (Review action when leftovers exist)
           ids "pressure-warning" and "pressure-critical", cooldown handled by the rule (10 min per level)
```

The alert comes from the polled level, the same one the header and the menu bar show. The kernel's memory-pressure event
(`DispatchSource.makeMemoryPressureSource`) is kept only to ask for an extra tick (`refreshSoon`, at most one queued) and to hand
Keel's free malloc pages back to macOS: it does not arrive for a
level that was already there at launch and may not be delivered at all, and a second source would double the alerts.
Rules (`PressureAlertRulesTests`): a rise into an alerting level alerts (Normal to Elevated only when the Settings > Alerts and prompts "Memory alert" is "When it gets tight";
anything to Critical); the first reading after launch counts; Elevated to Critical always alerts; each level has its own 10 minute
cooldown; staying at a level never repeats; after about a minute at Normal a new rise may alert again.
The alert is always sent, so a short spike is never missed. One notification, not two: when a hold begins about 10 seconds
later, its "Agents paused" notification ("Memory is very tight. They'll carry on when memory frees up.", Review action with
leftovers) reuses the alert's id (`AppModel.pressureNotificationId`), so it replaces the alert in Notification Center instead of
adding a second one. It is sent at most once every 10 minutes (`lastMemoryPauseNotice`); a click opens the Now tab while the hold lasts.
The alert is left out only when "Agents paused" really went out in the same tick (`applyMemoryPause` returns whether it
did): a hold that begins while its notice is in that 10 minute cooldown no longer swallows a "Memory is very tight" alert.
Both are applied first in `apply`, before any other work of the tick (see [tick.md](tick.md#when-memory-is-very-tight)).

## The memory pause

```
 turn on  Settings > Pause agents > "When memory is tight" (When very tight / As soon as it gets tight)
            -> AppModel.requestMemoryPause: off -> a level shows the SAME confirm card as Session limits
               (guardInstallDetails: the script, each settings.json / hooks.json, backups, /hooks trust)
            -> turnOnMemoryPause: Config.pauseOnMemory = level, reconcileGuards(allowWait: true)
               = ClaudeIntegration.addGuard / CodexHooksFile.addGuard with the long PreToolUse timeout (600 s);
               an entry from an earlier Keel with the short one (5 s) is fixed in place, nothing else changes
 tick     workQueue: evaluateMemoryPause(pressure, config, now)
            MemoryPauseRules.step(workMemoryPause, setting, pressure, now)
               enter: pressure at / above the level for 10 s     lift: below the level for 30 s
               cap: never more than 30 min in a row               Resume now: no new hold until 30 s below once
            paused     -> GuardFiles.syncMemory(reason, now): guard/memory = expiry (now + 2 min) + one sentence,
                          rewritten when less than 90 s remain; a write the disk refuses (full) is logged once
                          and tried again every tick (the old file just expires: agents go on)
            not paused -> GuardFiles.syncMemory(nil): the file is deleted
          TickResult.memoryPause (status, started, ended, heldSeconds)
              |
              v  main: AppModel.apply -> applyMemoryPause
          memoryPause -> Now tab "Paused for memory" block; one notification "Agents paused" when a hold begins (replaces the pressure alert: same id,
          Review action when leftovers exist), none when it lifts; usage events memory_pause_started / memory_pause_lifted
 agent    Claude Code / Codex run  keel-guard.sh <claude|codex> <PreToolUse|UserPromptSubmit>
            limit pause (claude-<key>, codex-<key>, session-<id>) live  -> stop JSON, as before (wins over memory)
            else, PreToolUse only, guard/memory live -> WAIT (sleep 2, poll) until the file is gone or expired, at most 540 s
                  (an optional third argument), then exit 0: the step runs; at the cap the next step waits again
            UserPromptSubmit never waits for memory
 Resume   Now tab "Resume now" -> NowViewModel.resumeMemoryPause -> AppModel.resumeMemoryPause
            -> main: block removed at once;  workQueue: MemoryPauseRules.manualResume, file deleted, result back to main
 turn off Settings Off -> Config.pauseOnMemory = .off, the file goes at the next tick, the hooks are removed unless the
            Session limits switch still needs them (guardWanted = limits on OR a memory level chosen)
 launch / quit  GuardFiles.removeAll (async at start, workQueue.sync in shutdown) deletes the memory file too
```

Why a waiting hook and not SIGSTOP: [DECISIONS.md](../DECISIONS.md), "Pause agents when memory is tight". What it can and cannot do:
holding an agent stops it starting new work (builds, tests, servers, more tool calls) and so stops it adding to memory use; it does not
free memory the agent already uses. Only agents that are working are held (an idle agent runs no tool call), and only a memory pause
resumes by itself: a pause near a limit still waits for **Resume**.

## Also freeze running commands (opt-in)

A hold stops an agent at its NEXT step; a build or test it already started keeps running and keeps using memory.
Settings > Pause agents shows a second switch right under the choice (only while the choice is not Off): **Also freeze running
commands**. Off by default (`Config.freezeCommandsOnMemory`).

```
 every tick  workQueue, right after evaluateMemoryPause:
   evaluateFreeze(pressure, sessions, config, now)
     settingOn = freezeCommandsOnMemory AND pauseOnMemory != off AND a folder has the guard
     FreezeSchedule.step(workFreeze, settingOn, holdActive = workMemoryPause.isPaused, critical = pressure == .critical, now)
       begin   hold active AND polled pressure Critical (whatever level the hold was chosen at), and no rest is due
       keep    frozen: freeze commands that started since (until the stretch ends)
       thaw    in this order: setting off (reason off) | hold lifted (recovered) | 90 s frozen (cap, then 30 s rest) |
               below Critical for 10 s in a row (recovered)
     begin / keep -> roots = working Claude Code and Codex sessions (pid + start time)
                  -> FreezeSnapshotReader.snapshot(roots)   libproc: every pid's parent; path + arguments only below the roots
                  -> FreezeRules.select(...)                descendants minus the exclusions below, oldest first
                  -> ProcessFreezer.freeze(keys)            1. verify (pid, start time)   2. write frozen-commands.json
                                                            3. start the watchdog (cannot start: nothing is frozen)
                                                            4. kill(pid, SIGSTOP), verified again
     thaw        -> ProcessFreezer.thawAll()                verify (pid, start time) again, kill(pid, SIGCONT), delete the file
   TickResult.freeze (frozenCount, started, thawed + seconds)
        v  main: applyFreeze -> frozenCommandCount -> Now: "N commands frozen." in the "Agents paused" block (nothing at 0)
                              -> usage events commands_frozen [count] and commands_thawed [reason, duration]
 Resume now   main: count 0 at once; workQueue: manualThawFreeze (reason manual) -- the hold is lifted and suppressed too
 turn off     the switch or the memory choice Off -> refreshSoon -> the next tick thaws (reason off)
 launch       startFreezeRecovery (workQueue, before the first tick): ProcessFreezer.thawLeftovers()
 quit         shutdown -> shutdownSessionLimits (sets workShuttingDown) -> shutdownFreeze (workQueue.sync: thawAll, reason quit)
```

**What is frozen.** Every process BELOW a working Claude Code or Codex session process (children, grandchildren ...),
owned by the current user, with a readable start time. **What never is** (`FreezeExclusion`): the agent itself (freezing a
foreground terminal process triggers shell job control and breaks the session; an agent process below a session, such as the
native `codex` under its npm wrapper, is skipped too but its commands are not); MCP servers and everything below them (an in-flight
MCP call would hang); the Codex helper and everything below it; Keel's own pid and its scripts (`keel-*.sh`, the
old `tend-*.sh`) with whatever they started (the guard's `sleep`); other users' processes; zombies; processes already stopped
by someone else; anything inside an `.app` bundle (terminals, editors, browsers); macOS's own folders (`/System`, `/usr/libexec`,
`/usr/sbin`, `/sbin`, `/Library/Apple`, `/usr/lib`). A frozen parent shell and its frozen child are fine.

**Limits so nothing gets stuck.** At most 90 s frozen in a row, then at least 30 s running before another stretch (if still Very
tight). Commands that start during a stretch are frozen on the next tick, until the stretch ends. Everything continues at once on:
pressure below Critical for 10 s, Resume now, the hold lifting, the switch or the memory choice turned off, and quit.

**Crash safety.** (1) The identities (pid + start time, nothing else) are written to `Application Support/Keel/frozen-commands.json`
(atomic, 0600) BEFORE the first SIGSTOP and the file is deleted when everything is continued; if it cannot be written nothing is
frozen. At launch every recorded identity that still matches gets SIGCONT and the file is deleted. (2) When commands are frozen a
detached `/bin/sh -c 'sleep N; kill -CONT <pids> 2>/dev/null'` is started (pids are integers, validated; N is 100 for the first batch of
a stretch and shorter for a later batch so they all end together), not waited on, so a Keel that crashed and is never relaunched still
continues everything about 100 s after the stretch began. SIGCONT to a process that is not stopped does nothing. If the
watchdog cannot be started (on a Mac this short on memory a process can fail to spawn), that batch is not frozen and the
record goes back to what it was: no SIGSTOP without both safety nets. Why a stopped
process is safe to hold for a while: it keeps its memory and its sockets, and carries on where it was; a command frozen past its
agent's own time limit may be stopped and retried by the agent.

A hold lapses by itself: the `memory` file expires 2 minutes after the last write, so a Keel that quits or crashes lets the agents go
within 2 minutes (and the file is deleted at launch and at quit). See `Sources/KeelCore/SessionLimits/README.md` and
`Sources/Keel/SessionLimits/README.md`. Checks that need a Mac: [Manual tests](../MANUAL_TESTS.md#pause-agents-when-memory-is-tight).
