# Releasing Keel

How a change gets from `main` to people's Macs: the rhythm, the one-click release, betas, hotfixes, and what to
do when a release goes wrong.

## The cycle

| | When | What ships |
|---|---|---|
| **Minor** `0.12.0` | Every **2 weeks**, on a Tuesday, when `[Unreleased]` has something | New features and improvements |
| **Patch** `0.12.1` | **Any day**, as soon as a fix is merged | Fixes only, nothing new |
| **Beta** `0.12.0-beta.1` | Optional, a few days before a minor with a risky change | A test build for people who opt in |
| **Major** `1.0.0` | When Keel is stable enough to promise it (see below) | Whatever earns the number |

A two-week minor is a target, not a rule: skip it when there is nothing worth shipping, and don't hold a
finished fix for it (that's what patches are for). Tuesdays leave the rest of the week to react to reports.

```
 main ──●──●──●──●──●──●──●──●──●──●──●──●──●──
           │           │        │           │
        0.11.0   0.12.0-beta.1  0.12.0    0.12.1
        (minor)   (optional)   (minor)    (fix)
```

**Versions** follow [Semantic Versioning](https://semver.org). Before 1.0, a minor may change how something
works (the changelog says how); a patch never adds or changes features. **1.0.0** means: settings and the
files Keel writes stay compatible from then on, Developer ID signing and notarization are set up, and
the open issues have no known data-loss bugs.

## Day to day

Every pull request that a user would notice adds one line under `## [Unreleased]` in
[CHANGELOG.md](../CHANGELOG.md): what changed, in the user's words, with the first bullet of a release
being the one-line notice Keel shows ("Keel 0.12.0 is out"). CI builds and tests every push and pull request.
Nothing is stored besides the releases themselves: CI keeps no files, and only the newest canary is kept.

## Two kinds of download

| | Canary build | Release |
|---|---|---|
| When | By itself, after every push to `main` that changes the app (it doesn't wait for CI's tests) | When you run **Actions › Prepare release** (or publish a release on GitHub) |
| Where | Its own GitHub pre-release and tag `vX.Y.Z-canary.N` (X.Y.Z: the next minor after the last release; N: the run number), file `Keel-X.Y.Z-canary.N.dmg` and its SHA-256; only the newest canary is kept | Its own GitHub release `vX.Y.Z` with `Keel-X.Y.Z.dmg`, its SHA-256 and `Keel.dmg` |
| Version | The last release's number with this build's number; nothing in the repository changes | The next number; VERSION, the code's version and CHANGELOG.md are updated in a `Release X.Y.Z` commit |
| Notes | What is on main but not released: the `[Unreleased]` notes and the commits since the last release | The new version's section of CHANGELOG.md |
| Who hears about it | Nobody: no update notice, not GitHub's "latest release", the website keeps the stable download | Everyone: `version.json` is updated, so installed copies say a new version is out |
| Website | Not part of either: every push to `main` that changes `website/` deploys the site by itself | Its Download button always gives the newest release's `Keel.dmg`, so it follows a release with nothing to redeploy |

Canary builds (`.github/workflows/canary.yml`) come with every push, each with its own tag, so the newest pre-release on
the releases page always shows what is coming next. Each canary deletes the older ones (pre-release and tag), so only
the newest is kept; to try an older commit, build it yourself (`./scripts/make-dmg.sh`). Use them to try changes on
your own Mac before you cut a release. Their tags never start the Release workflow (it skips `-canary.` tags), and
release scripts only look at `vX.Y.Z` and `vX.Y.Z-beta.N` tags.

## Shipping a release

**Actions › Prepare release › Run workflow.** The kind is **auto** unless you pick another:

- **auto** reads the commit messages since the last release: `[minor]` (or a `feat:` subject) makes a minor release
  (`0.12.0`), `[major]` (or `BREAKING CHANGE`) a major one (`1.0.0`), a line `Release-As: 1.0.0` that exact version,
  anything else a patch (`0.11.1`). The first release after a version that was never tagged here is a minor one.
  It releases nothing when only docs, the website or CI changed since the last release.
- **patch / minor / major**, or an exact version in the box, to choose yourself.

The notes are the `## [Unreleased]` section of CHANGELOG.md; with **auto** and nothing written there, the commit
subjects since the last release are used, so every release has notes. A `[skip release]` in the newest commit's
message also stops **auto**. When there is nothing to release, the run ends green and says why. Check first on your
Mac with `./scripts/prepare-release.sh auto --dry-run`.

Before you run it, check that CI on `main` is green and `[Unreleased]` reads well: its first bullet becomes the
update notice. That's all. The workflow:

1. picks the next version from the last release (`0.11.0` + minor = `0.12.0`),
2. moves the `[Unreleased]` notes under `## [0.12.0] - <date>` and sets the version in `VERSION`,
3. commits `Release 0.12.0` to `main` and tags `v0.12.0`,
4. starts the Release workflow for that tag. It first checks whether the release already exists (the **Already
   released?** step in `release.yml`) and, if so, says "already released; nothing to do" and stops. That happens when
   a `RELEASE_TOKEN` is set: the tag then starts the Release workflow by itself, next to the direct call, and the
   second run must not build again,
5. runs the tests, unless CI already passed on the same code (the commit before `Release 0.12.0`, which only
   changes `VERSION` and `CHANGELOG.md`; so a release is quickest when you start it after CI is green), then builds
   on macOS (the Apple silicon and Intel halves side by side, then joined), makes the universal
   `Keel-0.12.0.dmg`, and publishes the GitHub release with
   the notes, the SHA-256, and `Keel.dmg` (what the website's Download button fetches),
6. and updates `version.json`, so installed copies say "Keel 0.12.0 is out" within a day. The website's
   Download button gets 0.12.0 by itself. The site itself is deployed separately: every push to `main` that
   changes `website/` deploys it at once (the *Website* workflow), so write site copy about a new feature in the
   same push as the release, or after it.

The same thing from a terminal: `./scripts/prepare-release.sh minor --push` (add `--dry-run` to see it first).
For the first public release, or any exact number, give the version instead: `1.0.0`.

## Or: publish a release on GitHub

If you prefer GitHub's own page: **Releases > Draft a new release**, type a new tag such as `v0.12.0`, write
the notes and press **Publish release**. The *Release* workflow starts by itself, builds the disk image on a
Mac, and uploads `Keel-0.12.0.dmg`, its SHA-256 and `Keel.dmg` to that release about 15–25 minutes later. Your
title and notes are kept. A stable release also updates `version.json`, as above. Tick
**Set as a pre-release** (or use a tag like `v0.12.0-beta.1`) for a beta: no `Keel.dmg`, no update notice.

This path does not edit `VERSION` or `CHANGELOG.md` on `main`: the build uses the tag's version and the run
shows a warning when `VERSION` disagrees. Run **Prepare release** next time (or update `VERSION` by hand) so
the two stay in step. The one-click flow above does all of that for you.

## Betas

For a change you want tried before everyone gets it (a new feature, anything touching files or processes):
run **Prepare release** with **beta** ticked. It tags `v0.12.0-beta.1` (then `.2`, `.3`...) and publishes a
GitHub **pre-release** with the `[Unreleased]` notes. Betas are never offered as updates and never become the
website's download, so only people who go to the Releases page get them. Ask for testers in the release or an
issue, give it a few days, then ship the stable release as usual. The changelog is not touched by a beta.

## Before you click (stable releases)

The workflow builds and tests, but it can't use the app. For a minor release, on a real Mac:

- [ ] The DMG opens, Keel drags to Applications and starts (with the Open Anyway step if unsigned)
- [ ] Upgrade over the previous version: settings, accounts and Open at login survive
- [ ] The introduction runs on a fresh account (Settings > Advanced > Run setup again)
- [ ] Limits appear after Show limits and status is on and Claude replies once
- [ ] Anything new that reads, writes or sends something is listed in [PRIVACY.md](PRIVACY.md)
- [ ] macOS 13 still works if anything near the system changed (login item, lid mode, notifications)

Patches only need the item they fix checked.

## Hotfixes

Fix on `main` (a pull request like any other, with its changelog line), then **Prepare release > patch**.
Keel has one line of releases, so there are no release branches: if `main` has unfinished work you don't
want to ship, hold it behind a setting or revert it for the patch.

## When a release is bad

1. **Stop the update notice:** revert the `version.json` commit on `main` (installed copies stop announcing
   it within a day), or point it at the previous version.
2. **Stop new downloads:** edit the GitHub release and tick *Set as a pre-release*; `releases/latest` then
   serves the previous version again, and so does the website's Download button.
3. **Ship the fix as a patch**, which becomes the latest release and the update notice.

Never delete a tag or reuse a version number: people may already have that build.

## One-time setup

- **Repository settings > Actions > General:** workflow permissions "Read and write".
- **If `main` is protected:** let GitHub Actions push to it (add it to the bypass list), or add a
  `RELEASE_TOKEN` secret (a fine-grained token with *Contents: read and write*).
- **Optional variables:** `KEEL_POSTHOG_KEY`, `KEEL_POSTHOG_HOST`
  (listed at the top of `.github/workflows/release.yml`).
- **Website deploys:** the `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID` secrets (setup steps at the top of
  `.github/workflows/website.yml`). Without them the site is still built and checked, and the deploy step fails
  saying what is missing.
- **Signing and notarization** (removes the "cannot be verified" warning; needs an Apple Developer account):
  the six `MACOS_*` / `NOTARY_*` secrets listed in the same file. Without them releases are signed ad hoc.
  Ad hoc is fine to start with: the DMG works, but on first launch macOS says Keel "cannot be verified". On macOS
  15 people open **System Settings > Privacy & Security** and click **Open Anyway** (on 13 and 14: right-click
  Keel > Open). The website's download section and the README say this.

## Files

| File | Role |
|---|---|
| `scripts/prepare-release.sh` | Picks the version, updates `VERSION` and the changelog, commits and tags |
| `scripts/bump-version.sh` | Writes a version into `VERSION` and the code's fallback (used by the above) |
| `.github/workflows/ci.yml` | Builds and tests every push and pull request on a Mac, and lists the code slowest to compile in the run's summary. Keeps no files |
| `.github/workflows/prepare-release.yml` | The one-click button; runs the script, then the release |
| `.github/workflows/release.yml` | Skips when the release already exists, otherwise tests (unless CI already passed on the same code), builds, publishes the release, updates `version.json` |
| `.github/workflows/canary.yml` | After every push to main that changes the app: builds `Keel-X.Y.Z-canary.N.dmg` and publishes it as its own pre-release `vX.Y.Z-canary.N` with the not-yet-released notes |
| `.github/actions/import-signing` | The optional certificate setup that `release.yml` and `canary.yml` share |
| `.github/workflows/website.yml` | Deploys the website to Cloudflare Pages on pushes to `main` that change `website/`; pull requests only check |
| `version.json` | What installed copies read to say a new version is out (stable releases only) |
