#!/usr/bin/env python3
"""Checks that Link gets the medallion of the Ether and the Bombos tablet with every size of the view.

usage: tools/tests/tablet.py GAME_FOLDER [RUNNER]

Link walks through the walls to the tablet and reads it with the book. He stands still until the
medallion falls on him, so one that falls beside him hangs the game.
The original game also drops an Ether medallion when Link comes back to Agahnim's room in the
tower. In classic it must fall where the original puts it.
"""
import re, sys, tempfile
from common import FOLDER, in_parallel, modern_config, play

# Reference save, the way to the tablet, Link's x there, and the RAM of the medallion.
TABLETS = {'Ether': (3, '30:,367:LEFT,30:UP,60:', 0x6A8, 0xF348),
           'Bombos': (2, '30:,336:RIGHT,480:DOWN,56:RIGHT,54:UP,60:', 0x370, 0xF347)}
AGAHNIM_Y = '58', '5'  # as in the ROM: the runner with --verify


def read(name, label, config, *options):
    save, way, x, item = TABLETS[name]
    n = sum(int(step.split(':')[0]) for step in way.split(','))
    pokes = [(5, 0x37F, 1), (n, 0x37F, 0), (5, 0xF359, 2), (5, 0xF34E, 1), (5, item, 0),  # no walls; the sword and the book
             (n - 30, 0x22, x & 255), (n - 30, 0x23, x >> 8), (n, 0x202, 15), (n, 0x303, 15)]
    pokes += [(frame, 0xDD0 + i, 0) for frame in (5, n - 180, n - 90) for i in range(16) if i != 14]  # only the tablet, no enemy
    out = play(config, save, way + ',1:,4:UP,2:Y' + ',40:,2:A' * 25, *[o for p in pokes for o in ('--poke', '%d:%x:%x' % p)],
               '--watch', '%x' % item, '--watch', '5d', *options)
    seen = re.findall(r'(?m)^watch \d+: \w+=(\w+) 5d=(\w+)', out)
    began = any(state in ('19', '1a') for _, state in seen)
    return name, label, 'ok' if began and seen[-1][0] == '1' else 'the game hangs' if began else 'Link did not read the tablet', out


def agahnim(config, *options):
    """Goes into the tower (entrance 24), and from room 30 through the wall up to Agahnim's room, 20."""
    pokes = '10:6 11:0 b0:0 10e:24 f3ca:0'.split(), 'a0:30 a2:30 48e:30 37f:1 21:7 e7:7 e9:7 123:7 125:7 601:7 603:6 605:7 607:7 fb1:6'.split()
    out = play(config, 7, '200:,400:UP,200:', *[o for frame, some in zip((30, 200), pokes) for p in some for o in ('--poke', '%d:%s' % (frame, p))],
               '--poke', '5:f348:0', '--watch', 'a0', '--watch', 'c4e', '--watch', 'bfe', '--watch', 'c12', *options)
    return re.search(r'(?m)^watch \d+: a0=20 c4e=29 bfe=(\w+) c12=(\w+)', out), out


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        modern_config(tmp + '/150.ini')
        with open(tmp + '/150.ini', newline='') as f:
            text = f.read()
        configs = [('classic', FOLDER + '/zelda3.ini')]
        for zoom in range(100, 201, 2):
            configs.append(('zoom %d' % zoom, '%s/%d.ini' % (tmp, zoom)))
            with open(configs[-1][1], 'w', newline='') as f:
                f.write(text.replace('ZoomOut = 150', 'ZoomOut = %d' % zoom))
        results = in_parallel(read, [(name, *c) for name in TABLETS for c in configs])
    place = agahnim(FOLDER + '/zelda3.ini')[0]
    if not place or place.groups() != AGAHNIM_Y:
        results.append(("Agahnim's room", 'classic', 'the medallion is at %s, not where the original puts it' % (place and place.groups(),), ''))
    bad = [r for r in results if r[2] != 'ok']
    for name, label, result, _ in bad:
        print('FAIL %s, %s: %s' % (name, label, result))
    print('%d tablets, %d failed' % (len(results), len(bad)))
    sys.exit(bool(bad))
