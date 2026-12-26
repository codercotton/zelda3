#!/usr/bin/env python3
"""Plays the scenes of linux_scenes.py on a Linux desktop: the real program, real keys, and pictures
of the game's window. Each folder here has the game's files and its steps. It needs X11, xdotool's
XTEST and a sound server; the steps are those of windows_play.ps1.

usage: linux_play.py <folder of the scenes>"""
import os, re, struct, subprocess, sys, threading, time, urllib.request, zlib
from pathlib import Path

from evdev import AbsInfo, UInput, ecodes as e
from Xlib import X, display, error, protocol
from Xlib.ext import damage, xtest

d = display.Display()
root = d.screen().root
atom = d.intern_atom
SINK = "zelda3_checks"  # nobody hears the checks


def clients():
    found = root.get_full_property(atom("_NET_CLIENT_LIST"), X.AnyPropertyType)
    return [d.create_resource_object("window", w) for w in (found.value if found else [])]


def tell(window, kind, *data, to=None):
    """A message as a pager sends it."""
    event = protocol.event.ClientMessage(window=window, client_type=atom(kind), data=(32, [*data, 0, 0, 0, 0, 0][:5]))
    if to:
        to.send_event(event)
    else:
        root.send_event(event, event_mask=X.SubstructureRedirectMask | X.SubstructureNotifyMask)
    d.flush()


def wait(what, seconds=5):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if value := what():
            return value
        time.sleep(0.05)


def title(window):
    found = window.get_full_property(atom("_NET_WM_NAME"), X.AnyPropertyType)
    return found.value.decode() if found else ""


def pixels(window):
    size = window.get_geometry()
    return size.width, size.height, window.get_image(0, 0, size.width, size.height, X.ZPixmap, 0xFFFFFFFF).data


def save(picture, path):
    w, h, data = picture
    rows = bytearray(data)
    rows[0::4], rows[2::4] = data[2::4], data[0::4]  # BGRX to RGBX
    rows[3::4] = b"\xff" * (w * h)
    lines = b"".join(b"\0" + rows[y * w * 4:(y + 1) * w * 4] for y in range(h))
    chunk = lambda kind, body: struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
    Path(path).write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2I5B", w, h, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(lines, 1)) + chunk(b"IEND", b""))


def colors(picture):
    w, h, data = picture
    return [data[(y * w + x) * 4:(y * w + x) * 4 + 3] for y in range(0, h, 16) for x in range(0, w, 16)]


def resolution(size):
    subprocess.run(["xrandr", "--output", "Virtual-1", "--mode", size], check=True)
    wait(lambda: f"{root.get_geometry().width}x{root.get_geometry().height}" == size)
    time.sleep(1)  # the desktop's panel moves


class Pad:
    """A controller that the kernel plays, with a motor that counts its pulses."""
    KINDS = {"xbox": ("Microsoft X-Box 360 pad", 0x045E, 0x028E, 0x0110), "switch": ("Nintendo Switch Pro Controller", 0x057E, 0x2009, 0x8111),
             # What a program gets from Steam for a Steam Deck's own controls.
             "steam": ("Microsoft X-Box 360 pad 0", 0x28DE, 0x11FF, 0x0001)}

    def __init__(self, kind):
        name, vendor, product, version = self.KINDS[kind]
        stick, hat, trigger = AbsInfo(0, -32767, 32767, 16, 128, 0), AbsInfo(0, -1, 1, 0, 0, 0), AbsInfo(0, 0, 255, 0, 0, 0)
        axes = [(code, stick) for code in (e.ABS_X, e.ABS_Y, e.ABS_RX, e.ABS_RY)] + [(e.ABS_HAT0X, hat), (e.ABS_HAT0Y, hat)]
        buttons = [e.BTN_SOUTH, e.BTN_EAST, e.BTN_NORTH, e.BTN_WEST, e.BTN_TL, e.BTN_TR, e.BTN_SELECT, e.BTN_START, e.BTN_MODE, e.BTN_THUMBL, e.BTN_THUMBR]
        if kind != "switch":
            axes += [(e.ABS_Z, trigger), (e.ABS_RZ, trigger)]
        else:
            buttons += [e.BTN_Z, e.BTN_TL2, e.BTN_TR2]
        self.device = UInput({e.EV_KEY: buttons, e.EV_ABS: axes, e.EV_FF: [e.FF_RUMBLE]}, name=name, vendor=vendor, product=product, version=version, bustype=e.BUS_USB)
        self.pulses = 0
        threading.Thread(target=self.feel, daemon=True).start()

    def feel(self):
        try:
            for event in self.device.read_loop():
                if event.type == e.EV_UINPUT and event.code == e.UI_FF_UPLOAD:
                    upload = self.device.begin_upload(event.value)
                    upload.retval = 0
                    self.device.end_upload(upload)
                elif event.type == e.EV_UINPUT and event.code == e.UI_FF_ERASE:
                    erase = self.device.begin_erase(event.value)
                    erase.retval = 0
                    self.device.end_erase(erase)
                elif event.type == e.EV_FF and event.value:
                    self.pulses += 1
        except OSError:  # disconnected
            pass

    def hold(self, kind, code, value, seconds):
        for now in value, 0:
            self.device.write(kind, code, now)
            self.device.syn()
            time.sleep(seconds if now else 0.1)


class Scene:
    def __init__(self, folder):
        self.folder, self.server, self.pad, self.env, self.before = folder, None, None, {}, {w.id for w in clients()}

    def own(self):
        return [w for w in clients() if w.id not in self.before]

    def draws(self):
        """Black, or one color, is no picture. The setup's window can close meanwhile."""
        try:
            self.window = self.own()[0]
            return len(set(colors(pixels(self.window)))) > 1 and (self.message() or self.front())
        except (IndexError, error.XError):
            return False

    def drawn(self):
        """Until the program draws, its window shows the desktop that was there before. SDL replaces
        its first window, and the desktop draws twice in each new one: the fifth is the program's."""
        d.damage_query_version()
        watches, draws = {}, {}
        def fifth():
            for window in self.own():
                if window.id not in watches:
                    watches[window.id] = window.damage_create(damage.DamageReportNonEmpty)
            d.sync()
            for _ in range(d.pending_events()):
                event = d.next_event()
                if event.type == d.extension_event.DamageNotify:
                    draws[event.damage] = draws.get(event.damage, 0) + 1
                    d.damage_subtract(event.damage)
            self.window = next((w for w in self.own() if draws.get(watches.get(w.id), 0) >= 5), None)
            return self.window
        return wait(fifth, 10) and self.front()

    def front(self):
        def is_front():
            now = root.get_full_property(atom("_NET_ACTIVE_WINDOW"), X.AnyPropertyType)
            if now and now.value[0] == self.window.id:
                return True
            tell(self.window, "_NET_ACTIVE_WINDOW", 2, X.CurrentTime)
        return wait(is_front, 3)

    def start(self):
        env = {"XAUTHORITY": os.path.expanduser("~/.Xauthority"), **os.environ, "ZELDA3_MUSIC_PAGE": "http://127.0.0.1:48180/page", "PULSE_SINK": SINK, **self.env}  # no scene asks the real page
        if not self.loud:
            env["SDL_AUDIODRIVER"] = "dummy"
        self.program = subprocess.Popen([self.folder / "zelda3"], cwd="/", env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if not wait(self.own):
            return "no window"
        if not wait(self.draws, 10):
            return "no picture in front"

    def stop(self):
        if self.program.poll() is None:
            for window in self.own():
                tell(window, "_NET_CLOSE_WINDOW", X.CurrentTime, 2)
            try:
                self.program.wait(5)
            except subprocess.TimeoutExpired:
                self.program.kill()
                self.program.wait()
        wait(lambda: not self.own())

    def key(self, code, down):
        xtest.fake_input(d, X.KeyPress if down else X.KeyRelease, code + 8)
        d.flush()

    def see_title(self):
        """What the title says while the program works on a file."""
        try:
            if (now := title(self.window).replace(" ", "")) not in self.titles:
                self.titles.append(now)
        except error.XError:  # the window closed
            pass

    def message(self):
        return next((w for w in self.own() if w.id != self.window.id), None)

    def drop(self, path):
        """The file comes to the window as from a file manager (the XDND protocol)."""
        source = root.create_window(0, 0, 1, 1, 0, X.CopyFromParent)
        uri = ("file://" + path + "\r\n").encode()
        source.set_selection_owner(atom("XdndSelection"), X.CurrentTime)
        tell(self.window, "XdndEnter", source.id, 5 << 24, atom("text/uri-list"), to=self.window)
        tell(self.window, "XdndPosition", source.id, 0, 0x00400040, X.CurrentTime, atom("XdndActionCopy"), to=self.window)
        dropped = False
        for _ in range(400):
            self.see_title()
            while d.pending_events():
                event = d.next_event()
                if event.type == X.ClientMessage and event.client_type == atom("XdndStatus") and not dropped:
                    if not event.data[1][1] & 1:
                        return "the window takes no file"
                    tell(self.window, "XdndDrop", source.id, 0, X.CurrentTime, to=self.window)
                    dropped = True
                elif event.type == X.SelectionRequest:
                    event.requestor.change_property(event.property, event.target, 8, uri)
                    event.requestor.send_event(protocol.event.SelectionNotify(time=event.time, requestor=event.requestor, selection=event.selection, target=event.target, property=event.property))
                elif event.type == X.ClientMessage and event.client_type == atom("XdndFinished"):
                    source.destroy()
                    return
            time.sleep(0.005)
        return "the window did not take the file"

    def play(self):
        steps = [line.split(" ") for line in (self.folder / "steps").read_text().splitlines()]
        self.loud = any(step[0] == "sound" for step in steps)
        answers, screen = 0, None
        try:
            while steps[0][0].split("@")[0] in ("pad", "env", "screen"):  # before the program starts
                word, _, rest = steps.pop(0)[0].partition("@")
                if word == "pad":
                    self.pad = Pad(rest)
                    time.sleep(1)
                elif word == "env":  # {} is the scene's folder
                    name, _, value = rest.replace("{}", str(self.folder)).partition("=")
                    self.env[name] = value
                    if name == "HOME":  # Rosetta keeps its translations there, and stops at the first start without them
                        (Path(value) / ".cache").symlink_to(Path.home() / ".cache")
                else:
                    screen = subprocess.run(["xrandr"], capture_output=True, text=True).stdout.split("current ")[1].split(",")[0].replace(" ", "")
                    resolution(rest)
                    self.before = {w.id for w in clients()}  # the desktop made its own window again
            size = root.get_geometry()
            notes = f"{size.width}x{size.height}"
            if problem := self.start():
                return problem
            for what, ms, picture in steps:
                seconds = int(ms) / 1000
                where = self.folder.parent / picture
                word, _, rest = what.partition("@")
                if word == "click":  # in thousandths of the picture
                    x, y = map(int, rest.split("/"))
                    box = self.window.get_geometry()
                    self.window.warp_pointer(box.width * x // 1000, box.height * y // 1000)
                    d.sync()
                    time.sleep(0.1)
                    xtest.fake_input(d, X.ButtonPress, 1); d.sync(); time.sleep(seconds)
                    xtest.fake_input(d, X.ButtonRelease, 1); d.sync(); time.sleep(0.2)
                elif word == "drop":
                    self.titles = []
                    if problem := self.drop(urllib.request.pathname2url(str(self.folder)) + "/" + urllib.request.quote(urllib.request.unquote(rest))):
                        return problem
                    end = time.monotonic() + seconds
                    while time.monotonic() < end:
                        self.see_title()
                        time.sleep(0.005)
                    if not wait(self.draws, 10):  # after the setup the game has a window of its own
                        return "no picture after the drop"
                    notes += " titles=" + "|".join(self.titles)
                elif word == "serve":
                    self.server = subprocess.Popen([self.folder / "server", "serve", "pack.zip", "48180"], cwd=self.folder, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                elif word == "lock":
                    self.folder.chmod(0o555)  # in an open folder the program replaces a locked file
                elif word == "size":  # as a player drags the corner, so with the frame
                    frame = self.window.get_full_property(atom("_NET_FRAME_EXTENTS"), X.AnyPropertyType).value
                    w, h = map(int, rest.split("/"))
                    self.window.configure(width=w - frame[0] - frame[1], height=h - frame[2] - frame[3])
                    d.sync()
                    time.sleep(seconds)
                elif word == "again":  # a cold start: the game's own save is left
                    self.stop()
                    (self.folder / "saves/save0.sav").unlink()
                    if problem := self.start():
                        return problem
                    time.sleep(seconds)
                elif word == "color":
                    found = colors(pixels(self.window))
                    notes += f" red={sum(c[2] for c in found)} others={sum(c[0] + c[1] for c in found)}"
                elif word == "message":
                    message = wait(self.message, 3)
                    if not message:
                        return "no message"
                    time.sleep(0.7)  # until it is painted
                    if picture:
                        save(pixels(message), f"{where}.png")
                    tell(message, "_NET_CLOSE_WINDOW", X.CurrentTime, 2)
                    time.sleep(seconds)
                    if self.own():
                        self.front()
                elif word == "sound":
                    record = subprocess.run(["timeout", str(seconds), "parec", "-d", SINK + ".monitor", "--raw", "--format=float32le", "--rate=48000", "--channels=1", "--latency-msec=20"], capture_output=True).stdout
                    values = struct.unpack(f"<{len(record) // 4}f", record[:len(record) // 4 * 4])[4800:]
                    # In 100 ms, because an Opus track starts softly each time that it begins again.
                    peaks = [max(map(abs, values[i:i + 4800])) for i in range(0, len(values) - 4800, 4800)]
                    notes += f" least={min(peaks)} most={max(peaks)}" if peaks else " least=0 most=0"
                elif word == "pad":  # the one from before is disconnected
                    if self.pad:
                        self.pad.device.close()
                    self.pad = Pad(rest) if rest else None
                    time.sleep(seconds)
                elif word in ("button", "axis"):
                    code, _, value = rest.partition("/")
                    self.pad.hold(e.EV_KEY if word == "button" else e.EV_ABS, e.ecodes[code], int(value or 1), seconds)
                    if picture:
                        time.sleep(0.3)
                        save(pixels(self.window), f"{where}.png")
                elif word == "drawn":
                    if not self.drawn():
                        return "the program draws nothing"
                    time.sleep(seconds)
                    save(pixels(self.window), f"{where}.png")
                elif word == "icon":  # what the desktop shows for the window
                    found = self.window.get_full_property(atom("_NET_WM_ICON"), X.AnyPropertyType)
                    if not found:
                        return "the window has no icon"
                    w, h = found.value[:2]
                    save((w, h, struct.pack(f"<{w * h}I", *found.value[2:2 + w * h])), f"{where}.png")
                    notes += f" icon={w}x{h}"
                elif word == "ends":
                    try:
                        notes += f" ends={self.program.wait(5)}"
                    except subprocess.TimeoutExpired:
                        return "the program goes on"
                elif word == "motor":
                    notes += f" motor{answers}={self.pad.pulses}"
                elif word == "get":
                    answers += 1
                    notes += f" answer{answers if answers > 1 else ''}=" + urllib.request.urlopen("http://127.0.0.1:" + rest).read().decode().replace("\n", "").replace(" ", "")
                else:
                    if problem := self.press(what, int(ms), where if picture else None):
                        return problem
            return notes + " played"
        finally:
            self.stop()
            self.folder.chmod(0o755)
            if self.pad:
                self.pad.device.close()
            if self.server:
                self.server.kill()
                self.server.wait()
            if screen:
                resolution(screen)

    def press(self, what, ms, where):
        keys = [int(k) for k in re.split("[+,]", what) if k]
        def there():  # the game starts again after a changed setting, in a window of its own
            own = self.own()
            if own and self.window.id not in {w.id for w in own}:
                self.window = own[0]
            return own and self.front()
        if not wait(there, 3):
            return "another window came to the front"
        # What happens when: each key down and up, and the pictures, which go on over the next keys.
        shots, events, now = [], [], 0
        for group in [[k] for k in keys] if "," in what else [keys]:
            events += [(now, True, group), (now + ms, False, group)]
            now += ms + 60
        if where:
            first = ms * .4 if keys else ms
            events += [(first + 40 * i, None, None) for i in range(8 if keys and ms < 300 else 1)]
        start = time.monotonic()
        for at, down, group in sorted(events, key=lambda event: event[0]):
            time.sleep(max(0, start + at / 1000 - time.monotonic()))
            if down is None:
                wait(there, 1)
                shots.append(pixels(self.window))
            for k in group or []:
                self.key(k, down)
        time.sleep(0.06)
        for i, shot in enumerate(shots):
            save(shot, f"{where}{i or ''}.png")
        time.sleep(0.2)


if __name__ == "__main__":
    sink = subprocess.run(["pactl", "load-module", "module-null-sink", f"sink_name={SINK}"], capture_output=True, text=True).stdout.strip()
    try:
        for folder in sorted(p for p in Path(sys.argv[1]).resolve().iterdir() if p.is_dir()):
            try:
                answer = Scene(folder).play()
            except Exception as problem:
                answer = f"{type(problem).__name__}: {problem}"
            print(folder.name, answer.replace("\n", " "), flush=True)
    finally:
        subprocess.run(["pactl", "unload-module", sink])
