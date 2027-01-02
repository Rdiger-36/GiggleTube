# Open points

## Bugs

- Apple TV: on a real device (tvOS 27.2.1) opening "Accent color" in the settings ends in a black page, and the settings cannot be used afterwards. In the simulator (tvOS 27.3) the same page works, also with a color synced from the iPhone that the list does not offer. Next to try: selections as a menu instead of a page of their own, and the log of the device

## Not verified yet

- Real iPhone: Picture in Picture (the simulator has none), AirPlay, lock screen controls, headphones
- Pairing through Authelia and playback through a reverse proxy
- 1440p and 2160p. The simulator has no AV1 decoder
- Choice of the sound track, for lack of a test video with several
- Full screen gesture on a real iPhone, also while the phone is held sideways
- Apple TV: the choices for what follows a video were only built, not tried
- Downloads on a real iPhone while the app is closed, and over mobile data
- iPad: small windows beside other apps, and the keys on a real keyboard
- Apple TV: everything on a real device, such as swiping on the remote, 2160p and sound over a receiver. In the simulator the menu of a long press, captions, the choice of quality and sound track, and the change to the next video at the end were not tried
- Database backends other than SQLite

## Missing

- YouTube links cannot open the app directly. iOS reserves youtube.com for the app of its owner, so other apps need the share sheet or Safari with the extension
- Times the server has no word for, such as noon, are only known to the device that set them. The web interface shows the closest earlier word
- The server reads comments with yt-dlp, which takes two to three seconds before the first one. It cannot continue a list, so every further step reads all of it again
- The server lists at most 20 started videos
- Lists of the server only name the channel that published a video, not the others of a collaboration. The app adds them for videos it has seen in the search or in Discover, or that were opened. The server tells them for one video at a time and asks YouTube for each. The Apple TV does not show them
- The end cards a channel sets at YouTube. The server does not know them, so the app shows its own suggestions. The Apple TV has none
- The server knows no views of many older videos, so lists show none. The app only asks for them when a video is opened, otherwise a list would cost a request to YouTube for each of them
- Random and oldest first look at the newest 2000 videos
- Reminders are planned whenever the app starts or a video is put off, so changes in the web interface arrive at the next start
- Stable volume and voice boost of the web player. iOS does not let an app process the sound of a stream
- Captions in Picture in Picture and in the small player
- Settings of the server for login, logs, backups, notifications, tags and single channels. The app links to the web interface
- Apple TV: Shorts in a view of their own and comments are left out on purpose. Missing are playlists and tags to edit, reminders
- Live chat and the social area, although their plugins can be switched on
- Apple TV: no page for Discover. It can only follow a video there, once the switch arrived from the iPhone by sync
- Apple TV: no queue and no way to turn a video or a channel down. Both belong to the device and do not sync
- The age of a video in the search and in Discover is rounded, because the search of YouTube tells no date. It is exact once the video was opened
- Notifications
- Votes in polls and comments of posts, which need an account at YouTube
- Bonjour discovery of the server

## Known behaviour

- The first opening of a video takes the server two to three seconds, because it has to ask YouTube. Only the video that follows by itself is prepared ahead, so there are no extra requests.
- The server part of a download only goes on in the app while it is open. The copy to the phone also runs while it is closed.
- Downloads belong to the device, not to the profile. All profiles on it see them, and disconnecting deletes them.
- Downloads without H.264 have to be converted by the server first, which can take longer than the download itself.
- The first start of a live stream can take more than ten seconds while the server prepares it. The app retries once.
- Search suggestions stay empty until the plugin for them is enabled, which the settings of the app can do.
- Discover costs the server four searches on YouTube for each load, once a day or when the user asks for others. The plugin of the server for recommendations only ranks what it already has, so the app does not use it.
- The endpoints are internal to YT Zero and can change with a server update.
