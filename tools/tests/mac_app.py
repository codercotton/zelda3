#!/usr/bin/env python3
"""The real Mac app: one program with the launcher and the game. A Debug build runs with a folder of
its own, a home folder of its own, and a folder in place of iCloud, so it never reaches the player's
saves. The launcher's window shows for some seconds. The game has no window and no sound.

usage: tools/tests/mac_app.py"""
import json, os, plistlib, shutil, signal, subprocess, sys, tempfile, time, urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / 'build/mac-app'
PORT = 49391


def run(*command, **options):
    done = subprocess.run([str(c) for c in command], capture_output=True, text=True, **options)
    if done.returncode:
        sys.exit(f'FAILED: {" ".join(map(str, command[:4]))}\n{done.stdout[-3000:]}{done.stderr[-3000:]}')
    return done.stdout


def sdl(flag):
    return run(ROOT / 'build/sdl2/bin/sdl2-config', flag).split()


def build(app):
    library = ROOT / 'build/universal/libzelda3.a'
    sources = [f for folder in ('src', 'snes') for f in (ROOT / folder).glob('*.[ch]')]
    if not library.exists() or library.stat().st_mtime < max(f.stat().st_mtime for f in sources):
        run(ROOT / 'tools/macos/build-game.sh')
    flags = ['-Xcc', '-DGAME_INSIDE', '-Xcc', f'-I{ROOT}/build/sdl2/include/SDL2', '-Xlinker', library]
    for flag in sdl('--static-libs'):
        for part in flag.removeprefix('-Wl,').split(','):
            flags += ['-Xlinker', part]
    swift = ['swift', 'build', '--package-path', ROOT / 'launcher', '--scratch-path', BUILD, '--product', 'Zelda3Launcher', *flags]
    run(*swift)
    contents = app / 'Contents'
    (contents / 'MacOS').mkdir(parents=True)
    (contents / 'Resources').mkdir()
    shutil.copy(BUILD / 'debug/Zelda3Launcher', contents / 'MacOS')
    shutil.copy(ROOT / 'zelda3.ini', contents / 'Resources')
    info = plistlib.loads((ROOT / 'launcher/Resources/Info.plist').read_bytes())
    # Its own settings of macOS, and no iCloud Drive.
    info['CFBundleIdentifier'] += '.test'
    del info['NSUbiquitousContainers']
    (contents / 'Info.plist').write_bytes(plistlib.dumps(info))
    run('codesign', '--force', '--sign', '-', app)


def wait(what, is_true, seconds=30):
    end = time.time() + seconds
    while time.time() < end:
        if value := is_true():
            return value
        time.sleep(0.05)
    raise AssertionError(f'waited {seconds} s for {what}')


def state():
    try:
        return json.load(urllib.request.urlopen(f'http://127.0.0.1:{PORT}/state', timeout=1))
    except (OSError, ValueError):
        return None


class Launcher:
    """The launcher as its own process. It ends with the `with` block, and so does its game."""
    def __init__(self, scratch, *arguments):
        self.program = scratch / 'Zelda3 Launcher.app/Contents/MacOS/Zelda3Launcher'
        home = scratch / 'home'
        self.arguments = [self.program, '--data-folder', scratch / 'game', *arguments]
        self.env = {**os.environ, 'HOME': str(home), 'CFFIXED_USER_HOME': str(home), 'ZELDA3_TEST_CLOUD': str(scratch / 'iCloud'),
                    'SDL_VIDEODRIVER': 'dummy', 'SDL_AUDIODRIVER': 'dummy'}

    def __enter__(self):
        self.process = subprocess.Popen(self.arguments, env=self.env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return self

    def __exit__(self, *_):
        for pid in [*self.children(), self.process.pid]:
            try:
                os.kill(pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
        self.process.wait()

    def children(self):
        return [int(p) for p in subprocess.run(['pgrep', '-P', str(self.process.pid)], capture_output=True, text=True).stdout.split()]


def controllers(scratch):
    """The Gamepad pane gives each button the name that the game's settings have."""
    tool = scratch / 'pad_press'
    run('cc', '-DGAME_INSIDE', *sdl('--cflags'), ROOT / 'tools/tests/pad_press.c', *(ROOT / 'launcher/Sources/GameMode').glob('*.c'),
        '-I', ROOT / 'launcher/Sources/GameMode/include', *sdl('--static-libs'), '-o', tool)
    names = 'none - A B X Y Back Guide Start L3 R3 Lb Rb DpadUp DpadDown DpadLeft DpadRight Stick Stick - - L2 R2'
    assert run(tool).split() == names.split(), run(tool)


def setup(scratch):
    """The first start with the player's ROM makes the game data, the Modern style and full screen."""
    game = scratch / 'game'
    with Launcher(scratch, '--setup-with-rom', ROOT / 'zelda3.sfc') as launcher:
        wait('the first settings', lambda: 'Fullscreen = 1' in read(game / 'zelda3.user.ini'))
        data = (game / 'zelda3_assets.dat').read_bytes()
        assert data == (ROOT / 'zelda3_assets.dat').read_bytes(), 'other game data than the build in the repo'
        # The Modern style, which saves the game at its end.
        assert {'ItemBar = 1', 'Autosave = 1'} <= set(read(game / 'zelda3.user.ini').splitlines())
        assert launcher.process.poll() is None


def play(scratch):
    """Play gets the newer save of another device first, and gives the game's save at its end."""
    game, cloud = scratch / 'game', scratch / 'iCloud'
    settings = game / 'zelda3.user.ini'
    text = settings.read_text()
    # A game with no window has no graphics card.
    for old, new in (('CompanionApi = 0', f'CompanionApi = {PORT}'), ('OutputMethod = SDL', 'OutputMethod = SDL-Software')):
        assert text.count(old) == 1, old
        text = text.replace(old, new)
    settings.write_text(text)
    old, new = (next((ROOT / 'saves/ref').glob(f'Chapter {n} -*')) for n in (2, 3))
    here, there = game / 'saves/save0.sav', cloud / 'drive/saves/save0.sav'
    for file, place, age in ((old, here, 7200), (new, there, 3600)):
        place.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(file, place)
        os.utime(place, (time.time() - age,) * 2)
    with Launcher(scratch, '--play') as launcher:
        wait('the game', lambda: (s := state()) and s['in_game'])
        # The iPhone, the iPad and the Apple TV get the data from there.
        data = cloud / 'zones/_defaultZone/zelda3_assets.dat/file'
        assert data.read_bytes() == (game / 'zelda3_assets.dat').read_bytes(), 'the game data in iCloud'
        assert here.read_bytes() == new.read_bytes(), 'the game did not get the newer save'
        assert [f.read_bytes() for f in (game / 'saves/replaced').iterdir()] == [old.read_bytes()], 'the older save is not in saves/replaced'
        child, = launcher.children()
        os.kill(child, signal.SIGTERM)
        wait('the save in iCloud Drive', lambda: there.read_bytes() != new.read_bytes())
        wait('the save in CloudKit', lambda: (cloud / 'zones/Saves/save0.sav/file').read_bytes() == here.read_bytes() == there.read_bytes())
        assert launcher.process.poll() is None, 'the launcher ended with the game'


def windows(scratch):
    """After a launcher that was killed, the next one opens its window. Each screen draws."""
    with Launcher(scratch):
        time.sleep(2)
    pictures = scratch / 'pictures'
    with Launcher(scratch, '--snapshot', pictures) as launcher:
        assert launcher.process.wait(timeout=60) == 0, 'the launcher opened no window'
    names = {p.stem for p in pictures.iterdir()}
    panes = 'general graphics sound features keymap gamepadmap modern game'.split()
    assert names >= {'first-open', 'setup', 'settings', 'launcher', *(f'advanced-{p}' for p in panes)}, names
    assert min(p.stat().st_size for p in pictures.iterdir()) > 10_000, 'an empty picture'
    kept = ROOT / 'build/mac-app-pictures'
    shutil.rmtree(kept, ignore_errors=True)
    shutil.copytree(pictures, kept)


def read(file):
    return file.read_text() if file.exists() else ''


def main():
    for name in ('zelda3.sfc', 'zelda3_assets.dat'):
        (ROOT / name).exists() or sys.exit(f'This check needs {name} in {ROOT}. Git ignores it.')
    # Outside the repo: an app inside it takes the repo as its game folder.
    with tempfile.TemporaryDirectory(prefix='zelda3-mac-app-') as folder:
        scratch = Path(folder).resolve()
        assert ROOT not in scratch.parents
        (scratch / 'home').mkdir()
        build(scratch / 'Zelda3 Launcher.app')
        failed = 0
        for check in (controllers, setup, play, windows):
            start = time.time()
            try:
                check(scratch)
                print(f'ok      {check.__name__}: {check.__doc__.splitlines()[0]} ({time.time() - start:.0f} s)')
            except (AssertionError, OSError, subprocess.TimeoutExpired) as problem:
                failed += 1
                print(f'FAILED  {check.__name__}: {problem}')
    sys.exit(failed)


if __name__ == '__main__':
    main()
