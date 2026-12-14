#!/bin/bash
# Builds dist/DuplexSwitch.app.
# Uses Xcode when it is available, otherwise falls back to the Swift Package build
# (Command Line Tools only).
set -euo pipefail
cd "$(dirname "$0")"

APP="dist/DuplexSwitch.app"
rm -rf "$APP"
mkdir -p dist

if command -v xcodebuild >/dev/null 2>&1 && xcodebuild -version >/dev/null 2>&1; then
    xcodebuild \
        -project DuplexSwitch.xcodeproj \
        -scheme DuplexSwitch \
        -configuration Release \
        -destination "platform=macOS" \
        -derivedDataPath .build-xcode \
        -quiet build
    cp -R ".build-xcode/Build/Products/Release/DuplexSwitch.app" "$APP"
else
    echo "Xcode가 없어 Swift Package로 빌드합니다."
    swift build -c release
    mkdir -p "$APP/Contents/MacOS"
    cp .build/release/DuplexSwitch "$APP/Contents/MacOS/DuplexSwitch"
    cp Resources/Info.plist "$APP/Contents/Info.plist"
    # Ad-hoc signature: enough for a locally built, sandbox-free app.
    codesign --force --sign - --identifier local.duplexswitch "$APP" 2>/dev/null
fi

echo "빌드 완료: $(pwd)/$APP"
echo "실행: open \"$(pwd)/$APP\""
