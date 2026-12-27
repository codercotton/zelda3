# Tests

These checks play the real game code with no window and no sound. A script presses the buttons, and
the headless runner (`tools/headless.c`) prints the game's state or saves pictures.

You need your own ROM, as for the game: `zelda3.sfc` in the root folder of the repo. The checks use
only the reference saves in `saves/ref`, which come from upstream.

Run them all:

```sh
tools/tests/run.sh
```

It builds the game and the runner, makes a scratch game folder in `build/tests`, and runs each check.
All of them take about two minutes on an Apple silicon Mac.

You can also run one check. Give it the scratch game folder, for example
`tools/tests/landing.py build/tests`. A second argument names another runner, so you can compare two
builds.

| Check | What it proves | Time |
| --- | --- | --- |
| `classic.sh` | With every modern feature off, the game is the original. 72 pictures equal the pictures of the upstream game, and the RAM equals the RAM of the original ROM, which runs beside the game. | 1 s |
| `rumble.py` | No controller rumble goes on after its cause: shakes that are cut off in the middle, menus, doors, moving walls, and random play from all 13 saves. | 8 s |
| `landing.py` | A landing gives the controller one tick, and nothing else gives that tick. Link jumps and hops off ledges at random, 360 walks. | 9 s |
| `doors.py` | With zoom out, the view does not jump at a door between dungeon rooms, and Link has control again within a second. 56 random walks through 14 dungeons. | 10 s |
| `seamless.py` | The overworld is one space. 128 random walks, with zoom out and without: at 94 crossings between areas nothing stops or jumps, the picture goes on, and no ground tile is ever wrong. Only the borders that must scroll do. | 13 s |
| `lockon.py` | The lock-on, in 152 random fights with both targeting types. A lock takes the nearest enemy in front of Link and in reach, never a shot or a person, never goes to another enemy by itself, and ends when it must. Link faces the enemy. | 9 s |
| `horse.py` | The horse, in 132 random rides from 11 saves. She needs the Master Sword, comes when Link calls, and stands only on open ground. Link gets on only with A in front of her. Speeds, breath and leaps keep their limits, and she never goes indoors. | 11 s |
| `maps.py` | The detailed maps. At 28 places the world map equals the game's own picture. The game stands still while a map is open, whatever the player presses there. Every floor of the 14 dungeons shows its rooms, and each of the 277 secrets has its place. | 20 s |
| `fog.py` | The fog of war, in 69 random walks from ten saves, with each distance, with zoom out and without. The game runs the same as with no fog. Land near Link is as bright as with no fog, land far from him that he never saw is dark, and the HUD does not change. The dark hides enemies, not a stone or an arrow. The cleared land is there in the next game, in its own world only. | 12 s |
| `tablet.py` | Link gets the medallion of the Ether and the Bombos tablet, in classic and with 51 sizes of the view. He stands still in that scene, so a medallion that falls beside him hangs the game. In Agahnim's room, where the original drops one too, it falls where the original puts it. | 9 s |

`docs/testing.md` is the front page of all the tests: what to run when, on every platform. The apps have pages of their own:

- `docs/apple-tests.md`: the Mac launcher, and the app for the iPhone, the iPad and the Apple TV (`apple.py`).
- `docs/pc-tests.md`: Windows and Linux (`pc.sh`, `windows.sh`, `linux.sh`).
- `docs/android-tests.md`: Android (`android.py`, `android_game.sh`).

## The pictures of the classic check

`classic.sha256` holds only checksums, not pictures. `upstream.sh` makes the file: it builds the
upstream game from this repo's history (commit `45a149d`), adds `upstream_runner.c` to it, and plays
the script in `classic_shots.sh`. Run it again only when you change that script, or after you merge a
newer upstream.

## Your own checks

`tools/headless.c` lists the options of the runner at its top: button scripts, pokes into the game's
RAM, pictures, a trace of Link and the camera, and the RAM compare. `common.py` writes the settings
of the launcher's Modern style and runs many plays at the same time.

Prove that a new check works: break the game on purpose in a copy of the sources, build a runner there,
and give it as the second argument. The check must fail.

`rumble.py` was first. Keep the same form: the game folder as the first argument, the runner as the
second, a line for each failure, and an exit code that is not 0 when something fails.
