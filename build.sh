#!/usr/bin/env bash
# Builds Notchkeeper.app into build/ using only the Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"

VERSION="$(tr -d '[:space:]' < VERSION)"
# Build number: the commit count, so every commit gets a higher one.
BUILD="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

# Update checks look for newer version tags on the GitHub repo this was built
# from. Taken from git here so the source never names an account.
REMOTE="$(git remote get-url origin 2>/dev/null || true)"
REPOSITORY="$(printf '%s' "$REMOTE" \
    | sed -nE 's#^(git@github\.com:|ssh://git@github\.com/|https://github\.com/)([A-Za-z0-9._-]+/[A-Za-z0-9._-]+)$#\2#p' \
    | sed -E 's#\.git$##')"
[ -n "$REPOSITORY" ] || REMOTE=""

# Swift Build can pass two nonexistent Xcode search paths with standalone CLT.
# Filter only those diagnostics until the CLT ships the fix (swift-build#1890).
swift build -c release 2>&1 | awk '
    /ld: warning: search path '\''\/Library\/Developer\/CommandLineTools\/Developer\/(usr\/lib|Library\/Frameworks)'\'' not found$/ { next }
    { print; fflush() }
'

# Build the Finder icon at both standard and Retina sizes from the source PNG.
ICON_SOURCE="assets/AppIcon.png"
ICON_DIR="$(mktemp -d)"
trap 'rm -rf "$ICON_DIR"' EXIT
ICONSET="$ICON_DIR/AppIcon.iconset"
mkdir "$ICONSET"
for SIZE in 16 32 128 256 512; do
    PIXELS_2X=$((SIZE * 2))
    sips -z "$SIZE" "$SIZE" "$ICON_SOURCE" --out "$ICONSET/icon_${SIZE}x${SIZE}.png" >/dev/null
    sips -z "$PIXELS_2X" "$PIXELS_2X" "$ICON_SOURCE" \
        --out "$ICONSET/icon_${SIZE}x${SIZE}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$ICON_DIR/AppIcon.icns"

APP="build/Notchkeeper.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/Notchkeeper "$APP/Contents/MacOS/Notchkeeper"

# The app installs these when you click Connect in Settings → Agents.
mkdir -p "$APP/Contents/Resources"
cp "$ICON_DIR/AppIcon.icns" "$APP/Contents/Resources/"
cp hooks/notchkeeper-status.sh hooks/settings-snippet.json hooks/codex-hooks.json \
    hooks/cursor-hooks.json "$APP/Contents/Resources/"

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
    <key>CFBundleIconFile</key>
    <string>AppIcon.icns</string>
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
    <key>NSAppleEventsUsageDescription</key>
    <string>Notchkeeper selects the terminal tab of the session you click.</string>
    <key>NKUpdateRepository</key>
    <string>${REPOSITORY}</string>
    <key>NKUpdateRemote</key>
    <string>${REMOTE}</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "Built $APP (version $VERSION, build $BUILD)"
