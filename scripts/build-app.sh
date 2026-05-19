#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="MouseDrives"
DIST_DIR="$ROOT_DIR/dist"
APP_PATH="$DIST_DIR/$APP_NAME.app"
SIGN_IDENTITY="${SIGN_IDENTITY:-}"

cd "$ROOT_DIR"
swift build -c release
swift "$ROOT_DIR/scripts/generate-icon.swift"

rm -rf "$APP_PATH"
mkdir -p "$APP_PATH/Contents/MacOS" "$APP_PATH/Contents/Resources"
cp "$ROOT_DIR/.build/release/mousedrives" "$APP_PATH/Contents/MacOS/$APP_NAME"
cp "$DIST_DIR/MouseDrives.icns" "$APP_PATH/Contents/Resources/MouseDrives.icns"
chmod +x "$APP_PATH/Contents/MacOS/$APP_NAME"

cat > "$APP_PATH/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleExecutable</key>
	<string>$APP_NAME</string>
	<key>CFBundleIconFile</key>
	<string>MouseDrives</string>
	<key>CFBundleIdentifier</key>
	<string>com.local.mousedrives</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>$APP_NAME</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>1.0</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>LSMinimumSystemVersion</key>
	<string>13.0</string>
	<key>LSUIElement</key>
	<true/>
	<key>NSAppleEventsUsageDescription</key>
	<string>MouseDrives uses configured actions for mouse button mappings.</string>
</dict>
</plist>
PLIST

if [[ -n "$SIGN_IDENTITY" ]] && security find-identity -v -p codesigning | grep -Fq "$SIGN_IDENTITY"; then
	codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_PATH"
else
	codesign --force --deep --sign - "$APP_PATH"
fi

echo "$APP_PATH"
