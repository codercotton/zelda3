#!/usr/bin/env python3
"""Plays the launcher on a Linux desktop with real clicks and keys. It finds each control by its name
through the accessibility interface, as a screen reader does, and reads the files that are left.
tools/tests/linux.sh launcher starts it in the machine.

usage: linux_launcher.py <folder> [setup play...]
The folder has `package` (the download), `rom.sfc`, `data` (the Mac's zelda3_assets.dat), `resources`
(files that the Mac launcher's code made), `server` and its `pack.zip`. The pictures come to `pictures`."""
import os, re, shutil, struct, subprocess, sys, time, urllib.request, warnings
from pathlib import Path

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi
from Xlib import X, error
from Xlib.ext import xtest

from linux_play import Pad, atom, clients, colors, d, e, pixels, root, save, tell, title, wait

warnings.filterwarnings("ignore", category=DeprecationWarning)
home = Path(sys.argv[1]).resolve()
KEYS = {"Return": 28, "Escape": 1, "Down": 108, "Up": 103, "Left": 105, "Right": 106, "Shift": 42, "Ctrl": 29, "J": 36, "F5": 63,
        "KP1": 79, "RightAlt": 100, "Tab": 15, "Space": 57, "End": 107, "A": 30, "Comma": 51, "Alt": 56, "F4": 62}
failed = 0


def check(name, ok, detail=""):
    global failed
    failed += not ok
    print(f"ok      {name}" if ok else f"FAILED  {name} {detail}", flush=True)


def showing(node):
    return node.get_state_set().contains(Atspi.StateType.VISIBLE)


def walk(node):
    if node is None or not showing(node) and node.get_role_name() != "application":
        return
    yield node
    for i in range(node.get_child_count()):
        yield from walk(node.get_child_at_index(i))


class Launcher:
    """The launcher in a new folder with the files of the download."""

    def __init__(self, name, files={}, program="zelda3-launcher", **env):
        self.name, self.folder = name, home / "run" / name
        shutil.rmtree(self.folder, ignore_errors=True)
        shutil.copytree(home / "package", self.folder)
        for file, source in files.items():
            (self.folder / file).parent.mkdir(parents=True, exist_ok=True)
            if isinstance(source, bytes):
                (self.folder / file).write_bytes(source)
            else:
                shutil.copy(source, self.folder / file)
        self.before = {w.id for w in clients()}
        # No check asks the real page of the music, and nobody hears the game.
        env = {**os.environ, "ZELDA3_MUSIC_PAGE": "http://127.0.0.1:48180/page", "SDL_AUDIODRIVER": "dummy"} | env
        self.log = open(self.folder / "log.txt", "w")
        self.program = subprocess.Popen([self.folder / program], cwd="/", env=env, stdout=self.log, stderr=self.log)

    def __enter__(self):
        return self

    def __exit__(self, kind, problem, _):
        if problem:
            check(f"{self.name}: {problem}", False)
        if self.program.poll() not in (None, 0):
            check(f"{self.name}: the launcher runs until the end", False, f"it ended with {self.program.poll()}: " + (self.folder / "log.txt").read_text()[:3000])
        if self.program.poll() is None:
            self.program.terminate()
            self.program.wait()
        subprocess.run(["pkill", "-f", str(self.folder / "zelda3")])
        wait(lambda: not self.windows())
        said = [line for line in (self.folder / "log.txt").read_text().splitlines() if "CRITICAL" in line or "WARNING" in line]
        check(f"{self.name}: GTK has no complaint", not said, said[:3])
        return kind and issubclass(kind, (AssertionError, error.XError))

    def windows(self):
        return [w for w in clients() if w.id not in self.before]

    def window(self, name, seconds=10):
        found = wait(lambda: next((w for w in self.windows() if title(w) == name), None), seconds)
        assert found, f"no window {name!r}, but {[title(w) for w in self.windows()]}"
        return found

    def nodes(self):
        desk = Atspi.get_desktop(0)
        for i in range(desk.get_child_count()):
            app = desk.get_child_at_index(i)
            if app and app.get_process_id() == self.program.pid:
                yield from walk(app)

    def find(self, name, role=None, seconds=5):
        """The control with this name. `role` is a word of its role's name."""
        def matches(node):
            role_name, its = node.get_role_name(), node.get_name()
            # The button of a key has the name of its row and then the key.
            return (role or "") in role_name and (role == "label") == (role_name == "label") and (its == name or role == "button" and its.startswith(name + " "))
        def look():
            try:
                return next((n for n in self.nodes() if matches(n)), None)
            except gi.repository.GLib.Error:  # it went away meanwhile
                return None
        found = wait(look, seconds)
        assert found, f"no {role or 'control'} {name!r}, but {self.texts()}"
        return found

    def texts(self):
        try:
            return [n.get_name() for n in self.nodes() if n.get_role_name() == "label"]
        except gi.repository.GLib.Error:
            return []

    def says(self, text, seconds=5):
        return bool(wait(lambda: any(text in t for t in self.texts()), seconds))

    def place(self, node):
        """The middle of a control on the screen, after the list scrolled to it."""
        frame = node
        while frame.get_role_name() not in ("frame", "dialog", "alert"):
            frame = frame.get_parent()
        window = self.window(frame.get_name())
        shadow = window.get_full_property(atom("_GTK_FRAME_EXTENTS"), X.AnyPropertyType)
        left, _, top, _ = shadow.value if shadow else (0, 0, 0, 0)
        at = root.translate_coords(window, 0, 0)
        whole = frame.get_component_iface().get_extents(Atspi.CoordType.WINDOW)
        for _ in range(60):
            box = node.get_component_iface().get_extents(Atspi.CoordType.WINDOW)
            # A number has its text at the left, and - and + at the right.
            x, y = box.x + (20 if "spin" in node.get_role_name() else box.width // 2), box.y + box.height // 2
            if 60 < y < whole.height - 30 or box.height > whole.height / 2 or frame.get_name() != "Settings":
                break
            self.point(at.x + left + whole.width * 2 // 3, at.y + top + whole.height // 2)
            self.button(5 if y > 60 else 4)
        time.sleep(0.15)
        return at.x + left + x, at.y + top + y

    def point(self, x, y):
        root.warp_pointer(x, y)
        d.sync()
        time.sleep(0.03)

    def button(self, number):
        xtest.fake_input(d, X.ButtonPress, number); d.sync(); time.sleep(0.03)
        xtest.fake_input(d, X.ButtonRelease, number); d.sync(); time.sleep(0.05)

    def click(self, name, role=None):
        self.point(*self.place(self.find(name, role)))
        self.button(1)
        time.sleep(0.25)

    def page(self, name):
        self.point(*self.place(self.find(name, "label")))
        self.button(1)
        time.sleep(0.3)

    def key(self, name):
        codes = [KEYS[k] for k in name.split("+")]
        for code, down in [(c, X.KeyPress) for c in codes] + [(c, X.KeyRelease) for c in codes[::-1]]:
            xtest.fake_input(d, down, code + 8); d.sync(); time.sleep(0.03)
        time.sleep(0.15)

    def picture(self, window, what):
        window = self.window(window)
        tell(window, "_NET_ACTIVE_WINDOW", 2, X.CurrentTime)
        time.sleep(0.6)
        w, h, data = pixels(window)
        left, right, top, bottom = window.get_full_property(atom("_GTK_FRAME_EXTENTS"), X.AnyPropertyType).value  # the shadow
        rows = [data[(y * w + left) * 4:(y * w + w - right) * 4] for y in range(top, h - bottom)]
        save((w - left - right, h - top - bottom, b"".join(rows)), home / "pictures" / f"{self.name}-{what}.png")

    def drop(self, window, path):
        """linux_play.py has the protocol. It wants a scene with a window."""
        from linux_play import Scene
        scene = Scene.__new__(Scene)
        scene.window, scene.titles = self.window(window), []
        # As the file manager: it holds the pointer until the button goes up over the window.
        at = root.translate_coords(scene.window, 0, 0)
        root.grab_pointer(False, X.ButtonReleaseMask, X.GrabModeAsync, X.GrabModeAsync, X.NONE, X.NONE, X.CurrentTime)
        self.point(at.x + 300, at.y + 200)
        said = scene.drop(urllib.request.pathname2url(str(path)))
        d.ungrab_pointer(X.CurrentTime)
        d.sync()
        check(f"{self.name}: the window takes the file", not said, said)

    def lines(self):
        return (self.folder / "zelda3.user.ini").read_text().splitlines()

    def changed(self, before):
        now = self.lines()
        return [new for old, new in zip(before, now) if old != new] if len(now) == len(before) else ["another count of lines"]


first = (home / "resources/first-launch.ini").read_bytes()
READY = {"zelda3_assets.dat": home / "data", "zelda3.sfc": home / "rom.sfc", "zelda3.user.ini": first.replace(b"\nFullscreen = 1", b"\nFullscreen = 0")}


def setup():
    with Launcher("setup", {"wrong.sfc": b"This is no ROM. " * 0x10000}) as app:
        app.window("Zelda3")
        check("setup: the first start asks for the ROM", app.says("Welcome") and app.says("Setup needed"))
        app.picture("Welcome", "asks")
        app.drop("Welcome", app.folder / "wrong.sfc")
        check("setup: a wrong file gets a message and changes nothing", app.says("not the US ROM") and not (app.folder / "zelda3_assets.dat").exists())
        app.picture("Welcome", "wrong")
        app.find("Choose ROM…", "button")
        app.drop("Welcome", home / "rom.sfc")
        check("setup: the right one makes the launcher ready", app.says("Ready to play", 15) and app.says("Widescreen 16:9 · Full screen · Autosave on"))
        check("setup: the game data equals the Mac's", (app.folder / "zelda3_assets.dat").read_bytes() == (home / "data").read_bytes())
        check("setup: so do the first settings", (app.folder / "zelda3.user.ini").read_bytes() == first)
        app.picture("Zelda3", "ready")
    with Launcher("setup-beside", {"zelda3.sfc": home / "rom.sfc"}) as app:
        check("setup: a ROM beside the program needs no question", app.says("Ready to play", 15))


def play():
    with Launcher("play", READY) as app:
        app.window("Zelda3")
        app.click("Play", "button")
        game = wait(lambda: next((w for w in app.windows() if title(w).startswith("The Legend of Zelda")), None), 10)
        check("play: Play starts the game", bool(game) and app.says("Playing"))
        check("play: the game draws", bool(wait(lambda: len(set(colors(pixels(game)))) > 1, 10)))
        app.picture("Zelda3", "playing")
        app.click("Stop", "button")
        check("play: Stop ends it, and it saves", app.says("Ready to play") and (app.folder / "saves/save0.sav").exists())
        # The player ends the game, and changes a setting in it. The launcher reads the file again.
        app.click("Play", "button")
        game = wait(lambda: next((w for w in app.windows() if title(w).startswith("The Legend of Zelda")), None), 10)
        wait(lambda: len(set(colors(pixels(game)))) > 1, 10)
        text = (app.folder / "zelda3.user.ini").read_text()
        (app.folder / "zelda3.user.ini").write_text(re.sub(r"(?m)^Autosave = 1", "Autosave = 0", text))
        tell(game, "_NET_CLOSE_WINDOW", X.CurrentTime, 2)
        check("play: after the game the launcher has its settings", app.says("Autosave off"))


def deck():
    with Launcher("deck", READY, SteamDeck="1") as app:
        game = wait(lambda: next(iter(app.windows()), None), 10)
        time.sleep(1)
        check("deck: a Steam Deck starts the game with no launcher", [title(w)[:19] for w in app.windows()] == ["The Legend of Zelda"])


def style():
    with Launcher("style", READY) as app:
        app.click("Settings", "button")
        app.window("Settings")
        app.picture("Settings", "page")
        app.click("Classic", "list item")
        check("style: Classic is the Mac's Classic", (app.folder / "zelda3.user.ini").read_bytes() == (home / "resources/classic.ini").read_bytes().replace(b"\nFullscreen = 1", b"\nFullscreen = 0"))
        app.click("Modern", "list item")
        check("style: Modern is the first settings again", (app.folder / "zelda3.user.ini").read_bytes() == READY["zelda3.user.ini"])
        app.page("General"), app.click("Show performance in title bar", "list item"), app.page("Style")
        check("style: a setting that no style has changes no style", not app.says("Your own mix", 1))
        app.page("General"), app.click("Autosave", "list item"), app.page("Style")
        check("style: another one makes it Custom", app.says("Your own mix"))
        app.picture("Settings", "custom")


def pages():
    with Launcher("pages", READY) as app:
        app.click("Settings", "button")
        before = app.lines()

        def expect(name, line):
            check(f"pages: {name}", app.changed(before) == ([line] if line else []), app.changed(before))

        app.page("Modern features")
        app.picture("Settings", "modern")
        app.click("Widescreen camera", "list item")
        expect("a switch", "WidescreenCamera = 0")
        app.click("Widescreen camera", "list item")
        expect("the switch back", None)
        app.page("Graphics")
        app.picture("Settings", "graphics")
        app.click("Full screen", "combo"), app.key("Down"), app.key("Return")
        expect("a choice", "Fullscreen = 1")
        app.click("Full screen", "combo"), app.key("Up"), app.key("Return")
        app.click("Window scale", "spin"), app.key("Up")
        expect("a number", "WindowScale = 4")
        app.key("Down")
        app.page("Sound")
        app.picture("Settings", "sound")
        app.click("MSU volume", "slider"), app.key("End"), app.key("Left")
        expect("a slider", "MSUVolume = 95%")
        app.key("Right")
        expect("the slider back", None)
        app.page("General")
        app.picture("Settings", "general")
        app.click("Aspect ratio", "combo"), app.key("Up"), app.key("Return")
        expect("the aspect ratio", "ExtendedAspectRatio = 4:3")
        app.page("Modern features")
        check("pages: a feature says what it needs", app.says("Requires widescreen"))
        app.picture("Settings", "needs")
        app.click("Widescreen camera", "list item")
        expect("such a feature does not change", "ExtendedAspectRatio = 4:3")
        app.page("General"), app.click("Reset this page", "button")
        app.page("General")
        check("pages: the page has its defaults again", "ExtendedAspectRatio = 4:3" in app.lines() and "Autosave = 0" in app.lines(), app.changed(before))
        app.page("Features")
        app.picture("Settings", "features")


def keys():
    with Launcher("keys", READY) as app:
        app.click("Settings", "button")
        before = app.lines()
        app.page("Keyboard")
        app.picture("Settings", "page")

        def press(row, key, line):
            app.click(row, "button"), app.key(key)
            check(f"keys: {key} for {row}", line in app.lines(), app.changed(before))

        press("Up", "J", "Controls = j, Down, Left, Right, Right Shift, Return, x, z, s, a, c, v")
        press("Up", "KP1", "Controls = Keypad 1, Down, Left, Right, Right Shift, Return, x, z, s, a, c, v")
        press("Up", "RightAlt", "Controls = Right Alt, Down, Left, Right, Right Shift, Return, x, z, s, a, c, v")
        press("Up", "Up", "Controls = Up, Down, Left, Right, Right Shift, Return, x, z, s, a, c, v")
        press("Refill health", "Ctrl+Shift+F5", "CheatLife = Shift+Ctrl+F5")
        app.click("Up", "button")
        check("keys: the button waits", bool(app.says("Press a key…")))
        app.picture("Settings", "waits")
        app.key("Escape")
        press("Up", "Comma", "Controls = Up, Down, Left, Right, Right Shift, Return, x, z, s, a, c, v")
        check("keys: a key that the file cannot hold gets a message", app.says("cannot take this key"))


def pad():
    pad = Pad("xbox")
    time.sleep(1)
    try:
        with Launcher("pad", READY) as app:
            app.click("Settings", "button")
            app.page("Controller buttons")
            time.sleep(1)
            app.picture("Settings", "page")
            app.click("Press the button for Up", "button")
            check("pad: the row waits for the controller", app.says("Press a button…"))
            pad.hold(e.EV_KEY, e.BTN_START, 1, 0.2)
            check("pad: a button of the controller goes to the row", bool(wait(lambda: any(line.startswith("Controls = Start, DpadDown, DpadLeft, DpadRight, Back, DpadUp,") for line in app.lines()))), app.lines()[-4:])
            app.click("Press the button for L", "button")
            pad.hold(e.EV_ABS, e.ABS_Z, 255, 0.2)
            check("pad: a trigger too", bool(wait(lambda: any("X, L2, Rb" in line for line in app.lines()))), app.lines()[-4:])
    finally:
        pad.device.close()


def files():
    sprite = struct.pack("<4sBIIHIHH6x", b"ZSPR", 1, 0, 29, 0x7000, 29 + 0x7000, 124, 1) + bytes(0x7000 + 124)
    with Launcher("files", READY | {"in/Nobody.zspr": sprite, "in/no.txt": b"no", "my sync/saves/save0.sav": b"theirs", "saves/save0.sav": b"mine"}) as app:
        app.window("Zelda3")
        before = app.lines()
        app.drop("Zelda3", app.folder / "in/Nobody.zspr")
        check("files: a dropped sprite is Link's look", bool(wait(lambda: app.changed(before) == ["LinkGraphics = sprites/Nobody.zspr"])) and app.says("The sprite is Link's look now."))
        app.drop("Zelda3", app.folder / "in/no.txt")
        check("files: another file gets a message", app.says("This is no sprite"))
        app.click("Settings", "button")
        app.click("Link’s look", "combo"), app.key("Up"), app.key("Return")
        check("files: the list gives Link his own look", not any(line.startswith("LinkGraphics") for line in app.lines()), app.changed(before))
        app.drop("Settings", app.folder / "my sync")
        check("files: a folder with saves asks which to keep", app.says("Which saves do you want to keep?"))
        app.click("The folder's saves", "button")
        check("files: the folder's saves came", bool(wait(lambda: (app.folder / "saves/save0.sav").read_bytes() == b"theirs")) and (app.folder / "saves/replaced/save0.sav").exists())
        check("files: the page names the folder", app.says("my sync"))
        app.picture("Settings", "sync")
        app.click("End the sync", "button")
        check("files: the sync ends, and the files stay", bool(wait(lambda: not (app.folder / "sync-folder.txt").exists())) and (app.folder / "my sync/saves/save0.sav").exists())


def music():
    server = subprocess.Popen([home / "server", "serve", "pack.zip", "48180"], cwd=home, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        with Launcher("music", READY) as app:
            app.click("Settings", "button")
            app.click("Orchestral music", "list item")
            check("music: the download says how far it is", app.says("Downloading the tracks"))
            app.picture("Settings", "part")
            check("music: the tracks come, and the switch is on", bool(wait(lambda: len(list((app.folder / "msu").glob("*.pcm"))) == 5 and "EnableMSU = true" in app.lines(), 40)))
            app.click("Orchestral music", "list item")
            check("music: the switch turns it off, and the tracks stay", bool(wait(lambda: "EnableMSU = false" in app.lines(), 5)) and len(list((app.folder / "msu").glob("*.pcm"))) == 5)
    finally:
        server.kill()


(home / "pictures").mkdir(exist_ok=True)
PARTS = [setup, play, deck, style, pages, keys, pad, files, music]
for part in PARTS:
    if part.__name__ in sys.argv[2:] or not sys.argv[2:]:
        part()
shutil.rmtree(home / "run", ignore_errors=True)
print("All checks passed." if not failed else f"FAILED: {failed}")
sys.exit(bool(failed))
