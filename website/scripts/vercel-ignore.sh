#!/bin/sh
# Vercel runs this before each build ("ignoreCommand" in vercel.json). Exit 1 = build, exit 0 = skip.
# The same rule as .github/workflows/website.yml: every push to main that changes the website deploys it
# at once. A push that changes only the app is skipped (nothing on the site changed), unless its message
# says [deploy site]. Pull requests and other branches always build, so their preview links show the change.
[ "${VERCEL_GIT_COMMIT_REF:-main}" = "main" ] || exit 1

message="$(git log -1 --format=%B 2>/dev/null || true)"
case "$message" in *"[deploy site]"*) echo "[deploy site]: building."; exit 1 ;; esac

# Files changed by this push (from the last deployed commit when Vercel knows it, else the last commit).
base="${VERCEL_GIT_PREVIOUS_SHA:-}"
if [ -z "$base" ] || ! git cat-file -e "$base^{commit}" 2>/dev/null; then base="HEAD^"; fi
changed="$(git diff --name-only "$base" HEAD 2>/dev/null || true)"
if [ -z "$changed" ]; then echo "Could not tell what changed: building."; exit 1; fi
if printf '%s\n' "$changed" | grep -q '^website/'; then
  echo "The website changed: building."
  exit 1
fi
echo "Only the app changed: the site stays as it is."
exit 0
