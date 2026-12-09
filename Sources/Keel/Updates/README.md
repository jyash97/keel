# Updates (app side)

The "a new version is out" notice, as the app shows it. The rules, the sentences and the version file
reader are in `Sources/KeelCore/Updates/` (read that README first); this folder connects them to the tick,
the notification and Settings.

**Flow:** how the data moves, step by step: [the update notice](../../../docs/flows/updates.md).

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What the user sees.**

- **Top of Settings**: "Keel 0.8.1 is out" with **Download** (opens the browser), only when an update
  exists. **Settings > Advanced > Updates** holds the **Check for updates** switch.
- **A quiet line in the panel footer**: "Update available · Details" (Details opens Settings).
- **One notification per new version** (a click opens Settings).

**How a tick flows.**

```
AppModel.apply (main, every refresh)
  -> updateTick(now)        at most once a minute looks at the schedule
       UpdateRules.shouldCheck -> updateQueue: GET -> main: updateFetchFinished
```

`updateFetchFinished` forgets the answer when the switch was turned off meanwhile, clears a stored update
that is no longer newer, and otherwise stores the update, publishes `availableUpdate` and sends the one
notification for that version.

## Threading

`availableUpdate`, `updateFetchInFlight` and `lastUpdateTick` are main-thread state. The GET runs on
`updateQueue` (blocking, 15 second limit) and returns to main with `DispatchQueue.main.async` and a
`[weak self]`. Only one fetch runs at a time.

## Files in reading order

| File | What it is |
| --- | --- |
| `AppModel+Updates.swift` | `loadUpdates`, `updateTick` (records the attempt before the request), `updateFetchFinished`, `setCheckForUpdates`, `downloadUpdate`. |
| `UpdatesViewModel.swift` | Everything the views read and call: the headline, the notes, Download, the switch and its caption, the footer line. Picks sentences from `UpdateText`; adds none of its own. |
| `UpdatesSettingsSection.swift` | `UpdateBanner` (the "Keel X is out" line at the top of Settings, drawn only when an update exists) and `UpdateCheckSection` (the "Check for updates" switch, in Advanced; not drawn in a build without an update address, `showsCheckSection`). The update notification is a Later notice through `notice(...)` (decision 5): silent, in the next summary, held in quiet hours, taken back once that version runs. |
| `UpdateFooterStrip.swift` | The "Update available" line in the panel footer. |

Elsewhere: the stored properties and `init` in `Store/AppModel.swift`, `openFromNotification` in
`Store/AppModel+Actions.swift`, `PlatformActions.openURL` in `Store/Presentation.swift`. The Support Keel
section of Settings is in `Settings/` (it has nothing to do with updates; both read `BuildConfig`).

## Usage stats

The update notice raises `update_available_shown` (the new version number, once per version) and `update_download_clicked`; the **Check for updates** switch raises `feature_toggled`. The shared network code (`HTTPTransport`) is also used by the opt-in usage stats client. See `Sources/Keel/Analytics/README.md`.

## Permissions and privacy

The only network call is one version-file GET at most once a day (off with **Check for updates**).
`PlatformActions.openURL` opens https addresses only. No Keychain, no user name, no computer name.

## Performance

Nothing runs in the background of its own: a tick costs a few comparisons. The footer line exists only
while the panel is open and shows nothing when there is no update.

## Limits

- Download opens the browser. Update now (`AppModel+UpdateInstall.swift`, `UpdateInstaller.swift`) downloads and
  installs only after that click, and only into a Developer ID signed copy (see KeelCore's Updates README).

## Tests

None in this folder (it needs AppKit). The rules it uses are tested in KeelCore: see
`Sources/KeelCore/Updates/README.md`.
