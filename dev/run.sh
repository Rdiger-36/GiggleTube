#!/bin/sh
# Builds the app and starts it in the booted simulator in German. Extra arguments go to the app.
# Example: dev/run.sh -open _lvztttSpS8
set -eu
cd "$(dirname "$0")/.."
DEVICE=${DEVICE:-iPhone 18 Pro}
xcodebuild -scheme GiggleTube -destination "platform=iOS Simulator,name=$DEVICE" -derivedDataPath build CODE_SIGN_IDENTITY=- build >build.log 2>&1 \
  || { grep -E "error:" build.log | sort -u; exit 1; }
grep -E "^/.*warning:" build.log | sort -u || true
APP=build/Build/Products/Debug-iphonesimulator/GiggleTube.app
# Signing.xcconfig may change the identifier, so the built app names it.
BUNDLE=$(plutil -extract CFBundleIdentifier raw "$APP/Info.plist")
xcrun simctl install "$DEVICE" "$APP"
xcrun simctl launch --terminate-running-process "$DEVICE" "$BUNDLE" -AppleLanguages "(de)" -AppleLocale de_DE "$@"
