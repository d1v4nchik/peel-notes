#!/bin/bash
# Builds Peel.app next to this script (or into the folder you pass). Needs only the Xcode Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"

# Pass a folder to build somewhere else, e.g. ./build.sh build/dev
APP="${1:-.}/Peel.app"
mkdir -p "${1:-.}"
rm -rf build/AppIcon.iconset "$APP"
mkdir -p build/AppIcon.iconset "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "→ compiling"
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos13.0" \
  -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement -framework Vision -framework WebKit -framework AVKit -framework AVFoundation \
  Sources/*.swift -o "$APP/Contents/MacOS/Peel"

echo "→ share extension"
EXT="$APP/Contents/PlugIns/PeelShare.appex"
mkdir -p "$EXT/Contents/MacOS"
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos13.0" -application-extension -parse-as-library \
  -framework AppKit -framework UniformTypeIdentifiers -Xlinker -e -Xlinker _NSExtensionMain \
  Extension/ShareViewController.swift -o "$EXT/Contents/MacOS/PeelShare"
cat > "$EXT/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Peel</string>
  <key>CFBundleDisplayName</key><string>Peel</string>
  <key>CFBundleExecutable</key><string>PeelShare</string>
  <key>CFBundleIdentifier</key><string>local.peel.stickies.share</string>
  <key>CFBundlePackageType</key><string>XPC!</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSExtension</key>
  <dict>
    <key>NSExtensionPointIdentifier</key><string>com.apple.share-services</string>
    <key>NSExtensionPrincipalClass</key><string>PeelShareViewController</string>
    <key>NSExtensionAttributes</key>
    <dict>
      <key>NSExtensionActivationRule</key>
      <dict>
        <key>NSExtensionActivationSupportsWebURLWithMaxCount</key><integer>1</integer>
        <key>NSExtensionActivationSupportsWebPageWithMaxCount</key><integer>1</integer>
        <key>NSExtensionActivationSupportsText</key><true/>
        <key>NSExtensionActivationSupportsImageWithMaxCount</key><integer>10</integer>
        <key>NSExtensionActivationSupportsFileWithMaxCount</key><integer>1</integer>
      </dict>
    </dict>
  </dict>
</dict>
</plist>
PLIST
cat > build/share.entitlements <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>com.apple.security.app-sandbox</key><true/>
  <key>com.apple.security.files.user-selected.read-only</key><true/>
</dict></plist>
PLIST

echo "→ drawing the icon"
swiftc -O -swift-version 5 Tools/make_icon.swift -o build/make_icon
build/make_icon build/icon-1024.png
for size in 16 32 128 256 512; do
  sips -z $size $size build/icon-1024.png --out "build/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z $double $double build/icon-1024.png --out "build/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Peel</string>
  <key>CFBundleDisplayName</key><string>Peel</string>
  <key>CFBundleExecutable</key><string>Peel</string>
  <key>CFBundleIdentifier</key><string>local.peel.stickies</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSServices</key>
  <array>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Add to Peel</string></dict>
      <key>NSMessage</key><string>addToPeel</string>
      <key>NSPortName</key><string>Peel</string>
      <key>NSRequiredContext</key><dict/>
      <key>NSSendTypes</key>
      <array>
        <string>public.image</string><string>public.tiff</string><string>public.png</string>
        <string>public.html</string><string>public.rtf</string><string>public.url</string>
        <string>public.utf8-plain-text</string><string>NSStringPboardType</string>
      </array>
      <key>NSSendFileTypes</key>
      <array><string>public.image</string></array>
    </dict>
  </array>
  <key>CFBundleURLTypes</key>
  <array><dict><key>CFBundleURLName</key><string>Peel</string><key>CFBundleURLSchemes</key><array><string>peel</string></array></dict></array>
  <key>NSLocalNetworkUsageDescription</key><string>Peel syncs your notes with your phone on this Wi-Fi.</string>
  <key>NSBonjourServices</key><array><string>_peel._tcp</string></array>
  <key>NSAppleEventsUsageDescription</key><string>Peel asks your browser for the address and title of the page you're clipping.</string>
</dict>
</plist>
PLIST

# Folders like ~/Documents tag files with Finder info, which codesign refuses.
xattr -cr "$APP"
# A fixed identity, so macOS remembers permissions (like Accessibility) across rebuilds.
codesign --force --sign - --entitlements build/share.entitlements -r='designated => identifier "local.peel.stickies.share"' "$EXT" >/dev/null 2>&1
codesign --force --sign - -r='designated => identifier "local.peel.stickies"' "$APP" >/dev/null 2>&1
echo "✓ built $APP"
