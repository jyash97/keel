# Keel

[![CI](https://github.com/jyash97/keel/actions/workflows/ci.yml/badge.svg)](https://github.com/jyash97/keel/actions/workflows/ci.yml)
[![License: GPL v3](https://img.shields.io/badge/license-GPL%20v3-blue.svg)](LICENSE)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black.svg)

![Keel: a menu bar app for Claude Code and Codex](website/public/og.png)

**A menu bar app for Claude Code and Codex.**

AI coding agents run into usage limits, wait for your answer while you look away, and leave dev servers and project
copies behind. Keel sits in your menu bar and keeps an eye on all three.

Free and open source · Runs on your Mac · No account.

**[Download Keel](https://github.com/jyash97/keel/releases/latest)** · [keel.jyash97.com](https://keel.jyash97.com) ·
macOS 13 or later, Apple silicon and Intel

## What it does

| Job | What Keel does |
| --- | --- |
| **See your usage limit coming.** | 5-hour and weekly meters for every Claude Code account and Codex, when they reset, and 14 days of daily use with whether you are on pace. Optionally, agents pause before their next step at a level you pick, and carry on when the limit resets. A heads-up when work goes on with paid credits. |
| **Know the moment an agent needs you.** | A notification when an agent asks a question or waits for permission, with **Jump** to its terminal. Optionally answer **Allow** or **Deny** from Keel; Keel never allows anything by itself. It also says when a subagent may be stuck. |
| **Free up memory without losing work.** | Dev servers, test workers and language servers agents left idle, and Claude Code chats Cursor or VS Code left running after a new chat or a reload, each with the reason Keel thinks so. They stop when you confirm (or, if you turn it on, by themselves once their editor window is gone). When memory is very tight, agents can wait before their next step and carry on by themselves. |
| **Keep work and personal accounts apart.** | Each account keeps its own sign-in and limits. **Open terminal as** gives you a terminal that says which account it uses, new terminals follow the account you pick, and Keel warns when two accounts are really one login. It never switches by itself. |
| **Your Mac stays awake while agents work.** | **Agent Awake** keeps the Mac from idle-sleeping during long runs, within battery, heat and time limits. Optional lid-closed mode, with a lid check after you open it. |
| **Get your disk space back.** | Old git worktrees agents made and forgot, moved to the Trash after Keel checks nothing is open in them and no work is unsaved or unpushed. |

Also in Keel: every skill, MCP server, plugin and instruction file across Claude Code, Codex, Gemini CLI and Cursor in
one list, with a security check; optional tab names like "Personal · fix-login"; and **Update now**, which updates
Keel in place and restarts it.

Keel is native Swift (SwiftUI and AppKit) with no third-party dependencies and no web views, built to stay small and
nearly idle ([docs/PERFORMANCE.md](docs/PERFORMANCE.md)). It asks before it changes anything: a confirm card lists
exactly what will change or stop, and anything automatic is off until you turn it on.

## Install

1. Download `Keel-<version>.dmg` from the [latest release](https://github.com/jyash97/keel/releases/latest).
2. Open it and drag **Keel** to **Applications**, then open Keel from there.
3. A short setup asks what you want Keel to do and shows what will change before anything is written.

Releases are signed with a Developer ID and notarized by Apple. Later versions install from **Settings › Update now**.
The [user guide](docs/USER_GUIDE.md) covers first run, permissions, uninstalling and troubleshooting.

## Privacy

Keel runs on your Mac and needs no account. It never keeps or sends your prompts, code or chats, and never reads
sign-in tokens or the Keychain. (For Codex it reads the end of the session log in memory, to see its limits and
whether it is waiting, and keeps only those numbers.)

It goes online in three cases only:

- a once-a-day check of a small `version.json` file, with no identifier (Settings › Advanced › Updates);
- downloading an update from GitHub, only when you click **Update now**;
- anonymous usage stats, only if you turn them on (off by default); the exact events are listed in
  **Settings › Advanced › Usage stats › What's sent**.

The full list of what Keel reads and writes is in [docs/PRIVACY.md](docs/PRIVACY.md).

## Build from source

Requirements: macOS 13+, and Xcode 15+ (or the Command Line Tools with Swift 5.9+; `swift test` needs full
Xcode because XCTest ships with it).

```sh
git clone https://github.com/jyash97/keel.git
cd keel
./scripts/run-dev.sh        # build build/Keel.app and open it
```

Other commands:

```sh
swift build                 # debug build of the bare executable (no notifications or login item)
swift test                  # unit tests (KeelCore and the app's builders)
./scripts/build-app.sh      # release build, wrapped as build/Keel.app (ad-hoc signed unless SIGN_IDENTITY is set)
./scripts/make-dmg.sh       # build/Keel.app -> dist/Keel-<version>.dmg (+ .sha256)
```

Optional build settings live in `.env` (copy `.env.example`): the update-check address, the repository address
behind **Star on GitHub**, and the PostHog key and host for opt-in usage stats. `make-dmg.sh --universal` builds for Apple silicon and Intel. With `SIGN_IDENTITY` (a Developer ID) and
`NOTARY_PROFILE` set, the app and disk image are signed with the hardened runtime and notarized.

## Releasing

Every push to `main` that changes the app publishes a **Keel Canary** (without waiting for CI's tests): its own
pre-release and tag, `vX.Y.Z-canary.N`, with `Keel-X.Y.Z-canary.N.dmg` and notes listing what is not released yet.
Only the newest canary is kept on the [releases page](https://github.com/jyash97/keel/releases); nobody is told about it. A real release is one click: **Actions > Prepare release** picks the next
version (auto reads `[minor]`/`[major]` in commit messages), moves the `[Unreleased]` notes in
[CHANGELOG.md](CHANGELOG.md) under it, tags it, builds a universal `Keel-<version>.dmg` (notarized when set up),
publishes the GitHub release and updates [`version.json`](version.json) so installed copies say a new version is out. The whole cycle, betas, hotfixes and rollback are in
[docs/RELEASING.md](docs/RELEASING.md).

## Project layout

```
Sources/KeelCore/   the engine: all logic, no UI frameworks, unit tested
Sources/Keel/       the app: AppKit glue, view models and SwiftUI views
Tests/KeelCoreTests XCTest tests for KeelCore (rules, files, real git worktrees)
Tests/KeelTests     XCTest tests for the app's pure builders and helpers
scripts/            build-app, make-dmg, run-dev, bump-version, prepare-release, measure-keel
.github/            CI, canary builds, releases, the website deploy
docs/               architecture, flows, decisions, manual tests, user guide, privacy
website/            the website (Next.js, static, Cloudflare Pages)
```

Both targets are organised one folder per feature (Sessions, Memory, Workspace, Library, Awake, ...), and every
feature folder has a `README.md` explaining what it does, why, and its files in reading order. Start with
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) (the "Start here" path, the folder tables and a glossary that
matches screen words to code words); [docs/flows](docs/flows/README.md) shows how each feature works step by step,
[docs/MANUAL_TESTS.md](docs/MANUAL_TESTS.md) lists the checks that need a real Mac, and design decisions are
recorded in [docs/DECISIONS.md](docs/DECISIONS.md).

## Website

The site (landing page, privacy, terms) lives in [`website/`](website/README.md): Next.js exported as static
files at [keel.jyash97.com](https://keel.jyash97.com). Every push to `main` that changes `website/` deploys it by
itself: [`.github/workflows/website.yml`](.github/workflows/website.yml) type-checks, builds and uploads it to
Cloudflare Pages (pull requests are only checked). Vercel works too, with the same rule
(`website/scripts/vercel-ignore.sh`).

## Contributing

Issues and pull requests are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) first, and report security
issues privately as described in [SECURITY.md](SECURITY.md).

## Support

Keel is free and open source. If it helps you, [star it on GitHub](https://github.com/jyash97/keel): a star
helps other people find it.

## License

Copyright © 2026 Yash Joshi and Keel contributors.

Keel is free software: you can redistribute it and/or modify it under the terms of the
[GNU General Public License](LICENSE) as published by the Free Software Foundation, either version 3 of the License, or
(at your option) any later version. Keel is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY;
without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
[GNU General Public License](LICENSE) for more details.
