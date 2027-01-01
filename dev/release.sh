#!/bin/sh
# Tests and builds the last commit, tags it and puts the files into a draft on GitHub, which stays invisible until it is published there.
# usage: dev/release.sh TAG [check]; TAG such as v0.1.0 or v0.1.0-beta.1, "check" stops before the tag
set -eu
cd "$(dirname "$0")/.."
TAG=${1:?usage: dev/release.sh TAG [check]}
DEVICE=${DEVICE:-iPhone 18 Pro}

# Ends with a message.
fail() { echo "$1" >&2; exit 1; }

echo "$TAG" | grep -qE '^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$' || fail "$TAG is no version such as v0.1.0 or v0.1.0-beta.1"
NAME=${TAG#v}
VERSION=${NAME%%-*}
grep -q "MARKETING_VERSION = $VERSION;" GiggleTube.xcodeproj/project.pbxproj || fail "The project does not have version $VERSION"
[ -z "$(git status --porcelain)" ] || fail "There are changes that are not committed"
git fetch -q --tags origin
[ -z "$(git tag --list "$TAG")" ] || fail "The tag $TAG exists already"
if [ "${2:-}" != check ]; then
    [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || fail "A release starts from the newest main"
    gh auth status > /dev/null 2>&1 || fail "gh is not signed in"
fi

python3 dev/check-strings.py
mkdir -p build/ipa
xcodebuild -scheme GiggleTube -destination "platform=iOS Simulator,name=$DEVICE" -derivedDataPath build/test CODE_SIGN_IDENTITY=- test > build/ipa/test.log 2>&1 & TESTS=$!
dev/ipa.sh "$NAME" & BUILD=$!
FAILED=0
wait $TESTS || { grep -E 'error:|✘' build/ipa/test.log | sort -u | head -20; FAILED=1; }
wait $BUILD || FAILED=1
[ $FAILED = 0 ] || fail "Nothing was tagged"
grep 'Test run with' build/ipa/test.log
[ "${2:-}" != check ] || { echo "Everything is ready for $TAG"; exit 0; }

git tag "$TAG"
git push -q origin "$TAG"
KIND=
case "$TAG" in v0.*|*-*) KIND=--prerelease;; esac
REPOSITORY=Rdiger-36/GiggleTube
gh release create "$TAG" "build/ipa/GiggleTube-$NAME.ipa" "build/ipa/GiggleTubeTV-$NAME.ipa" --repo $REPOSITORY --title "$TAG" --draft --verify-tag --generate-notes $KIND \
    --notes "The files are not signed. [How to install them](https://github.com/$REPOSITORY#install-a-finished-file)"
