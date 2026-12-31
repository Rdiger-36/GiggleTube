# Open points

## Not verified yet

- Real iPhone: Picture in Picture (the simulator has none), AirPlay, lock screen controls, headphones
- Pairing through Authelia and playback through a reverse proxy
- iPad layout, also with the floating player
- Database backends other than SQLite

## Missing

- Offline downloads
- Subtitles and choice of the audio track
- DeArrow titles and pictures
- Notifications, playlists from channels, posts
- Bonjour discovery of the server
- Quality selection. The server offers one H.264 rendition per video

## Known behaviour

- The first start of a live stream can take more than ten seconds while the server prepares it. The app retries once.
- Search suggestions stay empty until the `search-suggest` plugin is enabled on the server.
- The endpoints are internal to YT Zero and can change with a server update.
