# Analytics (app side)

Opt-in, anonymous usage stats, as the app wires them. What may be sent, the rules, the queue and the request
are in `Sources/KeelCore/Analytics/` (read that README first); this folder connects them to the app: the one
`track` entry point, the consent switch, the Settings section and the Now card.

**Flow:** how the data moves, step by step: [usage stats](../../../docs/flows/analytics.md).

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What the user sees.**

- **Settings > Advanced > Usage stats**: the switch, the line "Off by default. Helps decide what to
  build next. No names, paths, prompts or code, ever." and **What's sent**, a list generated from the event enum.
- **The last setup screen** ("You're set."): a switch above Open Keel, off by default. Open Keel with it on gives consent, Open Keel
  with it off declines, Skip for now leaves it undecided.
- **The Now card** "Help improve Keel?" with **Share stats** / **No thanks**, once, when nobody has decided and
  the introduction is done.
- A build with no PostHog key shows none of this and runs none of it.

**How an event flows.**

```
feature code (main or any thread)
  -> AppModel.track(.event(...))      one entry point; hops to main with the time of the call
       analyticsClient == nil         (no key in this build)  return at once
       mode == .off                   drop
       mode == .holding / .sending    AnalyticsRules.queued -> AnalyticsClient.record   (analyticsQueue)
```

`AnalyticsClient` decides when to send (30 events, every 30 minutes from the tick, on quit, right after
opting in). The request goes through `HTTPTransport` on `analyticsQueue`, never on main.

## Where events are raised

Rule: raise an event where the outcome is known, not where the button is. Highlights:

| Where | Events |
| --- | --- |
| `AppDelegate` / `AppModel.init` / `analyticsTick` / `analyticsShutdown` | `app_launched`, `app_active` (once a day), `app_quit` |
| `AppModel.panelDidOpen`, `analyticsTabChanged`, `analyticsSettingsChanged` | `panel_opened`, `tab_viewed`, `settings_opened`, `memory_tab_state` (at most once an hour) |
| `Notifier` callbacks via `analyticsNotificationShown/Clicked(id:)` | `notification_shown`, `notification_clicked` (the kind comes from the notification id) |
| `AppModel+Onboarding` and the scenes | `onboarding_started`, `onboarding_step_viewed` (screens 1 to 7; 4 is the folders step, 5 the backup step, 6 the terminals step, 7 the status line step; also the steps a run after an update shows, which sends nothing else), `onboarding_skipped`, `onboarding_goals_chosen`, `onboarding_applied`, `onboarding_completed`, `notification_permission_result` (`analyticsNotificationPermission` in `AppModel+Analytics`, called by the app delegate, also for the first-notification question) |
| `ConfirmRequest.shownEvent` / `cancelEvent`, sent by `requestConfirm` / `cancelConfirm` | every `*_confirm_shown`, `*_cancelled`, `account_connect_shown`, `session_limits_card_shown`, `lid_mode_warning_shown` |
| `AppModel+AccountSwitching`, `+AddAccount`, `+AccountDetails`, `+ShellHook`, `AppModel+Settings` | `account_*`, `terminal_opened`, `account_connected`, `account_connect_failed` |
| `AppModel+Workspace` | `workspace_scan_started/completed`, `cleanup_completed` |
| `AppModel+Stop`, `AppModel+Docker` | `processes_stopped`, `docker_container_stopped`, `app_quit_clicked` |
| `AppModel+Library`, `AppModel+GlobalSkills` | `library_scanned/exported/compared`, `global_skills_card_shown`, `global_skills_synced` |
| `AppModel+Resets`, `analyticsTick` | `limit_reset_detected`, `limit_threshold_crossed`, `limits_first_seen` |
| `AppModel+SessionLimits` | `session_paused`, `session_resumed` |
| `AppModel+MemoryPause` | `memory_pause_started` (the pressure level), `memory_pause_lifted` (recovered, manual or cap, and how long it held in ranges); the switch is `feature_toggled [memory_pause]` |
| `AppModel+Freeze` | `commands_frozen` (how many, a range), `commands_thawed` (recovered, manual, cap, off or quit, and how long they were frozen in ranges); the switch is `feature_toggled [freeze_commands]` |
| `AppModel+Awake`, `AppModel+LidMode` | `awake_ended`, `lid_password_result`, `lid_run_started`, `lid_run_ended`, `lid_check`, `mac_slept_while_working`, `sleep_restore_clicked` |
| `AppModel+Updates`, `AppModel+LoginItem` | `update_available_shown`, `update_download_clicked`, `login_item_result` |
| `trackFeature` from the toggles | `feature_toggled` |
| `trackError` at the main error points | `error_shown` (area and a short code, never the message) |

## Threading

All state here is main-thread state (`analyticsMode`, the once-only marks, the throttle marks). `track` may be
called from any thread: off the main thread it hops to main first, keeping the original timestamp. The queue
and the request live on `analyticsQueue` inside `AnalyticsClient`. The only disk writes are a few
UserDefaults values, and only while consent is true. Closures that hop use `[weak self]`.

## Files in reading order

| File | What it is |
| --- | --- |
| `AppModel+Analytics.swift` | `track`, the consent functions (`setAnalyticsConsent`, the Now card, the Settings switch), once-only and throttle helpers, the launch / tick / quit hooks, usage levels, the memory tab state, notification hooks, `trackError`, `trackFeature`, `trackSessionJumped`. |
| `AnalyticsViewModel.swift` | What the Settings section and the Now card read and call: the switch, the "What's sent" list, the ask card. Picks sentences from `AnalyticsText`; adds none of its own. |
| `AnalyticsSettingsSection.swift` | Settings > Advanced > Usage stats. |
| `AnalyticsAskCard.swift` | The Now-tab card. |

Elsewhere: the stored properties and `init` in `Store/AppModel.swift`, `ConfirmRequest` in
`Store/Presentation.swift`, the launch source in `App/AppDelegate.swift`, the onboarding switch in
`Onboarding/`.

## Permissions and privacy

No admin rights. The one network call is the batch POST, only with consent, only to the host in the build.
Opting out deletes the id. See `docs/PRIVACY.md`.

## Performance

`track` is cheap (a lookup, a dictionary, an async hop). Nothing runs on a timer of its own: the 30 minute
flush is checked from the existing tick, at most once a minute.

## Limits

- The launch source is "unknown" when Open at login is on and macOS gave no signal.
- Watchdog-ended lid-closed runs (macOS ended it on its own) are not reported as a run end.

## Tests

None in this folder (it needs AppKit). The rules, the event list, the queue and the request are tested in
KeelCore: see `Sources/KeelCore/Analytics/README.md`.

## React terms

`track` is the single `analytics.track` you call from anywhere; it is not a hook. `AnalyticsViewModel` is the
container component's selector for the settings and card views, which render strings only. The consent
switch is a controlled input whose `onChange` ends in `setAnalyticsConsent`.
