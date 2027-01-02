<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/banner-dark.png">
    <img src="docs/images/banner-light.png" alt="GiggleTube for iPhone, iPad and Apple TV" width="800">
  </picture>
</p>

<p align="center">
  A native app for iPhone, iPad and Apple TV that connects to your self-hosted <a href="https://github.com/Pelski/ytzero">YT Zero</a> server.<br/>
  Channels, Shorts, downloads and a full player, all from your own server and without a Google account.
</p>

<p align="center">
  <a href="CHANGELOG.md"><img src="https://img.shields.io/badge/version-0.1.2-blue?style=flat-square" alt="version 0.1.2" /></a>
  <img src="https://img.shields.io/badge/iOS-26.1%2B-000000?style=flat-square&logo=apple&logoColor=white" alt="iOS 26.1 or newer" />
  <img src="https://img.shields.io/badge/tvOS-26.1%2B-000000?style=flat-square&logo=appletv&logoColor=white" alt="tvOS 26.1 or newer" />
  <img src="https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6" />
  <img src="https://img.shields.io/badge/YT_Zero-2026.12.13%2B-f2293a?style=flat-square" alt="YT Zero server 2026.12.13 or newer" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-green?style=flat-square" alt="license GPL-3.0" /></a>
  <img src="https://img.shields.io/badge/maintained-yes-brightgreen?style=flat-square" alt="maintained" />
</p>

---

## What it does

YT Zero collects the videos of the channels you follow on a server of your own. GiggleTube brings them to the iPhone the way you know it from other video apps: a feed, Shorts to swipe through, a player that shrinks into a corner while you go on browsing.

What you watch, like or put off is stored on your server. Start a video on the iPhone and go on at the television or in the browser.

<p align="center">
  <img src="docs/images/home.png" alt="Feed with tags" width="30%" />
  &nbsp;
  <img src="docs/images/player.png" alt="Player with the next videos" width="30%" />
  &nbsp;
  <img src="docs/images/appearance.png" alt="Accent color and app icon" width="30%" />
</p>

> [!NOTE]
> This is a private project and not affiliated with YT Zero or YouTube. Every 0.x version is a pre-release. The app does nothing without a YT Zero server.

## Features

- **Feed:** tags, Continue watching, sorted by date or at random, limited to a period or a length
- **Shorts** in full screen, or hidden everywhere
- **Channels** with videos, Shorts, live streams, playlists, posts and description
- **Search** on YouTube and in your own library
- **Discover:** videos of channels you do not follow yet, chosen by what you watch and like. Off until you switch it on
- **Up next:** the same channel, all subscriptions, Discover or both by turns, in the order you like
- **Player:** quality up to 2160p with separate defaults for Wi-Fi and mobile data, captions, chapters, sound tracks, speed, single frames, repeat and sleep timer
- **Small player** that rests in any corner, changes its size and closes with a quick swipe down
- **In the background:** Picture in Picture, sound only or a pause, as you like, with AirPlay and controls on the lock screen
- **SponsorBlock and DeArrow** with the settings of your profile
- **Downloads** that play without a connection. The watched position reaches the server later
- **Show later:** puts a video off to noon, the evening, the weekend or any time, with an optional reminder
- **Links:** opens YouTube links from the share sheet, the clipboard and Safari
- **iPad:** sidebar with every page, suggestions beside the video, lists in columns and keys for a keyboard
- **Your look:** order of the tab bar, accent color and app icon
- **Apple TV:** an app of its own for the remote, see below
- English and German

## Apple TV

<p align="center"><img src="docs/images/apple-tv.jpg" alt="A channel on the Apple TV" width="85%" /></p>

The video in focus fills the upper part of the screen, with its title and the time that is left. Below it are rows for started and planned videos and the last days, and a slim rail on the left leads to search, subscriptions, library and settings. A long press on a video opens its menu. The player is the one of the system, with quality, sound track, captions, chapters, suggestions, SponsorBlock and the next video.

> [!NOTE]
> Most of it was tried in the simulator only. On a real Apple TV, opening "Accent color" in the settings ends in a black page, see the [open points](OPEN.md).

To sign in, scan the picture on the television with your phone. Videos can be downloaded, from the menu or in the player, and watched without a connection. An Apple TV gives apps no lasting storage, so the system may delete them when space runs out. Comments and most settings stay on the phone, and Shorts play like other videos.

## Requirements

- iPhone or iPad with iOS 26.1, or Apple TV with tvOS 26.1, or newer
- A [YT Zero](https://github.com/Pelski/ytzero) server of version 2026.12.13 or newer that the iPhone can reach. Its developer has [stepped back](https://github.com/Pelski/ytzero/issues/240) and only publishes occasional releases with fixes
- For 1440p and 2160p a device that decodes AV1, because the server streams them only in that format: iPhone 15 Pro, iPad Pro with M4, iPad Air with M3, iPad mini with A17 Pro, Apple TV 4K of the 4th generation, or newer. All others stream up to 1080p

## Getting started

There is no version in the App Store. Either install a finished file or build the app yourself. Both ways need the address of your server at the first start, and the usual login of the server opens inside the app to confirm the code there.

### Install a finished file

The [releases](https://github.com/Rdiger-36/GiggleTube/releases) hold `GiggleTube` for iPhone and iPad and `GiggleTubeTV` for Apple TV. The files are not signed, so a tool such as [Sideloadly](https://sideloadly.io), [AltStore](https://altstore.io) or [SideStore](https://sidestore.io) has to sign them with your own Apple account.

- With a free account the app runs for 7 days and then has to be signed again. Your data stays.
- Apple limits the number of app ids of a free account. GiggleTube uses three: the app, the share sheet and the Safari extension. Some tools can leave the extensions out.
- Syncing the settings over iCloud needs a paid developer account.

### Build it yourself

This needs a Mac with Xcode:

```bash
git clone https://github.com/Rdiger-36/GiggleTube.git
cd GiggleTube
open GiggleTube.xcodeproj
```

1. Name your team in `Config/Signing.xcconfig`, see [Running it on an iPhone](docs/development.md#running-it-on-an-iphone).
2. Choose your device in Xcode and run the scheme `GiggleTube`, or `GiggleTubeTV` for an Apple TV.

## Opening YouTube links

iOS hands links to youtube.com only to the app of YouTube itself. These ways lead into GiggleTube:

| From | How |
|---|---|
| Any app or browser | share the link and choose GiggleTube |
| Any app or browser | copy the link and open GiggleTube, which then offers to open it |
| Safari | switch on the extension under Settings, YouTube links |
| Shortcuts and other apps | `giggletube://watch?v=VIDEO_ID` |

## What leaves the iPhone

The app collects no data. It connects only to these:

| Target | When |
|---|---|
| Your server | always. It finds the videos and passes on streams and pictures, so the iPhone never talks to YouTube |
| Your iCloud account | only when you sync the settings of the app, without server address and sign-in |
| `sponsor.ajay.app` | only with SponsorBlock switched on, with a shortened hash of the video id |

Your server asks YouTube for what you open and search. With Discover switched on, it also searches there for words from the titles you watched and liked and from your tags and subscriptions, so YouTube sees these words. Discover is off until you switch it on.

The access token lies in the keychain of the iPhone. Pages you open yourself, such as links in a description, are not covered by this.

## Documentation

| Page | Content |
|---|---|
| [Development](docs/development.md) | local server, simulator, own iPhone, tests |
| [Open points](OPEN.md) | known gaps, what is not verified yet, intended behaviour |
| [Changelog](CHANGELOG.md) | what changed |
| [AGENTS.md](AGENTS.md) | structure and rules of the code |

## Feedback

Found a bug or missing something? [Let me know](https://github.com/Rdiger-36/GiggleTube/issues). The [open points](OPEN.md) list what is known.

## Made with Claude

The code, the tests and the texts of GiggleTube are written with the help of [Claude](https://claude.com), an AI by Anthropic. I decide what gets built, try it on my own devices and am responsible for the result.

## License

Copyright © 2026 Niklas Ratka, licensed under the [GPL-3.0](LICENSE).

The pictures show videos of NASA and *Big Buck Bunny*, © Blender Foundation, [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/).

## Special thanks

To [YT Zero](https://github.com/Pelski/ytzero) by [Mateusz Pełka](https://github.com/Pelski). Without this server there would be no GiggleTube: it collects the videos, plays them and keeps the history.

Segments to skip come from [SponsorBlock](https://sponsor.ajay.app), better titles and pictures from [DeArrow](https://dearrow.ajay.app), both by Ajay Ramachandran and used under [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/).

## Support me

<a href="https://ko-fi.com/rdiger36"><img src="https://storage.ko-fi.com/cdn/kofi2.png?v=3" alt="Buy Me a Coffee at ko-fi.com" height="36" /></a>

A big thank you to all my [supporters](https://github.com/Rdiger-36/Rdiger-36/blob/main/SUPPORTERS.md)!
