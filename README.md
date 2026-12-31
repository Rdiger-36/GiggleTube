# YT Zero for iPhone

A native SwiftUI client for a self hosted [YT Zero](https://github.com/Pelski/ytzero) server. Prototype, not affiliated with the YT Zero project or with YouTube.

The app talks only to your server. The server finds the videos, relays the streams and proxies the pictures. The one exception is SponsorBlock: when your profile has it switched on, the app asks `sponsor.ajay.app` with a shortened hash of the video id.

## What works

- Pairing with the usual login of the server, the confirmation page opens inside the app
- Feed with tags and Continue watching, Shorts, subscriptions with live streams, channels, history, playlists, Watch later, likes
- Search on YouTube and in the own library
- Swiping sideways switches the tabs
- Floating small player that rests in any corner and changes its size
- Player with full screen, double tap to jump, holding for double speed, countdown to the next video, chapters, speed, AirPlay, Picture in Picture, sound in the background, autoplay
- Quality up to 2160p, with separate defaults for Wi-Fi and mobile data, and a choice of the sound track
- Captions in the style of the profile, single frames, pictures from videos, repeat, sleep timer, SponsorBlock for each segment
- Settings of the profile: playback, captions, SponsorBlock, feed, appearance, DeArrow, filters and plugins
- Feed and Shorts newest first, oldest first or random, limited to a period, the feed also to a length
- Picture in Picture, sound only or a pause when leaving the app
- Tab bar with own choice and order, for example without Shorts or with a page for started videos
- Comments appear in steps while the longer list is still on its way
- Puts videos off to noon, evening, tomorrow, the weekend or any time, with optional reminders
- Opens YouTube links through the share sheet, the clipboard, a Safari extension, the search and `ytzero://watch?v=VIDEO_ID`
- Channel pages with overview, videos, Shorts, live streams, playlists, posts and description
- Downloads that play without a connection. The watched position reaches the server later
- Position and watched state are stored on the server
- English and German

Requires iOS 26.1 and a server of version 2026.12.13 or newer. Up to 1080p the app plays H.264. YouTube offers more only as AV1, which needs an iPhone 15 Pro or newer. Known gaps are in [OPEN.md](OPEN.md).

## Development

```sh
dev/instance.sh start   # local server on 127.0.0.1:3901, needs Docker or colima
dev/instance.sh seed    # follows a few public channels
dev/run.sh              # builds and starts the app in the simulator
```

Enter `localhost:3901` as the server address in the app. `dev/pair.sh CODE` confirms a code from the terminal. Debug builds take `-instance URL -token TOKEN` to skip pairing and `-open VIDEO_ID` to start a video.

For a real iPhone, create `Config/Signing.xcconfig` (ignored by git):

```
DEVELOPMENT_TEAM = YOUR_TEAM_ID
PRODUCT_BUNDLE_IDENTIFIER = com.example.ytzero
```

Tests: `xcodebuild -scheme YTZero -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test`
