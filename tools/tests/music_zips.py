#!/usr/bin/env python3
"""Makes small zips for the checks of the music download: a pack, and files that are none.
The tracks are noise by a rule, so they hold nobody's work.

usage: music_zips.py <folder>    (`tracks` in it gets the files that the game must have after pack.zip)"""
import random, sys, zipfile
from pathlib import Path

folder = Path(sys.argv[1])
(folder / "tracks").mkdir(parents=True, exist_ok=True)


def track(number, size, magic=b"MSU1"):
    noise = random.Random(number)
    return magic + bytes(4) + bytes(noise.choice(b"\0\1\2\xfe\xff") for _ in range(size))


def make(name, files, kind=zipfile.ZIP_DEFLATED):
    with zipfile.ZipFile(folder / name, "w", kind, compresslevel=9) as out:
        for path, data in files.items():
            # Track 3 is in the zip as it is.
            out.writestr(path, data, zipfile.ZIP_STORED if path.endswith("-3.pcm") else kind)


tracks = {1: track(1, 100), 2: track(2, 3_000_000), 3: track(3, 70_000), 7: track(7, 5_000), 21: track(21, 40_000)}
names = {1: "alttp_msu-1.pcm", 2: "alttp_msu-2.pcm", 3: "alttp_msu-3.pcm", 7: "../../outside-7.pcm", 21: "Pack/ALTTP_MSU-21.PCM"}
others = {"alttp_msu.msu": bytes(1000), "readme-2.txt": b"no track", "__MACOSX/._alttp_msu-5.pcm": b"a Mac's note", "-6.pcm": b"no name", "alttp_msu-.pcm": b"no number"}
make("pack.zip", others | {names[n]: data for n, data in tracks.items()})
for number, data in tracks.items():
    (folder / f"tracks/alttp_msu-{number}.pcm").write_bytes(data)
make("opus.zip", {"alttp_msu-2.opuz": track(2, 9_000, b"OPUZ")})

pack = (folder / "pack.zip").read_bytes()
(folder / "cut.zip").write_bytes(pack[: len(pack) // 2])
(folder / "hole.zip").write_bytes(pack[: len(pack) // 3] + bytes(5_000) + pack[len(pack) // 3 + 5_000 :])
at = pack.index(tracks[3])
(folder / "byte.zip").write_bytes(pack[: at + 100] + b"\x7f" + pack[at + 101 :])
end = pack.rindex(b"PK\5\6")
(folder / "list.zip").write_bytes(pack[: end + 16] + b"\xff\xff\xff\x7f" + pack[end + 20 :])
at = pack.index(b"PK\1\2")
(folder / "sizes.zip").write_bytes(b"".join([pack[:at], pack[at:end].replace((3_000_008).to_bytes(4, "little"), b"\xf0\xff\xff\xff"), pack[end:]]))
make("other.zip", {"photo-1.jpg": b"no music"})
(folder / "page.zip").write_bytes(b"<!DOCTYPE html><title>Not a zip</title>")
(folder / "empty.zip").write_bytes(b"")
