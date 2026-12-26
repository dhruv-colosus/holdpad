#!/bin/bash
# Builds Holdpad.app into build/.  Usage: Scripts/build.sh [release|debug]
# Set SIGN_IDENTITY to a certificate name to sign with it; otherwise the app is signed for this Mac only.
set -euo pipefail
cd "$(dirname "$0")/.."
config="${1:-release}"
swift build -c "$config"
[ -f Resources/Holdpad.icns ] || {
  set_dir="$(mktemp -d)/Holdpad.iconset"
  swift Scripts/icon.swift "$set_dir"
  iconutil -c icns "$set_dir" -o Resources/Holdpad.icns
}
app="build/Holdpad.app"
[ "$config" = debug ] && app="build/debug/Holdpad.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/"
cp Resources/Holdpad.icns "$app/Contents/Resources/"
cp "$(swift build -c "$config" --show-bin-path)/Holdpad" "$app/Contents/MacOS/"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
echo "Built $app"
