#!/bin/bash
# prepare-release.sh - cuts a release: picks the next version, writes it down, and tags it.
# The "Prepare release" GitHub workflow runs this; you can also run it on your Mac.
#
# Usage: ./scripts/prepare-release.sh <auto|patch|minor|major|X.Y.Z> [--beta] [--push] [--dry-run]
#   auto                    the default in Actions > Prepare release; picks the kind for you:
#                             - nothing in the app changed since the last release (only docs, website, CI): no release
#                             - otherwise the kind is read from the commit messages since the last release:
#                               "[major]" or "BREAKING CHANGE" -> major, "[minor]" or a "feat:" subject -> minor,
#                               "Release-As: X.Y.Z" in a message -> exactly that version, anything else -> patch;
#                               the first release after a version that was never tagged is a minor one
#                             - "[skip release]" in the newest commit's message: no release
#                             - empty [Unreleased] notes are filled from the commit subjects
#   patch | minor | major   the next version, counted from the last stable tag (v1.2.3 -> 1.2.4 / 1.3.0 / 2.0.0)
#   X.Y.Z                   an exact version instead (for example the first public release)
#   --beta                  a test build for early users: tag vX.Y.Z-beta.N, a GitHub pre-release, no update
#                           notice for everyone else, and the changelog stays under [Unreleased]
#   --push                  push the commit and the tag to origin (that starts the Release workflow)
#   --dry-run               say what would happen, change nothing
#
# A stable release:  VERSION and the code's fallback version are set, CHANGELOG's [Unreleased] section becomes
#                    "## [X.Y.Z] - YYYY-MM-DD" (with a new empty [Unreleased] above it), one commit
#                    "Release X.Y.Z", and the tag vX.Y.Z.
# A beta:            VERSION is set to X.Y.Z if it isn't already (commit "Start X.Y.Z betas"), and the tag
#                    vX.Y.Z-beta.N, N one more than the last beta of that version.
set -euo pipefail
cd "$(dirname "$0")/.."

BUMP=""
BETA=0
PUSH=0
DRY=0
for arg in "$@"; do
  case "$arg" in
    auto|patch|minor|major) BUMP="$arg" ;;
    --beta) BETA=1 ;;
    --push) PUSH=1 ;;
    --dry-run) DRY=1 ;;
    -h|--help) sed -n '2,/^set -/p' scripts/prepare-release.sh | sed '$d'; exit 0 ;;
    *)
      if [[ "$arg" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then BUMP="$arg"
      else echo "error: unknown argument '$arg' (see --help)" >&2; exit 2; fi ;;
  esac
done
[ -n "$BUMP" ] || { echo "usage: $0 <auto|patch|minor|major|X.Y.Z> [--beta] [--push] [--dry-run]" >&2; exit 2; }
if [ "$BUMP" = auto ] && [ "$BETA" = 1 ]; then echo "error: auto makes stable releases only" >&2; exit 2; fi

say() { echo "==> $*"; }
run() { if [ "$DRY" = 1 ]; then echo "    (dry run) $*"; else "$@"; fi; }

# Releases are cut from a clean tree.
if [ "$DRY" = 0 ] && [ -n "$(git status --porcelain)" ]; then
  echo "error: the working tree has uncommitted changes; commit or stash them first." >&2
  exit 1
fi
git fetch --tags --quiet origin 2>/dev/null || true

# The last stable release: the highest of the stable tags (vX.Y.Z; betas don't count) and the versions
# CHANGELOG.md has a section for (so the first release counts from the history written there, and a beta that
# moved VERSION ahead is not counted twice).
LAST="$( { git tag -l 'v*' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sed 's/^v//'
           grep -oE '^## \[[0-9]+\.[0-9]+\.[0-9]+\]' CHANGELOG.md | grep -oE '[0-9]+\.[0-9]+\.[0-9]+'; } \
         | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1 || true)"
[ -n "$LAST" ] || LAST="0.0.0"
say "Last stable release: $LAST"

# For the GitHub workflow: say "nothing released" and stop.
nothing() {
  say "No release: $1"
  if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "skip=true" >> "$GITHUB_OUTPUT"; fi
  exit 0
}

AUTO=0
if [ "$BUMP" = auto ]; then
  AUTO=1
  if git log -1 --format=%B | grep -qiF '[skip release]'; then nothing "the newest commit says [skip release]"; fi
  if git rev-parse -q --verify "refs/tags/v$LAST" >/dev/null; then
    RANGE="v$LAST..HEAD"
    # Only changes to the app make a release; docs, the website and CI files alone do not.
    if ! git diff --name-only "$RANGE" | grep -qE '^(Sources/|Resources/|Package\.swift$|Package\.resolved$|VERSION$|scripts/build-app\.sh$)'; then
      nothing "nothing in the app changed since v$LAST"
    fi
    MSGS="$(git log --format=%B "$RANGE")"
    PIN="$(printf '%s\n' "$MSGS" | sed -n 's/^Release-As:[[:space:]]*\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)[[:space:]]*$/\1/p' | head -n 1)"
    if [ -n "$PIN" ]; then BUMP="$PIN"
    elif printf '%s\n' "$MSGS" | grep -qiE '\[major\]|BREAKING CHANGE'; then BUMP=major
    elif printf '%s\n' "$MSGS" | grep -qiE '\[minor\]|^feat(\(.*\))?!?:'; then BUMP=minor
    else BUMP=patch
    fi
  else
    # The last version in CHANGELOG.md was never tagged here (for example history from before this repository):
    # everything since then is new, so start the next minor version.
    RANGE=""
    BUMP=minor
  fi
  say "Auto: a $BUMP release"
fi

IFS=. read -r MA MI PA <<< "$LAST"
case "$BUMP" in
  patch) NEXT="$MA.$MI.$((PA + 1))" ;;
  minor) NEXT="$MA.$((MI + 1)).0" ;;
  major) NEXT="$((MA + 1)).0.0" ;;
  *) NEXT="$BUMP" ;;
esac

newer() {  # true when $1 > $2 (both X.Y.Z)
  [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1)" = "$1" ]
}
if git rev-parse -q --verify "refs/tags/v$NEXT" >/dev/null; then
  echo "error: v$NEXT is already released." >&2; exit 1
fi
if ! newer "$NEXT" "$LAST"; then
  echo "error: $NEXT is not newer than the last release ($LAST)." >&2; exit 1
fi

CURRENT="$(tr -d '[:space:]' < VERSION)"

if [ "$BETA" = 1 ]; then
  N="$(git tag -l "v$NEXT-beta.*" | sed "s/^v$NEXT-beta\.//" | grep -E '^[0-9]+$' | sort -n | tail -n 1 || true)"
  TAG="v$NEXT-beta.$(( ${N:-0} + 1 ))"
  say "Beta: $TAG"
  if [ "$CURRENT" != "$NEXT" ]; then
    KEEL_RELEASING=1 run ./scripts/bump-version.sh "$NEXT"
    run git add VERSION Sources/KeelCore/Core/BuildConfig.swift
    run git commit -m "Start $NEXT betas"
  fi
  run git tag -a "$TAG" -m "Keel $NEXT beta $(( ${N:-0} + 1 ))"
else
  TAG="v$NEXT"
  say "Release: $TAG"
  # Something must be written under [Unreleased], or there is nothing to release.
  if ! python3 - <<'PY'
import re, sys
text = open("CHANGELOG.md", encoding="utf-8").read()
m = re.search(r"^## \[Unreleased\]\s*\n(.*?)(?=^## \[|\Z)", text, re.S | re.M)
sys.exit(0 if m and m.group(1).strip() else 1)
PY
  then
    if [ "$AUTO" = 1 ] && [ -n "$RANGE" ] && [ "$DRY" = 0 ]; then
      # No notes written by hand: use the commit subjects (not Keel's own release commits or merges).
      git log --no-merges --format=%s "$RANGE" \
        | grep -vE '^(Release [0-9]|Start [0-9].* betas)' | grep -viF '[skip release]' > .release-notes.tmp || true
      if [ ! -s .release-notes.tmp ]; then rm -f .release-notes.tmp; nothing "no commits to describe"; fi
      python3 - <<'PY'
import re
lines = [l.strip() for l in open(".release-notes.tmp", encoding="utf-8") if l.strip()]
bullets = "".join(f"- {l}\n" for l in reversed(lines))   # oldest first
path = "CHANGELOG.md"
text = open(path, encoding="utf-8").read()
text, n = re.subn(r"^## \[Unreleased\]\s*\n", "## [Unreleased]\n\n" + bullets + "\n", text, count=1, flags=re.M)
assert n == 1, "no [Unreleased] heading"
open(path, "w", encoding="utf-8").write(text)
PY
      rm -f .release-notes.tmp
      say "Notes taken from $(git log --no-merges --format=%s "$RANGE" | wc -l | tr -d ' ') commit subjects"
    else
      echo "error: CHANGELOG.md has nothing under ## [Unreleased]. Add what changed first." >&2
      exit 1
    fi
  fi
  KEEL_RELEASING=1 run ./scripts/bump-version.sh "$NEXT"
  if [ "$DRY" = 0 ]; then
    NEXT="$NEXT" python3 - <<'PY'
import datetime, os, re
version = os.environ["NEXT"]
today = datetime.date.today().isoformat()
path = "CHANGELOG.md"
text = open(path, encoding="utf-8").read()
text, count = re.subn(r"^## \[Unreleased\]\s*\n", f"## [Unreleased]\n\n## [{version}] - {today}\n\n", text, count=1, flags=re.M)
assert count == 1, "no [Unreleased] heading"
open(path, "w", encoding="utf-8").write(text)
PY
  else
    echo "    (dry run) CHANGELOG: [Unreleased] -> [$NEXT] - $(date +%F)"
  fi
  run git add VERSION CHANGELOG.md Sources/KeelCore/Core/BuildConfig.swift
  run git commit -m "Release $NEXT"
  run git tag -a "$TAG" -m "Keel $NEXT"
fi

if [ "$PUSH" = 1 ]; then
  BRANCH="$(git rev-parse --abbrev-ref HEAD)"
  run git push origin "HEAD:$BRANCH"
  run git push origin "$TAG"
  say "Pushed $TAG. The Release workflow builds and publishes it."
else
  say "Done locally. Publish with:  git push origin HEAD && git push origin $TAG"
fi

# For the GitHub workflow: hand the tag to the next job.
if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "tag=$TAG" >> "$GITHUB_OUTPUT"; fi
