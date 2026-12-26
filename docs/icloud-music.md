# Orchestral music on every device

One switch, Orchestral Music, plays the recorded tracks of an MSU-1 music pack in place of the game's own music. The tracks come from the player's own iCloud when a pack is there. With none there, the switch downloads the Master Orchestral Set by JUD6MENT from the page where its maker put it. No app, and no server of ours, holds a pack: it is other people's music.

## For the player

Open Settings and turn on Orchestral Music, on the Mac, the iPhone, the iPad or the Apple TV. The tracks download while you play (553 MB, over Wi-Fi only).

- A pack that you have as a zip: Choose a Zip… below the switch (not on the Apple TV). It shows while the device has no tracks.
- A pack that you have as files on the Mac: put them in the game folder (`msu/alttp_msu-1.pcm`, and so on), then turn the switch on.
- Your Mac's pack on your other devices: in Zelda3 Launcher, turn on Share with iPad and Apple TV below the switch. The line there names the size: a pack uses that much of the iCloud storage. Keep the launcher open until the line says that the tracks are in your iCloud. The switch on the other devices then gets this pack.

Until a track is there, the game plays its own music. A track that arrives plays from the next change of the music, for example at a door.

- Off in the middle of a download stops it, and on goes on from there.
- Off keeps the downloaded tracks, so on again needs no download.
- Sharing off removes the tracks from iCloud. The devices keep what they have.

## The rules

- The pack in iCloud is the zone `Music` of the private CloudKit database: one `MusicFile` record for each file (the file, its size and its date), and one `MusicPack` record with the value of `EnableMSU`. That record goes last, so half a first upload is no pack.
- A file with the same size and date (to the second) does not go again, in both directions. So a stopped transfer goes on where it was: at the next open of the settings screen, and on the iPad and the Apple TV also at the next start of the app and when the game gets the focus.
- A device whose folder has tracks of the player's own gets nothing from iCloud, and no file there changes. A file from iCloud carries the mark "not in the backup", which tells the two apart. On the Apple TV every file counts as one from iCloud.
- The pack on the web comes only when iCloud has none and this device has no track. The tracks count as the player's own.
- The page makes a new link to the file for each visit, and the link ends after a time. So the app reads the page (the link of its button `downloadButton`) and takes the file in pieces of 8 MB. A lost connection or an ended link takes a new link and goes on after the last whole piece, five times with no piece between, one second apart. What is here stays in the temporary folder, also after the end of the app. The server gives no date and no tag for the file, so the system's own way to go on does not work.
- The app takes nothing else from the page: no cookies, no scripts, no ads. If MediaFire changes the page, the switch says that the page gives no file, and the zip still works.
- From a zip, only files named `<name>-<number>.pcm` or `.opuz` come out, under the names that `MSUPath` gives. All of them come, or none.
- Other devices follow the pack: a changed track comes again, and a track that left the pack goes.
- On sets `EnableMSU` to the pack's form (`true`, `deluxe`, `opuz` or `deluxe-opuz`) and `AudioFreq` to the rate of its files: 44100 for PCM, 48000 for Opus. Off sets only `EnableMSU`.

## The code

`launcher/Sources/LauncherCore/CloudMusic.swift`: `MusicFiles` (the files on this device), `GameCloud.putMusic` and `getMusic` (the transfer), and `CloudMusic` (the two switches and the text below them). `MusicDownload.swift`: `WebMusic` (the pack's page and the download), `MusicZip` (the zip), and `ChooseMusicZip` (the button, which both apps show). The screens are `BasicSettingsView.swift` (Mac) and `Settings.swift` (iPad, Apple TV). `hostSyncSaves` in `Host.swift` calls `CloudMusic.update` while the switch is on.

## Test it

- The logic: `swift test`, suite "Custom music". The download and the zip: suite "Music from the web or a zip", with a small web server in the test.
- The transfer, with the team-signed launcher, a scratch game folder and a zone of the test's own (never `Music`, which is the player's): `"launcher/build/Zelda3 Launcher.app/Contents/MacOS/Zelda3Launcher" --cloud-music on|off|share|unshare|look <game folder> <zone>` does what the switch does and prints the text below it. End with `--cloud-forget <zone>`.

## Checked (2026-12-23)

- The real iCloud in a test zone, with scratch folders as devices and tracks of 1 to 3 MB: the tracks arrive byte-equal and the settings change; a changed track is followed, and so is a removed one; a folder with a track of its own gets nothing and keeps its file; sharing off empties the zone. A file of 60 MB went and came back byte-equal with the build before the switch.
- The iPad simulator has no iCloud account, so a scratch build took the tracks from a folder with 3 seconds for each. The switch turned on and showed "Downloading track 1 of 8…". The app was stopped before the first track was there. After a new start all 8 tracks came with no touch, byte-equal, while the game ran.
- The switch on the Mac (snapshot), in the iPad simulator and in the Apple TV simulator.

## Checked (2026-12-25): the pack from the web

- MediaFire's real page and server: the page gives the link to a plain request of a program on the Mac, in the iPhone simulator and in the Apple TV simulator. Three pieces of 4 KB from the start, the middle and the end are equal to the same places in the zip that a browser downloads.
- The whole pack from MediaFire itself, in the iPhone simulator with the code of `3ee3dfc`: 553 MB in under two minutes, with the game running for most of it. All 35 tracks are byte-equal to the zip that a browser downloads, and no part of the download stayed on the device. The game opened a downloaded track at the next music change, with no new start.
- A scratch build with the page and that zip on a server on the Mac: all 35 tracks came in the iPhone and the Apple TV simulators, with the game behind the settings. On the iPhone the app was ended after 27 of 66 pieces; the next start took the last 39, and tracks 1, 20 and 35 are byte-equal.
- Choose a Zip… in the iPad simulator, with the zip in Files: all 35 tracks in a few seconds, tracks 1, 20 and 35 byte-equal, and the switch on.
- The switch and the text below it on the Mac (a snapshot of a build with no iCloud), in the iPhone simulator and in the Apple TV simulator.

## Not checked

- A download on a real iPhone, iPad or Apple TV.

## Known limits

- After a change to the pack on the Mac, turn sharing off and on again to send it. All tracks then go again.
- The Apple TV keeps the tracks in its cache folder, which tvOS can empty. They come again while the switch is on. The switch stays as it was (`docs/apple-tv-build.md`, "The settings last").
- Builds for other people need the record types `MusicFile` and `MusicPack` in CloudKit's Production schema (tracker, L-15).
