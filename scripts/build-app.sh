#!/bin/sh
# Builds build/Shine.app, a menu-bar-only (LSUIElement) bundle.
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product ShineMenu
app=build/Shine.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/ShineMenu" "$app/Contents/MacOS/ShineMenu"
mkdir -p "$app/Contents/Resources"
swift scripts/make-icon.swift build/Shine.iconset
iconutil -c icns build/Shine.iconset -o "$app/Contents/Resources/Shine.icns"
rm -rf build/Shine.iconset
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>local.shineon.menu</string>
    <key>CFBundleName</key><string>Shine</string>
    <key>CFBundleIconFile</key><string>Shine</string>
    <key>CFBundleExecutable</key><string>ShineMenu</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>Shine talks to your Misfit Shine to set its time and download activity data.</string>
</dict>
</plist>
PLIST
# macOS ties the Bluetooth permission to the signature. An ad-hoc signature changes
# with every build, so the permission is asked for again; a real identity keeps it.
# scripts/make-signing-identity.sh creates a local one without needing Xcode.
identity=${SIGN_IDENTITY:-$(security find-identity -p codesigning |
    awk -F'"' '/Apple Development|shineon local signing/ {print $2; exit}')}
if [ -z "$identity" ]; then
    identity=-
    echo "No signing identity found: macOS will ask for Bluetooth access again after this build"
fi
codesign --force --sign "$identity" "$app"
echo "Built $app"
