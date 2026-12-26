# The game on Windows and Linux

Each download has two programs:

- **The launcher**, in the platform's own framework: WinUI 3 on Windows, GTK 4 and libadwaita on Linux. It sets up the game, edits every setting, and starts the game.
- **The game**, with a settings screen inside it. It also works alone. `pc/` holds that part, in C and SDL2, the same for both.

A Steam Deck starts the game at once, with no launcher. [`steam-deck.md`](steam-deck.md) is the guide for its players. [`recomplauncher.md`](recomplauncher.md) is about RecompLauncher, another project's launcher. What works, with the evidence, is in `parity.md`.

## Build it for Windows, on the Mac

1. `brew install mingw-w64`: a compiler for Windows programs.
2. `tools/windows/package.sh` makes `build/windows/zelda3-windows-x64.zip`, the download for players (35 MB): `Zelda3 Launcher.exe`, `zelda3.exe`, `zelda3.ini`, `recomplauncher.json`, the licenses, and the folder `launcher`. `tools/windows/build-game.sh` makes only the game, with the names that a debugger needs. `tools/windows/build-launcher.sh` makes only the launcher.

The first build also makes SDL2 (`tools/windows/build-sdl2.sh`), which is linked into the program. The game needs nothing but Windows 10 or 11 on x64. Windows on ARM translates it. The programs are not signed, so Windows can warn at the first start.

The launcher needs Windows 10 version 1809 or later. It ran on Windows 11 only.

### The tools for the launcher

Microsoft's compiler for WinUI 3 runs only on Windows. So `build-launcher.sh` makes the shared C code on the Mac, and the app in a Windows machine of Parallels Desktop ("Windows 11", or the name in `ZELDA3_VM`). Nothing is installed there. All of it is in one folder, `%LOCALAPPDATA%\zelda3-tools`:

1. Do this once: unpack the .NET 11 SDK for Windows on ARM into `zelda3-tools\dotnet`. The file is `dotnet-sdk-11.0.101-win-arm64.zip` from builds.dotnet.microsoft.com (326 MB). Check its SHA-512 against Microsoft's page.
2. The first build gets the Windows App SDK 2.7.2 from nuget.org (about 350 MB) into `zelda3-tools\nuget`. Its license terms are Microsoft's. They are in the download too, in `launcher\licenses`.

To remove the tools, delete that folder.

The zip holds no ROM and no game data. The Visual Studio project (`zelda3.vcxproj`) is upstream's: it has an old SDL2 and no `pc/`, so it cannot build this program.

## Build it on Linux

1. `tools/linux/make-vm.sh` makes the machine for it in Parallels Desktop, once: Debian 12 for ARM, with a desktop. It downloads the image (266 MB) and the packages (more than 300 MB) from debian.org. It takes about 8 minutes. The machine sees no folder of the Mac. `tools/linux/ssh.sh` opens a shell there. `ZELDA3_LINUX_VM` names another machine than "Zelda3 Linux", for these scripts too.
2. `tools/tests/linux.sh package` builds there and brings the downloads for players here: `build/linux/zelda3-0.2-linux-x64.tar.gz` for Intel and AMD, and the same with `arm64`. The version comes from `android/app/build.gradle.kts`. Each has the folder `Zelda3` with `zelda3-launcher`, `zelda3`, `zelda3.ini`, `recomplauncher.json` and the licenses (2.7 MB). No ROM, no game data.

One machine builds both. Debian has a cross compiler for Intel and AMD, and Rosetta, which comes with the Parallels Tools, runs that program there.

The launcher uses the desktop's own GTK 4.6 and libadwaita 1.1, or later versions. Ubuntu 22.04, Debian 12 and newer systems have these versions, in the packages `libgtk-4-1` and `libadwaita-1-0`. A desktop other than GNOME may not have them installed. Then the launcher does not start, and the player starts `zelda3` or installs the two.

SDL2 is linked into the game, so the game needs only the C library, version 2.35 or later: Ubuntu 22.04, Debian 12, and Linux desktops from 2022 on. Debian 12 is the common denominator: a program built on a newer system asks for a newer C library. SDL2 finds the desktop's own X11 or Wayland, sound and controllers at the start. `tools/linux/build-game.sh` changes one line of SDL2: its message box also takes the font `fixed`, because it showed no message on a desktop without the old X11 fonts.

On any Linux with GCC or Clang and SDL2, `make WITH_PC=1` builds the program for that system. It also works on the Mac, in a copy of the repository, for a look at the screens.

## How it is made

- `pc/main.c` is the program's `main`. It runs the setup when the game data is missing, syncs the folder, and calls the game's own `main` (`zelda3_main`). After a changed setting it calls it again, and the game goes on at the same frame.
- `pc/screen.c` is the settings screen, `pc/settings.c` the settings file, `pc/setup.c` the setup, and `pc/sync.c` the sync with a folder that the player drops on the settings screen.
- `pc/music.c` downloads the orchestral music, or takes it from a zip that the player drops on the settings screen. The rules are those of the Apple apps (`MusicDownload.swift`). A track of the player's own ends the download. It runs the system's own `curl` with no window; Windows 10 and later have it. Not every Linux desktop has it: the settings screen then says that `curl` is missing. The part that came is `music-pack.part` beside the program. `ZELDA3_MUSIC_PAGE` names another page: every check sets it, so no check asks the real one.
- `pc/pages.c` has the pages, rows and texts of the settings, for the screen in the game and for both launchers.
- `settings_data.h` and `recomplauncher.json` are made from the launcher's list by `tools/settings/export.sh`. Never edit them by hand.
- The player's files are beside the program. An update replaces `zelda3.exe` and `zelda3.ini`, and keeps the rest.

The launchers, in `pc/launcher/`:

- `core.c` is what both share: the names of keys and buttons, and the settings in one line. The rules of the settings, the setup, the sync and the music are the same C files that the game uses.
- `linux/main.c` is the whole launcher for Linux, in C.
- `windows/` is the one for Windows, in C#. `Core.cs` calls the C code in `zelda3-core.dll`. `start.c` is `Zelda3 Launcher.exe`: it starts `launcher\Zelda3Launcher.exe`. When that ends with an error in its first 5 seconds, it starts the game.
- `console.h` finds a Steam Deck: by `SteamDeck` or `SteamGamepadUI`, which Steam gives its programs, and on Linux by the name of the device too.
- On a Deck the game does five things in its own way:
  - The setup looks for the ROM in the player's folders and on the memory card (`Setup_FindRom`). With none, a full screen says what to do, and B quits (`AskOnConsole`). Its letters are in `font.h`, because the game's own letters come from the ROM.
  - The first settings have the aspect ratio 16:10 when the screen has that shape.
  - The game's texts name the Deck's letters (`PcScreen_NameButtons`): the SNES has its A where the Deck has its B.
  - The settings screen names the controller's buttons from the start.
  - `main.c` sets `SDL_GAMECONTROLLER_ALLOW_STEAM_VIRTUAL_GAMEPAD` when Steam did not. Without it SDL2 leaves out Steam's virtual controller, which is all that a game gets of the Deck's controls.
- The launcher and the game never write the settings at the same time: while the game runs, Settings is off.
- A half second timer shows the state of a download. It sets a switch only when its value differs. GTK applies a click at the end of the switch's animation, and any set ends that early.
- In a drop, WinUI needs a deferral before the first `await`. Without it the files can be gone, and the launcher ended with an error, at about one drop in ten.

On Windows only:

- `src/platform/win32/zelda3.manifest` sets the code page to UTF-8. With it `fopen`, `stat` and `opendir` take names with any letter. Without it a sync folder such as `Žofie` is not found.
- The manifest also asks for the current controls. Without them a message cuts off the text of its buttons.
- `SDL_HINT_WINDOWS_DPI_SCALING` gives a window its size in points, so it is not tiny on a screen with small pixels, and it stays sharp.
- `src/companion_api.c` uses Winsock.

## Test it

`tools/tests/pc.sh` runs the parts on the Mac. `tools/tests/windows.sh` runs the real thing in a Windows machine of Parallels Desktop; the parts are in `pc-tests.md`. Its files are in `%LOCALAPPDATA%\zelda3-tests` there. They include the ROM, so end with `tools/tests/windows.sh clean`.

What we found on the way:

- `prlctl exec` refuses an output that is a file: put a pipe between. Now and then it answers 255 with a line `Prl…: …` and did not start the command. Then send it again.
- The Desktop, Documents and Downloads of the machine are the Mac's own folders. Tests stay out of them.
- The machine has four processors. While `windows.sh game` runs there, the program draws its first picture too late for a scene. Run one after the other.
- SDL2 cannot open a file that another program still writes, and `fopen` can. So the progress of a download reads its size with `fopen`.
- `stb_image` reads some bytes past the end of the packed data in a zip. Give it 8 more, or a good file gives "bad huffman code".
- On the Mac, the part of `pc.sh` with OpenGL stands still while the display sleeps. `caffeinate -u -d sh tools/tests/pc.sh` keeps it awake.
- `prlctl exec` also removes double quotes from a command. A file comes back best with `type` through a pipe.
- `powershell -Command -` runs a block of its input only after an empty line.
