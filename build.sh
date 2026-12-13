#!/bin/zsh
# Builds H3VR2Tool.app next to this script. Needs only the Xcode Command Line Tools.
set -e
cd "$(dirname "$0")"
swift build -c release
APP=H3VR2Tool.app
rm -rf $APP
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp .build/release/H3VR2Tool $APP/Contents/MacOS/
cp Resources/catalog.json $APP/Contents/Resources/
cp -R Resources/item_images $APP/Contents/Resources/
cat > $APP/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>H3VR2 Save Tool</string>
  <key>CFBundleDisplayName</key><string>H3VR2 Save Tool</string>
  <key>CFBundleExecutable</key><string>H3VR2Tool</string>
  <key>CFBundleIdentifier</key><string>local.h3vr2tool</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
codesign --force --deep -s - $APP
echo "Built $(pwd)/$APP"
