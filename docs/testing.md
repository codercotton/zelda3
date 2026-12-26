# Testing

How this project is tested, on every platform: what to run, when, what it proves, and what no test here can prove. Start on this page. Each platform has a page of its own with the details.

| Page | What it has |
|---|---|
| [`tools/tests/README.md`](../tools/tests/README.md) | The checks of the game's rules, which every platform runs, and how to write one |
| [`apple-tests.md`](apple-tests.md) | The Mac launcher, and the app on the iPhone, the iPhone Duo, the iPad and the Apple TV |
| [`pc-tests.md`](pc-tests.md) | Windows and Linux |
| [`android-tests.md`](android-tests.md) | Android |
| [`parity.md`](parity.md) | Each feature on Windows, Linux and Android, with the test and the picture that prove it |
| [`modern-tracker.md`](modern-tracker.md) | Each modern feature of the game, with its evidence |

## All the suites

| Suite | Command | Where it runs | Time |
|---|---|---|---|
| The game's rules | `tools/tests/run.sh` | This Mac, no window | 2 minutes |
| The launcher and the Apple apps | `tools/tests/apple.py` | This Mac and four simulators | 4 minutes |
| The launcher's code only | `cd launcher && swift test` | This Mac | 15 seconds |
| The parts for Windows and Linux | `tools/tests/pc.sh` | This Mac, no window | 20 seconds |
| Windows: the parts | `tools/tests/windows.sh pc` | The Windows machine | 20 seconds |
| Windows: the game's rules | `tools/tests/windows.sh game` | The Windows machine | 2.5 minutes; 15 for all plays (`game 1`) |
| Windows: the download, played | `tools/tests/windows.sh scenes <folder>` | The Windows machine | 6 minutes |
| Windows: the launcher, played | `tools/tests/windows.sh launcher <folder>` | The Windows machine | 4 minutes; 2.5 with `PACKAGE=old` |
| Linux: the parts | `tools/tests/linux.sh pc` | The Linux machine, both processors | 1.5 minutes |
| Linux: the game's rules | `tools/tests/linux.sh game` | The Linux machine, both processors | 13 minutes |
| Linux: the download, played | `KIND=x64 tools/tests/linux.sh scenes <folder>` | The Linux machine, one processor | 6 minutes |
| Linux: the launcher, played | `KIND=x64 tools/tests/linux.sh launcher <folder>` | The Linux machine, one processor | 1.5 minutes |
| As RecompLauncher starts it | `tools/tests/linux.sh recomp`, `tools/tests/windows.sh recomp` | The two machines | 5 and 20 seconds |
| Android: unit tests and lint | `tools/android/build.sh` | This Mac | 5 seconds; some minutes the first time |
| Android: the app, played | `tools/tests/android.py <serial> <folder>` | An emulator or a phone | 2 minutes on two emulators, each with half of the parts |
| Android: the game's rules | `tools/tests/android_game.sh <serial>` | An emulator or a phone | 5 minutes |
| The settings list | `tools/settings/export.sh --check` | This Mac | 1 second |

The times are from an M-series Mac, with the builds of the run before.

Every suite starts by hand. There is no build server: the tests need the ROM, which may not leave this Mac, and the ones for Windows and Linux need Parallels Desktop.

A command ends with exit code 0 only when all is well. Each failure has a line that starts with `FAILED`.

## What to run after a change

Find the first row that fits. Before a commit, run its whole row.

| You changed | Run |
|---|---|
| `src/`, `snes/` or `third_party/` | `run.sh`, `pc.sh`, `apple.py` |
| A drawing path in `snes/` or `src/` | The same, and look at pictures of the classic game (tracker, "How to test") |
| `src/main.c`, or a file with `#ifdef` for a platform | The same, and the parts of that platform: `windows.sh pc`, `linux.sh pc`, or `android.py` |
| `pc/` | `pc.sh`, `windows.sh pc`, `linux.sh pc`, then the scenes of the rows that you changed |
| `pc/launcher/`, or `pc/pages.c` | `pc.sh`, then `windows.sh launcher` and `linux.sh launcher`, for both processors |
| `android/` | `tools/android/build.sh`, then the parts of `android.py` that you changed |
| `ios/` | `apple.py iphone duo ipad tv` |
| `launcher/` | `apple.py launcher mac`; for `Sources/LauncherCore` the whole `apple.py`, because every Apple app uses it |
| `SettingsSchema`, `ModernSchema` or `Presets` | `tools/settings/export.sh`, then `apple.py`, `pc.sh` and `tools/android/build.sh` |
| `src/extract*.c` or `assets/` | `run.sh`, and compare both data files byte for byte (`CLAUDE.md`, "The game") |
| A test, or `tools/tests/common.py` | The suites that use it. `android_scenes.py` serves Android, Windows and Linux |

After a change of a header, remove the objects first: `rm src/*.o && make`. The Makefile does not know the headers.

## Before a release

Run all of it, on the commit that you release:

1. `tools/tests/run.sh`, `tools/tests/pc.sh` and `tools/settings/export.sh --check`.
2. `tools/tests/apple.py`.
3. `tools/tests/windows.sh pc`, then `tools/tests/windows.sh game 1`, then `tools/tests/windows.sh scenes <folder>` and `launcher <folder>`.
4. `tools/tests/linux.sh package`, then `pc`, `game`, and the scenes and the launcher with `KIND=x64` and with `KIND=arm64`.
5. `tools/android/build.sh`, then `android.py` and `android_game.sh` on an emulator, and `APK=release tools/tests/android.py <serial> <folder>` for the release app.
6. Look at the pictures of 3, 4 and 5. A scene marked "picture" on the page of its platform has no other proof.
7. Do the checks by hand below.
8. Remove the ROM: `tools/tests/windows.sh clean` and `tools/tests/linux.sh clean`.

`scenes` plays the file that a player downloads, not the build folder. So make the package first, and give players that same file.

## What you need

Everything needs an Apple silicon Mac and your own US ROM as `zelda3.sfc` in the root folder of the repository. Run `make` once: it makes `zelda3_assets.dat`. Git ignores both files, and they stay out of every commit, package and upload.

| For | You need |
|---|---|
| The game's rules | Homebrew `sdl2` and Python 3 |
| Apple | Xcode 27 with the simulators for iOS and tvOS. The first run makes the four simulators. `swift test` alone needs `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer`; `apple.py` sets it by itself |
| `pc.sh` | `tools/macos/build-sdl2.sh`, once |
| Windows | Parallels Desktop Pro with a machine named "Windows 11", and `mingw-w64` from Homebrew. The launcher also needs the .NET 11 SDK in one folder of that machine ([`pc-build.md`](pc-build.md)). Nothing is installed there |
| Linux | Parallels Desktop Pro, then `tools/linux/make-vm.sh`, once: 8 minutes, and a download of about 570 MB |
| Android | A JDK 17, the Android SDK with NDK 28.2, and an emulator or a phone ([`android-build.md`](android-build.md)) |

`ZELDA3_VM` and `ZELDA3_LINUX_VM` name other machines than "Windows 11" and "Zelda3 Linux".

## The kinds of test

The kinds are the same on each platform. Each proves what the kind above it cannot.

| Kind | Apple | Windows and Linux | Android |
|---|---|---|---|
| The game's rules, at random and against the ROM | `run.sh` | `windows.sh game`, `linux.sh game` | `android_game.sh` |
| One piece of code | `swift test` | `pc_settings.c`, `pc_sync.c`, `pc_music.c`, `pc_system.c` | JUnit, in `tools/android/build.sh` |
| A screen, in the real process | `ios/Zelda3Tests` | `pc_screen.c`, `pc_run.c` | None: `android.py` does it |
| The real app, with real input | `ios/Zelda3UITests`, `mac_app.py` | The scenes: `pc_scenes.py`. The launchers: `windows_launcher.ps1`, `linux_launcher.py` | `android.py` |
| A person | "By hand" below | The same | The same |

**One list of scenes.** A scene is a save, the keys of a player, a picture, and often a check of the game's RAM. `android_scenes.py` has the 19 scenes of the modern features, for Android, Windows and Linux. `pc_scenes.py` adds 34 for the program on a PC, and `linux_scenes.py` 6 more that need Linux's own icon and controllers.

**The files of the launcher are the measure.** The launcher's code writes the settings files in `android/app/src/test/resources`. The Kotlin code and the C code must write the same bytes.

## The rules

1. **Test first.** Write the test, run it, and see it fail. Then write the code. A test that never failed proves nothing.
2. **For old code, break it.** Break the code on purpose in a copy, and see the test fail. The Apple page has the numbers of such a run. No such run was made yet for the whole of `pc/` and `android/`.
3. **Do not change a test to make it pass.** To edit, skip, weaken or remove an existing test needs the maintainer's yes. A new test needs none.
4. **Classic stays the original.** With every modern feature off, the pictures and the RAM must equal the original game (`classic.sh`).
5. **Never touch real saves.** Never run the game or the runner in the root folder of the repository. Use a scratch copy, as `run.sh` does with `build/tests`. Never start the Mac launcher without `--data-folder` or `--snapshot`: it syncs the real saves.
6. **Never touch the real iCloud.** The Apple tests use a folder in its place (`TestCloud`).
7. **Never ask the real page of the music.** The pack has 553 MB. `ZELDA3_MUSIC_PAGE`, `music-page.txt` on Android, and `webMusic` on Apple name a server of the test.
8. **Look at the pictures.** A check that reads RAM does not see a wrong color. Pictures have the game's art, so they stay out of the repository.
9. **Say what you ran.** "It compiles", "it passed in the machine" and "it ran on a real PC" are three claims. Write the one that is true.

## Runs that disturb each other

- **The simulators** are the same for every checkout on this Mac. A second `apple.py` waits for the first one.
- **Two runs of `pc.sh` in one machine** ask for the same port. `linux.sh` runs one processor after the other.
- **The Windows machine** has four processors. Run `pc`, `game`, `scenes` and `launcher` one after the other.
- **An emulator** loses its connection when the Mac is busy. Do not run `android.py` beside a build or `run.sh`.
- **The scenes** use the real keyboard focus of their machine. Do not touch the machine, or the phone, while they run.
- **The Mac's screen** must be on and open. With the display asleep, OpenGL stands still in `pc.sh`: `caffeinate -u -d tools/tests/pc.sh`. With the screen locked, simulators gave no picture.

## When something fails

| Suite | Where to look |
|---|---|
| `run.sh` | The lines above `FAILED`. Run the one check alone: `tools/tests/landing.py build/tests` |
| `apple.py` | `build/apple-tests/<part>.log`, and `<part>.xcresult`, which has the pictures |
| `pc.sh` | `build/tests-pc`: the logs `run-sdl.log`, `run-gl.log` and `program.log`, and the folder `pictures` |
| `windows.sh pc` | `build/windows/tests/<program>.log` |
| `windows.sh game` | `build/windows/tests/diff.txt` names each play and file that differs |
| `linux.sh` | `build/linux-pc-x64.txt`, and the same with `game` and `arm64` |
| Scenes | The line has the notes of the player. The pictures are in the folder that you named |
| `android.py` | The line, the pictures, and `adb logcat` |

Reasons that are not the code:

- **Every simulator test hangs at its start.** Look at the Mac itself. A question from macOS can wait there, such as one about debugging, or the screen is locked: `ioreg -n Root -d1 | grep CGSSessionScreenIsLocked`.
- **"quit unexpectedly" from a test runner.** A UI test touched an element that was not there.
- **An Android part fails in a full run and passes alone.** The Mac was busy. On 2026-12-25 three checks did this. Run the part again alone before you look for a fault, and say that you did.
- **Linux does not answer.** `tools/linux/ssh.sh` starts the machine when it is off, in about 10 seconds. If it says that the machine does not answer, look at it in Parallels Desktop.
- **Windows gives no answer.** `prlctl` sometimes ends with 255 and does not start the command. The scripts send it again.

## What no test here can prove

- **A real PC.** Both PC builds for Intel and AMD ran on an ARM Mac, with translation. That says nothing about the speed or the graphics driver of a real PC. No Steam Deck ran the game either: the scenes `L8` copy its screen, its marks and its controller.
- **RecompLauncher.** A test plays its part. The launcher itself never ran our game.
- **A real controller.** Linux and Android had controllers that the system plays, and the simulator has its own. Windows had none.
- **A hand and an ear.** The tests prove that a motor gets a pulse and that a mixer gets sound. Nobody felt or heard it.
- **The real iCloud, and a real cloud folder.** The tests use folders on the same disk.
- **The whole music pack from its real page.**

## By hand

Before a release:

1. Play ten minutes on a real PC with an Intel or AMD processor, with a controller. Listen, and feel the vibration.
2. Do the same with a phone. Use the on-screen controls too.
3. Test iCloud between two devices (`icloud-saves.md`).

## Where a new test belongs

| What it must prove | Where |
|---|---|
| A rule of the game, such as a limit that nothing may break | A check in `tools/tests`, in the form of `rumble.py`, and its name in `run.sh`, `android_game.sh` and `windows.sh` |
| A modern feature on a screen | A scene in `android_scenes.py`. Android, Windows and Linux then have it |
| A setting | A row in `SettingsSchema`. Tests on every platform then ask for it |
| Logic of the Apple apps | `launcher/Tests/LauncherCoreTests` |
| The way between a screen and the game | `ios/Zelda3UITests`, `pc_scenes.py` or a part of `android.py` |
| Files, sync or downloads on a PC | `pc_sync.c` or `pc_music.c` |

Change the table of the platform's page and the row in `parity.md` in the same change.
