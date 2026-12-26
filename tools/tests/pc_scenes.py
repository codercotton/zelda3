"""The scenes of the program for Windows and Linux: its first start, its window, speed and sound, and
the scenes of the Modern features (android_scenes.py). windows_scenes.py and linux_scenes.py play them."""
import hashlib, io, json, math, re, shutil, struct, subprocess, tempfile, zipfile
from pathlib import Path

from android_scenes import BUTTONS, SCENES, game_ram, make, repo, settings, slot_file

expected = repo / "android/app/src/test/resources"  # files that the launcher's own code made
BUTTONS |= {"ESC": 1, "SHIFT": 42, "ALT": 56, "F2": 60, "F3": 61, "DELETE": 111, "J": 36}


def tone(form):
    """A second of a loud tone as a music track, as PCM or as one Opus packet again and again."""
    if form == "pcm":
        return b"MSU1" + bytes(4) + b"".join(struct.pack("<hh", *[round(30000 * math.sin(i * math.tau / 100))] * 2) for i in range(44100))
    packet = bytes.fromhex("babf8d274eec41123a5c6322446bce739c8e6f7344400a59bec3b7559d7b3e4213020339a3e389c45d67b2130432ec5d533b13b0fc4ffa849b01f9")
    return b"OPUZ" + bytes(4) + struct.pack("<IIH", 18, 48000, 0xC000) + (struct.pack("<H", 0x8000 | len(packet)) + packet) * 50


def zipped(tracks):
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w") as pack:
        for i in range(1, tracks + 1):
            pack.writestr(f"alttp_msu-{i}.pcm", tone("pcm"))
    return out.getvalue()


def with_settings(*changes):
    text = settings("M2-field").replace(b"\nFullscreen = 1", b"\nFullscreen = 0")
    for change in changes:
        text, count = re.subn(rb"(?m)^%s =.*?(\r?)$" % change.split(b" = ")[0], change + rb"\1", text, count=1)
        assert count == 1, change
    return text


def changed(files):
    """The lines of the settings file that the player changed: what stands there now."""
    before, after = with_settings().splitlines(), files["zelda3.user.ini"].splitlines()
    return [new.decode() for old, new in zip(before, after) if old != new] if len(before) == len(after) else ["another count of lines"]


def writes(line):
    return lambda notes, files, shots: changed(files) == [line]


def ram(files):
    return game_ram(files["saves/save0.sav"])


def on_the_mac(save):
    """A save from Windows goes on in the Mac's build: Link walks down."""
    with tempfile.TemporaryDirectory() as folder:
        folder = Path(folder)
        (folder / "saves").mkdir()
        (folder / "saves/save9.sav").write_bytes(save)
        (folder / "zelda3.user.ini").write_bytes(with_settings())
        shutil.copy(repo / "zelda3_assets.dat", folder)
        subprocess.run([repo / "tools/headless_zelda3", "--dir", folder, "--config", "zelda3.user.ini", "--load", "9", "--script", "40:DOWN", "--dump-ram", "39:ram"],
                       check=True, capture_output=True)
        before, after = game_ram(save), (folder / "ram").read_bytes()
        return after[0x10] == 9 and after[0x8A] == before[0x8A] and after[0x20] == before[0x20] + 13 and after[0xF360:0xF362] == before[0xF360:0xF362]


def level(notes):
    return float(notes["least"]), float(notes["most"])


def speed(_, files):
    (a, start), (b, end) = [(struct.unpack("<I", files[f"saves/save{i}.sav"][4:8])[0], files[f"saves/save{i}.sav time"]) for i in (1, 2)]
    print(f"        {(b - a) / (end - start):.2f} frames a second")
    return 59.5 < (b - a) / (end - start) < 60.6


def size(png):
    return "%dx%d" % struct.unpack(">2I", png[16:24])


ROM = {"zelda3.sfc": (repo / "zelda3.sfc").read_bytes()}
SAVE = {"zelda3_assets.dat": (repo / "zelda3_assets.dat").read_bytes(), "zelda3.user.ini": with_settings()}
DATA = hashlib.sha256(SAVE["zelda3_assets.dat"]).hexdigest().encode()
# Each scene of the program itself: the files beside the package's, the steps, and the check of the
# player's notes, of the files that the program left, and of the pictures.
RED = b"""#if defined(VERTEX)
in vec4 VertexCoord; in vec2 TexCoord; out vec2 at; uniform mat4 MVPMatrix;
void main() { gl_Position = MVPMatrix * VertexCoord; at = TexCoord; }
#elif defined(FRAGMENT)
in vec2 at; out vec4 color; uniform sampler2D Texture;
void main() { color = vec4(texture(Texture, at).r, 0.0, 0.0, 1.0); }
#endif
"""
SPRITE = struct.pack("<4sBIIHIHH6x", b"ZSPR", 1, 0, 29, 0x7000, 29 + 0x7000, 124, 1) + bytes(0x7000 + 124)  # no pixels


def page(number, *steps):
    """Opens a page of the settings screen, by its place in the list below Modern."""
    return [("ESC", 100), *[("DOWN", 60)] * number, ("START", 100), ("", 300, "page"), *steps]


PROGRAM = {
    "S1-rom": ({}, [("message", 300, "asks"), ("", 300, "window")], lambda notes, files, shots: "zelda3_assets.dat" not in files),
    "X4-first": (ROM, [("", 4000, "title")], lambda notes, files, shots:
                 files["zelda3_assets.dat"] == DATA and
                 files["zelda3.user.ini"] == (expected / "first-launch.ini").read_bytes() and size(shots["title"]) == notes["screen"]),
    "S2-wrong": ({"zelda3.sfc": b"This is no ROM. " * 0x10000}, [("message", 300, "says")], lambda notes, files, shots: "zelda3_assets.dat" not in files),
    "S3-drop": ({"my games/Zelda 3 \u017e.sfc": ROM["zelda3.sfc"]}, [("message", 300), ("drop@my%20games/Zelda%203%20\u017e.sfc", 4000), ("", 1000, "title")], lambda notes, files, shots:
                "Buildingthegamedata" in notes["titles"] and files["zelda3_assets.dat"] == DATA and "zelda3.sfc time" in files),
    "S5-again": (SAVE | {"other.sfc": ROM["zelda3.sfc"]}, [("ESC", 100), ("drop@other.sfc", 3000), ("", 100, "again")], lambda notes, files, shots:
                 "zelda3.sfc time" in files and files["zelda3_assets.dat"] == DATA),
    "P2-window": (SAVE, [("", 500, "before"), ("ALT+START", 100), ("", 1500, "full"), ("ALT+START", 100), ("", 1500, "after")], lambda notes, files, shots:
                  size(shots["full"]) == notes["screen"] != size(shots["before"]) == size(shots["after"])),
    "T1-click": (SAVE, [("ESC", 100), ("", 500, "settings"), ("click@60/210", 100), ("", 500, "classic")], lambda notes, files, shots:
                 files["zelda3.user.ini"] == (expected / "classic.ini").read_bytes().replace(b"\nFullscreen = 1", b"\nFullscreen = 0")),
    "T1-menu": (SAVE, [("", 500), ("START", 100), ("UP", 100), ("UP", 100), ("", 300, "entry"), ("A", 100), ("", 500, "settings")], lambda notes, files, shots: not changed(files)),
    "T2-again": (SAVE, [("", 500), ("ESC", 100), ("DOWN", 100), ("DOWN", 100), ("START", 100), ("ESC", 100), ("", 1500, "classic")], lambda notes, files, shots:
                 [ram(files)[at:at + 2] for at in (0x20, 0x22, 0x8A, 0xF360)] == [game_ram(make("M2-field"))[at:at + 2] for at in (0x20, 0x22, 0x8A, 0xF360)]),
    "T4-modern": (SAVE, page(6, ("DOWN", 100), ("LEFT", 100), ("", 300, "changed")), writes("WidescreenCamera = 0")),
    "T5-general": (SAVE, page(7, ("DOWN", 100), ("LEFT", 100), ("", 300, "changed")), writes("Autosave = 0")),
    "T6-graphics": (SAVE, page(8, ("DOWN", 100), ("DOWN", 100), ("RIGHT", 100), ("", 300, "changed")), writes("WindowScale = 4")),
    "T7-sound": (SAVE, page(9, ("DOWN", 100), ("LEFT", 100), ("", 300, "changed")), writes("EnableAudio = 0")),
    "T8-features": (SAVE, page(10, ("DOWN", 100), ("LEFT", 100), ("", 300, "changed")), writes("ItemSwitchLR = 0")),
    "T9-keyboard": (SAVE, page(11, ("DOWN", 100), ("START", 100), ("", 300, "waits"), ("J", 100), ("", 300, "changed")), writes("Controls = j, Down, Left, Right, Right Shift, Return, x, z, s, a, c, v")),
    "T10-buttons": (SAVE, page(12, ("DOWN", 100), ("START", 100), ("", 300, "waits")), lambda notes, files, shots: not changed(files)),
    "T14-default": (SAVE, page(9, ("DOWN", 100), ("LEFT", 100), ("", 300, "off"), ("DELETE", 100), ("", 300, "default")), lambda notes, files, shots: not changed(files)),
    "T16-files": (SAVE | {"in/Nobody.zspr": SPRITE, "in/silence-2.pcm": tone("pcm")}, [("ESC", 100), ("drop@in/Nobody.zspr", 500), ("drop@in/silence-2.pcm", 500), ("", 200, "list"), ("ESC", 100), ("", 1500, "link")],
                  lambda notes, files, shots: "sprites/Nobody.zspr time" in files and "msu/alttp_msu-2.pcm time" in files and changed(files) == ["LinkGraphics = sprites/Nobody.zspr"]),
    "T17-music": (SAVE | {f"msu/alttp_msu-{i}.opuz": tone("opuz") for i in range(1, 48)}, [("ESC", 100), *[("DOWN", 60)] * 4, ("RIGHT", 100), ("", 300, "on"), ("ESC", 100), ("", 3000), ("sound", 3000)],
                  lambda notes, files, shots: changed(files) == ["AudioFreq = 48000", "EnableMSU = opuz"] and level(notes)[0] > level(notes)[1] * .8 > .001),
    "T20-download": (SAVE | {"pack.zip": zipped(47), "server": b""},
                     [("serve", 0), ("ESC", 100), *[("DOWN", 60)] * 4, ("RIGHT", 100), ("", 4000, "part"), ("ESC", 100), ("", 14000), ("ESC", 100), *[("DOWN", 60)] * 4, ("", 300, "here")],
                     lambda notes, files, shots: changed(files) == ["EnableMSU = true"] and all(f"msu/alttp_msu-{i}.pcm time" in files for i in range(1, 48)) and not any("part" in file or ".new" in file for file in files)),
    "T20-zip": (SAVE | {"my packs/a pack \u017e.zip": zipped(3)}, [("ESC", 100), ("drop@my%20packs/a%20pack%20\u017e.zip", 1500), ("", 300, "taken")],
                lambda notes, files, shots: changed(files) == ["EnableMSU = true"] and "msu/alttp_msu-3.pcm time" in files),
    "Y1-battery": (SAVE, [("", 500), ("START", 100), ("UP", 100), ("UP", 100), ("RIGHT", 100), ("A", 100), ("", 2000), ("again", 3000), ("START", 100), ("", 2000), ("START", 100), ("", 2000), ("A", 100), ("", 2000), ("A", 100), ("", 3000, "played")],
                   lambda notes, files, shots: "saves/sram.dat time" in files and ram(files)[0x10] in (7, 9) and ram(files)[0xF360:0xF362] == (935).to_bytes(2, "little")),
    "Y2-save": (SAVE, [("", 500)], lambda notes, files, shots: on_the_mac(files["saves/save0.sav"])),
    "Y3-folder": (SAVE | {"my sync/readme": b""}, [("ESC", 100), ("drop@my%20sync", 500), ("", 200, "chosen"), ("ESC", 100), ("", 1000)], lambda notes, files, shots: "my sync/saves/save0.sav time" in files),
    "Y3-question": (SAVE | {"my sync/saves/save0.sav": make("M8-zoom")}, [("ESC", 100), ("drop@my%20sync", 200), ("message", 300, "asks"), ("", 300, "after")], lambda notes, files, shots:
                    "saves/replaced" not in " ".join(files) and files["my sync/saves/save0.sav"] != files["saves/save0.sav"]),
    "P3-opengl": (SAVE | {"zelda3.user.ini": with_settings(b"OutputMethod = OpenGL")}, [("", 500, "field"), ("ESC", 100), ("", 300, "settings"), ("ESC", 100), ("ALT+START", 100), ("", 1500, "full")],
                  lambda notes, files, shots: size(shots["full"]) == notes["screen"]),
    "P3-shader": (SAVE | {"zelda3.user.ini": with_settings(b"OutputMethod = OpenGL", b"Shader = my shaders/red.glsl"), "my shaders/red.glsl": RED}, [("", 500, "red"), ("color", 0)],
                  lambda notes, files, shots: int(notes["red"]) > 0 == int(notes["others"])),
    "P2-size": (SAVE, [("", 500), ("size@1500/1500", 700), ("", 300, "square"), ("CTRL+UP", 100), ("", 500, "larger")], lambda notes, files, shots:
                size(shots["square"])[:2] == "14" and size(shots["larger"]) != size(shots["square"])),
    "T19-locked": (SAVE, [("lock@zelda3.user.ini", 0), *page(9, ("DOWN", 100), ("LEFT", 100), ("", 300, "says"))], lambda notes, files, shots: not changed(files)),
    "P6-speed": (SAVE, [("", 1000), ("SHIFT+F2", 100), ("", 10000), ("SHIFT+F3", 100)], lambda notes, files, shots: speed(notes, files)),
    "P7-sound": (SAVE, [("", 3000), ("sound", 3000)], lambda notes, files, shots: level(notes)[1] > .001 and level(notes)[0] < level(notes)[1] * .8),
    **{f"P8-{form}": (SAVE | {"zelda3.user.ini": with_settings(b"EnableMSU = " + on, b"AudioFreq = " + rate)} | {f"msu/alttp_msu-{i}.{form}": tone(form) for i in range(1, 48)},
                      [("", 3000), ("sound", 3000)], lambda notes, files, shots: level(notes)[0] > level(notes)[1] * .8 > .001)
       for form, on, rate in (("pcm", b"true", b"44100"), ("opuz", b"opuz", b"48000"))},
    "M19-api": (SAVE | {"zelda3.user.ini": with_settings(b"CompanionApi = 48174")}, [("get@48174/state", 0)], lambda notes, files, shots: json.loads(notes["answer"])["in_game"]),
}


def keys(button):
    return button if "@" in button or button.islower() else re.sub("[A-Z]+[0-9]?|[-0]", lambda name: str(BUTTONS[name[0]]), button)


def files(name, package, server):
    """A scene's folder. `server`: the name of pc_music's program there, and its bytes."""
    if name in PROGRAM:
        more, steps = dict(PROGRAM[name][0]), PROGRAM[name][1]
        if "zelda3_assets.dat" in more:
            more = {"saves/save0.sav": make("M2-field")} | more
    else:
        # In some saves Link still ends a step in the first frames.
        steps = [("", 500), *SCENES[name][3]]
        more = SAVE | {"zelda3.user.ini": settings(name).replace(b"\nFullscreen = 1", b"\nFullscreen = 0"), "saves/save0.sav": make(name)}
    if more.pop("server", None) is not None:
        more[server[0]] = server[1]
    if "saves/save0.sav" in more:
        more = more | {f"saves/modern-slot{slot}.dat": slot_file(name if name in SCENES else "M2-field") for slot in (1, 2, 3)}
    lines = "".join(f"{keys(button)} {ms} {name + '-' + picture[0] if picture else ''}\n" for button, ms, *picture in steps)
    return package | more | {"steps": lines.encode()}
