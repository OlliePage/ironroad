#!/usr/bin/env python3
"""Prepare an audited TestFlight export, or explicitly upload it with API-key auth.

Run without arguments and enter a new build number checked in App Store Connect.
All relocatable output stays on the approved SSD. Xcode account signing may
contact Apple. The explicit upload mode uses an existing private API key.
"""
import argparse
import fnmatch
import hashlib
import json
from contextlib import redirect_stderr, redirect_stdout
from datetime import datetime, timezone
import os
from pathlib import Path
import plistlib
import re
import shutil
import shlex
import tempfile
import subprocess
import sys
import threading
import uuid

from approved_ssd import approved_volume
from update_apps import UpdateError, RunOutput, atomic_json, command, raw_output, command_diagnostics, run_concurrently
from release_progress import Progress
from slow_mac import time_limit
from release_version import VersionError, release_number

ROOT = Path(__file__).resolve().parents[2]
VOLUME, VOLUME_UUID = approved_volume()
RUNS = VOLUME / 'MacOffload/Development/Scratch/ironroad/testflight/runs'
# SwiftPM's download cache is the one thing a release keeps between runs. The release lock means
# only one release uses it at a time; clones and DerivedData stay private to each run.
PACKAGE_CACHE = VOLUME / 'MacOffload/Development/Cache/ironroad-release-swiftpm'
# Xcode can reserve 37 GiB for fixed CAS even with compile-cache flags disabled.
MINIMUM_FREE = 60 * 1024**3
TEAM = '4YXXQUP56L'
MAIN_ID = 'uk.co.ollie.ironroad'
APP_GROUP = 'group.uk.co.ollie.ironroad.widgets'
BUNDLES = {
    '': MAIN_ID,
    'PlugIns/IronroadSkillsWidget.appex': MAIN_ID + '.skillswidget',
    'PlugIns/IronroadNotificationService.appex': MAIN_ID + '.notification-service',
    'PlugIns/IronroadNotificationContent.appex': MAIN_ID + '.notification-content',
    'Watch/Ironroad.app': MAIN_ID + '.watch',
    'Watch/Ironroad.app/PlugIns/IronroadComplications.appex': MAIN_ID + '.watch.complications',
}
# SHA-256 of the verified catalogue bytes at the production artwork origin.
WARDROBE_ORIGIN = b'https://olliepage.github.io/ironroad/wardrobe/'
WARDROBE_CATALOGUES = {
    '': '48504aae20609b3439c8b3bda6d0b7524df7af85981f0b3a7ed334b3dc3a1f5b',
    'Watch/Ironroad.app': '2f2efc8717ce38a8e6fc607a01e0bbf215bac1ac517ae38c481e19c1afdf715e',
}
# Only a developer build uses these; app/project.yml leaves them out of a Release build.
DEVELOPER_FOLDERS = ('Bakes', 'DemoFixtures')
DEVELOPER_FILES = ('AvatarProof*', 'forecast-20*.json')
# What a key looks like: its name, a few bytes that are quick to look for, and its whole shape.
# The app says "IRONROAD1." and "irk1_" itself, so only something long enough to be a key counts.
KEY_SHAPES = (
    ('a setup code', b'IRONROAD1.', rb'IRONROAD1\.[A-Za-z0-9_-]{40,}'),
    ("a player's own key", b'irk1_', rb'irk1_[A-Za-z0-9_-]{16,}'),
    ('a private key', b'PRIVATE KEY-----', rb'-----BEGIN [A-Z ]*PRIVATE KEY-----\s+[A-Za-z0-9+/]{40,}'),
    ('a Fly token', b'FlyV1 ', rb'FlyV1 [A-Za-z0-9+/=_,-]{20,}'),
    ('a Fly token', b'fm2_', rb'fm2_[A-Za-z0-9+/=_-]{20,}'),
    ("the server's keys", b'Key"', rb'"(?:readKey|appWriteKey|notificationWriteKey|watchKey)"\s*:\s*"[^"]+"'),
)


def build_number(value):
    if not re.fullmatch(r'[1-9][0-9]{0,3}', value):
        raise UpdateError('Use a new integer build number between 1 and 9999, checked against App Store Connect.')
    return value


def captured_command(arguments, *, timeout):
    """Keep machine-readable stdout separate, with retained diagnostic output."""
    arguments = list(map(str, arguments))
    raw_output('+ ' + shlex.join(arguments) + '\n')
    out = err = b''
    try:
        # A run's TMPDIR is external. Before run creation these small, anonymous
        # files use the OS temporary location and are closed on every exit path.
        with tempfile.TemporaryFile(dir=os.environ.get('TMPDIR')) as stdout, tempfile.TemporaryFile(dir=os.environ.get('TMPDIR')) as stderr:
            try:
                result = subprocess.run(arguments, stdout=stdout, stderr=stderr, timeout=time_limit(timeout), check=True)
                result.check_returncode()
            finally:
                stdout.seek(0); stderr.seek(0)
                out, err = stdout.read(), stderr.read()
                raw_output(out.decode(errors='replace'))
                raw_output(err.decode(errors='replace'))
        return out
    except (OSError, subprocess.SubprocessError) as error:
        detail = (err or out).decode(errors='replace')
        first = next((line for line in detail.splitlines() if re.search(r'\b(error|fatal|failed|failure)\b', line, re.I)), None)
        if getattr(sys.stdout, 'log', None) is None:
            with redirect_stdout(sys.stderr):
                command_diagnostics(arguments, detail, first, lines=11)
        else:
            command_diagnostics(arguments, detail, first, lines=11)
        raise UpdateError(f'{Path(arguments[0]).name} could not finish; see the diagnostics above.') from error


def volume_info():
    return plistlib.loads(captured_command(['diskutil', 'info', '-plist', VOLUME], timeout=15))


def check_storage(minimum_free=MINIMUM_FREE):
    if not VOLUME.is_mount():
        raise UpdateError('Approved external SSD is not mounted; no internal fallback.')
    info = volume_info()
    if (info.get('VolumeUUID') != VOLUME_UUID or info.get('MountPoint') != str(VOLUME)
            or not info.get('Writable')):
        raise UpdateError('External SSD identity or writability differs; stopping.')
    if not RUNS.resolve().is_relative_to(VOLUME.resolve()):
        raise UpdateError('TestFlight output resolves outside the approved SSD.')
    if shutil.disk_usage('/').free < 30 * 1024**3:
        print("Warning: this Mac's own disk has under 30 GiB free. Only the app check may compile on it.")
    if shutil.disk_usage(VOLUME).free < minimum_free:
        raise UpdateError('Insufficient external space for TestFlight (60 GiB required for native preparation).')


def export_options(for_friends=False):
    # Apple never lets an internal-only build out to a tester outside the team, so an ordinary
    # release cannot reach a friend by mistake.
    return dict(method='app-store-connect', destination='export', signingStyle='automatic',
                teamID=TEAM, testFlightInternalTestingOnly=not for_friends,
                manageAppVersionAndBuildNumber=False, uploadSymbols=True)


def archive_command(run, revision, number, version):
    return ['xcodebuild', '-project', 'app/Ironroad.xcodeproj', '-scheme', 'Ironroad',
            '-configuration', 'Release', '-destination', 'generic/platform=iOS',
            '-archivePath', str(run / 'Ironroad.xcarchive'),
            '-derivedDataPath', str(run / 'DerivedData'),
            '-clonedSourcePackagesDirPath', str(run / 'packages'),
            '-packageCachePath', str(PACKAGE_CACHE),
            '-disableAutomaticPackageResolution', '-onlyUsePackageVersionsFromResolvedFile',
            '-allowProvisioningUpdates', 'COMPILATION_CACHE_ENABLE_CACHING=NO',
            'SWIFT_ENABLE_COMPILE_CACHE=NO', 'CLANG_ENABLE_COMPILE_CACHE=NO',
            'SWIFT_ENABLE_EXPLICIT_MODULES=NO', 'COMPILER_INDEX_STORE_ENABLE=NO',
            'CLANG_MODULE_CACHE_PATH=' + str(run / 'module-cache'),
            'SWIFT_MODULE_CACHE_PATH=' + str(run / 'module-cache'),
            'MARKETING_VERSION=' + version,
            'CURRENT_PROJECT_VERSION=' + number, 'IRONROAD_SOURCE_REVISION=' + revision, 'archive']


def signed_entitlements(bundle):
    # Strict verification covers every executable's code resources, including nested frameworks.
    captured_command(['codesign', '--verify', '--deep', '--strict', bundle], timeout=60)
    return plistlib.loads(captured_command(['codesign', '--display', '--entitlements', ':-', bundle], timeout=30))


def refuse_keys(app):
    """Whoever holds the app holds what is in it, so no file of it may hold a key. Says which file
    and what kind, and never the key."""
    for path in sorted(app.rglob('*')):
        if not path.is_file() or path.is_symlink():
            continue
        data = path.read_bytes()
        for name, sign, shape in KEY_SHAPES:
            if sign in data and re.search(shape, data):
                raise UpdateError(f'App contains {name}: {path.relative_to(app)}')


def require_privacy_policy(info):
    """Apple wants the policy at a public address for a build outside the team."""
    if not re.fullmatch(r'https://[^\s/]+\.[^\s]+', str(info.get('IronroadPrivacyPolicy') or '').strip()):
        raise UpdateError('Friends can have no build until the privacy policy is public: publish it, and put its '
                          'address in app/project.yml at IronroadPrivacyPolicy.')


def check_source(source, for_friends=False):
    """Before the archive, in under a second: what `audit` would otherwise refuse after it.

    Xcode copies every file on a target's lists but those that EXCLUDED_SOURCE_FILE_NAMES names."""
    project = source / 'app/Ironroad.xcodeproj/project.pbxproj'
    read = subprocess.run(['plutil', '-convert', 'json', '-o', '-', project], capture_output=True)
    if read.returncode:
        raise UpdateError('Could not read the Xcode project: ' + str(project))
    objects = json.loads(read.stdout)['objects']
    def matches(name, patterns):
        return any(fnmatch.fnmatchcase(name, pattern) for pattern in patterns)
    for target in objects.values():
        if target['isa'] != 'PBXNativeTarget' or '.bundle.' in target['productType']:
            continue
        release = next(objects[each] for each in objects[target['buildConfigurationList']]['buildConfigurations']
                       if objects[each]['name'] == 'Release')
        left_out = release['buildSettings'].get('EXCLUDED_SOURCE_FILE_NAMES', '').split()
        for phase in (objects[each] for each in target['buildPhases']):
            if phase['isa'] not in ('PBXResourcesBuildPhase', 'PBXCopyFilesBuildPhase'):
                continue
            for item in phase['files']:
                name = Path(objects.get(objects[item].get('fileRef'), {}).get('path', '')).name
                if matches(name, DEVELOPER_FILES + DEVELOPER_FOLDERS) and not matches(name, left_out):
                    raise UpdateError(f"A release would carry {name} in {target['name']}, which only a developer build "
                                      'uses. Name it in app/project.yml at EXCLUDED_SOURCE_FILE_NAMES.')
    if for_friends:
        require_privacy_policy(plistlib.loads((source / 'app/sources/iOS/Info.plist').read_bytes()))


# Apple refuses a Watch app of more than 75 MB, and only says so after the upload (error 90389). For build
# 3672 Apple counted 112 MB, and so does `watch_size`. This stops just short of the limit.
WATCH_LIMIT = 74_000_000


def largest_slice(path):
    """The size of a program for one kind of Watch: Apple sends each Watch only its own."""
    data = path.read_bytes()
    if data[:4] != b'\xca\xfe\xba\xbe':
        return len(data)
    count = int.from_bytes(data[4:8], 'big')
    return max(int.from_bytes(data[8 + 20 * each + 12:8 + 20 * each + 16], 'big') for each in range(count))


def watch_size(watch):
    """What the Watch app comes to on a Watch, after Apple has taken out what that Watch does not use."""
    total = 0
    for path in watch.rglob('*'):
        if path.is_symlink() or not path.is_file():
            continue
        if path.name == 'Assets.car':
            with tempfile.TemporaryDirectory() as folder:
                thinned = Path(folder) / 'Assets.car'
                subprocess.run(['xcrun', 'assetutil', '--idiom', 'watch', '--scale', '2', '-o', thinned, path],
                               check=True, capture_output=True, timeout=120)
                total += thinned.stat().st_size
        else:
            total += largest_slice(path)
    return total


def refuse_large_watch(app, measure=watch_size):
    size = measure(app / 'Watch/Ironroad.app')
    if size > WATCH_LIMIT:
        raise UpdateError(f'The Watch app is {size / 1e6:.0f} MB and Apple takes no more than 75. '
                          'Take out pictures that only the iPhone shows, or make the Watch smaller copies.')


def audit_wardrobe(app):
    for relative, pinned_digest in WARDROBE_CATALOGUES.items():
        bundle = app / relative
        label = 'Watch' if relative else 'iPhone and iPad'

        def resource(path):
            file = bundle / path
            if file.is_symlink() or not file.is_file():
                raise UpdateError(f'{label} wardrobe is missing a regular file at {path}.')
            return file.read_bytes()

        if resource('wardrobe-origin.txt') != WARDROBE_ORIGIN:
            raise UpdateError(f'{label} wardrobe origin differs from the verified release origin.')
        catalogue = resource('wardrobe.json')
        if hashlib.sha256(catalogue).hexdigest() != pinned_digest:
            raise UpdateError(f'{label} wardrobe catalogue differs from the verified release catalogue.')
        index = json.loads(catalogue)
        body = bundle / 'own-body'
        if body.is_symlink() or not body.is_dir():
            raise UpdateError(f'{label} wardrobe is missing its own-body directory.')
        if hashlib.sha256(resource('own-body/book.json')).hexdigest() != index['bookSHA256']:
            raise UpdateError(f'{label} wardrobe book differs from its catalogue.')
        layers = {path: record for path, record in index['files'].items() if 'item' not in record}
        expected = layers.keys() | {'book.json'}
        actual = {path.relative_to(body).as_posix() for path in body.rglob('*')
                  if path.is_symlink() or not path.is_dir()}
        if missing := expected - actual:
            raise UpdateError(f'{label} wardrobe is missing a local layer: {min(missing)}.')
        if extra := actual - expected:
            raise UpdateError(f'{label} wardrobe contains an unexpected local layer: {min(extra)}.')
        for path, record in layers.items():
            data = resource(f'own-body/{path}')
            if len(data) != record['bytes'] or hashlib.sha256(data).hexdigest() != record['sha256']:
                raise UpdateError(f'{label} wardrobe local layer differs from its catalogue: {path}.')


def audit(app, revision, number, *, distribution=False, signed=signed_entitlements, for_friends=False,
          expected_version=None):
    if any(path.name == 'BundledWorlds.json' or path.name.startswith('.env')
           or path.suffix.lower() in {'.p8', '.p12', '.pfx', '.key', '.xctest'}
           for path in app.rglob('*')):
        raise UpdateError('App contains bundled credentials or a test host.')
    for folder in DEVELOPER_FOLDERS:
        if (app / folder).exists():
            raise UpdateError(f'App contains {folder}, which only a developer build uses.')
    for pattern in DEVELOPER_FILES:
        for path in app.rglob(pattern):
            raise UpdateError(f'App contains {path.relative_to(app)}, which only a developer build uses.')
    refuse_keys(app)
    actual = {str(path.relative_to(app)) for pattern in ('*.app', '*.appex') for path in app.rglob(pattern)}
    if actual != set(BUNDLES) - {''}:
        raise UpdateError('Embedded app/extension inventory differs from the six expected bundles.')
    version, records = None, []
    for relative, identifier in BUNDLES.items():
        bundle = app / relative
        try:
            info = plistlib.loads((bundle / 'Info.plist').read_bytes())
        except (OSError, ValueError) as error:
            raise UpdateError('Missing or invalid bundle metadata: ' + relative) from error
        if info.get('CFBundleIdentifier') != identifier or info.get('CFBundleVersion') != number:
            raise UpdateError('Identity/build mismatch: ' + identifier)
        if version is None:
            version = info.get('CFBundleShortVersionString')
        if not isinstance(version, str) or not version or info.get('CFBundleShortVersionString') != version:
            raise UpdateError('Marketing versions differ between bundles.')
        if expected_version is not None and version != expected_version:
            raise UpdateError(f'The app says version {version}, but this release is {expected_version}.')
        if relative in ('', 'Watch/Ironroad.app'):
            if info.get('ITSAppUsesNonExemptEncryption') is not False:
                raise UpdateError('Missing exempt-encryption metadata: ' + identifier)
            if info.get('IronroadSourceRevision') != revision or info.get('IronroadAPSEnvironment') != 'production':
                raise UpdateError('Release source/push metadata mismatch: ' + identifier)
        if relative == '' and info.get('NSSupportsLiveActivities') is not True:
            raise UpdateError('Lock Screen panel is not switched on in the app: NSSupportsLiveActivities is missing.')
        if relative == 'Watch/Ironroad.app' and (info.get('WKCompanionAppBundleIdentifier') != MAIN_ID
                                                or info.get('WKApplication') is not True):
            raise UpdateError('Watch companion metadata differs.')
        # Without it a lift on the wrist goes to sleep. Apple refuses it on an iPhone (error 90112).
        keeps_awake = [key for key in ('WKBackgroundModes', 'UIBackgroundModes') if 'workout-processing' in info.get(key, [])]
        if relative == 'Watch/Ironroad.app' and keeps_awake != ['WKBackgroundModes']:
            raise UpdateError('Watch workouts are not switched on in the app.')
        # Without both, a run on the wrist has no route once the wrist is down.
        if relative == 'Watch/Ironroad.app' and (not str(info.get('NSLocationWhenInUseUsageDescription') or '').strip()
                                                or 'location' not in (info.get('UIBackgroundModes') or [])):
            raise UpdateError('A run\'s route is not switched on in the Watch app: location.')
        # Apple asks for it of an app that taps the wrist during a workout.
        if relative == 'Watch/Ironroad.app' and 'audio' not in (info.get('UIBackgroundModes') or []):
            raise UpdateError('Taps with the wrist down are not switched on in the Watch app: audio.')
        if not relative.startswith('Watch/') and keeps_awake:
            raise UpdateError('Only a Watch app may have workout-processing: ' + identifier)
        if not relative.startswith('Watch/') and info.get('UIDeviceFamily') != [1, 2]:
            raise UpdateError('Not built for both iPhone and iPad: ' + identifier)
        if identifier in (MAIN_ID, MAIN_ID + '.watch'):
            for key in ('NSHealthShareUsageDescription', 'NSHealthUpdateUsageDescription'):
                if not isinstance(info.get(key), str) or not info[key].strip():
                    raise UpdateError(f'Missing Health purpose string: {identifier} {key}')
        if identifier == MAIN_ID:
            if for_friends:
                require_privacy_policy(info)
            if any(words in info['NSHealthUpdateUsageDescription'] for words in ('only reads', 'never changes your records')):
                raise UpdateError('The Health purpose string says Ironroad only reads, and it saves lifts and runs.')
            if not str(info.get('NSLocationWhenInUseUsageDescription') or '').strip():
                raise UpdateError('Missing location purpose string: NSLocationWhenInUseUsageDescription')
            modes = info.get('UIBackgroundModes') or []
            # Without it a run stops being measured when the iPhone locks.
            if 'location' not in modes:
                raise UpdateError('Background mode missing: location')
            # Without the words the app is ended the moment it asks. Without the first mode a row on a
            # machine stops being measured when the iPhone locks, and without the second a pocketed iPhone is not found.
            if not str(info.get('NSBluetoothAlwaysUsageDescription') or '').strip():
                raise UpdateError('Missing Bluetooth purpose string: NSBluetoothAlwaysUsageDescription')
            # The same of the first treadmill run that is measured by steps.
            if not str(info.get('NSMotionUsageDescription') or '').strip():
                raise UpdateError('Missing motion purpose string: NSMotionUsageDescription')
            for mode in ('bluetooth-central', 'bluetooth-peripheral'):
                if mode not in modes:
                    raise UpdateError('Background mode missing: ' + mode)
            if 'workout-processing' in modes:
                raise UpdateError('workout-processing is a background mode of the Watch alone.')
        ent = signed(bundle)
        if (ent.get('application-identifier') != TEAM + '.' + identifier
                or ent.get('com.apple.developer.team-identifier') != TEAM):
            raise UpdateError('Signing team/application prefix differs: ' + identifier)
        if distribution and ent.get('get-task-allow') is not False:
            raise UpdateError('Export is not distribution-signed: ' + identifier)
        if distribution and relative in ('', 'Watch/Ironroad.app') and ent.get('aps-environment') != 'production':
            raise UpdateError('Exported push environment is not production: ' + identifier)
        if identifier in (MAIN_ID, MAIN_ID + '.watch') and ent.get('com.apple.developer.healthkit') is not True:
            raise UpdateError('HealthKit capability missing: ' + identifier)
        if identifier == MAIN_ID and ent.get('com.apple.developer.healthkit.background-delivery') is not True:
            raise UpdateError('Phone HealthKit background delivery missing.')
        if identifier in (MAIN_ID, MAIN_ID + '.watch') and ent.get('com.apple.developer.applesignin') != ['Default']:
            raise UpdateError('Sign in with Apple capability missing: ' + identifier)
        if identifier in (MAIN_ID, MAIN_ID + '.skillswidget') and APP_GROUP not in ent.get('com.apple.security.application-groups', []):
            raise UpdateError('Widget app group missing: ' + identifier)
        if identifier in (MAIN_ID + '.watch', MAIN_ID + '.watch.complications'):
            if TEAM + '.' + MAIN_ID + '.watch.complications' not in ent.get('keychain-access-groups', []):
                raise UpdateError('Watch shared Keychain group missing: ' + identifier)
        records.append(identifier)
    refuse_large_watch(app)
    audit_wardrobe(app)
    return dict(version=version, buildNumber=number, revision=revision,
                bundles=records, productionPushVerified=distribution, forFriends=for_friends)


def logged_command(arguments, **kwargs):
    kwargs.setdefault('diagnostics_lines', 11)
    return command(arguments, **kwargs)


def storage_snapshot(run):
    return dict(externalFreeBytes=shutil.disk_usage(run).free,
                internalFreeBytes=shutil.disk_usage('/').free)


def prepare(run, number, execute=logged_command, inspect=audit, *, gate=None, resume=False,
            for_friends=False, choose_version=None):
    """Only local export. Every externally signed product is audited after export.

    `gate(source, revision, cancel)` is the release test gate. It runs beside the archive build and
    is joined before anything is audited or exported; if it fails the archive is discarded.

    `choose_version(source)` gives the app's version from What's new in the merged source."""
    prior = {}
    if resume:
        prior = json.loads((run / 'receipt.json').read_text())
        shutil.copyfile(run / 'receipt.json', run / 'receipt-before-resume.json')
    receipt = dict(phase='starting', buildNumber=prior.get('buildNumber', number), uploadPerformed=False, directory=str(run),
                   forFriends=for_friends, storageBefore=storage_snapshot(run))
    audience = dict(for_friends=True) if for_friends else {}
    if prior.get('version'):
        receipt['version'] = prior['version']
    if prior.get('revision'):
        receipt['revision'] = prior['revision']
    if prior.get('archiveSHA256'):
        receipt['archiveSHA256'] = prior['archiveSHA256']
    progress = Progress()
    current_stage = None
    labels = {'fetching': 'Checks: merged source', 'preparing': 'Checks: archive inputs',
              'fetching packages': 'Packages', 'archiving': 'Archive',
              'auditing archive': 'Verify archive', 'auditing preserved archive': 'Verify preserved archive',
              'exporting': 'Export', 'auditing export': 'Verify export'}
    def phase(value, **fields):
        nonlocal current_stage
        if current_stage is not None:
            current_stage.__exit__(*(sys.exc_info() if value == 'failed' else (None, None, None)))
            current_stage = None
        if value in labels:
            current_stage = progress.stage(labels[value])
            current_stage.__enter__()
        receipt.update(phase=value, **fields)
        atomic_json(run / 'receipt.json', receipt)
        if value == 'failed':
            print('TestFlight preparation stopped:', fields.get('failedPhase'), flush=True)
    try:
        source = run / 'source'
        if resume:
            revision = execute(['git', 'rev-parse', '--verify', 'HEAD'], cwd=source).strip()
            if prior.get('buildNumber') != number:
                raise UpdateError('Resume build number differs from the original run.')
            if revision != prior.get('revision') or execute(['git', 'status', '--porcelain'], cwd=source).strip():
                raise UpdateError('Resume source differs from the original clean checkout.')
        else:
            phase('fetching')
            execute(['git', 'fetch', 'origin', 'refs/heads/master:refs/remotes/origin/master'], cwd=ROOT)
            revision = execute(['git', 'rev-parse', '--verify', 'origin/master^{commit}'], cwd=ROOT).strip()
        if not re.fullmatch(r'[a-f0-9]{40}', revision):
            raise UpdateError('Could not resolve an exact merged source revision.')
        phase('preparing', revision=revision)
        if not resume:
            execute(['git', 'worktree', 'add', '--detach', source, revision], cwd=ROOT)
        if (source / 'Secrets').exists() or (source / '.env').exists():
            raise UpdateError('Clean archive source unexpectedly contains local credentials.')
        execute([source / 'tools/scripts/regenerate-project.sh', '--check'], cwd=source)
        check_source(source, for_friends)
        if not receipt.get('version') and not prior.get('archiveSHA256'):
            try:
                receipt['version'] = (choose_version or (lambda where: str(release_number(where))))(source)
            except VersionError as error:
                raise UpdateError(str(error)) from error
            print('App version:', receipt['version'], flush=True)
        # None only for an archive kept by a run from before versions were worked out here.
        audience['expected_version'] = receipt.get('version')
        for name in ('DerivedData', 'packages', 'module-cache'):
            (run / name).mkdir(exist_ok=resume)
        PACKAGE_CACHE.mkdir(parents=True, exist_ok=True)
        from testflight_upload import tree_digest, warm_swift_packages
        checkpoint = prior.get('archiveSHA256')
        # A checkpoint exists only after a complete audit. Keep it through
        # failed retries so a later resume cannot silently rebuild a changed archive.
        export_retry = bool(checkpoint)
        cancel = threading.Event()
        def tests():
            with progress.stage('Tests'):
                gate(source, revision, cancel)
        if export_retry:
            if tree_digest(run / 'Ironroad.xcarchive') != checkpoint:
                raise UpdateError('Resume archive differs from its verified checkpoint.')
            if gate is not None:
                tests()
            phase('auditing preserved archive')
        else:
            if gate is not None:
                phase('fetching packages')
                warm_swift_packages(source, run, execute, PACKAGE_CACHE)
            phase('archiving', testsBesideArchive=gate is not None)
            def build_archive():
                execute(archive_command(run, revision, number, receipt['version']), cwd=source, timeout=3600, build=True, cancel=cancel)
            try:
                run_concurrently(cancel, [build_archive] + ([tests] if gate is not None else []))
            except BaseException:
                # Nothing from an archive whose tests did not pass may reach export or upload.
                shutil.rmtree(run / 'Ironroad.xcarchive', ignore_errors=True)
                raise
            phase('auditing archive')
        app = run / 'Ironroad.xcarchive/Products/Applications/Ironroad.app'
        inspect(app, revision, number, **audience)
        if not export_retry:
            checkpoint = tree_digest(run / 'Ironroad.xcarchive')
        options = run / 'ExportOptions.plist'
        options.write_bytes(plistlib.dumps(export_options(for_friends)))
        phase('exporting', archiveSHA256=checkpoint)
        execute(['xcodebuild', '-exportArchive', '-archivePath', run / 'Ironroad.xcarchive',
                 '-exportPath', run / 'export', '-exportOptionsPlist', options,
                 '-allowProvisioningUpdates'], cwd=source, timeout=1800, build=True)
        ipas = list((run / 'export').glob('*.ipa'))
        if len(ipas) != 1:
            raise UpdateError('Expected exactly one exported IPA.')
        phase('auditing export')
        extracted = run / 'export-audit'
        execute(['ditto', '-x', '-k', ipas[0], extracted], cwd=source)
        apps = list((extracted / 'Payload').glob('*.app'))
        if len(apps) != 1:
            raise UpdateError('Expected exactly one exported phone app.')
        result = inspect(apps[0], revision, number, distribution=True, **audience)
        phase('prepared', audit=result, archive=str(run / 'Ironroad.xcarchive'), ipa=str(ipas[0]),
              nextAction='Owner uploads the same archive with Xcode Organizer: '
                         + ('App Store Connect, not Internal Only' if for_friends else 'TestFlight Internal Only')
                         + '; preserve version/build.')
    except BaseException as error:
        phase('failed', failedPhase=receipt.get('phase'), error=str(error))
        raise
    finally:
        try:
            receipt['storageAfter'] = storage_snapshot(run)
            receipt['outputBytes'] = sum(path.stat().st_size for path in run.rglob('*')
                                         if path.is_file() and not path.is_symlink())
            atomic_json(run / 'receipt.json', receipt)
        except OSError as error:
            print('Could not record final storage measurements:', error, file=sys.stderr)
    return receipt


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', nargs='?', choices=('prepare', 'upload', 'check-auth', 'trim'), default='prepare')
    parser.add_argument('--apply', action='store_true', help='trim: delete, instead of listing what would go')
    parser.add_argument('--resume', type=Path, help='Resume one uploader run; never retry an uncertain upload.')
    parser.add_argument('--processing-timeout', type=int, default=1800)
    parser.add_argument('--after-server', action='store_true',
                        help='upload: build and test now, but send nothing to Apple until this release\'s server is live')
    parser.add_argument('--skip-app-check', metavar='REASON',
                        help='upload: leave out the simulator tests, for a recorded reason such as a broken simulator')
    parser.add_argument('--for-friends', action='store_true',
                        help='prepare or upload: a build that Ollie may also give to friends. It is given to nobody here.')
    parser.add_argument('--build-number', help='New integer checked against App Store Connect; prompts by default.')
    args = parser.parse_args(argv)
    try:
        if args.apply and args.mode != 'trim':
            raise UpdateError('--apply is available only with trim.')
        if (args.after_server or args.skip_app_check is not None) and args.mode != 'upload':
            raise UpdateError('--after-server and --skip-app-check are available only with upload.')
        if args.skip_app_check is not None and not args.skip_app_check.strip():
            raise UpdateError('--skip-app-check needs a reason.')
        if args.for_friends and args.mode not in ('prepare', 'upload'):
            raise UpdateError('--for-friends is available only with prepare and upload.')
        if args.mode == 'trim':
            if args.build_number or args.resume:
                raise UpdateError('trim takes only --apply.')
            import testflight_upload
            return testflight_upload.trim(sys.modules[__name__], apply=args.apply)
        if args.mode == 'check-auth':
            if args.build_number or args.resume:
                raise UpdateError('check-auth does not accept a build number or resume run.')
            import testflight_upload
            return testflight_upload.check_auth(sys.modules[__name__])
        if args.mode == 'upload':
            if args.build_number or args.processing_timeout < 1:
                raise UpdateError('Upload selects a new build number automatically; timeout must be positive.')
            import testflight_upload
            return testflight_upload.main(sys.modules[__name__], args.resume, timeout=args.processing_timeout,
                                          after_server=args.after_server, skip_app_check=args.skip_app_check,
                                          for_friends=args.for_friends)
        if args.resume:
            raise UpdateError('--resume is available only with upload.')
        number = build_number(args.build_number or input('New App Store Connect build number: ').strip())
        check_storage()
        os.umask(0o077)
        run = RUNS / (datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ') + '-' + uuid.uuid4().hex[:8])
        run.mkdir(parents=True)
        temporary = run / 'tmp'; temporary.mkdir()
        # Process-scoped temporary storage; never changes machine configuration.
        os.environ['TMPDIR'] = str(temporary)
        print('Output:', run)
        print('Local archive/export only. Automatic signing may contact Apple through your Xcode account.')
        with (run / 'prepare.log').open('a', buffering=1) as log:
            with redirect_stdout(RunOutput(sys.stdout, log)), redirect_stderr(RunOutput(sys.stderr, log)):
                prepare(run, number, for_friends=args.for_friends)
        print('Prepared; not uploaded. Receipt:', run / 'receipt.json')
        return 0
    except (UpdateError, OSError, ValueError, subprocess.SubprocessError, EOFError) as error:
        print('TestFlight preparation:', error, file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print('TestFlight preparation interrupted; retained output is available for review.', file=sys.stderr)
        return 130


if __name__ == '__main__':
    raise SystemExit(main())
