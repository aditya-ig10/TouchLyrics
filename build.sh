#!/bin/bash
# Builds build/TouchLyrics.app (needs Xcode or Command Line Tools: xcode-select --install)
set -euo pipefail
cd "$(dirname "$0")"
APP="build/TouchLyrics.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

clang -fobjc-arc -ISources -mmacosx-version-min=11.0 -c Sources/Shim.m -o build/Shim.o
swiftc -O Sources/*.swift build/Shim.o \
  -import-objc-header Sources/Bridging-Header.h \
  -framework Cocoa -framework QuartzCore \
  -o "$APP/Contents/MacOS/TouchLyrics"

cp Info.plist "$APP/Contents/Info.plist"
codesign --force --deep --sign - "$APP"
echo "Built $APP"
