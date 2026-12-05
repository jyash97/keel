#!/bin/sh
# Vercel runs this before each build ("ignoreCommand" in vercel.json). Exit 1 = build, exit 0 = skip.
# The site describes the released app, so a push to main updates it only when:
#   - it is a release (the "Release X.Y.Z" commit that Prepare release makes), or
#   - it changes nothing but the website (a typo or design fix ships at once), or
#   - its message says [deploy site].
# Every other push to main (app work that is not released yet) leaves the live site alone.
# Pull requests and other branches always build, so their preview links show the change.
[ "${VERCEL_GIT_COMMIT_REF:-main}" = "main" ] || exit 1

subject="$(git log -1 --format=%s 2>/dev/null || true)"
message="$(git log -1 --format=%B 2>/dev/null || true)"
case "$subject" in "Release "[0-9]*) echo "Release commit: building."; exit 1 ;; esac
case "$message" in *"[deploy site]"*) echo "[deploy site]: building."; exit 1 ;; esac

# Files changed by this push (from the last deployed commit when Vercel knows it, else the last commit).
base="${VERCEL_GIT_PREVIOUS_SHA:-}"
if [ -z "$base" ] || ! git cat-file -e "$base^{commit}" 2>/dev/null; then base="HEAD^"; fi
changed="$(git diff --name-only "$base" HEAD 2>/dev/null || true)"
if [ -z "$changed" ]; then echo "Could not tell what changed: building."; exit 1; fi
if printf '%s\n' "$changed" | grep -qv '^website/'; then
  echo "Not released yet (the app changed): the live site stays as it is."
  exit 0
fi
echo "Website-only change: building."
exit 1
