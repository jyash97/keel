# Store (the root model and shared types)

This folder is the **hub** of the app: `AppModel`, the one object that owns every service, the
sampling timer and all shared state, plus the small types every screen shares. Everything else in
`Sources/Keel/` is either a view model that reads this object, or an `extension AppModel` file that
adds one feature's actions to it (each in its own feature folder). Nothing in here draws anything.

**Flow:** how the data moves, step by step: [one tick](../../../docs/flows/tick.md).

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What it is.** `AppModel` is an `ObservableObject`: Swift's version of a store. Its `@Published`
properties are the state; when one changes, every SwiftUI view that reads it re-renders. Views never
see services. They talk to a per-screen **view model** (`NowViewModel`, `MemoryViewModel` ...), which
reads `AppModel` and calls its intent methods.

**Why this shape.** Decisions (from `docs/ARCHITECTURE.md` and the code comments):

- *One timer for the whole app.* Everything that polls runs inside one tick on one serial queue, so
  there is no pile of independent timers.
- *Strict threading.* `@Published` state is touched only on the main thread. Services run on private
  serial queues. Properties named `work...` belong to `workQueue` alone. Results return with
  `DispatchQueue.main.async`. This is the rule that keeps the UI smooth and the state race free.
- *Views are cheap to throw away.* The panel's view tree and view models are destroyed on every close
  to save memory, so state that must survive (ticks, open groups) lives in `PanelUIState`, owned here.
- *Destructive actions go through one gate.* `requestConfirm` shows a card; nothing happens until
  `acceptConfirm`.
- *Platform work is behind a protocol.* `PlatformActions` (declared in `Presentation.swift`,
  implemented in `App/PlatformServices.swift`) holds everything that needs AppKit: Finder, terminals,
  notifications, sleep observers. The model never imports AppKit, so it can be tested with a fake.

**How (one tick, in React terms).** The full flow, with every queue, is in [flows/tick.md](../../../docs/flows/tick.md). The tick is a `setInterval` whose callback runs off the main
thread, builds a plain `TickResult` value from all the sources, and posts it to the main thread
where `apply` is the reducer.

```
timer (DispatchSourceTimer on workQueue)
   2 s while the panel is open;  5 s closed under memory pressure;  15 s closed and normal
tick()  (workQueue)
   MemoryMonitor.sample -> ProcessScanner.scan (leftovers, quiet processes inside) -> LeakDetector
   ClaudeIntegration.readState -> ClaudeStatusParser.limits
   Codex limits (at most every 60 s, or when the folder to read changes)
   profile discovery (every 10 s, or when dirty)
   SessionActivity x2 (work CPU, turn CPU) -> codexTurnVerdicts -> SessionAssembler.assemble
   updateSessionDetails (panel open) -> IdleReportRules -> SelfUsage (storage once a minute) -> PowerInfo
   -> TickResult   --DispatchQueue.main.async-->  apply(result)
   then (own queue)  Docker fetch if due
apply()  (main)
   assign changed @Published values only;  sendNotifications;  refreshAwake;  updateMenuBar;  updateSampling
```

Other flows through this folder:

- **Panel open and close.** `panelDidOpen` / `panelDidClose` change the tick rhythm, tell Docker and
  the details code whether to watch, and refresh account details.
- **Confirm step.** A view model builds a `ConfirmRequest` (title, message, the exact list, label,
  `onConfirm`, `isDestructive`) and calls `requestConfirm`. The `ConfirmCard` in the panel shows it.
  While a card is open, `requestConfirm` refuses a request with a different title (it returns false and logs);
  one with the same title replaces the open card.
- **Notifications.** `sendNotifications` (in `AppModel+Notifications.swift`) decides, once per tick: "needs you" once per event key,
  "finished" once per turn token and at most every 2 minutes (off by default), one batched "quiet for
  a while" notice (id `idle`; each item once, one notice per 6 hours, remembered in `UserDefaults`), and memory
  leak alerts (id `leak:<pid>`, 30 minute cooldown per process, `NotificationCooldown.leak`). Memory pressure has its own notices (in `AppModel+MenuBar.swift`, ids `pressure-warning` and
  `pressure-critical`, each with its own 10 minute cooldown): `apply` calls `checkPressureAlert` once per tick with the polled level the screen
  shows, and `PressureAlertRules` (KeelCore) decides. The kernel's pressure event only asks for an extra tick (`refreshSoon`); it sends nothing.
  Other features send their own: `limitreset:` (`Usage/AppModel+Resets.swift`),
  `limitpause:` (`SessionLimits/AppModel+SessionLimits.swift`), "Agents paused" (`SessionLimits/AppModel+MemoryPause.swift`, reusing the `pressure-...` id so it replaces the alert), `update:<version>` (`Updates/AppModel+Updates.swift`),
  `awake-paused` and `awake-slept` (`Awake/AppModel+Awake.swift`), `lid-leftover` (`Awake/AppModel+LidMode.swift`) and
  `account-switch` (`Accounts/AppModel+AccountSwitching.swift`). Clicking a banner goes to `openFromNotification(id:)`, which
  routes by id (the pure `NotificationTarget.forId`, tested in `KeelTests`): `needs:`, `finished:` and `stuck:` to the session's terminal (else the Now tab), `ask:` to the Now tab, `leak:` and `pressure-...` to the
  Memory tab (but `pressure-...` to the Now tab while agents are held for memory), `limitreset:` and `limitpause:` to the Now tab, `update:` to Settings; anything else just shows the
  panel. The recipe is in [ARCHITECTURE.md](../../../docs/ARCHITECTURE.md#add-a-notification).
- **How notifications go out** (`AppModel+NotificationsDelivery.swift`, rules in KeelCore `Core/NoticeText.swift`; docs/DECISIONS.md
  "Calmer notifications"). A feature calls `notice(id:title:body:category:cooldown:)`. Two levels, from the id
  (`NoticeLevels`): **Right away** (`needs:`, `ask:`, `limitpause:`, `test:`, `pressure-critical`, `lid-leftover`) goes to the
  Notifier at once, time-sensitive with sound; **Later** (everything else) is silent, waits in `NoticeRuntime.held` and goes out
  as one banner at most once an hour (one notice as itself, two or more as a "N updates from Keel" summary, id
  `later-summary`), never in quiet hours (`Config.notices`, 10 pm to 8 am by default). Messages that answer a click
  (`account-switch`, `account-terminal`, `terminal-open-failed`, `codex-folder-recreated`) still call `platform.notify`
  directly: they are never held. Once per tick `reconcileNotices` takes back every notification whose cause ended
  (`NoticeTakeBack`: a session that quit or whose turn ended, a prompt answered, memory back to normal, a pause lifted, Agent
  Awake back on, sleep back on, "Keel X is available" once X runs). `noticeProblem` is the "Keel couldn't notify you" line
  (an agent needs the person and notifications are off, have no banner, or were never allowed), shown once per state by
  the Now tab and the menu bar, with `fixNoticeProblem` / `dismissNoticeProblem`; `needsYouBlindSpots` lists Claude
  folders with a running session where Keel cannot see "needs you" at all (Show limits and status off). `ensureEventWatch`
  watches the hook events folder: a prompt that waits for the person refreshes within a second instead of on the next
  15 s tick (a later event, such as a subagent's tool, could replace the file before that tick). The runtime state is
  kept per AppModel through a weak box (an extension cannot add a stored property).
- **Config.** `updateConfig { ... }` changes the config on the main thread and hands a copy to the work
  queue, which saves it and flags the profiles dirty. `showToast(_:isError:)` shows a message for 5 seconds (12 for an error, which a click also dismisses) and has VoiceOver read it (`PlatformActions.announce`).
- **Start-up detail.** If "Apps opened from the Dock use the selected account too" is on, `init` removes
  `CODEX_HOME` and `CLAUDE_CONFIG_DIR` from Keel's own environment, so a relaunch does not mistake a
  value left in launchd for the user's choice.

## Files in reading order

| File | What it is |
| --- | --- |
| `AppModel.swift` | State (`@Published`), dependencies (services behind protocols where tests need a fake), the 11 serial queues (`workQueue`, `worktreeQueue`, `sizeQueue`, `dockerQueue`, `actionQueue`, `lidQueue`, `libraryQueue`, `updateQueue`, `accountQueue`, `accountCheckQueue`, `analyticsQueue`), `start`, `shutdown`, panel open and close, the tick and `apply`, the memory pressure source, `updateConfig`, `showToast`, `markProfilesDirty` and `refreshSoon`. The header comment lists the extension files. The tick's own caches and clocks (the leak watch, the Codex reading, the CPU activity and quiet clocks, the "last done" times) are one private value, `TickMemory`, read and written only in `AppModel.swift` and only on `workQueue` (the tick, plus `updateConfig` and `markProfilesDirty`, which mark the profiles for a fresh look). It also holds the Session limits state (`limitPauses`, `guardFolders`, `guardBusy` on main; `workResumes`, `workLimitInputs`, `workLimitsActive`, `workCodexConversations` on the work queue; `guardFiles`, `codexHooks`, `sessionLimitStore`), the usage-credits and token-burn state (`planStates`, `burnFlags`, `spendBook`, `spendDirty`, `spendSavedAt`, `burnBook` on main; `workCodexRolloutTimes` on the work queue; see `Usage/AppModel+Spend.swift`) and calls the extension's steps from `init`, `start`, `shutdown`, the tick and `apply`. |
| `AppModel+Notifications.swift` | `sendNotifications(for:)` (the once-per-tick decisions: needs you, finished, quiet for a while, leaks), `loadIdleNotices` / `saveIdleNotices` (the idle notice bookkeeping in `UserDefaults`) and the "review" intents for notification actions (`reviewLeftovers`, `reviewIdle`, `reviewMemory`). |
| `AppModel+NotificationsDelivery.swift` | `notice(...)` (Right away now, Later into the hourly summary and quiet hours), `flushLaterNotices`, `takeBackNotice`, `reconcileNotices` (take back what ended), the settings intents (`setLaterNotices`, `setQuietHours`, `quietHoursLine`, `heldNoticeCount`), the problem line (`noticeReach`, `noticeProblem`, `fixNoticeProblem`, `dismissNoticeProblem`, `needsYouBlindSpots` (ignored folders left out), `questionHookProblems`, `noteQuestionHook`; drawn at the top of the Now tab and in the menu bar tooltip) and the events folder watcher (`ensureEventWatch`). |
| `AppModel+MenuBar.swift` | `updateMenuBar(now:)` (the menu bar item: only the account in use, `menuBarProviders`, owner's decision 3; its tooltip, which starts with what waits for the person from any account, `waitingSessions` and `noticeGapLines`, and says "Claude isn't signed in for Work" instead of "No limits yet" when Keel knows the account in use has no Claude login (`signInTooltipLine`, Accounts/AppModel+SignInState.swift); its attention colour; and the account colour of the badge with two or more accounts), `setColorAccountBadges` (Settings > Appearance), the kernel pressure source (it only triggers `refreshSoon`) and the memory pressure notice (`checkPressureAlert`, `notifyPressure`). `pressureSource` and `pressureAlert` themselves are declared in `AppModel.swift`. |
| `AppModel+Migration.swift` | The rest of the Tend -> Keel migration. Finds every Claude Code profile and Codex home, calls `LegacyMigration.migrateIntegrations` on the work queue (it waits while the old Tend app runs), refreshes the scripts, flags the "Tend is now Keel" notice (and the Codex `/hooks` line) when files were rewritten, looks at a Claude folder first seen later (`migrateNewlySeenProfiles`), and watches the old Tend app and offers to quit it and move it to the Trash (`offerToRemoveLegacyApp`; it runs at every panel open, so it returns before the LaunchServices query once nothing can be asked, and reads the login item status Keel last read off the main thread). (The storage half runs at the top of `AppModel.init`.) See `KeelCore/Migration/README.md`. |
| `Presentation.swift` | Plain values the views render: `PanelTab` (now, memory, workspace, library), `Tone`, `ChoiceModel`, `ConfirmRequest`, `SurvivorCard` (with `dismissLabel` and `quitApp`), `AppQuitTarget`, `AppQuitRequest` (name, target, main process, bytes, `members`, `isTerminal`, `sessionLines`), `AppSignalResult` (sent, notFound, refused), `Attention`, `MenuBarUsage` (with `colorIndex`, the account colour of its badge, and `badgeColorIndex`, the rule: a Claude badge, two or more accounts to tell apart, the Settings switch on), `MenuBarState`, `TickResult` (with `spend`, the copies for the usage-credits and token-burn step), the `PlatformActions` protocol (including the quit calls `bundleIdentifier(atPath:)`, `runningAppPid`, `askToQuit`, `isRunning` and `forceQuit`, `runAdminShell`, the one call that can show the admin password prompt, and `cancelAdminShell`, which closes it), `AdminError` (cancelled, busy, failed), `LoginItemStatus` (enabled, off, needsApproval, launchAgent; `isOn`), `LoginItemResult`, `NotificationStatus` (on, bannersOff, off, notAsked, unavailable, with the Settings row's title, caption and `NotificationStatusAction`), `NotificationTestResult` (sent, off, unavailable, failed; its line) and `CancelToken`. The notification calls are `prepareNotifications`, `requestNotificationPermission`, `notificationStatus` / `lastNotificationStatus`, `sendTestNotification`, `openNotificationSettings`, the `notify*` family and `removeNotification`. The platform calls `setLoginItem`, `healLoginItem`, `openLoginItemsSettings` and `openFolder` belong to Open at login (the first two run on `actionQueue`). No UI framework is imported. |
| `AppModel+Actions.swift` | Cross-screen actions: `requestConfirm` / `acceptConfirm` / `cancelConfirm`, `jumpTarget(for:)` (KeelCore `JumpTargetRules`, read by the rows too), `jumpToSession(pid:)` (nothing for a session with no target; else jump and close the panel, or explain in a toast that names tmux only for a multiplexer), `openFromNotification(id:)` (where each id leads is the pure `NotificationTarget.forId`; a session with nothing to jump to opens the Now tab), `revealInFinder`, `quitApp`. |
| `ChangeForwarder.swift` | Seventeen lines: forwards `app.objectWillChange` to a screen view model's publisher, so views of that screen re-render when the store changes ("the view model subscribes to the store"). |
| `PanelUIState.swift` | State that must outlive the panel: un-ticked worktrees, ticked protected ones, open protected list, open Memory groups (including the Codex service's command trees, by `tree:<pid>:<start>` ids), the idle group, open Library rows. Plain class, not `@Published` on purpose (view models send `objectWillChange` themselves). Pruned after each refresh so ids that are reused never open expanded. Never saved. |

Where the other `AppModel` extensions live (the header of `AppModel.swift` lists every file): `Memory/` (`+Stop`,
`+Docker`), `Workspace/` (`+Workspace`, `+FolderAccess`), `Settings/` (`+Settings`, `+LoginItem`), `Panel/` (`+Header`),
`Awake/` (`+Awake`, `+LidMode`, `+LidCheck`), `SessionLimits/` (`+SessionLimits`, `+MemoryPause`, `+Freeze`), `Sessions/`
(`+Codex`, `+Details`, `+Subagents`), `Ask/`, `Usage/` (`+Resets`, `+UsageHistory`, `+Spend`), `Library/` (`+Library`,
`+GlobalSkills`), `Updates/`, `Onboarding/`, `Analytics/` and `Accounts/` (six files).

## Permissions, safety and privacy

The store holds no secrets. Memory-only: session titles, branches, process names and paths. On disk:
`config.json` (through `ConfigStore`, KeelCore), the idle notice bookkeeping in `UserDefaults`
(item ids and times, no names) and the idle clocks of what runs below the Codex service, also in
`UserDefaults` (`serviceActivityClocks`: pid, start time and two numbers per process, saved once a minute,
used once after a relaunch). Nothing is sent anywhere.

## Performance and memory

- The tick work happens off the main thread; the main thread only compares and assigns. Every
  assignment is guarded (`if x != new { x = new }`) so an unchanged value does not re-render.
- The timer has leeway so macOS can batch wake-ups (0.5 s open, 2 s closed, never zero; the numbers are in
  KeelCore's `TickPacing`); the closed panel at normal pressure ticks every 15 seconds.
- The idle clocks of the Codex service's processes go to `UserDefaults` at most once a minute, and only when
  they changed (most Macs have none, so nothing is written).
- What one tick costs, the budgets to verify and how to measure Keel: [PERFORMANCE.md](../../../docs/PERFORMANCE.md).
- Dictionaries keyed by session or process (announced events, last statuses, finished tokens) are
  filtered to live keys on every tick.

## Limits and next steps

- `AppModel` is the app's one big object: about 1,150 lines here, about 250 stored properties (85 `@Published`),
  11 queues and 35 extension files (about 8,600 lines) in 14 folders. The extension files carry each feature's
  actions and the rules are pure KeelCore functions, but every feature's state still sits on this one class and any
  feature can read another's. The first step is done (`TickMemory`: the tick's private caches are one value); the
  plan for the rest is in "Known architecture debt" in
  [ARCHITECTURE.md](../../../docs/ARCHITECTURE.md#known-architecture-debt-and-next-steps).
- The 2 s, 5 s and 15 s rhythms (`TickRhythm`, inside `AppModel`, reading KeelCore's `TickPacing`) and the 60 s, 10 s and 30 minute constants are in code, not settings.
- Checks that need a Mac (tick rhythm, a banner click): [Manual tests](../../../docs/MANUAL_TESTS.md#panel-and-menu-bar).

## Usage stats (opt-in)

`AppModel` holds the analytics client (nil without a PostHog key), `analyticsQueue` and a few main-thread marks; `ConfirmRequest` has two optional events, `shownEvent` and `cancelEvent`, which `requestConfirm` and `cancelConfirm` send, so every confirm card is a funnel step without each call site remembering. `PanelUIState.analyticsSentExpanded` keeps the "What's sent" disclosure open while the panel is. See `Sources/Keel/Analytics/README.md`.

## Updates and build settings

`AppModel` builds a `BuildConfig` (the public values in Info.plist) in `init`, runs `RetiredLicenseCleanup` right after the storage migration, calls `loadUpdates()` after `loadSessionLimits()`, and calls `updateTick(now:)` from `apply` (the schedule is looked at once a minute). The only network call is the version file, on `updateQueue` through `updateTransport`. `PlatformActions.openURL` opens https addresses. `openFromNotification` sends `update:` ids to Settings. The behaviour is in `Sources/Keel/Updates/README.md`.

## Tests

`AppModel` and `PanelUIState` need a live app and have no unit tests. The app target's tests are in `Tests/KeelTests`
(for this folder: `NotificationTargetTests`, where a banner click leads, and `NotificationDeliveryTests`). The rules the tick calls have tests (see
the KeelCore feature READMEs); notification decisions are in `AgentNoticeRulesTests` and
`IdleReportRulesTests`.

```
swift test --filter AgentNoticeRulesTests
swift test --filter IdleReportRulesTests
swift test --filter NotificationTargetTests
```

## Subagents in the tick

`tick` calls `evaluateSubagents` after the memory pause and freeze steps (their results say whether Keel holds every
agent) with the tick's limit pauses (each holds only the sessions it applies to) and puts the result in
`TickResult.subagents`; `apply` calls `applySubagents` right after `applyFreeze`, which
assigns `AppModel.subagents`, steps `subagentEpisodes` and sends the `stuck:<pid>:<start>:<agent id>` notification
(`Sessions/AppModel+Subagents.swift`). `macDidWake` records the wake time for the work queue, and the tick notices a
sleep by itself too (wall clock against system uptime); both and the hold times live in `workSubagentClock`
(KeelCore `SubagentClock`).
`updateMenuBar` reads `subagents` for the warning colour, and `openFromNotification` routes `stuck:` ids like `needs:`.
