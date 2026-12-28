#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MACOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
PROJECT_ROOT="$(cd "$MACOS_DIR/.." && pwd)"
CONFIGURATION="${CONFIGURATION:-release}"
APP_NAME="Nocturne"
INFO_PLIST="$MACOS_DIR/Resources/Info.plist"
ICON_PATH="$MACOS_DIR/Resources/AppIcon.icns"
APP_BUNDLE="$MACOS_DIR/artifacts/$APP_NAME.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO_PLIST")"
ZIP_PATH="$MACOS_DIR/artifacts/$APP_NAME-$VERSION-macos.zip"

if [[ ! -f "$ICON_PATH" ]]; then
    swift "$MACOS_DIR/scripts/make-icon.swift" "$ICON_PATH"
fi

BIN_DIR="$(swift build --package-path "$MACOS_DIR" -c "$CONFIGURATION" --show-bin-path)"
swift build --package-path "$MACOS_DIR" -c "$CONFIGURATION" --product "$APP_NAME"

if [[ ! -x "$BIN_DIR/$APP_NAME" ]]; then
    echo "Build finished but executable was not found at $BIN_DIR/$APP_NAME" >&2
    exit 1
fi

rm -rf "$APP_BUNDLE"
mkdir -p \
    "$APP_BUNDLE/Contents/MacOS" \
    "$APP_BUNDLE/Contents/Resources/piano"

cp "$BIN_DIR/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$INFO_PLIST" "$APP_BUNDLE/Contents/Info.plist"
cp "$ICON_PATH" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
cp "$MACOS_DIR/Resources/THIRD_PARTY_NOTICES.md" "$APP_BUNDLE/Contents/Resources/THIRD_PARTY_NOTICES.md"
cp "$PROJECT_ROOT/shared/audio/piano/"*.pcm "$APP_BUNDLE/Contents/Resources/piano/"
cp "$PROJECT_ROOT/shared/data/songs.json" "$APP_BUNDLE/Contents/Resources/songs.json"

/usr/bin/codesign --force --sign - --timestamp=none "$APP_BUNDLE"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

rm -f "$ZIP_PATH"
/usr/bin/ditto --norsrc --noextattr --noqtn --noacl -c -k --keepParent "$APP_BUNDLE" "$ZIP_PATH"

echo "Built $APP_BUNDLE"
echo "Archived $ZIP_PATH"
