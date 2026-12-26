#!/usr/bin/env python3
"""Every automated test of the Apple apps: the launcher's tests, the real Mac app, and the app on four
simulators, all at the same time. Then the lines of code that the tests ran.

The simulators have names of their own ("Zelda3 Tests ..."). The first run makes them. No test
reaches a real device, the player's saves or the real iCloud (docs/apple-tests.md).

usage: tools/tests/apple.py [launcher] [mac] [iphone] [duo] [ipad] [tv]      (no name: all)"""
import fcntl, json, os, re, shutil, subprocess, sys, tempfile, time
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'build/apple-tests'
SIMULATORS = {'iphone': ('Zelda3 Tests iPhone', 'iPhone-18-Pro'), 'duo': ('Zelda3 Tests Duo', 'iPhone-Duo'),
              'ipad': ('Zelda3 Tests iPad', 'iPad-Pro-11-inch-M5-12GB'), 'tv': ('Zelda3 Tests TV', 'Apple-TV-4K-4th-generation-1080p')}
# What the coverage counts, by folder.
CODE = {'LauncherCore': 'launcher/Sources/LauncherCore/', 'The launcher': 'launcher/Sources/', 'The iPhone, iPad and Apple TV app': 'ios/Zelda3/'}
ENV = {**os.environ, 'DEVELOPER_DIR': os.environ.get('DEVELOPER_DIR', '/Applications/Xcode-beta.app/Contents/Developer'), 'NO_COLOR': '1'}


def run(log, *command, limit=900):
    """Runs a command with its output in a file. Returns its exit code."""
    with open(OUT / log, 'w') as file:
        try:
            return subprocess.run([str(c) for c in command], cwd=ROOT, env=ENV, stdout=file, stderr=subprocess.STDOUT, timeout=limit).returncode
        except subprocess.TimeoutExpired:
            return f'no end after {limit} s'


def read(*command):
    return subprocess.run([str(c) for c in command], cwd=ROOT, env=ENV, capture_output=True, text=True, check=True).stdout


def words(log):
    return re.sub(r'\x1b\[[0-9;]*m', '', (OUT / log).read_text(errors='replace'))


def judge(log, code, runs):
    """The number of tests, and what went wrong. A filter or a scheme with no test passes with exit
    code 0, so each run of tests must say that it passed, and with how many."""
    text = words(log)
    counts = [int(n) for n in re.findall(r'Test run with (\d+) tests? in \d+ suites? passed', text)]
    problems = [line[2:] for line in text.splitlines() if re.match(r'✘ Test .*recorded an issue', line)]
    if not problems and (code != 0 or len(counts) != runs or 0 in counts):
        problems = [f'exit {code}, tests passed: {counts}, expected {runs} runs. The end of the log:', *text.splitlines()[-12:]]
    return sum(counts), problems


def launcher():
    code = run('launcher.log', 'swift', 'test', '--package-path', 'launcher', '--enable-code-coverage')
    return judge('launcher.log', code, 2)


def mac():
    code = run('mac.log', 'tools/tests/mac_app.py')
    text = words('mac.log')
    return text.count('\nok ') + text.startswith('ok '), [] if code == 0 else text.splitlines()[-12:]


def simulator(name):
    """The simulator's id, and whether this command started it."""
    title, kind = SIMULATORS[name]
    devices = [d for group in json.loads(read('xcrun', 'simctl', 'list', 'devices', 'available', '-j'))['devices'].values() for d in group]
    device = next((d for d in devices if d['name'] == title), None)
    identity = device['udid'] if device else read('xcrun', 'simctl', 'create', title, f'com.apple.CoreSimulator.SimDeviceType.{kind}').strip()
    if starts := not device or device['state'] != 'Booted':
        read('xcrun', 'simctl', 'bootstatus', identity, '-b')
    return identity, starts


def xcodebuild(what, name, identity):
    return ('xcodebuild', what, '-project', 'ios/Zelda3.xcodeproj', '-scheme', 'Zelda3', '-destination', f'id={identity}',
            '-derivedDataPath', 'build/ios/DerivedData' + ('TV' if name == 'tv' else ''))


def app(names, results, times):
    """Builds the app once for these simulators, then tests it on each."""
    with ThreadPoolExecutor() as pool:
        devices = dict(zip(names, pool.map(simulator, names)))
        first = names[0]
        if run(f'build-{first}.log', *xcodebuild('build-for-testing', first, devices[first][0])) != 0:
            errors = sorted(set(re.findall(r'^.*error: .*$', words(f'build-{first}.log'), re.M)))
            results.update({name: (0, ['the build failed', *errors[:12]]) for name in names})
        else:
            def test(name):
                bundle = OUT / f'{name}.xcresult'
                shutil.rmtree(bundle, ignore_errors=True)
                code = run(f'{name}.log', *xcodebuild('test-without-building', name, devices[name][0]), '-resultBundlePath', bundle)
                results[name] = judge(f'{name}.log', code, 2)
                times[name] = time.time()
            list(pool.map(test, names))
        for identity, started in devices.values():
            if started:
                subprocess.run(['xcrun', 'simctl', 'shutdown', identity], env=ENV, capture_output=True)


def coverage(names):
    """For each file, the lines with code, and the ones that a test ran."""
    lines = defaultdict(lambda: defaultdict(bool))
    folder = Path(read('swift', 'test', '--package-path', 'launcher', '--show-codecov-path').strip()).parent
    # `swift test` writes the file only when all tests passed.
    if 'launcher' in names and (folder / 'default.profdata').exists():
        objects = [b for b in folder.parent.glob('*.xctest/Contents/MacOS/*') if b.is_file()]
        report = read('xcrun', 'llvm-cov', 'export', '-format=lcov', '-instr-profile', folder / 'default.profdata', objects[0], *(f'-object={o}' for o in objects[1:]))
        for part in report.split('SF:')[1:]:
            file, _, rest = part.partition('\n')
            for line, count in re.findall(r'^DA:(\d+),(\d+)', rest, re.M):
                lines[file][int(line)] |= count != '0'
    for name in names:
        bundle = OUT / f'{name}.xcresult'
        if name in SIMULATORS and bundle.exists():
            for file, found in json.loads(read('xcrun', 'xccov', 'view', '--archive', '--json', bundle)).items():
                for line in found:
                    if line['isExecutable']:
                        lines[file][line['line']] |= line['executionCount'] > 0
    parts, seen = {}, set()
    for part, folder in CODE.items():
        files = {f: l for f, l in sorted(lines.items()) if f.startswith(f'{ROOT}/{folder}') and f not in seen}
        seen |= files.keys()
        if files:
            parts[part] = {f.rpartition('/')[2]: (sum(l.values()), len(l)) for f, l in files.items()}
    return parts


def main():
    names = sys.argv[1:] or ['launcher', 'mac', *SIMULATORS]
    if unknown := set(names) - {'launcher', 'mac', *SIMULATORS}:
        sys.exit(f'No tests with the name {", ".join(unknown)}.\n\n{__doc__}')
    # Every checkout on this Mac uses the same simulators, and a second run takes them from the first.
    lock = open(Path(tempfile.gettempdir()) / 'zelda3-apple-tests.lock', 'w')
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        print('Another run of these tests uses the simulators. This one waits for its end.', flush=True)
        fcntl.flock(lock, fcntl.LOCK_EX)
    if not (ROOT / 'zelda3.sfc').exists():
        sys.exit(f'The tests need your own ROM: {ROOT}/zelda3.sfc. Git ignores it.')
    OUT.mkdir(parents=True, exist_ok=True)
    if not (ROOT / 'zelda3_assets.dat').exists() and run('make.log', 'make') != 0:
        sys.exit(f'`make` could not build the game data. See {OUT}/make.log.')
    start, results, times = time.time(), {}, {}

    def alone(name, work):
        results[name] = work()
        times[name] = time.time()

    with ThreadPoolExecutor() as pool:
        jobs = [pool.submit(alone, name, work) for name, work in (('launcher', launcher), ('mac', mac)) if name in names]
        for group in (['iphone', 'duo', 'ipad'], ['tv']):
            if group := [name for name in group if name in names]:
                jobs.append(pool.submit(app, group, results, times))
        for job in jobs:
            job.result()

    for name in names:
        count, problems = results[name]
        print(f'{"FAILED" if problems else "ok":8}{name:10}{count:4} {"checks" if name == "mac" else "tests"} {times.get(name, time.time()) - start:5.0f} s')
        for problem in problems:
            print(f'            {problem}')
    print('\nThe lines that a test ran:')
    for part, files in coverage(names).items():
        done, all_lines = (sum(n) for n in zip(*files.values()))
        print(f'{done / all_lines:7.1%}  {part}: {done} of {all_lines}')
        for file, (done, all_lines) in files.items():
            print(f'  {done / all_lines:7.1%}  {file}')
    print(f'\n{time.time() - start:.0f} s. The logs and the results are in {OUT.relative_to(ROOT)}.')
    sys.exit(any(problems for _, problems in results.values()))


if __name__ == '__main__':
    main()
