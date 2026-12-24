#!/usr/bin/env python3
"""The app's own tests, on simulators.

    python3 scripts/app_check.py          # what a release waits for (minutes)
    python3 scripts/app_check.py --full   # every screen test as well (an hour or more)

A release waits only for the first: every iPhone and Watch unit test, and the
few screen tests in SCREENS. Ollie set the limit on 23 December 2026: a release
takes 20 minutes at most. The other screen tests drive the app by hand one after
another, so they run after a change or a release, never in front of one. A
failure there is fixed in the next build. No test is switched off.

The tests use an iPhone and a Watch simulator of their own, made here the first
time, so they never open one that is signed in to the live server.

IRONROAD_APP_CHECK_BUILD names another folder for the compiled apps. On one Mac
(23 December 2026) an app that a test had started hung when it opened a file on
an external drive, so the apps had to be on the internal one.
"""

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
PHONE_NAME = 'Ironroad release check'
PHONE_MODEL = 'iPhone 17 Pro'
WATCH_NAME = 'Ironroad release check Watch'
WATCH_MODEL = 'Apple Watch Series 11 (46mm)'
# What the operator can set. update_apps.command hands these on during a release.
SETTINGS = ('IRONROAD_PHONE_SIMULATOR', 'IRONROAD_WATCH_SIMULATOR', 'IRONROAD_APP_CHECK_BUILD')
# For one simulator to answer or start. A hot Mac runs at a fifth of its speed or less.
SIMULATOR_SECONDS = 600
# Both compiled apps come to about 4 GiB, and a Mac's own disk must not fill up.
MINIMUM_FREE = 10 * 1024**3
SMOKE = 'IronroadUITests/IronroadUISmokeTests/'
CLOSED_GATE = 'IronroadUITests/IronroadClosedGateTests/'
# The app opens, connects, moves between its screens and starts a fight.
SCREENS = (
    CLOSED_GATE + 'testAPlayersLaunchOpensHomeWithOneConnectButtonAndTheMapLocked',
    SMOKE + 'testOneSetupCodeConnectsInOnePaste',
    SMOKE + 'testPrimaryShellNavigation',
    SMOKE + 'testDemoFightShowsTheHandAndSwapsMapForBag',
)


class AppCheckError(Exception):
    pass


def simctl(*arguments):
    return subprocess.run(['xcrun', 'simctl', *arguments], check=True, text=True,
                          capture_output=True, stdin=subprocess.DEVNULL, timeout=SIMULATOR_SECONDS).stdout


def find_simulator(listing, name):
    for devices in json.loads(listing)['devices'].values():
        for device in devices:
            if device.get('isAvailable') and name in (device.get('name'), device.get('udid')):
                return device['udid']
    return None


def simulators(simctl=simctl, environment=None):
    """The iPhone and Watch to test on: named in the environment, or found, or made."""
    environment = os.environ if environment is None else environment
    listing = simctl('list', 'devices', 'available', '--json')
    chosen = []
    for setting, name, model in (('IRONROAD_PHONE_SIMULATOR', PHONE_NAME, PHONE_MODEL),
                                 ('IRONROAD_WATCH_SIMULATOR', WATCH_NAME, WATCH_MODEL)):
        wanted = environment.get(setting)
        found = find_simulator(listing, wanted or name)
        if wanted and not found:
            raise AppCheckError(f'There is no simulator called {wanted!r}, which {setting} names.')
        chosen.append(found or simctl('create', name, model).strip())
    return tuple(chosen)


def check_room(folder):
    """Stops before a build could fill the disk that `folder` is, or will be, on."""
    while not folder.exists():
        folder = folder.parent
    free = shutil.disk_usage(folder).free
    if free < MINIMUM_FREE:
        raise AppCheckError(f'Only {free / 1024**3:.0f} GiB free for the compiled apps at {folder}; '
                            f'{MINIMUM_FREE // 1024**3} are needed.')


def test_command(scheme, platform, simulator, output, only, package_cache, build):
    command = ['xcodebuild', '-project', 'Ironroad.xcodeproj', '-scheme', scheme,
               '-configuration', 'Debug',
               '-destination', f'platform={platform} Simulator,id={simulator}',
               '-destination-timeout', str(SIMULATOR_SECONDS),
               '-derivedDataPath', str(build or output / 'DerivedData'),
               '-clonedSourcePackagesDirPath', str(output / 'packages'),
               '-resultBundlePath', str(output / f'{scheme}.xcresult'),
               '-disableAutomaticPackageResolution', '-onlyUsePackageVersionsFromResolvedFile',
               '-parallel-testing-enabled', 'NO', 'COMPILER_INDEX_STORE_ENABLE=NO']
    if package_cache:
        command += ['-packageCachePath', str(package_cache)]
    return command + [f'-only-testing:{name}' for name in only] + ['test']


def commands(phone, watch, output, *, full=False, package_cache=None, build=None):
    """One command for each device, so each app is built once."""
    phone_tests = ['IronroadTests', 'IronroadUITests'] if full else ['IronroadTests', *SCREENS]
    result = [
        ('iPhone', test_command('Ironroad', 'iOS', phone, output, phone_tests, package_cache, build)),
        ('Watch', test_command('IronroadWatch', 'watchOS', watch, output, ['IronroadWatchTests'], package_cache,
                               build)),
    ]
    if full:
        result.append(('Watch screens', test_command('IronroadWatchUIAcceptance', 'watchOS', watch, output,
                                                     ['IronroadWatchUITests'], package_cache, build)))
    return result


def fresh_output(root):
    """A folder of this run's own: xcodebuild refuses to write over a result. Compiled
    output is shared by the runs of one checkout, so the second is much quicker."""
    root.mkdir(parents=True, exist_ok=True)
    for scheme in ('Ironroad', 'IronroadWatch', 'IronroadWatchUIAcceptance'):
        result = root / f'{scheme}.xcresult'
        if result.exists():
            number = 1
            while (root / f'{scheme}-{number}.xcresult').exists():
                number += 1
            result.rename(root / f'{scheme}-{number}.xcresult')
    return root


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('--full', action='store_true', help='every screen test as well; never in front of a release')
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
        check_room(Path(build) if build else options.output)
        phone, watch = simulators()
        output = fresh_output(options.output)
        failed = []
        for name, command in commands(phone, watch, output, full=options.full, package_cache=options.package_cache,
                                      build=Path(build) if build else None):
            started = time.monotonic()
            code = subprocess.run(command, cwd=ROOT, stdin=subprocess.DEVNULL).returncode
            minutes = (time.monotonic() - started) / 60
            print(f'App check, {name}: {"passed" if code == 0 else "FAILED"} in {minutes:.1f} minutes.', flush=True)
            if code:
                failed.append(name)
                if not options.full:
                    break
        if failed:
            raise AppCheckError(f'{", ".join(failed)} tests failed. Results: {output}')
        return 0
    except (AppCheckError, OSError, ValueError, subprocess.SubprocessError) as error:
        print('App check:', error, file=sys.stderr)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
