# Automated tests for the Apple apps

The tests for the Mac launcher and for the app on the iPhone, the iPhone Duo, the iPad and the Apple TV: what each feature has, and what has no test and why. The game itself has its own checks (`tools/tests/README.md`).

## Run them

```sh
tools/tests/apple.py
```

It runs every test on this page at the same time, on the Mac and on four simulators, and prints what failed and which lines of code the tests ran. It takes about 4 minutes on an M-series Mac with the builds from the run before, and some minutes more the first time. Name the parts to run only those: `tools/tests/apple.py launcher iphone`. The parts are `launcher`, `mac`, `iphone`, `duo`, `ipad` and `tv`.

- It needs your own ROM as `zelda3.sfc` in the root folder of the repo, and says so when it is missing. It makes the game data from the ROM. No ROM and no game data is in a test target.
- It uses simulators of its own (`Zelda3 Tests iPhone` and so on), makes them at the first run, and shuts down the ones that it started. It touches no real device. Every checkout on this Mac uses the same simulators, so a second run waits for the end of the first.
- The Mac part shows the launcher's window for some seconds. The launcher's tests open the system's file window for a moment.
- The logs, and the results with the pictures, are in `build/apple-tests`.

## The numbers

"Full coverage" means: every feature in the table below has a test that fails when the feature breaks, or a written reason why it cannot have one. The line coverage is a second number. It shows code that no test runs. It does not prove a feature.

| Code | 2026-12-25, before | After |
|---|---|---|
| `LauncherCore` | 803 of 1172 lines, 68.5% | 1449 of 1489 lines, 97.3% |
| The launcher (`Zelda3Launcher`, `GameMode`) | 0% | 1507 of 1864 lines, 80.8% |
| The iPhone, iPad and Apple TV app (`ios/Zelda3`) | 0% | 640 of 691 lines, 92.6% |
| Tests | 76 | 174 for the launcher, 50 for the app (32 on the Apple TV), 4 checks of the real Mac app |

`tools/tests/apple.py` prints these numbers, by file. The first version of this page had 64.0% for `LauncherCore` at the start: another way to count the same lines. The lines with no test are:

- `PlayersCloud.swift`, and `GameCloud.database`: the way to the real iCloud.
- `Zelda3LauncherApp.swift`, `Snapshot.swift` and the part of `GameMode.c` with the game inside: `mac_app.py` runs them in the real app, and its lines are not counted.
- `Rumble.swift`: a simulator and its controller have no motor.
- `cloudNews` in `Host.swift`: limit 1 below.
- The system's own dialogs, and errors that a test cannot make.

**Each new test was seen to fail.** We broke the code on purpose, one line at a time, and ran the test that must notice:

- The launcher and `LauncherCore`: 121 breaks, all noticed.
- The iPhone, iPad and Apple TV app: 126 breaks, 124 noticed. The other two are limits 2 and 5 below.
- The real Mac app: 9 breaks, 7 noticed by `mac_app.py`. The launcher's own tests notice one more, a Play that does not sync first. The last one is limit 4.

## How the tests work

Each kind proves what the kind above it cannot.

1. **Unit tests** (`launcher/Tests/LauncherCoreTests`, `swift test`). They run in seconds. Logic belongs in `LauncherCore`, where they reach it.
2. **Tests of the launcher app** (`launcher/Tests/Zelda3LauncherTests`, `swift test`). The model, the setup, the runner with small scripts in place of the game, the key capture, and the screens in a window that does not show. They read and press a screen as VoiceOver does.
3. **Tests inside the app** (`ios/Zelda3Tests`). They run in the app's process in a simulator, in place of the game. They reach UIKit code and the game's own C code: the settings screen with every row, the on-screen controls, the safe areas, SDL2's controllers, and the game's settings parser.
4. **UI tests** (`ios/Zelda3UITests`). They start the real app in a simulator, press what a player presses, and read what the game does. The game tells its state through its companion API (`CompanionApi`), and the test reads the app's files and the picture on the screen.
5. **The real Mac app** (`tools/tests/mac_app.py`). A Debug build with the game inside, with a game folder, a home folder and a bundle ID of its own.

**A stand-in for iCloud.** `TestCloud` (`LauncherCore`, Debug builds only) is a folder that acts as the player's iCloud: `drive` is iCloud Drive and `zones` is CloudKit. Unit tests make their own. A Debug app uses the folder that `ZELDA3_TEST_CLOUD` names, so a UI test can be "the other device" or take the network away. The real iCloud never sees a test. The stand-in also has no music pack from the web (`webMusic`): the real one is a download of 553 MB, and it starts when the music switch is on and there are no tracks.

**To write a UI test**, read this first:

- Put what a screen contains in a test inside the app, and only the ways between the screens and the game in a UI test. A list that scrolls under a robot finger is slow and unsteady. `Screen` in `ios/Zelda3Tests` makes the screen tall enough for all rows. When a UI test must scroll, use a short drag, not a swipe, scroll back when the element went behind the bar, and tap only when the element is clear of the bar and its frame no longer changes. A tap on a list that still moves only stops it (`thePlayerChoosesAZipOfTracks`).
- Wait for an element before you touch it. A tap on a missing element ends the test runner, and macOS shows "quit unexpectedly".
- Never block for more than half a second in one call. The system ends a runner that does not answer.
- End the app with `app.terminate()`, never with `kill`. The system takes a `kill` for a crash, and 20 seconds later the test that runs then loses its app.
- Leave the app with `game.home()`. An iPhone Duo whose hinge moved takes no press of the Home button.
- The suite trait `.endsItsApp` ends the app after each test. Without it, the next start is lost now and then.
- A filter needs the `()` of the test's name: `-only-testing:Zelda3UITests/PlayTests/name()`. A filter that matches nothing runs no test and passes. `apple.py` fails when a part ran no test.
- Break the code on purpose and see the test fail.

## The table

M = Mac, P = iPhone, D = iPhone Duo, I = iPad, T = Apple TV. "unit" and "launcher" run once, on the Mac, and prove the code that all the apps share. "app" is a test inside the app, "UI" a UI test, and both run on every device that the row names. A dash: the feature is not on that device. A number in brackets is a limit, below the table.

### 1. The saves

| Id | Feature | M | P | D | I | T |
|---|---|---|---|---|---|---|
| V1 | The newer save wins, the old one goes to `saves/replaced` | unit | unit | unit | unit | unit |
| V2 | The saves in CloudKit: give, take, replace, a second sync does nothing | unit | unit | unit | unit | unit |
| V3 | Two devices change a save at the same moment | unit | unit | unit | unit | unit |
| V4 | The whole sync: iCloud Drive, CloudKit, the order, one at a time | unit | unit | unit | unit | unit |
| V5 | Play gets the newer save before the game starts, and gives the game's save when it ends | launcher, Mac check | – | – | – | – |
| V6 | The game saves when the app loses the focus | – | UI | UI | UI | UI |
| V7 | A newer save from another device loads when the app comes back | – | UI | UI | UI | UI |
| V8 | A slow iCloud does not stop the game | launcher | UI | UI | UI | UI |
| V9 | News from iCloud Drive starts a sync | unit, launcher | none (1) | none (1) | none (1) | – |

### 2. The setup

| Id | Feature | M | P | D | I | T |
|---|---|---|---|---|---|---|
| S1 | The first setup with the player's ROM | launcher, Mac check | UI | UI | UI | no ROM |
| S2 | A wrong ROM, a file that cannot be read | unit, launcher | unit, UI | unit, UI | unit, UI | no ROM |
| S3 | A ROM that the player put in the folder | – | UI | UI | UI | no ROM |
| S4 | The game data goes to iCloud and comes from there | unit, Mac check | UI | UI | UI | UI |
| S5 | The data screen says what is missing: no account, no data, no network | – | UI | UI | UI | UI |
| S6 | The first settings: Modern, full screen | unit, Mac check | UI | UI | UI | UI |
| S7 | The steps in a source folder: done ones are skipped, each failure says why | launcher | – | – | – | – |
| S8 | The setup sheet shows until the setup is done | launcher | – | – | – | – |

### 3. The settings

| Id | Feature | M | P | D | I | T |
|---|---|---|---|---|---|---|
| E1 | Each setting writes a value that the game's own parser reads | app | app | app | app | app |
| E2 | Each setting survives a restart | unit | UI | UI | UI | UI |
| E3 | The styles | unit, launcher | app, UI | app, UI | app, UI | app, UI |
| E4 | Each kind of row: a switch, a choice, a number, a percent, the wide picture | launcher | app | app | app | app |
| E5 | The ways into Settings: the gear, the start menu's entry, Play/Pause on the remote | launcher | UI | UI | UI | UI (2) |
| E6 | A change starts the game again in the same process, at the same place | – | UI | UI | UI | UI |
| E7 | Every setting shows on the screen, or has a written reason | launcher | unit, app | unit, app | unit, app | unit, app |
| E8 | Reset, Restore Defaults, an edit from outside, a file that cannot be written | unit, launcher | app | app | app | app |
| E9 | The settings last when tvOS empties the folder | – | – | – | – | UI |

### 4. The controls

| Id | Feature | M | P | D | I | T |
|---|---|---|---|---|---|---|
| C1 | A key for a command: with Shift and the others, Escape, a modifier alone | launcher | – | – | – | – |
| C2 | A controller button for a button of the game | launcher, Mac check | unit, app (3) | unit, app (3) | unit, app (3) | unit, app (3) |
| C3 | The on-screen controls: the layout, two fingers, a thumb that rolls or slides | – | app | app | app | – |
| C4 | The on-screen controls play the game | – | UI | UI | UI | – |
| C4a | The on-screen L toggles the lock-on, L on a controller or a keyboard follows the setting | – | app, UI | app, UI | app, UI | – |
| C5 | Automatic, On and Off | – | app | app | app | – |
| C6 | The Siri Remote is no controller of the game | – | – | – | – | none (2) |

### 5. The picture

| Id | Feature | M | P | D | I | T |
|---|---|---|---|---|---|---|
| L1 | The picture fills the screen, with no bars and no old edge | – | UI | UI | UI | UI |
| L2 | The size changes: the device turns, the hinge moves, the player resizes the window | – | UI | UI | UI (5) | – |
| L3 | The camera's side: the HUD and the buttons stay clear of it | – | app, UI | app, UI | app, UI | – |
| L3a | The controls and the settings panel are in the middle of the screen, also on a closed iPhone Duo | – | UI | UI | UI | – |
| L3b | The CRT filter draws: the stripes, and the television's round corners | Mac check (`pc_crt.c`, in `pc.sh`) | UI | UI | UI | UI |
| L4 | The launcher opens its window after it was killed | Mac check (4) | – | – | – | – |
| L5 | Each screen of the launcher draws | launcher, Mac check | – | – | – | – |

### 6. Music, sprites and errors

| Id | Feature | M | P | D | I | T |
|---|---|---|---|---|---|---|
| M1 | The music pack goes to iCloud and comes from there; a stopped download goes on | unit | unit, app | unit, app | unit, app | unit, app |
| M2 | The Orchestral Music switch and the text below it | unit, launcher | app | app | app | app |
| M2a | The pack from the web, or from a zip: whole tracks, a stop, a lost connection, a bad file | unit | unit | unit | unit | unit (no zip on tvOS) |
| M2b | The button "Choose a Zip…" and the system's file window | launcher (6) | UI | UI | UI | no button |
| M3 | The credit beside the switch, with its link | launcher | app | app | app | app |
| M4 | The sprites: the choice, the sync, off for every device | unit | unit, app | unit, app | unit, app | unit, app |
| X1 | No network: each sync says so, and the game goes on | unit, launcher | app, UI | app, UI | app, UI | app, UI |
| X2 | No iCloud account: each sync says so, and the game goes on | unit, launcher | app, UI | app, UI | app, UI | app, UI |

## The limits in the table

1. **News from iCloud Drive in the app.** iCloud's news comes only with an account, and a simulator has none. The unit tests prove the watch and what the launcher does with news. The app's UI tests prove the sync when the app comes back.
2. **The real Siri Remote.** A real remote is a game controller for the system, and the simulator's remote is not (`hostWantsSettings` in `Settings.swift`). So no test here reaches the real remote's Play/Pause, the rule that the remote is no controller of the game, or a held Play/Pause that must not open the settings again.
3. **The names of the buttons of a real Switch controller in the game.** The app asks SDL2 for the names by place (`SDL_HINT_GAMECONTROLLER_USE_BUTTON_LABELS` in `main.c`). SDL2's made-up controllers prove the Controller Buttons page. The game itself runs only with the simulator's own controller, which has no such letters.
4. **The window after a launcher that was killed.** macOS keeps the window state only for a launcher that is signed for the team. `mac_app.py` uses a build with no such signature. It proves that the next launcher opens its window, but not that `ApplePersistenceIgnoreState` is what helps. The check by hand is in `CLAUDE.md`.
5. **An iPad window that the player resizes.** A window of another shape than the screen gives the picture bars (`FitFrameInWindow` in `src/main.c`). In full screen that never happens: the app runs in landscape only, and the system itself puts bars beside it on a tall screen. A UI test has no steady way to resize a window, so this is a check by hand (`docs/ipad-build.md`).
6. **A choice in the Mac's file window.** The window belongs to another program, and only an app with the right to control the Mac can press in it. The launcher's test proves that the button opens the window, for zip files only, that Cancel changes nothing, and that the tracks of a zip turn the music on. The iPhone and the iPad choose a real file, with the same code (`ChooseMusicZip`).

## What cannot have a test here

- **The vibration that a hand feels, and the sound that an ear hears.** A simulator has no motor, so the vibration of the iPhone itself has no test. The tests prove that a pulse is safe with none. `tools/tests/rumble.py` proves when the game asks for a pulse.
- **The real iCloud.** The simulators have no account. The stand-in does not have CloudKit's paging, its schema, or its limits of time. `docs/icloud-saves.md` has the test by hand with a zone of its own. It passed on 2026-12-25 for the saves.
- **Conflict versions in iCloud Drive** (`SaveSync.newestVersionWins`). Only iCloud can make one.
- **The system's own dialogs on the Mac**: the open panels, the Finder, the Trash question. They stop the process until a person answers. The code after each dialog has a test.
- **A folder that tvOS empties by itself.** The test empties it.
- **SDL2's old view after a new start of the game**, with news of the on-screen keyboard (`removeObserver` in `SceneDelegate.m`). The app has no text field that shows a keyboard while the game runs.
- **A real device.** The speed, the touch of a finger, a real controller, and iCloud between two devices need one.

## What the tests found

Fixed:

- iPhone: the setup screen cut off the line that says what to do when iCloud has no game data.
- iPhone, iPad and Apple TV: VoiceOver called every style selected.
- iPhone, iPad and Apple TV: a signal to end the app did nothing while the settings screen showed.

Open:

- An ad-hoc build of the launcher reads the real saves from iCloud Drive (tracker, Q-27).
