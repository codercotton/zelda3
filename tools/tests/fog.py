#!/usr/bin/env python3
"""Checks the fog of war (key FogOfWar): Link walks at random, with the fog and without it.

usage: tools/tests/fog.py GAME_FOLDER [RUNNER]

The fog changes only the picture: Link and the camera do the same with it. Land that Link was near is
as without the fog, now and later. Land that he was never near is dark. The dark hides enemies, but not
their shots. The save slot's file keeps the clear land.
The walls are off (--cheat E), as in seamless.py, so the walks go far.
"""
import os, random, re, sys, tempfile
from collections import Counter
import common
from common import in_parallel, modern_config, picture, play

SAVES = (1, 2, 3, 4, 6, 7, 8, 9, 10, 11)
LOOK = re.compile(r'(?m)^frame (\d+): module (\d+)\.(\d+) area (\w+) link (\d+),(\d+) cam (-?\d+),(-?\d+) .*\nframe \d+: area.*? sprites(.*?) \|')
SPRITE = re.compile(r'(\d+):(\w+)@\w+\((\d+),(\d+)\)!?(=?)')
TILES = {'Near': 5, 'Normal': 7, 'Far': 10}
kGrid = 8                 # pixels: one pixel of each square of this size is compared
kSoft = 24, 72            # pixels: the edge of the clear circle is soft from its radius less this to its radius plus that
kHud = 64                 # lines at the top of the picture, with the HUD
ENEMIES = {0x08, 0x0b, 0x12, 0x22, 0x26, 0x41, 0x42, 0x43, 0x46, 0x47, 0x4b, 0xa8, 0xaa, 0xba, 0xc4}  # never under water


def dark(p):  # the color of land in the full dark
    r, g, b = p >> 16 & 255, p >> 8 & 255, p & 255
    grey = (r * 77 + g * 150 + b * 29) >> 8
    return (grey * 66 >> 8) << 16 | (grey * 70 >> 8) << 8 | grey * 92 >> 8


def circle(radius):
    n = radius // kGrid + 1
    return [(x, y) for x in range(-n, n + 1) for y in range(-n, n + 1) if (x * x + y * y) * kGrid * kGrid <= radius * radius]


def compare(plain, fog, look, near, far, seen, name):
    (w, h, a), (_, _, b) = plain, fog
    frame, _, _, area, _, _, cx, cy, sprites = look
    world, left, top = area >> 6 & 1, cx - (w - 256) // 2, cy - (h - 224) // 2
    fails, count = [], Counter()
    for gy in range((top + kHud) // kGrid + 1, (top + h) // kGrid):
        for gx in range(left // kGrid + 1, (left + w) // kGrid):
            i, cell = (gy * kGrid - top) * w + gx * kGrid - left, (world, gx, gy)
            if min(gx, gy) < 0 or max(gx, gy) * kGrid >= 4096:
                continue
            if cell in near:
                count['near'] += 1
                count['near wrong'] += a[i] != b[i]
            elif cell not in far:
                count['far'] += 1
                count['far wrong'] += b[i] & 0xffffff != dark(a[i])
    if count['near wrong']:
        fails.append('%d of %d places near Link are not clear, frame %d, %s' % (count['near wrong'], count['near'], frame, name))
    if count['far wrong'] > count['far'] * .03 + 2:  # the enemies that the dark hides
        fails.append('%d of %d places far from Link are not dark, frame %d, %s' % (count['far wrong'], count['far'], frame, name))
    for kind, x, y in sprites:
        x, y = x + 8 - left, y + 8 - top
        if kind in ENEMIES and 8 <= x < w - 8 and kHud + 8 <= y < h - 8 and \
           all((world, (x + left + dx) // kGrid, (y + top + dy) // kGrid) not in far for dx in (-16, 0, 16) for dy in (-16, 0, 16)):
            shows = all(b[j] & 0xffffff == dark(a[j]) for dy in range(-6, 6) for j in range((y + dy) * w + x - 6, (y + dy) * w + x + 6))
            seen['enemies shown' if shows else 'enemies hidden'] += 1
    seen['clear places'] += count['near']
    seen['dark places'] += count['far']
    return fails


def walk(configs, tiles, zoom, save, script):
    name = '%d tiles, %s, save %d, script %s' % (tiles, zoom, save, script)
    options = [save, script, '--cheat', 'E', *(x for f in range(30, 2400, 120) for x in ('--poke', '%d:F36D:A0' % f))]
    plain, fog = (play(c, *options, '--trace', '1', '--sprites', '1') for c in configs)
    if [m[0] for m in LOOK.finditer(plain)] != [m[0] for m in LOOK.finditer(fog)]:
        return ['the fog changes the game: ' + name], Counter()
    looks = [(*(int(m[i]) for i in (1, 2, 3)), int(m[4], 16), *(int(m[i]) for i in (5, 6, 7, 8)),
              [(int(t, 16), int(x), int(y)) for _, t, x, y, off in SPRITE.findall(m[9]) if not off]) for m in LOOK.finditer(fog)]
    looks = [l for l in looks if l[3] < 0x80 and l[1] == 9]
    # The walk ends at the end of the world: the game has no place past it.
    looks = looks[:next((i for i, l in enumerate(looks) if min(l[4:6]) < 16 or max(l[4:6]) > 4096 - 48), None)]
    shots = [l for l in looks if l[2] == 0 and l[0] % 90 == 0 and l[0] > 30]
    if not shots:
        return [], Counter()
    fails, seen = [], Counter(pictures=len(shots), walks=1)
    near, far, inner, outer = set(), set(), circle(tiles * 16 - kSoft[0]), circle(tiles * 16 + kSoft[1])
    with tempfile.TemporaryDirectory() as tmp:
        for k, c in enumerate(configs):
            play(c, *options, *(x for l in shots for x in ('--shot', '%d:%s/%d-%d.bmp' % (l[0], tmp, k, l[0]))))
        last = None
        for l in looks:
            here = l[3] >> 6 & 1, (l[4] + 8) // kGrid, (l[5] + 12) // kGrid
            if here != last and l[2] == 0:
                last = here
                near |= {(here[0], here[1] + x, here[2] + y) for x, y in inner}
                far |= {(here[0], here[1] + x, here[2] + y) for x, y in outer}
            if l in shots:
                fails += compare(*(picture('%s/%d-%d.bmp' % (tmp, k, l[0])) for k in (0, 1)), l, near, far, seen, name)
    return fails, seen


def modern(path, fog, zoom):
    modern_config(path)
    with open(path, newline='') as f:
        text = f.read().replace('FogOfWar = Off', 'FogOfWar = ' + fog)
    with open(path, 'w', newline='') as f:
        f.write(text if zoom else text.replace('ZoomOut = 150', 'ZoomOut = 100').replace('SeamlessOverworld = 1', 'SeamlessOverworld = 0'))


def scene(configs, kind):
    """A sprite of this kind in the dark, 176 pixels left of Link. Is it in the picture?"""
    x, y = (int(v) for v in LOOK.search(play(configs[0], 6, '60:', '--trace', '60', '--sprites', '60')).group(5, 6))
    x -= 176
    place = [v for a, b in ((0xD10, x & 255), (0xD30, x >> 8), (0xD00, y & 255), (0xD20, y >> 8)) for v in ('--poke', '62:%X:%X' % (a, b))]
    with tempfile.TemporaryDirectory() as tmp:
        for k, c in enumerate(configs):
            for n, spawn in enumerate((['--spawn', '60:%x:1' % kind, *place], ['--spawn', '60:41:0'])):
                play(c, 6, '64:', *spawn, '--shot', '64:%s/%d%d.bmp' % (tmp, k, n))
        plain, fog = (bytes(picture('%s/%d0.bmp' % (tmp, k))[2]) != bytes(picture('%s/%d1.bmp' % (tmp, k))[2]) for k in (0, 1))
    return plain, fog


def keeps():
    """The land that a walk clears is clear in the next game, in the same world only."""
    with tempfile.TemporaryDirectory() as folder:
        os.makedirs(folder + '/saves')
        for f in ('zelda3_assets.dat', 'zelda3.ini'):
            os.symlink(os.path.join(common.FOLDER, f), folder + '/' + f)
        os.symlink(os.path.join(common.FOLDER, 'saves/ref'), folder + '/saves/ref')
        common.FOLDER = folder
        modern(folder + '/fog.ini', 'Normal', True)
        def look(name):
            play('fog.ini', 6, '60:', '--sidecar', '--shot', '50:%s/%s.bmp' % (folder, name))
            return bytes(picture('%s/%s.bmp' % (folder, name))[2])
        first = look('first')
        play('fog.ini', 6, '30:,60:LEFT,60:RIGHT', '--cheat', 'E', '--sidecar', '--save-slot', '149:9')
        after = look('after')
        files = sorted(f for f in os.listdir(folder + '/saves') if f.startswith('modern-fog'))
        if first == after or len(files) != 1:
            return ['the next game does not show the land that was cleared (files %s)' % files]
        with open('%s/saves/%s' % (folder, files[0]), 'rb') as f:
            light, dark = f.read(8192), f.read()
        return ['a walk in the Dark World clears land in the Light World'] if any(light) or not any(dark) else []


random.seed(1)
WAYS = ['UP', 'DOWN', 'LEFT', 'RIGHT', 'UP+LEFT', 'DOWN+RIGHT']
with tempfile.TemporaryDirectory() as tmp:
    configs = {}
    for zoom in (True, False):
        for fog in ('Off', *TILES):
            configs[zoom, fog] = '%s/%s-%s.ini' % (tmp, fog, zoom)
            modern(configs[zoom, fog], fog, zoom)
    walks = in_parallel(walk, [((configs[zoom, 'Off'], configs[zoom, fog]), TILES[fog], 'zoom 150' if zoom else 'no zoom', save,
                                '30:,' + ','.join('%d:%s' % (random.choice([30, 60, 120]), random.choice(WAYS)) for _ in range(10)))
                               for save in SAVES for zoom in (True, True, False) for fog in TILES])
    scenes = {kind: scene((configs[True, 'Off'], configs[True, 'Normal']), kind) for kind in (0x41, 0x0c, 0x1b)}
fails, seen = [f for walk_fails, _ in walks for f in walk_fails], sum((s for _, s in walks), Counter())
if not common.RUNNER.endswith('.py'):  # a runner on another machine writes its saves there
    fails += keeps()
if seen['enemies shown'] > seen['enemies hidden'] * .05:
    fails.append('%d enemies show in the dark, %d do not' % (seen['enemies shown'], seen['enemies hidden']))
if scenes != {0x41: (True, False), 0x0c: (True, True), 0x1b: (True, True)}:
    fails.append('a soldier, a stone and an arrow in the dark (without the fog, with it): %s' % scenes)
if seen['pictures'] < 200 or seen['dark places'] < 100000 or seen['enemies hidden'] < 25:
    fails.append('the walks tested too little')
for text in fails[:20]:
    print('FAIL', text)
print('%s, %d failed' % (', '.join('%d %s' % (n, k) for k, n in seen.items()), len(fails)))
sys.exit(bool(fails))
