#!/usr/bin/env bash
# Rebuilds and (re)launches the dev instance: its own bundle id, layout folder and Atlast
# folder, debug channel "dev". Only the dev instance is restarted; a test instance or the
# real app is left alone.
set -euo pipefail
cd "$(dirname "$0")/.."
SUPPORT="${SHANNON_SUPPORT_DIR:-$PWD/.build/dev-support}"
ATLAST="${ATLAST_SUPPORT_DIR:-$PWD/.build/dev-atlast}"
mkdir -p "$SUPPORT" "$ATLAST"
APP="$PWD/.build/Shannon Dev.app"   # its own name and icon, to tell it from the real app
# Quit properly first, so the browser keeps its sign-ins; forced if it doesn't go.
running() { pgrep -f "^$APP/Contents/MacOS/Shannon" >/dev/null; }
if running; then
    SHANNON_DEBUG_ID=dev scripts/debug.sh quitNow || true
    for _ in $(seq 1 30); do running || break; sleep 0.2; done
    pkill -f "^$APP/Contents/MacOS/Shannon" 2>/dev/null || true
fi
SHANNON_APP="$APP" SHANNON_NAME="Shannon Dev" SHANNON_ICON=Resources/AppIcon-dev.icns \
    SHANNON_BUNDLE_ID=com.julienroy.shannon.dev scripts/bundle.sh >/dev/null
# SHANNON_BACKGROUND=1 (dev-watch.sh): opens behind the app you are in.
open -n ${SHANNON_BACKGROUND:+-g --env SHANNON_BACKGROUND=1} --env SHANNON_SUPPORT_DIR="$SUPPORT" --env SHANNON_DEBUG=1 --env SHANNON_DEBUG_ID=dev \
    ${SHANNON_CLAUDE:+--env SHANNON_CLAUDE="$SHANNON_CLAUDE"} ${SHANNON_AI_HOME:+--env SHANNON_AI_HOME="$SHANNON_AI_HOME"} ${CLAUDE_CONFIG_DIR:+--env CLAUDE_CONFIG_DIR="$CLAUDE_CONFIG_DIR"} ${SHANNON_TAB_REST:+--env SHANNON_TAB_REST="$SHANNON_TAB_REST"} ${SHANNON_PAGES_SLEEP:+--env SHANNON_PAGES_SLEEP=1} ${SHANNON_AI_INSTALL:+--env SHANNON_AI_INSTALL="$SHANNON_AI_INSTALL"} ${SHANNON_AI_NO_NPM:+--env SHANNON_AI_NO_NPM=1} ${SHANNON_PHONE_PORT:+--env SHANNON_PHONE_PORT="$SHANNON_PHONE_PORT"} --env ATLAST_TEST=1 --env ATLAST_SUPPORT_DIR="$ATLAST" --env ATLAST_DEFAULTS=app.atlast.browser.shannon-dev "$APP"
echo "launched dev instance (support dir: $SUPPORT, Atlast: $ATLAST)"
