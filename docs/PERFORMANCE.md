# Performance: Keel's own memory, CPU, disk and energy

Keel runs all day and part of its pitch is saving memory, so it has to be a good citizen itself. This page says what
Keel does on every tick and what each step costs, the budgets we hold it to (targets to verify on a real Mac, not
measured facts), how to measure it with `scripts/measure-keel.sh` and Instruments, and what to send back.

The flow itself (queues, order, the very-tight-memory rules) is in [flows/tick.md](flows/tick.md).

## The rhythm

| Panel | Memory pressure | Tick every | Leeway (macOS may run it this much later, to batch wake-ups) |
| --- | --- | --- | --- |
| open | any | 2 s | 0.5 s |
| closed | Elevated / Critical | 5 s | 2 s |
| closed | Normal | 15 s | 2 s |

One `DispatchSourceTimer` for the whole app, on the serial `workQueue` (qos `.utility`). The numbers live in
`KeelCore/Memory/TickPacing.swift`; `TickPacingTests` checks that the slowest tick plus its leeway fits the 17 s CPU
sample window `SessionAssembler` assumes. A kernel memory-pressure event or an action asks for at most one extra tick
(`refreshSoon`). There is no other repeating timer: no SwiftUI `TimelineView` outside the first-launch intro, no
looping animation, and no `ProcessInfo.beginActivity` except while a lid-closed run or a lid check is active
(`AppModel+LidCheck.swift`; it does not keep the Mac awake). App Nap may stretch the closed-panel ticks; nothing in
Keel depends on them being punctual except the lid check, which holds the activity for exactly that reason.

## What one tick does, and what it costs

"Busy Mac" below means about 600 processes (about 400 of them the user's), 8 agent sessions, 4 Codex sessions whose
rollout logs are 50 MB each and being written. The times are rough estimates from reading the code (one core of an
Apple silicon Mac); verify them with Time Profiler (below) before acting on them.

### Work queue (`AppModel.tick`)

| Step | When | Work on a busy Mac | Rough cost |
| --- | --- | --- | --- |
| `MemoryMonitor.sample` | every tick | `host_statistics64` and two `sysctl`s | < 0.05 ms |
| `ProcessScanner.scan`: the process list | every tick | one `proc_listpids` (all 600 pids), one `proc_pidinfo(BSDINFO)` per pid (needed to know the owner: O(all processes)), then one `proc_pid_rusage` per own process (~400). Static facts (path, kind, arguments) are cached per pid and start time; only dead pids are removed from the cache | 1 to 2 ms |
| ... a process seen for the first time | once per process | `proc_pidpath`; for candidates (node, python, claude, codex, dev tools) one `KERN_PROCARGS2` sysctl into a 1 MB buffer (see "Left for later") | 0.2 to 0.5 ms each |
| ... agents' folders | every tick | `proc_pidinfo(VNODEPATHINFO)` per agent process | < 0.1 ms |
| ... sockets | every 4th scan | `PROC_PIDLISTFDS` plus one call per socket, for dev-server candidates and at most 80 processes below a Codex service | 0.1 to 2 ms |
| `LeftoverEngine` + `ReportBuilder` | every tick | O(processes) grouping; an ancestor walk (at most 32 hops) per leftover candidate and per listed group member; guard checks (string matching) for the 50 listed members of each carried group and every hidden stop target; a bundle-name search in each process path. Only the AI apps and the 8 biggest other apps are carried | 3 to 8 ms: the largest CPU item |
| `LeakDetector` | every tick | at most 11 minutes of points per agent (330 at 2 s) | < 0.1 ms |
| `ClaudeIntegration.readState` | every tick | two directory listings (with size and modification time). Only files that changed since the last tick are opened and JSON-parsed; the rest come from a per-file cache (new in this pass: before, every status and event file of the last 24 hours was read and parsed on every tick) | ~0.2 ms + ~0.05 ms per changed file (was ~0.05 to 0.1 ms per file, e.g. 2 to 4 ms for 40 files) |
| Claude login check | rare | `.claude.json` (can be several MB) is read only when a profile's numbers could make a reset event | 0 most ticks |
| `CodexLimitsReader.readDetailed` | at most once a minute | up to 7 folder listings, 12 file attributes, and the last 256 KB of up to 4 rollouts. A rollout whose size and time did not change is not read again (new in this pass) | ≤ 1 MB read per minute; none while no Codex runs |
| Profile discovery | every 10 s (60 s when very tight) | lists the home folder, checks marker files, reads and parses each profile's `settings.json` | ~0.5 ms |
| `codexTurnVerdicts` | every tick, per Codex session | one stat of the rollout; when it changed, the last 64 KB is read and each line JSON-parsed (a busy session: every tick). The open-file lookup (`PROC_PIDLISTFDS` and a path per descriptor) and the service index run every 30 s; a file's first line (at most 256 KB) is read once; the back-search for a turn boundary (at most 1 MB) once per file. A 50 MB log costs the same as a 1 MB one | 0.5 to 1.5 ms per busy session (2 to 6 ms for 4) |
| `CodexCommandProbe` | only while a Codex call waits | `KERN_PROCARGS2` for at most 64 new processes per tick, once per process | 0 normally; up to tens of ms in a burst |
| `SessionAssembler`, `SessionActivity`, `IdleReportRules` | every tick | pure; O(sessions x events) | < 0.5 ms |
| Session limits, memory pause, freeze | every tick | pure rules; a guard file is written only when it must change (the memory file is renewed every ~30 s during a hold) | ~0 |
| `SubagentFiles.read` | every tick | lists the subagents folder, reads each state file (16 KB at most) and stats its log; no cache | ~0.05 ms per running subagent |
| Session details | panel open only | `.git/HEAD` per session folder every 30 s; tab titles via `osascript` every 15 s on its own queue | small |
| `SelfUsage` | every tick / once a minute | Keel's footprint (one call); its disk use (a walk of Keel.app, its support folder and caches) once a minute, never while very tight | < 0.05 ms / 1 to 5 ms a minute |
| `PowerInfo.read` | every tick | `IOPSCopyPowerSourcesInfo` | ~0.1 ms |
| Service idle clocks to `UserDefaults` | at most once a minute | now only when they changed (most Macs: never) | 0 normally |
| Docker | Memory tab open only | `docker ps` / `docker stats` on `dockerQueue`, at most every 30 s (120 s when very tight) | a process start each time |

Estimated total on a busy Mac: 10 to 25 ms of CPU per tick, i.e. about 0.5 to 1.3 % of one core with the panel open
(every 2 s) and 0.07 to 0.17 % with it closed (every 15 s). On a quiet Mac (2 sessions, no Codex) a few ms per tick.

### Main thread (`AppModel.apply`)

About 25 guarded compare-and-assign steps (`if x != new { x = new }`, so an unchanged value never re-renders), the
notification rules, the menu bar state (tooltip strings; the icon is redrawn only when what it draws changes,
`StatusItemController.IconKey`), Agent Awake (it asks whether an external display is attached), the lid check (one
IOKit registry read per tick), the guard key (a stat per Codex folder while Session limits or the memory pause is on),
the usage history, credits and burn rules (saved at most once a minute when changed). No file is read on the main
thread in a normal tick. Estimate: 0.5 to 1 ms.

### SwiftUI

The panel's views and view models exist only while it is open (released on close, followed by
`malloc_zone_pressure_relief`). While it is open, the system memory numbers change on every tick, so the visible tab
re-renders every 2 s; that is the live screen. Row lists animate only when rows arrive or leave (`rowKey`), never for
numbers. A bar (`MiniBar`) animates only when its drawn length moves by half a point or more (new in this pass: the
Memory tab's group bars are shares of the biggest group, which move a little on every tick, and each move started a
250 ms animation on every visible row, so the panel was re-rendering about an eighth of the time for nothing visible).

### What stays bounded

Every dictionary keyed by pid, session or conversation is filtered to live keys on every tick (`LeftoverEngine`,
`ProcessScanner`, `SessionActivity`, the quiet clocks, the notification bookkeeping, the Codex reader and probe, the
subagent clock). Caches with no natural key set have a cap: `GitBranchReader` 64 folders, the rollout first-line cache
512 paths, the Claude state-file cache and the Codex limits cache only the files listed by their last read. History:
`LeakDetector` 11 minutes per agent, resets 20 events, the usage history its retention window. Long-lived formatters
are static (`Fmt`, `ClaudeStatusParser`, `CodexTurnRules`).

## Budgets (targets to verify)

These are the numbers we expect Keel to meet. They have not been measured on every kind of Mac; treat a miss as
something to investigate, not as proof of a bug.

| What | Target | How to see it |
| --- | --- | --- |
| Physical footprint, panel closed, steady | under ~60 MB | `footprint`, Activity Monitor "Memory", the script |
| Footprint with the panel open | under ~90 MB, back near the closed level within a minute of closing | the script with `--panel` |
| Footprint growth over an hour with nothing changing | none (a few MB of noise at most) | the script's "growth" over a 60 min run |
| CPU, panel closed, idle Mac | under 0.5 % average | the script, Activity Monitor "% CPU" |
| CPU, panel open | under ~3 % average | the script with `--panel` |
| One tick on a busy Mac | under ~50 ms of CPU (work queue) | Time Profiler |
| Main thread per tick | under ~5 ms, never a file read | Time Profiler, main thread only |
| Energy, panel closed | Activity Monitor "Energy Impact" near 0, "Idle Wake Ups" well under 1 per second | Activity Monitor, Energy tab |
| Disk writes, panel closed, idle | a few KB per hour (settings-style files only when something changed) | `sudo fs_usage -w -f filesys Keel` |
| Threads and open files | flat over time | the script |

## How to measure

### 1. The script (no setup)

```
scripts/measure-keel.sh                 # 10 minutes with the panel closed
scripts/measure-keel.sh --panel         # 10 minutes: closed for the first 5, then it beeps: open the panel
scripts/measure-keel.sh --minutes 60    # the leak check: leave the Mac alone
```

It finds Keel with `pgrep -x Keel` (or `--pid`), samples every 5 seconds (`--interval`), and writes a CSV
(`--out`, default `./keel-measure-<date>.csv`) with: physical footprint (`footprint -p`, or `vmmap --summary`), RSS and
%CPU (`ps`), CPU and energy impact from a 1 s `top` sample (`top -l 2 -s 1 -stats pid,cpu,power`), threads
(`ps -M`) and open files (`lsof`). The summary gives min / average / max footprint, average / max CPU and energy, and
the growth from the first quarter of the run to the last; with `--panel` each half is summarised on its own.
`ps`'s %CPU is a decaying average; the `top_cpu_pct` column is the better number.

### 2. Activity Monitor

View > Columns: Memory, Real Memory, % CPU, Idle Wake Ups, Energy Impact, Threads, Ports. Watch Keel for a few minutes
with the panel closed, then open. The Energy tab's "Avg Energy Impact" over a few hours is the best single energy
number.

### 3. Instruments (Xcode > Open Developer Tool > Instruments)

Use a Release build (`scripts/build-app.sh`); a debug build is several times slower.

- **Time Profiler.** Attach to the running Keel, record 2 minutes with the panel open on the Memory tab, then 2 with it
  closed. Turn on "Separate by Thread" and "Hide System Libraries", then look at the `app.keel.work` thread: expected on
  top are `ProcessScanner.scan`, `ReportBuilder.build` / `makeMembers` / `LeftoverGuards.reason`,
  `CodexRolloutReader.read` (with busy Codex sessions) and `ClaudeIntegration.readState`. On the main thread: `apply`
  and SwiftUI's graph updates. Note the heaviest stack and its share.
- **Allocations.** Record, then open and close the panel 10 times, pressing "Mark Generation" after each close. Each
  generation after the first should be close to 0 bytes persistent. Also look at "All Heap & Anonymous VM" over 10
  minutes with the panel closed: it should be flat.
- **Leaks.** Record 10 minutes with normal use (open the panel, switch tabs, close it). Any leaked object type that
  repeats is worth reporting. From Terminal the same check is `leaks Keel` (and `heap Keel` for what fills the heap).
- **System Trace** (only if wake-ups look high): how often the `app.keel.work` thread wakes. Expect one wake per tick.

Other one-liners: `vmmap --summary Keel` (the footprint by region), `sample Keel 10 -file ~/Desktop/keel.sample.txt`
(a 10 s CPU sample), `sudo powermetrics --samplers tasks --show-process-energy -i 5000 -n 12 | grep -i keel` (energy),
`sudo fs_usage -w -f filesys Keel` for 30 s (file activity: expect the two state-folder listings per tick and reads of
files that changed only).

## What to send back

1. The script's summary and CSV for a 10 minute closed run and a 10 minute `--panel` run, plus a 60 minute run if
   the footprint grew.
2. The Activity Monitor numbers for Keel: Memory, % CPU, Idle Wake Ups, Energy Impact, Avg Energy Impact, Threads.
3. The context: macOS version, Mac model and RAM, Keel version, how many processes (`ps -A | wc -l`), how many Claude
   Code and Codex sessions were running, whether Codex was busy, whether Docker was running, and which tab was open.
4. For anything over budget: a Time Profiler trace (or `sample Keel 10` output) taken while it happens, and for
   growth, the Allocations generations or `leaks Keel` output.

## Left for later

Found in the audit and not changed (each is safe today; these are the next wins, in order of value):

- **The 1 MB argument buffer.** `Libproc.rawArgs` allocates and zero-fills `kern.argmax` (1 MB) for every
  `KERN_PROCARGS2` read and then copies the used part. It runs once per new candidate process in the scan and for up
  to 64 processes per tick in `CodexCommandProbe`. Asking the size first (`sysctl` with a nil buffer should report the
  process's argument length; check it against a long command line before relying on it) or reusing one buffer per
  queue would remove most of that work and the transient
  footprint. `Core/` was outside this pass.
- **Member lists while the panel is closed.** `ReportBuilder` builds the 50-member lists (with ancestor walks and guard
  checks) for every carried app group on every tick, though only the open Memory tab shows them; agent sessions need
  theirs (the hook-event matching uses the tree's pids). Skipping the app groups' members while the panel is closed
  would cut the largest CPU item roughly in half on a closed panel, but the first frame after opening needs care.
- **`bundleName` and the guard checks.** `ProcInfo.bundleName` is a computed `range(of: ".app/")` on the path, called
  for every process several times per tick; the guard checks lowercase names and command lines for every member. Both
  could be computed once per process lifetime in `ProcessScanner`'s static cache.
- **Codex tails.** A busy rollout is re-parsed in full (the last 64 KB) on every tick it grows. Since the file only
  grows, the lines already parsed could be kept by their end offset and only new lines parsed.
- **Subagent state files** are read on every tick without a size and time cache (`SubagentFiles.read`), unlike the
  status and event files now.
- **The lid check** reads the IOKit registry (`IOServiceGetMatchingService` + a property) on the main thread on every
  tick; keeping the service handle, or reading it only while a lid check or lid-closed run is relevant, would help.
- **Formatters made per call** on the main thread: `ResetNotice.format` (the menu bar tooltip and the Now tab, for 24
  hours after an early reset) and `SessionLimitText.format` (while a pause is shown). Caching one formatter per
  pattern and time zone would remove them.
- **Keel.app's size** is walked once a minute with the data folders, though it cannot change while Keel runs.
