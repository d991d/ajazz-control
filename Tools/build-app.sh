#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
# Build Ajazz Control and wrap it in a proper .app bundle.
#
# A bare SwiftPM executable can run SwiftUI, but without a bundle and an
# Info.plist macOS treats it as a loose binary: no icon, no menu-bar identity,
# no Login Items entry. The wrapper below fixes that.
set -e
cd "$(dirname "$0")/.."

VERSION="${VERSION:-1.0.0}"
DEST="${DEST:-$HOME/Applications}"
APP="$DEST/Ajazz Control.app"
mkdir -p "$DEST"

# UNIVERSAL=1 builds for both Apple silicon and Intel. Release builds want it;
# a local build does not, and it doubles the compile time.
if [ "${UNIVERSAL:-0}" = "1" ]; then
    ARCHS="--arch arm64 --arch x86_64"
    BIN=".build/apple/Products/Release"
else
    ARCHS=""
    BIN=".build/release"
fi

echo "building Ajazz Control $VERSION…"
swift build -c release $ARCHS --product AjazzControl
swift build -c release $ARCHS --product ajazzctl

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN/AjazzControl" "$APP/Contents/MacOS/AjazzControl"
# The command-line tool rides along inside the bundle, so a user who wants it
# has it without a second download.
cp "$BIN/ajazzctl" "$APP/Contents/MacOS/ajazzctl"

# --- icon ----------------------------------------------------------------
# Generated from one 1024px master rather than checked in 13 times over.
if [ -f Resources/AppIcon.png ]; then
    ICONSET="$(mktemp -d)/AppIcon.iconset"
    mkdir -p "$ICONSET"
    for size in 16 32 64 128 256 512; do
        sips -z $size $size Resources/AppIcon.png \
             --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
        double=$((size * 2))
        sips -z $double $double Resources/AppIcon.png \
             --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
    done
    cp Resources/AppIcon.png "$ICONSET/icon_512x512@2x.png"
    iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
    echo "  icon: AppIcon.icns"
else
    echo "  icon: Resources/AppIcon.png missing, building without one"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>            <string>Ajazz Control</string>
    <key>CFBundleDisplayName</key>     <string>Ajazz Control</string>
    <key>CFBundleIdentifier</key>      <string>local.ajazz.control</string>
    <key>CFBundleVersion</key>         <string>$VERSION</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleExecutable</key>      <string>AjazzControl</string>
    <key>CFBundleIconFile</key>        <string>AppIcon</string>
    <key>CFBundlePackageType</key>     <string>APPL</string>
    <key>LSMinimumSystemVersion</key>  <string>13.0</string>
    <key>NSHumanReadableCopyright</key><string>Copyright © 2026 d991d · MIT licensed</string>
    <key>AJZAuthor</key>            <string>d991d</string>
    <key>AJZAuthorURL</key>         <string>https://github.com/d991d</string>
    <key>AJZRepositoryURL</key>     <string>https://github.com/d991d/ajazz-control</string>
    <!-- false: the app has a real window as well as a menu-bar item. -->
    <key>LSUIElement</key>             <false/>
</dict>
</plist>
PLIST

# Ad-hoc signature. Without one, Gatekeeper on Apple silicon refuses to run a
# binary that has been through a zip download at all.
codesign --force --deep --sign - "$APP" 2>/dev/null || \
    echo "  note: could not ad-hoc sign (codesign unavailable)"

# Let Finder notice the new icon straight away.
touch "$APP"

echo
echo "built: $APP"
echo
echo "Open it with:   open \"$APP\""
echo
echo "To start it automatically: System Settings -> General -> Login Items,"
echo "then add \"Ajazz Control\"."
