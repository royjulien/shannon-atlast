#!/usr/bin/env bash
# Launches a separate, throwaway TEST instance so automated checks never touch the real
# app or a dev instance: its own bundle id (so its own settings and website data), its own
# layout folder and Atlast folder, and debug channel "test".
#   scripts/test-run.sh            # rebuild + fresh test instance
#   scripts/test-run.sh --keep     # relaunch, keeping the test layout (restart/restore tests)
#   SHANNON_DEBUG_ID=test scripts/debug.sh snapshot /tmp/x.png
set -euo pipefail
cd "$(dirname "$0")/.."
APP="$PWD/.build/Shannon-test.app"
SUPPORT="$PWD/.build/test-support"
ATLAST="$PWD/.build/test-atlast"
pkill -f "^$APP/Contents/MacOS/Shannon" 2>/dev/null || true
# Build straight into the test bundle: never rebuild Shannon.app, which a dev
# instance may be running from.
[[ "${1:-}" == "--keep" ]] || rm -rf "$SUPPORT"
mkdir -p "$SUPPORT" "$ATLAST"
SHANNON_APP="$APP" SHANNON_BUNDLE_ID=com.julienroy.shannon.test scripts/bundle.sh >/dev/null
open -n --env SHANNON_SUPPORT_DIR="$SUPPORT" --env SHANNON_DEBUG=1 --env SHANNON_DEBUG_ID=test \
    --env SHANNON_LOG_OUTPUT="${SHANNON_LOG_OUTPUT:-0}" \
    --env ATLAST_TEST=1 --env ATLAST_SUPPORT_DIR="$ATLAST" --env ATLAST_DEFAULTS=app.atlast.browser.shannon-test "$APP"
echo "launched test instance (support dir: $SUPPORT, Atlast: $ATLAST)"
