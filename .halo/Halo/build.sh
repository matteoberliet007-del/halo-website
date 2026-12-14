#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
OUTPUT="${1:-../outputs}"
APP="$OUTPUT/Halo.app"
HELPER="$APP/Contents/Library/LoginItems/HaloLogin.app"
mkdir -p "$APP/Contents/Frameworks" "$APP/Contents/MacOS" "$APP/Contents/Resources" "$HELPER/Contents/MacOS" .build
xcrun swiftc -swift-version 5 -O -whole-module-optimization -target arm64-apple-macosx14.0 -module-cache-path .build/module-cache -F Vendor/Sparkle -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks Sources/*.swift -o "$OUTPUT/Halo.app/Contents/MacOS/Halo" -framework AppKit -framework SwiftUI -framework ScreenCaptureKit -framework WebKit -framework IOKit -framework CoreImage -framework CoreLocation -framework EventKit -framework Photos -framework CryptoKit -framework CoreAudio
cp Info.plist "$OUTPUT/Halo.app/Contents/Info.plist"
cp LoginItem/Info.plist "$HELPER/Contents/Info.plist"
for key in CFBundleVersion CFBundleShortVersionString; do
    value=$(/usr/libexec/PlistBuddy -c "Print :$key" Info.plist)
    plutil -insert "$key" -string "$value" "$HELPER/Contents/Info.plist"
done
xcrun swiftc -swift-version 5 -O -target arm64-apple-macosx14.0 -module-cache-path .build/module-cache \
    Sources/LoginLaunch.swift LoginItem/HaloLogin.swift -o "$HELPER/Contents/MacOS/HaloLogin" -framework AppKit
if [ -f Resources/Halo.icns ]; then cp Resources/Halo.icns "$OUTPUT/Halo.app/Contents/Resources/"; fi
if [ -f Resources/Ambient.wav ]; then cp Resources/Ambient.wav "$OUTPUT/Halo.app/Contents/Resources/"; fi
ditto Vendor/Sparkle/Sparkle.framework "$OUTPUT/Halo.app/Contents/Frameworks/Sparkle.framework"
codesign --force --sign - "$HELPER"
codesign --force --sign - --identifier fr.matteo.halo "$OUTPUT/Halo.app"
printf 'Application créée : %s/Halo.app\n' "$OUTPUT"
