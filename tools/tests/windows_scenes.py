#!/usr/bin/env python3
"""Plays the Windows package in a Parallels machine: the scenes of pc_scenes.py. Windows gets real
keys and a real mouse, and takes the pictures. windows.sh scenes starts it.

usage: windows_scenes.py <folder for the pictures> <folder in Windows> [S1 M2...]"""
import base64, io, os, re, subprocess, sys, tarfile, zipfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from pc_scenes import PROGRAM, SCENES, files, game_ram, repo

version = re.search(r'versionName = "(.*)"', (repo / "android/app/build.gradle.kts").read_text())[1]
package = {name: data for name, data in ((info.filename.removeprefix("Zelda3/"), zipped.read(info)) for zipped in [zipfile.ZipFile(repo / "build/windows/zelda3-windows-x64.zip")] for info in zipped.infolist() if not info.is_dir())}
server = "server.exe", (repo / "build/windows/tests/pc_music.exe").read_bytes()
pictures, home, parts = Path(sys.argv[1]), sys.argv[2] + "\\scenes", sys.argv[3:]
names = [name for name in [*PROGRAM, *SCENES] if not parts or name.split("-")[0] in parts]


def windows(*command, input=b""):
    """windows.sh says why a command is sent again."""
    for _ in range(9):
        run = subprocess.run(["prlctl", "exec", os.environ.get("ZELDA3_VM", "Windows 11"), "--current-user", *command], input=input, capture_output=True)
        if run.returncode != 255 or not (run.stdout + run.stderr).startswith(b"Prl"):
            break
    return run.stdout


def powershell(script):
    return windows("powershell", "-NoProfile", "-Command", "-", input=script.encode() + b"\n\n").decode(errors="replace")


with ThreadPoolExecutor(8) as pool:
    folders = list(pool.map(lambda name: files(name, {file: data for file, data in package.items() if not file.startswith("launcher/")}, server), names))
pack = io.BytesIO()
with tarfile.open(fileobj=pack, mode="w:gz", compresslevel=1) as tar:
    for name, content in zip(names, folders):
        for file, data in content.items():
            entry = tarfile.TarInfo(f"{name}/{file}")
            entry.size = len(data)
            tar.addfile(entry, io.BytesIO(data))
windows("cmd", "/c", f"(if exist {home} rmdir /s /q {home}) & mkdir {home} && tar -xzf - -C {home}", input=pack.getvalue())
answers = powershell(f"$home_folder = '{home}'\n" + (repo / "tools/tests/windows_play.ps1").read_text())
back = powershell(f"""cd '{home}'
$files = Get-ChildItem -Recurse -File -Include *.sav, zelda3.user.ini, *.png
Get-ChildItem -Recurse -File | ForEach-Object {{ 'time ' + $_.FullName.Substring({len(home) + 1}).Replace('\\', '/') + ' ' + $_.LastWriteTimeUtc.Ticks }}
Get-ChildItem -Recurse -File -Include zelda3_assets.dat | ForEach-Object {{ 'data ' + $_.Directory.Name + ' ' + (Get-FileHash $_).Hash.ToLower() }}
'version ' + (Get-ChildItem -Recurse -File -Include zelda3.exe | Select-Object -First 1).VersionInfo.FileVersion
tar -czf ..\\scenes.tgz ($files | ForEach-Object {{ $_.FullName.Substring({len(home) + 1}) }})
'pack ' + [Convert]::ToBase64String([IO.File]::ReadAllBytes("$pwd\\..\\scenes.tgz"))""")
windows("cmd", "/c", f"rmdir /s /q {home} & del {home}.tgz")

pictures.mkdir(parents=True, exist_ok=True)
left = {name: {} for name in names}
shots = {name: {} for name in names}
found = {}
for line in back.splitlines():
    kind, _, rest = line.partition(" ")
    if kind == "time" and "/" in rest:
        path, ticks = rest.rsplit(" ", 1)
        name, _, file = path.partition("/")
        left[name][file + " time"] = int(ticks) / 1e7
    elif kind == "data":
        name, digest = rest.split()
        left[name]["zelda3_assets.dat"] = digest.encode()
    elif kind in ("pack", "version"):
        found[kind] = rest
with tarfile.open(fileobj=io.BytesIO(base64.b64decode(found["pack"]))) as tar:
    for entry in tar:
        data = tar.extractfile(entry).read()
        name, _, file = entry.name.replace("\\", "/").partition("/")
        if file:
            left[name][file] = data
        else:
            (pictures / name).write_bytes(data)
            scene = next(s for s in sorted(names, key=len, reverse=True) if name.startswith(s + "-"))
            shots[scene][name[len(scene) + 1:-4]] = data

failed = 0


def check(name, ok, detail=""):
    global failed
    failed += not ok
    print(f"ok      {name}" if ok else f"FAILED  {name}: {detail}")


check("the package has the program, its settings and the licenses, and nothing else", {name for name in package if not re.fullmatch(r"launcher/[^:]+\.(dll|exe|html|ico|json|mui|png|pri|svg|txt|winmd)", name)} == {"Zelda3 Launcher.exe", "zelda3.exe", "zelda3.ini", "recomplauncher.json", "LICENSE.txt"}, [*package])
check(f"the program is version {version}", found["version"].strip().startswith(version), found["version"])
for name in names:
    answer = re.search(rf"(?m)^{re.escape(name)} (.*?)\r?$", answers)
    answer = answer[1] if answer else answers[-600:]
    ok = answer.endswith(" played")
    if ok and name in PROGRAM:
        notes = dict(part.split("=", 1) for part in answer.split()[1:-1]) | {"screen": answer.split()[0]}
        ok = PROGRAM[name][2](notes, left[name], shots[name])
    elif ok and SCENES[name][4]:
        ok = SCENES[name][4](game_ram(left[name]["saves/save0.sav"]))
    check(name, ok, answer[:300])
sys.exit(bool(failed))
