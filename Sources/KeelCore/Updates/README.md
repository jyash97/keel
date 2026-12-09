# Updates (KeelCore side)

This folder decides **whether a newer version of Keel is out**: it reads a small version file, compares
version numbers, remembers the answer and says what to show. It also holds the one way Keel talks to the
network. It has no UI. The tick step, the notification and the Settings section are in
`Sources/Keel/Updates/` (read that README next).

**Flow:** how the data moves, step by step: [the update notice](../../../docs/flows/updates.md).

Written for a senior React/TypeScript developer who is new to Swift. No file here imports SwiftUI or
AppKit; only Foundation.

## What, why, how

**What the user sees.** Once a day Keel may fetch one small JSON file from the address in `KEEL_UPDATE_URL`.
If it names a newer version that this Mac can run, Settings shows "Keel 0.8.1 is out" with **Download**, the
panel footer says "Update available" and one notification is sent for that version. Download opens the address
in the browser. A copy signed with a Developer ID also offers **Update now** (`UpdateInstallRules.swift`): Keel
downloads the release's disk image and its SHA-256 from GitHub, checks the checksum, that the Keel.app inside is
signed by the same Team ID with Keel's bundle id and is the offered version, puts it next to the app, quits, and a
small script swaps the two copies and opens the new one. That click is the only time Keel downloads anything.
Settings > Advanced > **Check for updates** turns the notice off.

**Why.** Keel is shared as a plain download, with no Apple Developer ID and no server of its own. A version
file on a static site is the smallest thing that can tell people a new build exists.

**How.**

```
GET <KEEL_UPDATE_URL>   (UpdateClient over HTTPTransport: URLSessionTransport, or FakeTransport in tests)
        |
        v
UpdateRules.parse --> UpdateInfo --> UpdateRules.isNewer (SemanticVersion, minimumMacOS)
        |
        +--> UpdateText     (the headline, the footer line, the notification)
        +--> UpdateStore    (updateLastCheck.v1, updateAvailable.v1, updateNotifiedVersion.v1)
```

**The version file** (`KEEL_UPDATE_URL`), fetched with a plain GET:

```json
{ "version": "0.10.1", "url": "https://github.com/<owner>/keel/releases/download/v0.10.1/Keel-0.10.1.dmg", "notes": "Fixes the panel.", "minimumMacOS": "13.0" }
```

`version` and `url` are required. `url` must be https, without a user name or password, on the version file's own
host or on github.com (`UpdateRules.isAllowedDownload`, checked when the file is read and again before Download
opens it), so a changed version file cannot send the button to a `file://` address, an app's own scheme or
another site; `notes` (shown as one line, cut at 160 characters) and
`minimumMacOS` are optional; unknown fields are ignored; the file may not be larger than 64 KB.

**Schedule** (`UpdateRules.shouldCheck`): checks are on, there is an address, and the last check was a day
ago or more (or never, or "in the future" because the clock moved). The attempt is written down before the
request, so a failing network is still asked once a day.

**What goes over the network** (and nothing else, see the README privacy table): one `GET` of the version
file. No body, no version, no identifier. An ephemeral `URLSession` (no cookies, no cache), a 15 second
timeout, https. Headers: `User-Agent: Keel`, `Accept-Language: en`, plus URLSession's standard `Accept` and
`Accept-Encoding`. A redirect is followed only to the same host over https. An answer larger than 256 KB
(declared or received) is stopped while it arrives and counts as no answer.

## Files in reading order

| File | What it is |
| --- | --- |
| `HTTPTransport.swift` | `HTTPTransport` (a blocking "send this request" protocol, so tests can fake the network) and `URLSessionTransport`. |
| `SemanticVersion.swift` | `1.2.3`, `v1.2`, `1.2.3-beta.1`; `Comparable` with proper pre-release ordering. |
| `UpdateRules.swift` | `UpdateInfo`, `UpdateRules` (parse, isNewer, shouldCheck, visible, shouldNotify), `UpdateText`, `UpdateStore`. |
| `UpdateClient.swift` | The plain GET of the version file (status 200 only). |

Elsewhere: `Config.checkForUpdates` (`Core/Config.swift`, default on) and `BuildConfig.updateURL`
(`Core/BuildConfig.swift`, https only; `TEND_UPDATE_URL`, the old name, is read when
`KEEL_UPDATE_URL` is not set; old name, kept so builds made for Tend still work).

## Permissions and privacy

No admin rights. Reads and writes three UserDefaults keys. Sends only the request described above.

## Performance

Nothing runs between ticks. The network call is blocking, so the app runs it on a utility queue with a
15 second limit.

## Limits

- The release notes line is one line of at most 160 characters.
- Update now needs a Developer ID signed copy installed in a folder Keel can write (not the disk image, not a copy
  macOS translocated); an ad hoc signed copy (a release made without the signing secrets, or your own build) only
  offers Download. Keel never asks for an administrator password.

## Tests

`UpdateTests` (semantic versions, the file, the schedule, the store, the client with a fake transport) and
`BuildConfigTests` (the address rules).

## React terms

`HTTPTransport` is the `fetch` you inject so tests can pass a fake. `UpdateStore` is a tiny `persist`
adapter. `UpdateRules` are pure selectors: the clock is a parameter, nothing reads it.
