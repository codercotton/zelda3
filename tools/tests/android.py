#!/usr/bin/env python3
"""Checks the Android app on an emulator or a phone: the setup with the real ROM, the first
settings, the game data, the picture, the saves, and the settings screen.

usage: [APK=release] tools/tests/android.py <adb serial> <folder for the screenshots> [part...]

The parts need nothing from each other, so they can run on two devices at the same time:
  setup    the setup, the game and its settings
  play     the on-screen controls, music and sprites
  pages    the pages of the settings, the reset, and a file that cannot be written
  battery  the game's own save, after a cold start with no save state
  sync     the sync folder for the saves, the sprites and the music, and a second setup
  speed    60 frames a second (an emulator with `-vsync-rate 120` has a faster display)
  sound    the game's own sound, and a track of each form
  pad      a controller, which the device's own `uinput` plays
  music    the download of the music, from a server on this Mac, and the zip of a pack (the debug app)
  motor    the phone's own motor, while no controller is connected
  window   other shapes of the screen, and a camera at its side (an emulator)
  lock     the on-screen L toggles the lock-on, and a keyboard follows the setting
  M1, M2…  the Modern features, by their rows in docs/parity.md (the scenes: android_scenes.py)
It installs the debug app from build/android (tools/android/build.sh) and REMOVES
the app's data on that device first. APK=release takes the release app: only on an emulator with
`adb root`, because Android lets nobody else read the files of such an app. Needs zelda3.sfc and zelda3_assets.dat in the repository.
"""
import hashlib, io, json, math, os, re, struct, subprocess, sys, tempfile, threading, time, zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from android_scenes import BUTTONS, SCENES, game_ram, make, settings, slot_file

repo = Path(__file__).resolve().parents[2]
serial = sys.argv[1]
shots = Path(sys.argv[2])
halves = sys.argv[3:] or ["setup", "play", "pages", "battery", "sync", "speed", "sound", "pad", "music", "motor", "window", "lock", *(name.split("-")[0] for name in SCENES)]
app = "com.tenneytech.zelda3"
build = os.environ.get("APK", "debug")
expected = repo / "android/app/src/test/resources"
failed = 0


def adb(*args, check=False):
    return subprocess.run(["adb", "-s", serial, *map(str, args)], capture_output=True, check=check).stdout


def shell(command):
    return adb("shell", command).decode(errors="replace").strip()


def own(command):
    """Runs a command as the app, in its game folder."""
    if build == "release":
        home = f"/data/data/{app}"
        return adb("exec-out", f"mkdir -p {home}/files; cd {home}/files && {{ {command}; }}; chown -R $(stat -c %u:%g ..) .; restorecon -RF {home} >/dev/null 2>&1")
    return adb("exec-out", f"run-as {app} sh -c 'mkdir -p files; cd files && {command}'")


def check(name, ok, detail=""):
    global failed
    failed += not ok
    print(("ok      " if ok else "FAILED  ") + name + (f": {detail}" if detail and not ok else ""), flush=True)


def wait(what, seconds=20):
    """The first true value of `what`, or its last value."""
    end = time.time() + seconds
    while not (value := what()) and time.time() < end:
        time.sleep(0.5)
    return value


def texts():
    """All items on the screen, as XML."""
    return adb("exec-out", "uiautomator dump /dev/tty").decode(errors="replace")


def find(text):
    """The middle of the item on the screen with this text."""
    for node in re.findall(r"<node [^>]*>", texts()):
        if re.search(rf'(?:text|content-desc)="{re.escape(text)}"', node):
            x1, y1, x2, y2 = map(int, re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', node).groups())
            return (x1 + x2) // 2, (y1 + y2) // 2


def tap(text, seconds=10, scroll=False):
    for _ in range(6 if scroll else 0):  # A button at the bottom edge can cover the item.
        if (find(text) or (0, 9999))[1] < 880:
            break
        shell("input swipe 1200 800 1200 450 300")
    place = wait(lambda: find(text), seconds)
    check(f'"{text}" is on the screen', bool(place), "not found")
    if not place:
        shot("missing")
    if place:
        shell("input tap %d %d" % place)
        time.sleep(1)
    return place


def pick(file):
    """Chooses a file of the Downloads folder in Android's picker, which opens at its last place."""
    if not wait(lambda: find(file), 3):
        tap("Show roots")
        tap("Downloads")
    return tap(file, scroll=True)


def shot(name):
    """Saves a screenshot. Returns how many colors the middle has, where no on-screen button is."""
    raw = adb("exec-out", "screencap")
    (shots / f"{name}.png").write_bytes(adb("exec-out", "screencap -p"))
    if len(raw) < 16:  # a busy device gives none
        return 0
    width, height = struct.unpack_from("<II", raw)
    return len({raw[i:i + 4] for y in range(height * 3 // 10, height * 6 // 10, 7)
                for i in range(16 + 4 * (y * width + width * 35 // 100), 16 + 4 * (y * width + width * 65 // 100), 28)})


def draws(name):
    """True as soon as the game shows a picture. A black screen or one color is no picture."""
    return bool(wait(lambda: shot(name) > 10))


def bars_go(after):
    """SDL can bring Android's bars back over the game, where they take the touches of the gear."""
    check(f"Android's bars are not over the game after {after}", bool(wait(lambda: re.search(r"InsetsSource id=\w+ type=statusBars .*visible=false", shell("dumpsys window")), 3)))


def pid():
    return shell(f"pidof {app}")


def autosave():
    """The game's RAM, from the save that it writes when the app leaves the screen."""
    own("rm -f saves/save0.sav")
    shell("input keyevent KEYCODE_HOME")
    save = wait(lambda: len(save := own("cat saves/save0.sav 2>/dev/null")) > 32 and len(game_ram(save)) == 0x20000 and save)
    return game_ram(save) if save else bytes(0x20000)


def saved():
    """Link's place."""
    y, x = struct.unpack_from("<HH", autosave(), 0x20)
    return x, y


def give(data, name):
    """Puts a file in the app's folder."""
    with tempfile.NamedTemporaryFile() as file:
        Path(file.name).write_bytes(data)
        adb("push", file.name, "/data/local/tmp/given")
    own(f"cp /data/local/tmp/given {name}")


class Input:
    """A keyboard or a controller that the device's `uinput` plays: `adb` can do that on a phone too."""
    def __init__(self, name, vendor, product, configuration, **more):
        self.tool = subprocess.Popen(["adb", "-s", serial, "shell", "uinput -"], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, text=True)
        self.send(command="register", name=name, vid=vendor, pid=product, bus="usb", configuration=configuration, **more)
        time.sleep(2)

    def send(self, **command):
        print(json.dumps({"id": 1, **command}), file=self.tool.stdin, flush=True)

    def set(self, kind, *values):
        self.send(command="inject", events=[number for code, value in values for number in (kind, code, value)] + [0, 0, 0])

    def close(self):
        self.tool.stdin.close()
        self.tool.wait(10)
        time.sleep(1)


keyboard = None


def press(button, milliseconds, picture=None):
    """Holds a button of the keyboard, or waits. The device takes the picture, while the button is down.
    A short press gets eight pictures in half a second, because a jump is over by then."""
    global keyboard
    keyboard = keyboard or Input("Keys", 0x18D1, 1, [{"type": 100, "data": [1]}, {"type": 101, "data": [*BUTTONS.values()]}])
    keys = [BUTTONS[name] for name in re.split("[+,]", button) if name]
    seconds = milliseconds / 1000
    count = 8 if keys and seconds < 0.3 else 1
    file = "/data/local/tmp/shot"
    if picture:
        pictures = f"rm -f {file}*; for i in {' '.join(map(str, range(count)))}; do screencap -p {file}$i & sleep 0.06; done; wait"
        camera = subprocess.Popen(["adb", "-s", serial, "shell", f"sleep {seconds * .4 if keys else seconds}; {pictures}"])
    for together in [[key] for key in keys] if "," in button else [keys]:
        for down in 1, 0:
            if together:
                keyboard.set(1, *[(key, down) for key in together])
                if down:  # The device keeps the time: a cursor must stop at its place.
                    keyboard.send(command="delay", duration=milliseconds)
            time.sleep(seconds if down else 0.06)
    if picture:
        camera.wait()
        for i in range(count):
            (shots / f"{picture}{i or ''}.png").write_bytes(adb("exec-out", f"cat {file}{i}"))


def hold(button, milliseconds):
    """Holds a button of the on-screen controls: PadLayout.kt."""
    width, height = sorted(map(int, re.findall(r"\d+", shell("wm size").split("\n")[-1])), reverse=True)
    density = int(re.findall(r"\d+", shell("wm density"))[-1]) / 160
    camera = re.search(r"DisplayCutout\{insets=Rect\((\d+), (\d+)", shell("dumpsys display"))
    camera = max(map(int, camera.groups())) if camera else 0
    unit = min(60 * density, height / 6.5, (width - camera) / 12)
    x, y = camera + unit * 1.6, height - max(unit * 1.6, height * 0.28)
    dx, dy = {"Right": (1, 0), "Left": (-1, 0), "Up": (0, -1), "Down": (0, 1), "L": (0, -2.1)}[button]
    x, y = x + dx * unit, y + dy * unit
    shell(f"input swipe {x:.0f} {y:.0f} {x:.0f} {y:.0f} {milliseconds}")


def open_settings():
    """The gear shows for four seconds after a touch beside the controls."""
    for _ in range(3):
        shell("input tap 1200 200")
        if place := find("Settings"):
            shell("input tap %d %d" % place)
            return bool(wait(lambda: find("Done"), 5))
    return False


def log():
    return own("cat log.txt").decode(errors="replace")


shots.mkdir(parents=True, exist_ok=True)
adb("wait-for-device")
adb("logcat", "-b", "crash", "-c")
# Android's own hint about full screen, which covers the first app that uses it on a new device.
shell("settings put secure immersive_mode_confirmations confirmed")
adb("uninstall", app)
if build == "release":
    adb("root")
    wait(lambda: shell("id -u") == "0")
apk = repo / f"build/android/app/outputs/apk/{build}/app-{build}.apk"
result = adb("install", "-r", apk).decode()
check("the app installs", "Success" in result, result)
adb("push", repo / "zelda3.sfc", "/sdcard/Download/zelda3.sfc")
own("echo http://127.0.0.1:1/page > music-page.txt")  # no check asks the real page
wrong = repo / "zelda3.ini"
adb("push", wrong, "/sdcard/Download/wrong.sfc")
shell("content call --uri content://media --method scan_volume --arg external_primary")
start = f"am start -W -n {app}/.GameActivity"

if "setup" in halves:
    print("== the setup")
    shell(start)
    for name in "wrong.sfc", "zelda3.sfc":
        if not tap("Choose ROM…"):
            sys.exit("FAILED: the setup screen does not show.\n" + shell("logcat -d -b crash | tail -30"))
        pick(name)
        if name == "wrong.sfc":
            check("a wrong file gets a message", bool(wait(lambda: find("This is not the US version, so the game cannot use it."))))
            check("a wrong file changes nothing", b"zelda3.sfc" not in own("ls"))
            shot("setup")
    check("the screen says that the game makes its data", bool(wait(lambda: "Making the game data" in shell("dumpsys notification --noredact"), 2)))
    shot("setup-data")
    assets = wait(lambda: own("cat zelda3_assets.dat 2>/dev/null"))
    time.sleep(1)
    check("the game data is the Mac's, byte for byte", own("cat zelda3_assets.dat") == (repo / "zelda3_assets.dat").read_bytes())
    check("the first settings are the launcher's", own("cat zelda3.user.ini") == (expected / "first-launch.ini").read_bytes())

    print("== the game")
    check("the game draws", draws("game"))
    check("the game prints no error", "Error" not in log(), log())
    first = pid()
    shell("input keyevent KEYCODE_HOME")
    check("the app saves when it leaves the screen", bool(wait(lambda: b"save0.sav" in own("ls saves"), 8)))
    shell(start)
    check("the game goes on in the same process", pid() == first and first != "", f"{first} {pid()}")
    check("the game draws after it comes back", draws("back"))
    shell(f"am force-stop {app}")
    shell(start)
    check("the game starts again from its files", draws("again") and "Error" not in log(), log())

    print("== the settings")
    first = pid()
    shell("input keyevent KEYCODE_BACK")
    tap("Classic")
    check("a style is saved", bool(wait(lambda: own("cat zelda3.user.ini") == (expected / "classic.ini").read_bytes(), 5)))
    shot("settings")
    tap("Done")
    check("the game starts again in place", pid() == first, f"{first} {pid()}")
    check("the game draws in 4:3", draws("classic"))

if "play" in halves:
    print("== the on-screen controls")
    shell(f"am force-stop {app}")
    place = "/data/local/tmp/walk.sav"  # Link has open ground below him, and no message shows first.
    adb("push", repo / "saves/ref/Chapter 2 - After Eastern Palace.sav", place)
    own(f"mkdir -p saves; cp {place} saves/save0.sav")
    for file, name in (repo / "zelda3.sfc", "zelda3.sfc"), (expected / "first-launch.ini", "zelda3.user.ini"):
        adb("push", file, f"/data/local/tmp/{name}")
        own(f"cp /data/local/tmp/{name} .")
    shell(start)
    draws("field")
    _, y = saved()
    shell(start)
    time.sleep(1)
    hold("Down", 700)
    _, walked = saved()
    check("Link walks down while the D-pad is held", walked > y + 20, f"{y} to {walked}")
    shell(start)
    time.sleep(1)
    check("the gear opens the settings", open_settings())
    tap("On-Screen Controls", scroll=True)
    tap("Off")
    tap("Done")
    time.sleep(1)
    shot("off")
    hold("Down", 700)
    _, stayed = saved()
    check("no control answers when they are off", stayed == walked, f"{walked} to {stayed}")

    print("== the player's own files")
    # A sprite with no pixels and a track with a second of silence: they hold nobody's work.
    sprite = struct.pack("<4sBIIHIHH6x", b"ZSPR", 1, 0, 29, 0x7000, 29 + 0x7000, 124, 1) + bytes(0x7000 + 124)
    track = b"MSU1" + bytes(4 + 44100 * 4)
    with tempfile.TemporaryDirectory() as folder:
        for name, data in ("Nobody.zspr", sprite), ("silence-2.pcm", track):
            (Path(folder) / name).write_bytes(data)
            adb("push", f"{folder}/{name}", "/sdcard/Download/")
    shell("content call --uri content://media --method scan_volume --arg external_primary")
    shell(start)
    time.sleep(1)
    open_settings()
    tap("Add a Sprite…", scroll=True)
    pick("Nobody.zspr")
    tap("Add Tracks…", scroll=True)
    pick("silence-2.pcm")
    check("the track is here", bool(wait(lambda: find("1 track is on this device."), 8)))
    shot("files")
    tap("Orchestral Music")
    tap("Done")
    check("the game plays the track", bool(wait(lambda: "Loading MSU msu/alttp_msu-2.pcm" in log(), 8)) and "Unable to read" not in log(), log())
    check("the game uses the sprite", "Loading Link Graphics: sprites/Nobody.zspr" in log() and "Unable to load" not in log(), log())
    shot("sprite")

def load(name):
    """Starts the game in a scene. False when it shows no picture."""
    shell(f"am force-stop {app}")
    own("rm -f saves/map-zoom.dat")
    give(settings(name), "zelda3.user.ini")
    give(make(name), "saves/save0.sav")
    for slot in 1, 2, 3:
        give(slot_file(name), f"saves/modern-slot{slot}.dat")
    shell(start)
    return draws(name)


def forget():
    """Takes the choices of an earlier part away: the on-screen controls and the sync folder."""
    shell(f"am force-stop {app}")
    own("rm -rf ../shared_prefs msu")


def ini():
    return own("cat zelda3.user.ini").decode()


def settings_of(text, section):
    """The lines of a section that set something."""
    return [line.strip() for line in re.split(r"(?m)^\[", text) if line.startswith(section) for line in line.split("\n")[1:]
            if line.strip() and line[0] != "#"]


def end_of_page():
    for _ in range(6):
        shell("input swipe 1200 850 1200 250 120")
    time.sleep(0.5)


scenes = [name for name in SCENES if name.split("-")[0] in halves]
if scenes or {"pages", "battery", "sync", "speed", "sound", "pad", "music", "motor", "window"} & {*halves}:
    own("mkdir -p saves")
    give((repo / "zelda3.sfc").read_bytes(), "zelda3.sfc")

if "pages" in halves:
    print("== the settings' pages")
    load("M2-field")
    for button in "START", "UP", "UP":
        press(button, 100)
        time.sleep(0.2)
    before = autosave()
    shell(start)
    time.sleep(1)
    press("A", 100)
    check("the start menu's Settings entry opens the settings", bool(wait(lambda: find("Done"), 5)))
    first = ini()
    for page, row, line in (("General", "Wide picture", "ExtendedAspectRatio = 4:3"), ("Graphics", "Dim flashes", "DimFlashes = 1"),
                            ("Sound", "Resume music", "ResumeMSU = 0"), ("Features", "Four bombs at once", "MoreActiveBombs = 0")):
        end_of_page()
        tap(page)
        shot(f"page-{page}")
        check(f"{page}: the file does not have {line} yet", line not in ini(), line)
        tap(row, scroll=True)
        check(f"{page}: a touch writes {line}", bool(wait(lambda: re.search(rf"(?m)^{re.escape(line)}", ini()), 5)))
        end_of_page()
        tap("Reset This Page to Defaults")
        shell("input keyevent KEYCODE_BACK")
        time.sleep(0.5)
    check("the reset takes the template's own values", settings_of(ini(), "Sound") == settings_of((repo / "zelda3.ini").read_text(), "Sound"))
    end_of_page()
    tap("General")
    tap("Autosave")  # The template has it off, and the next check needs the save.
    tap("Done")
    time.sleep(1)
    shot("page-after")
    after = autosave()
    same = [name for name, at, size in (("place", 0x20, 4), ("area", 0x8A, 1), ("module", 0x10, 1), ("life, items and flags", 0xF340, 0x100))
            if before[at:at + size] != after[at:at + size]]
    check("the game goes on where it was", not same, f"another {same}")
    shell(start)
    time.sleep(1)
    shell("input keyevent KEYCODE_BACK")
    wait(lambda: find("Done"), 5)
    own("chmod 500 .")
    tap("Classic")
    shot("page-error")
    check("a file that cannot be written gives a message", "Could not save zelda3.user.ini" in texts())
    own("chmod 700 .")

if "battery" in halves:
    print("== the battery save")
    own("rm -f saves/sram.dat")
    load("M2-field")
    for button in "START", "UP", "UP", "RIGHT", "A":
        press(button, 100)
        time.sleep(0.2)
    check("Save and quit writes the game's own save", bool(wait(lambda: b"sram.dat" in own("ls saves"), 5)))
    own("rm -f saves/save0.sav")
    files = {*own("ls . saves").split()}
    check("an update installs", b"Success" in adb("install", "-r", apk))
    check("an update keeps the player's files", files <= {*own("ls . saves").split()})
    shell(start)
    time.sleep(3)
    for button, seconds in ("START", 2), ("START", 2), ("A", 2), ("A", 3):  # the intro, the title, the file, where to start
        press(button, 100)
        time.sleep(seconds)
        shot(f"battery-{button}")
    ram = autosave()
    check("a cold start plays the saved file", ram[0x10] in (7, 9) and ram[0xF360:0xF362] == (935).to_bytes(2, "little"), f"module {ram[0x10]}, rupees {ram[0xF360:0xF362].hex()}")


if "sync" in halves:
    print("== the sync folder")
    folder = "/sdcard/Documents/Zelda3 Sync"

    def there(name):
        return adb("exec-out", f"cat '{folder}/{name}' 2>/dev/null")

    def arrives(data, name):
        """Another device's file comes to the folder."""
        with tempfile.NamedTemporaryFile() as file:
            Path(file.name).write_bytes(data)
            adb("push", file.name, "/data/local/tmp/arrives")
        shell(f"mkdir -p '{folder}/{Path(name).parent}'; cp /data/local/tmp/arrives '{folder}/{name}'")

    def place(save):
        """Indoors or not, the area and the room."""
        ram = game_ram(save)
        return ram[0x1B], ram[0x8A], ram[0xA0]

    def choose_folder():
        tap("Sync Folder…", scroll=True)
        if not wait(lambda: find("Zelda3 Sync"), 3):  # The picker opens at its last place.
            tap("Documents", scroll=True)
        tap("Zelda3 Sync", scroll=True)
        shot("sync-picker")
        tap("USE THIS FOLDER")
        tap("ALLOW")

    sprite = b"ZSPR" + bytes(40)
    field, house = make("M2-field"), make("C2-house")
    shell(f"rm -rf '{folder}'; mkdir -p '{folder}'")
    arrives(sprite, "sprites/Far.zspr")
    load("C2-house")
    own("rm -rf msu sprites; mkdir msu sprites; echo track > msu/alttp_msu-3.pcm; echo ZSPR-near > sprites/Near.zspr")
    open_settings()
    tap("Orchestral Music", scroll=True)
    choose_folder()
    check("the saves go to the folder", bool(wait(lambda: there("saves/save0.sav") == own("cat saves/save0.sav") != b"", 8)))
    check("the sprites go both ways", bool(wait(lambda: there("sprites/Near.zspr") == b"ZSPR-near\n" and own("cat sprites/Far.zspr") == sprite, 5)))
    check("the music goes there while it is on", bool(wait(lambda: there("msu/alttp_msu-3.pcm") == b"track\n", 5)))
    shell("input swipe 1200 800 1200 450 300")
    shot("sync-on")
    tap("Done")
    time.sleep(2)
    bars_go("the folder picker")
    first = own("cat saves/save0.sav")
    arrives(field, "saves/save0.sav")
    check("a newer save arrives during the game", bool(wait(lambda: own("cat saves/save0.sav") == field, 40)))
    check("the old one is in saves/replaced", own("cat saves/replaced/save0.sav") == first)
    time.sleep(2)
    shot("sync-newer")
    shell("input keyevent KEYCODE_HOME")
    check("a save goes to the folder when the app leaves the screen", bool(wait(lambda: there("saves/save0.sav") == own("cat saves/save0.sav") != field, 8)))
    check("the game played the newer save", place(there("saves/save0.sav")) == place(field) != place(house))
    shell(f"am force-stop {app}")
    time.sleep(1)
    arrives(house, "saves/save0.sav")
    shell(start)
    time.sleep(3)
    shell("input keyevent KEYCODE_HOME")
    check("the game starts with the newer save", bool(wait(lambda: there("saves/save0.sav") not in (house, b""), 8)) and place(there("saves/save0.sav")) == place(house))

    def names():
        return shell(f"cd '{folder}' && find . -type f").split("\n")
    known = r"\./(saves/(save0\.sav|sram\.dat|modern-slot\d\.dat)|sprites/(Far|Near)\.zspr|msu/alttp_msu-3\.pcm)"
    check("the folder has nothing else", bool(wait(lambda: all(re.fullmatch(known, name) for name in names()), 5)), str(names()))
    shell(start)
    time.sleep(1)
    open_settings()
    tap("Stop Syncing", scroll=True)
    check("the sync stops", bool(wait(lambda: not find("Stop Syncing"), 5)))
    arrives(field, "saves/save0.sav")
    shell(f"touch -d '2024-01-01 12:00:00' '{folder}/saves/save0.sav'")
    choose_folder()
    shot("sync-question")
    tap("The Folder's Saves")
    tap("Done")
    time.sleep(2)
    shell("input keyevent KEYCODE_HOME")
    check("the game plays the save that waited in the folder", bool(wait(lambda: there("saves/save0.sav") not in (field, b""), 8)) and place(there("saves/save0.sav")) == place(field))
    shell(start)
    time.sleep(1)
    open_settings()

    print("== a second setup")
    own("echo broken > zelda3_assets.dat")
    tap("Choose Another ROM…", scroll=True)
    pick("zelda3.sfc")
    shot("setup-again")
    tap("Done")
    check("the game data is made again", bool(wait(lambda: own("cat zelda3_assets.dat") == (repo / "zelda3_assets.dat").read_bytes(), 10)))
    check("the game goes on", draws("setup-after"))
    bars_go("a new ROM")


def frames():
    """The game's frames a second, from the times at which the display showed the last 127."""
    layer = re.search(rf"^(?:RequestedLayerState{{)?(.*SurfaceView\[{app}/.*\(BLAST\)#\d+)", shell("dumpsys SurfaceFlinger --list"), re.M)
    lines = shell(f"dumpsys SurfaceFlinger --latency '{layer[1]}'").split("\n")[1:] if layer else []
    times = [int(line.split()[1]) for line in lines if len(line.split()) == 3 and 0 < int(line.split()[1]) < 2 ** 62]
    return (len(times) - 1) / (times[-1] - times[0]) * 1e9 if len(times) > 60 else 0


def loudness():
    """The loudest moment of the last 3 seconds in Android's mixer, in dB, and if the sound is a steady tone."""
    # A phone has more than one mixer. The newest history is the one of the mixer that plays.
    histories = [re.findall(r"^ +(\d\d-\d\d [\d:.]+): +(.*)$", text.split("power history")[0], re.M)
                 for text in re.split(r"power history(?! \(resolution: 1000)", shell("dumpsys media.audio_flinger"))[1:]]
    newest = max((history for history in histories if history), key=lambda history: history[-1][0], default=[])
    levels = sorted(float(value) for _, line in newest[-6:] for value in re.findall(r"-?\d+\.\d", line.split("sum")[0])) or [-99]
    return levels[-1], sum(abs(level - levels[len(levels) // 2]) < 1 for level in levels) > len(levels) * 0.7


if "speed" in halves:
    print("== the speed")
    # Android 15 and later hold a game at 60 frames a second. Here the game must do that itself. A phone keeps its settings.
    switch, emulator = "debug.graphics.game_default_frame_rate.disabled", serial.startswith("emulator")
    if emulator:
        before = shell(f"getprop {switch}")
        shell(f"setprop {switch} true; settings put system peak_refresh_rate 240; settings put system min_refresh_rate 240")
    load("M2-field")
    time.sleep(4)
    rate = re.search(r"activeMode=.*?([\d.]+) Hz", shell("dumpsys SurfaceFlinger"))[1]
    own_limit = shell("dumpsys display | grep mFrameRateOverrides")
    game = frames()
    check(f"60 frames a second on a display of {rate} Hz", 59 < game < 61 and (not emulator or "frameRateHz" not in own_limit), f"{game:.1f} {own_limit}")
    if emulator:
        shell(f"setprop {switch} '{before}'; settings delete system peak_refresh_rate; settings delete system min_refresh_rate")

if "sound" in halves:
    print("== the sound")
    # A second of a loud tone, as PCM and as one Opus packet again and again. They hold nobody's work.
    wave = b"".join(struct.pack("<hh", *[round(30000 * math.sin(i * math.tau / 100))] * 2) for i in range(44100))
    packet = bytes.fromhex("babf8d274eec41123a5c6322446bce739c8e6f7344400a59bec3b7559d7b3e4213020339a3e389c45d67b2130432ec5d533b13b0fc4ffa849b01f9")
    tones = {"pcm": b"MSU1" + bytes(4) + wave,
             "opuz": b"OPUZ" + bytes(4) + struct.pack("<IIH", 18, 48000, 0xC000) + (struct.pack("<H", 0x8000 | len(packet)) + packet) * 50}
    load("M2-field")
    time.sleep(5)
    level, steady = loudness()
    check("the game sounds", level > -75 and not steady, f"{level} dB")
    for form, tone in tones.items():
        shell(f"am force-stop {app}")
        own("rm -rf msu; mkdir msu")
        for track in range(1, 48):
            give(tone, f"msu/alttp_msu-{track}.{form}")
        give(settings("M2-field").replace(b"EnableMSU = false", b"EnableMSU = " + {"pcm": b"true", "opuz": b"opuz"}[form])
             .replace(b"AudioFreq = 44100", b"AudioFreq = " + {"pcm": b"44100", "opuz": b"48000"}[form]), "zelda3.user.ini")
        shell(start)
        time.sleep(6)
        level, steady = loudness()
        check(f"a track in the form {form} plays", level > -75 and steady and f".{form}" in log() and "MSU read" not in log(), f"{level} dB")
    shell("input keyevent KEYCODE_HOME")
    time.sleep(3)
    check("no sound comes from the background", "zelda" not in shell("dumpsys audio | grep 'state:started'"))


class Pad(Input):
    """A controller with the USB numbers of a real one."""
    BUTTONS = {"A": 304, "B": 305, "X": 307, "Y": 308, "L": 310, "R": 311, "SELECT": 314, "START": 315}  # as on an Xbox controller
    AXES = {"X": 0, "Y": 1, "L2": 2, "RX": 3, "RY": 4, "R2": 5, "HAT_X": 16, "HAT_Y": 17}

    def __init__(self, name, vendor, product):
        # SDL2 knows a controller by its axes too, and Nintendo's has no analog triggers.
        axes = [code for code in self.AXES.values() if vendor != 0x057E or code not in (2, 5)]
        super().__init__(name, vendor, product, [
            {"type": 100, "data": [1, 3, 21]}, {"type": 101, "data": [*self.BUTTONS.values(), 316, 317, 318]},
            {"type": 103, "data": axes}, {"type": 107, "data": [80]}], ff_effects_max=1,
            abs_info=[{"code": code, "info": {"value": 0, "minimum": least, "maximum": top, "fuzz": 0, "flat": 0, "resolution": 0}}
                      for code in axes for least, top in [(-1, 1) if code >= 16 else (0, 255) if code in (2, 5) else (-32767, 32767)]])

    def turn(self, kind, code, value, seconds):
        self.set(kind, (code, value))
        time.sleep(seconds)
        self.set(kind, (code, 0))
        time.sleep(0.4)

    def press(self, button, seconds=0.1):
        self.turn(1, self.BUTTONS[button], 1, seconds)

    def push(self, axis, value, seconds):
        if abs(value) > 1:  # A stick passes the small values first. SDL2 takes its first value as its place at rest.
            self.turn(3, self.AXES[axis], value // 8, 0.05)
        self.turn(3, self.AXES[axis], value, seconds)

    def vibrates(self, act):
        """True when the motor runs during or soon after `act`."""
        look = subprocess.Popen(["adb", "-s", serial, "shell", "timeout 3 sh -c \"while :; do dumpsys input | grep 'Vibrating: true'; done\""], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        time.sleep(0.5)
        act()
        return b"true" in look.communicate()[0]


def touch_moves(way):
    """True when the on-screen D-pad moves Link to that side."""
    shell(start)
    time.sleep(1)
    before, _ = saved()
    shell(start)
    time.sleep(1)
    hold(way, 400)
    return abs(saved()[0] - before) > 20


if "pad" in halves:
    print("== a controller")
    adb("root")
    time.sleep(1)
    adb("wait-for-device")
    forget()
    load("C2-house")
    check("the on-screen controls answer while no controller is here", touch_moves("Right"))
    pad = Pad("Pad One", 0x045E, 0x028E)
    check("they go when a controller connects", not touch_moves("Left"))
    x, _ = saved()
    shell(start)
    time.sleep(4)  # SDL2 looks for a new controller every 3 seconds of play.
    shot("pad")
    pad.push("X", -32767, 0.4)
    left, _ = saved()
    check("the stick moves Link", left < x - 20, f"{x} to {left}")
    shell(start)
    time.sleep(1)
    # B is the button at the right, which is the game's A.
    check("the landing of a jump vibrates", pad.vibrates(lambda: pad.press("B")))
    pad.push("HAT_X", 1, 0.4)
    right, _ = saved()
    check("the D-pad moves Link", right > left + 20, f"{left} to {right}")
    shell(start)
    time.sleep(1)
    pad.press("START")
    check("Start opens the menu", autosave()[0x66D] == 3)
    shell(start)
    time.sleep(1)
    pad.press("START")
    time.sleep(0.5)
    shell("input keyevent KEYCODE_BACK")
    tap("Controller Buttons", scroll=True)
    check("the page names the controller", bool(wait(lambda: find("Xbox 360 Controller"), 5)))
    shot("pad-buttons")
    first = ini()
    tap("A", scroll=True)
    check("the row waits for a press", bool(find("Press a button…")))
    pad.press("X")
    changed = [line.strip() for line in ini().split("\n") if line not in first.split("\n")]
    check("the pressed button takes the row, and the two change places",
          changed == ["Controls = DpadUp, DpadDown, DpadLeft, DpadRight, Back, Start, X, A, Y, B, Lb, Rb"], str(changed))
    tap("L", scroll=True)
    pad.push("L2", 255, 0.3)
    check("a trigger is a button too", ini().count("X, A, Y, B, L2, Rb") == 1, ini()[ini().index("Controls = "):][:90])
    end_of_page()
    place = find("Test Vibration")
    check("Test Vibration vibrates", pad.vibrates(lambda: shell("input tap %d %d" % place)))
    tap("Reset to Defaults")
    check("the reset takes the buttons back", ini() == first)
    pad.close()
    check("the page sees that the controller is gone", bool(wait(lambda: not find("Test Vibration"), 8)))
    pad = Pad("Pad Two", 0x057E, 0x2009)
    for _ in range(5):
        shell("input swipe 1200 250 1200 850 120; sleep 0.3")
    named = bool(wait(lambda: find("Nintendo Switch Pro Controller"), 8))
    check("the page names the next controller", named, " ".join(re.findall(r' text="([^"]+)"', texts())))
    find("A") or shell("input swipe 1200 800 1200 450 300")
    shot("pad-nintendo")
    tap("A")
    pad.press("B")
    tap("Y", scroll=True)
    pad.press("Y")  # 308 is the button at the left on this one
    check("the buttons of a Switch controller have the same places", ini() == first, str([line for line in ini().split("\n") if line not in first.split("\n")]))
    tap("Done")
    x, _ = saved()
    shell(f"am force-stop {app}")
    shell(start)
    time.sleep(4)
    pad.push("X", -32767, 0.4)
    left, _ = saved()
    check("a controller from before the start moves Link", left < x - 10, f"{x} to {left}")
    pad.close()
    check("the on-screen controls answer again", touch_moves("Right"))

class MusicPage(BaseHTTPRequestHandler):
    """The page of a pack, and the pack. Each visit has a new link, and the older ones end. It is slow, and breaks once."""
    tracks = {f"alttp_msu-{i}.pcm": b"MSU1" + bytes([i, 0, 0, 0]) + bytes(4 * 44100) for i in range(1, 48)}
    data = io.BytesIO()
    with zipfile.ZipFile(data, "w") as out:
        for track in tracks.items():
            out.writestr(*track)
    pack = data.getvalue()
    visits, starts, breaks, pause = 0, [], True, 0.1

    def do_GET(self):
        page = type(self)
        if self.path == "/page":
            page.visits += 1
            # As the real page: a phone's browser gets a button that leads to another page.
            link = "page?dkey=1" if "Android" in self.headers["User-Agent"] else f"file-{page.visits}"
            body, start = f'<a class="input"\n href="http://127.0.0.1:48180/{link}" id="downloadButton">Download</a>'.encode(), 0
        elif self.path == f"/file-{page.visits}":
            body, start = page.pack, int((self.headers["Range"] or "bytes=0-")[6:-1])
        else:
            return self.send_error(404)
        self.send_response(206 if self.headers["Range"] else 200)
        self.send_header("Content-Length", len(body) - start)
        self.end_headers()
        if self.command == "HEAD":
            return
        if self.path != "/page":
            page.starts.append(start)
        for at in range(start, len(body), 1 << 17):
            if page.breaks and at > len(body) // 4:
                page.breaks = False
                break
            try:
                self.wfile.write(body[at:at + (1 << 17)])
            except OSError:
                break
            time.sleep(page.pause)

    do_HEAD = do_GET

    def log_message(self, *_):
        pass


def says(pattern):
    """The text on the screen that has this pattern."""
    return re.search(rf'text="([^"]*{pattern}[^"]*)"', texts())


def scrolls_to(pattern):
    """Moves the settings down until this text shows."""
    for _ in range(5):
        if wait(lambda: says(pattern), 1):
            return True
        shell("input swipe 1200 800 1200 450 300")
    return False


def has_pack():
    """The app has the tracks of the pack, byte for byte, and no other file."""
    mine = dict(reversed(line.split()) for line in own("cd msu && sha1sum *").decode().splitlines() if len(line.split()) == 2)
    return mine == {name: hashlib.sha1(data).hexdigest() for name, data in MusicPage.tracks.items()} and own("ls ../no_backup | grep music-pack") == b""


if "music" in halves and build == "debug":
    print("== the download of the music")
    web = ThreadingHTTPServer(("127.0.0.1", 48180), MusicPage)
    threading.Thread(target=web.serve_forever, daemon=True).start()
    adb("reverse", "tcp:48180", "tcp:48180")
    forget()
    own("echo http://127.0.0.1:48180/page > music-page.txt")
    load("M2-field")
    open_settings()
    tap("Orchestral Music", scroll=True)
    check("the switch downloads the tracks, and says how far it is", bool(wait(lambda: says(r"Downloading the tracks: [1-9]\d?% of 8 MB"))))
    shot("music-part")
    check("after a lost connection it goes on, with a new link", bool(wait(lambda: len(MusicPage.starts) == 2 and MusicPage.starts[1] > 0 and MusicPage.visits == 2)), f"{MusicPage.starts} {MusicPage.visits}")
    tap("Orchestral Music")
    check("off stops it", bool(says("Turn this on to download the tracks")) and b"music-pack.part" in own("ls ../no_backup"))
    tap("Orchestral Music")
    check("on goes on from there", bool(wait(lambda: len(MusicPage.starts) == 3 and MusicPage.starts[2] > MusicPage.starts[1])), str(MusicPage.starts))
    # Android can end the app at any moment.
    shell(f"am force-stop {app}")
    shell(start)
    check("the next start of the app goes on too", bool(wait(lambda: len(MusicPage.starts) == 4 and MusicPage.starts[3] > MusicPage.starts[2])), str(MusicPage.starts))
    check("the tracks are here, byte for byte", bool(wait(has_pack, 30)), own("ls msu ../no_backup"))
    open_settings()
    check("the settings count them", scrolls_to("47 tracks are on this device"))
    shot("music-here")

    shell(f"am force-stop {app}")
    own("rm -rf msu")
    with tempfile.TemporaryDirectory() as folder:
        (Path(folder) / "mine-7.pcm").write_bytes(MusicPage.tracks["alttp_msu-1.pcm"])
        adb("push", f"{folder}/mine-7.pcm", "/sdcard/Download/")
    shell("content call --uri content://media --method scan_volume --arg external_primary")
    MusicPage.pause = 1
    shell(start)
    wait(lambda: b"music-pack.part" in own("ls ../no_backup"))
    open_settings()
    tap("Add Tracks…", scroll=True)
    pick("mine-7.pcm")
    MusicPage.pause = 0.1
    time.sleep(10)  # The whole download takes 7 seconds.
    check("a track of the player's own ends the download, and stays alone", own("ls msu").split() == [b"alttp_msu-7.pcm"], own("ls msu"))
    shell("rm /sdcard/Download/mine-7.pcm")

    if serial.startswith("emulator"):
        shell(f"am force-stop {app}")
        own("rm -rf msu")
        asks = MusicPage.visits
        try:
            shell("svc wifi disable")
            wait(lambda: "ni{MOBILE" in shell("dumpsys connectivity | grep 'NetworkAgentInfo{'") and "ni{WIFI" not in shell("dumpsys connectivity | grep 'NetworkAgentInfo{'"))
            shell(start)
            time.sleep(2)
            open_settings()
            check("with cellular data only, it asks for Wi-Fi and gets nothing", scrolls_to("Connect to Wi.Fi to download the tracks") and MusicPage.visits == asks, f"{MusicPage.visits - asks} visits")
            shot("music-cellular")
            tap("Done")
            shell("input keyevent HOME; svc wifi enable")
            wait(lambda: "ni{WIFI" in shell("dumpsys connectivity | grep 'NetworkAgentInfo{'"))
            time.sleep(2)
            shell(start)
            check("it goes on when the player comes back with Wi-Fi", bool(wait(has_pack, 30)), f"{MusicPage.starts}")
        finally:
            shell("svc wifi enable")

    shell(f"am force-stop {app}")
    own("rm -rf msu; echo part > ../no_backup/music-pack.part; echo http://127.0.0.1:1/page > music-page.txt")
    load("M2-field")
    with tempfile.TemporaryDirectory() as folder:
        for name, data in ("pack.zip", MusicPage.pack), ("bad.zip", MusicPage.pack[:len(MusicPage.pack) // 2]):
            (Path(folder) / name).write_bytes(data)
            adb("push", f"{folder}/{name}", "/sdcard/Download/")
    shell("content call --uri content://media --method scan_volume --arg external_primary")
    open_settings()
    tap("Add Tracks…", scroll=True)
    pick("bad.zip")
    check("half a zip gives a message, no track, and no music", bool(wait(lambda: says("This zip is not complete"))) and b"EnableMSU = false" in own("cat zelda3.user.ini") and own("ls msu") == b"", own("ls msu"))
    tap("Add Tracks…")
    pick("pack.zip")
    check("a zip gives its tracks", bool(wait(has_pack)), own("ls msu"))
    check("and turns the music on", b"EnableMSU = true" in own("cat zelda3.user.ini"))
    shell("rm /sdcard/Download/pack.zip /sdcard/Download/bad.zip")
    adb("reverse", "--remove", "tcp:48180")
    web.shutdown()

if "motor" in halves:
    print("== the phone's own motor")
    adb("root")
    time.sleep(1)
    adb("wait-for-device")

    def pulses(act):
        """What Android notes when the game uses the phone's motor during and soon after `act`."""
        def history():
            return set(line for line in shell("dumpsys vibrator_manager").split("\n") if app in line)
        before = history()
        act()
        time.sleep(1)
        return "".join(history() - before)

    def jumps():
        press("A", 60)

    load("M16-jump")
    # As touch feedback, a player who turned that off in Android would feel nothing in the game.
    felt = pulses(jumps)
    check("a jump vibrates the phone, and not as touch feedback", felt and "TOUCH" not in felt, felt)
    pad = Pad("Pad One", 0x045E, 0x028E)
    time.sleep(4)
    check("with a controller the phone stays still", not pulses(jumps))
    pad.close()
    time.sleep(1)
    check("the phone vibrates again when the controller is gone", bool(pulses(jumps)))
    open_settings()
    tap("Controller Buttons", scroll=True)
    end_of_page()
    check("a button tries the phone's motor", bool(pulses(lambda: tap("Vibrate This Phone"))))
    shot("motor")
    load("M16-jump")
    shell(f"am force-stop {app}")
    give(settings("M16-jump").replace(b"ControllerVibration = 1", b"ControllerVibration = 0"), "zelda3.user.ini")
    shell(start)
    draws("motor-off")
    check("it stays still when the setting is off", not pulses(jumps))

if "window" in halves:
    print("== the window's shape")
    load("M2-field")
    camera = "com.android.internal.display.cutout.emulation.tall"
    try:
        first = pid()
        for name, size, density in ("square", "1500x1500", 420), ("tablet", "1600x2560", 320), ("fold", "1840x2208", 420):
            shell(f"wm size {size}; wm density {density}")
            time.sleep(2.5)
            check(f"{name}: the game draws", draws(f"window-{name}"))
        shell("wm size reset; wm density reset")
        time.sleep(2.5)
        check("the first shape again: the game draws", draws("window-back"))
        check("the game never started again", pid() == first and first != "", f"{first} {pid()}")
        x, y = saved()
        shell(start)
        time.sleep(1)
        # Android makes a new activity for this, as after a new wallpaper with other system colors.
        shell(f"wm size 1080x2160; cmd overlay enable {camera}")
        time.sleep(4)
        press("R", 100)  # The next item, so that the HUD shows.
        time.sleep(0.3)
        shot("window-camera")
        check("the game comes back after Android made a new activity", f"{app}/.GameActivity" in shell("dumpsys activity activities | grep topResumedActivity"))
        check("Link is where he was", saved() == (x, y), f"{x, y} and {saved()}")
    finally:
        shell(f"wm size reset; wm density reset; cmd overlay disable {camera}")

if "lock" in halves:
    print("== the lock-on, with Targeting type on Hold")
    def lock():
        """`lockon_target` (src/features.h). The game goes on after it."""
        target = autosave()[0x66E]
        shell(start)
        time.sleep(1)
        return target
    forget()
    load("M15-lock-on")
    hold("L", 100)
    check("a tap of the on-screen L locks on, and the lock stays", lock() != 0)
    hold("L", 100)
    check("the next tap ends the lock", lock() == 0)
    hold("L", 100)
    press("L", 100)
    check("a keyboard's L takes the lock over, and it ends with the press", lock() == 0)

if scenes:
    print("== the Modern features")
for name in scenes:
    drawn = load(name)
    steps, right = SCENES[name][3:]
    for button, milliseconds, *picture in steps:
        press(button, milliseconds, f"{name}-{picture[0]}" if picture else None)
        time.sleep(0.2)
    check(name, drawn and (not right or right(autosave())), "see its picture" if drawn else "no picture")

check("nothing crashed", app not in shell("logcat -d -b crash"), shell("logcat -d -b crash | tail -30"))

print(f"Screenshots: {shots}")
print("All checks passed." if not failed else f"FAILED: {failed}")
sys.exit(failed != 0)
