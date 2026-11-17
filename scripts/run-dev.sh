#!/bin/bash
# run-dev.sh - builds the app bundle and opens it. Quits a running copy first.
set -euo pipefail
cd "$(dirname "$0")/.."

pkill -x Keel 2>/dev/null || true
pkill -x Tend 2>/dev/null || true   # a copy from before v0.9.0
bash ./scripts/build-app.sh
open build/Keel.app
