#!/usr/bin/env python3
"""Plays the part of RecompLauncher on an unpacked download that has recomplauncher.json: the setup
step with no window, the settings, and Play. The rules are in docs/recomplauncher.md.

usage: recomplauncher.py <folder of the download> <the US ROM> <its zelda3_assets.dat> <folder with first-launch.ini and the styles>"""
import json, os, plistlib, re, shutil, signal, subprocess, sys, time
from pathlib import Path

install, rom, assets, styles = (Path(a).resolve() for a in sys.argv[1:])
data = install / "recompdata"
failed = 0


def check(ok, name):
    global failed
    print(("ok    " if ok else "FAILED") + "  " + name, flush=True)
    failed += not ok


def fill(text, **inputs):
    text = text.replace("{install}", str(install)).replace("{data}", str(data))
    for key, value in inputs.items():
        text = text.replace("{input:%s}" % key, str(value))
    return text


def command(step, **inputs):
    """The first program of the list that is in the download, for this system."""
    program = next(install / p for p in step["program"] if not p.endswith(".exe") and (install / p).exists())
    if program.suffix == ".app":
        name = plistlib.loads((program / "Contents/Info.plist").read_bytes())["CFBundleExecutable"]
        program = program / "Contents/MacOS" / name
    # An older Mac app would open the real launcher, with the player's real files.
    assert b"RECOMPLAUNCHER_DATA" in program.read_bytes(), f"{program} knows no data folder"
    # With no copy at hand, each argument that names it is left out.
    args = [fill(a, **inputs) for a in step.get("args", []) if inputs or "{input:" not in a]
    env = {k: v for k, v in os.environ.items() if not k.startswith("RECOMPLAUNCHER")}
    env |= {"RECOMPLAUNCHER": "1", "RECOMPLAUNCHER_DATA": str(data), "SDL_AUDIODRIVER": "dummy", "SDL_VIDEODRIVER": "dummy",
            "ZELDA3_MUSIC_PAGE": "http://127.0.0.1:1/page"}
    return {"args": [str(program), *args], "cwd": program.parent, "env": env}


def prepare(**inputs):
    data.mkdir(exist_ok=True)
    done = subprocess.run(**command(file["prepare"], **inputs), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60)
    return done.returncode, done.stdout.decode().splitlines()


def value(text, key):
    section, name = key.split("/")
    part = re.search(r"(?ms)^\[%s\]\s*$(.*?)(?=^\[|\Z)" % section, text)
    line = part and re.search(r"(?m)^%s[ \t]*=[ \t]*([^\r\n#]*)" % name, part[1])
    return line and line[1].strip()


def write(text, values):
    """As they do it: only the value of the line changes."""
    for key, new in values.items():
        section, name = key.split("/")
        text, count = re.subn(r"(?ms)(^\[%s\]\s*$(?:(?!^\[).)*?^%s[ \t]*=[ \t]*)[^\r\n#]*?(?=[ \t]*(?:#|\r?$))" % (section, name), lambda m: m[1] + new, text, count=1)
        assert count, key
    return text


def chosen(setting, text):
    now = lambda key: value(text, key) or setting["defaults"].get(key)
    return next((c["label"] for c in setting["choices"] if all(now(k) == v for k, v in c["set"].items())), None)


def others():
    return sorted(str(p) for p in install.rglob("*") if data not in (p, *p.parents))


file = json.loads((install / "recomplauncher.json").read_text())
before = others()

code, lines = prepare(game=install / "recomplauncher.json")
check(code != 0 and lines[-1].startswith("wrong-input game This is not the US ROM") and not (data / "zelda3_assets.dat").exists(), "a wrong ROM is named as the wrong input")
code, lines = prepare(game=rom)
check(code == 0 and re.match(r"progress 0\.\d+ \S", lines[0]) and lines[-1].startswith("progress 1 "), "the setup step works and says how far it is")
check(all(Path(fill(p)).exists() for p in file["prepare"]["done"]) and (data / "zelda3_assets.dat").read_bytes() == assets.read_bytes(), "the game data equals the right one")
ini = data / "zelda3.user.ini"
check(ini.read_bytes() == (styles / "first-launch.ini").read_bytes(), "the first settings are the launcher's own")

first = ini.read_bytes().decode()
wrong = [s["id"] for s in file["settings"] if chosen(s, first) is None]
check(not wrong, f"each of the {len(file['settings'])} settings shows its value {wrong or ''}")
style = file["settings"][0]
check([c["label"] for c in style["choices"]] == ["Modern", "Classic widescreen", "Classic"] and chosen(style, first) == "Modern", "the style is Modern")
for name, choice in zip(("classic-widescreen", "classic"), style["choices"][1:]):
    text = write(first, choice["set"])
    check(text.encode() == (styles / f"{name}.ini").read_bytes() and chosen(style, text) == choice["label"], f"the style {choice['label']} equals the launcher's")

# The player's change stays when the step runs again, as after an update, with the copy gone.
ini.write_bytes(write(first, {"Graphics/OutputMethod": "SDL-Software", "Sound/EnableAudio": "0"}).encode())
mine = ini.read_bytes()
(data / "zelda3_assets.dat").unlink()
code, lines = prepare()
check(code == 0 and (data / "zelda3_assets.dat").exists() and ini.read_bytes() == mine, "the step runs again with no copy, and keeps the settings")

game = subprocess.Popen(**command(file["start"], game=rom), stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
time.sleep(3)
running = game.poll() is None
game.send_signal(signal.SIGTERM)  # SDL makes it a click on the close button
try:
    out = game.communicate(timeout=10)[0].decode()
except subprocess.TimeoutExpired:
    game.kill()
    out = "it did not end"
check(running and game.returncode == 0 and (data / "saves/save0.sav").exists(), "Play starts the game, and it saves in the data folder" + ("" if running and game.returncode == 0 else f": {out}"))
check(others() == before, "nothing is written beside the data folder")
check(all(Path(fill(p)).exists() for p in file["saves"]), "the saves are where the file says")
print("All checks passed." if not failed else f"{failed} failed")
sys.exit(failed > 0)
