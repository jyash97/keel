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

**What the user sees**, in order (six sections, then one folded Advanced; plain words on the main
screen, so file names, commands and variable names appear only under a "Details" disclosure or inside
Advanced):

0. **"Keel X is out" with Download**, at the very top and only when an update exists (`UpdateBanner`).
1. **Settings** title with a Done button, and a red note when something failed (`settingsError`).
2. **Accounts** (from `Accounts/`): one row per account that opens in place, Add account, one switch for
   new terminals.
3. **Alerts and prompts** (scroll id `settings:notifications`): first what macOS says about Keel's notifications
   (`NotificationStatus`: "Notifications are on", "Notifications are on without banners" and "Notifications are off
   for Keel" with **Open System Settings**, "Notifications: not asked yet" with **Allow**, or "Notifications are
   unavailable" without an app bundle; the row is left out until the first read answers). While notifications are
   on, that row carries the **Send test** button and the result of the last test under it
   (`NotificationTestResult`: "Sent. If you didn't see it, check Focus or Notification settings.", off,
   unavailable, or macOS's error). While the row asks for a fix (**Open System Settings**, **Allow**) or the status
   is not known yet, the test is its own row, **Send a test notification** (`statusRowOffersTest`). Then come
   "An agent finishes" (off by default), "Something stays quiet for a while" (on by default), "Tell me when a
   subagent may be stuck" (on by default), "Tell me when an account starts using credits" (on), "Tell me when a session
   uses tokens fast" (on), "Answer permission prompts in Keel" and the **Memory alert** choice (Off / When very tight / When it gets tight). A quiet line says Keel always tells
   you when an agent needs you (no switch). The two reset notices are in Advanced.
4. **Pause agents** (scroll id `settings:limits`; the Memory tab's "Turn on" opens it): two rows.
   **Near a limit** is **Off / At 90% / Custom**. The mode is derived from the saved values
   (`SessionLimitSettings.isNearLimitPreset`), not stored. "At 90%" sets the 5-hour and weekly limits to 90
   and both budgets off. "Custom" adds a closed **"Custom levels and budgets"** disclosure with the 5-hour and
   weekly choices, the two budgets and the line "You can also change the level and budget on the Now tab."
   Turning it on from Off shows a one-sentence confirm card with the files under Details.
   **When memory is tight** is **Off / When very tight / As soon as it gets tight** (`Config.pauseOnMemory`);
   the first time it goes from Off to a level it shows the same confirm card (`AppModel.requestMemoryPause`).
   Under it, only while a level is chosen, the switch **"Also freeze running commands"**
   (`Config.freezeCommandsOnMemory`, off by default; `AppModel.setFreezeCommands`). Last, the switch **"Pause agents
   instead of using credits"** (`Config.pauseBeforeCredits`, off) with the caption "At 100% of a limit, agents pause
   rather than continue on paid credits. Claude Code: needs usage credits turned on to matter."; from nothing it shows
   the same kind of confirm card (`AppModel.requestPauseBeforeCredits`), and while it is on the status line, the folder
   list and the hints show as they do for Near a limit (`showsLimitsStatus`).
   A hint that asks the person to act ("Turn on", Codex's one-time `/hooks` step, no agent has the check
   yet) stays visible under the group (`pauseHints`, each once). Everything else is under ONE **Details**
   disclosure: the status line ("On for 2 accounts"), every folder and what the guard does there, the scope
   of a memory pause, its limits and what freezing means.
5. **Mac**: *Open at login* (with the approval and "not in Applications" notes), *Agent Awake battery
   floor* (10 to 80%, default 25, step 5), and lid-closed mode on a Mac with a battery (the switch,
   *Longest run* while on, a state line and "Restore normal sleep now" while a run is active; the warning
   card stays).
6. **Appearance**: *Theme* (Match system, Light, Dark; the panel header has no theme control) and *Menu bar shows* (AI limits or Memory).
   In AI limits mode with two or more accounts, also *Colour account badges in the menu bar* (on by default:
   each Claude account's badge is filled with its colour from Accounts; numbers keep amber and red). Its intent,
   `setColorAccountBadges`, lives in `Store/AppModel+MenuBar.swift` because it only changes what that file draws.
7. **Backups** (`BackupsSettingsSection`): one row, "Settings backups", with when the last backup was made (or why
   the last automatic one did not finish), what a backup holds (Claude and Codex settings, without secret values,
   sign-ins or conversations) and that there is no Restore button: you copy a file back yourself, and the README.txt
   in each backup says where each file goes. Two buttons: **Back up now** (kept until you delete it) and **Show in
   Finder** (the newest backup in `~/Library/Application Support/Keel/Backups`).
8. **Advanced** (one closed row; open or closed is kept in `PanelUIState`): *Usage limit resets* (the
   "Usage limits reset early" switch, "Scheduled resets too" while it is on, and the "Recent resets" list
   with Clear), the Accounts extras (*Terminals and apps*: "Apps opened from the Dock use the selected account
   too", "Open terminal in" and the shell line; *Codex folder per account*), **Thresholds** (the section that was
   once called Memory: *Fast-growth alert*, 1 to 8 GB in about 11 minutes, `LeakDetector.windowMinutes`, default 2;
   *Offer to stop after quiet for*, 30 min, 1 hour or 2 hours; *Counts as stuck after*, 5, 10, 20 or 30 min; *Fast use
   without plan limits*, two steppers: Claude Code $5, 10, 15 (default), 25, 50 or 100 an hour, Codex 250K, 500K, 1M
   (default), 2M, 5M or 10M tokens an hour, `BurnThresholdSteps`),
   *Updates* (the "Check for updates" switch), *Usage stats* (when the build has a key) and a "Show the
   introduction again" row with a **Play introduction** button. (Scan folders, "Counts as old after" and the removal
   mode are on the Cleanup tab: "Folders and age" under the results, and "Move to Trash | Delete for good" in the
   bar at the bottom; the Trash is the default.)
9. **Support Keel** (**Star Keel on GitHub**; only when the build's repository address is https), then the version and **Quit Keel**.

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
- *System status is asked once, not per redraw.* `refreshSystemStatus` reads the login item state and
  the notification status at launch, when the panel opens and after the switch is used;
  `refreshNotificationStatus` also runs when Settings appears (`SettingsView.onAppear` ->
  `settingsAppeared`), when Keel becomes the active app (AppDelegate) and after a permission answer. The
  platform layer keeps the last answer (`PlatformActions.lastNotificationStatus`), and a change redraws through
  `objectWillChange`. Settings only shows the stored values.

**How.**

```
SettingsView (pure rendering) --taps--> SettingsViewModel --intents--> AppModel+Settings
   values: choices (ChoiceModel lists), captions, errorText, versionText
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
| `SettingsViewModel.swift` | `FolderRowModel`, `GuardRowModel`, `ResetRowModel`, `LimitsMode` (off, at 90%, custom), the Pause agents values (`nearLimitTitle`, `customLimitsNote`, `pauseHints`, `limitsModeChoices`, `chooseLimitsMode`, `limitsStatusLine`, `limitsHints`, the four pickers, `memoryPauseChoices`, `chooseMemoryPause`, `memoryPauseHints`), the notification status row and test (`notificationStatusTitle`, `notificationStatusCaption`, `notificationStatusActionTitle`, `notificationStatusAction`, `settingsAppeared`, `testNotificationCaption`, `sendTestNotification`; the test result lives in the view model while the panel is open), the notification and login captions (`alwaysNotifiesNote`, `loginItemCaption`, `loginItemDetail`), `advancedOpen` and `toggleAdvanced` (in memory only), the values, stepper texts and "can decrease / increase" flags, `ChoiceModel` lists for each segmented control (ids are raw values or minutes), `versionText`, and the intents. |
| `BurnThresholdSteps.swift` | Pure: the stepper choices of "Fast use without plan limits" (`dollarChoices`, `tokenChoices`), `step(_:in:by:)` (the next choice up or down, also from a hand-edited value) and the two value texts ("$15 an hour", "1M tokens an hour"). Tested in `SpendAppTests`. |
| `SettingRows.swift` | The two row layouts: `SettingRow` (title and caption left, a small control right) and `SettingBlock` (a wide control under the title); both draw their words with the private `SettingLabel`. Used by `SettingsView` and the Accounts, Analytics and Updates sections. |
| `BackupsActions.swift` | The snapshot backups on the app side. `prepareBackups()` (once, before `start()`): gives ClaudeIntegration and CodexHooksFile their `backupBeforeChange` and the skills sync `GlobalSkillsService.backupBeforeAutomaticLinks`, and on the first launch with backups starts the first-launch backup on the backup queue; every change to a settings file waits for it (`firstLaunchBackup`, a `DispatchGroup`; the comment there explains the order). `backUpFirst(_:doing:onFailure:then:)` (the snapshot before Add account, Use everywhere, Keep every account up to date and the shell hook; on failure the card "Go on without a backup?"), `askToGoOnWithoutBackup` (also used by Connect and Disconnect in `AppModel+Settings.swift`), `backUpNow`, `showBackupsInFinder`, and the last-backup / busy / problem state (static, main thread only). |
| `BackupsSettingsSection.swift` | Settings > Backups: the one `SettingBlock` with its caption and the two buttons. Pure rendering of `SettingsViewModel`. |
| `SettingsView.swift` | The screen: `titleRow`, `errorNote`, then `UpdateBanner`, `AccountsSettingsSection`, `notificationsSection`, `limitsSection`, `macSection` (with the lid rows), `appearanceSection`, `BackupsSettingsSection`, `advancedSection` (`resetsSection`, `AccountsAdvancedSection`, `memorySection` (drawn as **Thresholds**), `UpdateCheckSection`, `AnalyticsSettingsSection`, `introSection`), `testButton` (the **Send test** button), `supportSection`, `footerSection`, and uses the `SettingRow` / `SettingBlock` row views from `SettingRows.swift`. |
| Open at login | It shows what the system says (`loginItemOn` = `LoginItemStatus.isOn`), the launch agent line, an "Allow Keel in System Settings > Login Items" row with a button, and, when Keel runs translocated or outside Applications, a note with Show in Finder and Open Applications buttons. |
| Advanced and version | The Advanced fold has "Show the introduction again" (`SettingsViewModel.showIntroduction()` -> `AppModel.restartOnboarding()`); `versionText` reads "Keel (dev build)" outside a bundle (`AppModel.isDevBuild`), else "Keel " and `AppModel.appVersion`. |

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
  hidden on a Mac without a battery (`SettingsViewModel.showsLidMode`). The battery-floor stepper's caption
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

In **Alerts and prompts**, after "Tell me when a subagent may be stuck": a switch (title and caption from `AskText`), disabled while
the hook files are being edited (`askBusy`). On opens the confirm card (`AppModel.requestAnswerPrompts`); off removes Keel's entry.
While it is on: a hint with **Turn on** when no agent can be reached yet (no Connected Claude Code profile and no Codex
folder), the one-time Codex `/hooks` hint once a Codex entry exists, and a Details line. See [flow](../../../docs/flows/ask.md).

## Tell me when a subagent may be stuck

Two rows in two places. In **Alerts and prompts**, after "Something stays quiet for a while": the switch
(`Config.notifyStuck`, default on). In **Advanced > Thresholds**: the picker "Counts as stuck after" with 5, 10 (default),
20 and 30 min (`Config.stuckAfterMinutes`, snapped to a choice by `SubagentRules.nearestThreshold`, also when a
hand-edited file says something else). `AppModel.setNotifyStuck` records
`feature_toggled [notify_stuck]` when the value changes; `setStuckAfterMinutes` records nothing. Off stops the
notification only: the Now-tab line and the menu bar colour stay. The switch sits in a `Group` so the `RowGroup`
stays under ten children. The words are in `SubagentText` (`KeelCore/Sessions`).

## Usage credits and sessions using tokens fast

In **Alerts and prompts**, in the same `Group` as "Tell me when a subagent may be stuck" (so the `RowGroup` keeps nine
children): "Tell me when an account starts using credits" (`Config.notifyCredits`, on; caption "When Claude or Codex carries
on past a 5-hour or weekly limit on paid credits, or stops there. Once per limit window.") and "Tell me when a session uses
tokens fast" (`Config.notifyTokenBurn`, on; caption "When one session's pace would use up the 5-hour limit within the hour.
Once per session and window."). Off stops the notifications only; the Now-tab lines and the menu bar stay. In **Pause
agents**: "Pause agents instead of using credits" (above). In **Advanced > Thresholds**: "Fast use without plan limits".
The intents are in `Usage/AppModel+Spend.swift` (`setNotifyCredits`, `setNotifyTokenBurn`, `setBurnDollarsPerHour`,
`setBurnTokensPerHour`) and `SessionLimits/AppModel+SessionLimits.swift` (`requestPauseBeforeCredits`); the three switches
record `feature_toggled [notify_credits | notify_token_burn | pause_before_credits]` when the value changes. See
[the flow](../../../docs/flows/credits-and-burn.md).
