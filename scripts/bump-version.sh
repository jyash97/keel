#!/bin/bash
# bump-version.sh - sets the app version everywhere it is written down.
# Usage: ./scripts/bump-version.sh 0.11.0
# Usually run for you by scripts/prepare-release.sh (docs/RELEASING.md).
set -euo pipefail
cd "$(dirname "$0")/.."

NEW="${1:-}"
if ! [[ "$NEW" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "usage: $0 X.Y.Z" >&2
  exit 2
fi

printf '%s\n' "$NEW" > VERSION
# The version a dev build (no Info.plist version) reports: Updates, Analytics, Library lockfiles, Settings.
perl -0pi -e "s/(fallbackVersion = \")[0-9.]+(\")/\${1}$NEW\${2}/" Sources/KeelCore/Core/BuildConfig.swift
grep -q "fallbackVersion = \"$NEW\"" Sources/KeelCore/Core/BuildConfig.swift \
  || { echo "error: could not set fallbackVersion in Sources/KeelCore/Core/BuildConfig.swift" >&2; exit 1; }

echo "Version set to $NEW (VERSION, BuildConfig.fallbackVersion)."
[ -n "${KEEL_RELEASING:-}" ] || grep -q "^## \[$NEW\]" CHANGELOG.md \
  || echo "Reminder: add a '## [$NEW]' section to CHANGELOG.md (or use scripts/prepare-release.sh)."
