#!/usr/bin/env bash
#
# Builds a notarized, stapled, universal Shannon DMG in dist/, and the update feed
# (dist/appcast.xml) that copies already out there read to update themselves.
#
#   scripts/release.sh             build, sign, notarize
#   scripts/release.sh --publish   then publish it as GitHub release v<VERSION>
#
# Prereqs (one-time): a "Developer ID Application" certificate in the keychain, a
# notarytool keychain profile (xcrun notarytool store-credentials <profile>), and the
# update signing key in signing/sparkle_ed25519.key (Sparkle's generate_keys -x; keep a
# copy somewhere safe: without it, no update can ever reach the copies already out there).
# Override with SHANNON_SIGN_IDENTITY / NOTARY_PROFILE / SPARKLE_KEY.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

fail() { echo "$1" >&2; exit 1; }
read -r VERSION < VERSION
IDENTITY="${SHANNON_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ {print $2; exit}')}"
PROFILE="${NOTARY_PROFILE:-shannon-notary}"
REPO="royjulien/shannon-atlast"
FEED_URL="https://github.com/$REPO/releases/latest/download/appcast.xml"
ED_PUBLIC="RlG69xXDGEgTTvQ05bfvrIqzaIsefKWxdy/lQ3ZzT20="   # its private half: signing/sparkle_ed25519.key
SPARKLE_KEY="${SPARKLE_KEY:-signing/sparkle_ed25519.key}"
SPARKLE_BIN=".build/artifacts/sparkle/Sparkle/bin"
PUBLISH=0; [[ "${1:-}" == --publish ]] && PUBLISH=1
DIST=dist   # apart from the Shannon.app of bundle.sh, which may be open
APP="$DIST/Shannon.app" DMG="$DIST/Shannon-$VERSION.dmg"

[[ -n "$IDENTITY" ]] || fail "No Developer ID Application certificate in the keychain"
grep -qE "^## ${VERSION//./\\.}( |$)" CHANGELOG.md || fail "CHANGELOG.md has no ## $VERSION entry"
# iCloud for the chats on your iPhone comes in a Developer ID profile (developer.apple.com, Profiles).
CLOUD_PROFILE="${SHANNON_PROFILE:-signing/Shannon.provisionprofile}"
[[ -f "$CLOUD_PROFILE" ]] || fail "No Developer ID profile at $CLOUD_PROFILE"
[[ -f "$SPARKLE_KEY" ]] || fail "No update signing key at $SPARKLE_KEY"

echo "==> tests"
# The native build system, as in bundle.sh: the default one needs Xcode's Metal Toolchain for SwiftTerm's shaders.
# Built once, then the two suites side by side.
swift build --build-system native --build-tests >/dev/null
swift test --build-system native --skip-build --filter AtlastKitTests > .build/test-atlast.log 2>&1 & A=$!
swift test --build-system native --skip-build --filter ShannonCoreTests > .build/test-core.log 2>&1 & C=$!
wait $A || { tail -20 .build/test-atlast.log; exit 1; }
wait $C || { tail -20 .build/test-core.log; exit 1; }
grep -h "Test run with" .build/test-atlast.log .build/test-core.log

echo "==> universal release build"
swift build -c release --build-system native --triple arm64-apple-macosx26.0 --scratch-path .build/rel-arm64 >/dev/null & A=$!
swift build -c release --build-system native --triple x86_64-apple-macosx26.0 --scratch-path .build/rel-x86_64 >/dev/null & X=$!
wait $A; wait $X
lipo -create .build/rel-arm64/release/Shannon .build/rel-x86_64/release/Shannon -output .build/Shannon-universal
lipo -info .build/Shannon-universal
lipo -create .build/rel-arm64/release/atlast-mcp .build/rel-x86_64/release/atlast-mcp -output .build/atlast-mcp-universal

echo "==> bundle + sign ($IDENTITY)"
mkdir -p "$DIST"
ATLAST_SHIM_BINARY=.build/atlast-mcp-universal SHANNON_APP="$APP" SHANNON_BINARY=.build/Shannon-universal SHANNON_SIGN_IDENTITY="$IDENTITY" SHANNON_HARDENED=1 SHANNON_PROFILE="$CLOUD_PROFILE" \
    SPARKLE_FRAMEWORK=.build/rel-arm64/release/Sparkle.framework SHANNON_FEED_URL="$FEED_URL" SHANNON_ED_KEY="$ED_PUBLIC" \
    scripts/bundle.sh --release
codesign --verify --strict --deep --verbose=1 "$APP"
codesign -d --entitlements - --xml "$APP" 2>/dev/null | grep -q "iCloud.com.julienroy.shannon" || fail "Signed without iCloud"

# Apple looks at what it's sent, and its answer is fastened to what's given to people: the app, then the disk image, so
# that each opens without a warning even on a Mac that's offline.
notarized() {   # <what is sent> <what the answer goes on>
    xcrun notarytool submit --wait --keychain-profile "$PROFILE" "$1"
    xcrun stapler staple "$2"
}
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "==> notarized app"
ditto -c -k --keepParent "$APP" "$WORK/app.zip"   # it takes no bare .app
notarized "$WORK/app.zip" "$APP"
spctl --assess --verbose=2 --type execute "$APP"

echo "==> notarized disk image"
mkdir "$WORK/disk"
ditto "$APP" "$WORK/disk/Shannon.app"
ln -s /Applications "$WORK/disk/Applications"
hdiutil create "$DMG" -ov -format UDZO -volname "Shannon $VERSION" -srcfolder "$WORK/disk" >/dev/null
codesign --sign "$IDENTITY" --timestamp --force "$DMG"
notarized "$DMG" "$DMG"
spctl --assess --verbose=2 --type open --context context:primary-signature "$DMG"
# With the file's name alone: `shasum -c` is run where it was downloaded.
(cd "$DIST"; shasum -a 256 "${DMG##*/}" | tee "${DMG##*/}.sha256")

echo "==> update feed"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")"
SIG="$("$SPARKLE_BIN/sign_update" --ed-key-file "$SPARKLE_KEY" "$DMG")"   # sparkle:edSignature="…" length="…"
# This version's CHANGELOG section, as the notes the update window shows.
NOTES="$(awk -v v="## $VERSION" '$0 == v || index($0, v " ") == 1 {on=1; next} on && /^## / {exit} on' CHANGELOG.md \
    | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' \
    | awk '/^- / {sub(/^- /, ""); print "<li>" $0 "</li>"; next} NF {print "<p>" $0 "</p>"}')"
cat > "$DIST/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Shannon</title>
    <item>
      <title>Shannon $VERSION</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
      <description><![CDATA[<ul>$NOTES</ul>]]></description>
      <enclosure url="https://github.com/$REPO/releases/download/v$VERSION/$(basename "$DMG")" type="application/octet-stream" $SIG/>
    </item>
  </channel>
</rss>
XML
xmllint --noout "$DIST/appcast.xml"
echo "==> $DMG ready"

if [[ $PUBLISH == 1 ]]; then
    echo "==> GitHub release v$VERSION"
    awk -v v="## $VERSION" '$0 == v || index($0, v " ") == 1 {on=1; next} on && /^## / {exit} on' CHANGELOG.md > "$DIST/notes.md"
    # The same file under a name that never changes: the Download buttons ask for the latest release's Shannon.dmg.
    cp "$DMG" "$DIST/Shannon.dmg"
    gh release create "v$VERSION" "$DMG" "$DMG.sha256" "$DIST/Shannon.dmg" "$DIST/appcast.xml" -R "$REPO" --title "Shannon $VERSION" --notes-file "$DIST/notes.md"
    rm -f "$DIST/notes.md"
fi
