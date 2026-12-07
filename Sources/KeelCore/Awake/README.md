# Awake (KeelCore side)

This folder is the engine behind the **Agent Awake** switch at the bottom of the panel: it decides
whether the Mac should be kept from idle sleep right now, writes the one-line status shown next to
the switch, holds or releases the macOS power assertion, reads battery and heat, words the
"your Mac slept" notice, and holds the engine of the opt-in **lid-closed mode** (rules, the root
command, the `pmset` readers; see [Lid-closed mode](#lid-closed-mode-opt-in-asks-for-your-password)). It has
no UI. The switch, the per-tick wiring, the sleep and wake observers, the password prompt and the footer view
are in `Sources/Keel/Awake/` and `Sources/Keel/App/` (read the Awake README there).

Written for a senior React/TypeScript developer who is new to Swift. No file here imports SwiftUI or
AppKit (it uses IOKit).

## What, why, how

**What the user sees.** One short status line with a switch (the row's tooltip, `AwakeRules.footerHelp`,
explains the lid). The line is one of:

- *Agent Awake is off*
- *Keeping your Mac awake while agents work · stops at 25% battery*
- *Keeping your Mac awake while agents work · lid can close* (external display and power)
- *Agent Awake is on · no agent is working* (switch on, nothing has worked for 10 minutes; the assertion is released)
- *Agent Awake is waiting · the Mac is hot*, *Agent Awake is waiting · the battery is at 22%* (it goes on by
  itself), *Agent Awake turned off after 4 hours* (the switch is off and the sentence stays visible). No line says
  "paused": that word promised a comeback the time limit does not make. `letGoNotice` gives the notification for each.

After the Mac wakes from a sleep that interrupted an agent: a notice "Your Mac slept while
Claude Code in dunder was working" (the session named by `NoticeNames.session`). It explains clamshell mode only on
a MacBook while Agent Awake was holding (`sleepInterruptedWork(hasLid:letGoReason:)`); a Mac without a lid gets
`sleepNoticeBodyNoLid`, and an Agent Awake that had let go says why (`sleepNoticeBodyLetGo`).

**Why.** Agents run for a long time with the screen untouched; an idle Mac sleeps and kills the run.
Decisions from `docs/DECISIONS.md`:

- *Idle sleep only, lid-open only, by default.* The assertion is `PreventUserIdleSystemSleep`. Closing
  the lid of a MacBook still sleeps it. Surviving a closed lid is a separate opt-in mode (below) that
  needs the admin password; the assertion itself never changes any system sleep setting.
- *Safety pauses beat the switch.* The rules are checked in a fixed order and the first match wins:
  off, then a 4-hour limit (the switch turns itself off), then a hot Mac (serious or critical thermal
  state), then low battery (on battery only, at or below the floor, 25 % by default, never below
  10 %), then "no agent worked in the last 10 minutes", and only then hold.
- *Off at every launch.* The switch is not saved; a Mac that was left awake by yesterday's choice
  would be a surprise.
- *Say it once.* A safety pause notifies once per pause (cooldown one hour), not on every tick.
- *Clamshell is a hint, not a promise.* If the Mac is on its power adapter and has an external display
  the footer says the lid can close; macOS also wants an external keyboard or mouse, which Keel cannot
  see, so the wording is "can".

**How.**

```
every tick (AppModel.tick -> apply), and when the switch is flipped
  PowerInfo.read()                         IOPSCopyPowerSourcesInfo -> onAC, battery %, thermal state
  lastAgentWork                            newest time any session was Working and countsAsWork
  platform.hasExternalDisplay()            NSScreen (app side) -> AwakeRules.clamshellPossible
        v
  AwakeRules.decide(enabled, lastAgentWork, onAC, batteryPercent, floor, thermal, enabledAt, now, clamshell)
        -> AwakeDecision { hold, line, safetyReason, autoDisable }
        v
  AgentAwakeController.hold() / release()  IOPMAssertionCreateWithName / IOPMAssertionRelease
```

In React terms: `AwakeRules.decide` is a pure `useMemo`-style selector from inputs to
`{ hold, line }`; `AgentAwakeController` is the effect that applies it (`useEffect(() => hold ? acquire()
: release(), [hold])`), idempotent like a well-written subscription.

## Lid-closed mode (opt-in, asks for your password)

**What the user sees.** Settings → Lid-closed mode → "Keep running with the lid closed (asks for your
password)", off by default, with a stepper for the longest run (1 to 8 hours, 4 by default). The first
time it is turned on, a confirm card says: while agents work with the lid closed your Mac stays fully
on (and the Apple menu cannot put it to sleep either), use it on a desk with airflow and never in a
bag, Keel asks for your password when a run starts, the same prompt adds one small startup file that
turns normal sleep back on if a run is cut short, and normal sleep comes back when agents have been idle
for 10 minutes, the battery reaches N%, the Mac gets hot, Keel quits, or after N hours. The footer then
reads "Keeping your Mac awake with the lid closed until 2:30 am · stops at 25% battery" while it runs (the clock is the 12-hour "h:mm am/pm" of `LidModeRules.clockText`), and
"Lid-closed mode is on · start it when an agent works" (`LidModeRules.armedLine`) while it waits for an agent. A run never
starts by itself: once an agent works the footer offers "Start lid-closed mode" (`offerLine`, `offerButton`, the Later
notification `offerNoticeTitle` / `offerNoticeBody`), and only that click opens the password prompt. With the setting on, Agent Awake
starts on at every launch and its 4-hour limit starts over instead of switching it off; each run is capped by "Longest run". The whole section is left out on a Mac
without a battery (no lid).

**Why it is built this way.** The user asked for it and chose the version that asks for the admin
password and has a watchdog that always restores sleep (2026-10-22, see `docs/DECISIONS.md`). It turns
off a system safeguard (a closed lid sleeping the Mac), so the safety rules are part of the design:

- *The root script is a constant compiled into the app* (`LidModeCommand.script`). It is never read
  from a file, so no file a user can write ever runs as root.
- *Only validated values reach it.* Four whole numbers and one path travel after the quoted script as
  positional parameters (`$1` to `$5`); the script text has no placeholders. `LidModeCommand.build`
  returns nil for anything out of range, and the script checks the digits again itself.
- *The root shell starts clean.* The command begins with `/usr/bin/env -i PATH=... LC_ALL=C /bin/sh -c`,
  and the process that shows the prompt (a child `osascript`, see `Keel/App/PrivilegedRunner`) has a clean
  environment too. `do shell script` starts its root shell with its parent's environment, so Keel's own
  `SHELLOPTS`, `PS4` or `BASH_FUNC_*` variables could otherwise run code as root; `env -i` alone is not
  enough, because the outer `/bin/sh -c` starts before `env` runs.
- *Every way out restores sleep.* The starter has traps on EXIT, INT and TERM that run
  `pmset -a disablesleep 0` until the detached watchdog is running; the watchdog has its own EXIT handler
  (it also runs on TERM) and its loop ends on any stop condition. A watchdog killed with SIGKILL cannot do
  this, which is what the startup file below and the leftover check are for. (INT is ignored in a
  background process, so the watchdog's INT trap never fires.) Sleep is switched off with
  `pmset -a disablesleep 1` and then read back with `pmset -g`: `pmset` prints a failure and still exits 0,
  so without the read-back a write that did not land would look like a run.
- *One startup file (the user's choice, 2026-10-22).* Before it switches sleep off, the script writes
  `/Library/LaunchDaemons/app.keel.lid-restore.plist`, a constant plist with `RunAtLoad` that runs
  `/usr/bin/pmset -a disablesleep 0` at the next startup. `pmset` stores the setting on disk and macOS
  applies it again at boot (PMSettings.m), so without this file a crash, a power loss or a SIGKILL would
  leave the Mac unable to sleep even after a restart. The file is the script's only addition to the
  system: its text is a literal in the script (no variable reaches it); root writes it into a folder
  that only root can write (the script refuses unless `/Library/LaunchDaemons` is a real folder, not a
  symlink, owned by root, with no group or other write bit), atomically (`mktemp` in the same folder, then
  `chown root:wheel`, `chmod 0644`, `mv -f`); if any step fails the script exits 8 before sleep is touched.
  A normal end removes it, but only after `pmset -g` reads `SleepDisabled 0` (if the write did not land,
  the file stays and the next startup restores sleep). A SIGKILL keeps it, on purpose. The file is not
  loaded during the run: launchd reads the folder at startup. The leftover card's restore command removes
  it too (`/usr/bin/pmset -a disablesleep 0; /bin/rm -f <the file>`).
- *The password prompt appears only after the user turned the setting on and accepted the warning
  card* (`Config.lidModeEnabled` cannot be true while `lidModeWarned` is false, not even in a
  hand-edited file), and then only when an agent is working. A cancelled prompt is not asked again
  until agents have been idle for 10 minutes; after two cancels in a row, or a start that failed, it is
  not asked again until the setting is toggled.
- *Nothing else is installed.* No helper, no always-running daemon. The watchdog is one background
  process that exits when its work is done; the startup file above exists only during a run (and after a
  run that did not end normally).

**How it runs.**

```
refreshLidMode (every tick, after the Agent Awake decision)        [Keel/Awake/AppModel+LidMode]
  LidModeRules.engage(inputs) == .engage ?   setting on, Agent Awake on, agent Working (countsAsWork),
                                             on AC or battery above the floor, thermal below serious
  no leftover card, no restore prompt, no live watchdog (PmsetReader.watchdogAlive)  else it waits
  deadline = min(now + hours, Agent Awake's own limit);  under 10 minutes left -> it waits
  LidModeCommand.build(...)                  deadline, floor, Keel's pid, Keel's start time, request path
  create <support>/lid-awake/request         (the request file; 0600 in a 0700 folder)
  config.lidRunOpen = true                   (saved before the prompt is answered)
  PrivilegedRunner: a child /usr/bin/osascript, clean environment, no timer:    [Keel/App/PrivilegedRunner]
        do shell script "<cmd>" with administrator privileges with prompt "..."
        |
        v   as root:  /usr/bin/env -i PATH=... LC_ALL=C /bin/sh -c '<script>' keel-lid-watch DEADLINE FLOOR PID START 'REQUEST'
  1. digits only? request file there? Keel's pid still has the recorded start time?     (exit 2, 3, 4)
  2. a live watchdog is already named in /var/run/keel-lid-awake.pid?  -> exit 5, nothing changes
  3. write the startup plist (I), or exit 8 before sleep is touched
  4. traps on EXIT INT TERM -> pmset -a disablesleep 0 and U;  pmset -a disablesleep 1; read it back (else exit 6)
  5. ( trap "" HUP; ME=...; X; L; pmset -a disablesleep 0; maybe sleepnow ) </dev/null >/dev/null 2>&1 &
  6. echo $! > /var/run/keel-lid-awake.pid;  trap - EXIT INT TERM;  exit 0       (the call returns)
```

Exit 5 is the busy case: Keel answers `AdminError.busy`, removes its request, and waits in "Restoring
normal sleep…" for the old watchdog to end before it asks again. Exit 3 means the request file was gone
when the password was finally typed (Keel withdrew it), which is the point.

The loop `L` wakes every 20 seconds and ends (restoring sleep, removing the pid file) on the first of:

1. the deadline epoch has passed;
2. 8 hours have passed since the watchdog's own start, whatever the deadline says;
3. the request file no longer exists;
4. Keel's pid is gone, or `ps -o lstart=` for that pid no longer matches the start time recorded at
   launch (a reused pid is not Keel). The recorded time is formatted again on every pass, so a time-zone
   change does not look like a different process;
5. on battery power, the battery (parsed from `pmset -g batt`) is at or below the floor, or cannot be
   read;
6. Intel: `pmset -g therm` prints `Thermal Warning Level = n` with n above 0 (level 0 is normal), or
   `CPU_Speed_Limit` is under 100;
7. any Mac: `notifyutil -g com.apple.system.thermalpressurelevel` reads 2 (heavy) or higher. This is the
   level `ProcessInfo.thermalState` maps to `.serious`; on Apple silicon `pmset -g therm` prints only
   "No ... recorded" notes, so without this a hung Keel would never see heat. A missing or unreadable
   value counts as fine.

At the end of every pass it also touches the pid file (`touch -c`, which never creates the file): the
heartbeat Keel reads. It waits with `sleep 20 & wait $!`, so a TERM is handled at once instead of after
up to 20 seconds.

**After a normal end** the watchdog turns sleep back on, and if the lid is closed and macOS would have
slept on lid close (`ioreg` shows `AppleClamshellState = Yes` and `AppleClamshellCausesSleep = Yes`: no
external display with power) it runs `pmset sleepnow`. Turning `disablesleep` off does not make macOS look
at a closed lid again, so without this a Mac with the lid shut stays awake while anything else (Agent
Awake's own assertion, an agent's) holds off idle sleep. It is never done from the TERM trap, which can
be a shutdown.

**How Keel ends it.** Keel deletes the request file when Agent Awake turns off or lets go (no agent
work for 10 minutes, heat, low battery, its time limit), when the setting is turned off, when the
longest-run deadline passes, and when Keel quits (`applicationWillTerminate`). The watchdog then
restores sleep within 20 seconds, and the footer reads "Restoring normal sleep…" until `pmset -g`
reports `SleepDisabled 0`. "Restore normal sleep now" in Settings does the same (no password needed).
After a stop for heat, battery or the time limit Keel does not ask again until the next agent turn.

**Reading the state needs no admin.** `PmsetParser` is pure: `sleepDisabled(from:)` for `pmset -g`,
`battery(from:)` for `pmset -g batt` (AC or battery, internal battery percent) and `thermal(from:)`
for `pmset -g therm`. At run time only `sleepDisabled` is used; the other two are the reference the tests
hold the script's meaning against (the script reads the same text itself). `PmsetReader` runs `pmset -g`
and judges the watchdog by its pid file: the pid answers `kill(pid, 0)` (a root-owned watchdog answers
EPERM, which still means alive) **and** the file was touched less than 75 seconds ago. No `ps` is run, so
one slow `ps` cannot make a healthy run look dead. Keel acts on "watchdog gone" only after two reads in a
row, and a stuck watchdog (no heartbeat) shows as gone.

**Leftover state.** Sleep switched off with no live watchdog (the pid file is missing, stale or its
process is gone: a kill -9, a crash, a reboot in the middle of a run; `pmset` keeps the setting across
restarts, see PMSettings.m) is checked at launch and every 60 seconds while the panel is open. While a
run is open Keel keeps `Config.lidRunOpen`, saved before the password prompt is answered and cleared
whenever a read shows `SleepDisabled 0`. With the marker the card is **firm**: "Lid-closed mode didn't
end normally. Sleep is still off: this Mac won't sleep with the lid closed or on low battery.", it has no
"Not now" button, and Keel sends a notification ("Sleep is still turned off", at most once an hour).
Without the marker the card is **soft** ("Sleep is turned off on this Mac, and no Keel run is managing
it.", shown only to someone who has used lid-closed mode, and it can be dismissed): the user or another
tool may have turned sleep off. Both have a "Restore normal sleep" button that asks for the password once
and runs only the constant restore command. With the startup file, a restart also fixes it by itself,
without Keel and without a password.

**To undo it by hand**, in Terminal: `sudo pmset -a disablesleep 0` and, if it exists,
`sudo rm /Library/LaunchDaemons/app.keel.lid-restore.plist`. `pmset -g | grep SleepDisabled` shows the
current value.

**Quoting, from the inside out** (all in `LidModeCommand`, covered by `LidModeCommandTests`):
the script is plain POSIX sh on one line; `shellQuote` wraps it in single quotes with each `'` written
as `'\''`; the path is quoted the same way; `appleScript` puts the whole command inside an AppleScript
string, writing `\` as `\\` and `"` as `\"`, and refuses a command with a control character so no
raw newline can end up inside the string. The AppleScript is one `do shell script ... with administrator
privileges [with prompt ...]` statement; there is no `with timeout` wrapper (it only governs replies from
other applications, not `do shell script`).

## The lid check (did lid-closed mode really work?)

**What it is.** Every time the lid is closed during something worth checking, Keel judges, when the lid
opens, whether the Mac stayed awake: **passed**, **failed** (it slept) or **inconclusive** (Keel cannot tell).
Worth checking means a lid-closed run was on (phase active, asking or restoring), or an agent was working with
Agent Awake or the lid-closed setting on (`LidCheckRules.isRelevant`). A lid closed on an idle Mac is not checked,
and neither is a closure under 30 seconds.

**The pieces (all pure except the reader and the store).**

```
LidStateReader     ClamshellReader: IOKit AppleClamshellState of IOPMrootDomain -> true / false / nil
LidCheckModels     LidSample (one reading), LidSleepEvent (willSleep / didWake), LidClosedPeriod, LidSleepGap,
                   LidCheckResult (Codable, tolerant decoding), LidCheckVerdict, LidCheckCause, LidCheckDoubt
LidCheckRecorder   state machine: closed reading -> period starts; more readings and notes add to it; the first
                   open reading ends it, calls LidCheckRules.evaluate, and says when to write or clear the marker
LidCheckRules      evaluate (the verdict), sleepGaps, notHoldingCause (why lid-closed mode was not holding, from
                   the real LidModeRules blocks and stop sentences), isRelevant
LidCheckText       the one plain sentence, the reason and fix, the Settings line, the notification
LidCheckStore      ~/Library/Application Support/Keel/lid-check.json: the last result and a "period open" marker
```

**Verdict logic**, first rule that applies wins: under 30 s closed, or nothing worth checking: no result.
Keel was not running for part of it: inconclusive (keel not running). A willSleep notification inside the period:
failed. A hole between two readings longer than max(45 s, 3 x the expected tick): the Mac slept or Keel was
suspended; if lid-closed mode was holding right before the hole it is inconclusive (checks paused), otherwise
failed. No reading while closed: inconclusive (no readings). Otherwise passed. A failed result carries the
cause read from the last reading before the first sleep: `settingOff`, `awakeOff`, `noAgentWork`, `lowBattery`,
`hot`, `askingPassword`, `passwordCancelled`, `timeLimit`, `notStarted`, `runEnded` or `ranButSlept`
(lid-closed mode was holding, yet the Mac slept).

**Evidence** (read by the app side, see `Sources/Keel/Awake/README.md`): the lid (IOKit, at every
sleep and wake, and every tick while `LidCheckRules.readsLidOnTick`: a lid-closed run, Agent Awake or the lid-closed
setting on, a period open, or a launch marker to settle; otherwise no reading could be relevant), sleep and wake notifications, the hole rule, lid-closed mode's phase plus the last `pmset -g`
read of the run (`SleepGuardStatus`), and the working sessions (a count and their folder names, in memory only).
The sessions carry CPU percent but no cumulative CPU time, so "an agent worked" means a session had the Working
status at a reading. The saved file holds verdicts, times, a count and a cause code: no names, no sentences.

## Files in reading order

| File | What it is |
| --- | --- |
| `AwakeRules.swift` | Pure. `AwakeRules.decide` (the ordered rules above, with `defaultMaxHours` 4 h and `idleGrace` 10 min), the footer sentences as constants, `clamshellPossible(onAC:hasExternalDisplay:)`, and `sleepInterruptedWork` which builds the `SleepInterruptedNotice` (title names the first working session) only when Awake was on and a session was working. |
| `AwakeDecision.swift` | `AwakeDecision`: what `AwakeRules.decide` returns. Whether to hold the sleep assertion now, the footer line, and two flags (a safety pause, the 4-hour switch-off). |
| `AgentAwakeController.swift` | `AwakeHolding` protocol (`hold`, `release`, `isHolding`, so tests can use a fake) and the IOKit implementation. `hold()` is idempotent; `release()` is idempotent and is also called on `deinit` and on quit. If the system refuses the assertion, `isHolding` stays false. |
| `PowerInfo.swift` | `PowerState` (onAC, battery percent, thermal 0 to 3), `PowerSampling` protocol, and `PowerInfo.read()` from the internal battery only (a UPS is ignored). A Mac without a battery reads as "on AC" with no percentage, which is how the app knows it has no lid. |

| `LidModeRules.swift` | Pure. `LidModeInputs`, `LidModeVerdict` / `LidModeBlock` (`engage`: may the password prompt appear now?), `LidModeStop` (`stop`: must the request be withdrawn? time limit before "Agent Awake off", battery at or below the floor), `isLeftover`, hours clamp (1 to 8), the footer, card and notification sentences (firm and soft leftover), `warningText`, `clockText`. |
| `LidModeCommand.swift` | Pure text. The constant root `script` (one fragment per line, joined with spaces), `build(...)` (validation, the `env -i` head, `shellQuote`), `isSafeRequestPath`, `appleScript(command:prompt:)`, `appleScriptErrorNumber(fromStderr:)`, the fixed `restoreCommand`, the startup plist path, the pid file path and the watchdog name. |
| `LidModeState.swift` | `LidModePhase` (off, waiting, asking, active, restoring), `LidModeState` (phase, end time, floor, reason), `SleepGuardStatus` (sleep disabled, watchdog alive). |
| `PmsetParser.swift` | Pure. Parsers for `pmset -g`, `pmset -g batt` and `pmset -g therm`. |
| `LidCheckModels.swift`, `LidCheckRules.swift`, `LidCheckText.swift`, `LidCheckRecorder.swift` | The lid check (above): values, verdict, words, and the pure recorder. |
| `LidCheckStore.swift`, `LidStateReader.swift` | The small JSON file (tolerant reads, atomic 0600 writes) and the IOKit lid reader (`LidStateReading`, so tests and the app can use a fake). |
| `LidModeService.swift` | `LidRequestFile` (create, remove, exists), `SleepStatusReading` (`read()`, `watchdogAlive()`) and `PmsetReader` (run `pmset -g`; judge the watchdog by its pid and the pid file's heartbeat time), `LidModeProcess.ownStartEpoch()`. Nothing here runs as root. |

## Permissions, safety and privacy

- An IOKit power assertion needs no permission and no helper. It shows in Activity Monitor and in
  `pmset -g assertions` as "Keel: AI agents are running".
- Nothing is written to disk and no sleep or energy setting is changed by the assertion. Quitting Keel
  or switching off releases the assertion (the OS also drops it when the process ends).
- **Lid-closed mode is the one exception, and the only place Keel asks for the admin password.** It
  changes a system setting (`pmset -a disablesleep`) through macOS's own password prompt, never
  stores the password, and runs exactly two things as root: the constant watchdog script (with validated
  values) and the constant restore command (`/usr/bin/pmset -a disablesleep 0; /bin/rm -f
  /Library/LaunchDaemons/app.keel.lid-restore.plist`). It writes the request file
  (`~/Library/Application Support/Keel/lid-awake/request`, a line of text) while a run is wanted, and
  as root the pid file `/var/run/keel-lid-awake.pid` and the startup file
  `/Library/LaunchDaemons/app.keel.lid-restore.plist` (root:wheel, 0644; present during a run and after a
  run that did not end normally; removed by a normal end). Keel also saves `lidRunOpen` in its config.
  macOS may show a "Background Items Added" notice for the startup file and list it in System Settings >
  General > Login Items > Allow in the Background; switching it off there disables the safety net.
  Nothing is sent anywhere.
- The "slept" snapshot (was Awake on, name of the working session) is kept in memory from "about to
  sleep" to "woke up" and then discarded.

## Performance and memory

`decide` is a handful of comparisons. `PowerInfo.read` is one IOKit call per tick. No timers of its
own and no history is kept.

## Limits and next steps

- Lid-closed mode keeps a MacBook fully on with the lid shut: use it on a desk with airflow, never in a
  bag. It stops at heat, a low battery, the time limit and when agents finish, but a Mac that is hot for
  a reason `pmset` does not report is not protected by Keel.
- A watchdog killed with SIGKILL, a crash or a power loss in the middle of a run leaves sleep switched off
  until the next startup, when the startup file turns it back on. Until then (or if the startup file was
  switched off in Login Items, or removed) Keel shows the firm warning card and a notification at the next
  launch or panel look; the by-hand fix is `sudo pmset -a disablesleep 0` and removing the file.
- The startup file runs at every startup until it is removed. A file left behind would turn sleep back on
  at the next startup even if the user had turned it off deliberately with `pmset` in the meantime.
- Turning the setting off, or Agent Awake letting go, while the password prompt is open withdraws the
  request and closes the prompt (the child `osascript` is ended). If the dialog stayed anyway, a password
  typed later changes nothing: the script exits 3 when the request file is missing.
- The loop tests `[ -e "$R" ]` on a path in the user's own folders. A symlink there to an unresponsive
  network mount can make `stat` hang as root and stall every later check, including the deadline. Nothing
  is read or run, and a stall of over 75 seconds shows in Keel as a missing heartbeat (the firm card),
  but the loop cannot break itself out. Not fixed: a bounded check was tested only as a design.
- The deadline and the 8-hour cap use the wall clock. Changing the clock needs admin rights; the cap is
  also a count of seconds only if the clock is not changed.
- The battery floor is fixed when a run starts; changing it in Settings during a run applies from the
  next run. A run started late in an Agent Awake session is shortened to end with it (Agent Awake turns
  itself off at its own limit), and is not started at all with under 10 minutes left.
- A home folder with non-ASCII letters depends on how `do shell script` passes the path; if it arrives
  changed, the script finds no request file and exits with nothing changed.
- The lid-closed hours also set Agent Awake's own time limit when they are more than 4, so a 6 hour run
  is not cut short at 4 hours by Agent Awake itself.
- The idle rule counts sessions that are Working and count as work; a long wait on a model with CPU
  under the threshold can look idle for the 10-minute grace and then release the assertion. The grace
  exists for that.
- Checks that need a Mac (the assertion, the battery pause, the clamshell hint, every step of lid-closed mode): [Manual tests](../../../docs/MANUAL_TESTS.md#agent-awake-and-lid-closed-mode).

## Tests

`AwakeRulesTests` in `RulesTests.swift`: disabled, 4-hour limit, hot, low battery on battery and on
AC, the floor never below 10, no recent work, holding, the clamshell hint (and when it is not added),
and the sleep notice cases.

```
swift test --filter AwakeRulesTests
```

The lid check: `LidCheckRulesTests.swift` (`LidCheckVerdictTests`: passed, passed while idle, sleep from a
willSleep notification, a hole between readings, short closures, Keel not running; `LidCheckCauseTests`;
`LidCheckRecorderTests`; `LidCheckStoreTests`: saved result, marker, tolerant decoding; `LidCheckTextTests`).

```
swift test --filter LidCheck
```

Lid-closed mode: `LidModeRulesTests` (every engage and stop condition and their order, the sentences,
the `Config` fields including `lidRunOpen`, the longer Agent Awake limit), `LidModeCommandTests` (the
command holds only the expected integers and the quoted path, behind the `env -i` head; out-of-range
numbers, a path with a newline or NUL, and a path outside the home are refused; a quote is escaped; the
script holds every stop condition, the `disablesleep 0` traps, the constant startup plist and its order,
the read-back, the heartbeat and the `sleepnow` guard; the AppleScript escaping round-trips and
the stderr error number is read), `LidModeServiceTests` (the pid file heartbeat, with temporary files) and
`PmsetParserTests` (Apple silicon and Intel samples of `pmset -g`, `-g batt` on AC and on battery, and
`-g therm` normal, throttled and with the real `Thermal Warning Level = n` line).

```
swift test --filter LidModeRulesTests
swift test --filter LidModeCommandTests
swift test --filter LidModeServiceTests
swift test --filter PmsetParserTests
```

The script is only text to these tests. It was also run in Apple's bash 3.2 as `sh` and
in dash, with stand-ins for `pmset`, `notifyutil`, `ioreg` and `stat`: a normal stop, thermal levels,
TERM and INT, a second start, a pid-file race, a time-zone change, the battery floor, the heartbeat, a
write that does not land, the startup plist (mode, owner, atomic write, kept after SIGKILL, refused in a
writable folder) and the `sleepnow` cases. Real `pmset` never ran.

`AgentAwakeController` and `PowerInfo` talk to IOKit and have no unit tests; the app side uses a
fake `AwakeHolding` where it needs one.

## Old names

Installs made under the name Tend have the helper files `app.tend.lid-restore.plist` and `/var/run/tend-lid-awake.pid`. The constant
root script clears both the old and the new names (an old watchdog is stopped, an old plist removed) the next
time lid mode is switched; `PmsetReader` also looks at the old pid file when deciding whether a watchdog is
alive, and `LidModeRules.undoByHand` names both plists. Nothing at launch asks for a password.
