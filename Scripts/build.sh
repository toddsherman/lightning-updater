#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="Lightning Updater.app"
fw=Resources/fdpb_v908.bin.enc
./Scripts/firmware.sh
plutil -lint Resources/Info.plist
mkdir -p .build/Lightning.iconset "$app/Contents/MacOS" "$app/Contents/Resources"
swift Scripts/Icon.swift .build/Lightning.iconset
iconutil -c icns -o .build/Lightning.icns .build/Lightning.iconset
swiftc -O -swift-version 6 -warnings-as-errors -target "$(uname -m)-apple-macos14.0" Sources/*.swift -o .build/LightningUpdater
cp .build/LightningUpdater "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp .build/Lightning.icns "$fw" "$app/Contents/Resources/"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --verbose=2 "$app"
echo "Built $PWD/$app"
