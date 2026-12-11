#!/bin/zsh
# Compila o SomPad e gera SomPad.app nesta pasta.
set -e
cd "$(dirname "$0")"

APP="SomPad.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -swift-version 5 -parse-as-library \
  -target arm64-apple-macos13.0 \
  Sources/main.swift -o "$APP/Contents/MacOS/SomPad"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>SomPad</string>
  <key>CFBundleDisplayName</key><string>SomPad</string>
  <key>CFBundleIdentifier</key><string>local.sompad.app</string>
  <key>CFBundleExecutable</key><string>SomPad</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "Pronto: $(pwd)/$APP"
