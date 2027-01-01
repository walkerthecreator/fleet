#!/usr/bin/env bash
# Build the executable and wrap it in a minimal .app bundle.
# Deliberately no .xcodeproj — everything here is CLI-driven.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

APP_NAME="fleet"
BUNDLE_ID="com.walkerthecreator.fleet"
VERSION="0.1.1"
CONFIG="${CONFIG:-release}"
APP="$ROOT/build/$APP_NAME.app"

# UNIVERSAL=1 builds for both Apple silicon and Intel, for the download. It needs
# full Xcode, so a plain build stays with this Mac's own chip.
BUILD=(swift build -c "$CONFIG" --product Fleet)
if [[ -n "${UNIVERSAL:-}" ]]; then BUILD+=(--arch arm64 --arch x86_64); fi

"${BUILD[@]}"
BIN="$("${BUILD[@]}" --show-bin-path)/Fleet"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
# Debug info names the folders this was built in.
strip -S "$APP/Contents/MacOS/$APP_NAME" 2>/dev/null

# Without this, Finder and Login Items show macOS's blank placeholder.
ICONSET="$ROOT/build/AppIcon.iconset"
rm -rf "$ICONSET"
swift "$ROOT/Scripts/icon.swift" "$ICONSET"
iconutil --convert icns "$ICONSET" --output "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>$APP_NAME</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <!-- Agent app: menu bar only, no Dock icon, no main window. -->
    <key>LSUIElement</key><true/>
    <!-- Required before macOS will allow Apple Events; shown in the
         Automation permission prompt. -->
    <key>NSAppleEventsUsageDescription</key>
    <string>fleet focuses the terminal tab an agent is running in.</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Ad-hoc signature. Enough for local use, and required for the bundle identity
# that UNUserNotificationCenter needs later.
codesign --force --sign - "$APP" >/dev/null 2>&1

echo "built $APP"
