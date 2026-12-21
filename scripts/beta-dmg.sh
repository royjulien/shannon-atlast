#!/usr/bin/env bash
#
# Builds a universal beta DMG, not notarized (signed with an Apple Development
# certificate when there is one, else ad-hoc), in dist/ to hand to testers, for when
# there is no Developer ID certificate to sign and notarize with (that's release.sh).
# macOS warns on first open; the DMG carries a note on how to open it anyway.
#
#   scripts/beta-dmg.sh           Shannon-<version>-beta-<commit>.dmg
#   scripts/beta-dmg.sh --final   Shannon-<version>.dmg, a release that just isn't notarized
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "${1:-}" == "--final" ]]; then
    VERSION="$(cat VERSION)"
    LABEL=""
else
    VERSION="$(cat VERSION)-beta-$(git rev-parse --short HEAD)"
    LABEL=" (beta)"
fi
DIST="dist"
APP="$DIST/Shannon.app"
DMG="$DIST/Shannon-$VERSION.dmg"
# The native build system: the default one needs Xcode's Metal Toolchain for SwiftTerm's shaders.
BUILD=(swift build -c release --build-system native)

echo "==> tests"
swift test --build-system native 2>&1 | grep -E "Test run with|error" | tail -2

echo "==> universal release build"
"${BUILD[@]}" --triple arm64-apple-macosx26.0 --scratch-path .build/rel-arm64 >/dev/null
"${BUILD[@]}" --triple x86_64-apple-macosx26.0 --scratch-path .build/rel-x86_64 >/dev/null
lipo -create .build/rel-arm64/release/Shannon .build/rel-x86_64/release/Shannon -output .build/Shannon-universal
lipo -info .build/Shannon-universal

echo "==> bundle"
mkdir -p "$DIST"
SHANNON_APP="$APP" SHANNON_BINARY=.build/Shannon-universal scripts/bundle.sh --release

echo "==> DMG"
STAGE="$(mktemp -d)"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/How to open Shannon.txt" <<TXT
Shannon${LABEL} - needs macOS 26 (Tahoe) or later.

1. Drag "Shannon" onto "Applications".
2. Open it from Applications. macOS will say it can't check it for malicious
   software, because it isn't notarized by Apple. Click "Done".
3. Open System Settings > Privacy & Security, scroll down, and click
   "Open Anyway" next to "Shannon was blocked". Confirm with your password.
   (Only needed once.)

Or, in Terminal:
   xattr -dr com.apple.quarantine "/Applications/Shannon.app"

On first launch, allow access to your Documents folder (so the shells can use
it) and notifications (so you hear when Claude Code needs you).
TXT
rm -f "$DMG"
hdiutil create -volname "Shannon $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"
(cd "$DIST" && shasum -a 256 "$(basename "$DMG")") | tee "$DMG.sha256"
echo "==> $DMG"
