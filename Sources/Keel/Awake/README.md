# Awake (app side)

This folder wires the **Agent Awake** feature into the app: the switch's intent, re-evaluating the
rules on every tick, the safety-pause notification, the "your Mac slept" notice, the footer row
that carries the switch, and **lid-closed mode** (the opt-in that keeps the Mac on with the lid shut and
asks for the admin password; its rules and the root command are in `KeelCore/Awake/`). The decisions themselves (when to hold, what the line says, how to word the
notice) are in `Sources/KeelCore/Awake/` (read that README for the rules and for the power assertion).

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What the user sees.**

- The footer row at the bottom of the panel (every tab): a laptop icon (green only while the Mac is
  really being kept awake), one short status line ("Keeping your Mac awake while agents work · stops at 25%
  battery" or "Agent Awake is off"; the switch is labelled "Agent Awake" for VoiceOver) and a switch. That
  is all: the lid explanation is the row's tooltip (`AwakeRules.footerHelp`, or `footerHelpLaptop` on a laptop
  with lid-closed mode off, which also says where lid-closed mode is). There is no second line and no
  "Lid-closed mode..." button on the footer (the Now tab's cards still have one).
- A Later notification when Agent Awake lets go (`AwakeRules.letGoNotice`): "Agent Awake turned off" after its
  time limit (the switch is off: it says how to turn it on), "Agent Awake is waiting" for heat or a low battery
  (it goes on by itself). The footer says the same ("Agent Awake turned off after 4 hours", "Agent Awake is
  waiting · the Mac is hot"); the word "paused" is no longer used. The notification is taken back once Agent
  Awake holds again or is turned back on (`reconcileNotices`).
- After a sleep that interrupted work: a notification with a Review action and a card at the top of the
  Now tab, with a Dismiss button. It names the session as every notification does ("Your Mac slept while Claude
  Code in orbit was working") and blames the lid only on a MacBook while Agent Awake was holding (a Mac mini, or
  Agent Awake that had let go, gets its own sentence).
- Lid-closed mode (Settings, off by default, hidden on a Mac without a battery): **the macOS password prompt opens
  only from a click.** When a run could start (agents work, every condition holds), the footer adds "Agents are
  working. Start lid-closed mode before you close the lid." with a "Start lid-closed mode" button
  (`lidOfferTitle`, `startLidRunNow`; PanelView passes them to `AwakeFooter`'s `actionTitle` / `onAction`), and one
  Later notification "Keep running with the lid closed?" per burst of work (id `lid-offer`; again only after agents
  were idle 10 minutes). A cancelled prompt holds nothing back (the button stays). The footer line changes
  ("Lid-closed mode is on · start it when an agent works" while it is armed, "Lid-closed mode · waiting for your password",
  "Keeping your Mac awake with the lid closed until 2:30 am · stops at 25% battery", "Restoring normal sleep…")
  with a quiet second line only when it waits for something other than an agent
  ("Lid-closed mode not started (password cancelled)", "Lid-closed mode waits for the last run to end",
  "Lid-closed mode waits: battery at 20%"). Clock times use the app's 12-hour format ("2:30 am",
  `LidModeRules.clockText`) and percentages have no space ("25%");
  a card in the panel when a previous run left sleep switched off: firm ("Lid-closed mode didn't end
  normally. Sleep is still off: ...", no "Not now", plus a notification) when Keel remembers an unfinished
  run, soft ("Sleep is turned off on this Mac, and no Keel run is managing it.", with "Not now") otherwise.
  "Sleep is still turned off" is Right away and is taken back as soon as normal sleep is seen again. A third, soft
  card (`lidStartupFileShown`, `removeLidStartupFile`, `dismissLidStartupFile`; PanelView draws it) appears when sleep
  is normal but the startup file of an earlier run is still in /Library/LaunchDaemons (a crash and a restart).

**Why.** The rules are pure and tested in KeelCore; the app side only has to feed them and apply the
answer. Decisions that live here:

- *The switch is not saved, except through lid-closed mode.* `awakeEnabled` starts false on every launch;
  when `config.lidModeEnabled` is on, `AppModel.start()` calls `armAwakeForLidMode()` and Agent Awake starts on
  (so a lid-closed run can begin without anyone opening the panel). Turning lid-closed mode on arms it too.
- *The 4-hour limit turns the switch off* (but not while lid-closed mode is on: then `refreshAwake` starts
  the window over, so the mode is never silently disarmed and the lid-closed "Longest run" is the only cap on
  a run) and keeps the explanation in `awakeAutoOffNote` so the
  footer still says why.
- *One notification per pause* (`awakePausedNotified`, plus a one-hour cooldown in the platform layer).
- *The clamshell hint is only for a laptop*: a Mac that reports no battery has no lid, so the hint is
  left out.
- *The window grows with lid-closed mode.* `awakeLimitHours` is 4, or the lid-closed "longest run" when that
  setting is on and larger; `startLidMode` no longer clamps a run to it.
- *Lid-closed mode is a second state machine on the same tick.* `refreshAwake` ends by calling
  `refreshLidMode(now:)` (`AppModel+LidMode.swift`). The decision is `LidModeRules.engage` / `stop`; the
  work (the request file, the admin call, the `pmset` reads) is here.
- *Sleep is watched through `PlatformActions`.* The AppKit observers (`NSWorkspace.willSleepNotification`
  and `didWakeNotification`) live in `App/PlatformServices.swift`, so the model stays testable.

**How.**

```
Switch (AwakeFooter) --onChange--> PanelViewModel.setAwake --> AppModel.setAwake(on)
        sets awakeEnabled, awakeEnabledAt, clears the old note, seeds lastAgentWork if a session works
        --> refreshAwake(now)

each tick:  AppModel.apply -> lastPower = r.power; lastAgentWork = r.now if a session Works and counts
        --> refreshAwake(now):
              clamshell = enabled && laptop && AwakeRules.clamshellPossible(onAC, platform.hasExternalDisplay())
              decision  = AwakeRules.decide(...)
              autoDisable -> switch off + note;  hold -> awakeController.hold() else release()
              safetyReason -> notify once;       awake = decision (@Published, only if changed)

sleep:  platform.startSleepWatch (from start())
        macWillSleep (main): remember { wasOn, name of the oldest-started working session }
        macDidWake   (main): AwakeRules.sleepInterruptedWork -> sleepNotice + notification "awake-slept"
        Review action -> reviewSleepNotice (Now tab, Settings closed);  Dismiss -> dismissSleepNotice
```

Lid-closed mode, in `AppModel+LidMode.swift`:

```
Settings switch --> SettingsViewModel.setLidMode --> AppModel.setLidModeEnabled(on)
        first time: requestConfirm(card with LidModeRules.warningText) --> lidModeWarned = true --> turnLidModeOn
refreshLidMode(now)  (after each Agent Awake decision)
   off/waiting : engage(inputs) == .engage ?  --> startLidMode
   startLidMode: LidRequestFile.create; LidModeCommand.build; phase = asking
        (not while a leftover card, the restore prompt or a live watchdog is there; the deadline is now plus the
        "Longest run" hours, capped by LidModeCommand.hardCapSeconds and NOT by Agent Awake's own limit; a run
        under 10 minutes waits)
        config.lidRunOpen = true, saved before the prompt
        platform.runAdminShell(command, prompt)  (PrivilegedRunner: a child osascript with a clean environment,
        no timer, one at a time; cancelAdminShell ends it)
   adminFinished: success -> phase = active (deadline from the command); cancelled -> note, request file
        removed, marker cleared, suppressed (a second cancel in a row holds until the setting is toggled);
        failed -> same, held until toggled; busy (a watchdog is running) -> restoring, then waits
   refreshLidMode while asking: setting off, Agent Awake off, or Agent Awake not holding -> abandonAsking
        (request removed, prompt closed)
   active      : stop(inputs) != nil ?  --> stopLidMode: remove the request file, phase = restoring,
        scheduleRestoreCheck (pmset -g on lidQueue, every 3 s then every 15 s) until SleepDisabled is 0 --> off + note
        every 20 s while active, pollActiveStatus reads pmset -g and the pid file's heartbeat; after TWO
        reads in a row without a live watchdog: sleep already back -> "ended" note; sleep still off ->
        restoring, then the firm leftover card + notification
   re-arm: a safety stop or cancel suppresses new prompts until agents have been idle for 10 minutes
launch + every 60 s with the panel open: lidPeriodicCheck --> sleep disabled and no live watchdog -->
        lidLeftover (firm with lidRunOpen, soft only if lidModeWarned); any read of SleepDisabled 0 clears the marker
   card button --> restoreLeftoverSleep: admin runs only LidModeCommand.restoreCommand
quit: lidShutdown removes the request file (the watchdog restores sleep within 20 s) and closes an open prompt
```

All `@Published` lid state is changed on the main thread; `pmset` runs on `lidQueue`; a generation counter
makes a late answer from an older request a no-op.

In React terms: `AppModel+Awake` is a slice with one thunk (`setAwake`), one effect (`refreshAwake`)
and a pair of event listeners (`macWillSleep`, `macDidWake`); `AwakeFooter` is a pure presentational
component taking `isOn`, `isHolding`, `line` and `onChange`.

## The lid check (app side)

The verdict is KeelCore's (see `Sources/KeelCore/Awake/README.md`); `AppModel+LidCheck.swift` gathers the readings
and shows the outcome.

```
tick (apply -> lidCheckTick)      every 15 s with the panel closed (2 s open, 5 s under memory pressure); reads
                                  only when LidCheckRules.readsLidOnTick (a lid-closed run, Agent Awake or the
                                  setting on, a period open, or a launch marker to settle)
macWillSleep -> lidCheckWillSleep read the lid first (a lid closed by this sleep starts a period), then note willSleep
macDidWake   -> lidCheckDidWake   note didWake, then read the lid (an open lid ends the period)
   lidCheckSample: ClamshellReader.isLidClosed(), working sessions (names like "Claude Code in orbit"),
                   LidModeRules.engage(...) + lidRuntime.note + lidRuntime.lastGuardStatus -> notHoldingCause
   LidCheckRecorder.observe  ->  Step { result?, pending }
        pending: .set / .clear the marker in lid-check.json (written on lidQueue; only for a worth-checking period)
        result : lidCheckFinished -> lastLidCheck (Settings line) + lidCheckNotice (card) + file + analytics lid_check
                 failed only: sleepNotice = nil, and notification "lid-check" (cooldown 10 min, Review opens Now)
```

- **Ticks stay on time.** While a lid-closed run is active or the lid is closed, the app holds a
  `ProcessInfo` activity (`.userInitiatedAllowingIdleSystemSleep`), so App Nap does not stretch the 15 s timer.
  It does not keep the Mac awake. Two readings further apart than 45 s count as "slept or suspended".
- **The card** ("Lid check", dot and word: green Passed, amber Didn't hold, grey Couldn't tell) sits in the urgent
  group of the Now tab, above the "your Mac slept" card. A failed one shows the reason and fix, and a
  "Lid-closed mode…" link (`openSettings(section: .mac)`) when the fix is in Settings. A failed check replaces the
  "your Mac slept" card and notification for the same wake (`lidCheckExplainsSleep`).
- **Settings > Mac**, under "Keep running with the lid closed": "Last lid-closed run: passed today 14:20 · 1 h 12 min"
  (or the failed reason), and, while the setting is on, the hint "To test it: start an agent, close the lid for a
  minute, then open it. Keel checks it."
- **Keel quit mid-period.** The marker file says a worth-checking period was open; the next launch's first reading
  ends it as "inconclusive: Keel wasn't running".

## Files in reading order

| File | What it is |
| --- | --- |
| `AppModel+Awake.swift` | `SleepSnapshot`, then `setAwake`, `refreshAwake`, `startSleepWatch`, `macWillSleep`, `macDidWake`, `dismissSleepNotice` and `reviewSleepNotice`. State it uses is declared in `AppModel` (`awake`, `awakeEnabled`, `awakeEnabledAt`, `awakeAutoOffNote`, `awakePausedNotified`, `lastPower`, `lastAgentWork`, `sleepNotice`). |
| `AwakeFooter.swift` | The row: icon, one status line, an optional quiet line (lid-closed mode waiting for heat or power), the `help` tooltip, `Switch` from the design system. Flat footer on the panel colour under a hairline. The icon is green only when the switch is on and the assertion is held. |
| `AppModel+LidMode.swift` | `LidRuntime` (private-ish bookkeeping: deadline, suppressed, note, generation, liveness misses, cancel count, held-until-toggle) and the `AppModel` extension: intents (`setLidModeEnabled`, `setLidModeHours`, `restoreSleepNow`, `restoreLeftoverSleep`, `dismissLidLeftover`), `refreshLidMode`, start and stop, the restore and status polls, the leftover checks and notification, the `lidRunOpen` marker, and the sentences the footer and Settings show. |
| `AppModel+LidCheck.swift` | `LidCheckRuntime` (the recorder and the App Nap activity) and the `AppModel` extension: `loadLidCheck`, `lidCheckTick`, `lidCheckWillSleep`, `lidCheckDidWake`, the sample, the outcome, `dismissLidCheckNotice`. State it uses is declared in `AppModel` (`lidCheck`, `lidReader`, `lidCheckStore`, `lidCheckNotice`, `lastLidCheck`). |
| `LidModeCards.swift` | `LidLeftoverCard`: the panel card for sleep left switched off (`canDismiss` is false for the firm card). |

Used elsewhere: `PanelViewModel.awakeOn`, `awakeLine` and `awakeHolding` feed the footer (`Panel/`);
`NowViewModel.sleepNotice` and `NowView.sleepNoticeSection` draw the card (`Now/`);
`SettingsViewModel.batteryFloor` and `AppModel.setAwakeBatteryFloor` (`Settings/`) change the
battery floor, clamped to 10 through 80.

## Permissions, safety and privacy

Notifications need the macOS notification permission Keel already asks for. The sleep snapshot holds
a session name such as "dunder · Claude Code" in memory until the Mac wakes. Nothing is saved.

Lid-closed mode is the one feature that asks for the admin password, through the standard macOS
prompt. The password is never seen or stored by Keel. The prompt appears only after the setting is on
and its warning card was accepted (`lidModeWarned`), only when an agent is working, and not again after a
cancel until agents have been idle for 10 minutes (after two cancels, until the setting is toggled). The
model passes `LidModeCommand.build(...)` (validated numbers and one quoted path) or the constant restore
command to `PlatformActions.runAdminShell`; it never builds shell text from anything else. The request
file it writes holds one line of text (when it was created). The same prompt makes root add one startup
file, `/Library/LaunchDaemons/app.keel.lid-restore.plist`, which turns sleep back on at the next startup;
a normal end of the run removes it. Keel itself saves one flag, `lidRunOpen`, in its config.

## Performance and memory

`refreshAwake` runs once per applied tick and when the switch changes, and only publishes when the
decision changed.

## Limits and next steps

- The footer line can take three lines at the panel width; that is by design and tested by eye.
- Lid-closed mode needs the standard macOS password prompt each time a run starts; there is no helper
  that remembers it. See the KeelCore README for the safety rules and the by-hand undo
  (`sudo pmset -a disablesleep 0` and removing the startup file).
- A prompt left open is closed (the child `osascript` is ended) when the setting or Agent Awake is turned
  off, or when Keel quits. If the dialog stayed anyway, the script exits when the request file is missing.
- The prompt cadence logic (idle re-arm, cancel count, held until toggle) and the liveness rules live in
  this model, which has no unit tests. The checklist is in [Manual tests](../../../docs/MANUAL_TESTS.md#agent-awake-and-lid-closed-mode).
- Checks that need a Mac (sleep and wake with an agent working, every step of lid-closed mode): the same list.

## Tests

The model and view have no unit tests (they need a live `AppModel` and AppKit). The rules do:
`AwakeRulesTests`, `LidModeRulesTests`, `LidModeCommandTests`, `LidModeServiceTests` and `PmsetParserTests`.

```
swift test --filter AwakeRulesTests
swift test --filter LidModeRulesTests
swift test --filter LidModeCommandTests
swift test --filter LidModeServiceTests
swift test --filter PmsetParserTests
swift test --filter LidCheck
```

The lid check's rules, recorder, file and words are tested in `LidCheckRulesTests` (KeelCore); reading the lid
and the sleep notifications need a Mac (see Manual tests).
