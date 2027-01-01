#!/bin/sh
# Builds the apps without a signature, for everyone who installs them with a tool such as Sideloadly or AltStore.
# usage: dev/ipa.sh [NAME]; writes to build/ipa. NAME stands in the file names, such as 0.1.0-beta.1, and is the version if left out.
set -eu
cd "$(dirname "$0")/.."
ROOT=$PWD
# Every version tag counts one further. A commit without a tag takes the number the next tag would get.
NUMBER=$(git tag --list 'v*' | wc -l | tr -d ' ')
[ -n "$(git tag --list 'v*' --points-at HEAD)" ] || NUMBER=$((NUMBER + 1))
VERSION=$(sed -n 's/.*MARKETING_VERSION = \([0-9.]*\);.*/\1/p' GiggleTube.xcodeproj/project.pbxproj | sort -u)
[ "$(echo "$VERSION" | wc -l)" -eq 1 ] || { echo "The targets have different versions: $VERSION" >&2; exit 1; }
NAME=${1:-$VERSION}

# A clean copy of the last commit. Config/Signing.xcconfig with the own team and bundle id must not get into a public file.
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/source"
git archive HEAD | tar -x -C "$WORK/source"
mkdir -p "$ROOT/build/ipa"

# Builds one app and packs it the way the installers expect it: scheme, platform, folder of the product.
pack() {
    xcodebuild -project "$WORK/source/GiggleTube.xcodeproj" -scheme "$1" -configuration Release -destination "generic/platform=$2" \
        -derivedDataPath "$WORK/$1" CODE_SIGNING_ALLOWED=NO CURRENT_PROJECT_VERSION="$NUMBER" build > "$ROOT/build/ipa/$1.log" 2>&1 \
        || { grep -E 'error:' "$ROOT/build/ipa/$1.log" | sort -u | head -20; tail -5 "$ROOT/build/ipa/$1.log"; return 1; }
    mkdir -p "$WORK/$1-ipa/Payload"
    cp -R "$WORK/$1/Build/Products/Release-$3/$1.app" "$WORK/$1-ipa/Payload/"
    rm -f "$ROOT/build/ipa/$1-$NAME.ipa"
    (cd "$WORK/$1-ipa" && zip -qry "$ROOT/build/ipa/$1-$NAME.ipa" Payload)
    echo "build/ipa/$1-$NAME.ipa, build $NUMBER"
}

pack GiggleTube iOS iphoneos & PHONE=$!
pack GiggleTubeTV tvOS appletvos & TELEVISION=$!
FAILED=0
wait $PHONE || FAILED=1
wait $TELEVISION || FAILED=1
exit $FAILED
