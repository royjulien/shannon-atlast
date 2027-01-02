#!/usr/bin/env bash
# Shannon Test: a copy for scripts to click through, which shares nothing with yours nor with Shannon Dev. It starts
# with no chats; with --keep it has those of last time, to see what comes back after a restart.
# It listens to `SHANNON_DEBUG_ID=test scripts/debug.sh <command>`.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
HERE="$PWD/.build"
APP="$HERE/Shannon-test.app" SUPPORT="$HERE/test-support" ATLAST="$HERE/test-atlast"
pkill -f "^$APP/Contents/MacOS/Shannon" 2>/dev/null || true
if [[ "${1:-}" != --keep ]]; then rm -rf "$SUPPORT"; fi
mkdir -p "$SUPPORT" "$ATLAST"
# A bundle of its own: the dev copy may be open from the other one.
SHANNON_APP="$APP" SHANNON_BUNDLE_ID=com.julienroy.shannon.test scripts/bundle.sh >/dev/null
open -n --env SHANNON_SUPPORT_DIR="$SUPPORT" --env SHANNON_DEBUG=1 --env SHANNON_DEBUG_ID=test \
    --env SHANNON_LOG_OUTPUT="${SHANNON_LOG_OUTPUT:-0}" \
    --env ATLAST_TEST=1 --env ATLAST_SUPPORT_DIR="$ATLAST" --env ATLAST_DEFAULTS=app.atlast.browser.shannon-test "$APP"
echo "Shannon Test is open. Its chats: $SUPPORT. Its browser: $ATLAST."
