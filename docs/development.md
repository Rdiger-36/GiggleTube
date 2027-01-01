# Development

The app is written in SwiftUI and needs no third party packages. The structure and the rules of the code are in [AGENTS.md](../AGENTS.md).

## Requirements

- A Mac with Xcode 26.1 or newer
- Docker or [colima](https://github.com/abiosoft/colima) for a local server

## Local server and simulator

```bash
dev/instance.sh start   # server on 127.0.0.1:3901, reachable from this Mac only
dev/instance.sh seed    # follows a few public channels
dev/run.sh              # builds the app and starts it in the simulator
```

Enter `localhost:3901` as the address in the app. `dev/pair.sh CODE` confirms the code it shows. `dev/instance.sh remove` deletes the server with its data.

The app for the Apple TV needs the tvOS simulator, which `xcodebuild -downloadPlatform tvOS` loads. `dev/run-tv.sh` builds and starts it.

The app for the Apple TV also takes `-search TEXT` and `-download VIDEO_ID`, because the simulator can neither type on its keyboard nor hold down a button.

Debug builds take arguments, which `dev/run.sh` passes on:

| Argument | Effect |
|---|---|
| `-instance URL -token TOKEN` | skips pairing, `dev/pair.sh token` prints a token |
| `-open VIDEO_ID` | starts a video |

## Running it on an iPhone

Create `Config/Signing.xcconfig`, which git ignores:

```
DEVELOPMENT_TEAM = YOUR_TEAM_ID
PRODUCT_BUNDLE_IDENTIFIER = com.example.giggletube
```

Connect the iPhone or iPad, choose it in Xcode and run the scheme `GiggleTube`. An Apple TV is paired in Xcode under Devices and Simulators and runs the scheme `GiggleTubeTV`. The identifiers of both extensions follow from the one of the app.

How long the app keeps working depends on your Apple account: 7 days with a free one, up to a year with a membership in the developer program. Install a new build over the old one and everything stays.

## Tests

```bash
xcodebuild -scheme GiggleTube -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test
dev/check-strings.py    # texts without a German translation
```

On GitHub the same checks run for pull requests and by hand under Actions, Tests. A pull request that only changes documents skips them.

## Releases

1. Set `MARKETING_VERSION` of all targets to the new version and describe it in the [changelog](../CHANGELOG.md), by pull request.
2. Release the newest `main` from a Mac:

```bash
dev/release.sh v0.1.0 check   # only tests and builds
dev/release.sh v0.1.0         # also tags and uploads
```

The script runs the tests, builds both apps without a signature, tags the commit and attaches the files to a draft under [Releases](https://github.com/Rdiger-36/GiggleTube/releases). Nobody sees it before you publish it there. The tag has to match the version, a suffix such as `v0.1.0-beta.1` is fine. Every 0.x version and every suffix is marked as a pre-release. It needs `gh`, signed in to GitHub.

The build number counts the version tags, so each tag is one higher than the last. Never delete a tag, otherwise a number comes twice.

`dev/ipa.sh` only builds the files, from the last commit and without your own `Config/Signing.xcconfig`.

## Pictures

| Script | Draws |
|---|---|
| `swift dev/icons.swift` | the app icons in every color |
| `swift dev/tv-icons.swift` | the layered icon of the Apple TV |
| `docs/brand/build.sh` | the banners and the preview picture, needs `rsvg-convert` |
