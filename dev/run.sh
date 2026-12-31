#!/bin/sh
# Builds the app and starts it in the booted simulator in German. Extra arguments go to the app.
# Example: dev/run.sh -open _lvztttSpS8
set -eu
cd "$(dirname "$0")/.."
DEVICE=${DEVICE:-iPhone 18 Pro}
xcodebuild -scheme YTZero -destination "platform=iOS Simulator,name=$DEVICE" -derivedDataPath build CODE_SIGN_IDENTITY=- build >build.log 2>&1 \
  || { grep -E "error:" build.log | sort -u; exit 1; }
grep -E "^/.*warning:" build.log | sort -u || true
xcrun simctl install "$DEVICE" build/Build/Products/Debug-iphonesimulator/YTZero.app
xcrun simctl launch --terminate-running-process "$DEVICE" dev.ytzero.phone -AppleLanguages "(de)" -AppleLocale de_DE "$@"
