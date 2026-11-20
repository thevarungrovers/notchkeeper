#!/usr/bin/env bash
# Builds Notchkeeper.app into build/ using only the Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"

VERSION="$(tr -d '[:space:]' < VERSION)"
# Build number: the commit count, so every commit gets a higher one.
BUILD="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

swift build -c release

APP="build/Notchkeeper.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/Notchkeeper "$APP/Contents/MacOS/Notchkeeper"

# The app installs these when you click Connect Claude Code.
mkdir -p "$APP/Contents/Resources"
cp hooks/notchkeeper-status.sh hooks/settings-snippet.json "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleIdentifier</key>
    <string>app.notchkeeper</string>
    <key>CFBundleName</key>
    <string>Notchkeeper</string>
    <key>CFBundleDisplayName</key>
    <string>Notchkeeper</string>
    <key>CFBundleExecutable</key>
    <string>Notchkeeper</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "Built $APP (version $VERSION, build $BUILD)"
