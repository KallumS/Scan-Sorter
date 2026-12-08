#!/bin/bash
# Builds "Scan Sorter.app" for Apple Silicon into ./build.
# Requires the Xcode Command Line Tools (xcode-select --install) or Xcode.
set -euo pipefail
cd "$(dirname "$0")/.."

ARCH="${ARCH:-arm64}"
APP="build/Scan Sorter.app"

swift build -c release --arch "$ARCH"
BIN_DIR="$(swift build -c release --arch "$ARCH" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/ScanSorter" "$APP/Contents/MacOS/ScanSorter"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# App icon, drawn from an SF Symbol-free script so no design tools are needed.
if swift scripts/make-icon.swift build/AppIcon.iconset >/dev/null 2>&1; then
  iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns" || true
fi

# Ad-hoc signature so macOS will run it on this Mac.
codesign --force --deep --sign - "$APP"

echo "Built $APP"
echo "Drag it into /Applications, or run: open \"$APP\""
