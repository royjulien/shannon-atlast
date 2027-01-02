#!/usr/bin/env bash
# Try the first steps, as on a Mac that never had Shannon: makes "Shannon Onboarding" in your Applications folder
# (~/Applications) and opens it. It starts over each time you open it, and its Try It menu starts over on other Macs:
# no AI yet, only ChatGPT, everything ready, or your own AIs. It never touches Shannon's own chats, settings, sign-ins
# or keys. See Sources/Shannon/App/FirstRunCopy.swift.
#   scripts/onboarding.sh            # make it and open it
#   scripts/onboarding.sh --make     # only make it
#   scripts/onboarding.sh --remove   # take it away, with all it kept
set -euo pipefail
cd "$(dirname "$0")/.."
NAME="Shannon Onboarding"
ID=com.julienroy.shannon.onboarding
APP="$HOME/Applications/$NAME.app"
# By its process, not its name alone: Shannon itself is never touched.
for pid in $(pgrep -f "^$APP/Contents/MacOS/Shannon" || true); do kill "$pid" 2>/dev/null || true; done
if [[ "${1:-}" == "--remove" ]]; then
    # Passwords brought over to try it, by profile (it does the same itself when it starts over).
    for profile in "$HOME/Library/Application Support/$NAME/browser/Profiles"/*/; do
        for kind in passwords cards; do security delete-generic-password -s "app.atlast.test.$kind" -a "$(basename "$profile")" >/dev/null 2>&1 || true; done
    done
    rm -rf "$APP" "$HOME/Library/Application Support/$NAME" "$HOME/Library/WebKit/$ID"
    defaults delete "$ID" 2>/dev/null || true
    echo "removed $NAME"; exit 0
fi
mkdir -p "$HOME/Applications"
# As fast as the real one, but with its Try It menu: a release build that keeps what's only for testing.
if [[ -z "${SHANNON_BINARY:-}" ]]; then
    build=(swift build -c release --build-system native --scratch-path .build/onboarding -Xswiftc -DDEBUG)
    "${build[@]}"
    export SHANNON_BINARY="$("${build[@]}" --show-bin-path)/Shannon"
fi
SHANNON_APP="$APP" SHANNON_NAME="$NAME" SHANNON_ICON=Resources/AppIcon-dev.icns SHANNON_BUNDLE_ID="$ID" \
    SHANNON_STAND_IN=scripts/onboarding/ai scripts/bundle.sh >/dev/null
echo "made $APP"
[[ "${1:-}" == "--make" ]] || open "$APP"
