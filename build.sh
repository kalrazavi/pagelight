#!/bin/zsh
# Copyright (c) 2026 Ali Razavi. All rights reserved. Owned and controlled solely by Ali Razavi: no licence check, no remote control, no backdoor. Terms: see the LICENSE file.
# Rebuilds Pagelight.app from src/ and installs it in /Applications.
set -e
cd "$(dirname "$0")"
mkdir -p build preview
swiftc -swift-version 5 -O -o build/Pagelight src/main.swift src/writing.swift -framework AppKit -framework PDFKit
./build/Pagelight --icon "$PWD/preview/icon_1024.png"
APP="build/Pagelight.app"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp build/Pagelight "$APP/Contents/MacOS/Pagelight"
rm -rf build/icon.iconset; mkdir build/icon.iconset
for s in 16 32 128 256 512; do
  sips -z $s $s preview/icon_1024.png --out build/icon.iconset/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) preview/icon_1024.png --out build/icon.iconset/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns build/icon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>NSHumanReadableCopyright</key><string>Copyright (c) 2026 Ali Razavi. All rights reserved.</string>
<key>CFBundleName</key><string>Pagelight</string>
<key>CFBundleDisplayName</key><string>Pagelight</string>
<key>CFBundleIdentifier</key><string>local.pagelight</string>
<key>CFBundleExecutable</key><string>Pagelight</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.1.1</string>
<key>CFBundleVersion</key><string>3</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleDocumentTypes</key><array><dict>
  <key>CFBundleTypeName</key><string>PDF document</string>
  <key>CFBundleTypeRole</key><string>Editor</string>
  <key>LSHandlerRank</key><string>Alternate</string>
  <key>LSItemContentTypes</key><array><string>com.adobe.pdf</string></array>
  <key>NSDocumentClass</key><string>PDFDoc</string>
</dict></array>
</dict></plist>
P
codesign --force --sign - "$APP"
[[ "$1" == "--no-install" ]] && { echo "built only"; exit 0; }
# Ask a running Pagelight to quit (never kill it: there may be unsaved writing).
if pgrep -xq Pagelight; then
  osascript -e 'tell application id "local.pagelight" to quit' || true
  for i in {1..20}; do pgrep -xq Pagelight || break; sleep 0.5; done
  pgrep -xq Pagelight && { echo "Pagelight is still open (unsaved writing?). Save or close it, then run this again."; exit 1; }
fi
rm -rf "/Applications/Pagelight.app"
cp -R "$APP" "/Applications/Pagelight.app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "/Applications/Pagelight.app"
echo "installed"
