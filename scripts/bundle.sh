#!/usr/bin/env bash
#
# Build and wrap the SwiftPM executable into "Shannon.app".
#
# Usage:
#   scripts/bundle.sh             # debug build  -> ./Shannon.app
#   scripts/bundle.sh --release   # release build
#   scripts/bundle.sh --open      # also launch it
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG=debug
OPEN=0
for a in "$@"; do
    case "$a" in
        --release) CONFIG=release ;;
        --open) OPEN=1 ;;
    esac
done

if [[ -n "${SHANNON_BINARY:-}" ]]; then
    BIN="$SHANNON_BINARY"   # prebuilt (release.sh passes a universal binary)
else
    # The native build system: the default one needs Xcode's Metal Toolchain for SwiftTerm's shaders.
    swift build -c "$CONFIG" --build-system native
    BIN="$(swift build -c "$CONFIG" --build-system native --show-bin-path)/Shannon"
fi
VERSION="$(cat VERSION)"
BUILD="${SHANNON_BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"   # monotonic build number (CFBundleVersion)
NAME="${SHANNON_NAME:-Shannon}"      # dev-run.sh: "Shannon Dev", with its own icon
ICON="${SHANNON_ICON:-Resources/AppIcon.icns}"
APP="${SHANNON_APP:-Shannon.app}"   # test-run.sh builds elsewhere so it never rewrites a running dev bundle

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Shannon"
# Atlast's connector for Claude apps (atlast-mcp), next to the app's binary.
SHIM="${ATLAST_SHIM_BINARY:-$(dirname "$BIN")/atlast-mcp}"
[[ -f "$SHIM" ]] && cp "$SHIM" "$APP/Contents/MacOS/atlast-mcp"
[[ -f "$ICON" ]] && cp "$ICON" "$APP/Contents/Resources/AppIcon.icns"
# Licences of the open-source parts, shipped with the app.
cp Resources/THIRD_PARTY_NOTICES.txt "$APP/Contents/Resources/"
cp Resources/open-in-atlast "$APP/Contents/Resources/"   # pages opened from the shells
cp Resources/Done.wav Resources/Sounds/*.wav "$APP/Contents/Resources/"   # when a chat is done (BellSound)
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"    # Jost, for titles (Look.title)
[[ -n "${SHANNON_STAND_IN:-}" ]] && cp "$SHANNON_STAND_IN" "$APP/Contents/Resources/ai"   # onboarding.sh
# Sparkle, the updater (Updater.swift), from next to the binary: SwiftPM puts the framework there.
SPARKLE="${SPARKLE_FRAMEWORK:-$(dirname "$BIN")/Sparkle.framework}"
mkdir -p "$APP/Contents/Frameworks"
ditto "$SPARKLE" "$APP/Contents/Frameworks/Sparkle.framework"
rm -rf "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices" "$APP/Contents/Frameworks/Sparkle.framework/XPCServices"   # for sandboxed apps only
install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/Shannon" 2>/dev/null || true
# The update feed and its signing key: only in builds for everyone (release.sh), so others never update themselves.
FEED_KEYS=""
if [[ -n "${SHANNON_FEED_URL:-}" && -n "${SHANNON_ED_KEY:-}" ]]; then
    FEED_KEYS="<key>SUFeedURL</key><string>${SHANNON_FEED_URL}</string>
    <key>SUPublicEDKey</key><string>${SHANNON_ED_KEY}</string>
    <key>SUEnableAutomaticChecks</key><true/>
    <key>SUAutomaticallyUpdate</key><true/>"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Shannon</string>
    <key>CFBundleIdentifier</key><string>${SHANNON_BUNDLE_ID:-com.julienroy.shannon}</string>
    <key>CFBundleName</key><string>${NAME}</string>
    <key>CFBundleDisplayName</key><string>${NAME}</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${BUILD}</string>
    <key>NSHumanReadableCopyright</key><string>© 2026 Julien Roy. MIT License.</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>ATSApplicationFontsPath</key><string>Fonts</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    ${FEED_KEYS}
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSAppleEventsUsageDescription</key><string>Shannon reads your open Terminal.app tabs so it can import them.</string>
    <key>NSCameraUsageDescription</key><string>Websites you open in Shannon can ask to use your camera.</string>
    <key>NSMicrophoneUsageDescription</key><string>Websites you open in Shannon can ask to use your microphone.</string>
    <key>NSSpeechRecognitionUsageDescription</key><string>Websites you open in Shannon can ask to turn what you say into text.</string>
    <key>NSLocationUsageDescription</key><string>Websites you open in Shannon can ask where you are, for maps and store finders. Each site asks you first.</string>
    <key>NSLocationWhenInUseUsageDescription</key><string>Websites you open in Shannon can ask where you are, for maps and store finders. Each site asks you first.</string>
    <key>NSLocalNetworkUsageDescription</key><string>Shannon opens pages and servers on your network, like a site you're building on another computer, and your iPhone reaches your chats over it.</string>
    <key>NSBonjourServices</key><array><string>_shannon-phone._tcp</string></array>
    <key>NSAppTransportSecurity</key>
    <dict><key>NSAllowsArbitraryLoadsInWebContent</key><true/></dict>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key><string>Web site URL</string>
            <key>CFBundleURLSchemes</key><array><string>http</string><string>https</string></array>
            <key>LSHandlerRank</key><string>Alternate</string>
        </dict>
    </array>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key><string>Web page</string>
            <key>CFBundleTypeRole</key><string>Viewer</string>
            <key>LSHandlerRank</key><string>Alternate</string>
            <key>LSItemContentTypes</key><array><string>public.html</string><string>public.xhtml</string></array>
        </dict>
    </array>
    <key>NSSupportsAutomaticTermination</key><false/>
    <key>NSSupportsSuddenTermination</key><false/>
    <key>UTExportedTypeDeclarations</key>
    <array>
        <dict>
            <key>UTTypeIdentifier</key><string>com.julienroy.shannon.tab</string>
            <key>UTTypeDescription</key><string>Shannon Tab</string>
            <key>UTTypeConformsTo</key><array><string>public.data</string></array>
        </dict>
        <dict>
            <key>UTTypeIdentifier</key><string>com.julienroy.shannon.group</string>
            <key>UTTypeDescription</key><string>Shannon Tab Group</string>
            <key>UTTypeConformsTo</key><array><string>public.data</string></array>
        </dict>
        <dict>
            <key>UTTypeIdentifier</key><string>com.julienroy.shannon.project</string>
            <key>UTTypeDescription</key><string>Shannon Project</string>
            <key>UTTypeConformsTo</key><array><string>public.data</string></array>
        </dict>
    </array>
</dict>
</plist>
PLIST

# A stable signing identity keeps macOS privacy grants (Automation, notifications)
# across rebuilds; an ad-hoc signature changes every build and re-prompts.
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
    # Distribution: hardened runtime + secure timestamp + entitlements (required for notarization).
    SIGN_FLAGS+=(--options runtime --timestamp --entitlements "${ENTITLEMENTS:-Shannon.entitlements}")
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
if [[ -n "$IDENTITY" ]] && codesign "${SIGN_FLAGS[@]}" "$APP"; then
    echo "==> signed with: $IDENTITY"
else
    codesign --force --sign - "$APP" >/dev/null 2>&1
    echo "==> signed ad-hoc"
fi
echo "==> $APP ($CONFIG, v$VERSION)"
[[ $OPEN == 1 ]] && open "$APP"
exit 0
