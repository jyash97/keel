# Keel

[![CI](https://github.com/jyash97/keel/actions/workflows/ci.yml/badge.svg)](https://github.com/jyash97/keel/actions/workflows/ci.yml)
[![License: GPL v3](https://img.shields.io/badge/license-GPL%20v3-blue.svg)](LICENSE)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black.svg)

A quiet macOS menu bar app that keeps Claude Code and Codex running.

**Website:** [keel.jyash97.com](https://keel.jyash97.com) · **Download:** [latest release](https://github.com/jyash97/keel/releases/latest)

Keel shows how much of your Claude Code and Codex limits is left and pauses agents before they run out, tells you
the moment one needs you (or a subagent looks stuck), holds agents when memory runs out, keeps the Mac awake
during long runs, and clears the worktrees and processes agents leave behind. It is native Swift (SwiftUI +
AppKit) with no third-party dependencies, no web views and no account. Usage stats are off unless you opt in.
It is built to stay small and nearly idle; [docs/PERFORMANCE.md](docs/PERFORMANCE.md) has the targets and how to
measure them.

Keel is free and open source under the [GNU GPL v3](LICENSE).

## Features

- **Now** - one card for each Claude Code account and for Codex. A card shows the 5-hour and weekly usage limits,
  when they reset, and a small chart of your daily usage. Under it are the agent sessions (needs you, working,
  idle) with a **Jump** button to the terminal tab. A session says when a subagent (a helper agent) may be stuck.
  A line at the bottom, **Worth a look**, points to memory and cleanup wins.
- **Needs you** - Keel tells you when an agent waits for a permission or asks a question, so you do not have to
  watch the terminal. Settings > Alerts and prompts shows whether macOS lets Keel's notifications through and
  has a **Send test** button.
- **Memory** - memory pressure, agents with their MCP servers, leak alerts (an agent session whose memory grows fast), Docker
  containers, and **leftovers**: dev servers, test workers and language servers that are idle *and* abandoned
  by the agent or terminal that started them. Nothing is ever stopped without a confirm card.
- **Cleanup** - finds git worktrees (extra copies of a project that agents make) in your code folders and
  marks old ones. Removing an old worktree that passed Keel's safety re-checks (nothing open in it, no unsaved
  changes, no unpushed commits) moves its folder to the Trash (choose **Delete for good** in the bar at the
  bottom of the tab to delete it right away instead); `node_modules` and worktrees with unsaved work always go to the Trash.
  Branches stay unless you tick **Delete merged PR branches** (then fully merged ones go with `git branch -d`).
  Never `--force`, never `git branch -D`.
- **Skills** - every skill, MCP server, plugin, command, hook and instruction file across Claude Code, Codex,
  Gemini CLI and Cursor, in one section for each kind. It has a security check, an exportable lockfile, and a
  **Use everywhere** switch that shares a skill with every agent and account as links.
- **Accounts** - switch between Claude Code and Codex profiles; new terminals follow the switch once you turn that on,
  and each account's menu bar badge takes its colour. `~/.claude` is always the Default account; other Claude folders
  Keel finds become a separate account, count as the same login as Default, or are ignored, as you choose. Each folder keeps its own sign-in; Keel checks it with `claude auth status`, says
  when a variable such as `ANTHROPIC_API_KEY` makes every account use one sign-in, and offers "Sign in again" when two
  accounts share one. Managed settings (`forceLoginOrgUUID`, `apiKeyHelper`) apply to every folder, and the Claude
  desktop app keeps its own sign-in and ignores Keel.
- **Agent Awake** - keeps the Mac from idle-sleeping while agents work, with battery, heat and time limits.
  Agent Awake stops after 4 hours and below a battery floor you set. Optional lid-closed mode (asks for your password; a watchdog restores sleep, and after a crash it comes back at the next restart or with Keel's restore button). After the lid opens, a
  lid check says whether the Mac really stayed awake.
- **Pause agents near a limit** - opt-in hooks that pause an agent before its next step near a 5-hour or weekly
  limit, or a per-conversation budget.
- **Usage credits** - when a 5-hour or weekly limit is used up and work goes on with paid credits, the account's card,
  the menu bar and one notification say so. Codex shows the credits left; Claude Code does not report its usage credits,
  so Keel infers them and shows an estimate ("≈ $4.20 since the 5-hour limit"). Opt-in: pause agents instead of using
  credits.
- **Sessions using tokens fast** - the session that eats most of your 5-hour limit says so on its row, and a notification
  comes when, at that pace, the limit runs out within the hour.
- **Pause agents when memory is tight** - opt-in: while memory is very tight (or getting tight), working agents
  wait before their next step and carry on by themselves when memory frees up, with **Resume now**. It stops
  agents starting new work; it does not free memory they already use. An opt-in extra freezes the commands they
  started while memory is very tight.
- **Answer permission prompts in Keel** - opt-in: allow or deny what an agent asks to run from the Now tab or a
  notification. Keel never allows anything itself; unanswered prompts are asked in the terminal as usual.
- **Stuck subagents** - Keel tells you when a subagent has made no progress for a while (5, 10, 20 or 30
  minutes, you choose). It says "may be stuck", never that it is.
- **Setup** - the first time Keel opens, three short screens ask what you want Keel to do and show exactly what will
  change before anything is written (a fourth asks how to use any Claude folders besides `~/.claude`).

## Install

1. Download `Keel-<version>.dmg` from the [latest release](https://github.com/jyash97/keel/releases/latest).
2. Open it and drag **Keel** to **Applications**, then open Keel from there.
3. If macOS says it cannot verify the app, open **System Settings > Privacy & Security** and press
   **Open Anyway** (macOS 15+), or right-click Keel and choose **Open** (macOS 13-14). This is needed once.

Requires macOS 13 (Ventura) or later, on Apple silicon or Intel. The [user guide](docs/USER_GUIDE.md) covers first
run, permissions, uninstalling and troubleshooting.

## Privacy

Keel runs entirely on your Mac. It makes two kinds of network request. One is an optional once-a-day check of
a small `version.json` file (turn it off in **Settings > Advanced > Updates > Check for updates**); it sends no identifier, not even the app
version. The other exists only if you turn it on: **Share anonymous usage stats** (off by default, in
**Settings > Advanced > Usage stats** or on the last introduction step) sends a short list of anonymous events about which
features are used, with a random id you can delete by switching it off, and never a name, path, prompt or code.
A build made without a PostHog key has neither the switch nor the code path. The exact events are listed in
**Settings > Advanced > Usage stats > What's sent** and in [docs/PRIVACY.md](docs/PRIVACY.md). It never keeps or sends your transcripts (for Codex it reads the end of the session log in memory, to see its limits and whether it is waiting, and keeps only those numbers and event types), never reads tokens or the Keychain, and never changes a file of yours without a confirm
card that lists exactly what will change, with a backup first. The full list of what Keel reads and writes is in
[docs/PRIVACY.md](docs/PRIVACY.md).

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
./scripts/build-app.sh      # release build, wrapped as build/Keel.app (ad-hoc signed)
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
