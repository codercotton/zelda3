#!/usr/bin/env python3
"""The headless runner, which also notes each play: tools/tests/windows.sh plays the same ones on
Windows, where all that a play writes must be equal, byte for byte.

The game folder is <base>/game. Each play gets a folder <base>/plays/<name> with its arguments
(args), its settings (ini) and the SHA-1 of its output and of each file that it wrote (sha1)."""
import hashlib, os, re, shutil, subprocess, sys, tempfile
from pathlib import Path


def edge(out):
    """The frame in which Link leaves the world, which only the cheat for walls lets him do. The game
    has no place there: it reads what stands after its tables, and each compiler has its own. The
    checks end a walk there too."""
    for line in re.finditer(rb"(?m)^frame (\d+): module \S+ area \w+ link (\d+),(\d+) ", out):
        if min(int(line[2]), int(line[3])) < 16 or max(int(line[2]), int(line[3])) > 4096 - 48:
            return int(line[1])


def cut(script, frames):
    steps = []
    for step in script.split(","):
        count, buttons = step.split(":")
        steps.append(f"{min(int(count), frames)}:{buttons}")
        frames -= int(count)
        if frames <= 0:
            break
    return ",".join(steps)


runner = Path(__file__).resolve().parents[1] / "headless_zelda3"
args = sys.argv[1:]
base = Path(args[args.index("--dir") + 1]).resolve().parent
play = Path(tempfile.mkdtemp(dir=base / "plays"))
back = None
for i, arg in enumerate(args):
    if i and args[i - 1] == "--dir":
        args[i] = "../../game"
    elif i and args[i - 1] == "--config":
        shutil.copy(base / "game" / arg, play / "ini")
        args[i] = f"../plays/{play.name}/ini"
    elif found := re.fullmatch(r"(\w*:)?(/.*)/([^/]+)", arg):  # a file that the runner writes
        back = found[2]
        args[i] = f"{found[1] or ''}../plays/{play.name}/{found[3]}"
run = subprocess.run([runner, *args], cwd=play, stdout=subprocess.PIPE)
noted = run.stdout
if end := edge(noted):  # Windows plays up to there, so the Mac does that once more for the hashes.
    for file in play.glob("*"):
        if file.name != "ini":
            shutil.move(file, f"{back}/{file.name}")
    args[args.index("--script") + 1] = cut(args[args.index("--script") + 1], end)
    noted = subprocess.run([runner, *args], cwd=play, stdout=subprocess.PIPE).stdout
hashes = [("out", hashlib.sha1(noted).hexdigest())]
for file in sorted(play.iterdir()):
    if file.name != "ini":
        with open(file, "rb") as f:
            hashes.append((file.name, hashlib.file_digest(f, "sha1").hexdigest()))
        file.unlink() if end else shutil.move(file, f"{back}/{file.name}")
(play / "args").write_text(" ".join(args))
(play / "sha1").write_text("".join(f"{play.name} {name} {digest}\n" for name, digest in hashes))
sys.stdout.buffer.write(run.stdout.replace(f"../plays/{play.name}".encode(), (back or "").encode()))
sys.exit(run.returncode)
