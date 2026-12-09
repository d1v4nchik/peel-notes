#!/bin/bash
# Builds Peel and installs it as ~/Applications/Peel.app, replacing the old one in place
# (quits Peel first, relaunches it after; your notes and settings aren't touched).
# Needs only the Xcode Command Line Tools.
#
#   ./build.sh            build and install
#   ./build.sh <folder>   only build, into <folder>/Peel.app (nothing is installed)
set -euo pipefail
cd "$(dirname "$0")"

INSTALL=1
if [ $# -gt 0 ]; then INSTALL=0; OUT="$1"; else OUT="build/stage"; fi
APP="$OUT/Peel.app"
mkdir -p "$OUT"
rm -rf build/AppIcon.iconset "$APP"
mkdir -p build/AppIcon.iconset "$APP/Contents/MacOS" "$APP/Contents/Resources"

# The newest macOS SDK in the Command Line Tools may need SwiftUI's macro plugin, which only
# ships with full Xcode. Use the newest installed SDK that can build SwiftUI's @State.
pick_sdk() {
  local probe; probe="$(mktemp -d)"
  printf 'import SwiftUI\nstruct P: View { @State var n = 0; var body: some View { Text("\\(n)") } }\n' > "$probe/p.swift"
  local default_sdk; default_sdk="$(xcrun --show-sdk-path)"
  local candidates=("$default_sdk")
  while IFS= read -r sdk; do candidates+=("$sdk"); done < <(ls -d "$(dirname "$default_sdk")"/MacOSX[0-9]*.[0-9]*.sdk 2>/dev/null | sort -t X -k 3 -V -r)
  for sdk in "${candidates[@]}"; do
    if swiftc -typecheck -sdk "$sdk" -target "$(uname -m)-apple-macos13.0" "$probe/p.swift" >/dev/null 2>&1; then
      rm -rf "$probe"; echo "$sdk"; return
    fi
  done
  rm -rf "$probe"; echo "$default_sdk"
}
SDK="$(pick_sdk)"
echo "→ compiling (SDK: $(basename "$SDK"))"
swiftc -O -swift-version 5 -sdk "$SDK" -target "$(uname -m)-apple-macos13.0" \
  -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement -framework Vision -framework WebKit -framework AVKit -framework AVFoundation \
  Sources/*.swift -o "$APP/Contents/MacOS/Peel"

echo "→ share extension"
EXT="$APP/Contents/PlugIns/PeelShare.appex"
mkdir -p "$EXT/Contents/MacOS"
swiftc -O -swift-version 5 -sdk "$SDK" -target "$(uname -m)-apple-macos13.0" -application-extension -parse-as-library \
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
swiftc -O -swift-version 5 -sdk "$SDK" Tools/make_icon.swift -o build/make_icon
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

[ "$INSTALL" = 1 ] || exit 0

# Install: one Peel only, at ~/Applications/Peel.app, replaced in place (no backup copies piling up).
DEST="$HOME/Applications/Peel.app"
mkdir -p "$HOME/Applications"
if pgrep -xq Peel; then
  echo "→ quitting Peel"
  osascript -e 'tell application id "local.peel.stickies" to quit' >/dev/null 2>&1 || true
  for _ in $(seq 1 40); do pgrep -xq Peel || break; sleep 0.25; done
fi
echo "→ installing $DEST"
rm -rf "$DEST.incoming"
ditto "$APP" "$DEST.incoming"
rm -rf "$DEST"
mv "$DEST.incoming" "$DEST"
rm -rf "$APP"
open "$DEST"
echo "✓ installed and opened $DEST"
