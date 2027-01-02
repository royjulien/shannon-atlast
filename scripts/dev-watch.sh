#!/usr/bin/env bash
# Live editing: rebuilds and restarts the dev instance (see dev-run.sh) each time a source
# file is saved. It restarts in the background, so the window you type in keeps the keyboard,
# and its Claude sessions resume. A build that fails leaves the running one alone.
#   scripts/dev-watch.sh      # Ctrl-C to stop watching; the dev instance stays open
set -uo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
STAMP="$(mktemp .build/dev-watch.XXXXXX)"
trap 'rm -f "$STAMP"' EXIT
trap 'exit 0' INT TERM

changed() { find Sources Resources Package.swift VERSION -newer "$STAMP" ! -name .DS_Store 2>/dev/null; }

rebuild() {
    local out
    if out="$(swift build --build-system native 2>&1)" && out="$(SHANNON_BACKGROUND=1 scripts/dev-run.sh 2>&1)"; then
        echo "$(date +%H:%M:%S) dev instance updated"
    else
        echo "$(date +%H:%M:%S) BUILD FAILED, dev instance left as it was"
        grep -E 'error:' <<<"$out" | sort -u | head -20 || tail -20 <<<"$out"
    fi
}

echo "watching Sources/ (Ctrl-C to stop)"
rebuild
while sleep 1; do
    [[ -n "$(changed)" ]] || continue
    sleep 0.5        # let a save of several files finish
    touch "$STAMP"   # anything saved from here on triggers another build
    rebuild
done
