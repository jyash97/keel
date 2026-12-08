# Settings

This folder is the **Settings screen** (the sliders icon in the panel header) and the store actions
behind it: alerts and prompts, pausing agents, the Mac switches, appearance, backups, an Advanced fold (reset notices, thresholds
and the rest), open at login, and "Show limits and status" (Connect or Disconnect of Claude Code's hooks). The saved file and its validation are `Config` and `ConfigStore` in
`Sources/KeelCore/Core/`. The accounts part of the screen (the list of accounts, terminals, the shell
hook, editors) is not here: it belongs to `Sources/Keel/Accounts/` (`AccountsSettingsSection`, `AccountSettingsRow`), and
this screen embeds it at the top.

**Flow:** how the data moves, step by step: [Appearance](../../../docs/flows/appearance.md).

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What the user sees**, in order. Settings is sorted by subject (owner's decision 6): to change one behaviour you go
to one place. Three rules hold everywhere: **every number sits under its switch and shows only while that switch is
on**; **a row that cannot apply on this Mac is left out** (Codex rows without Codex, battery rows without a battery,
"Fast use without plan limits" without an API-key or cloud account, the update switch without an update address, the
terminals switch with one account); **an error is drawn in red right under the control that caused it**. Plain words on
the main screen: file names, commands and variable names appear only under a named disclosure or inside Advanced.

0. **Settings** title with a Done button.
1. **The top, only things to act on**: a problem no click caused (Keel could not read `config.json` at launch) with
   **Dismiss**; the Tend migration note; "Keel X is out" with Download (`UpdateBanner`); "Notifications are off for
   Keel" / "on without banners" / "not asked yet" with its fix (**Open System Settings** / **Allow**), never while all
   is well; and the one Codex step ("If Codex still asks in its terminal or does not pause: ... /hooks ..."), until a
   Codex request reaches Keel.
2. **Accounts** (from `Accounts/`): one row per account that opens in place, Add account, the terminals switch with
   two or more accounts. An error from a click in it shows under the block.
3. **Agents** (scroll id `settings:agents`; `.notifications` is an alias): **An agent needs you** (no switch: it
   always notifies, right away with a sound) with **Send test** and a line that is honest (`SettingsText.needsYouCaption`:
   "Right away, with a sound ..." only while notifications reach the person and every account is watched; otherwise
   what is missing, with **Turn on** for an unwatched account); **An agent finishes**; **A subagent may be stuck**
   with **Counts as stuck after** (5, 10, 20, 30 min) under it while on; **Answer permission prompts in Keel** with its
   error, its Turn on hint and "About permission prompts" right under it. Then "Notifications that can wait"
   (decision 5, the model in `Store/AppModel+NotificationsDelivery.swift`): **Other notifications** (Later on or off)
   and, while it is on, **Quiet hours** with **From** and **Until** steppers (one hour at a time, round the clock,
   never onto the other end: `SettingsViewModel.nextHour`) while quiet hours are on, the line "Later notifications
   wait from 10 pm to 8 am." and "N notifications wait until 8 am." while some do.
4. **Usage limits** (scroll id `settings:usage`; `.limits` is an alias, `.limitsCustom` opens it with Different):
   **Pause agents at** Don't pause | At 90% | Different (the Now tab's words). The mode is derived from the saved
   levels (both 90% = At 90%), not stored; budgets do not decide it. Different shows the 5-hour and weekly pickers
   right under it (no fold). **Budget per session** (Claude Code, and Codex only with Codex on this Mac) while
   pausing. **At 100%, pause instead of using paid credits** (`Config.pauseBeforeCredits`). While either is on: the
   watch line in plain words ("Watching Work and Personal", `SettingsText.watchLine`) with **Turn on** for an
   unwatched account, and **How pausing works** (each folder and what the check does there, `KEEL_GUARD_OFF`, what
   happens without Keel). Then "Tell me when": **An account starts using paid credits**, **A session uses tokens fast**
   (with **Fast use without plan limits** under it for an API-key or cloud account: Claude Code $5 to $100 an hour,
   Codex 250K to 10M tokens an hour, `BurnThresholdSteps`), **A usage limit resets early** (with **Scheduled resets
   too** and **Recent resets** with Clear while on).
5. **Memory** (scroll id `settings:memory`; the Memory tab's "Turn on" opens it): **Tell me when memory is** and
   **Pause agents when memory is**, both Off | Very tight | Getting tight (one set of words for both); **Also freeze
   running commands** and **How a memory pause works** while pausing; **Stop chats editors left behind**
   (`Config.stopLeftBehindAutomatically`, off by default; see Memory/AppModel+LeftBehind.swift). Then **Something left
   running holds memory**
   (`Config.notifyIdle`), **Counts as left running after** (30 min, 1 hour, 2 hours; always shown: the Memory tab's
   offer to stop uses it too), **Something grows fast** (a switch, `Config.notifyLeak`, on by default; off stops the
   notification only, the Memory tab's card stays) with **Counts as fast growth at** under it while on (1 to 8 GB in
   about 11 minutes, `LeakDetector.windowMinutes`).
6. **Mac**: **Open at login**. Where it cannot work (a temporary copy macOS made, the disk image, no app bundle) the
   switch is off and dimmed and the "Move Keel to Applications" note has **Move to Applications** (the same card as at
   launch, `AppModel+AppMove.swift`) and **Show in Finder** (the copy the person opened, never the hidden temporary
   one; left out when macOS does not say where that is). While macOS waits for approval the switch stays on with
   "Waiting for you to allow Keel in System Settings > Login Items." and **Open Login Items**; tapping it off
   unregisters. A failure, or the launch-time repair's failure (`loginItemRepairProblem`), is under the switch. On a
   MacBook: **Agent Awake stops below** (10 to 80%, default 25, step 5) and lid-closed mode (the switch, *Longest run*
   while on, a state line and "Restore normal sleep now" while a run is active); the lid footnote and "Undo lid-closed
   mode by hand" only while it is on.
7. **Appearance**: *Theme* (Match system, Light, Dark) and *Menu bar shows* (AI limits or Memory). With two or more
   accounts in AI limits mode, also *Colour account badges in the menu bar* (the Claude badge of the account in use
   takes its colour; numbers keep amber and red). Its intent, `setColorAccountBadges`, lives in
   `Store/AppModel+MenuBar.swift`.
8. **Backups** (`BackupsSettingsSection`): the caption (when the last backup was made, what it holds, how to restore
   by hand) and **Back up now** / **Show in Finder**. No second title under the heading.
9. **Advanced** (one closed row; open or closed is kept in `PanelUIState`): the Accounts extras (*Terminals and apps*,
   *Codex folder per account*), *Updates* (only with an update address), *Usage stats* (only with a key) and "Setup"
   with **Run setup again** (the same as the menu bar icon's "Run setup again…"). (Scan folders, "Counts as old after" and the removal mode are
   on the Cleanup tab.)
10. **Support Keel** (**Star Keel on GitHub**; only when the build's repository address is https), then the version,
    Keel's own memory use and **Quit Keel**.

**Errors under their control.** `settingsError` is still one string many features write (outside this folder). The view
model decides where it belongs when it arrives (`SettingsViewModel.settingsErrorArrived`): every control it forwards
calls `noteUsed(_ place:)` (`SettingsPlace`), and the Accounts blocks note a click anywhere in them; an error that
arrives within two minutes of that use, while Settings is open, is drawn under that control (`error(at:)`). Anything
else is a problem no click caused and shows at the top with Dismiss. Closing Settings clears an error that belonged to a
control. Open at login keeps its own answer (the `done` closure) and the launch repair keeps its own slot
(`SettingsRuntime.loginRepairProblem`), so neither uses the shared string.

**Why.** Decisions:

- *Every number is clamped twice.* The intent methods clamp (`min(max(x, lo), hi)`), the view model
  disables the stepper at the limits, and `Config`'s decoder clamps again when loading a hand-edited
  file. A value out of range can never be saved or used.
- *One change path.* Everything goes through `AppModel.updateConfig { ... }`, which updates the main
  thread's copy, hands a copy to the work queue (so the tick sees the new value) and saves it.
- *The popover follows Appearance immediately.* `StatusItemController` (App folder) watches `config`
  and sets the popover's appearance; nothing else needs to happen in `setAppearance`.
- *Connect edits a file outside Keel, so it asks first.* (It is the "Show limits and status" switch on an account row.) The view builds a confirm card; the real
  edit (`ClaudeIntegration.connect`) runs on the action queue, errors land in `settingsError`, a toast
  says "Showing limits and status for Work. Limits appear after Claude's next reply.", and `markProfilesDirty`
  makes the next tick re-read profiles. Disconnect removes only Keel's own hooks and puts the original status line back; it does not restore the backup file.
- *System status is asked once, not per redraw.* `refreshSystemStatus` reads the login item state (on
  `actionQueue`: it is a ServiceManagement call) and the notification status at launch and when the panel opens;
  `refreshNotificationStatus` also runs when Settings appears (`SettingsView.onAppear` ->
  `settingsAppeared`), when Keel becomes the active app (AppDelegate) and after a permission answer. The
  platform layer keeps the last answer (`PlatformActions.lastNotificationStatus`), and a change redraws through
  `objectWillChange`. Settings only shows the stored values.

**How.**

```
SettingsView (pure rendering) --taps--> SettingsViewModel --intents--> AppModel+Settings
   values: choices (ChoiceModel lists), captions, error(at:) and topErrorText, versionText
   steppers: stepLeakThreshold(+1/-1), stepBatteryFloor(+1/-1 = 5 %)
   (the scan folders and "Counts as old after" belong to WorkspaceViewModel, on the Cleanup tab)
AppModel+Settings: setX(...) -> updateConfig { clamp and assign }  ->  config (@Published) + save
                   addScanFolder (folder picker through the platform) / removeScanFolder
                   connectProfile / disconnectProfile (actionQueue) / setLoginItem (actionQueue, platform; see AppModel+LoginItem)
```

In React terms: `AppModel+Settings` is the settings slice's action creators, `SettingsViewModel` is
`useSettings()` returning props and handlers, and `SettingsView` composes `SettingRow`,
`SettingBlock`, `SegmentedChoice`, `Switch` and `DetailsDisclosure` from the design system.

## Files in reading order

| File | What it is |
| --- | --- |
| `AppModel+Settings.swift` | (The two reset-notice switches and Clear are in `Usage/AppModel+Resets.swift`.) Scan folders and the worktree age and removal mode (used by the Cleanup tab), thresholds (with clamping), notification switches, menu bar mode, warn level, appearance, `connectProfile` / `disconnectProfile`, `refreshSystemStatus`, `notificationStatus`, `refreshNotificationStatus`, `performNotificationStatusAction` (Open System Settings / Allow), `sendTestNotification`, `openSupportPage` (Support Keel). (Open at login is in `AppModel+LoginItem.swift`: `setLoginItem`, `healLoginItem` at launch, `appLocation`, Show in Finder, Open Applications and Open Login Items, all on `actionQueue`.) Profile names, colours and terminals are in Accounts. |
| `SettingsViewModel.swift` | `FolderRowModel` (also used by Cleanup), `SettingsHintModel`, `GuardRowModel`, `ResetRowModel`, `LimitsMode` (off, at 90%, custom = "Different"), `SettingsPlace` and the error placement (`noteUsed`, `error(at:)`, `topErrorText`, `dismissTopError`, `settingsDisappeared`), then one MARK per section: the top (notification banner, `codexTrustHint`), Agents (`needsYouCaption`, `needsYouTurnOnDir`, the test, finished, stuck with its choices, answer prompts, Later and quiet hours with `nextHour`), Usage limits (`limitsModeChoices`, `chooseLimitsMode`, `showsLevelPickers`, `showsBudgets`, `showsCodexBudget`, budgets, credits, `watchLine`, `limitsHints`, `guardRows`; the three usage notifications with `showsBurnFallback`), Memory (both choices, freeze, stop chats editors left behind, idle, fast growth), Mac (Open at login with `loginItemCanApply`, `loginItemProblem`, the place note's Move and Show in Finder; `hasBattery`, the battery floor and lid rows), Appearance, Backups, footer. Words that are computed live in KeelCore's `SettingsText`. |
| `BurnThresholdSteps.swift` | Pure: the stepper choices of "Fast use without plan limits" (`dollarChoices`, `tokenChoices`), `step(_:in:by:)` (the next choice up or down, also from a hand-edited value) and the two value texts ("$15 an hour", "1M tokens an hour"). Tested in `SpendAppTests`. |
| `SettingRows.swift` | The two row layouts: `SettingRow` (title and caption left, a small control right) and `SettingBlock` (a wide control under the title); both draw their words with the private `SettingLabel`. Used by `SettingsView` and the Accounts, Analytics and Updates sections. |
| `BackupsActions.swift` | The snapshot backups on the app side. `prepareBackups()` (once, before `start()`): gives ClaudeIntegration and CodexHooksFile their `backupBeforeChange` and the skills sync `GlobalSkillsService.backupBeforeAutomaticLinks`, and on the first launch with backups starts the first-launch backup on the backup queue; every change to a settings file waits for it (`firstLaunchBackup`, a `DispatchGroup`; the comment there explains the order). `backUpFirst(_:doing:onFailure:then:)` (the snapshot before Add account, Use everywhere, Keep every account up to date and the shell hook; on failure the card "Go on without a backup?"), `askToGoOnWithoutBackup` (also used by Connect and Disconnect in `AppModel+Settings.swift`), `backUpNow` (Settings, with a toast; the setup's backup step passes its folders and a `done` closure instead, see Onboarding), `showBackupsInFinder`, and the last-backup / busy / problem state (static, main thread only). |
| `BackupsSettingsSection.swift` | Settings > Backups: the caption and the two buttons (no second title under the heading). Pure rendering of `SettingsViewModel`. |
| `AppModel+SettingsRuntime.swift` | `SettingsRuntime` (kept per AppModel in a weak box, as `NoticeRuntime` is): the launch-time Open at login problem, the Now tab's "Different" request, and the Move Keel to Applications card (`AppMoveCardModel`). `changeSettingsRuntime` redraws. |
| `AppModel+AppMove.swift` | "Move Keel to Applications?" (decision 7): `offerAppMoveIfDue` (at launch, once per copy), `requestAppMove` (Settings), `acceptAppMove` / `declineAppMove`, the card for each case (offer, replace, a newer Keel there, no write access, failed). The file work is `App/AppMover.swift`; rules and words are KeelCore's `AppMoveRules`. |
| `SettingsView.swift` | The screen: `titleRow`, `topNotes`, `accountsSection`, `agentsSection` (`needsYouRow`, `answerPromptsExtras`, `quietHoursRows`), `usageSection` (`levelPickers`, `budgetBlock`, `watchBlock`, `pauseDetails`, `burnFallbackSteppers`, `resetRows`), `memorySection`, `macSection` (`placeBlock`, `batteryRows`, `lidRows`), `appearanceSection`, `BackupsSettingsSection`, `advancedSection`, `supportSection`, `footerSection`; `controlError` draws an error under its control, `settingInset` places a picker, hint or error under a row. |
| `SettingsSection.swift` | The places other screens link to: `accounts`, `agents` (alias `notifications`), `usage` (alias `limits`), `limitsCustom`, `memory`, `mac`, `appearance`, `advanced`, `advancedAccounts`; `openSettings(section:)`. |
| Advanced and version | The Advanced fold has "Setup" with **Run setup again** (`SettingsViewModel.showIntroduction()` -> `AppModel.restartOnboarding()`: every step that applies, as a replay); `versionText` reads "Keel (dev build)" outside a bundle (`AppModel.isDevBuild`), else "Keel " and `AppModel.appVersion`. |

## Permissions, safety and privacy

- Connect and Disconnect change a file in the Claude config folder (see
  `Sources/KeelCore/Sessions/README.md` for backups and refusals); the confirm card says so first. A snapshot
  backup is taken before (Backups); when it cannot be made, nothing changes and the card "Go on without a
  backup?" asks first. Go on runs the change without it; Cancel leaves the file as it was.
- Backups hold settings-type files only, with secret values replaced; never a sign-in, a transcript or a log
  (`Sources/KeelCore/Core/BackupRules.swift`). Keel never deletes a backup you made or the first-launch one.
- The lid-closed switch (in the Mac section) goes through `AppModel.setLidModeEnabled`, which shows a
  warning card the first time and records that it was accepted (`lidModeWarned`) before any password
  prompt can appear. The longest-run stepper (1 to 8 hours) is `lidModeHours`. The whole section is
  hidden on a Mac without a battery (`SettingsViewModel.hasBattery`), and so is the battery floor. The battery-floor stepper's caption
  says a lid-closed run keeps the floor it started with.
- Open at login uses the system login item API; macOS may require approval in System Settings, and the
  screen says so.
- Settings are saved in `config.json` (mode 0600; `lidModeEnabled` can never be saved as on while `lidModeWarned` is off) in Keel's Application Support folder. A file that
  cannot be read is kept as `config.json.bad` and the user is told once.

## Performance and memory

Plain values and small lists. The scan folder list is stored only when the user changed it (`nil`
means the defaults, so new default folders are picked up by updates).

## Limits and next steps

- The idle threshold has three fixed choices; the free-form value was left out on purpose.
- Settings has no search; everything a non-developer rarely needs is under Advanced rather than removed.
- Checks that need a Mac (Appearance, Connect then Disconnect): [Manual tests](../../../docs/MANUAL_TESTS.md#settings-and-appearance).

## Updates and Support Keel

Settings starts with the "Keel X is out" line (`UpdateBanner`), and the "Check for updates" switch (`UpdateCheckSection`) sits in Advanced; both are in `UpdatesSettingsSection.swift`, drawn from `UpdatesViewModel`, which `SettingsView` takes as a third view model (`updates:`). **Support Keel** sits near the end, above the version and Quit: one line ("If Keel helps, a star on GitHub helps other people find it.") and one button, **Star Keel on GitHub**, which opens `KEEL_REPO_URL` from Info.plist (Keel's own repository by default) in the browser (`SettingsViewModel` reads it from `BuildConfig`). Keel asks for nothing else. The section is hidden when the address is not https. Outside a bundle the version text reads "Keel (dev build)". See `Sources/Keel/Updates/README.md`.

## Usage stats (opt-in)

**Usage stats** sits in Advanced: the switch "Share anonymous usage stats", the line "Off by default. Helps decide what to build next. No names, paths, prompts or code, ever.", and a **What's sent** disclosure with every event (generated from the app's own list) and the sentence about events from the current run. It is drawn by `AnalyticsSettingsSection` from `AnalyticsViewModel` (`SettingsView` takes it as a fourth view model, `analytics:`), and it exists only in a build with a PostHog key. The switch ends in `AppModel.setAnalyticsConsent`. Star Keel on GitHub and the notify-finished switch also raise a usage event (`support_clicked`, `feature_toggled`). See `Sources/Keel/Analytics/README.md`.

## Tests

The screen and the model have no unit tests (they need a live `AppModel`). `Config` decoding and
clamping do: `ProfileAndConfigTests` (including `testConfigDecodesMissingKeysWithDefaults`),
`ConfigLeftoverTests`, `IdleSettingsTests`, and the Connect side `ClaudeSettingsEditorTests`,
`IntegrationFilesTests`. The backups: `BackupRulesTests`, `BackupFiltersTests`, `BackupServiceTests` (KeelCore).

```
swift test --filter ProfileAndConfigTests
swift test --filter IdleSettingsTests
swift test --filter ClaudeSettingsEditorTests
```

## Answer permission prompts in Keel

In **Agents**, after "A subagent may be stuck": a switch (title and caption from `AskText`), disabled while the hook
files are being edited (`askBusy`). On opens the confirm card (`AppModel.requestAnswerPrompts`); off removes Keel's
entry. Right under it: its error, a hint with **Turn on** when no agent can be reached yet, and "About permission
prompts" while it is on. The Codex `/hooks` step is the one hint at the top of Settings (`showsCodexTrustHint`). See
[flow](../../../docs/flows/ask.md).

## A subagent may be stuck

In **Agents**: the switch (`Config.notifyStuck`, default on) and, only while it is on, "Counts as stuck after" with 5,
10 (default), 20 and 30 min (`Config.stuckAfterMinutes`, snapped by `SubagentRules.nearestThreshold`).
`AppModel.setNotifyStuck` records `feature_toggled [notify_stuck]` when the value changes. Off stops the notification
only: the Now-tab line and the menu bar colour stay. The caption is in `SubagentText` (`KeelCore/Sessions`).

## Usage credits and sessions using tokens fast

In **Usage limits > Tell me when**: "An account starts using paid credits" (`Config.notifyCredits`, on) and "A session
uses tokens fast" (`Config.notifyTokenBurn`, on, with "Fast use without plan limits" under it for an API-key or cloud
account). Off stops the notifications only; the Now-tab lines and the menu bar stay. Above them: "At 100%, pause instead
of using paid credits". The intents are in `Usage/AppModel+Spend.swift` and `SessionLimits/AppModel+SessionLimits.swift`
(`requestPauseBeforeCredits`); the three switches record `feature_toggled` when the value changes. See
[the flow](../../../docs/flows/credits-and-burn.md).

## Where every old control went (decision 6)

| Before | Now |
| --- | --- |
| Red note at the top | Under the control that caused it; at the top only with Dismiss for a problem no click caused |
| Alerts and prompts > notification status row | Top banner, only while something is to be done |
| Send test / Send a test notification row | Agents > An agent needs you > Send test |
| "Keel always tells you when an agent needs you." | The honest line under An agent needs you |
| An agent finishes | Agents |
| Something stays quiet for a while | Memory > Something left running holds memory |
| Tell me when a subagent may be stuck | Agents > A subagent may be stuck |
| Tell me when an account starts using credits | Usage limits > Tell me when > An account starts using paid credits |
| Tell me when a session uses tokens fast | Usage limits > Tell me when > A session uses tokens fast |
| Answer permission prompts in Keel (+ hints, Details) | Agents (hints and "About permission prompts" right under it) |
| Memory alert | Memory > Tell me when memory is |
| Pause agents > Near a limit (Off / At 90% / Custom) | Usage limits > Pause agents at (Don't pause / At 90% / Different) |
| Custom levels and budgets (fold) | 5-hour and weekly under Different; Budget per session while pausing |
| Pause agents instead of using credits | Usage limits > At 100%, pause instead of using paid credits |
| When memory is tight + Also freeze running commands | Memory > Pause agents when memory is (+ freeze while on) |
| Pause agents Details (status line, folders, scope) | Usage limits: the watch line (visible) and How pausing works; Memory: How a memory pause works |
| Codex /hooks hints (two) | One hint at the top of Settings |
| Mac > Open at login (+ approval row, place note with Show in Finder and Open Applications) | Mac > Open at login (approval under the switch; place note with Move to Applications and Show in Finder) |
| Mac > Let the Mac sleep below | Mac > Agent Awake stops below (MacBooks only) |
| Lid rows, footnote, Details | Mac (footnote and "Undo lid-closed mode by hand" while lid-closed mode is on) |
| Appearance (Theme, Menu bar shows, Colour account badges) | Appearance (new captions) |
| Backups ("Settings backups" row) | Backups (no second title) |
| Advanced > Usage limit resets (2 switches, Recent resets, Clear, footnote) | Usage limits > Tell me when > A usage limit resets early (the rest while on) |
| Advanced > Terminals and apps, Codex folder per account | Advanced (unchanged, Accounts folder) |
| Advanced > Thresholds > Fast-growth alert | Memory > Something grows fast |
| Advanced > Thresholds > Offer to stop after quiet for | Memory > Counts as left running after |
| Advanced > Thresholds > Counts as stuck after | Agents, under A subagent may be stuck (while on) |
| Advanced > Thresholds > Fast use without plan limits | Usage limits, under A session uses tokens fast (API-key or cloud accounts) |
| Advanced > Updates, Usage stats, Run setup again | Advanced (Updates only with an update address) |
| Support Keel, version, Quit | Unchanged |
