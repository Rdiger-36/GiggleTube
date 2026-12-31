# Open points

## Not verified yet

- Real iPhone: Picture in Picture (the simulator has none), AirPlay, lock screen controls, headphones
- Pairing through Authelia and playback through a reverse proxy
- 1440p and 2160p. The simulator has no AV1 decoder
- Choice of the sound track, for lack of a test video with several
- iPad layout, also with the floating player
- Database backends other than SQLite

## Missing

- Offline downloads
- YouTube links cannot open the app directly. iOS reserves youtube.com for the app of its owner, so other apps need the share sheet or Safari with the extension
- Times the server has no word for, such as noon, are only known to the device that set them. The web interface shows the closest earlier word
- The server reads comments with yt-dlp, which takes two to three seconds before the first one. It cannot continue a list, so every further step reads all of it again
- The server lists at most 20 started videos
- Random and oldest first look at the newest 2000 videos
- Reminders are planned whenever the app starts or a video is put off, so changes in the web interface arrive at the next start
- Stable volume and voice boost of the web player. iOS does not let an app process the sound of a stream
- Captions in Picture in Picture and in the small player
- Settings of the server for login, logs, backups, notifications, tags and single channels. The app links to the web interface
- Live chat, recommendations and the social area, although their plugins can be switched on
- Notifications, playlists from channels, posts
- Bonjour discovery of the server

## Known behaviour

- The first start of a live stream can take more than ten seconds while the server prepares it. The app retries once.
- Search suggestions stay empty until the plugin for them is enabled, which the settings of the app can do.
- The endpoints are internal to YT Zero and can change with a server update.
