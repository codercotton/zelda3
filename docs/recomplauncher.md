# RecompLauncher

[RecompLauncher](https://github.com/elripalda/RecompLauncher) is another project's launcher (GPL v3). It lists PC ports, installs them from their GitHub releases, sets them up and starts them. It reads one file from the release, `recomplauncher.json`. This page says what our file does and how to test it.

Nothing is listed there yet.

## What the player gets

1. RecompLauncher installs the download and asks for the ROM.
2. It runs our setup step, with no window. The step makes the game data and the first settings (Modern, full screen).
3. Its page for the game has the style, the aspect ratio, full screen and the sound. "Show Advanced Options" has all the others.
4. Play starts the game at once, with no launcher of ours.

Some settings are only in the game's own settings screen: the keys, the controller buttons, the look of Link, a shader and the orchestral music. RecompLauncher has no fitting control for our lists of keys. In the game press Start and choose Settings, or press Escape or both sticks. The Mac game has no such screen: there the player changes these in our own launcher, which has files of its own.

## The file

`pc/recomplauncher.json` is made from the launcher's list of settings by `tools/settings/export.sh`, as the lists for Android and the PC are. Never edit it by hand. `export.sh --check` fails when it is old. The code is `recompFile` in `tools/settings/Sources/export-settings/main.swift`.

- A choice writes the same text that our launchers write. A style writes all the settings that it manages.
- One file is for all systems: `zelda3.exe`, `zelda3` and `Zelda3 Launcher.app` are in one list, and RecompLauncher takes the one that is there.
- Android is not in it. RecompLauncher takes an app for Android with no such file.

A style matches only when all its settings match. At 16:10, or with another zoom, RecompLauncher shows no style.

## What the program does

RecompLauncher sets `RECOMPLAUNCHER_DATA`, the only folder that the game may write in. It is `recompdata` inside the game's folder.

- With `RECOMPLAUNCHER_DATA` the program works in that folder: the ROM, the game data, the settings, the saves, the sprites and the music. It copies the template `zelda3.ini` there at each start.
- `--prepare [rom]` is the setup step. It prints `progress 0.1 …` and `progress 1 …`. For a wrong ROM it prints `wrong-input game` with the reason, and ends with 1. With no ROM it takes the one that it kept. The settings of the player stay. `--prepare` also works without RecompLauncher, in the program's own folder.
- The Mac app does the same (`launcher/Sources/Zelda3Launcher/RecompLauncher.swift`). It then has no launcher window and no iCloud. RecompLauncher copies the saves itself.

## The downloads

- **Windows and Linux:** the package scripts put the file beside the program.
- **Mac:** the file goes **beside** the app in the zip, never inside it. A file added inside breaks the app's signature. The name of the zip must have `macos` in it. After `launcher/build-app.sh --release`:

```bash
mkdir -p build/mac/zip && cp -R "launcher/build/Zelda3 Launcher.app" pc/recomplauncher.json build/mac/zip/ && ditto -c -k --norsrc build/mac/zip build/mac/zelda3-macos.zip
```

RecompLauncher asks for one AppImage on Linux, and also takes a `.tar.gz`. Ours stays a `.tar.gz`.

## Ask for the listing

The form takes the GitHub account that the project belongs to. The steps are from their guide of 2026-12-26 (`docs/DEVELOPERS.md`, "Get listed"):

1. Publish the release. Each download must have `recomplauncher.json` in it, and the source must be public.
2. Make a free [developer account](https://recomplauncher.com/developers?signup=1) and sign in with GitHub. A person there approves each account.
3. Fill in the [form](https://recomplauncher.com/submit?platform=pc): the link to our repository, then the builds. Switch on Windows, macOS, Linux and Android. It reads the names of the files from the newest release. Use `*` for the version.
4. They review it, and answer by e-mail. A link to a VirusTotal report of each file makes that faster.
5. When the game is listed, put their "Get it on RecompLauncher" badge in the README. Each new release then reaches their players by itself.

They ask for an AppImage on Linux and call a `.tar.gz` "only a backup". An Android app needs the same signature in every release and a higher `versionCode`.

## Test it

`tools/tests/recomplauncher.py` plays the part of RecompLauncher on an unpacked download. It runs the setup step with a wrong ROM, with the right one and with none. It compares the game data, the first settings and each style with the launcher's own files. Then it presses Play, and looks for files outside the data folder.

| Command | What it runs |
|---|---|
| `tools/tests/pc.sh` | The program for the PC, on the Mac |
| `tools/tests/linux.sh recomp` | Both Linux downloads, in the Linux machine |
| `tools/tests/windows.sh recomp` | The Windows program, in the Windows machine (`recomplauncher.ps1`; it leaves out the styles) |
| The line below | The Mac app, after `launcher/build-app.sh --adhoc` |

```bash
rm -rf build/recomp-mac && mkdir build/recomp-mac && cp -R "launcher/build/Zelda3 Launcher.app" pc/recomplauncher.json build/recomp-mac/ && python3 tools/tests/recomplauncher.py build/recomp-mac zelda3.sfc zelda3_assets.dat android/app/src/test/resources
```

On 2026-12-26 the file passed RecompLauncher's own JSON schema (`docs/recomplauncher.schema.json` in their repository). The schema is not in our repository, because of its license. Check the file against it again after a change to `recompFile`.

**RecompLauncher itself never ran our game.** Its Developer tab checks a folder with the game ("Add a build"), and it needs their launcher on this computer.
