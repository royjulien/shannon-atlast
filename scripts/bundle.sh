#!/usr/bin/env bash
# Makes Shannon.app, signed for this Mac, out of what SwiftPM builds.
#
#   scripts/bundle.sh [--release] [--open]      a debug build unless you say --release; --open starts it
#
# The other scripts say what's different in theirs: SHANNON_APP (where it goes), SHANNON_BUNDLE_ID, SHANNON_NAME,
# SHANNON_ICON, SHANNON_BINARY (already built), SHANNON_BUILD_NUMBER, SHANNON_SIGN_IDENTITY, SHANNON_HARDENED.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

[[ " $* " == *" --release "* ]] && CONFIG=release || CONFIG=debug
[[ " $* " == *" --open "* ]] && OPEN=1 || OPEN=0
APP="${SHANNON_APP:-Shannon.app}" NAME="${SHANNON_NAME:-Shannon}" ICON="${SHANNON_ICON:-Resources/AppIcon.icns}"
read -r VERSION < VERSION
BUILD="${SHANNON_BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"   # the time it's made: Sparkle takes the higher one for the newer

BIN="${SHANNON_BINARY:-}"
if [[ -z "$BIN" ]]; then
    # The native build system: the default one needs Xcode's Metal Toolchain for SwiftTerm's shaders.
    BUILDING=(swift build --build-system native -c "$CONFIG")
    "${BUILDING[@]}"
    BIN="$("${BUILDING[@]}" --show-bin-path)/Shannon"
fi

rm -rf "$APP"
mkdir -p "$APP"/Contents/{MacOS,Resources,Frameworks}
cp "$BIN" "$APP/Contents/MacOS/Shannon"
# Atlast's connector for Claude apps (atlast-mcp), next to the app's binary.
SHIM="${ATLAST_SHIM_BINARY:-$(dirname "$BIN")/atlast-mcp}"
[[ -f "$SHIM" ]] && cp "$SHIM" "$APP/Contents/MacOS/atlast-mcp"
cp "$ICON" "$APP/Contents/Resources/AppIcon.icns"
# Licences of the open-source parts, shipped with the app.
cp Resources/THIRD_PARTY_NOTICES.txt "$APP/Contents/Resources/"
cp Resources/open-in-atlast "$APP/Contents/Resources/"   # pages opened from the shells
cp Resources/Done.wav Resources/Sounds/*.wav "$APP/Contents/Resources/"   # when a chat is done (BellSound)
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"    # Jost, for titles (Look.title)
[[ -n "${SHANNON_STAND_IN:-}" ]] && cp "$SHANNON_STAND_IN" "$APP/Contents/Resources/ai"   # onboarding.sh
# Sparkle, the updater (Updater.swift), from next to the binary: SwiftPM puts the framework there.
SPARKLE="${SPARKLE_FRAMEWORK:-$(dirname "$BIN")/Sparkle.framework}"
ditto "$SPARKLE" "$APP/Contents/Frameworks/Sparkle.framework"
rm -rf "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices" "$APP/Contents/Frameworks/Sparkle.framework/XPCServices"   # for sandboxed apps only
install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/Shannon" 2>/dev/null || true
# What tells one copy from another; the rest is in Resources/Info.plist, the same for all.
INFO="$APP/Contents/Info.plist"
cp Resources/Info.plist "$INFO"
info() { plutil -insert "$1" "${3:--string}" "$2" "$INFO"; }
info CFBundleIdentifier "${SHANNON_BUNDLE_ID:-com.julienroy.shannon}"
info CFBundleName "$NAME"
info CFBundleDisplayName "$NAME"
info CFBundleShortVersionString "$VERSION"
info CFBundleVersion "$BUILD"
# Where it updates from, and the key its updates are signed with: only in builds for everyone (release.sh), so others
# never update themselves.
if [[ -n "${SHANNON_FEED_URL:-}" && -n "${SHANNON_ED_KEY:-}" ]]; then
    info SUFeedURL "$SHANNON_FEED_URL"
    info SUPublicEDKey "$SHANNON_ED_KEY"
    info SUEnableAutomaticChecks YES -bool
    info SUAutomaticallyUpdate YES -bool
fi

# Signed as the same developer each time, a new build keeps what macOS let the last one do. Signed as nobody (ad-hoc),
# each is another app to it, and it asks again.
IDENTITY="${SHANNON_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')}"
ENTITLEMENTS=""
# Passkeys in Atlast need Apple's permission for web browsers, and the chats on your iPhone need iCloud and its
# notifications. Both come in a provisioning profile: signing/<bundle id>.provisionprofile, else
# signing/Shannon.provisionprofile (or SHANNON_PROFILE). What it grants this app goes into the app's signature, the
# profile into the app, and the app is signed with the profile's certificate.
PROFILE="${SHANNON_PROFILE:-signing/${SHANNON_BUNDLE_ID:-com.julienroy.shannon}.provisionprofile}"
[[ -f "$PROFILE" || -n "${SHANNON_PROFILE:-}" ]] || PROFILE="signing/Shannon.provisionprofile"
if [[ -f "$PROFILE" ]]; then
    PROFILE_PLIST="$(mktemp -t shannon-profile).plist"
    security cms -D -i "$PROFILE" > "$PROFILE_PLIST" 2>/dev/null
    PB=/usr/libexec/PlistBuddy
    BUNDLE_ID="$($PB -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")"
    TEAM="$($PB -c 'Print :TeamIdentifier:0' "$PROFILE_PLIST" 2>/dev/null)"
    APP_ID="$($PB -c 'Print :Entitlements:com.apple.application-identifier' "$PROFILE_PLIST" 2>/dev/null)"
    GRANTS=""
    granted() { $PB -c "Print :Entitlements:$1" "$PROFILE_PLIST" 2>/dev/null; }
    [[ "$(granted com.apple.developer.web-browser.public-key-credential)" == true ]] && GRANTS="passkeys"
    CLOUD="iCloud.com.julienroy.shannon"   # CloudRoad.container
    granted com.apple.developer.icloud-container-identifiers | grep -q "$CLOUD" && GRANTS="$GRANTS iCloud"
    if [[ -n "$GRANTS" && "$APP_ID" == "$TEAM.$BUNDLE_ID" ]]; then
        cp "$PROFILE" "$APP/Contents/embedded.provisionprofile"
        ENTITLEMENTS="$(mktemp -t shannon-entitlements).plist"
        cp Shannon.entitlements "$ENTITLEMENTS"
        $PB -c "Add :com.apple.application-identifier string $APP_ID" \
            -c "Add :com.apple.developer.team-identifier string $TEAM" "$ENTITLEMENTS" >/dev/null
        [[ "$GRANTS" == *passkeys* ]] && $PB -c "Add :com.apple.developer.web-browser.public-key-credential bool true" "$ENTITLEMENTS" >/dev/null
        if [[ "$GRANTS" == *iCloud* ]]; then
            PUSH="$(granted com.apple.developer.aps-environment)"
            # Apple's test side of iCloud and of its notifications go together, and so do the real ones. A copy signed for
            # this Mac alone uses the real iCloud with SHANNON_ICLOUD=Production, as the iPhone app from the store does.
            [[ "$PUSH" == production ]] && SIDE=Production || SIDE="${SHANNON_ICLOUD:-Development}"
            $PB -c "Add :com.apple.developer.icloud-services array" -c "Add :com.apple.developer.icloud-services:0 string CloudKit" \
                -c "Add :com.apple.developer.icloud-container-identifiers array" -c "Add :com.apple.developer.icloud-container-identifiers:0 string $CLOUD" \
                -c "Add :com.apple.developer.icloud-container-environment string $SIDE" "$ENTITLEMENTS" >/dev/null
            [[ -n "$PUSH" ]] && $PB -c "Add :com.apple.developer.aps-environment string $PUSH" "$ENTITLEMENTS" >/dev/null
        fi
        # A Developer ID profile (for everyone) is signed with Developer ID; a development one with Apple Development.
        if [[ "$($PB -c 'Print :ProvisionsAllDevices' "$PROFILE_PLIST" 2>/dev/null)" == true ]]; then
            KIND="Developer ID Application"
        else
            KIND="Apple Development"
        fi
        [[ -z "${SHANNON_SIGN_IDENTITY:-}" ]] && IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' -v k="$KIND" 'index($0, k) {print $2; exit}')"
        echo "==> signed for$( [[ $GRANTS == passkeys* ]] && echo ' ')$GRANTS: $PROFILE ($KIND)"
    else
        echo "==> $PROFILE isn't for $BUNDLE_ID, or grants neither passkeys nor iCloud: signed without them"
    fi
fi
SIGN_FLAGS=(--force --sign "$IDENTITY")
if [[ "${SHANNON_HARDENED:-0}" == 1 ]]; then
    # Apple only notarizes an app signed this way.
    SIGN_FLAGS+=(--entitlements "${ENTITLEMENTS:-Shannon.entitlements}" --timestamp --options runtime)
elif [[ -n "$ENTITLEMENTS" ]]; then
    SIGN_FLAGS+=(--entitlements "$ENTITLEMENTS")
fi
# The connector is signed first, as its own program (an app's signature covers only its main binary).
if [[ -f "$APP/Contents/MacOS/atlast-mcp" ]]; then
    SHIM_FLAGS=(--force --sign "${IDENTITY:--}")
    [[ "${SHANNON_HARDENED:-0}" == 1 ]] && SHIM_FLAGS+=(--options runtime --timestamp)
    codesign "${SHIM_FLAGS[@]}" "$APP/Contents/MacOS/atlast-mcp" >/dev/null 2>&1 || codesign --force --sign - "$APP/Contents/MacOS/atlast-mcp"
fi
# Sparkle's helpers, then the framework, each as its own program (inside out, as Sparkle documents).
SPK="$APP/Contents/Frameworks/Sparkle.framework"
FW_FLAGS=(--force --sign "${IDENTITY:--}")
[[ "${SHANNON_HARDENED:-0}" == 1 ]] && FW_FLAGS+=(--options runtime --timestamp)
for part in "$SPK/Versions/B/Autoupdate" "$SPK/Versions/B/Updater.app" "$SPK"; do
    codesign "${FW_FLAGS[@]}" "$part" >/dev/null 2>&1 || codesign --force --sign - "$part" >/dev/null 2>&1
done
WHO="$IDENTITY"
if [[ -z "$IDENTITY" ]] || ! codesign "${SIGN_FLAGS[@]}" "$APP"; then
    codesign --force --sign - "$APP" >/dev/null 2>&1
    WHO="nobody (ad-hoc)"
fi
echo "==> $APP: $VERSION, $CONFIG, signed by $WHO"
if [[ $OPEN == 1 ]]; then open "$APP"; fi
