# YT Zero for iPhone

SwiftUI app, no third party packages. Xcode picks up new files in `YTZero/` and `YTZeroTests/` by itself.

| Path | Role |
|---|---|
| `YTZero/App` | Entry point, session, tabs |
| `YTZero/API` | Client, models, address handling, keychain, SponsorBlock |
| `YTZero/Player` | `PlayerModel` owns the only main `AVPlayer`; views never touch it |
| `YTZero/Views`, `YTZero/Components` | Screens and shared parts |
| `dev` | Local server and simulator scripts |

## Invariants

- One `PlayerLayerView` exists for the main player and moves between mini and full player. Picture in Picture is bound to its layer.
- `PlayerScreen` flies the running picture into the frame `FloatingPlayer.frame` names and only then hands over. Leave the player with `PlayerModel.collapse()`, never by switching `isExpanded` off.
- The search is a page (`Route.search`), not a tab. `RootView.stack` puts its button on every page, so a page never adds one itself.
- The system unfolds a minimized tab bar without a transition. `UITabBarController.unfold()` animates it and only runs while `isFolded`.
- `ScrollDirection` moves both bars. Only the root page of a tab hides its navigation bar, because without one the swipe back stops working.
- Colors of buttons and progress come from `.tint`, never from `Color.accentColor`, because the user chooses them (`Accent`).
- The start page loads once and then only on request: a pull, a second tap on its entry, or a changed filter. Coming back to it must not load it again.
- App icons are drawn by `dev/icons.swift`. A new color belongs there and into `AppIcon.colors`.
- Settings of a profile change through `Session.set` only. It shows them at once, sends one request after the other and takes refused ones back.
- Settings are ordered by topic. In a `SettingsPage` the settings of the device come first under a `DeviceHeader`, those of the profile follow.
- `LeavingAction` decides about the background. The layer keeps the player, `audiovisualBackgroundPlaybackPolicy` does the rest. A controller for Picture in Picture may only exist while it is wanted, because iOS starts it for a large player no matter what the automatic flag says. The iPad simulator can show this.
- `Preferences` reads settings, views never compare raw values themselves. Settings of the device live in `DeviceSetting` and `QualityPreference`.
- `Arrangement` sorts and filters on the device, because the server only knows newest first.
- `Later` holds free times beside the word the server stores. The free time only counts while both words match.
- Never ask YouTube ahead for videos that may not be watched. `PlayerModel.warmNext` only prepares the one that follows by itself.
- `Downloads` lets the server load first and then copies the file in a background session. Switching downloads on also switches off `download_scheduled`, otherwise the server loads every planned video.
- `LocalStore` holds what the last start showed. It belongs to the profile and is cleared with it.
- `Shared` belongs to the app and to `ShareExtension`. The bundle ids of both extensions derive from the one of the app.
- Delegate calls for notifications must stay on the main actor, UIKit crashes otherwise.
- `SidewaysPan` may only run together with scroll views. Next to other gestures a swipe would also press the card under it.
- `APIClient.streamURL` accepts streams from the paired origin only.
- Pictures always go through `/api/img`. Never load from Google directly.
- The token lives in the keychain only. Never log it.
- Types default to the main actor. Closures the system calls on other queues must be `nonisolated` or `@Sendable`.

## Rules

- Code, comments and commits in English, Conventional Commits, a doc comment on every function.
- No dash as punctuation. Every visible text goes into `Localizable.xcstrings` with German.
- Branch before changing `main`. Known gaps go to `OPEN.md`.
