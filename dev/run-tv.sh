#!/bin/sh
# Builds the app and starts it for the Apple TV in the simulator in German. Extra arguments go to the app.
# Example: dev/run-tv.sh -open _lvztttSpS8
set -eu
cd "$(dirname "$0")/.."
DEVICE=${DEVICE:-Apple TV 4K (4th generation)}
xcodebuild -scheme GiggleTubeTV -destination "platform=tvOS Simulator,name=$DEVICE" -derivedDataPath build CODE_SIGN_IDENTITY=- build >build.log 2>&1 \
  || { grep -E "error:" build.log | sort -u; exit 1; }
grep -E "^/.*warning:" build.log | sort -u || true
APP=build/Build/Products/Debug-appletvsimulator/GiggleTubeTV.app
# Signing.xcconfig may change the identifier, so the built app names it.
BUNDLE=$(plutil -extract CFBundleIdentifier raw "$APP/Info.plist")
xcrun simctl install "$DEVICE" "$APP"
xcrun simctl launch --terminate-running-process "$DEVICE" "$BUNDLE" -AppleLanguages "(de)" -AppleLocale de_DE "$@"
