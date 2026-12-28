#!/usr/bin/env python3
"""THROWN AWAY with claude/qa-beside-trial. The trial of the link between an iPhone and its Watch,
on a pair of Simulators. It touches those two and no others. It builds nothing: the builds are typed
as commands of their own, so that the day's limit on builds and tests sees them.

  make                 makes, pairs and starts "sh-train-beside-link iPhone" and "... Watch"
  install <products>   puts both apps on them (<products> is .../Build/Products)
  health               whether each app may save workouts
  app                  a real lift through the app as it ships: the heart, the rest, the link lost, the saving
  runs                 question 1 alone, for a run, in both orders
  count                what the Watch has left at the end
  run mirror           every question, by Apple's mirrored session
  run messages         the other way, by WCSession: only if question 1 is a no
  read                 the answers, then where everything both devices wrote is, in order
  shut                 shuts both down

The whole trial, from this worktree, with a turn (`turn.py take sh-train-beside-link`) and 15 GB free:

  S=/Volumes/1TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-train-beside-link
  B=$HOME/Library/Caches/ironroad-sh-train-beside-link
  F=(-project Ironroad.xcodeproj -configuration Debug -derivedDataPath $B -clonedSourcePackagesDirPath $S/packages
     -packageCachePath /Volumes/1TB_SSD_Storage/MacOffload/Development/Cache/ironroad-release-swiftpm
     -disableAutomaticPackageResolution -onlyUsePackageVersionsFromResolvedFile -collect-test-diagnostics never
     -parallel-testing-enabled NO COMPILER_INDEX_STORE_ENABLE=NO ONLY_ACTIVE_ARCH=YES ARCHS=arm64)

  1. python3 tools/qa/beside_trial.py make
  2. xcodebuild "${F[@]}" -scheme IronroadUIAcceptance -destination "platform=iOS Simulator,name=sh-train-beside-link iPhone" build-for-testing
  3. xcodebuild "${F[@]}" -scheme IronroadUIAcceptance -destination "platform=iOS Simulator,name=sh-train-beside-link iPhone" -resultBundlePath $S/trial/phone-health.xcresult -only-testing:IronroadUITests/BesideTrialTests test-without-building
  4. python3 tools/qa/beside_trial.py install $B/Build/Products
  5. python3 tools/qa/beside_trial.py health
     Only if the Watch has not said yes:
     xcodebuild "${F[@]}" -scheme IronroadWatchUIAcceptance -destination "platform=watchOS Simulator,name=sh-train-beside-link Watch" -resultBundlePath $S/trial/watch-health.xcresult -only-testing:IronroadWatchUITests/BesideTrialWatchTests test
  6. python3 tools/qa/beside_trial.py run mirror
  7. python3 tools/qa/beside_trial.py read
  8. Only if question 1 is a no: make (the Watch was switched off at the end of 6), run messages, read
  9. python3 tools/qa/beside_trial.py shut, then turn.py drop sh-train-beside-link

A turn ends after 20 minutes: drop it after 5 and take another for 6. No signing setting is given,
because Health needs the build's own entitlements, which `install` looks for."""
import json, os, signal, subprocess, sys, time
from pathlib import Path

NODE = 'sh-train-beside-link'
NAMES = {'phone': f'{NODE} iPhone', 'watch': f'{NODE} Watch'}
KINDS = {'phone': ('iPhone 17 Pro', 'com.apple.CoreSimulator.SimRuntime.iOS-27-2'),
         'watch': ('Apple Watch Series 11 (46mm)', 'com.apple.CoreSimulator.SimRuntime.watchOS-27-0')}
APPS = {'phone': 'uk.co.ollie.ironroad', 'watch': 'uk.co.ollie.ironroad.watch'}
BUILT = {'phone': 'Debug-iphonesimulator/Ironroad.app', 'watch': 'Debug-watchsimulator/Ironroad.app'}
ARGUMENT = '--ironroad-beside-trial'
OUT = Path('/Volumes/1TB_SSD_Storage/MacOffload/Development/Scratch/ironroad') / NODE / 'trial'
MAC, PAPERS = OUT / 'mac.log', OUT / 'papers.json'


def simctl(*words, check=True, seconds=180):
    done = subprocess.run(['xcrun', 'simctl', *words], capture_output=True, text=True, timeout=seconds)
    if check and done.returncode:
        raise SystemExit(f'simctl {" ".join(words)}: {done.stderr.strip()}')
    return done.stdout.strip()


def mark(words):
    line = f'{time.time():.3f} mac   {words}'
    with MAC.open('a') as out:
        out.write(line + '\n')
    print(line, flush=True)


def devices():
    every = [d for group in json.loads(simctl('list', 'devices', '--json'))['devices'].values() for d in group]
    return {side: next((d['udid'] for d in every if d['name'] == name), None) for side, name in NAMES.items()}


def pair(ids):
    for key, two in json.loads(simctl('list', 'pairs', '--json'))['pairs'].items():
        if two['watch']['udid'] == ids['watch'] and two['phone']['udid'] == ids['phone']:
            return key, two['state']
    return None, ''


def make():
    ids = devices()
    for side, (kind, system) in KINDS.items():
        ids[side] = ids[side] or simctl('create', NAMES[side], kind, system)
    if not pair(ids)[0]:
        simctl('pair', ids['watch'], ids['phone'])
    for udid in ids.values():
        simctl('boot', udid, check=False)
    for udid in ids.values():
        simctl('bootstatus', udid, '-b', seconds=600)
    simctl('pair_activate', pair(ids)[0], check=False)
    until('the pair is connected', 180, lambda: ', connected' in pair(ids)[1])
    print(pair(ids)[1], ids)


def install(products):
    ids = devices()
    for side, app in BUILT.items():
        path = Path(products) / app
        # Without this Health refuses before anybody is asked.
        words = subprocess.run(['otool', '-X', '-s', '__TEXT', '__entitlements', str(path / path.stem)], capture_output=True, text=True).stdout
        signed = subprocess.run(['codesign', '-d', '--entitlements', '-', '--xml', str(path)], capture_output=True, text=True).stdout
        print(f'{side}: leave for Health in the build: {bool(words.strip()) or "healthkit" in signed}')
        simctl('install', ids[side], str(path))
    find_papers()


def find_papers():
    """Where each app writes. Kept, because a Simulator that is off cannot say."""
    ids = devices()
    PAPERS.write_text(json.dumps({side: simctl('get_app_container', ids[side], app, 'data') + '/Documents/beside-trial.log' for side, app in APPS.items()}))


def health():
    """Whether each may save workouts. A Watch that says nothing has Apple's sheet up."""
    find_papers()
    before = len(paper('watch'))
    launch('watch', 'health', 'mirror')
    until('the Watch says whether Health lets it save', 20, lambda: 'Health lets the Watch' in paper('watch')[before:])
    for side in APPS:
        print(side, [line for line in paper(side).splitlines() if 'Health lets' in line][-1:] or 'has not said: its Health test is needed')


def paper(side):
    try:
        return Path(json.loads(PAPERS.read_text())[side]).read_text()
    except OSError:
        return ''


def until(what, seconds, is_so):
    end = time.time() + seconds
    while time.time() < end:
        if is_so():
            return True
        time.sleep(0.5)
    mark(f'{what}: NOT in {seconds} s')
    return False


def launch(side, *words):
    """The app, opened afresh. Its process ID, which is this Mac's own."""
    out = simctl('launch', '--terminate-running-process', devices()[side], APPS[side], ARGUMENT, *words)
    return int(out.rsplit(':', 1)[1])


def phase(name, route, seconds, wanted=None):
    """Plays one phase on the iPhone to its end, or until it has written `wanted`."""
    before, wanted, opened = len(paper('phone')), wanted or f'phase {name} done', False
    mark(f'--- {name}, by {route}')
    pid, end = launch('phone', name, route), time.time() + seconds
    while time.time() < end:
        news = paper('phone')[before:]
        if wanted in news:
            return pid
        if 'NEEDS HANDLE' in news and not opened:
            opened = True
            mark('Apple did not open the Watch app, so it is opened from here')
            launch('watch', 'handle', route)
        time.sleep(0.5)
    mark(f'{name} was not done in {seconds} s')
    return pid


def run(route):
    ids = devices()
    find_papers()
    before = len(paper('watch'))
    launch('watch', 'route', route)
    until('the Watch app opened', 30, lambda: 'phase route done' in paper('watch')[before:])
    simctl('terminate', ids['watch'], APPS['watch'], check=False)
    phase('lift', route, 260)
    phase('own-first', route, 200)
    phase('watch-first', route, 200)

    # Question 3 as it happens to a player: iOS closes the iPhone's app in the middle of a workout.
    pid = phase('hold', route, 160, 'hold begun')
    time.sleep(5)
    before = len(paper('phone'))
    mark("the iPhone's app is killed")
    os.kill(pid, signal.SIGKILL)
    if not until('Q3 the system opens the iPhone app again', 50, lambda: 'BY THE SYSTEM' in paper('phone')[before:]):
        phase('resume', route, 60, 'hold begun')
    time.sleep(20)
    if route == 'messages':
        return
    mark("the Watch's app is closed")
    simctl('terminate', ids['watch'], APPS['watch'], check=False)
    time.sleep(45)
    # Question 2, as near as a Simulator comes to a Watch out of reach.
    mark('Q2 the Watch is switched off')
    simctl('shutdown', ids['watch'])
    time.sleep(35)
    simctl('terminate', ids['phone'], APPS['phone'], check=False)


def photo(name):
    """Both screens. Whatever heart they show is a Simulator's, and nobody's."""
    for side, udid in devices().items():
        subprocess.Popen(['xcrun', 'simctl', 'io', udid, 'screenshot', str(OUT / f'{name}-{side}.png')], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def said(side, since, words, seconds):
    """The line with `words` in it, once it is written."""
    end = time.time() + seconds
    while time.time() < end:
        for line in paper(side)[since:].splitlines():
            if words in line:
                return line
        time.sleep(0.2)
    mark(f'nothing said "{words}" in {seconds} s')
    return None


def away(since, name, watch_off=False):
    """Leaves the app during a rest, photographs both as it ends, and comes back."""
    line = said('phone', since, f'REST {name} ends', 90)
    if not line:
        return
    ends = float(line.split(' ends ')[1].split(',')[0])
    simctl('launch', devices()['phone'], 'com.apple.Preferences')
    mark(f'another app is in front, {ends - time.time():.1f} s before the rest ends')
    if watch_off:
        mark('the Watch is switched off')
        simctl('shutdown', devices()['watch'])
    time.sleep(max(0, ends + 1.2 - time.time()))
    photo(f'{name}-rest-over')
    time.sleep(6)
    simctl('launch', devices()['phone'], APPS['phone'])
    mark('Ironroad is in front again')


def app():
    """What was asked for, through the app as it ships."""
    find_papers()
    before = len(paper('watch'))
    launch('watch', 'route', 'mirror')
    said('watch', before, 'phase route done', 30)
    simctl('terminate', devices()['watch'], APPS['watch'], check=False)
    since = len(paper('phone'))
    mark('--- a lift, its app left during a rest, its link lost, and saved')
    launch('phone', 'app', 'mirror')
    # The system may open the app at the same moment, for a message of the Watch's, and then without our words.
    if not said('phone', since, 'opened for app', 8):
        launch('phone', 'app', 'mirror')
    if said('phone', since, 'PHOTO heart', 110):
        photo('heart')
        away(since, 'away')
        said('phone', since, 'phase app done', 150)
    since = len(paper('phone'))
    mark('--- a lift whose iPhone app is killed, and then its Watch switched off')
    pid = launch('phone', 'app-kill', 'mirror')
    if said('phone', since, 'KILL ME', 110):
        time.sleep(1)
        os.kill(pid, signal.SIGKILL)
        mark("the iPhone's app is killed")
        since = len(paper('phone'))
        said('phone', since, 'BY THE SYSTEM', 25)
        launch('phone', 'app-resume', 'mirror')
        away(since, 'watch-gone', watch_off=True)
        said('phone', since, 'phase app-resume done', 60)
    records()


def records():
    """The app's own trial records, as a player would send them."""
    for side, app in APPS.items():
        root = Path(json.loads(PAPERS.read_text())[side]).parent.parent
        for file in sorted(root.glob('Library/Application Support/Ironroad/Train/*trial record*.txt')):
            (OUT / f'record-{side}-{file.name.replace(" ", "-")}').write_text(file.read_text())


def count():
    """What the Watch has left, once it is on again."""
    simctl('boot', devices()['watch'], check=False)
    simctl('bootstatus', devices()['watch'], '-b', seconds=300)
    before = len(paper('watch'))
    launch('watch', 'count', 'mirror')
    said('watch', before, 'at the end', 40)


def read():
    lines = sorted(line for text in (paper('phone'), paper('watch'), MAC.read_text() if MAC.exists() else '') for line in text.splitlines() if line[:1].isdigit())
    if not lines:
        raise SystemExit('nothing was written')
    start = float(lines[0].split()[0])
    told = [f'{float(line.split(" ", 1)[0]) - start:8.1f}  {line.split(" ", 1)[1]}' for line in lines]
    for question in ('A1', 'A2', 'A3', 'A4', 'Q1', 'Q2', 'Q3', 'Q4', 'Q5', 'Q8'):
        print(f'== {question}')
        last, times = None, 0
        for line in told:
            if f' {question} ' not in line:
                continue
            # The same words every second are one line.
            words = line[10:]
            times = times + 1 if words == last else 0
            if times < 2:
                print(line)
            last = words
    (OUT / 'everything.txt').write_text('\n'.join(told) + '\n')
    print(f'== everything: {OUT / "everything.txt"}, {len(told)} lines')


def shut():
    for udid in filter(None, devices().values()):
        simctl('shutdown', udid, check=False)
    print({name: 'shut down' for name in NAMES.values()})


OUT.mkdir(parents=True, exist_ok=True)
began = time.time()
what = sys.argv[1:] or ['']
if what[0] == 'make': make()
elif what[0] == 'install' and len(what) == 2: install(what[1])
elif what[0] == 'health': health()
elif what[0] == 'app': app()
elif what[0] == 'count': count()
elif what[0] == 'runs': [phase(name, 'mirror', 200) for name in ('own-first', 'watch-first')]
elif what[0] == 'run' and what[1:] in (['mirror'], ['messages']): run(what[1])
elif what[0] == 'read': read()
elif what[0] == 'shut': shut()
else: sys.exit(__doc__)
print(f'{what[0]} took {(time.time() - began) / 60:.1f} minutes', file=sys.stderr)
