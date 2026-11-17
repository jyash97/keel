# Settings

This folder is the **Settings screen** (the sliders icon in the panel header) and the store actions
behind it: notifications, limits, the Mac switches, appearance, an Advanced fold (scan folders, thresholds
and the rest), open at login, and "Show limits and status" (Connect or Disconnect of Claude Code's hooks). The saved file and its validation are `Config` and `ConfigStore` in
`Sources/KeelCore/Core/`. The accounts part of the screen (the list of accounts, terminals, the shell
hook, editors) is not here: it belongs to `Sources/Keel/Accounts/` (`AccountsSettingsSection`, `AccountSettingsRow`), and
this screen embeds it at the top.

**Flow:** how the data moves, step by step: [Appearance](../../../docs/flows/appearance.md).

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What the user sees**, in order (five sections, then one folded Advanced; plain words on the main
screen, so file names, commands and variable names appear only under a "Details" disclosure or inside
Advanced):

0. **"Keel X is out" with Download**, at the very top and only when an update exists (`UpdateBanner`).
1. **Settings** title with a Done button, and a red note when something failed (`settingsError`).
2. **Accounts** (from `Accounts/`): one row per account that opens in place, Add account, one switch for
   new terminals.
3. **Notifications**: one list of switches. "An agent finishes" (off by default), "Usage limits reset
   early" (on by default; "Scheduled resets too" shows only while it is on), "Processes sit idle" (on by
   default). A quiet line says Keel always tells you when an agent needs you and when memory runs low
   (those two have no switch), and another when notifications are off in macOS.
4. **Limits**: "Pause agents near a limit" as **Off / At 90% / Custom**. The mode is derived from the
   saved values (`SessionLimitSettings.isNearLimitPreset`), not stored. "At 90%" sets the 5-hour and weekly
   limits to 90 and both budgets off. "Custom" shows the 5-hour and weekly choices and the two budgets.
   Turning it on from Off shows a one-sentence confirm card with the files under Details. While on, one
   plain status line ("On for 2 accounts") replaces the per-profile list, with hints such as "Codex needs
   one approval: run /hooks once" and a Details disclosure that still lists every folder.
   Right under it: **"Pause agents when memory is tight"** as **Off / Very tight / Getting tight**
   (`Config.pauseOnMemory`; caption "Working agents wait before their next step and carry on by themselves
   when memory frees up.", then a note that only working agents are held, that only a memory pause resumes
   by itself and that it does not free memory they already use). The first time it goes from Off to a level
   it shows the same confirm card as the limits switch (`AppModel.requestMemoryPause`); a hint says when no
   agent has the check yet. Under it, only while a level is chosen, the switch **"Also freeze running commands"**
   (`Config.freezeCommandsOnMemory`, off by default; `MemoryPauseText.freezeCaption`; `AppModel.setFreezeCommands`).
5. **Mac**: *Open at login* (with the approval and "not in Applications" notes), *Agent Awake battery
   floor* (10 to 80 %, default 25, step 5), and lid-closed mode on a Mac with a battery (the switch,
   *Longest run* while on, a state line and "Restore normal sleep now" while a run is active; the warning
   card stays).
6. **Appearance**: *Theme* (Match system, Light, Dark; the panel header has no theme control) and *Menu bar shows* (AI limits or Memory).
7. **Advanced** (one closed row; open or closed is kept in memory only): *Scan folders* with Add and
   remove (default `~/code`, `~/dev` and the like, never Documents, Desktop or Downloads), *Stale after*
   (1 to 60 days, default 7), *Removed worktrees* (Delete right away, the default, or Move to Trash;
   `Config.worktreeRemoval`, set by `setWorktreeRemoval`), *Leak alert* (1 to 8 GB in about 11 minutes, `LeakDetector.windowMinutes`, default 2), *Idle threshold* (30 min,
   1 hour, 2 hours), *Warn me at* (Elevated or Critical memory pressure), the Accounts extras (Dock follow,
   "Open terminal in", the shell line and each account's Codex folder), *Check for updates*, *Usage stats*
   (when the build has a key), *Usage limit resets* with the "Recent resets" list and Clear, and
   *Show the introduction again*.
8. **Support Keel** (only when the build has its links), then the version and **Quit Keel**.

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
  makes the next tick re-read profiles. Disconnect restores the old settings.
- *System status is asked once, not per redraw.* `refreshSystemStatus` reads the login item state and
  whether notifications are denied at launch, when the panel opens and after the switch is used;
  Settings only shows the stored values.

**How.**

```
SettingsView (pure rendering) --taps--> SettingsViewModel --intents--> AppModel+Settings
   values: folderRows, staleDays..., choices (ChoiceModel lists), captions, errorText, versionText
   steppers: stepStaleDays(+1/-1), stepLeakThreshold(+1/-1), stepBatteryFloor(+1/-1 = 5 %)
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
| `AppModel+Settings.swift` | (The two reset-notice switches and Clear are in `Usage/AppModel+Resets.swift`.) Scan folders, thresholds (with clamping), notification switches, menu bar mode, warn level, appearance, `connectProfile` / `disconnectProfile`, `refreshSystemStatus`, `openSupportPage` (Support Keel). (Open at login is in `AppModel+LoginItem.swift`: `setLoginItem`, `healLoginItem` at launch, `appLocation`, Show in Finder, Open Applications and Open Login Items, all on `actionQueue`.) Profile names, colours and terminals are in Accounts. |
| `SettingsViewModel.swift` | `FolderRowModel`, `GuardRowModel`, `ResetRowModel`, `LimitsMode` (off, at 90%, custom), the Limits values (`limitsModeChoices`, `chooseLimitsMode`, `limitsStatusLine`, `limitsHints`, the four pickers, `memoryPauseChoices`, `chooseMemoryPause`, `memoryPauseHints`), the notification and login captions (`alwaysNotifiesNote`, `notificationsOffNote`, `loginItemCaption`, `loginItemDetail`), `advancedOpen` and `toggleAdvanced` (in memory only), the values, stepper texts and "can decrease / increase" flags, `ChoiceModel` lists for each segmented control (ids are raw values or minutes), `versionText`, and the intents. |
| `SettingRows.swift` | The two row layouts: `SettingRow` (title and caption left, a small control right) and `SettingBlock` (a wide control under the title). Used by `SettingsView` and the Accounts, Analytics and Updates sections. |
| `SettingsView.swift` | The screen: `titleRow`, `errorNote`, then `UpdateBanner`, `AccountsSettingsSection`, `notificationsSection`, `limitsSection`, `macSection` (with the lid rows), `appearanceSection`, `advancedSection` (`foldersSection`, `memorySection`, `AccountsAdvancedSection`, `UpdateCheckSection`, `resetsSection`, `AnalyticsSettingsSection`, `introSection`), `supportSection`, `footerSection`, and uses the `SettingRow` / `SettingBlock` row views from `SettingRows.swift`. |
| Open at login | It shows what the system says (`loginItemOn` = `LoginItemStatus.isOn`), the launch agent line, an "Allow Keel in System Settings > Login Items" row with a button, and, when Keel runs translocated or outside Applications, a note with Show in Finder and Open Applications buttons. |
| Advanced and version | The Advanced fold has "Show the introduction again" (`SettingsViewModel.showIntroduction()` -> `AppModel.restartOnboarding()`); `versionText` reads "Keel (dev build)" outside a bundle (`AppModel.isDevBuild`), else "Keel " and `AppModel.appVersion`. |

## Permissions, safety and privacy

- Connect and Disconnect change a file in the Claude config folder (see
  `Sources/KeelCore/Sessions/README.md` for backups and refusals); the confirm card says so first.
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

Settings starts with the "Keel X is out" line (`UpdateBanner`), and the "Check for updates" switch (`UpdateCheckSection`) sits in Advanced; both are in `UpdatesSettingsSection.swift`, drawn from `UpdatesViewModel`, which `SettingsView` takes as a third view model (`updates:`). **Support Keel** sits near the end, above the version and Quit: one line ("Keel is free. If it saves you time, you can support it.") and the buttons **GitHub Sponsors** and **Buy Me a Coffee**, which open `KEEL_SPONSOR_URL` and `KEEL_COFFEE_URL` from Info.plist in the browser (`SettingsViewModel` reads them from `BuildConfig`). A button is hidden when its address is empty or not https, and the whole section is hidden when both are. Outside a bundle the version text reads "Keel (dev build)". See `Sources/Keel/Updates/README.md`.

## Usage stats (opt-in)

**Usage stats** sits in Advanced: the switch "Share anonymous usage stats", the line "Off by default. Helps decide what to build next. No names, paths, prompts or code, ever.", and a **What's sent** disclosure with every event (generated from the app's own list) and the sentence about events from the current run. It is drawn by `AnalyticsSettingsSection` from `AnalyticsViewModel` (`SettingsView` takes it as a fourth view model, `analytics:`), and it exists only in a build with a PostHog key. The switch ends in `AppModel.setAnalyticsConsent`. Support Keel's buttons and the notify-finished switch also raise a usage event (`support_clicked`, `feature_toggled`). See `Sources/Keel/Analytics/README.md`.

## Tests

The screen and the model have no unit tests (they need a live `AppModel`). `Config` decoding and
clamping do: `ProfileAndConfigTests` (including `testConfigDecodesMissingKeysWithDefaults`),
`ConfigLeftoverTests`, `IdleSettingsTests`, and the Connect side `ClaudeSettingsEditorTests`,
`IntegrationFilesTests`.

```
swift test --filter ProfileAndConfigTests
swift test --filter IdleSettingsTests
swift test --filter ClaudeSettingsEditorTests
```

## Answer permission prompts in Keel

In **Notifications**, after "Something stays quiet for a while": a switch (title and caption from `AskText`), disabled while
the hook files are being edited (`askBusy`). On opens the confirm card (`AppModel.requestAnswerPrompts`); off removes Keel's entry.
While it is on: a hint with **Turn on** when no agent can be reached yet (no Connected Claude Code profile and no Codex
folder), the one-time Codex `/hooks` hint once a Codex entry exists, and a Details line. See [flow](../../../docs/flows/ask.md).
