# Contributing to Keel

Thanks for helping. Keel is a small, careful app: it runs on people's machines next to their coding agents, edits
a few of their config files, and can stop processes. Changes are reviewed with that in mind.

## Start here

1. Run `./scripts/run-dev.sh`. It builds `build/Keel.app` and opens it.
2. Run `swift test`.
3. Read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): the folder tables, "Rules for where code goes" and the glossary (the screen says "Cleanup", the code says `workspace`).
4. Read the `README.md` of the feature folder you are changing, and its flow in [docs/flows](docs/flows/README.md).

Doing one of the usual jobs? Follow its recipe in ARCHITECTURE:
[add a setting](docs/ARCHITECTURE.md#add-a-setting), [add a notification](docs/ARCHITECTURE.md#add-a-notification),
[add a feature](docs/ARCHITECTURE.md#add-a-feature). Checks that need a real Mac are in
[docs/MANUAL_TESTS.md](docs/MANUAL_TESTS.md).

## Before you start

- For anything bigger than a small fix, open an issue first so we can agree on the approach.
- Design decisions and their reasons are in [docs/DECISIONS.md](docs/DECISIONS.md).

## Setup

macOS 13+ with Xcode 15+ (full Xcode is needed for `swift test`).

```sh
./scripts/run-dev.sh   # build build/Keel.app and open it
swift test             # run the KeelCore tests
```

## Ground rules

- **Logic goes in `KeelCore`**, as pure functions where possible, with tests in `Tests/KeelCoreTests`. `KeelCore`
  never imports SwiftUI or AppKit. Views only render strings their view model prepared.
- **No third-party dependencies, and no network calls beyond the two Keel already makes**: the update check, and
  the opt-in anonymous usage stats (`KeelCore/Analytics`, off unless the person turned it on and the build has a
  PostHog key). Both go through `HTTPTransport`.
- **Usage stats**: a new event is a case in `AnalyticsEventName` plus a typed factory in `AnalyticsEvent.swift`
  (enums, flags, count buckets; never a free string, path, name or error text), raised where the outcome is
  known, and listed in [docs/PRIVACY.md](docs/PRIVACY.md). See `Sources/KeelCore/Analytics/README.md`.
  Never send anything without consent: go through `AppModel.track`.
- **Destructive actions go through a confirm card** (`AppModel.requestConfirm`) that lists exactly what will
  happen. Prefer the Trash to deleting (the one exception is an old worktree after Keel's re-checks, see `DeletingFolders`), `SIGTERM` to `SIGKILL`, and never use `--force`.
- **Editing a user's file**: back it up first, write atomically, keep their content and permissions, and stop
  with an error rather than guess when the file has a shape Keel does not understand.
- **Privacy**: if your change reads or writes something new, update [docs/PRIVACY.md](docs/PRIVACY.md).
- **Low memory**: keep to the rules in [docs/SAFETY_AND_MEMORY.md](docs/SAFETY_AND_MEMORY.md) (no timers or
  repeating animations in views, only read file tails, prune caches). Motion goes through
  `Sources/Keel/DesignSystem/Motion.swift` (its README says how).
- **No new `Tend` names.** CI has a step "No new Tend names" that fails on any
  identifier starting with `Tend` or `tend`. A line that must read an old name (a file or key written by an
  old install) carries the comment `// old name, kept so files from Tend still load`.
- Colours, fonts and spacing come from `DesignSystem/Tokens.swift`, and every colour works in light and dark.

## Pull requests

- Keep each PR to one change, with a clear description of what and why, and screenshots for UI changes.
- `swift build` and `swift test` must pass (CI runs both on macOS).
- Add an entry under `## [Unreleased]` in [CHANGELOG.md](CHANGELOG.md) for anything a user would notice
  (releases are cut from it: see [docs/RELEASING.md](docs/RELEASING.md)).
- New feature folder? Add its `README.md` to the target's `exclude:` list in `Package.swift`.

## Ideas that are not built yet

A weekly ledger, a prompts library, installing or copying skills from the Skills tab, a full export and import
bundle, an MCP context-size estimate, config history, a "Rescue" button on protected worktrees, "Agent logs and
caches" on the Cleanup tab, and an in-app updater (Keel only announces new versions). Open an issue before
starting on one.

By contributing you agree that your contributions are licensed under the [MIT license](LICENSE).
