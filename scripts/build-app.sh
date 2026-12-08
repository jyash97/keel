#!/bin/bash
# build-app.sh - builds the release binary and wraps it into build/Keel.app.
# A menu bar app needs to be a ".app" bundle for notifications, "Open at login" and a bundle id.
#
# Usage: ./scripts/build-app.sh [--universal]
#   --universal       build one binary for Apple silicon and Intel (needs full Xcode, not only the
#                     Command Line Tools). Release builds use this.
#
# Environment (all optional):
#   SIGN_IDENTITY     a "Developer ID Application: ..." identity in your keychain. Signs with the hardened
#                     runtime so the app can be notarized. Without it the app gets an ad-hoc signature,
#                     which is enough to run an app you built yourself.
#   BUILD_NUMBER      CFBundleVersion (default: the number of git commits, or 1 outside a git checkout).
#
# The version (CFBundleShortVersionString) comes from the VERSION file at the project root.
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"

UNIVERSAL=0
for arg in "$@"; do
  case "$arg" in
    --universal) UNIVERSAL=1 ;;
    -h|--help) sed -n '2,15p' "$ROOT/scripts/build-app.sh"; exit 0 ;;
    *) echo "error: unknown option $arg" >&2; exit 2 ;;
  esac
done

VERSION="$(tr -d '[:space:]' < "$ROOT/VERSION")"
if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "error: VERSION must look like 1.2.3, found '$VERSION'" >&2
  exit 1
fi
if [ -z "${BUILD_NUMBER:-}" ]; then
  BUILD_NUMBER="$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || echo 1)"
fi

echo "Building Keel $VERSION ($BUILD_NUMBER), release..."
if [ "$UNIVERSAL" = 1 ]; then
  # The two architectures build at the same time, each in its own folder, and lipo joins them. A release build
  # compiles each module as one unit, so one build leaves most of the machine's cores idle; two side by side
  # take about as long as one ("swift build --arch arm64 --arch x86_64" builds them one after the other).
  LOGS="$(mktemp -d "${TMPDIR:-/tmp}/keel-build.XXXXXX")"
  PIDS=()
  for arch in arm64 x86_64; do
    swift build -c release --arch "$arch" --build-path "$ROOT/.build-$arch" > "$LOGS/$arch.log" 2>&1 &
    PIDS+=($!)
  done
  FAILED=0
  i=0
  for arch in arm64 x86_64; do
    if ! wait "${PIDS[$i]}"; then
      FAILED=1
      echo "error: the $arch build failed:" >&2
      cat "$LOGS/$arch.log" >&2
    fi
    i=$((i + 1))
  done
  if [ "$FAILED" = 1 ]; then
    rm -rf "$LOGS"
    exit 1
  fi
  # Warnings still show in the log.
  grep -h "warning:" "$LOGS"/*.log | sort -u || true
  rm -rf "$LOGS"
  BIN_DIR="$ROOT/.build-universal"
  mkdir -p "$BIN_DIR"
  lipo -create \
    "$(swift build -c release --arch arm64 --build-path "$ROOT/.build-arm64" --show-bin-path)/Keel" \
    "$(swift build -c release --arch x86_64 --build-path "$ROOT/.build-x86_64" --show-bin-path)/Keel" \
    -output "$BIN_DIR/Keel"
  lipo -info "$BIN_DIR/Keel"
else
  swift build -c release
  BIN_DIR="$(swift build -c release --show-bin-path)"
fi

APP="$ROOT/build/Keel.app"
echo "Creating $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
if [ ! -x "$BIN_DIR/Keel" ]; then
  echo "error: no Keel binary found in $BIN_DIR" >&2
  exit 1
fi
cp "$BIN_DIR/Keel" "$APP/Contents/MacOS/Keel"

# Info.plist describes the app to macOS.
#   LSUIElement = true      -> menu bar app: no Dock icon
#   CFBundleURLTypes        -> the keel:// link scheme (any keel:// link just opens the panel);
#                              tend:// is kept so links sent out before v0.9.0 still open Keel
#   CFBundleIconFile        -> AppIcon (made below from Resources/AppIcon.iconset)
#   NSAppleEventsUsageDescription -> shown when macOS asks to let Keel control Terminal or iTerm2
#                                    (Jump and Open terminal).
#   Notifications need no key of their own: a .app with CFBundleIdentifier and a signature (ad hoc is enough for a
#   build you made yourself). Settings are kept per bundle id, so build/Keel.app and /Applications/Keel.app share
#   them. Time-sensitive delivery needs an entitlement with a provisioning profile: see Resources/Keel.entitlements.
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>app.keel.mac</string>
    <key>CFBundleName</key>
    <string>Keel</string>
    <key>CFBundleDisplayName</key>
    <string>Keel</string>
    <key>CFBundleExecutable</key>
    <string>Keel</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.developer-tools</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>app.keel.mac</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>keel</string>
                <string>tend</string>
            </array>
        </dict>
    </array>
    <key>NSAppleEventsUsageDescription</key>
    <string>Keel brings the terminal tab that runs your agent to the front, and opens Terminal with the right Claude profile when you ask.</string>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 Yash Joshi and Keel contributors. GNU GPL v3 or later.</string>
</dict>
</plist>
PLIST

# The app icon: Resources/AppIcon.iconset (PNGs at every size) -> AppIcon.icns. iconutil ships with
# macOS; without it the app still builds and runs, it just has the generic icon.
if command -v iconutil >/dev/null 2>&1; then
  iconutil -c icns "$ROOT/Resources/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
else
  echo "warning: iconutil not found; skipping the app icon." >&2
fi

# Public addresses from .env (see .env.example). Only these keys are copied into Info.plist; anything
# else in .env is ignored. Values from the environment win over .env (the release workflow uses that).
read_env() {
  local key="$1" value=""
  if [ -n "${!key:-}" ]; then
    value="${!key}"
  elif [ -f "$ROOT/.env" ]; then
    value="$(grep -E "^${key}=" "$ROOT/.env" | tail -n 1 | cut -d= -f2- || true)"
  fi
  value="${value%$'\r'}"; value="${value%\"}"; value="${value#\"}"
  printf '%s' "$value"
}
# Everything copied here ships inside the app, where anyone can read it. So a value that looks like a
# secret stops the build instead (it would be public forever), and the log never prints one in full.
looks_secret() {
  local value="$1"
  if [[ "$value" =~ ^[A-Za-z][A-Za-z0-9+.-]*://[^/]*@ ]]; then return 0; fi   # user:password@ in an address
  case "$value" in
    phx_*|sk-*|sk_*|ghp_*|gho_*|ghs_*|ghu_*|github_pat_*|xox?-*|AKIA*|*"PRIVATE KEY"*) return 0 ;;
  esac
  return 1
}
# What the log shows: addresses in full; the PostHog project key (public by design) only by its start.
shown_value() {
  local key="$1" value="$2"
  case "$key" in
    *_URL|*_HOST) printf '%s' "$value" ;;
    *) printf '%s... (%s characters)' "${value:0:8}" "${#value}" ;;
  esac
}
for key in KEEL_UPDATE_URL TEND_UPDATE_URL KEEL_REPO_URL KEEL_POSTHOG_KEY KEEL_POSTHOG_HOST; do
  value="$(read_env "$key")"
  [ -n "$value" ] || continue
  if looks_secret "$value"; then
    echo "error: $key looks like a secret. Only public values go into Info.plist; the app would ship it." >&2
    exit 1
  fi
  if [ "$key" = KEEL_POSTHOG_KEY ] && [[ "$value" != phc_* ]]; then
    echo "error: KEEL_POSTHOG_KEY must be a PostHog project key (phc_...), never a personal API key." >&2
    exit 1
  fi
  echo "Info.plist: $key=$(shown_value "$key" "$value")"
  plutil -insert "$key" -string "$value" "$APP/Contents/Info.plist"
done

if [ -n "${SIGN_IDENTITY:-}" ]; then
  echo "Signing with \"$SIGN_IDENTITY\" (hardened runtime)..."
  codesign --force --options runtime --timestamp \
    --entitlements "$ROOT/Resources/Keel.entitlements" \
    --sign "$SIGN_IDENTITY" "$APP"
else
  # "-" = ad hoc: no developer identity. macOS will ask users to confirm the first launch.
  echo "Signing (ad hoc)..."
  codesign --force --sign - "$APP"
fi
codesign --verify --strict "$APP"

echo ""
echo "Done: $APP"
echo "Open it with:  open \"$APP\""
