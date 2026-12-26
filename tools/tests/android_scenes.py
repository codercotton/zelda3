"""The scenes for the Modern features in the Android app: tools/tests/android.py shows them.

Each scene starts from a save that the headless runner makes on the Mac. The app loads it, and then
the player presses the keys of the scene. `check` reads the game's RAM from the app's next autosave.

Run it alone for a look at the scenes on the Mac: android_scenes.py <folder for the pictures>
"""
import re, shutil, struct, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

repo = Path(__file__).resolve().parents[2]
runner = repo / "tools/headless_zelda3"
first_launch = repo / "android/app/src/test/resources/first-launch.ini"


def poke(*values):
    return [x for value in values for x in ("--poke", value)]


def door(entrance):
    return poke("10:10E:" + entrance, "10:10:6", "10:11:0")


FLUTE = poke("10:F34C:3")
ALONE = poke(*(f"399:{0xDD0 + i:X}:0" for i in range(16)))  # after HOME: no soldier pushes Link
HOME = "10:,240:,150:DOWN"  # out of the door of Link's House
READ = [("A", 100), ("", 1500)] * 3  # the three pages of a message

# Each scene: the reference save, the runner's options and its script before the save, what the player
# does in the app, and the check. The player's steps are (button, milliseconds). A step with a name
# too takes a picture: of a button that is held, or after a wait. A+B is both at once, A,B is B soon
# after A.
# Saves 4 and up have the Master Sword: the app opens the gem's message there, for a scene with READ.
SCENES = {
    "M2-field":       (2, [], "90:", [("", 100, "field")], lambda ram: ram[0x10] == 9),
    "M3-menu":        (2, [], "90:", [("START", 100), ("", 400, "menu")], lambda ram: ram[0x66D] == 3),
    "M1-item-bar":    (2, [], "90:", [("R", 3000, "bar")], None),
    "M11-map":        (2, [], "90:", [("X", 100), ("R", 100), ("R", 100), ("", 400, "map"), ("A", 100), ("A", 100), ("", 400, "note"),
                       ("START", 100), ("START", 100), ("", 400, "list")], lambda ram: ram[0x66D] == 1),
    "M12-dungeon":    (2, door("8"), "10:,240:", [("X", 100), ("", 400, "map")], lambda ram: ram[0x66D] == 2),
    "M8-room":        (2, door("8") + poke("5:F172:F", "5:F192:F", "5:F1B2:F"), "10:,240:,60:UP", [("", 100, "room")], lambda ram: ram[0x1B] == 1),
    "M8-zoom":        (2, door("1"), HOME, [("SELECT+L", 100), ("SELECT+L", 100), ("", 600, "far")] + [("SELECT+R", 100)] * 6 + [("", 600, "near")],
                       lambda ram: ram[0x10] == 9),
    "M7-edge":        (2, door("1"), HOME + ",110:LEFT", [("LEFT", 1500, "edge")], lambda ram: ram[0x8A] == 0x2B),
    "M13-travel":     (2, door("1") + FLUTE + ALONE, HOME, [("X", 100), ("R", 100), ("R", 100), ("UP", 150), ("", 400, "point"), ("A", 100), ("", 1200, "flight")],
                       lambda ram: ram[0x66D] == 0 and ram[0x66F] != 0),
    "M14-bird":       (8, FLUTE + ["--bird-points", "20:FF"], "90:", [("X", 100), ("", 400, "map")], lambda ram: ram[0x66D] == 1),
    "M15-lock-on":    (2, door("8") + ["--spawn", "230:41:4"], "10:,240:,10:UP", [("L", 3000, "lock")], None),
    "M16-jump":       (2, door("1"), HOME, [("A", 60, "air")], None),
    "M16-attack":     (2, door("1"), HOME, [("A,B", 60, "attack")], None),
    "M6-hud":         (2, [], "90:", [("", 9000, "hidden"), ("R", 100), ("", 300, "back")], lambda ram: ram[0x10] == 9),
    "C2-house":       (2, door("1"), "10:,240:,40:UP", [("LEFT", 600), ("RIGHT", 600), ("", 100, "house")], lambda ram: ram[0x1B] == 1),  # no enemies
    "C1-keys":        (2, door("1"), HOME, [("CTRL+-", 100), ("CTRL+-", 100), ("", 600, "far"), ("CTRL+0", 100), ("", 600, "reset")], lambda ram: ram[0x10] == 9),
    "M17-horse":      (8, ["--horse-call", "40"], "300:", [("", 1000, "gem")] + READ + [("", 1500, "horse")] + READ + [("A", 100), ("DOWN", 700, "ride")], None),
    "M10-gem":        (4, [], "30:,210:DOWN", READ + [("", 200, "gem")], None),
    "M9-title":       (2, [], "90:", [("START", 100), ("UP", 100), ("UP", 100), ("RIGHT", 100), ("A", 100), ("", 15000, "title"), ("START", 100), ("", 1500, "files")],
                       lambda ram: ram[0x10] == 1),
    "M20-fog":        (2, door("1") + ALONE, HOME, [("", 300, "starts"), ("LEFT", 1500), ("", 300, "walked"), ("X", 100), ("", 400, "map")], lambda ram: ram[0x66D] == 1),
    "P10-monitor":    (2, [], "90:", [("", 300, "field")], lambda ram: ram[0x10] == 9),  # the runner on the Mac has no filter
    "P10-television": (2, [], "90:", [("", 300, "field"), ("X", 100), ("", 400, "map")], lambda ram: ram[0x66D] == 1),
}
# What a scene needs that is not in the first settings: a HUD that does not hide the gem, and a
# Select that is no Shift key, because Shift with a letter is another key to the game.
SETTINGS = {"M10-gem": (b"MinimalHud = 1", b"MinimalHud = 0"), "M8-zoom": (b"\nControls = Up, Down, Left, Right, Right Shift", b"\nControls = Up, Down, Left, Right, Tab"),
            "M20-fog": (b"FogOfWar = Off", b"FogOfWar = Near"), "P10-monitor": (b"CrtFilter = Off", b"CrtFilter = Monitor"), "P10-television": (b"CrtFilter = Off", b"CrtFilter = Television")}
BUTTONS = {"START": 28, "SELECT": 15, "A": 45, "B": 44, "X": 31, "Y": 30, "L": 46, "R": 47,  # Enter, Tab, X, Z, S, A, C, V
           "UP": 103, "DOWN": 108, "LEFT": 105, "RIGHT": 106, "CTRL": 29, "-": 12, "0": 11}


def game_ram(save):
    """The console's RAM in a save state: src/zelda_rtl.c writes it."""
    header = struct.unpack("<8I", save[:32])
    start = 32 + header[2] + (header[6] if header[5] & 1 else 0) + header[6] - 4 - 0x20000
    return save[start:start + 0x20000]


def reads(name):
    return READ[0] in SCENES[name][3]


def slot_file(name):
    """saves/modern-slot<N>.dat with the bird's eight points in the Dark World open, and the messages
    seen when the scene does not read them: ModernSlotData in src/modern_slot.h."""
    header = (repo / "src/secrets.h").read_text(), (repo / "src/modern_slot.c").read_text()
    found = int(re.search(r"kSecrets_FoundBytes = (\d+)", header[0])[1])
    magic, version = (int(re.search(rf"kModernSlot_{name} = (\w+)", header[1])[1], 0) for name in ("Magic", "Version"))
    points = 2 * 64 * 64 // 8 + 5 * 512 + 4 + 64 * 6 + 64 * 24 + 2  # what stands before bird_points
    told = 0 if reads(name) else 0xFF
    data = bytes(points) + b"\xff" + bytes(6) + bytes([told])
    return struct.pack("<4I", magic, version, found, len(data)) + bytes(found) + data


def settings(name):
    text = first_launch.read_bytes()
    if name in SETTINGS:
        assert text.count(SETTINGS[name][0]) == 1
        text = text.replace(*SETTINGS[name])
    return text


def make(name, pictures=None):
    """The scene's save. With a folder, also the scene's pictures from the runner on the Mac."""
    reference, options, script, steps, _ = SCENES[name]
    with tempfile.TemporaryDirectory() as folder:
        folder = Path(folder)
        (folder / "saves").mkdir()
        shutil.copytree(repo / "saves/ref", folder / "saves/ref")
        for file in "zelda3.ini", "zelda3_assets.dat":
            shutil.copy(repo / file, folder)
        (folder / "zelda3.user.ini").write_bytes(settings(name))
        frames = sum(int(step.split(":")[0]) for step in script.split(","))
        run = [runner, "--dir", folder, "--config", "zelda3.user.ini"]
        subprocess.run([*run, "--ref", str(reference), *options, "--script", script, "--save-load", str(frames)],
                       check=True, capture_output=True)
        save = (folder / "saves/save9.sav").read_bytes()
        if pictures:
            script, at, shots = ["60:"], 60, []
            for button, ms, *picture in steps:
                frames = max(ms * 60 // 1000, 2)
                if picture:
                    shots += ["--shot", f"{at + (frames * 2 // 5 if button else frames)}:{pictures}/{name}-{picture[0]}.bmp"]
                script += [f"{frames}:{button.replace(',', '+') if 'CTRL' not in button else ''}", "24:"]
                at += frames + 24
            subprocess.run([*run, "--load", "9", "--host-settings", *["--earned"] * reads(name), "--script", ",".join(script), *shots], check=True, capture_output=True)
        return save


if __name__ == "__main__":
    folder = Path(sys.argv[1]).resolve()
    folder.mkdir(parents=True, exist_ok=True)
    with ThreadPoolExecutor(8) as pool:
        list(pool.map(lambda name: make(name, folder), SCENES))
