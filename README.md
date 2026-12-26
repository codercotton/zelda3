# zelda3: Definitive Version

This is a fork of [snesrev/zelda3](https://github.com/snesrev/zelda3), the C port of the SNES game *A Link to the Past*. It adds native launchers for the Mac, Windows, and Linux, apps for Android, the iPhone, the iPad, and the Apple TV, and a set of optional modern features. With every new feature off, the game plays exactly like the original.

![The launcher's Settings: Modern, Classic widescreen, Classic, or your own mix](docs/images/launcher-styles.png)

https://github.com/user-attachments/assets/054a38ed-222d-4b50-8dcd-a35621f9ffba

**Version 0.2** runs on macOS, Windows, Linux, the Steam Deck, Android, iOS, iPadOS, and tvOS. [Download it](https://github.com/codercotton/zelda3/releases/latest), then follow [the install guide](docs/install.md).

**You need your own ROM.** The ROM is not here, and no download has any of the game's levels, pictures, sounds, or dialogue in it. Please do not ask where to get one. See [What you need](#what-you-need).

This is an unofficial fan project. It has no connection with Nintendo, and Nintendo has not approved it.

> **Yes, this is vibe coded.** I also have 25 years of experience as a developer, and I built it with a solid TDD harness, which is included. The harness plays the real game with no window. It compares the pictures with the original game and the memory with your ROM's own code. [Run it yourself](#test-it), or [point your own agent at it](#extend-it-with-your-own-agent).

## Thank you, snesrev and everyone upstream

This fork exists only because of the work that others did first.

- **[snesrev](https://github.com/snesrev) and the [contributors of zelda3](https://github.com/snesrev/zelda3/graphs/contributors)** took the whole game apart and wrote it again in C, with every part of the original in it. They also built the check that runs the original machine code beside the C code and compares the RAM after each frame. Everything here stands on that. Widescreen, shaders, the 240 line mode, the sharp mode 7 map, MSU-1 music, item switching on L and R, and many fixes for the original game's bugs also come from them.
- **[LakeSnes](https://github.com/elzo-d/LakeSnes) by elzo-d**: the picture and sound chips (PPU and DSP) of the SNES.
- **spannerism's Zelda 3 JP disassembly**, and the other disassemblies that gave names to the game's functions and variables. Upstream thanks them, and so do we.
- **[SDL2](https://www.libsdl.org/)**, **[Opus](https://opus-codec.org/)**, **[stb](https://github.com/nothings/stb)**, and gl_core, which the game uses.
- **The sprite artists** of the [sprites-gfx collection](https://snesrev.github.io/sprites-gfx/), for the looks that Link can wear.
- **[Master Orchestral Set by JUD6MENT](https://www.youtube.com/watch?v=Vd-RK6hgg_U)** (August 2023): the music in our video, and the pack that the game can download. Its page credits the artists of each track, among them The Noble Demon, Zreo, The Game Brass, Taylor Davis, and Hyrule Symphony.
- **ZeldaAlttPSNESRecomp**, another project, showed that the overworld can be one space. We studied the idea and wrote our own code.

If you like this fork, please give [the original](https://github.com/snesrev/zelda3) a star too. Its Discord server is https://discord.gg/AJJbJAzNNJ. Please report bugs of this fork here, not there.

## Features

The launcher has three styles. **Modern** turns the features on, except a few choices such as "Show all secrets on the map". **Classic widescreen** is the original game on a wide screen. **Classic** is the original game in 4:3. You can also turn each feature on or off by itself.

**The screen**

- Widescreen with a camera that never shows black sides outdoors, and the hearts and counters in the corners.
- Zoom out, up to twice as much of the world, outdoors and indoors. You can change it while you play.
- A seamless overworld: Link walks from one area to the next with no stop. Doors between dungeon rooms do not stop the game either, when zoom out is on.
- A HUD that hides until something on it changes.
- CRT filters: scanlines, a monitor, or a television, on every platform. No style turns one on.

**Maps and menus**

- Sharp, detailed maps of the world and of each dungeon floor, with your trail, pins with notes, and the secrets you found.
- A start menu, a file select screen, and an item bar in the same sharp style.
- Fast travel from the map with the flute's bird, also in the Dark World.
- Fog of war, if you want it: places you have not seen are dark while you play. No style turns it on.

**Play**

- Lock-on, a short jump, and a jump attack.
- Rhiannon, a horse that Link can call once he has the Master Sword. She gallops, leaps low fences, and charges.
- A gem that pulses near secrets you have not found.
- Vibration for hits, sword swings, landings, explosions, and doors: in your controller, or in the phone when no controller is connected.

**Your devices**

- On-screen controls for phones and tablets: a D-pad and all the buttons show over the game, so you need no controller.
- The game data, the saves, the character sprites, and your own music pack can go between your Mac, iPhone, iPad, and Apple TV through your own iCloud. Then only one device needs the ROM. The Mac download syncs between your Macs. To include an iPhone, an iPad, or an Apple TV, build all of them with your own Apple developer account ([why](docs/icloud-saves.md)).
- On Windows, Linux, and Android, choose a folder that a tool such as Syncthing or Dropbox keeps the same on your devices. The game syncs the saves, the sprites, and the music with it.
- Orchestral music: one switch downloads the [Master Orchestral Set by JUD6MENT](https://www.youtube.com/watch?v=Vd-RK6hgg_U) from its own page (553 MB), and the game plays it in place of its own music. You can use another MSU-1 pack too. No pack is part of this project or of its downloads.
- A small local web page with the game's state, for a second screen or a stream. It is off by default, and only your own computer can read it.

Each feature, its key, and its limits are in [docs/modern-features.md](docs/modern-features.md).

## What you need

- Your own copy of the US version of the game as a file (`.sfc` or `.smc`). Its SHA-1 is `6D4F10A8B10E10DBE624CB23CF03B88BB8252973`. The launcher checks it.
- A Mac with macOS 15 or later, a PC with Windows 10 or 11, Linux from 2022 or later, a Steam Deck, or Android 10 or later. For the iPhone, the iPad, and the Apple TV: iOS 27, iPadOS 27, or tvOS 27, and a Mac with Xcode 27 to build the app.

The game reads its levels, pictures, and sounds out of your file once and keeps them on your device. After that it does not need the file.

## Install

| Your device | The file on the [Releases page](https://github.com/codercotton/zelda3/releases/latest) | Then |
| --- | --- | --- |
| Mac | `zelda3-0.2-macos.zip` | Move the app to Applications and open it. Apple checked it (notarized). |
| Windows | `zelda3-0.2-windows-x64.zip` | Extract it and start `Zelda3 Launcher.exe`. Windows can warn, because the program is not signed. |
| Linux, Intel or AMD | `zelda3-0.2-linux-x64.tar.gz` | Extract it and start `zelda3-launcher`. |
| Linux, ARM | `zelda3-0.2-linux-arm64.tar.gz` | The same. |
| Steam Deck | `zelda3-0.2-linux-x64.tar.gz` | Put it on the Deck in Desktop Mode and add it to Steam: [the Deck's guide](docs/steam-deck.md). |
| Android | `zelda3-0.2-android-universal.apk` | Open it on the phone and allow the install. |
| iPhone, iPad, Apple TV | No download | [Build it with Xcode](#the-iphone-ipad-and-apple-tv-app). |

**[The install guide](docs/install.md)** has every step, the warnings you can see, updates, and where your saves are. On the first start, choose your ROM and click **Play**.

## Build it yourself

### Set up Xcode

We build with Xcode 27.3, the newest release in December 2026. It needs macOS Tahoe 26.6 or later ([Apple's table](https://developer.apple.com/support/xcode/)). Get it from the Mac App Store, open it once, and then run:

```sh
sudo xcode-select -s /Applications/Xcode.app
sudo xcodebuild -runFirstLaunch
```

The Command Line Tools alone are not enough. The scripts download the SDL2 source from its official release and check it.

### The Mac app

```sh
git clone https://github.com/codercotton/zelda3.git
cd zelda3
launcher/build-app.sh --adhoc
open "launcher/build/Zelda3 Launcher.app"
```

To install it, copy `Zelda3 Launcher.app` to your Applications folder. A build with `--adhoc` runs on the Mac that built it and has no iCloud.

### The iPhone, iPad, and Apple TV app

One Xcode project builds all three. A simulator needs no Apple account:

1. Get the simulators, if Xcode does not have them yet, and build SDL2:

   ```sh
   xcodebuild -downloadPlatform iOS
   xcodebuild -downloadPlatform tvOS
   tools/ios/build-sdl2.sh iphonesimulator appletvsimulator
   open ios/Zelda3.xcodeproj
   ```

2. In Xcode, choose the scheme Zelda3 and a simulator, and click Run. The app asks for the game data.
3. Give the iPhone or iPad simulator your ROM, and run the app again:

   ```sh
   cp zelda3.sfc "$(xcrun simctl get_app_container booted com.tenneytech.zelda3 data)/Documents/"
   ```

To install it on your own iPhone, iPad, or Apple TV:

1. You need a paid Apple developer account, because the app uses iCloud.
2. Put your own team, bundle ID, and iCloud container in the project. [docs/ipad-build.md](docs/ipad-build.md#your-own-apple-account) lists the places.
3. Build SDL2 for real devices: `tools/ios/build-sdl2.sh iphoneos appletvos`.
4. Connect the device and turn on Developer Mode on it (Settings, Privacy & Security).
5. In Xcode, choose the device and click Run.
6. On an iPhone or iPad, tap **Choose ROM…** and pick your ROM. The picker shows what the Files app shows: the device, iCloud Drive, and other cloud folders. No Mac app is needed for this. The Apple TV gets the game data from your iCloud, after a Mac build with your team or an iPhone or iPad put it there.

The commands to do this with no Xcode window are in [docs/ipad-build.md](docs/ipad-build.md) and [docs/apple-tv-build.md](docs/apple-tv-build.md).

You can play with a keyboard, a controller, or the on-screen buttons. The on-screen buttons show by themselves on an iPhone with no controller. On an iPad you turn them on: touch the screen, tap the gear, and set **On-Screen Controls**.

### Only the game, with no launcher

You need SDL2 (`brew install sdl2`). Put your ROM in this folder as `zelda3.sfc` first.

```sh
make
./zelda3
```

### Windows, Linux, and Android

[docs/pc-build.md](docs/pc-build.md) has the steps for the Windows and Linux downloads, and [docs/android-build.md](docs/android-build.md) the ones for the Android app. On Linux with GCC and SDL2, this makes the game with its settings screen:

```sh
make WITH_PC=1
./zelda3
```

### Nintendo Switch

Upstream's steps are in [BUILDING.md](BUILDING.md).

## What we tested

| System | State |
| --- | --- |
| macOS, Apple silicon | We play and test here. |
| macOS, Intel | The app has an Intel part. Nobody tried it on an Intel Mac. |
| iPad Pro, Apple TV 4K | The game runs on real devices, with some checks still open. |
| iPhone | The game runs on one real iPhone. Known problem: it can be silent after you open the app. To bring the sound back, change a setting and close Settings. |
| Android | Our tests play the game on emulators and on one real Galaxy phone. No real controller was tried. |
| Windows | Our tests play the Windows program and click through the launcher in Windows 11, in a virtual machine. Nobody tried a real PC yet. |
| Linux | The same, in Debian 12, for Intel and AMD and for ARM. |
| Steam Deck | Nobody tried a real one. We tested with its screen size and a copy of its controller. |
| Nintendo Switch | Upstream supports it. Nobody built this fork there. |

If you try it on a system that we did not, please [tell us how it went](https://github.com/codercotton/zelda3/issues).

## Controls

These are the default keys. You can change the keys and the controller buttons in the launcher, under Settings, Advanced.

| Button | Key | Button | Key |
| --- | --- | --- | --- |
| D-pad | Arrow keys | A | X |
| Start | Return | B | Z |
| Select | Right Shift | X | S |
| L | C | Y | A |
| R | V | | |

With the Modern style:

| Do this | To get this |
| --- | --- |
| Hold R | The item bar. Release R to take the item. |
| Hold L | Lock on to an enemy. |
| A, with nothing in front of Link | Jump. B in the air is the jump attack. |
| X | The map. With an item on X, Select opens it. |
| Select + L or R, or Cmd - and Cmd = | Zoom out and in. |
| Start | The menu, with "Save and quit". |

More keys:

| Key | What it does |
| --- | --- |
| Shift+F1 to Shift+F10 | Save a snapshot |
| F1 to F10 | Load a snapshot |
| P | Pause |
| Tab | Fast forward |
| Option+Return | Full screen on or off |
| Ctrl+R | Reset |

The rest is in the `[KeyMap]` part of `zelda3.ini`.

## Test it

`tools/tests/run.sh` builds the game and plays it with no window. It compares 72 pictures with the upstream game, compares the RAM with your ROM's own code, and checks rumble, landings, dungeon doors, the seamless overworld, the lock-on, the horse, and the maps. It needs your ROM and takes about a minute and a half. See [tools/tests/README.md](tools/tests/README.md).

The launcher's own tests need no ROM: `cd launcher && swift test`. The tests of every platform are in [docs/testing.md](docs/testing.md).

## Extend it with your own agent

The repo is ready for coding agents. [CLAUDE.md](CLAUDE.md) tells an agent how the code is made, which rules it must keep, and how to build and test. `AGENTS.md` is a link to the same file, so Claude Code, Codex, Cursor, and other agents that read either name find it.

1. Fork this repo, clone your fork, and put your ROM in it as `zelda3.sfc`. Git ignores the ROM and the game data, so they stay on your computer.
2. Run `tools/tests/run.sh` once. It must end with "All checks passed." before you change anything.
3. Start your agent in the folder and ask for one feature. For example:

   > Read CLAUDE.md. Add a setting that makes Link's boomerang fly farther. Put it behind its own key in `zelda3.ini`, off by default, and add it to the launcher. Write a check first that plays the game with `tools/headless.c` and fails. Then write the code until the check passes. Run `tools/tests/run.sh` and the launcher's tests at the end.

4. Let the agent see the game. The headless runner takes a list of button presses, saves pictures, and prints Link's place and any byte of the game's memory. The top of [tools/headless.c](tools/headless.c) lists its options.
5. Play it yourself before you keep it. The checks do not tell you if a feature is fun.

Keep these rules, and tell your agent to keep them:

- A new feature has its own key and is off by default. With every feature off, the game must stay equal to the original, and `tools/tests/classic.sh` must pass.
- Never commit the ROM, `zelda3_assets.dat`, or other people's music and sprites.
- Run the tests in a copy of the game folder, as `tools/tests/run.sh` does, so they never touch your saves.

[docs/modern-tracker.md](docs/modern-tracker.md) has each feature, how it works, and how it was checked. [tools/tests/README.md](tools/tests/README.md) shows how to write your own check.

## License

MIT, as upstream: see [LICENSE.txt](LICENSE.txt). It covers the code here. It does not cover the original game, which belongs to Nintendo. *The Legend of Zelda* and *A Link to the Past* are names of Nintendo.
