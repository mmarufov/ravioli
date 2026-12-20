#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
title="After Rain Harbor"
id=studio.ravioli.afterrain.harbor
out="${1:-$title.app}"
mkdir -p "$out/Contents/"{Resources,MacOS}
extra=()
if [[ "${WINDOW_TEST:-0}" == 1 ]]; then
    id="$id.probe"
    extra=(-D WINDOW_TEST Tests/Window.swift)
fi
swiftc -O -whole-module-optimization -target arm64-apple-macosx15.0 Sources/*.swift "${extra[@]+"${extra[@]}"}" -o "$out/Contents/MacOS/Pool"
cp Sources/*.metal "$out/Contents/Resources/"
mkdir -p "$out/Contents/Resources/Art"
cp Art/*.jpg Art/*.png "$out/Contents/Resources/Art/"
cp Art/Rain.icns "$out/Contents/Resources/"
cat > "$out/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Pool</string>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleIconFile</key><string>Rain.icns</string>
<key>CFBundleName</key><string>$title</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>3.0</string>
<key>CFBundleVersion</key><string>3</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSMinimumSystemVersion</key><string>15.0</string>
</dict></plist>
PLIST
codesign --force -s - "$out"
