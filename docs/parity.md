# Parity: Linux, Windows and Android

This file is the memory of the work. Each row is one feature of the Apple apps. Change a row in the same change as its code. Read it again after any context loss, and check a status against the code before you trust it.

- **Source of truth:** the Mac launcher (`launcher/`), the iPhone and iPad app (`ios/`), and the game (`src/`, `snes/`). Baseline: commit `91e7fae` (2026-12-25).
- One repository holds every platform, so one table holds the three platforms, with the same row for all.

## Rules for this file

- Statuses: `todo`, `built` (the code is there, the proof is not complete), `done`, `blocked`, `ask` (waits on the maintainer), `n/a` (the platform has no such thing; the row says why).
- A cell is `done` only when the platform's own build passed its test there, and a real screenshot of that platform was looked at. The Evidence column names both. A screenshot from another platform does not count.
- A row with no picture (sound, files, speed) names the test in place of the screenshot.
- Screenshots show the game's own art, so they stay out of the repository. A row names its picture as `<platform>-<row>-<what>.png`: the tests save them.
- Parity % of a platform = `done` / (all rows - `n/a`). Count the cells; never estimate.
- A feature that only Apple keeps needs the maintainer's yes.
- A new feature of the game or of an Apple app adds a `todo` row here, or sets the row back to `todo`, in the same change.
- Priorities: `P0` makes the game playable, `P1` is needed for parity, `P2` is parity but last.

## Decisions

| # | Decision | Value | Source |
|---|----------|-------|--------|
| D1 | Repository | Every platform lives in this repository, in its own folder: `android/`, `pc/`. | 2026-12-25 |
| D2 | Target | Full parity with the Apple apps, on all three platforms. | 2026-12-25 |
| D3 | Android app | Kotlin and Jetpack Compose around the C game. Package `com.tenneytech.zelda3`. | 2026-12-25 |
| D4 | Windows and Linux on this Mac | Virtual machines in Parallels Desktop Pro. | 2026-12-25 |
| D5 | Launcher and settings on Windows and Linux | A launcher in the platform's own framework: WinUI 3 on Windows, GTK 4 and libadwaita on Linux. The settings screen inside the game (`pc/`) stays. A Steam Deck has only that screen. | 2026-12-26 |
| D6 | Oldest Android | Android 10 (API 29), as in the other apps. | 2026-12-25 |
| D7 | In place of iCloud | A folder that the player chooses. The game copies saves, music and sprites with the rule of `icloud-saves.md`. Any sync tool can carry the folder. When a folder already has saves, the player says which ones to keep. | 2026-12-25 |
| D8 | How we work | Test first: write the test, see it fail, then write the code. A screen or native code that a unit test cannot reach gets its device check first. | 2026-12-25 |

## Foundation

| # | Feature | Where on Apple | Pri | Linux | Windows | Android | Evidence |
|---|---------|----------------|-----|-------|---------|---------|----------|
| X1 | The game builds with the platform's own compiler and `-Werror` | `Makefile` | P0 | done | done | done | Android: `tools/android/build.sh`, NDK 28.2, arm64 and x86_64. Windows: `tools/windows/build-game.sh`, mingw-w64 (GCC 16), x64. Linux: `tools/linux/build-game.sh`, GCC 12 on Debian 12, for ARM and for x64. |
| X2 | Every check of `tools/tests/run.sh` passes on the platform, classic included | `tools/tests` | P0 | done | done | done | Android: `tools/tests/android_game.sh` runs all eight checks on the device. On the Mac with `-funsigned-char`, and as x86-64 through Rosetta, see "Checked on". Windows: `windows.sh game 1` plays the 1304 plays of all the checks, and every file that they write equals the Mac's. The checks themselves are Python and stay on the Mac. Linux: `linux.sh game` runs all eight checks there, for ARM and for x64. |
| X3 | The game data built from the ROM is byte-equal to the Mac's | `src/extract*.c` | P0 | done | done | done | Android: `tools/tests/android.py`, "the game data is the Mac's, byte for byte". Windows: scene X4, by its SHA-256. Linux: `linux.sh` compares the file with the Mac's, for both; scene X4 too. |
| X4 | One download that a player installs, with nothing else to install | `launcher/build-app.sh` | P0 | done | done | done | Android: the release app has 9 MB and passes `APK=release tools/tests/android.py`. `tools/android/release.sh` signs the download for players with the project's own key. Windows: `tools/windows/package.sh` makes a zip of one folder, and all the scenes play the program from it. Nothing is installed in that machine. The program is not signed, so Windows can warn at its first start. Linux: `tools/linux/package.sh` makes a `tar.gz` of one folder for each processor, and all the scenes play the program from it. It needs only the C library, 2.35 or later. The launchers, since 2026-12-26: the one for Windows brings all it needs, and the zip has 35 MB. The one for Linux uses the system's GTK 4.6 and libadwaita 1.1 or later; the game itself does not need them. |
| X5 | Name, icon and version | `launcher/Scripts/make-icon.swift` | P1 | done | done | done | Android: lint fails without an icon; `android-X5-icon.png`. The one-color icon of a themed home screen is not looked at. Windows: the scenes read the version from the program; `windows-X5-window.png`. Linux: scenes X5 read the icon that the desktop has for the window; `linux-X5-icon.png`. The version is in the download's name. |
| X6 | The player's files have one known folder, which an update keeps | `GameInstall` | P0 | done | done | done | Android: the app's own folder, which no other app can open. `android.py battery` installs an update, and the files stay. The sync folder shows the saves, sprites and music to other apps. Windows and Linux: everything is beside the program. Windows: the scenes check that the zip has none of the player's files, so a new one keeps them. Linux: the scenes check that the download has none of the player's files. |

## Setup

| # | Feature | Where on Apple | Pri | Linux | Windows | Android | Evidence |
|---|---------|----------------|-----|-------|---------|---------|----------|
| S1 | The first start asks for the ROM, and the player chooses the file | `SetupView`, `DataScreen` | P0 | done | done | done | Android: `android.py`; `android-S2-wrong-rom.png`. Windows and Linux: drop the file on the window, or put it beside the program (`pc/setup.c`, `pc.sh`). Windows: scene S1; `windows-S1-asks.png`. Linux: scene S1; `linux-S1-asks.png`. |
| S2 | A wrong ROM gets a clear message (SHA-1, a copier header is fine) | `RomCheck` | P0 | done | done | done | Android: `SetupTest.kt`, `android.py`; `android-S2-wrong-rom.png`. Windows and Linux: `pc.sh`. Windows: scene S2; `windows-S2-says.png`. Linux: scene S2; `linux-S2-says.png`. |
| S3 | The game data is built with no other tool, and the screen says so | `GameSetup` | P0 | done | done | done | Android: a message says so while the game builds the data, about a second; `android.py setup`, `android-S3-data.png`. Windows and Linux: the window's title says so. `pc.sh` compares the game data. Windows: scene S3 drops a ROM from a folder with a space and a letter outside ASCII; `windows-S3-title.png`. Linux: scene S3 drops a ROM as a file manager does; `linux-S3-title.png`. |
| S4 | The first settings: the Modern style and full screen | `Preset.firstLaunchValues` | P0 | done | done | done | Android: `android.py`, the file equals the launcher's. Windows and Linux: `pc.sh`. Windows: scene X4: the file equals the launcher's, and the picture has the size of the screen. Linux: scene X4, as on Windows. |
| S5 | Setup can run again, for a new ROM | `GameStatusView` | P2 | done | done | done | Android: Choose Another ROM… in the settings; `android.py sync` breaks the game data and makes it again; `android-S5-again.png`. Windows and Linux: drop a ROM on the settings screen. Windows: scene S5; `windows-S5-again.png`. Linux: scene S5; `linux-S5-again.png`. |

## Settings

| # | Feature | Where on Apple | Pri | Linux | Windows | Android | Evidence |
|---|---------|----------------|-----|-------|---------|---------|----------|
| T1 | The settings open over the game, from a control of the platform and from the start menu's Settings entry | `Host_Settings` | P0 | done | done | done | Android: the gear, Back and the start menu's entry open them (`android.py play`, `setup`, `pages`); `android-T1-menu.png`. Windows and Linux: Escape, both sticks pressed in, and the start menu's entry (`pc.sh` plays all three). Windows: scenes T1 use the mouse, Escape and the start menu's entry; `windows-T1-entry.png`, `windows-T1-settings.png`. The two sticks only in `windows.sh pc`. Linux: the same scenes; `linux-T1-entry.png`, `linux-T1-settings.png`; the two sticks in `linux.sh pc`. |
| T2 | After a change the game starts again in place, at the same frame | `ZeldaResetKeepState` | P0 | done | done | done | Android: the same process, and Link, the area, the menu and the save block as before (`android.py setup`, `pages`); `android-T2-after.png`. Windows and Linux: `pc.sh`, with the SDL renderer and with OpenGL. Windows: scene T2: Link, the area and the save block as before; `windows-T2-classic.png`. Linux: scene T2; `linux-T2-classic.png`. |
| T3 | Styles: Modern, Classic widescreen, Classic, and Custom when none matches | `Presets.swift` | P0 | done | done | done | Android: `SettingsTest.kt`, `android.py`; `android-T3-styles.png`. Windows and Linux: `pc.sh`. Windows: `windows-T2-classic.png`. Linux: `linux-T2-classic.png`. |
| T4 | Modern: every feature by theme; a feature with a missing need is off and says why | `ModernSchema.swift` | P1 | done | done | done | Android: `SettingsTest.kt`; `android-T4-modern.png`. Windows and Linux: `pc.sh`. Windows: scene T4 changes one setting and names the line that it writes; `windows-T4-changed.png`. Linux: scene T4; `linux-T4-changed.png`. |
| T5 | General, with the aspect ratio and its options | `SettingsSchema.general` | P1 | done | done | done | Android: `android.py pages` changes a setting there and reads the file; `android-T-General.png`. Android: one Wide picture switch, as on the iPad. Windows and Linux: `pc.sh`. Windows: scene T5 changes one setting and names the line that it writes; `windows-T5-changed.png`. Linux: scene T5; `linux-T5-changed.png`. |
| T6 | Graphics | `SettingsSchema.graphics` | P1 | done | done | done | Android: `android.py pages` changes a setting there and reads the file; `android-T-Graphics.png`. Android: without the window settings, as on the iPad. Windows and Linux: `pc.sh`. Windows: scene T6 changes one setting and names the line that it writes; `windows-T6-changed.png`. Linux: scene T6; `linux-T6-changed.png`. |
| T7 | Sound | `SettingsSchema.sound` | P1 | done | done | done | Android: `android.py pages` changes a setting there and reads the file; `android-T-Sound.png`. Windows and Linux: `pc.sh`. Windows: scene T7 changes one setting and names the line that it writes; `windows-T7-changed.png`. Linux: scene T7; `linux-T7-changed.png`. |
| T8 | Features (the original port's own options) | `SettingsSchema.features` | P1 | done | done | done | Android: `android.py pages` changes a setting there and reads the file; `android-T-Features.png`. Windows and Linux: `pc.sh`. Windows: scene T8 changes one setting and names the line that it writes; `windows-T8-changed.png`. Linux: scene T8; `linux-T8-changed.png`. |
| T9 | Keyboard: every key, recorded with a press | `KeyCapture` | P1 | done | done | n/a | The iPhone and iPad app has no such page either. Windows and Linux: `pc.sh`. Windows: scene T9 changes one setting and names the line that it writes; `windows-T9-changed.png`. Linux: scene T9; `linux-T9-changed.png`. |
| T10 | Controller buttons: recorded with a press, two rows change places | `ButtonsScreen` | P1 | done | done | done | Android: `android.py pad`, with a virtual controller; `android-T10-buttons.png`. Windows and Linux: `pc.sh`. Windows: `windows.sh pc` plays the buttons as SDL's events; `windows-T10-waits.png`. Linux: scene T10 gives a row the trigger of a virtual controller; `linux-T10-trigger.png`. |
| T11 | A Switch controller shows its own letters | `GamepadButtons.nintendoLetter` | P1 | done | built | done | Android: `android.py pad`, with a virtual Switch Pro controller; `android-T11-nintendo.png`. Windows: not checked, it needs the controller. Linux: scene T11, with a virtual Switch Pro controller; `linux-T11-same.png`. |
| T12 | Test Vibration | `ButtonsScreen` | P2 | n/a | n/a | done | Android: `android.py pad`: the motor of a virtual controller runs. Not felt on a real one. Only the iPhone, iPad and Apple TV app has it. |
| T13 | Each setting has its help text | `SettingsSchema` | P1 | done | done | done | Android: the four `android-T-*.png` show the texts. Windows and Linux: `pc.sh` draws every row and checks that the text fits. Windows: the pictures of T4 to T10 show the texts. Linux: the pictures of T4 to T11 show the texts. |
| T14 | Reset to the default, for one setting and for a page | `SettingsStore.reset` | P1 | done | done | done | Android: a page (`android.py pages`) and the controller buttons (`android.py pad`). Windows and Linux: Delete for one setting, a row for the page (`pc.sh`). Windows: scene T14; `windows-T14-default.png`. Linux: scene T14; `linux-T14-default.png`. |
| T15 | The settings file keeps its comments and line ends, and the template stays as it is | `IniDocument` | P0 | done | done | done | Android: `IniDocumentTest.kt`, and `android.py` compares whole files. Windows and Linux: the files equal those of the launcher's code (`pc.sh`). Windows: scenes T4 to T9 find no other line changed. Linux: scenes T4 to T9, as on Windows. |
| T16 | Link's look: choose a sprite and add a `.zspr` file | `CloudSprites` | P1 | done | done | done | Android: `PlayerFilesTest.kt`; `android.py` adds a sprite with no pixels, and only Link's shield is left; `android-T16-empty-sprite.png`. Windows and Linux: drop the file on the settings screen (`pc.sh`). Windows: scene T16; `windows-T16-list.png`, `windows-T16-link.png`. Linux: scene T16; `linux-T16-list.png`, `linux-T16-link.png`. |
| T17 | Orchestral music: one switch that finds the pack's form and sets the sample rate, with the credit | `CloudMusic` | P1 | done | done | done | Android: `PlayerFilesTest.kt`; `android.py` adds a track, turns the music on, and the game opens it; `android-T17-music.png`. Windows and Linux: drop the tracks on the settings screen (`pc.sh`). Windows: scene T17 turns the music on, and Windows' meter shows the steady tone of the track; `windows-T17-on.png`. Linux: scene T17, and the sound server's record has the steady tone; `linux-T17-on.png`. |
| T18 | Shader file (OpenGL) | `SettingsPane` | P2 | done | done | n/a | The iPad app has no OpenGL either. Windows and Linux: the setting is there. Windows: scene P3 plays with a shader file of its own that leaves only red; `windows-P3-red.png`. Linux: scene P3 too; `linux-P3-red.png`. |
| T19 | A problem shows on the screen: a file that cannot be read or written | `SettingsStore.lastError` | P1 | done | done | done | Android: `android.py pages` locks the folder; `android-T19-error.png`. Windows and Linux: `pc.sh` tries a settings file that cannot be written. The text shows beside the list. Windows: scene T19; `windows-T19-says.png`. Linux: scene T19 locks the folder; `linux-T19-says.png`. |
| T20 | Orchestral music: the game downloads the tracks by itself, over Wi-Fi only, and goes on after a stop; or the player chooses the zip | `MusicDownload.swift` | P1 | done | done | done | A small server of the check is the page: a lost connection, a stop, an ended link, bad zips. Android: `MusicDownloadTest.kt` and `android.py music`, also the end of the app in the middle, cellular data only, and a track of the player's own; `android-T20-part.png`, `android-T20-here.png`, `android-T20-cellular.png`. Windows: `pc_music.c` (`windows.sh pc`) and scene T20; `windows-T20-part.png`, `windows-T20-here.png`, `windows-T20-zip.png`. A computer has no "Wi-Fi only". The real page gives its link and the size (553 MB) to each program's way of asking; the pack itself was not downloaded. Linux: scenes T20 on ARM and x64; `linux-T20-part.png`, `linux-T20-here.png`. |

## Controls

| # | Feature | Where on Apple | Pri | Linux | Windows | Android | Evidence |
|---|---------|----------------|-----|-------|---------|---------|----------|
| C1 | Keyboard, with Ctrl in place of Cmd for the zoom keys | `src/config.c` | P0 | done | done | done | Android: the scenes of `android.py` play with a keyboard; Ctrl+- and Ctrl+0 zoom (`android.py C1`). Windows: every scene plays with keys that Windows sends; scene C1 zooms with Ctrl; `windows-C1-far.png`. Linux: scene C1 zooms with Ctrl; `linux-C1-far.png`. |
| C2 | Controllers: connected before and during the game, stick, triggers | `src/main.c` | P0 | done | built | done | Android: `android.py pad` on a Galaxy S23 FE and an emulator, with a controller that the kernel plays: before and during the game, stick, D-pad, buttons and a trigger; `android-T10-buttons.png`. No real controller yet. Windows: `windows.sh pc` plays the stick as SDL's events. No controller yet. Linux: scenes C2, with a controller that the kernel plays: before and during the game, stick, D-pad, buttons; a trigger in T10; `linux-C2-menu.png`. No real controller yet. |
| C3 | The default map fits every controller, a Switch controller too | `SDL_HINT_GAMECONTROLLER_USE_BUTTON_LABELS` | P0 | done | built | done | Android: `android.py pad`, with an Xbox controller and a Switch Pro one: the buttons have the same places; `android-T11-nintendo.png`. Windows: the same map and hint as on the Mac. No controller yet. Linux: scenes C2 and T11, with an Xbox controller and a Switch Pro one: the buttons have the same places; `linux-T11-same.png`. |
| C4 | Controller vibration in the game | `src/vibration.c`, `Rumble.swift` | P1 | built | built | built | Android: the landing of a jump runs the motor of a virtual controller (`android.py pad`). Not felt on a real one. SDL2 has no controller vibration on Android, so the app plays it. Windows: SDL2's own vibration, as on the Mac. No controller yet. Linux: SDL2's own vibration; the landing of a jump runs the motor of a virtual controller (scene C2). Not felt on a real one. |
| C5 | On-screen controls: eight directions, a rolling thumb, short taps count | `TouchControls.swift` | P0 | n/a | n/a | done | The Mac has none. Android: `PadLayoutTest.kt`; `android.py` walks Link with a touch; `android-P1-field.png`. The on-screen L always toggles the lock-on (`LockOn_ChooseType` in `src/lock_on.c`; `android.py lock`). |
| C6 | On-screen controls: Automatic, On or Off, for each device | `TouchControls.swift` | P1 | n/a | n/a | done | Android: `android.py play` and `pad`; `android-C6-off.png`, `android-C6-automatic.png`. A phone that unfolds keeps them; a tablet starts without them (`TouchControlsTest.kt`). |
| C7 | A touch shows the gear button for a few seconds | `Settings.swift` | P0 | n/a | n/a | done | Android: `android.py`; `android-P1-field.png`. |
| C8 | The phone's own motor vibrates while no controller is connected | `Rumble.swift` | P1 | n/a | n/a | done | Android: `android.py motor`: Android notes each pulse of the phone's motor, as a game's vibration. With a controller, or with the setting off, there is none; `android-C8-motor.png`. Not felt on a real phone yet. Windows and Linux: a computer has no motor. |

## Picture and sound

| # | Feature | Where on Apple | Pri | Linux | Windows | Android | Evidence |
|---|---------|----------------|-----|-------|---------|---------|----------|
| P1 | The game draws, and a wide picture fills the screen | `src/main.c` | P0 | done | done | done | Android: `android.py`; `android-P1-field.png`. The widest frame is 2:1, so a longer phone has side bars, as an iPhone. Windows: `windows-M2-field.png`. Linux: `linux-M2-field.png`. On Wayland the program starts and draws with both renderers (by hand; nobody played there). |
| P2 | Window and full screen: scale, resize, Alt+Return | `src/main.c` | P0 | done | done | n/a | Windows: scenes P2 go to full screen and back with Alt+Return, change the scale with Ctrl+Up, and give the window another shape; `windows-P2-full.png`, `windows-P2-square.png`. Linux: scenes P2; `linux-P2-full.png`, `linux-P2-square.png`. |
| P3 | The OpenGL renderer and its shaders | `src/opengl.c` | P1 | done | done | n/a | The iPad app has no OpenGL either. Windows: scenes P3; `windows-P3-field.png`, `windows-P3-red.png`; `pc_run-move`: a setting changes with OpenGL, also when `OPENGL32.DLL` moves in the memory. Linux: scenes P3; `linux-P3-field.png`, `linux-P3-red.png`. |
| P4 | The HUD in the corners stays clear of the camera | `Host_SideInsets` | P1 | n/a | n/a | done | Android: the camera at the left and at the right; `android-P4-camera-left.png`, `android-P4-camera-right.png`. |
| P5 | The picture follows the window: a fold, a turn, another app beside it | `FitFrameInWindow` | P1 | n/a | n/a | done | Android: a fold's, a tablet's and a square screen while the game runs, and a new activity from Android (`android.py window`); another app beside it, by hand; `android-P5-*.png`. |
| P6 | 60 frames a second, also on a faster display | `src/main.c` | P0 | done | done | done | Android: `android.py speed`: 60 frames a second on the 120 Hz display of a Galaxy S23 FE and on emulators with 60 and 120 Hz. Windows: scene P6: 60.01 frames a second on a display with 120 Hz. Linux: scene P6: 60 frames a second in the machine. |
| P7 | Sound | `src/audio.c` | P0 | done | done | done | Android: `android.py sound` reads the loudness in Android's mixer: the game sounds in front and is silent in the background, on a Galaxy S23 FE and an emulator. Nobody listened yet. Windows: scene P7 reads Windows' own meter. Nobody listened yet. Linux: scene P7 records what the program sends to the sound server. Nobody listened yet. |
| P8 | MSU-1 music, PCM and Opus | `src/audio.c` | P1 | done | done | done | Android: `android.py sound` plays a tone as a PCM and as an Opus track, and the mixer shows the steady tone. No real music pack yet. Windows: scenes P8 play a tone as a PCM and as an Opus track, and the meter shows it. Linux: scenes P8, the same tones. |
| P9 | The game stands still and saves when the app is not in front | `Zelda3_Autosave` | P0 | n/a | n/a | done | The Mac game goes on in the background. Android: `android.py` reads the save after Home; `android-P9-back.png`. |
| P10 | CRT filter: scanlines, monitor, television | `src/crt.c` | P1 | done | done | done | Android: scenes P10; `android-P10-monitor.png`, `android-P10-television.png`. Windows and Linux: `pc_crt`, on Windows with Direct3D too, and the scenes P10; `windows-P10-*.png`, `linux-P10-*.png`. Each filter was looked at once at a Steam Deck's 1280x800 (`linux-P10-deck-*.png`). |

## The launcher

Android is `n/a` here: the app itself is what the player opens, as on the iPad. The tests are `windows.sh launcher` and `linux.sh launcher`, with real clicks and keys. On Linux they ran for ARM and for x64.

| # | Feature | Where on Apple | Pri | Linux | Windows | Android | Evidence |
|---|---------|----------------|-----|-------|---------|---------|----------|
| L1 | A window with the emblem, the title, the settings in a line, Settings and Play | `LauncherView` | P1 | done | done | n/a | Part `setup`; `setup-ready.png`, `play-playing.png`. |
| L2 | The setup: choose the ROM or drop it. A wrong file gets a message | `SetupView`, `GameSetup` | P0 | done | done | n/a | Part `setup`: the game data and the first settings equal the Mac's; `setup-asks.png`. The system's file dialog itself has no test. |
| L3 | Play starts the game, Stop ends it, and the game saves. The folder syncs before and after | `GameRunner` | P0 | done | done | n/a | Part `play`; `play-playing.png`. |
| L4 | The Settings window: the styles and every page, light and dark | `BasicSettingsView`, `AdvancedView` | P1 | done | done | n/a | Parts `style` and `pages`: the files equal the Mac's; `style-page.png`, `pages-*.png`. Dark: `dark-needs.png`, `dark-graphics.png`. The dark title bar on Windows was not looked at. |
| L5 | Keys, recorded with a press | `KeyCapture` | P1 | done | done | n/a | Part `keys`; `keys-page.png`, `keys-waits.png`. |
| L6 | Controller buttons, recorded with a press | `KeyCapture`, `GameMode_PadPress` | P1 | done | built | n/a | Part `pad`; `pad-page.png`. Linux: with a controller that the system plays. Windows: it says that there is no controller; it needs a real one. |
| L7 | Link's look, orchestral music and the sync folder: drop a file or choose it | `ChooseMusicZip`, `CloudSprites`, `SaveSync` | P1 | done | done | n/a | Parts `files` and `music`; `files-*.png`, `music-part.png`. |
| L8 | A Steam Deck starts the game with no launcher, full screen in its own shape, with its own controls and their letters. The first start finds the ROM | none | P1 | built | built | n/a | Linux: `pc_deck`, scenes `L8-first`, `L8-none`, `L8-tv`, `L8-play`, `L8-menu` at 1280x800 with a copy of Steam's controller, for ARM and for x64; part `deck` of the launcher. Windows: part `deck` only. No real Steam Deck ran it. The guide: `steam-deck.md`. |
| L9 | RecompLauncher sets up the game, shows the settings and starts it | `RecompLauncher.swift` | P2 | built | built | n/a | `linux.sh recomp`, `windows.sh recomp`; on the Mac `recomplauncher.py` with the app. The file passes RecompLauncher's schema. RecompLauncher itself never ran it. Android needs a signed release. `recomplauncher.md`. |

## The game's modern features

Every one is shared C code. A cell here says that the feature was played or tested on that platform.

Windows: `windows.sh scenes <folder> M1 M2 …` plays the same scenes in the program for players, with real keys, and `windows.sh game` compares the game's rules with the Mac's.

Linux: `linux.sh scenes <folder> M1 M2 …` plays them in the program for players too, for ARM and for x64.

Android: `android.py M1 M2 …` plays the scenes of `tools/tests/android_scenes.py` in the app, on an emulator, and `android_game.sh` runs the checks of the game's rules on the device.

| # | Feature | Where on Apple | Pri | Linux | Windows | Android | Evidence |
|---|---------|----------------|-----|-------|---------|---------|----------|
| M1 | Item bar | `src/item_bar.c` | P1 | done | done | done | Android: `android-M1-item-bar.png`. Windows: `windows-M1-bar.png`. Linux: `linux-M1-bar.png`. |
| M2 | Widescreen camera | `src/overworld.c` | P1 | done | done | done | Android: `android-M2-field.png`. Windows: `windows-M2-field.png`. Linux: `linux-M2-field.png`. |
| M3 | Modern start menu | `src/modern_menu.c` | P1 | done | done | done | Android: `android-M3-menu.png`. Windows: `windows-M3-menu.png`. Linux: `linux-M3-menu.png`. |
| M4 | Modern file select | `src/modern_files.c` | P1 | done | done | done | Android: `android-M4-files.png`. Windows: `windows-M9-files.png`. Linux: `linux-M9-files.png`. |
| M5 | HUD in the corners | `snes/ppu.c` | P1 | done | done | done | Android: `android-M2-field.png`. Windows: `windows-M2-field.png`. Linux: `linux-M2-field.png`. |
| M6 | Minimal HUD | `src/modern.c` | P1 | done | done | done | Android: `android-M6-hidden.png`, `android-M6-back.png`. Windows: `windows-M6-hidden.png`, `windows-M6-back.png`. Linux: `linux-M6-hidden.png`, `linux-M6-back.png`. |
| M7 | Seamless overworld | `src/seamless.c` | P1 | done | done | done | Android: `android-M7-edge.png`. Windows: `windows-M7-edge.png`. Linux: `linux-M7-edge.png`. |
| M8 | Zoom out, the live zoom keys, Select + L or R, the rooms around a room | `src/modern.c` | P1 | done | done | done | Android: `android-M8-far.png`, `android-M8-near.png`, `android-M8-room.png`. Windows: `windows-M8-far.png`, `windows-M8-near.png`, `windows-M8-room.png`. Linux: `linux-M8-far.png`, `linux-M8-near.png`, `linux-M8-room.png`. |
| M9 | Wide title screen | `src/title_sides.c` | P1 | done | done | done | Android: `android-M9-title.png`. Windows: `windows-M9-title.png`. Linux: `linux-M9-title.png`. |
| M10 | Secret detector gem | `src/secret_gem.c` | P1 | done | done | done | Android: `android-M10-gem.png`. Windows: `windows-M10-gem.png`. Linux: `linux-M10-gem.png`. |
| M11 | Detailed world map, with pins, notes and the checklist | `src/detailed_map.c` | P1 | done | done | done | Android: `android-M11-map.png`, `android-M11-note.png`, `android-M11-list.png`. Windows: `windows-M11-map.png`, `windows-M11-note.png`, `windows-M11-list.png`. Linux: `linux-M11-map.png`, `linux-M11-note.png`, `linux-M11-list.png`. |
| M12 | Detailed dungeon map | `src/detailed_dungeon_map.c` | P1 | done | done | done | Android: `android-M12-dungeon-map.png`. Windows: `windows-M12-map.png`. Linux: `linux-M12-map.png`. |
| M13 | Fast travel | `src/fast_travel.c` | P1 | done | done | done | Android: `android-M13-point.png`, `android-M13-flight.png`. Windows: `windows-M13-point.png`, `windows-M13-flight.png`. Linux: `linux-M13-point.png`, `linux-M13-flight.png`. |
| M14 | The bird in the Dark World | `src/fast_travel.c` | P1 | done | done | done | Android: `android-M14-bird.png`. Windows: `windows-M14-map.png`. Linux: `linux-M14-map.png`. |
| M15 | Lock-on, hold or toggle | `src/lock_on.c` | P1 | done | done | done | Android: `android-M15-lock.png`. Windows: `windows-M15-lock.png`. Linux: `linux-M15-lock.png`. |
| M16 | Jump and jump attack | `src/jump.c` | P1 | done | done | done | Android: `android-M16-jump.png`, `android-M16-attack.png`. Windows: `windows-M16-air.png`, `windows-M16-attack.png`. Linux: `linux-M16-air.png`, `linux-M16-attack.png`. |
| M17 | The horse Rhiannon | `src/horse.c` | P1 | done | done | done | Android: `android-M17-ride.png`. Windows: `windows-M17-ride.png`. Linux: `linux-M17-ride.png`. |
| M18 | Messages for the gem and the horse | `src/earned.c` | P2 | done | done | done | Android: `android-M18-gem.png`, `android-M18-horse.png`. Windows: `windows-M17-gem.png`, `windows-M17-horse.png`. Linux: `linux-M17-gem.png`, `linux-M17-horse.png`. |
| M19 | Companion API | `src/companion_api.c` | P1 | done | done | n/a | Windows: with Winsock; scene M19 asks for the state, and `windows.sh pc` has a slow client. The iPad app leaves it out, because it stands still when it is not in front. Linux: scene M19. |
| M20 | Fog of war | `src/fog.c` | P1 | done | done | done | Android: scene M20 and `fog.py` in `android_game.sh`; `android-M20-starts.png`, `android-M20-walked.png`, `android-M20-map.png`. Its file is in each sync: Android `FolderSyncTest.kt`; Windows and Linux `pc/sync.c`. Windows and Linux: scene M20 and `fog.py` in `game`; `windows-M20-*.png`, `linux-M20-*.png`. |

## Saves and sync

| # | Feature | Where on Apple | Pri | Linux | Windows | Android | Evidence |
|---|---------|----------------|-----|-------|---------|---------|----------|
| Y1 | Battery save, save states, autosave, the Modern data of each file | `src/zelda_rtl.c`, `src/modern_slot.c` | P0 | done | done | done | Android: Save and quit, then a cold start with no save state plays the file (`android.py battery`); `android-Y1-battery.png`. The Modern data loads (`android.py M14`). Windows: scene Y1 does the same; `windows-Y1-played.png`. The Modern data loads (scene M14). Linux: scene Y1; `linux-Y1-played.png`. |
| Y2 | A save from the Mac loads, and a save from here loads on the Mac | the same | P0 | done | done | done | Android: `android.py` loads a save from the Mac. A save from Android played on in the Mac's runner, 2026-12-25. Windows: the scenes load saves from the Mac, and scene Y2 plays a save from Windows on in the Mac's runner. Linux: the scenes load saves from the Mac, and scene Y2 plays one from Linux on in the Mac's runner. |
| Y3 | The saves sync: the newer file wins, the old one goes to `saves/replaced` | `SaveSync` | P1 | done | done | done | Through a folder (D7). Android: `FolderSyncTest.kt` and `android.py sync`, on a Galaxy S23 FE too; `android-Y3-folder.png`, `android-Y3-question.png`. Windows and Linux: `pc_sync.c`, and `pc.sh` starts the program itself: it syncs at its start and at its end, as the Mac launcher. Windows: scenes Y3 drop the folder on the settings screen; `windows-Y3-chosen.png`, `windows-Y3-asks.png`. Linux: scenes Y3; `linux-Y3-chosen.png`, `linux-Y3-asks.png`. |
| Y4 | A newer save that arrives loads in the running game | `Zelda3_Autosave(true)` | P2 | n/a | n/a | done | The Mac syncs only before and after a game, and so do Windows and Linux. Android: every 20 seconds and when the app comes back; `android.py sync`, `android-Y4-newer.png`. A save from a folder that the player chooses during the game loads at once on all three. |
| Y5 | The music pack syncs | `CloudMusic` | P2 | done | done | done | Through a folder (D7), while Orchestral Music is on. Android: `android.py sync`. Windows and Linux: `pc_sync.c`. Windows: the same test runs there (`windows.sh pc`). Linux: `linux.sh pc`. |
| Y6 | The sprites sync | `CloudSprites` | P2 | done | done | done | Through a folder (D7). Android: `android.py sync`. Windows and Linux: `pc_sync.c`. Windows: the same test runs there (`windows.sh pc`). Linux: `linux.sh pc`. |

## Not counted

- The game data from iCloud: only the Apple TV needs it, because it has no file picker.
- The Apple TV app and its Siri Remote. An Android TV app is a later question.
- The output log and the Build button of the Mac's Advanced window: they serve a source folder.

## Checked on

- 2026-12-25, this Mac: all the checks of `tools/tests/run.sh` with Apple's clang.
- 2026-12-25, this Mac, `-funsigned-char`: the game data is byte-equal, and the same checks pass. Plain `char` has no sign on ARM Linux and on Android.
- 2026-12-25, this Mac, x86-64 through Rosetta: the build has no warning, the game data is byte-equal, and all eight checks pass. This is the processor type of a Windows or Linux PC, not its system.
- 2026-12-25, this Mac, the Windows and Linux program (`make WITH_PC=1`): `tools/tests/pc.sh` passes. It covers the settings file, the settings screen, the setup, and the start in place with both renderers. It says nothing about the systems themselves, so those cells are `built`.
- 2026-12-25, Android 16 emulator, arm64: all eight checks pass (`tools/tests/android_game.sh`), and every part of the app's own check too (`tools/tests/android.py`).
- 2026-12-25, Galaxy S23 FE, Android 14: all eight checks of the game (`tools/tests/android_game.sh`), and every part of `tools/tests/android.py` but `window`, which changes the display. With the world map open, a frame takes 6 of its 16 milliseconds.
- 2026-12-25, Windows 11 on ARM in Parallels Desktop, with the x64 program that PCs use: `tools/tests/windows.sh pc`, `game 1` and `scenes`. Windows translates the program there, so this says nothing about the speed or the graphics driver of a real PC.
- 2026-12-25, Debian 12 on ARM in Parallels Desktop: `tools/tests/linux.sh pc`, `game` and `scenes`, with the program for ARM and with the one for Intel and AMD, which Rosetta runs there. This says nothing about the speed or the graphics driver of a real PC.
- 2026-12-26, Windows 11 on ARM and Debian 12 on ARM, in Parallels Desktop: the launchers. `windows.sh launcher` (53 checks) and `linux.sh launcher` (61 checks, for ARM and for x64), and all scenes of the game again from the new downloads.
- 2026-12-26, the downloads of version 0.2: every part of `windows.sh` and `linux.sh` (both kinds), `apple.py`, `run.sh`, `pc.sh`, `android_game.sh` and `android.py`, also with the APK that is signed for players. The steps for Android in `install.md` were done by hand in an emulator.
