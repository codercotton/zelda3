# Automated tests for Windows and Linux

What each feature of the Windows and Linux program has as a test, what has none and why, and how to write one. The game is the same C code on both. Each has a launcher of its own (`pc/`, [`pc-build.md`](pc-build.md)). [`testing.md`](testing.md) has the other platforms, and says when to run what.

## Run them

There are four layers: the parts, the game's rules, the scenes of the game, and the launcher. Run them in this order: the first one is the fastest, and finds the most.

```sh
tools/tests/pc.sh
```

It checks the code in `pc/` on this Mac, with no window, in 20 seconds. Build SDL2 once before it: `tools/macos/build-sdl2.sh`. Without a ROM it does only the first program.

```sh
tools/tests/windows.sh pc
```

The same programs on Windows. `tools/tests/windows.sh` has these parts:

| Part | What it does |
|---|---|
| `pc` | The programs of `pc.sh`, there |
| `game [every]` | The game's rules. The Mac plays all the checks of `run.sh` and notes each play (`record_runner.py`). Windows repeats each 8th play, or as many as you say. Every picture, every RAM file and every line must be equal to the Mac's, byte for byte. `game 1` repeats all 1637 |
| `scenes <folder> [S1 M2 ...]` | Makes the download and plays it, with real keys and a real mouse. The pictures come to the folder. Name rows to play only those |
| `launcher <folder> [setup play ...]` | Makes the download and plays its launcher. `PACKAGE=old` takes the download that is there |
| `recomp` | Sets up the program and starts it as RecompLauncher does (`recomplauncher.ps1`) |
| `clean` | Removes the files there, with the ROM |

```sh
tools/tests/linux.sh pc
```

The same on Linux, for ARM and for Intel and AMD. Add `arm64` or `x64` for one of them. `tools/tests/linux.sh` has these parts:

| Part | What it does |
|---|---|
| `build` | Only the programs |
| `pc` | `pc.sh` there, on the machine's desktop |
| `game` | `run.sh` there: all ten checks, with all their plays |
| `package` | The downloads for players, in `build/linux` |
| `scenes <folder> [S1 M2 ...]` | Plays the download of `KIND` (`arm64` or `x64`). Run `package` and `pc` first: it plays the file in `build/linux`, and the scenes of the music use a server of `pc` |
| `launcher <folder> [setup play ...]` | Plays the launcher in the download of `KIND`. Run `package` and `pc` first |
| `recomp` | Sets up both downloads and starts them as RecompLauncher does, with no window. Run `package` first |
| `clean` | Removes the folders there, with the ROM |

`pc` and `game` also compare the game data that the Linux build makes with the Mac's file.

## The machines

- **Windows** is a machine of Parallels Desktop with Windows 11 for ARM. Windows translates the x64 program there. The scripts install nothing. The files are in `%LOCALAPPDATA%\zelda3-tests`, and the tools that build the launcher in `%LOCALAPPDATA%\zelda3-tools`. Desktop, Documents and Downloads there are the Mac's own folders, so no test writes in them.
- **Linux** is Debian 12 for ARM, made by `tools/linux/make-vm.sh`. A cross compiler makes the program for Intel and AMD, and Rosetta runs it. The machine sees no folder of the Mac. `tools/linux/ssh.sh` opens a shell there, and starts the machine when it is off.
- **Both have your ROM while the tests run.** End with `clean`.
- Do not touch a machine while its scenes run. The player needs the keyboard focus.
- Close a launcher that is open on the Linux desktop before `launcher`. GTK allows one of it at a time, so the test's launcher would only wake that one.
- Keep the Mac unlocked, with its display on, for the `scenes` and the `launcher` of Windows. On 2026-12-26 the game drew 60 pictures a second there until the display went off, and 10 after that. An older download did the same, so it was not the program. `P6-speed`, `M7-edge`, `M9-title` and most parts of the launcher then fail, because all comes too late. With the Mac unlocked again, all of them passed. Linux does not mind.
- The same happens while other windows of the Mac lie over the Windows machine. Bring it to the front first: `open` its `.pvm` file. A full-screen machine can stay in its own space.
- A test that you stop on the Mac goes on inside the machine and takes the mouse and the keys from the next one. End its `powershell.exe` and `zelda3.exe` there, or its `zelda3-launcher` on Linux, before you start again.
- Each command that you send to Windows opens a console window there. Send none while the launcher's test runs.
- In the Linux machine the launcher for Intel and AMD shows a missing picture in place of the Triforce: Rosetta cannot load the library for SVG pictures (`librsvg2-common`) there. Do not add that library to its list by hand, or the launcher hangs.
- The Linux launcher's test stops with "Couldn't connect to accessibility bus" when `/run/user/1000/at-spi` in the machine is empty: the service runs, but its socket is gone. Start the machine again, or start the test's `python3` with `dbus-run-session --` in place of `DBUS_SESSION_BUS_ADDRESS`.
- `P6-speed` can read 61 to 62 on Windows when the machine has a very large screen (6720x3780). The start is slow there, and the game runs a little faster until it has caught up, which is by design. From 10 seconds after the start it is 60.0. On a screen of 1920x1080 the test passes as it is.
- When `recomp` ends on Windows with no line of a check, run it again. The pipe of `prlctl` into the machine can break off, and the files do not all arrive (1 of 3 tries with the same archive).

## The programs of `pc.sh`

Each is a small C program that links the real code. They run with the address and undefined-behavior checks of the compiler on the Mac and on Linux. mingw-w64 has none, so on Windows they run without.

| Program | What it proves |
|---|---|
| `pc_settings.c` | The settings file equals the files that the launcher's own code made, byte for byte |
| `pc_screen.c` | The settings screen, played with keys, controller buttons, the mouse and dropped files. It draws every row in a wide frame and in a 4:3 one, and saves pictures in `build/tests-pc/pictures` |
| `pc_sync.c` | The sync folder: its rule, its row on the screen, and a save that comes while the game runs |
| `pc_music.c` | The download of the music from a small server in the test, with a lost connection, a stop and an ended link. Also good and bad zips, which `music_zips.py` makes |
| `pc_run.c` | The setup, then the game's own main loop. It opens the settings in every way, changes one, and the game goes on at the same frame. With the SDL renderer and with OpenGL. On Windows it also runs as `pc_run-move`, with `windows_move.c`: `OPENGL32.DLL` must then come back in another place in the memory. Windows does so now and then, as after a sleep of the machine. Parallels' OpenGL driver called the old place, and the game ended when a setting changed (5 times on 2026-12-26). So the settings screen keeps `OPENGL32.DLL` loaded |
| `pc_launcher.c` | What both launchers share: the names of keys and controller buttons, the line with the settings, and how they find a Steam Deck |
| `pc_deck.c` | A Steam Deck's first start: where the setup finds the ROM, also beside a changed one with the same name in it, the screen that asks for it, the first settings, and the names of the buttons |
| `pc_crt.c` | The CRT filters: each look with four frame sizes on four screens. The colors and the brightness hold, each line of the game has its dark edge, no strips of its own show, and the bars of a window stay black. With SDL's software renderer, and with `gpu` on the computer's own |
| `pc_system.c` | What differs between the systems: a stick's directions, the companion API with a client, file names with any letter, the mouse pointer, and the message when the game cannot start |

Then `pc.sh` starts the program itself. It must sync at its start and at its end. `recomplauncher.py` starts it as RecompLauncher does ([`recomplauncher.md`](recomplauncher.md)).

## The scenes

A scene gives a folder of its own to the program from the download, presses keys, and takes pictures. Then it checks what the program left: the settings file, the saves, the RAM in a save, the size of a picture, the notes of the player.

- `pc_scenes.py` has the list, for both systems: 34 scenes of the program, and the 22 scenes of the features from `android_scenes.py`.
- `linux_scenes.py` adds 11: the icon, controllers that Linux plays (`uinput`), with a motor that counts its pulses, and 5 for a Steam Deck (`L8`). Those change the screen to 1280x800, give the program Steam's marks and a copy of Steam's virtual controller, and change the screen back. Their first picture waits until the program draws (`drawn`), because before that the window shows the desktop. A picture of the game must have the console's colors, which a desktop has not.
- `windows_play.ps1` and `linux_play.py` are the players. Each runs in its machine, sends keys as a keyboard does, and reads the system's own sound level.

A full run prints 58 lines with `ok` on Windows and 68 on Linux. Those are the scenes, one check of what the download has, and on Windows one of the version.

## The launcher

`windows_launcher.ps1` and `linux_launcher.py` start the real launcher from the download and use it as a person does, with a real mouse and real keys. They find each control by the name that a screen reader reads (UI Automation on Windows, AT-SPI on Linux). So a control without a name fails too. Windows prints 53 lines with `ok`, Linux 61.

| Row | Part | What it proves |
|---|---|---|
| L1, L2 | `setup` | The first start asks for the ROM. A wrong file gets a message and changes nothing, six times in a row on Windows. The right one gives the Mac's game data and first settings, byte for byte. A ROM beside the program needs no question |
| L3 | `play` | Play starts the game, and it draws. Stop ends it, it saves, and the settings can open again |
| L8 | `deck` | With the marks of a Steam Deck the game starts with no launcher. The scenes `L8` play the game there |
| L4 | `style` | Classic and Modern write the files that the Mac's launcher writes. Another change makes it Custom |
| L4 | `pages` | A switch, a choice, a number, a slider and the aspect ratio write the right line. A feature says what it needs. A page gets its defaults again |
| L5 | `keys` | A key, a key of the number pad, a modifier alone and a combination. A key that the file cannot hold gets a message |
| L6 | `pad` | Linux: a button and a trigger of a controller go to the row. Windows: it says that no controller is there |
| L7 | `files` | A dropped sprite is Link's look. A folder with saves asks which ones to keep. The end of the sync keeps the files |
| L7 | `music` | The download shows how far it is, the tracks come, and the switch turns them off |

On Linux each part also fails when GTK prints a warning.

## The table

"Row" is the row in [`parity.md`](parity.md), which also names the pictures. The programs of `pc.sh` run on the Mac, Windows and Linux.

| Row | Feature | Program of `pc.sh` | Scene | Scene on |
|---|---|---|---|---|
| X1 | It builds with `-Werror` | each part builds first | – | – |
| X2 | The game's rules | `windows.sh game`, `linux.sh game` | – | – |
| S1 | The first start asks for the ROM | `pc_run` | `S1-rom` | Windows, Linux |
| S2 | A wrong ROM gets a message, and changes nothing | `pc_run` | `S2-wrong` | Windows, Linux |
| S3 | A dropped ROM, from a folder with a space and a letter outside ASCII | `pc_run` | `S3-drop` | Windows, Linux |
| S4 | The first settings: Modern and full screen | `pc_settings`, `pc_run` | `X4-first` | Windows, Linux |
| S5 | The setup runs again for a new ROM | – | `S5-again` | Windows, Linux |
| X3 | The game data equals the Mac's, byte for byte | `pc_run` | `X4-first` | Windows, Linux |
| X4 | The download has the program, its settings and the licenses, and nothing else | – | every scene plays it | Windows, Linux |
| X6 | A new download keeps the player's files: it has none of them | – | the check of the download | Windows, Linux |
| X5 | The version (Windows), the icon (Linux) | – | `X5-icon`, `X5-setup` | Linux |
| T1 | The ways into the settings: Escape, both sticks, the start menu, the mouse | `pc_run` | `T1-click`, `T1-menu` | Windows, Linux |
| T2 | After a change the game goes on at the same frame | `pc_run` | `T2-again` | Windows, Linux |
| T3 | The styles | `pc_settings`, `pc_screen` | `T1-click` | Windows, Linux |
| T4 | The Modern page, and a feature that misses what it needs | `pc_settings`, `pc_screen` | `T4-modern` | Windows, Linux |
| T5–T8 | General, Graphics, Sound, Features | `pc_screen` | `T5-general`, `T6-graphics`, `T7-sound`, `T8-features` | Windows, Linux |
| T9 | A key is recorded, with Ctrl and Shift too | `pc_screen` | `T9-keyboard` | Windows, Linux |
| T10 | A controller button is recorded | `pc_screen` | `T10-buttons`; `T10-pad` on Linux | Windows, Linux |
| T11 | A Switch controller shows its own letters | – | `T11-switch` | Linux |
| T13 | Each help text fits | `pc_screen`: 180 rows | – | – |
| T14 | Back to the default | `pc_settings`, `pc_screen` | `T14-default` | Windows, Linux |
| T15 | The file keeps its comments and line ends | `pc_settings` | T4 to T9 find no other line changed | Windows, Linux |
| T16 | A sprite or a track that is dropped on the settings | `pc_screen` | `T16-files` | Windows, Linux |
| T17 | The switch for orchestral music | `pc_screen`, `pc_music` | `T17-music` | Windows, Linux |
| T18 | A shader of the player's own | – | `P3-shader` | Windows, Linux |
| T19 | A settings file that cannot be written | `pc_settings` | `T19-locked` | Windows, Linux |
| T20 | The music from the web and from a zip: a lost connection, a stop, an ended link, bad zips | `pc_music` | `T20-download`, `T20-zip` | Windows, Linux |
| C1 | The keyboard, with Ctrl for the zoom | `pc_screen` | `C1-keys` | Windows, Linux |
| C2 | A controller, connected before and during the game | `pc_system`: the stick's directions | `C2-before`, `C2-connects` | Linux |
| C3 | The same places on an Xbox and a Switch controller | – | `C2-before`, `T11-switch` | Linux |
| C4 | Vibration | – | `C2-connects`: the motor gets a pulse | Linux |
| P1 | The game draws, and a wide picture fills the screen | – | `M2-field`, `P2-window` | Windows, Linux |
| P2 | Window, full screen, another shape, the scale | `pc_run`, `pc_system` | `P2-window`, `P2-size` | Windows, Linux |
| P3 | OpenGL | `pc_run` | `P3-opengl` | Windows, Linux |
| P6 | 60 frames a second | – | `P6-speed` | Windows, Linux |
| P7 | Sound | – | `P7-sound`: the system's own meter | Windows, Linux |
| P8 | A music track as PCM and as Opus | – | `P8-pcm`, `P8-opuz` | Windows, Linux |
| M1–M18 | The modern features | `windows.sh game`, `linux.sh game` for the rules | The next table | Windows, Linux |
| P10 | The CRT filters | `pc_crt` | `P10-monitor`, `P10-television` | Windows, Linux |
| M19 | The companion API, also with a slow client | `pc_system` | `M19-api` | Windows, Linux |
| M20 | The fog of war | `fog.py` in `game` | `M20-fog` | Windows, Linux |
| Y1 | Save and quit, then a cold start plays the file | – | `Y1-battery` | Windows, Linux |
| Y2 | A save from here goes on in the Mac's build | – | `Y2-save` | Windows, Linux |
| Y3 | The sync folder for the saves | `pc_sync`, and `pc.sh` with the program itself | `Y3-folder`, `Y3-question` | Windows, Linux |
| Y5, Y6 | The music and the sprites sync | `pc_sync` | – | – |

Not on a PC: Test Vibration (T12), the on-screen controls and the gear (C5 to C7), the phone's motor (C8), a camera at the screen's side (P4), a fold (P5), the stop in the background (P9), and a save that arrives while the game runs (Y4). `parity.md` says why.

The scenes of the modern features. "RAM" means that a check reads the game's state after the scene. "Picture" means that only your eyes check it, so look at it.

| Scene | Check | Scene | Check |
|---|---|---|---|
| `M1-item-bar` | picture | `M11-map` | RAM |
| `M2-field` | RAM | `M12-dungeon` | RAM |
| `M3-menu` | RAM | `M13-travel` | RAM |
| `M6-hud` | RAM | `M14-bird` | RAM |
| `M7-edge` | RAM | `M15-lock-on` | picture |
| `M8-zoom`, `M8-room` | RAM | `M16-jump`, `M16-attack` | picture |
| `M9-title` (files too, M4) | RAM | `M17-horse` (messages too, M18) | picture |
| `M10-gem` | picture | `C1-keys`, `C2-house` | RAM |

The lock-on, the horse and the pulses of the vibration also have checks of their rules in `game`: `lockon.py`, `horse.py`, `rumble.py`, `landing.py`. So has the fog of war: `fog.py`.

## What has no test, and why

- **A real PC with an Intel or AMD processor.** Both machines run on an ARM Mac. The scenes prove 60 frames a second there, and nothing about the speed or the graphics driver of a real PC.
- **A controller on Windows** (C2, C3, C4, T11, L6). Windows has no way to play one without a driver, and nothing gets installed in that machine. `windows.sh pc` sends the events of a stick and of buttons to the code. The connection itself has no test.
- **Vibration in a hand, and sound in an ear.** The tests stop at the motor's pulse and at the system's meter.
- **Wayland.** The program started and drew there, by hand, on 2026-12-25. Nobody played there, and no test does.
- **Other Linux systems.** The game needs the C library 2.35 or later, and the launcher GTK 4.6 and libadwaita 1.1. Only Debian 12 ran them.
- **A real Steam Deck** (L8). The tests give the marks of one, its screen size and a copy of its virtual controller. They do not have Steam, its Gaming Mode (gamescope), the Deck's own graphics driver or its real buttons.
- **RecompLauncher itself** (L9). The tests play its part. Nobody started our game from it.
- **Windows 10.** Only Windows 11 ran the launcher.
- **The system's file dialogs in the launcher.** The tests drop the files.
- **The dark look of the launchers.** Somebody looked at pictures once, on 2026-12-26. No test does. The title bar of the Settings window on Windows was not dark in them; the line that makes it dark came later.
- **The warning of Windows at the first start.** The program is not signed.
- **The page of the music, and its whole pack.** The tests use a server of their own.
- **Lines of code.** No tool counts them here, as `apple.py` does for the Apple apps. Nobody broke all of `pc/` line by line to see each test fail.

## Write a test

1. **Find the layer.** A rule or a file: a program of `pc.sh`. The way from a key to a result: a scene.
2. **A check in a program** is one line with a name that says what is true, as `check("a second sync does nothing", ...)`. Read the end of the nearest `pc_*.c` for the form. A check must run on all three systems.
3. **A scene** is one entry in `PROGRAM` in `pc_scenes.py`: the files beside the program, the steps, and the check.
   - A step is a key, how long to wait after it in milliseconds, and a name when you want a picture: `("ESC", 100), ("", 300, "settings")`.
   - A step with `@` is no key: `drop@<file>`, `click@<x>/<y>`, `size@<w>/<h>`, `get@<port>/<path>`, `lock@<file>`, and on Linux `pad@xbox`, `axis@...` and `button@...`.
   - `changed(files)` gives the lines of the settings file that are new. `ram(files)` gives the game's RAM from the save at the end.
4. **Name it after its row** in `parity.md`, such as `T9-keyboard`. Then `scenes <folder> T9` plays it alone.
5. **See it fail**, then write the code. For code that is there, break it in a copy.
6. Play it on both systems, look at the pictures, and change the table above.

What helps:

- Wait for a state, not for a time. Where only a time is possible, give a slow machine room.
- Link still ends a step in the first frames of some saves. The modern scenes wait half a second first.
- Use a save with no enemies for a scene that walks. `C2-house` has none.
- SDL2 looks for new controllers every 3 seconds, and makes its window again at the start of the game.
- A question from the program is a window of its own on Linux, and a popup of the game's window on Windows.

## What the tests found

Fixed:

- Windows launcher: a dropped file could end the launcher, at about one drop in ten.
- Linux launcher: a click on a switch did nothing while a download ran.
- Linux: the message that asks for the ROM showed nothing on a desktop without the old X11 fonts.
- Linux: the window had no icon.
- Both: a button that got the button it already had counted as a change.
- Both: with OpenGL, the picture stood at the edge of a window that was too high.
- Both: the mouse pointer showed over a full-screen game.
- Windows: the buttons of a message cut off their text.
