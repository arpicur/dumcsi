#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP="build/Dumcsi.app"
source ./version.conf
REPO="arpicur/dumcsi"
PUBKEY="$(cat public_key.txt)"
# Workaround for Command Line Tools bug (duplicate SwiftBridging module)
mkdir -p vfs && : > vfs/empty.modulemap
cat > vfs/overlay.yaml <<YAML
{ "version": 0, "case-sensitive": "false", "roots": [ { "type": "file",
  "name": "/Library/Developer/CommandLineTools/usr/include/swift/module.modulemap",
  "external-contents": "$(pwd)/vfs/empty.modulemap" } ] }
YAML
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/AppIcon.iconset "$APP/Contents/Resources/icons"
for a in arm64 x86_64; do
  swiftc -O -target "$a-apple-macos13.0" -vfsoverlay "$(pwd)/vfs/overlay.yaml" -o "build/m-$a" Sources/*.swift -framework Cocoa -framework WebKit -framework UserNotifications -framework ServiceManagement -framework LocalAuthentication -framework Carbon &
done
wait
lipo -create build/m-arm64 build/m-x86_64 -output "$APP/Contents/MacOS/Dumcsi"
strip -S -x "$APP/Contents/MacOS/Dumcsi"
swift -vfsoverlay "$(pwd)/vfs/overlay.yaml" make_icon.swift build/AppIcon.iconset "$APP/Contents/Resources/icons"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
for l in hu sk en; do cp "release_notes/$l.txt" "$APP/Contents/Resources/$l.lproj/WhatsNew.txt"; done
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleName</key><string>Dumcsi</string>
  <key>CFBundleDisplayName</key><string>Dumcsi</string>
  <key>CFBundleIdentifier</key><string>local.personal.dumcsi</string>
  <key>CFBundleExecutable</key><string>Dumcsi</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>DUUpdateURL</key><string>https://github.com/$REPO/releases/latest/download/update.json</string>
  <key>DUPublicKey</key><string>$PUBKEY</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSCameraUsageDescription</key><string>For video calls.</string>
  <key>NSMicrophoneUsageDescription</key><string>For voice and video calls.</string>
</dict></plist>
PLIST
xattr -cr "$APP"
codesign --force --deep --sign - "$APP"
echo "Kész: $(pwd)/$APP"
