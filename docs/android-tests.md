# Automated tests for Android

What each feature of the Android app has as a test, what has none and why, and how to write one. [`android-build.md`](android-build.md) says how the app is made. [`testing.md`](testing.md) has the other platforms, and says when to run what.

## Run them

```sh
tools/android/build.sh
```

It runs the 54 unit tests and lint, and builds the debug app. It needs no device.

```sh
tools/tests/android.py emulator-5554 ~/Desktop/android-pictures
```

It installs the debug app and plays it on the device with that serial (`adb devices`). The screenshots come to the folder. **It removes the app's data on that device first**, with the saves in it. Add the names of parts to run only those.

```sh
tools/tests/android_game.sh emulator-5554
```

It runs the nine checks of `run.sh` on the device: the same C code, built by the NDK, on Android's own C library. `fog.py` leaves out its look at the save file there. Run `tools/tests/run.sh` first, because it makes the game folder. Add the names of checks to run only those, such as `lockon.py`.

To save time, give each of two emulators half of the parts. The parts need nothing from each other.

`APK=release tools/tests/android.py <serial> <folder>` takes the small app for players. That works only on an emulator with `adb root`, because Android lets nobody else read the files of such an app. The part `music` needs the debug app.

## The device

- **An emulator** with Android 10 or later. These steps make the one that the tests ran on, with Android 16 (a large download). `$ANDROID_HOME` is the folder of the SDK:

  ```sh
  sdkmanager emulator "system-images;android-36;google_apis;arm64-v8a"
  ```

  ```sh
  avdmanager create avd -n zelda3 -d pixel_9 -k "system-images;android-36;google_apis;arm64-v8a"
  ```

  ```sh
  "$ANDROID_HOME/emulator/emulator" -avd zelda3 -port 5554 -no-window -no-audio
  ```

  Its serial is then `emulator-5554`. Add `-vsync-rate 120` for a fast display.
- **A phone** works too. It must be unlocked, and nobody may touch it. Leave out `window`, which changes the display. The other parts change no setting of the phone.
- Do not run it beside a build or `run.sh`. A busy emulator drops its connection, and a check then fails for no reason of the code.

## The parts of `android.py`

| Part | What it proves |
|---|---|
| `setup` | A wrong file gets a message. The right ROM gives the Mac's game data, byte for byte, and the launcher's first settings. The app saves when it leaves the screen, and goes on in the same process |
| `play` | The on-screen controls move Link. The gear opens the settings. A track and a sprite come from Android's file picker, and the game uses them |
| `pages` | Each page of the settings changes one value in the file. The reset, and a file that cannot be written |
| `battery` | Save and quit, then a cold start plays the file. An update of the app keeps the files |
| `sync` | The sync folder: saves, sprites and music, both ways. A newer save arrives during the game. The second setup. Android's bars are gone after the pickers |
| `speed` | 60 frames a second, on a faster display too |
| `sound` | The game's sound and a track of each form, read in Android's mixer. No sound from the background |
| `pad` | An Xbox and a Switch controller, before and during the game: stick, D-pad, buttons, a trigger, the vibration, the Controller Buttons page |
| `music` | The download from a server on this Mac: a lost connection, a stop, the end of the app, cellular data only. Whole and broken zips |
| `motor` | The phone's own motor runs only with no controller, and only while the setting is on |
| `window` | Other shapes of the screen while the game runs, and a camera at its side. For an emulator |
| `lock` | The on-screen L toggles the lock-on, and L on a keyboard follows the setting (Hold) |
| `M1`, `M2`... | The modern features: the scenes of `android_scenes.py`, by their rows in `parity.md`. `C1` and `C2` are the zoom keys and a room |

At the end, every run checks that nothing crashed.

`android_scenes.py <folder>` makes the pictures of the same scenes on the Mac, so you can compare.

## The unit tests

In `android/app/src/test`. They run on the Mac, with no Android.

| File | Tests | What it proves |
|---|---|---|
| `SettingsTest.kt` | 12 | The settings file equals the launcher's, byte for byte. The styles, the needs of a feature, the reset |
| `IniDocumentTest.kt` | 8 | The file keeps its comments, spaces and line ends |
| `FolderSyncTest.kt` | 8 | The rule of the sync: the newer file wins, the old one is kept |
| `MusicDownloadTest.kt` | 8 | The download goes on after a stop or a lost connection. Bad zips |
| `PadLayoutTest.kt` | 7 | The on-screen controls: no button on another, eight directions, a thumb that rolls |
| `PlayerFilesTest.kt` | 6 | The names and the forms of tracks and sprites |
| `SetupTest.kt` | 3 | A wrong ROM, a ROM with a copier header, the right one |
| `TouchControlsTest.kt` | 1 | Only a tablet starts with no controls on the screen |

## The table

"Row" is the row in [`parity.md`](parity.md), which also names the pictures.

| Row | Feature | Unit test | Part of `android.py` |
|---|---|---|---|
| X1 | It builds with `-Werror` | `tools/android/build.sh` | – |
| X2 | The game's rules | – | `android_game.sh` |
| X3 | The game data equals the Mac's | – | `setup` |
| X4 | The small app for players | – | every part, with `APK=release` |
| X5 | The icon | lint | – |
| X6 | An update keeps the player's files | – | `battery` |
| S1–S4 | The setup and the first settings | `SetupTest`, `SettingsTest` | `setup` |
| S5 | A second setup | – | `sync` |
| T1 | The gear, Back and the start menu open the settings | – | `setup`, `play`, `pages` |
| T2 | After a change the game goes on in the same process | – | `setup`, `pages` |
| T3, T4 | The styles, and a feature that misses what it needs | `SettingsTest` | `setup` |
| T5–T8 | General, Graphics, Sound, Features | – | `pages` |
| T10–T12 | Controller buttons, a Switch controller's letters, Test Vibration | `SettingsTest` | `pad` |
| T13 | The help texts | – | the pictures of `pages`: only your eyes check them |
| T14, T15 | The reset. The file keeps its form | `SettingsTest`, `IniDocumentTest` | `pages`, `pad` |
| T16, T17 | A sprite and a track | `PlayerFilesTest` | `play` |
| T19 | A file that cannot be written | `SettingsTest` | `pages` |
| T20 | The music from the web and from a zip | `MusicDownloadTest` | `music` |
| C1 | A keyboard | – | every scene, `C1` |
| C2–C4 | Controllers and their vibration | – | `pad` |
| C5–C7 | The on-screen controls and the gear | `PadLayoutTest`, `TouchControlsTest` | `play`, `pad`; `lock` for L |
| C8 | The phone's own motor | – | `motor` |
| P1 | The game draws | – | every part |
| P4, P5 | The camera's side, and another shape of the screen | – | `window` |
| P6–P8 | Speed, sound, music tracks | – | `speed`, `sound` |
| P9 | The game stands still and saves in the background | – | `setup`, `sound` |
| P10 | The CRT filters | – | `P10` |
| M1–M18 | The modern features | – | `M1` to `M17`: M4 is in `M9`, M5 in `M2`, M18 in `M17` |
| M20 | The fog of war | `FolderSyncTest`: its file syncs | `M20`; its rules: `fog.py` in `android_game.sh` |
| Y1, Y2 | The battery save. A save from the Mac | – | `battery`, every scene |
| Y3–Y6 | The sync folder | `FolderSyncTest` | `sync` |

Not on Android: the Keyboard page (T9), a shader (T18), windows (P2), OpenGL (P3) and the companion API (M19). `parity.md` says why.

## What has no test, and why

- **A real controller, and vibration in a hand.** The device plays the controllers itself (`uinput`), and the test stops at the motor's pulse.
- **A real fold and a real tablet.** An emulator takes their shapes.
- **Another app beside the game.** Checked by hand on 2026-12-25.
- **A real cloud folder**, such as Google Drive. The test uses a folder of the device.
- **The page of the music, and its whole pack.** The test uses a server on this Mac.
- **The icon of a themed home screen.**
- **An update between two signed releases.** The test installs the same app again.
- **Lines of code.** No tool counts them here, as `apple.py` does for the Apple apps.

## Write a test

1. **Logic** goes in a class with no Android in it, with a unit test in `android/app/src/test`. `FolderSync` and `IniDocument` are examples.
2. **A modern feature** is a scene in `android_scenes.py`: a save, the options of the runner before it, the keys, the pictures, and a check of the RAM. Windows and Linux then play it too, so run it there as well.
3. **The app itself** gets a `check("what is true", ...)` in a part of `android.py`. Put it in the part that already has the right state. A new part needs its name in the list at the top.
4. See it fail first. Then write the code, look at the picture, and change the tables above and the row in `parity.md`.

What helps:

- `wait(lambda: ...)` asks again until a thing is true. Never write a fixed pause for something that you can ask for.
- `own("ls saves")` runs a command as the app, in its folder.
- A press needs a length. Down and up in the same frame are lost.
- SDL2 looks for new controllers every 3 seconds, and takes the first value of a stick as its rest.
- Keys come from `uinput`, because `input keyevent --duration` needs a newer Android than 14.
- `ALONE` in `android_scenes.py` takes the enemies away. One soldier that pushes Link breaks a scene.
