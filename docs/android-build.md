# The Android app

The game for Android phones, tablets and folds, Android 10 and later. `android/` holds the app: Kotlin with Jetpack Compose around the C game and SDL2. What works, with the evidence, is in `parity.md`.

## Build it

1. A JDK 17: `brew install openjdk@17`.
2. The Android SDK with `platforms;android-37`, `build-tools`, `platform-tools` and `ndk;28.2.13676358`. The scripts look in `/opt/homebrew/share/android-commandlinetools`; set `ANDROID_HOME` for another place.
3. `tools/android/build.sh` runs the unit tests and lint, and builds the debug app. `tools/android/build.sh assembleRelease` builds the small one (9 MB). The apps are in `build/android/app/outputs/apk/`.

### The download for players

1. Once only, the owner of the app runs `tools/android/make-key.sh`. It makes the signing key `~/.config/zelda3/android-key.p12` and puts its password in the login keychain, as "zelda3 Android key". Keep a copy of both in a password manager. Android accepts an update only with the same key.
2. Raise `versionCode` and `versionName` in `android/app/build.gradle.kts`. The Linux downloads take their version from there too.
3. `tools/android/release.sh` runs the unit tests and lint, signs the app, and makes `build/android/zelda3-<version>-android-universal.apk`. It stops when the app names a folder of the build Mac.

`build.sh assembleRelease` with no key signs with the debug key of this Mac. Such an app is for your own phone. Never publish it. The app of `release.sh` cannot install over it: remove the old one first, which also removes its saves.

The app holds no ROM and no game data. The player chooses the ROM at the first start.

## How it is made

- `GameActivity.kt` is SDL2's activity with the on-screen controls (`ControlsView.kt`, `PadLayout.kt`) and the gear above the game. `host.c` is the other half: the functions of `Host.h` that `src/main.c` asks for.
- SDL2 runs the game on a thread of its own. The setup and the settings are activities. The game's thread waits in `showScreen` until the player closes them, so the game stands still.
- After a changed setting the game starts again in the same process, from its autosave. The iPad app does the same.
- `SettingsData.kt` is made from the launcher's list by `tools/settings/export.sh`. Never edit it by hand.
- `GameActivity` hides Android's bars, and SDL2 knows of no full-screen window there. SDL2 shows the bars for a moment after each pause of a full-screen window. After the folder picker they often stayed over the game, where they take the touches of the gear.
- SDL2 plays no controller vibration on Android, so `Rumble.kt` does. While no controller is connected, the phone itself vibrates.
- `MusicDownload.kt` downloads the orchestral music, or takes it from a zip. The rules are those of the Apple apps (`MusicDownload.swift`). A track of the player's own ends the download. It uses no cellular data: a download that waits for Wi-Fi goes on when the player comes back to the game. The page of the music gives a phone's browser a button with no link to the file, so the app asks with a name of its own. The debug app reads another page from `files/music-page.txt`: every check sets it, so no check asks the real one.
- Android makes a new activity after some changes, such as new system colors. SDL2 cannot go on in it. So the app starts itself again, and the game goes on from its save.

## The player's files

The game's folder is the app's own folder (`filesDir`), which no other app can open. An update keeps it. Android removes it with the app.

`FolderSync.kt` keeps `saves`, `sprites` and, while Orchestral Music is on, `msu` the same as in a folder that the player chooses in the settings. An app such as Syncthing carries that folder to the other devices. The rule is the one of `icloud-saves.md`, with these differences:

- Android does not let an app choose the date of a file in such a folder. So after a copy the game's file takes the date of the other one.
- When the chosen folder already has saves, the app asks which ones to keep. This device just saved, so by the dates its own would always win.
- A file gets its name when its copy is complete, because Android can end the app at any moment.
- The app syncs at the start (the game waits up to 10 seconds), when it leaves the screen, when it comes back, and every 20 seconds while it is in front. A newer save loads at once.

## Test it

- `tools/android/build.sh`: unit tests and lint, no device.
- `tools/tests/android.py`: the app on an emulator or a phone (`android-tests.md`). It removes the app's data there. On a phone, leave out `window`, which changes the display. The other parts change no setting of the phone.
- `tools/tests/android_game.sh`: the checks of the game's rules, on the device.
- An emulator with a fast display: start it with `-vsync-rate 120`.

What we found on the way:

- `input keyevent --duration` and `input keycombination -t` need a newer Android than 14. `uinput -` plays a keyboard or a controller on every one, and `adb` needs no root for it.
- A press with no length is lost: down and up come in the same frame.
- SDL2 takes the first value of a stick as its place at rest, and it looks for new controllers every 3 seconds.
- Android 15 and later hold a game at 60 frames a second. Older ones do not, and the game's own delay does it there.
- Android gives the app a 4:3 window on a wide upright screen, so an unfolded phone has bars above and below.

## Not checked

- A real controller, and vibration in the hand.
- A real fold and a real tablet.
- The whole pack of the music from its real page.
