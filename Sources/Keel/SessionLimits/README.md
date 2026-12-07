# SessionLimits (Keel side)

This folder connects the Session limits rules (`Sources/KeelCore/SessionLimits/`, read that README first)
to the app: the step in every tick, the Resume action, the switch with its confirm card, and installing
and removing the guard in the files of Claude Code and Codex. It has three files: the limits file, `AppModel+MemoryPause.swift` ("Pause agents when memory is tight", described
below) and `AppModel+Freeze.swift` ("Also freeze running commands", the last section). The Settings section is in
`Sources/Keel/Settings/` and the account cards of the Now tab (pause level, budget, Paused and Resume) in `Sources/Keel/Now/`; both only render values.

**Flow:** how the data moves, step by step: [Session limits](../../../docs/flows/session-limits.md) and
[Pause agents when memory is tight](../../../docs/flows/memory-pause.md).

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What.** `AppModel+SessionLimits.swift` is an `extension AppModel`. Like the other `AppModel+...` files it
holds one feature's actions on the shared store; the stored properties it uses (`limitPauses`,
`guardFolders`, `guardBusy`, `guardFiles`, `codexHooks`, `sessionLimitStore`, `workResumes`, ...) are
declared in `Store/AppModel.swift`, because Swift extensions cannot add stored properties.

**Why.** The rules are pure and tested; this file does the parts that need the store's threads, the
notification centre and the confirm card. Decisions are in `docs/DECISIONS.md`, "Session limits (v0.7.0)".

**How.**

```
launch   AppModel.init -> loadSessionLimits (resumes, announced keys, guarded folders from UserDefaults)
         AppModel.start -> startSessionLimits (delete every guard file, async on workQueue; with every pause off
                           but `guardInstalled` not empty, a removal that failed earlier is tried again: removeGuards)
tick     workQueue: evaluateSessionLimits(...) -> makeLimitInputs -> pruned + evaluate -> GuardFiles.sync
         TickResult.limitPauses -> main: applySessionLimits (publish, notify), then maintainGuards
resume   resumeLimitPause(id:)  main: card removed;  workQueue: save resume, evaluate again, sync files
switch   requestSessionLimits(on:applyingPreset:) -> confirm card -> turnOnSessionLimits / turnOffSessionLimits
guard    reconcileGuards / removeGuards / refreshGuardStatus  on actionQueue, results back on main
         (refreshGuardStatus also tells the work queue which folders really have the guard: workGuarded;
          when that set changes it asks for a tick at once, so an account already over its line is paused
          right after a launch or after turning the feature on, not at the next 15 s timer tick)
quit     AppModel.shutdown -> shutdownSessionLimits (workQueue.sync: remove every guard file)
```

Threading (the rule of `AppModel`): `limitPauses`, `guardFolders`, `guardBusy`, `limitNotified` are main
thread (as are `guardInstalled` and `guardReconcileKey`); `workResumes`, `workLimitInputs`,
`workLimitsActive`, `workGuarded`, `workShuttingDown` and `guardFiles` are work queue only; file
edits to settings and hooks files run on `actionQueue`. `shutdown` uses `workQueue.sync` so a running tick
finishes before the files are removed and sets `workShuttingDown`, so a tick or a Resume that is already
queued writes nothing afterwards (the timer is cancelled first); nothing on the work queue ever waits for the
main thread, so that cannot deadlock.

Details worth knowing:

- Only **Connected** Claude Code profiles supply inputs. A profile that was disconnected after its last
  status line is skipped, so no pause is shown that nothing enforces.
- A Codex conversation is an input only when Keel is certain which thread it is (`AppModel+Codex` records
  it from the matching it already does; a folder guess is not enough).
- Resume works from the inputs of the last tick, so it needs no new reading. A tick that was already running
  may bring the card back for one refresh; the saved resume then holds.
- `maintainGuards` (called from `apply`, never on the Resume path) keeps the guard in step with the
  accounts: when the set of Connected Claude Code profiles or of existing Codex folders changes (also on the
  first tick of a launch, whether or not any Claude folder exists) `reconcileGuards` adds the guard where it is
  missing and removes it from folders it was added to earlier that are no longer on the list (an account
  removed, a Codex folder unpaired). The folders are remembered in `guardInstalled`
  (`sessionLimitGuarded.v1`). Adding to a file that has the guard writes nothing.
- A pause is only made for a folder in `workGuarded`, the ids whose settings file `hasGuard` said yes to at
  the last `refreshGuardStatus`. A running `CODEX_HOME` that is not an account (or whose edit failed) is
  therefore never paused, and its `hooks.json` is never touched.
- `applySessionLimits` ignores pauses that arrive after the switch was turned off, and the notified key of a
  pause that still holds is kept past 24 hours. A click on the notification opens the Now tab. It goes out through
  `notice(...)` (Right away, taken back when the pause lifts), titled by `limitPauseTitle`: "Claude · Work paused by
  Keel" with two or more accounts, "Claude Code paused by Keel" with one (the one naming rule,
  `claudeAccountName` / `codexAccountLabel`); the menu bar tooltip lists the same title while the pause holds.
- The Settings control is **Off / At 90% / Custom**, derived from the saved values (no new config key). `applyNearLimitPreset()` sets the 5-hour and weekly limits to 90 and both budgets off; from Off, the preset is applied inside the confirm card's `onConfirm`, so cancelling leaves the values alone (`turnOnSessionLimits(applyingPreset:)`). Custom shows the four pickers.
- Turning it off takes the guard out of the files at once, deletes all guard files, clears the resumes and
  hides the block.
- `connectProfile` (in `Settings/AppModel+Settings.swift`) also adds the guard when the feature is on, and
  the Disconnect card says it removes the guard too.

### Pause agents instead of using credits

`Config.pauseBeforeCredits` (Settings > Pause agents, off by default) rides on the limit pause; nothing new is written:

- `evaluateSessionLimits` runs while `sessionLimits.enabled || pauseBeforeCredits` and passes `pauseBeforeCredits` to
  `SessionLimitRules.evaluate` (so does Resume): a window at 100% or more trips at `SessionLimitRules.creditsThreshold`
  (100), with the sentence "Keel paused Claude Code: the 5-hour limit is used up, so agents would start using credits.
  Resume in Keel to keep going on credits, or wait until 4:10 pm." (Codex: "Keel paused Codex: ..."). Budgets stay with
  Near a limit. A Resume at 90% does not cover 100% (`WindowResume.threshold`), so a resumed account pauses again when
  the limit is used up; Resume at 100% lets it carry on with credits until the window resets. The Codex input carries
  `canContinueOnCredits` from the Codex reading's `credits` (`evaluateSessionLimits(..., codexCredits:)`): a Codex
  account without credits is not paused for this.
- `applySessionLimits` shows pauses while `limitPausesWanted` (either switch). The Now card's Paused state, the
  notification ("Claude Code paused by Keel" with the sentence; its notify key ends in `|credits`, so it is announced
  even after a near-limit pause of the same window), expiry and the guard files are the ordinary ones.
- `requestPauseBeforeCredits(on:)`: on from nothing shows a confirm card ("Pause agents instead of using credits?", the
  files under Details, Turn on) and then `reconcileGuards`; when the guard is already there (another pause is on) it is on
  at once. Off is at once and removes the guard only when nothing else needs it. `turnOffSessionLimits` keeps the hooks
  and the resumes while this switch is on; `turnOffMemoryPause` keeps the hooks while `guardWanted`.

## Files

| File | What it is |
| --- | --- |
| `AppModel+MemoryPause.swift` | `MemoryPauseTick` (what a tick says about the hold) and the `AppModel` extension for the memory pause: `evaluateMemoryPause` (work queue, every tick: `MemoryPauseRules.step`, then `GuardFiles.syncMemory`), `applyMemoryPause` (main: publish `memoryPause`, one notification and one usage event when a hold begins, a usage event when it lifts), `heldSessionCount`, `resumeMemoryPause`, and the Settings choice (`requestMemoryPause`: Off to a level shows the Session limits confirm card, `turnOnMemoryPause`, `turnOffMemoryPause`). |
| `AppModel+Freeze.swift` | `FreezeTick` and the `AppModel` extension for "Also freeze running commands": `evaluateFreeze` (work queue, every tick, after the memory pause step: `FreezeSchedule.step`, then `FreezeSnapshotReader` + `FreezeRules.select` + `ProcessFreezer`), `manualThawFreeze` (Resume now), `startFreezeRecovery` (launch), `shutdownFreeze` (quit), `applyFreeze` (main: `frozenCommandCount`, usage events), `setFreezeCommands` (the Settings switch). |
| `AppModel+SessionLimits.swift` | `SessionLimitInputs`, `GuardFolderRow` (the rows in Settings: Claude Code or Codex, and on / needs Connect / folder missing / off), and the `AppModel` extension: launch and quit, the tick step, `applySessionLimits`, `resumeLimitPause`, the switch and choices, `maintainGuards`, `reconcileGuards`, `removeGuards`, `refreshGuardStatus`. |

Pieces elsewhere: `Store/AppModel.swift` (state, wiring in `init`, `start`, `shutdown`, the tick and
`apply`), `Store/Presentation.swift` (`TickResult.limitPauses`), `Sessions/AppModel+Codex.swift`
(`workCodexConversations`), `Settings/SettingsViewModel.swift` and `SettingsView.swift` (the section),
`Now/NowViewModel.swift` (`accounts`: the pause note and Resume of each `AccountCardModel`) and
`Now/NowAccountCard.swift` (the card header with Paused and Resume, the pause note).

### Pause agents when memory is tight (this folder's second file)

```
tick     workQueue: evaluateMemoryPause(pressure, config, now) -> MemoryPauseRules.step -> GuardFiles.syncMemory
         TickResult.memoryPause -> main: applyMemoryPause (publish memoryPause, notify once when a hold begins)
resume   resumeMemoryPause()  main: block removed;  workQueue: MemoryPauseRules.manualResume, file deleted
switch   requestMemoryPause(level) -> (Off to a level) confirm card -> turnOnMemoryPause -> reconcileGuards
         (the PreToolUse entries get the 600 s timeout)  |  back to Off -> turnOffMemoryPause
quit     shutdownSessionLimits removes every guard file, the memory file too
```

- `guardWanted` (`config.sessionLimits.enabled || config.pauseOnMemory != .off || config.pauseBeforeCredits`) replaces "the switch is on" wherever the
  hooks are kept: `maintainGuards`, `refreshGuardStatus`, `connectProfile`. Turning one feature off leaves the hooks for
  the other (`turnOffSessionLimits` and `turnOffMemoryPause` remove them only when neither needs them).
  `desiredGuardKey` includes whether a memory level is chosen, so a change (also a hand-edited `config.json`) makes the
  next tick run `reconcileGuards` once, which adds the long timeout to an entry from an earlier Keel.
- A hold is only made while `workGuarded` is not empty (at least one folder really has the guard); otherwise the option is
  idle and the Settings hint says "No agent has the check yet".
- Only sessions that are working are counted as on hold (`heldSessionCount`: working Claude Code and Codex sessions); the hook runs on
  tool calls, so an idle session is not waiting for anything. The count is for the Now tab line, not a promise.
- `shutdown` sets `workShuttingDown`, which also stops `evaluateMemoryPause` and Resume now from writing the file.
- The notification reuses the memory alert's id (`pressure-critical` / `pressure-warning`), so it replaces that alert instead
  of adding a second one; at most one every 10 minutes (`lastMemoryPauseNotice`, `NotificationCooldown.memoryPause`). It uses the
  Review action when leftovers exist; a click opens the Now tab while the hold lasts. Nothing is stopped from it.

### Also freeze running commands (this folder's third file)

```
tick     workQueue: evaluateFreeze(pressure, sessions, config, now) -> FreezeSchedule.step -> freeze / keep / thaw
         TickResult.freeze -> main: applyFreeze (frozenCommandCount for the Now line, commands_frozen / commands_thawed)
resume   resumeMemoryPause(): count 0 at once;  workQueue: manualThawFreeze (SIGCONT, reason manual)
switch   setFreezeCommands(on) -> Config.freezeCommandsOnMemory, refreshSoon (off: the next tick continues everything)
launch   start -> startFreezeRecovery (workQueue, before the first tick): ProcessFreezer.thawLeftovers()
quit     shutdown -> shutdownSessionLimits (workShuttingDown) -> shutdownFreeze (workQueue.sync: thawAll, reason quit)
```

- Stored properties are in `Store/AppModel.swift`: `freezer` and `freezeReader` and `workFreeze` (work queue only), `frozenCommandCount` (main).
- It is only on while the memory pause is on, a folder has the guard (`workGuarded`) and a hold is active; with nothing frozen and no hold a
  tick reads no process table.
- The roots are the working Claude Code and Codex sessions of the tick; their start time is part of the identity.
- Order in `shutdown()` matters: `shutdownSessionLimits()` sets `workShuttingDown` first, so no queued tick freezes again.

## Permissions, safety and privacy

Everything the KeelCore README says, plus: the confirm card says one sentence ("Keel will add a small check to Claude Code and Codex so it can pause them before their next step.") and, under "Details" (`ConfirmCard.folded`), lists the guard script, each Connected Claude
Code profile's `settings.json`, each existing Codex folder's `hooks.json`, the backups, the Codex `/hooks`
trust step and `KEEL_GUARD_OFF=1`; a profile that is not Connected is named as "not watched". The
notification text is the sentence the agent prints (tool, account name, number, time); no folder or
conversation name.

## Performance and memory

One pass over a handful of values per tick and no disk write unless a pause appeared, changed or neared
its expiry. File edits and the status read run off the main thread. The panel opening triggers one
`refreshGuardStatus` (a few small files).

## Limits and next steps

- Checks that need a Mac (the whole flow, the Codex `/hooks` trust prompt, the notifications): [Manual tests](../../../docs/MANUAL_TESTS.md#session-limits) and, for the memory pause, [Manual tests](../../../docs/MANUAL_TESTS.md#pause-agents-when-memory-is-tight).
- Choosing a memory level for the first time changes the PreToolUse entry of every Codex folder that already has the guard (the
  timeout), so Codex asks the user to trust the changed hook again with `/hooks`. The confirm card says so.
- A `settings.json` rewritten by Claude Code while Keel runs gets the hooks back at the next launch, when the
  set of accounts changes, or when the feature is toggled. Until then `workGuarded` may still list it.

## Tests

Logic is tested in `Tests/KeelCoreTests` (see the KeelCore README of this feature; the memory pause rule, the memory guard file and
the script run with `/bin/sh` are in `MemoryPauseRulesTests`, `MemoryGuardHookTests`; freezing is in `FreezeTests.swift`, see the Memory README). The store wiring
(threads, notifications, the card) is checked by hand: see the Manual tests link above.

## React terms

`AppModel+SessionLimits` is a set of store actions and a reducer-like `apply` step: `evaluateSessionLimits`
runs in the "worker" and returns a value, `applySessionLimits` is the main-thread commit that updates
published state (what `@Published` is: observable state that re-renders subscribers). `requestConfirm` is
a modal dialog opened with a callback.
