#!/usr/bin/env python3
"""The app's own tests, on simulators.

    python3 tools/scripts/app_check.py          # what a release waits for (minutes)
    python3 tools/scripts/app_check.py --full   # every test that a release leaves out as well (an hour or more)

A release waits only for the first: the iPhone and Watch unit tests that protect
a player's history or would stop a broken app, and the few screen tests in
SCREENS and FIRST_LAUNCH. Ollie set the limit on 23 December 2026: a release takes 20 minutes at
most. The unit tests that draw a page to read its words, its sizes or a rare
moment leave themselves out, each with its reason (ReleaseCheck in
app/tests/iOS/PhoneWorkoutPresentationTests.swift), and the other screen tests
drive the app by hand one after another. The full run has them all, and the scans
of the code that the package tests leave out. It comes after a change or a release
and never in front of one, and a failure there is fixed in the next build. Nothing
starts it by itself, so it leaves word for the next release (full_check.py).

The tests use an iPhone and a Watch simulator of their own, made here the first
time, so they never open one that is signed in to the live server. The full run
opens the app on an iPad as well.

IRONROAD_APP_CHECK_BUILD names another folder for the compiled apps. On the Mac with
the 1 TB drive they go to INTERNAL_BUILD without being asked (see TESTS_HANG_ON). The
folder may be deleted between releases; the next one then compiles everything again.

IRONROAD_APP_CHECK_FOLLOWS names the folder of a release run that stopped, when this is its
second try: what that run showed, and nothing has touched since, is left out. See
app_check_follows.py. Without it a release has its whole check.
"""

import argparse
import contextlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

import app_check_follows
from slow_mac import time_limit
import full_check

ROOT = Path(__file__).resolve().parents[2]
PHONE_NAME = 'Ironroad release check'
PHONE_MODEL = 'iPhone 17 Pro'
WATCH_NAME = 'Ironroad release check Watch'
WATCH_MODEL = 'Apple Watch Series 11 (46mm)'
PAD_NAME = 'Ironroad release check iPad'
PAD_MODEL = 'iPad Pro 11-inch (M5)'
# What the operator can set. A release hands these on to this check alone.
SETTINGS = ('IRONROAD_PHONE_SIMULATOR', 'IRONROAD_WATCH_SIMULATOR', 'IRONROAD_PAD_SIMULATOR',
            'IRONROAD_APP_CHECK_BUILD', 'IRONROAD_SLOW_MAC', app_check_follows.SETTING)
# For one simulator to start or answer. A hot Mac runs at a fifth of its speed or less.
SIMULATOR_SECONDS = 600
# On the Mac with this drive, an app that a test starts hangs when it opens a file on it.
TESTS_HANG_ON = Path('/Volumes/1TB_SSD_Storage')
# Where they go instead. On 27 December 2026 a release stopped because nobody had said so.
INTERNAL_BUILD = Path.home() / 'Library/Caches/ironroad-app-check'
# Both compiled apps come to about 4 GiB, and a Mac's own disk must not fill up.
# Less is asked for once they are there, because the next build writes over them.
MINIMUM_FREE, MINIMUM_FREE_AGAIN = 10, 6
# Two simulators come to 5 to 8 GiB, on the Mac's own disk wherever the apps are.
MINIMUM_FREE_FOR_SIMULATORS = 15
APP = 'uk.co.ollie.ironroad'
JOURNEYS = 'IronroadUITests/IronroadJourneyTests/'
# What opens an iPad: tests that skip themselves on an iPhone. The others were written for one.
PAD_SCREENS = ('IronroadUITests/IronroadPadTests', 'IronroadUITests/IronroadTrainTests')
# Xcode hands a test every setting with this beginning, and takes the beginning off.
FOR_A_RELEASE = {'TEST_RUNNER_RELEASE_CHECK': '1'}
# The app opens for a new player, connects, moves between its screens and starts a fight.
SCREENS = (
    JOURNEYS + 'testFirstSignInAndSetUp',
    JOURNEYS + 'testTheMapAFightAndSettings',
)
# Goes before everything else, on a phone with nothing on it. The unit tests open the app hundreds of times and
# save made-up sign-ins where a real one would be, so after them no launch is a first one.
FIRST_LAUNCH = JOURNEYS + 'testANewInstallOpensOnTheWelcome'


class AppCheckError(Exception):
    pass


def simctl(*arguments):
    try:
        return subprocess.run(['xcrun', 'simctl', *arguments], check=True, text=True, capture_output=True,
                              stdin=subprocess.DEVNULL, timeout=time_limit(SIMULATOR_SECONDS)).stdout
    except subprocess.CalledProcessError as error:
        raise AppCheckError(f'simctl {arguments[0]} failed: {error.stderr.strip()}') from error
    except subprocess.TimeoutExpired as error:
        raise AppCheckError(f'simctl {arguments[0]} gave no answer in {error.timeout / 60:.0f} minutes.') from error


def find_simulator(listing, name):
    for devices in json.loads(listing)['devices'].values():
        for device in devices:
            if device.get('isAvailable') and name in (device.get('name'), device.get('udid')):
                return device['udid']
    return None


def simulators(simctl=simctl, environment=None, *, full=False):
    """The iPhone and Watch to test on, and for the full run the iPad: named in the
    environment, or found, or made."""
    environment = os.environ if environment is None else environment
    listing = simctl('list', 'devices', 'available', '--json')
    chosen = []
    for setting, name, model in (('IRONROAD_PHONE_SIMULATOR', PHONE_NAME, PHONE_MODEL),
                                 ('IRONROAD_WATCH_SIMULATOR', WATCH_NAME, WATCH_MODEL),
                                 ('IRONROAD_PAD_SIMULATOR', PAD_NAME, PAD_MODEL))[:3 if full else 2]:
        wanted = environment.get(setting)
        found = find_simulator(listing, wanted or name)
        if wanted and not found:
            raise AppCheckError(f'There is no simulator called {wanted!r}, which {setting} names.')
        try:
            if not found:
                check_room(Path.home(), MINIMUM_FREE_FOR_SIMULATORS, 'a new simulator')
                found = simctl('create', name, model).strip()
            chosen.append(found)
        except AppCheckError as error:
            raise AppCheckError(f'{error} {setting} can name another one.') from error
    return tuple(chosen)


@contextlib.contextmanager
def running(simulator, simctl=simctl):
    """Starts a simulator for its tests, and stops it afterwards unless it was on before.
    Xcode would start it too, but gives it 60 seconds and no more, too few on a hot Mac."""
    was_on = find_simulator(simctl('list', 'devices', 'booted', '--json'), simulator)
    simctl('bootstatus', simulator, '-b')
    try:
        yield
    finally:
        if not was_on:
            with contextlib.suppress(AppCheckError):
                simctl('shutdown', simulator)


def as_new(simulator, simctl=simctl):
    """Takes Ironroad and every saved key off this check's own iPhone, so that the next launch is a first one.
    Answers what tells testANewInstallOpensOnTheWelcome so: without it that test is skipped. One that somebody
    named may be signed in, and stays as it is."""
    if os.environ.get('IRONROAD_PHONE_SIMULATOR'):
        why = 'the simulator is not this check\'s own'
    elif (ROOT / 'Secrets/worlds.json').exists():
        why = 'an app built here connects itself to a real server'
    else:
        simctl('uninstall', simulator, APP)  # Quiet when it was never there.
        simctl('keychain', simulator, 'reset')
        return {'TEST_RUNNER_NEW_PHONE': '1'}
    print(f'App check: a first launch is not tried, because {why}.', flush=True)
    return {}


def check_room(folder, needed, what):
    """Stops before `what` could fill the disk that `folder` is, or will be, on."""
    while not folder.exists():
        folder = folder.parent
    tenths = shutil.disk_usage(folder).free * 10 // 1024**3
    if tenths < needed * 10:
        raise AppCheckError(f'Only {tenths / 10} GiB free at {folder} for {what}; {needed} are needed.')


def test_command(scheme, platform, simulator, output, only, package_cache, build, result=None):
    command = ['xcodebuild', '-project', 'app/Ironroad.xcodeproj', '-scheme', scheme,
               '-configuration', 'Debug',
               '-destination', f'platform={platform} Simulator,id={simulator}', '-destination-timeout', '120',
               '-derivedDataPath', str(build or output / 'DerivedData'),
               '-clonedSourcePackagesDirPath', str(output / 'packages'),
               '-resultBundlePath', str(output / f'{result or scheme}.xcresult'),
               '-disableAutomaticPackageResolution', '-onlyUsePackageVersionsFromResolvedFile',
               '-parallel-testing-enabled', 'NO', '-collect-test-diagnostics', 'never',
               'COMPILER_INDEX_STORE_ENABLE=NO']
    if package_cache:
        command += ['-packageCachePath', str(package_cache)]
    return command + [f'-only-testing:{name}' for name in only] + ['test']


def commands(phone, watch, output, *, pad=None, full=False, package_cache=None, build=None):
    """One command for each device, so each app is built once: the iPad opens the
    iPhone's build."""
    phone_tests = ['IronroadTests', 'IronroadUITests'] if full else ['IronroadTests', *SCREENS]
    result = [
        ('iPhone', test_command('Ironroad', 'iOS', phone, output, phone_tests, package_cache, build)),
        ('Watch', test_command('IronroadWatch', 'watchOS', watch, output, ['IronroadWatchTests'], package_cache,
                               build)),
    ]
    if pad:
        result.insert(1, ('iPad', test_command('Ironroad', 'iOS', pad, output, PAD_SCREENS, package_cache, build,
                                               'IronroadPad')))
    if full:
        result.append(('Watch screens', test_command('IronroadWatchUIAcceptance', 'watchOS', watch, output,
                                                     ['IronroadWatchUITests'], package_cache, build)))
    return result


def first_launch(phone, output, *, package_cache=None, build=None):
    return test_command('Ironroad', 'iOS', phone, output, [FIRST_LAUNCH], package_cache, build, 'IronroadNew')


def fresh_output(root):
    """A folder of this run's own: xcodebuild refuses to write over a result. Compiled
    output is shared by the runs of one checkout, so the second is much quicker."""
    root.mkdir(parents=True, exist_ok=True)
    for name in ('Ironroad', 'IronroadNew', 'IronroadPad', 'IronroadWatch', 'IronroadWatchUIAcceptance'):
        result = root / f'{name}.xcresult'
        if result.exists():
            number = 1
            while (root / f'{name}-{number}.xcresult').exists():
                number += 1
            result.rename(root / f'{name}-{number}.xcresult')
    return root


def scans():
    """The scans of the code. A release leaves the ones for looks out, and they run once before it begins."""
    started = time.monotonic()
    code = subprocess.run([ROOT / 'tools/scripts/test.sh', '--filter', 'Scan|Register'], cwd=ROOT, stdin=subprocess.DEVNULL).returncode
    minutes = (time.monotonic() - started) / 60
    print(f'App check, scans of the code: {"passed" if code == 0 else "FAILED"} in {minutes:.1f} minutes.', flush=True)
    return code == 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('--full', action='store_true', help='the tests that a release leaves out as well; never in front of one')
    parser.add_argument('--output', type=Path, default=ROOT / '.build/app-check',
                        help='builds and results; a release gives its own run folder')
    parser.add_argument('--package-cache', type=Path, help='shared package downloads')
    options = parser.parse_args(argv)
    if not options.output.is_absolute():
        parser.error('--output takes an absolute path.')
    build = os.environ.get('IRONROAD_APP_CHECK_BUILD')
    if build and not Path(build).is_absolute():
        parser.error('IRONROAD_APP_CHECK_BUILD takes an absolute path.')
    try:
        if not build and options.output.is_relative_to(TESTS_HANG_ON):
            build = INTERNAL_BUILD
        apps = Path(build) if build else options.output / 'DerivedData'
        if apps.is_relative_to(TESTS_HANG_ON):
            raise AppCheckError(f'The tests would hang with the compiled apps on {TESTS_HANG_ON}. '
                                'IRONROAD_APP_CHECK_BUILD must name a folder on another disk.')
        check_room(apps, MINIMUM_FREE_AGAIN if (apps / 'Build').exists() else MINIMUM_FREE, 'the compiled apps')
        tested = full_check.where(ROOT) if options.full else None
        phone, watch, *pads = simulators(full=options.full)
        pad = pads[0] if pads else None
        # Before this run's results take the place of an earlier try's: a resumed run may follow itself.
        follows = None if options.full else app_check_follows.plan(
            os.environ.get(app_check_follows.SETTING), ROOT, SCREENS)
        output = fresh_output(options.output)
        app_check_follows.keep_record(output, follows)
        left_out = (follows or {}).get('leftOut', {})
        failed = []

        def run(name, command, told={}):
            started = time.monotonic()
            told = {**({} if options.full else FOR_A_RELEASE), **told}
            code = subprocess.run(command, cwd=ROOT, stdin=subprocess.DEVNULL, env={**os.environ, **told}).returncode
            minutes = (time.monotonic() - started) / 60
            print(f'App check, {name}: {"passed" if code == 0 else "FAILED"} in {minutes:.1f} minutes.', flush=True)
            if code:
                # What comes next is still tested, so that one try names every fault.
                failed.append(name)

        places = {'package_cache': options.package_cache, 'build': Path(build) if build else None}
        for name, command in commands(phone, watch, output, pad=pad, full=options.full, **places):
            with running({'iPhone': phone, 'iPad': pad}.get(name, watch)):
                if name == 'iPhone' and (told := as_new(phone)):
                    run('a new iPhone', first_launch(phone, output, **places), told)
                    as_new(phone)
                run(name, app_check_follows.without(command, left_out.get(name, ())))
        if options.full:
            if not scans():
                failed.append('scans of the code')
            full_check.remember(ROOT, tested, failed)
        if failed:
            raise AppCheckError(f'{", ".join(failed)} tests failed. Results: {output}')
        return 0
    except (AppCheckError, OSError, ValueError, subprocess.SubprocessError) as error:
        print('App check:', error, file=sys.stderr)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
