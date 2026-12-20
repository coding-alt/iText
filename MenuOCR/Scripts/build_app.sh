#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$(cd "$ROOT/.." && pwd)/dist"
APP="$DIST/iText.app"
ICONSET="$ROOT/.build/AppIcon.iconset"
ICNS="$ROOT/.build/AppIcon.icns"

cd "$ROOT"
IDENTITY="${CODESIGN_IDENTITY:-iText Local Signing}"
if ! security find-identity -p codesigning 2>/dev/null | grep -Fq "\"$IDENTITY\""; then
    cat >&2 <<EOF
error: code signing identity "$IDENTITY" not found in the keychain.

macOS binds Screen Recording permission to the app's signing identity. An ad-hoc
signature uses the binary cdhash and forces re-authorization after every rebuild.
Create a stable local identity once, then rebuild:

    Scripts/create_signing_cert.sh

Or set CODESIGN_IDENTITY to an existing code signing identity.
EOF
    exit 1
fi

# Build a Universal 2 binary (Apple Silicon + Intel).
swift build -c release --product MenuOCR --arch arm64 --arch x86_64
BIN="$ROOT/.build/release/MenuOCR"
ARCHS="$(lipo -archs "$BIN")"
echo "Architectures: $ARCHS"
if [[ "$ARCHS" != *arm64* || "$ARCHS" != *x86_64* ]]; then
    echo "error: expected a Universal 2 binary (arm64 + x86_64), got: $ARCHS" >&2
    exit 1
fi
rm -rf "$ICONSET" "$ICNS"
swift Scripts/make_icon.swift "$ICONSET" >/dev/null
iconutil -c icns "$ICONSET" -o "$ICNS"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/iText"
cp "$ICNS" "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>iText</string>
    <key>CFBundleExecutable</key>
    <string>iText</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.kavin.itext-replica</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>iText</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>iText 需要录制屏幕，以识别您框选区域中的文字。</string>
    <key>NSHumanReadableCopyright</key>
    <string>iText</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Image</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.image</string>
                <string>com.adobe.pdf</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST
codesign --force --deep --sign "$IDENTITY" --identifier "com.kavin.itext-replica" --timestamp=none "$APP" >/dev/null
codesign --verify --deep --strict "$APP"
REQUIREMENT="$(codesign -d -r - "$APP" 2>&1)"
echo "$REQUIREMENT"
if [[ "$REQUIREMENT" == *cdhash* ]]; then
    echo "error: designated requirement is still cdhash-pinned; use a stable signing identity" >&2
    exit 1
fi
echo "Signed with: $IDENTITY"
echo "Built: $APP"
plutil -lint "$APP/Contents/Info.plist"
ZIP="$(dirname "$APP")/iText.zip"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
echo "Archive: $ZIP"

DMG="$(dirname "$APP")/iText.dmg"
STAGE="$ROOT/.build/dmg-stage"
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "iText" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"
echo "Disk image: $DMG"
