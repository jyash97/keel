# Keel architecture

Keel is a native macOS menu bar app. It watches memory, the processes agents leave behind, and Claude Code and
Codex usage limits. It cleans up old git worktrees, keeps the Mac awake while agents work, and can pause an
agent before a limit. One Swift package: `KeelCore` (all logic, no UI, unit tested), `Keel` (the app: AppKit glue,
view models, SwiftUI views) and `KeelCoreTests`.

## Start here

1. Run `./scripts/run-dev.sh`. It builds `build/Keel.app` and opens it.
2. Run `swift test`. It runs the `KeelCore` tests and the app's pure-code tests (needs full Xcode).
3. Read this file, then the [glossary](#glossary-screen-words-and-code-words): the screen says "Cleanup", the code says `workspace`.
4. Find the feature in [FEATURE_MAP.md](FEATURE_MAP.md) (which type plays which role), then read the `README.md` of
   its folder and its [flow](flows/README.md).
5. Changing something common? Follow a [recipe](#recipes): add a setting, add a notification, add a feature.
6. New to Swift? [SWIFT_FOR_REACT.md](SWIFT_FOR_REACT.md) maps React ideas to the Swift used here.

Other docs: [CONTRIBUTING.md](../CONTRIBUTING.md), [DECISIONS.md](DECISIONS.md) (why), [SAFETY_AND_MEMORY.md](SAFETY_AND_MEMORY.md),
[SECURITY.md](SECURITY.md) (threat model and audit), [PERFORMANCE.md](PERFORMANCE.md), [KNOWN_LIMITS.md](KNOWN_LIMITS.md),
[MANUAL_TESTS.md](MANUAL_TESTS.md), [PRIVACY.md](PRIVACY.md), [RELEASING.md](RELEASING.md).

## The folders

Both targets are organised by feature. A feature folder holds every file of that feature and has a `README.md`:
what it is, why, how data flows, the files in reading order, permissions, performance, limits, tests.

`Sources/KeelCore` (the engine; imports Foundation, Darwin, IOKit, CryptoKit and `os` only):

| Folder | What it does | Screen |
| --- | --- | --- |
| [`Core`](../Sources/KeelCore/Core/README.md) | `Config` and `ConfigStore`, `Paths`, `Shell` (every git and other command), `Libproc`, `Fmt`, `BuildConfig`, `SelfUsage`, `BackupFiles`, the safe edits of a user's settings files (`FileLock`, `UserFileGuard`: one edit at a time, bounded reads, "changed since Keel read it", `.keel-backup` of a linked file in Keel's `link-backups/`), the snapshot backups in Keel's `Backups/` folder (`BackupService`, `BackupRules`, `BackupFilters`, `BackupManifest`), the process models (`ProcModels`), the login item rules, the Keel mark's path data. | everywhere |
| [`Sessions`](../Sources/KeelCore/Sessions/README.md) | Session status (Working, Idle, Needs you), the Claude Code scripts (`KeelScripts`), hook and status parsers, `ClaudeIntegration` and the `settings.json` editor (every Keel hook in Claude Code goes through them), branch, terminal location, stuck-subagent files and rules. | Now, Jump |
| [`Codex`](../Sources/KeelCore/Codex/README.md) | Codex status from its rollout log, thread matching, the background service index, command trees. | Now, Memory |
| [`Usage`](../Sources/KeelCore/Usage/README.md) | Claude profile discovery, Codex limits, silent reset detection, usage credits past a limit (`SpendRules`), sessions using tokens fast (`BurnRules`), the menu bar glyph choice. | Now, menu bar |
| [`Memory`](../Sources/KeelCore/Memory/README.md) | Memory sampling, the process scan and report, leak detection, stopping processes. | Memory |
| [`Leftovers`](../Sources/KeelCore/Leftovers/README.md) | Leftovers and quiet processes: classifier, guards, abandon rules, idle clocks, sockets. | Memory |
| [`Docker`](../Sources/KeelCore/Docker/README.md) | Containers, read only, local engine only. | Memory |
| [`Workspace`](../Sources/KeelCore/Workspace/README.md) | Git worktrees: discovery, old (stale) rules, sizes, delete or Trash (`DeletingFolders`), kept-safe (protected) removal, folders macOS does not let Keel read (`BlockedFolders`), the scan cache. | Cleanup |
| [`Ask`](../Sources/KeelCore/Ask/README.md) | Permission requests from agents: reading the request files, summaries, the `PermissionRequest` hook entry, the `ask` folder and heartbeat. | Settings > Alerts and prompts, Now |
| [`Awake`](../Sources/KeelCore/Awake/README.md) | Agent Awake rules and assertion, battery and heat; lid-closed mode (rules, root command, `pmset` parsers). | footer, Settings > Mac |
| [`Library`](../Sources/KeelCore/Library/README.md) | Skills, MCP servers, plugins, commands, hooks: scan, security rules, lockfile, global skills. | Skills |
| [`Accounts`](../Sources/KeelCore/Accounts/README.md) | Accounts, Add account's copy, the shell hook, sign-in checks (read only: `claude auth status`, `codex login status`, the email in `.claude.json`), settings that make every account use one sign-in (`AccountEnvironmentScan`), the account words (`AccountText`). | pill, Settings > Accounts |
| [`SessionLimits`](../Sources/KeelCore/SessionLimits/README.md) | Settings, decision rules, guard files, the memory pause rules, resume state, and `CodexHooksFile` / `CodexHooksEditor` (every Keel hook in Codex's `hooks.json`, also the ask and subagent ones). | Settings > Pause agents, Now |
| [`Migration`](../Sources/KeelCore/Migration/README.md) | Carrying an install made under the old name, Tend, over to Keel. | none |
| [`Onboarding`](../Sources/KeelCore/Onboarding/README.md) | The setup's rules: goals, plan, result words, flow state, and the steps remembered one by one (`SetupSteps`: which steps a run after an update shows). | first launch, after an update |
| [`Analytics`](../Sources/KeelCore/Analytics/README.md) | Opt-in anonymous stats: the fixed event list, rules, store, client. | Settings > Advanced |
| [`Updates`](../Sources/KeelCore/Updates/README.md) | The update notice, `SemanticVersion`, `HTTPTransport` (the only network code, shared with analytics). | Settings, footer |

`Sources/Keel` (the app):

| Folder | What it does | Screen |
| --- | --- | --- |
| [`Store`](../Sources/Keel/Store/README.md) | `AppModel` (store, timer, tick), shared presentation types, `PlatformActions`, `PanelUIState`. | none |
| [`App`](../Sources/Keel/App/README.md) | AppKit glue: entry point, status item, popover, notifications, terminals, login item, appearance. | menu bar |
| [`Panel`](../Sources/Keel/Panel/README.md) | Header, tab bar, overlays, footer. | panel shell |
| [`Now`](../Sources/Keel/Now/README.md) | The Now tab. | Now |
| [`Memory`](../Sources/Keel/Memory/README.md) | The Memory tab, stopping processes, Docker rows. | Memory |
| [`Workspace`](../Sources/Keel/Workspace/README.md) | The Cleanup tab, its scan and clean-up actions, and the card for folders macOS blocks (`AppModel+FolderAccess`: Ask again, Open System Settings, Remove folder). | Cleanup |
| [`Library`](../Sources/Keel/Library/README.md) | The Skills tab and "Use everywhere". | Skills |
| [`Settings`](../Sources/Keel/Settings/README.md) | The Settings screen and its intents. | Settings |
| [`Accounts`](../Sources/Keel/Accounts/README.md) | Account pill, dropdown, Settings > Accounts, switching, Add account, the shell hook card, sign-in checks and "Sign in again" (`AppModel+AccountLogin`). | pill, Settings |
| [`Sessions`](../Sources/Keel/Sessions/README.md) | Tab titles and branches for session rows, Codex wiring, stuck subagents (`AppModel+Subagents`). | Now, Memory |
| [`Usage`](../Sources/Keel/Usage/README.md) | The ordered list of whose usage is shown; the limit-reset hook; usage credits and token burn (`AppModel+Spend`, `SpendInputBuilder`). | menu bar, Now |
| [`Ask`](../Sources/Keel/Ask/README.md) | The switch and its card, the folder watcher and heartbeat, the "Waiting for you" rows, answering from the panel or a notification. | Settings > Alerts and prompts, Now |
| [`Awake`](../Sources/Keel/Awake/README.md) | The Agent Awake switch, sleep notice, footer, lid-closed mode engine. | footer, Settings > Mac |
| [`SessionLimits`](../Sources/Keel/SessionLimits/README.md) | The tick step, Resume, the switch and its card, installing the guard; the memory pause (`AppModel+MemoryPause`) and frozen commands (`AppModel+Freeze`). | Settings > Pause agents, Now |
| [`Updates`](../Sources/Keel/Updates/README.md) | The update check tick, view model, footer line. | Settings, footer |
| [`Analytics`](../Sources/Keel/Analytics/README.md) | `AppModel.track`, consent, view model, the ask card. | Settings > Advanced, Now |
| [`Onboarding`](../Sources/Keel/Onboarding/README.md) | The setup's screens (the backup step too), its view model, `applyOnboardingGoals`, the runs (first, Run setup again, new steps after an update). | first launch, after an update |
| [`DesignSystem`](../Sources/Keel/DesignSystem/README.md) | Tokens (colour, type, spacing, motion), shared components, the Keel mark. | all |

`Tests/KeelCoreTests` (the engine, including real-git tests through `GitFixture`) and `Tests/KeelTests` (the app's pure builders and notification rules) are flat folders with one file per area; the "Tests" section of each feature README names its test classes and the `swift test --filter` command.

## Roles inside a feature folder

The files of one feature play roles, and the first comment lines of a file name its role (`Layer: KeelCore / Docker / rules`).
Dependencies point down, and Rules never call Services.

```
 ┌───────────────────────────────────────────────────────────────────────┐
 │ UI           SwiftUI views (`PanelView`, `NowView`, `MemoryView` ...)  │
 │              and the design system. Render state, call intent methods. │
 ├───────────────────────────────────────────────────────────────────────┤
 │ Features     `AppModel` (+ one extension per feature)  ←  the store,   │
 │ (Store,      the per-screen view models (`NowViewModel` ...)           │
 │ view models) Owns state, timer, background queues. Formats the text.   │
 ├───────────────────────────────────────────────────────────────────────┤
 │ App          AppKit glue (`Sources/Keel/App`): `PlatformServices`      │
 │              implements `PlatformActions`; status item, notifications. │
 ├────────────────────────────── import KeelCore ────────────────────────┤
 │ Services     Talk to the OS: processes (libproc), files, git, IOKit,   │
 │ (KeelCore)   sysctl, Docker. Often behind a protocol.                  │
 ├───────────────────────────────────────────────────────────────────────┤
 │ Rules        Pure functions. No IO, no clock. Fully unit tested.       │
 ├───────────────────────────────────────────────────────────────────────┤
 │ Models       Plain structs and enums, mostly `Equatable` and `Codable`.│
 └───────────────────────────────────────────────────────────────────────┘
```

The App glue sits at the edge: it creates `AppModel` and the root `PanelView`, and implements `PlatformActions`
(declared in `Store/Presentation.swift`) for "pick a folder", "show in Finder", "send a notification", "open at login",
"open a terminal as an account". That keeps AppKit out of the view models.

## The tick in short

One `DispatchSourceTimer` runs `AppModel.tick()` on `workQueue` (serial, utility). Rhythm (`TickRhythm`, in `AppModel`): every 2 s while
the panel is open; closed, every 5 s under Elevated or Critical memory pressure and every 15 s when Normal.

- **Every tick, on `workQueue`:** memory sample; process scan (leftovers and quiet processes inside); leak detector; the small files the
  Claude scripts write; session activity; Codex turn verdicts; `SessionAssembler` (working, idle, needs you); session-limit rules and guard files;
  the "Quiet for a while" list; Keel's own footprint; battery and heat. The result is one `TickResult`.
- **Throttled inside the tick:** Codex limits (60 s), profile discovery (10 s), the Codex service index (30 s), Keel's disk use (60 s).
  While memory is very tight (`TickPacing`): profile discovery every 60 s, Docker every 120 s, no disk-use walk, at most one
  extra tick queued, and the hold, the freeze and the memory notification applied first ([details](flows/tick.md#when-memory-is-very-tight)).
- **Only while the panel is open:** session details (branch, tab title), account details, Docker (Memory tab, at most every 30 s, on `dockerQueue`).
- **Then on main:** `apply(result)` assigns only changed `@Published` values, then runs reset detection, usage stats, session-limit pauses,
  notifications, the update schedule, Agent Awake, the menu bar and the next rhythm.

Details, with every queue: [flows/tick.md](flows/tick.md). Every flow, one file each ([index](flows/README.md)):
[usage limits and resets](flows/usage-limits.md), [credits and fast token use](flows/credits-and-burn.md),
[Needs you](flows/needs-you.md), [Codex "Needs you"](flows/codex-needs-you.md), [permission prompts](flows/ask.md),
[stuck subagents](flows/subagent-stuck.md), [session details](flows/session-details.md),
[leftovers](flows/leftovers.md), [quiet for a while](flows/idle.md), [Docker](flows/docker.md),
[Cleanup](flows/cleanup.md), [the Skills tab](flows/library.md), [accounts](flows/accounts.md),
[session limits](flows/session-limits.md), [memory pause](flows/memory-pause.md),
[Agent Awake and lid-closed mode](flows/agent-awake.md), [lid check](flows/lid-check.md), [updates](flows/updates.md),
[usage stats](flows/analytics.md), [migration and the first-launch setup](flows/migration.md),
[appearance](flows/appearance.md).

## Rules for where code goes

1. **A file that imports SwiftUI must not run commands, touch files, call libproc/IOKit, or hold business rules.** It renders values and calls view-model methods.
2. **Pure function (input to output, no clock, disk or processes): a *rules* file in the `KeelCore` folder of its feature, with a unit test.** Pass `now: Date`; never call `Date()`.
3. **Talks to the OS (files, processes, git, IOKit, sysctl): a *service* file in `KeelCore`.** Give it a protocol if the app layer needs to swap it.
4. **Needs AppKit (NSWorkspace, NSOpenPanel, NSStatusItem, notifications, AppleScript): `Sources/Keel/App`,** reached from view models through `PlatformActions`.
5. **Screen copy (the words a person reads) is produced in `KeelCore` `*Text` types and in view models, never inside a view body.** The `*Text` types are `WorkspaceText`, `SessionLimitText`, `MemoryPauseText`, `SkillsScreenText`, `LibraryText`, `GlobalSkillsText`, `ResetText`, `UsageHistoryText`, `SpendText`, `BurnText`, `AskText`, `SubagentText`, `AccountText`, `LidCheckText`, `UpdateText`, `AnalyticsText`, `SupportText` and `LoginItemText` (the app adds `SpendWords` and `MemoryWords`); numbers and sizes go through `Fmt`. Plain words on the main screen; file names and commands only under a Details fold or in Advanced.
6. **Anything destructive goes through `AppModel.requestConfirm(...)`.** The action closure runs only from the confirm card's button and captures `AppModel` (it lives as long as the app), not a view model (the panel can close while a card is pending). `requestConfirm` refuses a different card while one is open; a card with the same title replaces it.
7. `KeelCore` never imports SwiftUI or AppKit.
8. **Motion only through `DesignSystem/Motion.swift`.** Use its tokens (`Motion.open` 250 ms, `Motion.close` 150 ms, `Motion.press`, `Motion.fade`) and pieces (`Motion.animate(opening:)` for a fold's toggle, `.keelTransition(.reveal / .listItem / .rise / .fade)`, `.pressFeedback`, `DisclosureChevron`); never a raw duration, a spring or a repeating animation. Animate only position, scale and opacity (and a fold's height or a bar's fill through SwiftUI). Attach list animations in the view, keyed on row ids (`.animation(Motion.opening(reduceMotion:), value: ids)`), never with `withAnimation` around the store's 2-second refresh, so numbers never animate. Every animation has a Reduce Motion path (a 150 ms fade or nothing): views read `@Environment(\.accessibilityReduceMotion)`, button actions read `Motion.reduceMotion`. The popover keeps `animates = false`. The first-launch boat (a 3 second TimelineView on screen 1) is the only longer motion. Why: [DECISIONS.md, "Motion (unreleased)"](DECISIONS.md#motion-unreleased).
9. **Hit-area rule.** Every `Button` has a `.contentShape` that covers its whole visible shape. `KeelButtonStyle`, `DisclosureRow`, `SegmentedChoice` and the tab bar do this already.
10. **Views never hold `AppModel`.** `PanelView` talks to `PanelViewModel`, which creates the per-screen view models. Only view models, `StatusItemController` and the App layer know the store.
11. Secondary lines that explain a reason wrap to two lines; they are never cut with "...".
12. **Theme-proof colours.** Colours, fonts, spacing and radii come only from `Tokens.swift` (`Tk`, `Typo`, `Sp`, `Rad`); every colour has a dark and a light value. A state colour (amber, red, green) always comes with a word.

## Low memory and safety rules (summary)

Full text, with the reasons: [SAFETY_AND_MEMORY.md](SAFETY_AND_MEMORY.md). Keel aims for under 30 MB idle and near 0% CPU.

- Native AppKit and SwiftUI only: no web views, no packages, no database. Settings and caches are small JSON files.
- One timer. The SwiftUI tree exists only while the popover is open; screen view models are made on first use.
- Only file tails are read (64 KB or 256 KB). Codex keeps its limit numbers only in its session logs, so Keel reads the end of the newest ones in memory and keeps just those numbers; it never keeps, shows or sends any text of a transcript, and never opens Claude Code's. Caches and clocks are pruned to live pids every tick.
- No timers, repeating animations or `GeometryReader` inside views (the short transitions of `Motion.swift` run only when something changes, then stop). Background work is `qos: .utility`.
- An unchanged tick result is not written back, so nothing re-renders for nothing. Screen-only data is dropped when the panel closes.
- Every destructive action has a confirm card that lists exactly what will happen. Old worktrees go to the Trash by default (after the safety re-checks; the Cleanup tab can delete them for good instead), while `node_modules` and protected worktrees go to the Trash; `rm -rf` runs only on a folder Keel renamed itself, behind a path guard; branches only when "Delete merged PR branches" is ticked, and only with `git branch -d`; no `--force`.
- Processes: SIGTERM first, then a separate Force quit; pid, start time, owner and name are re-checked right before each signal. Nothing is stopped from a notification.
- Files Keel edits (`settings.json`, `hooks.json`, shell files): backup first, atomic write, keep the person's content and mode, stop rather than guess.
- Docker: only `ps`, `stats --no-stream` and, after a card, `stop`; never a remote engine, never starts an engine.
- Keel never reads the Keychain, a token or a transcript. Files Keel creates are 0600.

## Recipes

### Add a setting

1. `KeelCore/Core/Config.swift`: the stored property, an `init` parameter with a default, a case in `CodingKeys`, and a tolerant line in `init(from:)`: `(try? c.decodeIfPresent(T.self, forKey: .x)) ?? d.x`. Clamp numbers (`min(max(v, lo), hi)`) or snap them (`Config.nearestIdleChoice`).
2. `Keel/Settings/AppModel+Settings.swift`: a setter that calls `updateConfig { $0.x = ... }` and clamps again. Side effects go after it (see `setMenuBarMode`).
3. `Keel/Settings/SettingsViewModel.swift`: a getter (`notifyIdleOn`) or choices (`idleChoices`, a `[ChoiceModel]`), and the intent that calls the setter.
4. `Keel/Settings/SettingsView.swift`: a `SettingRow` or `SettingBlock` in one section: Alerts and prompts, Pause agents, Mac, Appearance, or the closed Advanced fold. Copy goes in the view model or a `*Text` type.
5. A switch? Add an `AnalyticsFeature` case (`KeelCore/Analytics/AnalyticsEvent.swift`), call `trackFeature(.x, on:, source: .settings)` in the setter when the value changed (see `setNotifyFinished`), and add it to the daily `app_active` event (`AnalyticsEvent.appActive` and the call in `analyticsTick`, `AppModel+Analytics.swift`) if it belongs in the snapshot.
6. Tests, copying `Tests/KeelCoreTests/AccountConfigTests.swift`: an old file without the key loads the default; a wrong-typed value falls back on its own and the other settings survive; out-of-range values are clamped.
7. [PRIVACY.md](PRIVACY.md) if the setting reads or writes something new (and the `feature_toggled` and `app_active` rows for a switch). A line in `CHANGELOG.md` under `[Unreleased]`.

### Add a notification

1. Build the id where the event is decided and call `platform.notify(id:title:body:cooldown:)`. The Notifier turns it into a fresh identifier per event (`<id>#e<serial>`, `NotificationIds`; clicks, `removeNotification` and usage stats get the id back without the suffix), so never parse a delivered identifier yourself and never put `#e` followed by digits at the end of an id. Decide how loud it is in `NotificationUrgency` (`App/Notifier.swift`): time-sensitive with a sound only for what needs the person now (`needs:`, `ask:`, `stuck:`, `burn:`, `test:`, `pressure-critical`), and extend `NotificationDeliveryTests`. Ids in use: `test:<serial>` (Settings test), `needs:<pid>:<start>`, `finished:<pid>:<start>`, `leak:<pid>`, `pressure-warning`, `pressure-critical`, `idle`, `limitreset:<provider>:<folder>:<time>`, `limitpause:<target>`, `ask:<id>`, `stuck:<pid>:<start>:<agent id>` (a subagent may be stuck; made in `Sessions/AppModel+Subagents.swift`, clicks go to the session's terminal like `needs:`), `credits:<account key>:<window start>` (work moved to usage credits, or stopped, past a limit; one per account and limit window; clicks open the Now tab) and `burn:<pid>:<start>` (a session runs out the 5-hour limit within the hour; red only, once per session and window; clicks go to the session's terminal), both made in `Usage/AppModel+Spend.swift`, `memory-pause`, `update:<version>`, `awake-paused`, `awake-slept`, `lid-check`, `lid-leftover`, `account-switch`, `codex-folder-recreated`. They are made in `AppModel+Notifications.swift` (`sendNotifications`), `AppModel+MenuBar.swift` (`pressure-warning`, `pressure-critical`) and in `AppModel+Resets`, `+Spend`, `+Subagents`, `+Ask`, `+SessionLimits`, `+MemoryPause`, `+Updates`, `+Awake`, `+LidCheck`, `+LidMode`, `+AccountSwitching`. A body never holds a prompt, code or a terminal title.
2. Cooldown: the `cooldown` argument. Constants live in `NotificationCooldown` (`App/Notifier.swift`). Pass 0 when the caller already limits it (once per event key: `AgentNoticeRules`; the idle notice: `IdleReportRules`, one per 6 hours).
3. Click routing: a body click reaches `AppModel.openFromNotification(id:)` (`Store/AppModel+Actions.swift`), which routes with `hasPrefix` or `==`. Add a branch there and say which tab or screen opens.
4. A button: a category and action in `Notifier.prepare` (`KEEL_LEFTOVERS`, `KEEL_IDLE`, `KEEL_SLEPT` and their `KEEL_REVIEW_*` actions), the click in `Notifier.didReceive`, and a `PlatformActions` method (`Store/Presentation.swift`) with its `PlatformServices` body.
5. A switch: see "Add a setting" (Settings > Alerts and prompts).
6. Usage stats: add an `AnalyticsNotification` case and map the id in `AnalyticsRules.notificationKind(forId:)`; `notification_shown` and `notification_clicked` then follow by themselves. Extend the test in `AnalyticsTests.swift` that lists every id.
7. [PRIVACY.md](PRIVACY.md) (the Notifications row) and a test for the rule that decides when it fires.

### Add a feature

Example: "show disk free space on the Now tab".

0. **Pick the folder.** Use an existing feature folder if it fits. A new one is `Sources/KeelCore/<Feature>/` and `Sources/Keel/<Feature>/`, shaped like `Docker`, `Awake` or `Usage`.
1. **Model** (`KeelCore/<Feature>`): `struct DiskSnapshot { total, free }`.
2. **Rule**, if there is logic: `DiskRules.isLow(...)`, with a test.
3. **Service**: `DiskMonitor` reads the numbers; add a protocol if the app layer needs to swap it.
4. **State.** Keep the feature's state and actions in its own `Keel/<Feature>/AppModel+<Feature>.swift` extension and in service objects it owns. Touch `AppModel.swift` only for the stored properties (an extension cannot hold them) and one-line calls from the lifecycle hooks. The hooks are exactly these: `init` (load saved state: `loadUpdates()`), `start()` (`startAccounts()`), the tick (`tick()` on `workQueue` fills one field of `TickResult`; `apply(_:)` on main calls `observeLimitResets(r)`-style functions), `panelDidOpen()` and `panelDidClose()` (`dockerInterestChanged()`, `releaseLibraryMemory()`), and `shutdown()` (`shutdownSessionLimits()`). Use your own serial queue for slow work.
5. **View model**: a property on the screen's view model (`NowViewModel`) that returns formatted strings. Copy lives in a `*Text` type (rule 5).
6. **View**: render those strings with design-system components.
7. **Destructive action?** An intent in the `AppModel+` extension, started from the view model with `requestConfirm`.
8. **Docs and tests.** The folder `README.md`; add `<Feature>/README.md` to that target's `exclude:` list in `Package.swift`; a flow in `docs/flows/` if data moves in more than one step; a row in the tables above and in [FEATURE_MAP.md](FEATURE_MAP.md); a glossary line if the screen word differs from the code word; [PRIVACY.md](PRIVACY.md) if it reads or writes something new; [MANUAL_TESTS.md](MANUAL_TESTS.md) for what only a Mac can check; `CHANGELOG.md`; and [DECISIONS.md](DECISIONS.md) for a decision.

## Glossary: screen words and code words

| On screen | In code |
| --- | --- |
| **Now**, **Memory** tabs | `PanelTab.now`, `PanelTab.memory` |
| **Cleanup** tab | `PanelTab.workspace`, `Workspace/` folders, analytics tab id `workspace` |
| **Skills** tab | `PanelTab.library`, `Library/` folders |
| **Use everywhere** (switch on a skill) | global skills: `GlobalSkills*`, `GlobalSkillIntent.makeGlobal`, `AppModel.makeSkillGlobal`, `~/.agents/skills` |
| **Keep every account up to date** | keep-in-sync: `SkillLedger.keepInSync`, `GlobalSkillsService.setKeepInSync` |
| **Old** (worktrees; "Counts as old after") | stale: `StaleRules`, `Worktree.isStale`, `WorktreeReport.stale` |
| **Kept safe** | protected: `ProtectedRemovalPlan`, `ProtectedWorktreeRemover` |
| **Left running by agents** | leftovers: `Leftover`, `LeftoverEngine`, `AbandonRules` |
| **Quiet for a while** | idle: `IdleReportRules`, `IdleItem`, `QuietProcess`, `AppModel.idleItems` |
| **Pause agents near a limit** (Settings > Pause agents) | session limits and the guard: `SessionLimitRules`, `GuardFiles`, `keel-guard.sh` |
| **Pause agents when memory is tight** (Settings > Pause agents), **Agents paused** (Now) | memory pause: `Config.pauseOnMemory`, `MemoryPauseRules`, the `memory` guard file, `AppModel+MemoryPause` |
| **Also freeze running commands** (Settings > Pause agents), "N commands frozen." (Now) | freeze: `Config.freezeCommandsOnMemory`, `FreezeRules`, `FreezeSchedule`, `ProcessFreezer`, `AppModel+Freeze`, `frozen-commands.json` |
| **Show limits and status** | Connect: `ClaudeIntegration.connect`, the Claude hooks and `keel-statusline.sh` |
| **Keep running with the lid closed** | lid mode: `Config.lidModeEnabled`, `LidModeRules`, `AppModel+LidMode` |
| **New terminals use the selected account** | the shell hook: `ShellHookInstaller`, `ShellHookRules`, `active-account.sh` |
| **Agent Awake** | the power assertion: `AgentAwakeController.hold()` and `AwakeRules` |
| **Needs you** / Working / Idle (a session row) | `SessionStatus.needsYou`, `.working`, `.idle` |
| **Jump** | `AppModel.jumpToSession(pid:)`, `TerminalLocator` |
| **Usage limits reset early** (switch) and the Now note "Reset early" | silent reset detection: `ResetDetector`, `Config.notifyLimitReset` |
| **Memory alert** (Settings > Alerts and prompts), **Fast-growth alert** (Settings > Advanced > Thresholds) | `Config.warnLevel` (`WarnLevel.off / critical / elevated`), `PressureAlertRules`, leak rules |
| **A subagent may be stuck** (a session row, a notification), **Tell me when a subagent may be stuck** (Settings > Alerts and prompts), **Counts as stuck after** (Settings > Advanced > Thresholds) | stuck subagents: `SubagentRules`, `SubagentEpisodes`, `SubagentText`, `SubagentHookEditor`, `keel-subagent.sh`, `Config.notifyStuck` / `stuckAfterMinutes`, `AppModel+Subagents` |
| **Send test** (Settings > Alerts and prompts) | `Notifier.sendTest`, `NotificationTestResult`, `NotificationStatus` |
| **Answer permission prompts in Keel** (Settings > Alerts and prompts), **Waiting for you** (Now) | ask: `Config.answerPromptsInKeel`, `AskRules`, `AskFolder`, `keel-ask.sh`, `AppModel+Ask`, `AskRuntime` |
| **Usage credits** (the plan line under an account's meters), **Tell me when an account starts using credits**, **Pause agents instead of using credits** | spend: `SpendRules`, `PlanState`, `SpendText`, `AppModel+Spend`, `Config.notifyCredits` / `pauseBeforeCredits`, `SessionLimitRules.creditsThreshold` |
| **Using your 5-hour limit fast** (a session row), **Tell me when a session uses tokens fast** | burn: `BurnRules`, `BurnFlag`, `BurnText`, `AppModel+Spend` (`burnFlags`), `Config.notifyTokenBurn` |
| **Move to Trash** / **Delete for good** (the Cleanup bar) | `WorktreeRemovalMode.trash` / `.deleteNow`, `Config.worktreeRemoval`, `DeletingFolders` |
| "macOS isn't letting Keel read …" (Cleanup card), **Ask again** | blocked folders: `BlockedFolder`, `ProtectedFolderKind`, `FolderAccessRules`, `WorktreeReport.blocked`, `AppModel+FolderAccess` |
| **Sign in again** (Settings > Accounts, when two accounts share one login) | shared login: `AccountRules.sharedLoginGroups` / `sharedLoginFixTargets`, `AccountText.signInAgain`, `AccountsViewModel.signInAgain` |
| **Worth a look** (Now) | `NowViewModel.worthALookRows`, `WorthLookRowModel` |
| **Settings deep links** ("Open … in Settings" buttons) | `SettingsSection`, `AppModel.openSettings(section:)`, `AppModel.scrollTarget`, `PanelUIState.advancedExpanded` |
| Account | `Account`: a Claude folder plus a Codex folder. A Claude folder alone is a profile (`ClaudeProfile`). |
| Intent / tick / rules / service | see [Roles](#roles-inside-a-feature-folder) and [The tick in short](#the-tick-in-short) |

## How the folders depend on each other

Checked by hand with a grep of type names per folder (December 2026). What holds:

- **App to engine, one way.** `KeelCore` imports no UI framework (`grep -rln "import SwiftUI\|import AppKit\|import UserNotifications" Sources/KeelCore` is empty) and never names an app type. Screen words do live in the engine on purpose (the `*Text` types, rule 5), so they are unit tested.
- **AppKit stays in `Sources/Keel/App`** (plus `NSWorkspace`'s Reduce Motion flag in `DesignSystem/Motion.swift` and `OnboardingViewModel`). Views never hold `AppModel`.

What does not hold: the feature folders are folders, not modules, so the compiler does not keep them apart, and their
graph is not a clean tree.

- **`Core` is a hub, not a base layer.** `Config` holds every feature's settings (`SessionLimitSettings`,
  `MemoryPauseSetting`, `WorktreeRemovalMode`, `Account`...), `Paths` names every feature's files, and the process models
  (`ProcModels`) carry `Leftover`, `CommandTree` and `SessionStatus`. So `Core` points up into most folders.
- **The hook installers are shared by four features.** Every Keel hook in Claude Code goes through `Sessions`
  (`ClaudeIntegration`, `ClaudeSettingsEditor`), and every Keel hook in Codex through `SessionLimits` (`CodexHooksFile`,
  `CodexHooksEditor`), including the ask and stuck-subagent hooks. That gives the two-way edges Sessions ↔ Ask,
  Sessions ↔ SessionLimits and SessionLimits → Ask / Sessions (subagents).
- **Small helpers sit in the folder that needed them first:** `ProfileDiscovery.normalize` / `matchKey` (Usage) are
  used by Accounts, Library, Sessions and SessionLimits; `ProcKey` (Leftovers) by Codex; `AccountCopyPlan.isInside` /
  `isPlainFolder` (Accounts) by Library's global skills; `LibraryHasher.sha256Hex` (Library) by Usage.
- **In the app:** `Store` (`AppModel`'s stored properties) names types from most feature folders; `Settings` and
  `Accounts` use each other (`SettingRow` / `SettingBlock` live in `Settings`, and Settings shows the Accounts sections);
  `DesignSystem` draws a few feature models (`AgentBadge` and `UsageChartModel` from Usage, `OwnerSegmentModel` from
  Memory) and calls `App/MenuBarIcon` for the badge image.

None of this is a bug, and most edges are one or two types (the heavy ones are the process models shared by Memory,
Leftovers and Codex). It means that "a feature folder" is the place to read a
feature, not a boundary you can rely on when you move code.

## Adding a new agent tool or a new tab

**A new tab** is cheap and the compiler finds every place: a case in `PanelTab` (`Store/Presentation.swift`, with its
title, subtitle and `analyticsTab`), a case in `AnalyticsTab`, a lazy view model in `PanelViewModel`, a branch in `PanelView`'s
switch, and the view. The Command-number shortcuts follow `PanelTab.allCases`. The limit is room: the tab bar of a
380 pt popover.

**A new agent tool as a first-class session source** (for example Gemini CLI with "Needs you", limits and pausing) is
the expensive change. Each tool is its own code path, not one implementation of a shared protocol:

| What | Where Claude Code and Codex are handled today | For a new tool |
| --- | --- | --- |
| Finding its processes | `ProcKind`, `ProcessClassifier` | Already there for Gemini CLI and opencode: they show as sessions with Working / Idle from CPU only. |
| Status (Needs you, Working) | Claude: hook events and the status line in `SessionAssembler`; Codex: `CodexRolloutReader` → `CodexTurnRules` → `codexVerdicts` | A new reader and a new parameter of `SessionAssembler.assemble`, a new field in `AppModel.tick`. |
| Hooks (ask, guard, subagents) | `ClaudeSettingsEditor` + `ClaudeIntegration`; `CodexHooksEditor` + `CodexHooksFile`; `tool` strings in `KeelScripts` | A third editor and installer, and the scripts taught a third tool name. |
| Usage limits | Claude: `ClaudeStatusParser.limits`; Codex: `CodexLimitsReader` | A reader, a `LimitProvider` case, a `UsageProvider` and a badge. |
| Accounts | `Account` = a Claude folder + a Codex folder | A third folder in `Account` and in the shell hook. |
| Small per-tool enums | `AskAgent`, `AnalyticsAgent`, `LibraryAgent` (already has Gemini CLI and Cursor), `SkillSourceKind`, `AccountCopyTool` | One case each. |

About 40 files `switch` on or compare with a tool case today. The seams that make it possible: the per-tool readers are
already separate services, the rules are pure and tested, and `UsageProviders` and `LibraryAgent` are already lists
rather than pairs. An `AgentSource` protocol (process match, status reader, hook editor, limits reader) would be the
first step if a third tool is planned.

## Known architecture debt and next steps

- `AppModel` is large: about 250 stored properties (85 of them `@Published`), 35 `AppModel+<Feature>.swift` extension files and 11 serial queues, with a core file of about 1,150 lines; `AppModel.tick()` names Claude Code and Codex step by step. The thread rules (main thread, `workQueue`, other queues) are kept by convention, not by the compiler: `AppModel` and the view models are not `@MainActor`.
- Planned path: (0) done: `private struct TickMemory` (`Store/AppModel.swift`) holds the fields only the tick reads, on `workQueue`; the next safe step is moving the `work…` properties into it, behind accessors for the extension files; (1) a `TickEngine` that owns the `workQueue` state (the `work...` properties, caches and clocks); (2) then `@MainActor` on `AppModel` and the view models; (3) per-feature controllers with a lifecycle protocol (`init`, `start`, `tick`, `panelDidOpen`, `panelDidClose`, `shutdown`), starting with Accounts and lid-closed mode.
- Folder moves that would make the graph above simpler, with no behaviour change: the path helpers (`ProfileDiscovery.normalize` / `matchKey`, `AccountCopyPlan.isInside`) and `ProcKey` into `Core`; the two hook installers (`ClaudeIntegration`, `CodexHooksFile` and their editors) into one `Integrations` folder; `SettingRow` and `SettingBlock` into `DesignSystem`.
- Shared helpers to add: `UserFileEditor` (backup, atomic write, keep the mode, skip when unchanged; the three editors of the person's files, `ClaudeIntegration`, `CodexHooksFile` and `ShellHookInstaller`, each repeat it), `JSONFileStore` and `DefaultsValue` (the small stores such as `ConfigStore`, `LockfileStore`, `LibraryCacheStore`, `WorkspaceCacheStore` and the `UserDefaults` stores each write their own load and save), and a `PollGate` throttle (the "at most every N seconds" checks are written by hand in many places).
- The app target's tests (`Tests/KeelTests`: `LibraryContentBuilderTests`, `GlobalSkillsContentBuilderTests`, `AppPureHelpersTests`, `NowAccountTests`, `NotificationTargetTests`, `NotificationDeliveryTests`, `SpendAppTests`) cover pure builders and the notification rules only; view models that read `AppModel` are checked by hand ([MANUAL_TESTS](MANUAL_TESTS.md)).
