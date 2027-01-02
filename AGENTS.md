# GiggleTube for iPhone, iPad and Apple TV

The app is called GiggleTube, YT Zero is the server it talks to. Links use `giggletube://`, the old `ytzero://` is still accepted for existing shortcuts.

SwiftUI app, no third party packages. Xcode picks up new files in the folders of the table by itself.

| Path | Role |
|---|---|
| `GiggleTube/App` | iPhone and iPad: entry point, tabs, downloads |
| `Core` | Shared by all apps: session, settings, lists, pictures, captions, all texts |
| `Core/API` | Client, models, address handling, keychain, SponsorBlock |
| `GiggleTube/Player` | `PlayerModel` owns the only main `AVPlayer`; views never touch it |
| `GiggleTube/Views`, `GiggleTube/Components` | Screens and their parts |
| `GiggleTubeTV` | Apple TV: pages for the remote, `TVPlayer` on top of the player of the system. `TVStage.swift` holds the look: stage, ring and pills |
| `ShareExtension`, `SafariExtension`, `Shared` | Ways for links into the app and what they have in common |
| `dev` | Scripts for the local server, simulators, icons and releases |
| `docs` | Development, pictures and their sources |
| `.github` | Tests, release note categories, Dependabot, issue templates |

## Invariants

- `Core` has to build for tvOS too. What only the phone has stays in `GiggleTube`, or behind `#if os(iOS)`.
- A file name may exist only once per app, also across folders. The build stops otherwise.
- An iPad shows every page in its sidebar. On a wide screen the suggestions stand beside the video (`RelatedColumn`).
- One `PlayerLayerView` exists for the main player and moves between mini and full player. Picture in Picture is bound to its layer.
- `PlayerScreen` flies the running picture into the frame `FloatingPlayer.frame` names and only then hands over. Leave the player with `PlayerModel.collapse()`, never by switching `isExpanded` off.
- Full screen on a phone: the system draws the rotation outside of the app and it cannot be switched off. `PlayerScreen.hold` keeps the picture at its spot of the screen when the layout flips and lets it glide meanwhile. Turn only through `AppDelegate.turn(to:)`, otherwise a cross fade shows the picture twice. The picture gets its full size from plain numbers, because `ignoresSafeArea` forgets edges while it is scaled.
- Full screen on an iPad: the page stands still until the finger lets go, then `hold` lets the picture glide, the same way as on a phone. Going up it grows from its lower edge, going down it stays under the finger in full size.
- `UpNext` decides what follows a video, for both apps. Player models never sort by themselves.
- `PlayerModel.queue` comes before everything `UpNext` finds. Turn videos and channels down through `PlayerModel.reject`, so that the running countdown and the list follow.
- `Discover` only runs after the user has switched it on, because words from the history go to YouTube. It searches on request or once a day, never in passing.
- The search is a page (`Route.search`), not a tab. `RootView.stack` puts its button on every page, so a page never adds one itself.
- The system unfolds a minimized tab bar without a transition. `UITabBarController.unfold()` animates it and only runs while `isFolded`.
- `ScrollDirection` moves both bars. Only the root page of a tab hides its navigation bar, because without one the swipe back stops working.
- Colors of buttons and progress come from `.tint`, never from `Color.accentColor`, because the user chooses them (`Accent`).
- The start page loads once and then only on request: a pull, a second tap on its entry, or a changed filter. Coming back to it must not load it again. The load at the start never moves what is on the screen: `VideoPager.hold` keeps it, new videos wait behind a button.
- Apple TV: the open rail covers the first cards, so the system finds no way out of it. `railExits` and `TVStageModel.enter()` hand the focus over. New cards need the modifier `TVStaged`.
- Apple TV: downloads lie in the cache folder, because tvOS allows nothing else. Every start has to expect that files are gone.
- A new setting that belongs to the device also goes into `SettingsSync.keys`, unless it makes no sense elsewhere.
- App icons are drawn by `dev/icons.swift`, those of the Apple TV by `dev/tv-icons.swift`. A new color belongs there and into `AppIcon.colors`.
- Settings of a profile change through `Session.set` only. It shows them at once, sends one request after the other and takes refused ones back.
- Settings are ordered by topic. In a `SettingsPage` the settings of the device come first under a `DeviceHeader`, those of the profile follow.
- `LeavingAction` decides about the background. The layer keeps the player, `audiovisualBackgroundPlaybackPolicy` does the rest. A controller for Picture in Picture may only exist while it is wanted, because iOS starts it for a large player no matter what the automatic flag says. The iPad simulator can show this.
- `Preferences` reads settings, views never compare raw values themselves. Settings of the device live in `DeviceSetting` and `QualityPreference`.
- `Arrangement` sorts and filters on the device, because the server only knows newest first.
- `Later` holds free times beside the word the server stores. The free time only counts while both words match.
- Never ask YouTube ahead for videos that may not be watched. `PlayerModel.warmNext` only prepares the one that follows by itself.
- `Downloads` lets the server load first and then copies the file in a background session. Switching downloads on also switches off `download_scheduled`, otherwise the server loads every planned video.
- `Collaborations` learns who made a video together from what the app loads anyway. Lists never ask for it.
- `LocalStore` holds what the last start showed. It belongs to the profile and is cleared with it.
- `Shared` belongs to the app and to `ShareExtension`. The bundle ids of both extensions derive from the one of the app.
- Delegate calls for notifications must stay on the main actor, UIKit crashes otherwise.
- `SidewaysPan` may only run together with scroll views. Next to other gestures a swipe would also press the card under it.
- `APIClient.streamURL` accepts streams from the paired origin only.
- Pictures always go through `/api/img`. Never load from Google directly.
- The token lives in the keychain only. Never log it.
- Types default to the main actor. Closures the system calls on other queues must be `nonisolated` or `@Sendable`.

## Coding rules

### Language

- Identifiers, comments, commit messages and PR descriptions are written in English.
- Every visible text goes into `Localizable.xcstrings` with a German translation. `dev/check-strings.py` names what is missing.

### Doc comments

- Every function gets a doc comment (`///`) that says what it does, one line where that is enough.
- Inline comments only when the why is not obvious: a hidden constraint, a workaround, a quirk of iOS.

### Punctuation

Never use a dash as punctuation, neither the em dash nor the en dash nor a standalone hyphen. This covers visible texts, comments, documents, commit messages and pull requests. Rephrase, or use a comma, colon or full stop. Ranges are written with "to". Hyphens inside words and as list markers are fine.

### Git

- Create a new branch before making changes when the current branch is `main`. Name it after everything it ends up holding.
- Commit messages follow Conventional Commits. Commits carry the repository owner as the only author: no `Co-Authored-By` lines and no generated-by notes, in commits and in pull requests.
- Never open a pull request on your own. Each one needs an explicit go-ahead.
- Every pull request carries a label before it is merged, because the release notes are grouped by it: `enhancement`, `bug`, `deprecation`, `documentation` or `maintenance`. `ignore-for-release` leaves one out. `breaking` goes on top when users have to act.

### Scope

- Changes to the look of the app, and larger changes that touch many places, are discussed before they are made.
- Known gaps go to `OPEN.md`, changes a user notices to `CHANGELOG.md`.

## Working on this repo

- Set up, build and test: [docs/development.md](docs/development.md).
- The version is `MARKETING_VERSION` in the project, the same for both apps, both extensions and the tests. The build number is not stored: `dev/ipa.sh` counts the version tags.
- `dev/release.sh` tests, builds, tags and uploads a draft. Run it without `check` only when asked to.
- Pictures for the README show only freely usable videos, such as those of Blender and NASA. `docs/brand/build.sh` draws the banners.
- Never commit the address of a real server, a token or a team id.
