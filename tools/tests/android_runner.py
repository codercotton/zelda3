#!/usr/bin/env python3
"""The headless runner on Android: takes the arguments of tools/headless_zelda3, runs the runner
on the device over adb, and brings its files back. tools/tests/android_game.sh sets it up."""
import fcntl, os, re, subprocess, sys, tempfile, time
from pathlib import Path

HOME = "/data/local/tmp/zelda3"
adb = ["adb", "-s", os.environ["ANDROID_SERIAL"]]
work = f"{HOME}/run{os.getpid()}"
args, back = sys.argv[1:], None
folder = args[args.index("--dir") + 1]
for i, arg in enumerate(args):
    if i and args[i - 1] == "--dir":
        args[i] = HOME + "/game"
    elif i and args[i - 1] == "--config":
        config, args[i] = os.path.join(folder, arg), work + "/ini"
    elif found := re.fullmatch(r"(\w*:)?(/.*)/([^/]+)", arg):  # a file that the runner writes
        back = found[2]
        args[i] = f"{found[1] or ''}{work}/{found[3]}"
# At most 7 plays at a time: with more, an emulator with 8 cores loses its connection.
while True:
    slots = (open(f"{tempfile.gettempdir()}/zelda3-android-{i}", "w") for i in range(7))
    for slot in slots:
        try:
            fcntl.flock(slot, fcntl.LOCK_EX | fcntl.LOCK_NB)
            break
        except BlockingIOError:
            slot.close()
    else:
        time.sleep(0.05)
        continue
    break
line = " ".join("'%s'" % a for a in args)
script = f"mkdir {work} && cat > {work}/ini && cd {HOME} && LD_LIBRARY_PATH=. nice -n 10 ./headless_zelda3 {line}; code=$?; rm {work}/ini; exit $code"
with open(config, "rb") as ini:
    run = subprocess.Popen(adb + ["shell", "-T", script], stdin=ini, stdout=subprocess.PIPE)
for text in run.stdout:
    sys.stdout.buffer.write(text.replace(work.encode(), (back or work).encode()))
    sys.stdout.buffer.flush()
code = run.wait()
if back:
    subprocess.run(adb + ["pull", "-q", work + "/.", back], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run(adb + ["shell", "rm -rf " + work])
sys.exit(code)
