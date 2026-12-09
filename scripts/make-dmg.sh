#!/bin/bash
# make-dmg.sh - packages build/Keel.app into dist/Keel-<version>.dmg, the file people download.
# The disk image holds Keel.app and a link to /Applications, so installing is one drag.
#
# Usage: ./scripts/make-dmg.sh [--skip-build] [--universal]
#   --skip-build      package the existing build/Keel.app instead of building it first
#   --universal       passed to build-app.sh (Apple silicon + Intel; needs full Xcode)
#
# Environment (all optional):
#   SIGN_IDENTITY     Developer ID identity: signs the app (via build-app.sh) and the disk image.
#   NOTARY_PROFILE    a notarytool keychain profile (xcrun notarytool store-credentials <name> ...).
#                     With SIGN_IDENTITY set, the image is notarized and the ticket stapled, so macOS
#                     opens Keel without the "cannot be verified" warning.
#
# Output: dist/Keel-<version>.dmg and dist/Keel-<version>.dmg.sha256
# Uses only tools that ship with macOS (hdiutil, ditto, codesign, shasum).
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"

BUILD=1
BUILD_ARGS=()
for arg in "$@"; do
  case "$arg" in
    --skip-build) BUILD=0 ;;
    --universal) BUILD_ARGS+=(--universal) ;;
    -h|--help) sed -n '2,16p' "$ROOT/scripts/make-dmg.sh"; exit 0 ;;
    *) echo "error: unknown option $arg" >&2; exit 2 ;;
  esac
done

if [ "$BUILD" = 1 ]; then
  bash "$ROOT/scripts/build-app.sh" ${BUILD_ARGS[@]+"${BUILD_ARGS[@]}"}
fi

APP="$ROOT/build/Keel.app"
if [ ! -d "$APP" ]; then
  echo "error: $APP not found. Run ./scripts/build-app.sh first, or drop --skip-build." >&2
  exit 1
fi

# The version inside the app, so the file name always matches what is packaged.
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
NAME="Keel-$VERSION"
DIST="$ROOT/dist"
DMG="$DIST/$NAME.dmg"
mkdir -p "$DIST"
rm -f "$DMG" "$DMG.sha256"

STAGE="$(mktemp -d "${TMPDIR:-/tmp}/keel-dmg.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT

echo "Staging $NAME..."
# ditto keeps the code signature, extended attributes and symlinks intact (cp -R can break them).
ditto "$APP" "$STAGE/Keel.app"
ln -s /Applications "$STAGE/Applications"

echo "Creating $DMG..."
# hdiutil now and then fails with "Resource busy" (Spotlight or XProtect looking at the new image), so it
# gets three tries.
for attempt in 1 2 3; do
  if hdiutil create \
      -volname "Keel $VERSION" \
      -srcfolder "$STAGE" \
      -fs HFS+ \
      -format UDZO \
      -imagekey zlib-level=9 \
      -ov \
      "$DMG" >/dev/null; then
    break
  fi
  if [ "$attempt" = 3 ]; then
    echo "error: hdiutil could not create the disk image." >&2
    exit 1
  fi
  echo "hdiutil failed, retrying in 5 seconds..." >&2
  sleep 5
done

if [ -n "${SIGN_IDENTITY:-}" ]; then
  echo "Signing the disk image..."
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
  if [ -n "${NOTARY_PROFILE:-}" ]; then
    # NOTARY_WAIT (default 20m) caps the wait. Apple usually answers in a few minutes, but a team's first submissions
    # can wait in its queue for an hour or more. Still in progress at the cap: the image ships signed but without the
    # ticket stapled. That is safe: when someone opens it, macOS asks Apple online, and once Apple finishes it opens
    # without a warning (until then macOS warns as for an unnotarized app). A rejection still fails the build.
    WAIT="${NOTARY_WAIT:-20m}"
    echo "Notarizing (usually a few minutes; waiting at most $WAIT)..."
    # Apple's answer is kept so a rejection prints why (Apple's log lists each file and the reason), instead of
    # only "stapler: Record not found" one step later.
    # Submit first (that gives the submission id), then wait for it: a wait that runs out still knows the id.
    SUBMITTED="$(xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --output-format json)" || true
    echo "$SUBMITTED"
    ID="$(printf '%s' "$SUBMITTED" | /usr/bin/plutil -extract id raw -o - - 2>/dev/null || true)"
    STATUS=""
    if [ -n "$ID" ]; then
      RESULT="$(xcrun notarytool wait "$ID" --keychain-profile "$NOTARY_PROFILE" --timeout "$WAIT" \
                  --output-format json)" || true
      echo "$RESULT"
      # Ask once more for the status itself: a wait that ran out may print nothing usable.
      INFO="$(xcrun notarytool info "$ID" --keychain-profile "$NOTARY_PROFILE" --output-format json)" || true
      STATUS="$(printf '%s' "$INFO" | /usr/bin/plutil -extract status raw -o - - 2>/dev/null || true)"
    fi
    if [ -n "$ID" ] && [ "$STATUS" = "In Progress" ]; then
      echo "::warning::Apple is still notarizing $NAME.dmg (submission $ID) after $WAIT. It ships without a stapled ticket; macOS checks with Apple online when it is opened. Check with: xcrun notarytool info $ID"
      STATUS="Pending"
    fi
    if [ "$STATUS" != "Accepted" ] && [ "$STATUS" != "Pending" ]; then
      echo "error: notarization was not accepted (status: ${STATUS:-unknown})." >&2
      if [ -n "$ID" ]; then
        xcrun notarytool log "$ID" --keychain-profile "$NOTARY_PROFILE" >&2 || true
      fi
      exit 1
    fi
    if [ "$STATUS" = "Accepted" ]; then
      xcrun stapler staple "$DMG"
      # The same check Gatekeeper makes when someone opens the downloaded image.
      spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
    fi
  fi
fi

hdiutil verify "$DMG" >/dev/null
(cd "$DIST" && shasum -a 256 "$NAME.dmg" > "$NAME.dmg.sha256")

echo ""
echo "Done: $DMG"
echo "SHA-256: $(cut -d' ' -f1 < "$DMG.sha256")"
