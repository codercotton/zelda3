# The one-app build (macOS)

`Zelda3 Launcher.app` is the launcher and the game in one program, as the iPad app is (`docs/ipad-build.md`). A player needs only the app and their own US ROM. The app needs no Homebrew, no Python and no game folder.

## What is in the app

- `Contents/MacOS/Zelda3Launcher`: the one program. It is the launcher (SwiftUI) with the game and SDL2 linked in. With `--game` as its first argument it is the game, and it takes the game's own arguments after that (`--game --extract-assets`). The launcher starts it that way for setup and for Play, as a second process. So the game's `exit` calls and its global state stay out of the launcher.
- `Contents/Resources/zelda3.ini`: the default settings (the template).

The program is universal (arm64 and x86_64) and runs on macOS 15 and later. It links only system libraries. On a Mac with the team's "Apple Development" identity, Xcode signs the app for the team, so the app can keep the saves in iCloud (`docs/icloud-saves.md`). Else the app has an ad-hoc signature. Both are enough on the Mac that built it. For another Mac, see "The app for other people".

## Build it

1. Run `launcher/build-app.sh`.
2. The script runs `tools/macos/build-sdl2.sh`. It builds SDL2 2.32.10 as a static universal library in `build/sdl2`. It uses `build/deps/SDL2-2.32.10.tar.gz`, downloads it when it is missing, and checks its SHA-256. It skips the build when that version is already built.
3. The script runs `tools/macos/build-game.sh`. It builds the game as the static library `build/universal/libzelda3.a` from a fresh copy of the sources, so the objects of a normal `make` stay as they are. The game's `main` has the name `zelda3_main` in it (`ZELDA3_MAIN` in `src/main.c`).
4. The script builds the launcher for both architectures with the game inside: `-Xcc -DGAME_INSIDE` turns on the game mode (`launcher/Sources/GameMode`), and `-Xlinker` flags add the game library and what SDL2 needs. A plain `swift build` or `swift test` needs none of this: it makes a launcher with no game inside.
5. The script puts everything in `launcher/build/Zelda3 Launcher.app`. It fails when the program needs a library outside the system, or a macOS newer than 15. Then it signs the app ad hoc.
6. With an "Apple Development" identity on the Mac, the script lets Xcode sign the app for the team (`launcher/Zelda3Launcher.xcodeproj`, log in `build/mac/sign.log`) and takes Xcode's copy. `launcher/build-app.sh --adhoc` leaves this step out.

7. `launcher/build-app.sh --release` makes the app for other people in place of step 6 (below).

`build/` is git-ignored.

Pass extra compiler flags to `make` in `CC`, never in `CFLAGS` on the command line. A command-line `CFLAGS` drops the Makefile's `-I .` and the SDL flags.

## The app for other people

`launcher/build-app.sh --release` signs the app with the team's Developer ID and gets it notarized: Apple checks it for malicious software. macOS then opens it on any Mac with one normal question, and the app has iCloud. So the saves, the game data, the sprites and the music sync between a player's own devices.

- The script makes an Xcode archive, and Xcode signs it and sends it to Apple (`Resources/ReleaseOptions.plist`). It goes to Apple only. The script then waits up to 20 minutes for the approved app and puts it in `launcher/build`. The log is `build/mac/release.log`.
- Xcode must be signed in to the developer account. The account holder's Xcode makes the Developer ID certificate and the profile by itself the first time. Apple keeps the key of that certificate, so it is not in the Mac's keychain, and `security find-identity` does not list it. The developer's name is visible in the app's signature.
- Notarization needs the hardened runtime, so every build that Xcode signs has it (`ENABLE_HARDENED_RUNTIME` in the project).
- This app uses CloudKit's Production environment. Copy the record types there before the first release (done on 2026-12-26): <https://icloud.developer.apple.com/>, CloudKit Database, the container `iCloud.com.tenneytech.zelda3`, Deploy Schema Changes, Deploy. Do it again after a change to a record type. Without it, CloudKit answers `Cannot create new type … in production schema`, and only the saves sync, through iCloud Drive. A record type in Production stays there for good.
- The builds from Xcode for our own devices use the Development environment. The two do not share the game data, the sprites, the music or the Apple TV's saves. iCloud Drive is the same for both.
- The zip for the public release has the app and `pc/recomplauncher.json` beside it. The command is in `recomplauncher.md`. Never put that file in the app: it breaks the signature.
- Another developer needs their own team, bundle ID and iCloud container in the project, and players of the two apps do not share data.

Checked on 2026-12-26 (`44c49e4`): Apple approved the app in about a minute. `spctl -a -vv` says `accepted`, `source=Notarized Developer ID`, also for a copy from a zip. The certificate ends on 2028-01-25 and the profile in 2044. The app has no path of this Mac and no list of devices. The copy made the game data (byte-equal), ran the game and drew each window, and `tools/tests/mac_app.py` passes with the hardened runtime. The record types are in Production since the same day. With the approved app, in test zones there and with scratch folders as two devices: saves, a newer save, two music tracks and a sprite arrive byte-equal. Not checked: the game data there (`GameFile`), and another Mac.

## Where the app finds the game

`GameInstall.locate` looks in this order:

1. A source folder above the app. The app in `launcher/build` uses the repo, so `make` builds stay in use during development.
2. The game inside the app (`GameInstall.bundled`: the app's own program, with `--game`). The game's files go in `~/Library/Application Support/Zelda3`: `zelda3.ini`, `zelda3.user.ini`, `zelda3.sfc`, `zelda3_assets.dat` and `saves/`.
3. The folder the player chose before.
4. `~/code/zelda3`.

The game reads its settings, assets and saves from its current folder. So at start the app copies its `zelda3.ini` into the Application Support folder (`GameInstall.prepare`). A copy that differs, from an older app, is replaced. The launcher never writes `zelda3.ini`; the player's settings go in `zelda3.user.ini`.

## Setup in the one-app build

1. The player chooses the ROM. `RomCheck` checks its SHA-1. A 512-byte copier header is allowed.
2. The app copies the ROM to `zelda3.sfc` in the Application Support folder.
3. The app runs its own program there as the game: `Zelda3Launcher --game --extract-assets`. It takes less than a second.
4. The app applies the Modern style and turns on full screen (`Preset.firstLaunchValues`).

## The asset extractor

The game makes `zelda3_assets.dat` itself (`src/extract.c`, `src/extract_dungeon.c`, `src/extract_overworld.c`, `src/extract_text.c`):

- `zelda3 --extract-assets [rom]` writes `zelda3_assets.dat` in the current folder and quits. The ROM defaults to `zelda3.sfc`.
- When `zelda3_assets.dat` is missing at start and `zelda3.sfc` is there, the game makes the file first.
- `make` makes the file with the new game when it is missing.

The extractor makes the same file, byte for byte, as `assets/restool.py --extract-from-rom` (683,888 bytes, 165 assets). The Python tool extracts the ROM to text and images, then compiles them back. For the one supported ROM, most of those round trips give back the ROM's own bytes. So the C code copies those tables, and rebuilds only what the round trip changes: the room and sprite lists, the overworld tables, the dialogue and the sound bank ranges.

The extractor checks the ROM's SHA-256 and checks the asset names against `kAssets_Sig` in `src/assets.h`. When the Python tool or the asset list changes, build both and compare the files with `cmp`.

## Test it from a clean folder

1. Copy the app out of the repo: `ditto "launcher/build/Zelda3 Launcher.app" <scratch>/Zelda3\ Launcher.app`.
2. Run its `Contents/MacOS/Zelda3Launcher` with these options:
   - `--data-folder <path>`: the game's files go there, not in Application Support.
   - `--setup-with-rom <rom>`: setup runs at start with no clicks.
   - `--snapshot <folder>`: saves PNGs of the windows and quits.
   - `--play`: the launcher starts the game at once, with no click.
   - `--game`: the program is the game. Run it in a data folder. With `CompanionApi` set there, `curl` reads the game's state.
3. Compare the new `zelda3_assets.dat` with a known-good one (`cmp`).
4. Look at `first-open.png`. It shows "Ready to play" when setup worked.

To check the game logic of the universal build, link `tools/headless.c` against the objects in `build/universal` (with `build/sdl2/bin` first in `PATH`). Then run the classic checks with `arch -arm64` and `arch -x86_64`.

## Limits

- The ad-hoc signature works only on the Mac that built the app, and the team's development signature only on the Macs that the team's profile names. Gatekeeper blocks these two on other Macs.
- The Windows project (`zelda3.vcxproj`) lists the extractor and our other newer source files, but nobody built it yet.
