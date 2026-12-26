#!/usr/bin/env python3
"""Plays the Linux package on the desktop of the machine of tools/linux/make-vm.sh: the scenes of
pc_scenes.py, with linux_play.py there. linux.sh scenes starts it.

usage: linux_scenes.py <folder for the pictures> <arm64|x64> [S1 M2...]"""
import io, json, re, subprocess, sys, tarfile, time, zlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from pc_scenes import DATA, PROGRAM, ROM, SAVE, SCENES, changed, expected, files, game_ram, make, page, repo, size, with_settings


def state(notes, number):
    return json.loads(notes["answer" + (str(number) if number > 1 else "")])


def walks(notes):
    """The stick goes left, the D-pad goes right."""
    x = [state(notes, i)["link"]["x"] for i in (1, 2, 3)]
    return x[1] < x[0] - 10 and x[2] > x[1] + 10


def raw_pixels(png):
    return zlib.decompressobj().decompress(png[png.index(b"IDAT") + 4:])  # one block, with no filter


def corner(png):
    return tuple(raw_pixels(png)[1:4])


def is_game(png):
    """The game's picture has the colors of the console: 32 steps for red, for green and for blue. A desktop has others."""
    w, h = map(int, size(png).split("x"))
    raw = raw_pixels(png)
    found = [raw[y * (w * 4 + 1) + x * 4 + 1:][:3] for y in range(0, h, 16) for x in range(0, w, 16)]
    return sum(all(v == v >> 3 << 3 | v >> 5 for v in color) for color in found) > len(found) * 0.95


def is_screen(png):
    """The menu, the map and the settings have this color in the corner."""
    return corner(png) == (18, 22, 30)


def bars(png):
    """Which edges of the player's picture are black from end to end."""
    w, h = map(int, size(png).split("x"))
    raw = raw_pixels(png)
    row = lambda y: raw[y * (w * 4 + 1) + 1:(y + 1) * (w * 4 + 1)]
    dark = lambda pixels: not any(pixels[0::4]) and not any(pixels[1::4]) and not any(pixels[2::4])
    column = lambda x: b"".join(row(y)[x * 4:x * 4 + 4] for y in range(h))
    return [name for name, pixels in (("top", row(0)), ("bottom", row(h - 1)), ("left", column(0)), ("right", column(w - 1))) if dark(pixels)]


# A Steam Deck in Game Mode: Steam's marks, the screen, its virtual controller, and a home of its own.
DECK = [("env@SteamDeck=1", 0), ("env@SteamGamepadUI=1", 0), ("env@HOME={}", 0), ("pad@steam", 0)]
FIRST = (expected / "first-launch.ini").read_bytes()
# A controller that Linux plays. The buttons of both have the same places: EAST is the game's A.
PADS = SAVE | {"zelda3.user.ini": with_settings(b"CompanionApi = 48174"), "saves/save0.sav": make("C2-house")}  # no enemies
WALK = [("get@48174/state", 0), ("axis@ABS_X/-32767", 400), ("get@48174/state", 0), ("axis@ABS_HAT0X/1", 500), ("get@48174/state", 0)]
PROGRAM |= {
    "X5-icon": (SAVE, [("icon", 0, "icon")], lambda notes, files, shots: notes["icon"] == "128x128"),
    "X5-setup": ({}, [("message", 300), ("icon", 0, "icon")], lambda notes, files, shots: notes["icon"] == "128x128"),
    # The first motor note is from before the jump, the second from after it.
    "C2-connects": (PADS, [("", 500), ("pad@xbox", 3500), *WALK, ("motor", 0), ("button@BTN_EAST", 100), ("", 1000), ("get@48174/state", 0), ("motor", 0), ("button@BTN_START", 100, "menu")],
                    lambda notes, files, shots: walks(notes) and int(notes["motor4"]) > int(notes["motor3"])),
    "C2-before": (PADS, [("pad@switch", 0), ("", 1000), *WALK, ("button@BTN_START", 100, "menu")], lambda notes, files, shots: walks(notes)),
    # The row of A waits, and the button at its place, or a trigger, is pressed.
    "T10-pad": (SAVE, [("pad@xbox", 0), *page(12, *[("DOWN", 60)] * 10, ("START", 100), ("", 300, "waits"), ("axis@ABS_RZ/255", 200), ("", 300, "trigger"))],
                lambda notes, files, shots: len(changed(files)) == 1 and "R2" in changed(files)[0]),
    # Its B is the game's A.
    "L8-first": ({"Downloads/Zelda.sfc": ROM["zelda3.sfc"]}, [("screen@1280x800", 0), *DECK, ("drawn", 3000, "title")], lambda notes, files, shots:
                 is_game(shots["title"]) and files["zelda3_assets.dat"] == DATA and files["zelda3.user.ini"] == FIRST.replace(b"= 16:9", b"= 16:10") and size(shots["title"]) == "1280x800"),
    "L8-none": ({}, [("screen@1280x800", 0), *DECK, ("drawn", 500, "asks"), ("button@BTN_EAST", 100), ("ends", 0)], lambda notes, files, shots:
                notes["ends"] == "0" and size(shots["asks"]) == "1280x800" and corner(shots["asks"]) == (16, 20, 28) and "zelda3_assets.dat" not in files),
    "L8-tv": ({"Downloads/Zelda.sfc": ROM["zelda3.sfc"]}, [("screen@1920x1080", 0), *DECK, ("drawn", 3000, "title")], lambda notes, files, shots:
              is_game(shots["title"]) and files["zelda3.user.ini"] == FIRST),
    "L8-play": (PADS | {"zelda3.user.ini": with_settings(b"CompanionApi = 48174", b"Fullscreen = 1", b"ExtendedAspectRatio = 16:10")},
                [("screen@1280x800", 0), *DECK, ("drawn", 500, "house"), *WALK, ("motor", 0), ("button@BTN_EAST", 100), ("", 1000), ("get@48174/state", 0), ("motor", 0)],
                lambda notes, files, shots: is_game(shots["house"]) and walks(notes) and int(notes["motor4"]) > int(notes["motor3"])),
    "L8-menu": (SAVE | {"zelda3.user.ini": with_settings(b"Fullscreen = 1", b"ExtendedAspectRatio = 16:10")},
                [("screen@1280x800", 0), *DECK, ("drawn", 500, "field"), ("button@BTN_START", 100), ("", 300, "menu"), ("button@BTN_START", 100), ("", 500), ("button@BTN_WEST", 100), ("", 1500, "map"),
                 ("button@BTN_WEST", 100), ("", 1000), ("button@BTN_START", 100), ("", 300), ("axis@ABS_HAT0Y/-1", 100), ("axis@ABS_HAT0Y/-1", 100), ("button@BTN_EAST", 100), ("", 500, "settings")],
                lambda notes, files, shots: is_game(shots["field"]) and all(is_screen(shots[name]) for name in ("menu", "map", "settings"))
                and not any(bars(shots[name]) for name in shots) and len(set(shots.values())) == 4),
    "T11-switch": (SAVE, [("pad@switch", 0), *page(12, *[("DOWN", 60)] * 7, ("START", 100), ("", 300, "waits"), ("button@BTN_EAST", 100), ("", 300, "same"))], lambda notes, files, shots: not changed(files)),
}

pictures, kind, parts = Path(sys.argv[1]), sys.argv[2], sys.argv[3:]
names = [name for name in [*PROGRAM, *SCENES] if not parts or name.split("-")[0] in parts]
home = f"scenes-{kind}"
version = re.search(r'versionName = "(.*)"', (repo / "android/app/build.gradle.kts").read_text())[1]
download = f"zelda3-{version}-linux-{kind}.tar.gz"


def linux(command, input=b""):
    return subprocess.run([repo / "tools/linux/ssh.sh", command], input=input, capture_output=True).stdout


with tarfile.open(repo / "build/linux" / download) as tar:
    package = {entry.name.removeprefix("Zelda3/"): tar.extractfile(entry).read() for entry in tar if entry.isfile()}
server = "server", linux(f"cat pc-{kind}/build/tests-pc/pc_music")
with ThreadPoolExecutor(8) as pool:
    folders = list(pool.map(lambda name: files(name, package, server), names))
pack = io.BytesIO()
with tarfile.open(fileobj=pack, mode="w:gz", compresslevel=1) as tar:
    for name, content in [*zip([f"{home}/{name}" for name in names], folders), (home, {"play.py": (repo / "tools/tests/linux_play.py").read_bytes()})]:
        for file, data in content.items():
            entry = tarfile.TarInfo(f"{name}/{file}")
            entry.mtime = time.time()  # with no new time Rosetta runs its translation of the last build
            entry.size, entry.mode = len(data), 0o755 if file in ("zelda3", "server") else 0o644
            tar.addfile(entry, io.BytesIO(data))
linux(f"rm -rf {home}; tar xzf -", pack.getvalue())
answers = linux(f"DISPLAY=:0 python3 {home}/play.py {home} 2>&1").decode(errors="replace")
back = linux(f"""cd {home} && find . -type f -printf 'time %P %T@\\n' && find . -name zelda3_assets.dat -exec sha256sum {{}} + |
  sed 's|^\\([0-9a-f]*\\) *\\./\\([^/]*\\)/.*|data \\2 \\1|'""").decode()
left = {name: {} for name in names}
shots = {name: {} for name in names}
for line in back.splitlines():
    what, rest = line.split(" ", 1)
    path, value = rest.rsplit(" ", 1)
    name, _, file = path.partition("/")
    if what == "data":
        left[path]["zelda3_assets.dat"] = value.encode()
    elif file:
        left[name][file + " time"] = float(value)
pictures.mkdir(parents=True, exist_ok=True)
with tarfile.open(fileobj=io.BytesIO(linux(f"cd {home} && find . -name '*.sav' -o -name zelda3.user.ini -o -name '*.png' | tar cf - -T -"))) as tar:
    for entry in tar:
        data = tar.extractfile(entry).read()
        name, _, file = entry.name.removeprefix("./").partition("/")
        if file:
            left[name][file] = data
        else:
            (pictures / name).write_bytes(data)
            scene = next(s for s in sorted(names, key=len, reverse=True) if name.startswith(s + "-"))
            shots[scene][name[len(scene) + 1:-4]] = data
linux(f"rm -rf {home}")

failed = 0


def check(name, ok, detail=""):
    global failed
    failed += not ok
    print(f"ok      {name}" if ok else f"FAILED  {name}: {detail}")


check("the package has the program, its settings and the licenses, and nothing else", {*package} == {"zelda3", "zelda3-launcher", "zelda3.ini", "recomplauncher.json", "LICENSE.txt"}, [*package])
for name in names:
    answer = re.search(rf"(?m)^{re.escape(name)} (.*?)$", answers)
    answer = answer[1] if answer else answers[-600:]
    ok, problem = answer.endswith(" played"), ""
    try:
        if ok and name in PROGRAM:
            notes = dict(part.split("=", 1) for part in answer.split()[1:-1]) | {"screen": answer.split()[0]}
            ok = PROGRAM[name][2](notes, left[name], shots[name])
        elif ok and SCENES[name][4]:
            ok = SCENES[name][4](game_ram(left[name]["saves/save0.sav"]))
    except (KeyError, IndexError) as missing:
        ok, problem = False, f" ({missing!r})"
    check(name, ok, re.sub(r'"health".*?}(?= |$)', "...}", answer)[:900] + problem)
sys.exit(bool(failed))
