"""App Store Connect read-only API and guarded TestFlight upload orchestration."""
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path
import base64
from datetime import datetime, timezone
import hashlib
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

import update_push
import app_check_follows
from app_check import SETTINGS
import full_check
from release_progress import Progress
from release_version import next_version, release_number
from update_apps import Cancelled, UpdateError, atomic_json, now, run_concurrently, state_directory

API = 'https://api.appstoreconnect.apple.com/v1'


class UploadError(UpdateError):
    pass


class TemporaryConnectError(UploadError):
    """Apple's side failed (5xx, rate limit, dropped connection); the same read may succeed shortly."""


@dataclass(repr=False)
class Auth:
    key_id: str
    issuer_id: str
    key_path: Path

    def arguments(self):
        return ['-authenticationKeyPath', str(self.key_path), '-authenticationKeyID', self.key_id,
                '-authenticationKeyIssuerID', self.issuer_id]

    def token(self):
        return jwt(self.key_id, self.issuer_id, self.key_path)


def credentials(env=None, *, repo, config=None):
    env = os.environ if env is None else env
    config = Path(config or Path.home() / '.config/appstoreconnect/testflight.json')
    data = {}
    if config.exists():
        if stat.S_IMODE(config.stat().st_mode) & 0o077:
            raise UploadError('App Store Connect config must be private (mode 600).')
        data = json.loads(config.read_text())
    key_id = env.get('ASC_KEY_ID', data.get('key_id', ''))
    issuer = env.get('ASC_ISSUER_ID', data.get('issuer_id', ''))
    value = env.get('ASC_KEY_PATH', data.get('private_key_path', ''))
    if not re.fullmatch(r'[A-Z0-9]{10}', key_id) or not re.fullmatch(r'[a-fA-F0-9-]{36}', issuer) or not value:
        raise UploadError('Configure ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH or the private config file.')
    path = Path(value).expanduser().resolve()
    if path.is_relative_to(Path(repo).resolve()) or not path.is_file():
        raise UploadError('The API key must be a separate file outside the repository.')
    inside_git = subprocess.run(['git', '-C', str(path.parent), 'rev-parse', '--show-toplevel'], capture_output=True)
    if inside_git.returncode == 0 or stat.S_IMODE(path.stat().st_mode) & 0o077:
        raise UploadError('The API key must be outside Git and private (mode 600).')
    return Auth(key_id, issuer, path)


def raw_signature(der):
    # OpenSSL emits ASN.1 DER; JWS requires fixed-width unsigned P-256 R || S.
    if len(der) < 8 or der[0] != 0x30 or der[1] != len(der) - 2:
        raise UploadError('Invalid ES256 signature.')
    offset = 2
    result = b''
    for _ in range(2):
        if offset + 2 > len(der) or der[offset] != 2:
            raise UploadError('Invalid ES256 signature integer.')
        length = der[offset + 1]; offset += 2
        integer = der[offset:offset + length]; offset += length
        if not integer or len(integer) != length or integer[0] & 0x80:
            raise UploadError('Invalid ES256 signature integer.')
        integer = integer.lstrip(b'\x00')
        if len(integer) > 32:
            raise UploadError('API key must use ES256/P-256.')
        result += integer.rjust(32, b'\x00')
    if offset != len(der):
        raise UploadError('Invalid ES256 signature length.')
    return result


def sign_with_openssl(data, path):
    result = subprocess.run(['/usr/bin/openssl', 'dgst', '-sha256', '-sign', str(path)],
                            input=data, capture_output=True, timeout=15)
    if result.returncode:
        raise UploadError('Could not sign App Store Connect request; check API key access.')
    return result.stdout


def jwt(key_id, issuer, key_path, *, now=None, sign=sign_with_openssl):
    timestamp = int(time.time() if now is None else now)
    encode = lambda value: base64.urlsafe_b64encode(value).rstrip(b'=').decode('ascii')
    header = {'alg': 'ES256', 'kid': key_id, 'typ': 'JWT'}
    payload = {'iss': issuer, 'iat': timestamp, 'exp': timestamp + 600, 'aud': 'appstoreconnect-v1'}
    body = '.'.join(encode(json.dumps(item, separators=(',', ':')).encode()) for item in (header, payload))
    return body + '.' + encode(raw_signature(sign(body.encode(), key_path)))


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


class Connect:
    def __init__(self, token):
        self.token = token
        self.opener = urllib.request.build_opener(NoRedirect())

    def url(self, path):
        url = API + path if path.startswith('/') else path
        parts = urllib.parse.urlsplit(url)
        if parts.scheme != 'https' or parts.netloc != 'api.appstoreconnect.apple.com' or not parts.path.startswith('/v1/'):
            raise UploadError('Refusing an App Store Connect link outside its API origin.')
        return url

    def request(self, path):
        request = urllib.request.Request(self.url(path), headers={'Authorization': 'Bearer ' + self.token(), 'Accept': 'application/json'})
        try:
            with self.opener.open(request, timeout=30) as response:
                return json.load(response)
        except urllib.error.HTTPError as error:
            # Never expose response bodies/headers or tokens in logs.
            kind = TemporaryConnectError if error.code >= 500 or error.code == 429 else UploadError
            raise kind('App Store Connect API returned HTTP ' + str(error.code)) from None
        except (urllib.error.URLError, OSError):
            raise TemporaryConnectError('App Store Connect API request failed; retry this run safely.') from None
        except ValueError:
            raise UploadError('App Store Connect API request failed; retry this run safely.') from None

    def pages(self, path):
        seen = set()
        while path:
            url = self.url(path)
            if url in seen or len(seen) >= 1000:
                raise UploadError('App Store Connect pagination did not terminate.')
            seen.add(url)
            page = self.request(url)
            if not isinstance(page.get('data'), list):
                raise UploadError('Unexpected App Store Connect list response.')
            yield page
            path = page.get('links', {}).get('next')

    def rows(self, path):
        return [row for page in self.pages(path) for row in page['data']]

    def app(self, bundle, expected=None):
        rows = self.rows('/apps?' + urllib.parse.urlencode({'filter[bundleId]': bundle, 'limit': 200}))
        if len(rows) != 1 or rows[0]['attributes'].get('bundleId') != bundle:
            raise UploadError('Expected exactly one App Store Connect app matching the bundle ID.')
        if expected and rows[0]['id'] != expected:
            raise UploadError('ASC_APP_ID does not match the bundle ID.')
        return rows[0]['id']

    def builds(self, app, number=None):
        query = {'filter[app]': app, 'include': 'app,preReleaseVersion', 'limit': 200}
        if number is not None: query['filter[version]'] = number
        rows, included = [], []
        for page in self.pages('/builds?' + urllib.parse.urlencode(query)):
            rows.extend(page['data']); included.extend(page.get('included', []))
        return rows, included

    def snapshot(self, state):
        rows, included = self.builds(state['appID'], state['buildNumber'])
        row = exact_build(rows, included, state['appID'], state['version'], state['buildNumber'],
                          for_friends=bool(state.get('forFriends')))
        if row is None: return None, []
        # Apple does not support GET_RELATED for build.betaGroups (HTTP403).
        # Read the supported inverse relation, including every page.
        groups = [group for group in state['groupIDs']
                  if any(build['id'] == row['id'] for build in
                         self.rows('/betaGroups/' + group + '/builds?limit=200'))]
        detail = self.request('/builds/' + row['id'] + '/buildBetaDetail')
        row = dict(row, _internalBuildState=detail.get('data', {}).get('attributes', {}).get('internalBuildState'))
        return row, groups


def next_number(rows, local):
    numbers = [row['attributes']['version'] for row in rows] + list(local)
    if any(not re.fullmatch(r'[1-9][0-9]{0,3}', str(number)) for number in numbers):
        raise UploadError('Build numbers must be integers 1–9999; cannot safely select the next number.')
    number = max([int(n) for n in numbers] + [0]) + 1
    if number > 9999: raise UploadError('No supported build number remains below 10000.')
    return str(number)


def used_versions(included, runs):
    """Every app version Apple has, and any that a run here sent and Apple may not list yet."""
    used = {item['attributes']['version'] for item in included if item.get('type') == 'preReleaseVersions'}
    for path in runs.glob('*/upload-state.json'):
        state = json.loads(path.read_text())
        if state.get('uploadAttempted') and state.get('version'):
            used.add(state['version'])
    return used


def exact_build(rows, included, app, version, number, *, for_friends=False):
    if not rows: return None
    if len(rows) != 1: raise UploadError('Ambiguous build number in App Store Connect.')
    row = rows[0]; attrs = row['attributes']; rel = row.get('relationships', {})
    pre_id = rel.get('preReleaseVersion', {}).get('data', {}).get('id')
    versions = [item for item in included if item.get('type') == 'preReleaseVersions' and item.get('id') == pre_id]
    if (attrs.get('version') != number or rel.get('app', {}).get('data', {}).get('id') != app
            or len(versions) != 1 or versions[0]['attributes'].get('version') != version
            or versions[0]['attributes'].get('platform') != 'IOS'):
        raise UploadError('App Store Connect build does not match app/version/platform/number.')
    if attrs.get('buildAudienceType') != (FOR_FRIENDS if for_friends else 'INTERNAL_ONLY'):
        raise UploadError('Apple does not let this build out to friends.' if for_friends
                          else 'Uploaded build is not internal-only.')
    return row


# Apple's name for a build that testers outside the team may be given.
FOR_FRIENDS = 'APP_STORE_ELIGIBLE'


def refuse_public_links(rows):
    """Friends are invited one by one, by email. Whoever finds a public link would be in."""
    for row in rows:
        if row.get('attributes', {}).get('publicLinkEnabled') is True:
            raise UploadError('A testing group has a public link, which lets in anybody who finds it. Switch it off in '
                              'App Store Connect, TestFlight, before making a build for friends.')


def friends_build(rows, today):
    """What friends have to play on, in one line. Apple stops a build 90 days after its upload."""
    given = [row['attributes'] for row in rows if row['attributes'].get('buildAudienceType') == FOR_FRIENDS
             and not row['attributes'].get('expired') and row['attributes'].get('expirationDate')]
    if not given:
        return 'Friends: no build can be given to them. Make one with `make -C tools update-for-friends`.'
    newest = max(given, key=lambda build: int(build['version']))
    last = datetime.fromisoformat(newest['expirationDate']).date()
    line = f"Friends: build {newest['version']} is the newest they can have. It stops on {last.day} {last:%B %Y}"
    left = (last - today).days
    return line + (f', in {left} days: make them a new one.' if left <= FRIENDS_WARNING_DAYS else '.')


FRIENDS_WARNING_DAYS = 21


def automatic_groups(rows):
    groups = [row for row in rows if row.get('attributes', {}).get('name') == 'Internal Testing']
    if len(groups) != 1:
        raise UploadError('Expected one existing Internal Testing group.')
    attributes = groups[0]['attributes']
    if (attributes.get('isInternalGroup') is not True or attributes.get('hasAccessToAllBuilds') is not True
            or attributes.get('publicLinkEnabled') is True):
        raise UploadError('Internal Testing must be private, internal and distribute builds automatically.')
    return [groups[0]['id']]


def submit_once(run, state, send):
    if state.get('uploadAttempted'): return
    state.update(uploadAttempted=True, uploadStartedAt=time.time(), phase='uploading')
    atomic_json(run / 'upload-state.json', state)
    send()
    state.update(phase='processing', uploadCommandSucceeded=True, uploadPerformed=True)
    atomic_json(run / 'upload-state.json', state)


def poll(state, snapshot, *, timeout=1800, clock=time.monotonic, sleep=time.sleep):
    deadline = clock() + timeout
    while clock() < deadline:
        try:
            row, groups = snapshot()
        except TemporaryConnectError:
            # Polling only reads, so an Apple hiccup after a good upload waits out the same deadline.
            sleep(15)
            continue
        if row:
            attrs = row['attributes']; status = attrs.get('processingState')
            if status in ('FAILED', 'INVALID'):
                raise UploadError('Apple processing ended: ' + status)
            if status == 'VALID':
                if attrs.get('usesNonExemptEncryption') is not False:
                    raise UploadError('Apple encryption compliance is not cleared.')
                beta = row.get('_internalBuildState')
                if beta in ('EXPIRED', 'PROCESSING_EXCEPTION', 'MISSING_EXPORT_COMPLIANCE'):
                    raise UploadError('Internal testing ended: ' + beta)
                if beta == 'IN_BETA_TESTING' and set(state['groupIDs']).issubset(groups): return row
            elif status != 'PROCESSING':
                raise UploadError('Unknown Apple processing state.')
        sleep(15)
    raise UploadError('Apple processing/group availability timed out; resume this run, do not upload it again.')


def digest(path):
    result = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''): result.update(block)
    return result.hexdigest()


def tree_digest(root, *, root_info_bytes=None):
    result = hashlib.sha256()
    if not root.is_dir(): raise UploadError('Missing archive for upload identity verification.')
    for path in sorted(root.rglob('*')):
        result.update(str(path.relative_to(root)).encode() + b'\x00')
        if path.is_symlink():
            if not path.resolve().is_relative_to(root.resolve()):
                raise UploadError('Archive symlink points outside the archive.')
            result.update(b'L' + os.readlink(path).encode())
        elif path.is_file():
            file_hash = (hashlib.sha256(root_info_bytes).hexdigest()
                         if root_info_bytes is not None and path == root / 'Info.plist'
                         else digest(path))
            result.update(b'F' + file_hash.encode())
        elif path.is_dir(): result.update(b'D')
        else: raise UploadError('Unsupported archive entry.')
    return result.hexdigest()


def verify_uploaded_archive(root, state):
    """Prove unchanged payload, allowing Xcode's post-upload history only."""
    if tree_digest(root) == state['archiveSHA256']:
        return
    info_path = root / 'Info.plist'
    if state.get('uploadAttempted') is True and info_path.is_file() and not info_path.is_symlink():
        import plistlib
        try:
            info = plistlib.loads(info_path.read_bytes())
            if isinstance(info, dict) and isinstance(info.get('Distributions'), list):
                del info['Distributions']
                original_info = plistlib.dumps(info, fmt=plistlib.FMT_XML, sort_keys=True)
                if tree_digest(root, root_info_bytes=original_info) == state['archiveSHA256']:
                    return
        except (ValueError, TypeError, plistlib.InvalidFileException):
            pass
    raise UploadError('Resume archive digest differs from the audited upload receipt.')


def clean_source(source, revision):
    head = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=source, text=True).strip()
    dirty = subprocess.check_output(['git', 'status', '--porcelain'], cwd=source, text=True).strip()
    if head != revision or dirty:
        raise UploadError('Source checkout differs from its tested merged revision.')


def validate_state(state, bundle, app):
    if (state.get('schema') != 1 or state.get('bundleID') != bundle or state.get('appID') != app
            or not re.fullmatch(r'[1-9][0-9]{0,3}', state.get('buildNumber', ''))
            or not re.fullmatch(r'[a-f0-9]{40}', state.get('revision', ''))):
        raise UploadError('Resume receipt identity/source is invalid for this app.')


def swift_scratch(run, package_cache):
    """SwiftPM paths for the release tests. Only the download cache outlives the run;
    Package.resolved stays authoritative through --force-resolved-versions."""
    names = ('swift-tests', 'swift-config', 'swift-security', 'test-modules')
    paths = {name: run / name for name in names}
    arguments = ['--scratch-path', paths['swift-tests'], '--cache-path', package_cache,
                 '--config-path', paths['swift-config'], '--security-path', paths['swift-security'],
                 '--force-resolved-versions']
    return paths, arguments


def warm_swift_packages(source, run, execute, package_cache):
    """Fetch the pinned packages into the shared cache once, before the test and archive
    builds start, so neither clones ~27 repositories from GitHub and the two never fill
    the cache at the same moment."""
    package_cache.mkdir(parents=True, exist_ok=True)
    paths, arguments = swift_scratch(run, package_cache)
    for path in paths.values():
        path.mkdir(exist_ok=True)
    execute(['swift', 'package', '--package-path', 'game', 'resolve', *arguments], cwd=source, timeout=1800, build=True,
            stdin=subprocess.DEVNULL)


def release_tests(source, run, execute, *, package_cache, cancel=None, app_check=True):
    paths, arguments = swift_scratch(run, package_cache)
    package_cache.mkdir(parents=True, exist_ok=True)
    for path in paths.values():
        path.mkdir(exist_ok=True)
    # Tests never read the operator's terminal: an open Terminal-tab input hung
    # the rehearsal tests until they timed out on 2 October 2026.
    def python_tests():
        execute([sys.executable, '-B', '-m', 'unittest', 'discover', '-s', 'tools/scripts/tests'],
                cwd=source, timeout=600, build=True, stdin=subprocess.DEVNULL, cancel=cancel)
    def swift_tests():
        # No package test uses XCTest, which would be started once for each of the ten test
        # programs all the same, and nobody searches this build by its index.
        execute([source / 'tools/scripts/test.sh', '--release', *arguments, '--jobs', '4', '--disable-xctest', '--disable-index-store',
                 '-Xswiftc', '-module-cache-path', '-Xswiftc', paths['test-modules'],
                 '-Xcc', '-fmodules-cache-path=' + str(paths['test-modules'])],
                cwd=source, timeout=3600, build=True, stdin=subprocess.DEVNULL, cancel=cancel)
    def app_tests():
        # The app tests that protect a player's history or would stop a broken app. The rest take an
        # hour or more and never stand in front of a release (Ollie's 20 minutes, 23 December 2026).
        execute([sys.executable, '-B', source / 'tools/scripts/app_check.py',
                 '--output', run / 'app-check', '--package-cache', package_cache],
                cwd=source, timeout=3600, build=True, keep=SETTINGS, stdin=subprocess.DEVNULL, cancel=cancel)
    lanes = {'script tests': python_tests, 'package tests': swift_tests}
    if app_check:
        lanes['app check'] = app_tests
    run_to_the_end(cancel or threading.Event(), lanes)


def run_to_the_end(cancel, lanes):
    """Runs the tests side by side, each kind to its end, so that one try names every fault. On
    29 December 2026 a fault in one kind stopped the others, and the next try found the next fault.
    Only `cancel` stops them early: the archive beside them failed, or somebody gave up."""
    faults = {}
    def to_its_end(name, lane):
        try:
            lane()
        except Exception as error:
            faults[name] = error
            if not isinstance(error, Cancelled):
                print(f'Release tests: the {name} FAILED. The others run on to their end.', flush=True)
    run_concurrently(cancel, [lambda name=name, lane=lane: to_its_end(name, lane) for name, lane in lanes.items()])
    real = {name: error for name, error in faults.items() if not isinstance(error, Cancelled)}
    if real:
        raise UploadError(' '.join(f'The {name} failed: {error}' for name, error in real.items())) from next(iter(real.values()))
    if faults:
        raise next(iter(faults.values()))


# What the server's image is made from. A roadmap or app commit in between changes none of it.
SERVER_INPUTS = ('game/Package.swift', 'game/Package.resolved', 'game/sources', 'app/sources/Shared/Orchestration',
                 'app/sources/Fixtures/Notifications', 'design/assets/world', 'game/content', 'game/deploy',
                 'tools/scripts/image_stub_sources.py')


def newest_live_server(root):
    """The commit of the server that went live last, or None when its latest check failed: then
    nothing here knows what is running. The rehearsal's own receipts say so."""
    common = subprocess.run(['git', 'rev-parse', '--path-format=absolute', '--git-common-dir'], cwd=root,
                            check=True, capture_output=True, text=True).stdout.strip()
    seen = []
    for path in Path(common).glob('ironroad-rehearsals/*/state.json'):
        try:
            state = json.loads(path.read_text())
        except (OSError, ValueError):
            continue
        if state.get('post_deploy_verified_at') and state.get('release_image_source'):
            latest = (state.get('predeploy_checks') or [{}])[-1]
            seen.append((state['post_deploy_verified_at'], state['release_image_source'], latest.get('problems')))
    if not seen:
        return None
    # Only the newest one: an older server that matched is no longer running.
    _, source, problems = max(seen, key=lambda one: one[0])
    return None if problems else source


def live_server(root, revision):
    """The commit of the live server if it is built from the same server code as `revision`, or None."""
    source = newest_live_server(root)
    same = source and subprocess.run(['git', 'diff', '--quiet', source, revision, '--', *SERVER_INPUTS], cwd=root,
                                     capture_output=True).returncode == 0
    return source if same else None


def wait_for_server(root, revision, *, timeout=2400, clock=time.monotonic, sleep=time.sleep):
    """The app is built beside the server's release, and must not reach a phone before it."""
    deadline = clock() + timeout
    while True:
        source = live_server(root, revision)
        if source:
            print(f'The server for this release is live ({source[:12]}).', flush=True)
            return source
        newer = newest_live_server(root)
        if newer and subprocess.run(['git', 'merge-base', '--is-ancestor', revision, newer], cwd=root,
                                    capture_output=True).returncode == 0:
            raise UploadError('The live server is built from later code than this app, so the two will never match. '
                              'Nothing was uploaded. Start again with `make -C tools update-after-server`.')
        if clock() >= deadline:
            raise UploadError('The server for this release is not live yet, so the app was not uploaded. It is built '
                              'and tested: once `predeploy` passes after the deploy, resume this run.')
        sleep(10)


def upload_run(run, tf, api, auth, *, resume=False, timeout=1800, execute=None, after_server=False, skip_app_check=None,
               for_friends=False):
    """Local audit/tests precede upload. An uncertain upload is never sent twice."""
    import plistlib
    execute = tf.logged_command if execute is None else execute
    with Progress().stage('Checks: App Store Connect and testing group'):
        app = api.app(tf.MAIN_ID, os.environ.get('ASC_APP_ID'))
        testing_groups = api.rows('/apps/' + app + '/betaGroups?limit=200')
        group_ids = automatic_groups(testing_groups)
    path = run / 'upload-state.json'
    if resume:
        state = json.loads(path.read_text())
        validate_state(state, tf.MAIN_ID, app)
        if state.get('groupIDs') != group_ids:
            raise UploadError('Automatic testing group changed since this upload was planned.')
        if for_friends and not state.get('forFriends'):
            raise UploadError('This run is not for friends. Start a new one with `make -C tools update-for-friends`.')
        if state.get('phase') == SHIPPED and not (run / 'source').exists():
            # On TestFlight, and tidied since: nothing is left to check or do here. The
            # caller still sends the "ready" notice, which is what such a resume is for.
            return state
    else:
        builds, _ = api.builds(app)
        local = [json.loads(p.read_text())['buildNumber'] for p in tf.RUNS.glob('*/upload-state.json')]
        state = dict(schema=1, appID=app, bundleID=tf.MAIN_ID,
                     buildNumber=next_number(builds, local), groupIDs=group_ids,
                     uploadAttempted=False, phase='planned', **(dict(forFriends=True) if for_friends else {}))
        atomic_json(path, state)
    for_friends = bool(state.get('forFriends'))
    audience = dict(for_friends=True) if for_friends else {}
    if for_friends:
        refuse_public_links(testing_groups)
    # Remembered, so a resumed run waits for its server even if nobody asks again.
    if after_server and not state.get('afterServer'):
        state['afterServer'] = True
        atomic_json(path, state)
    after_server = bool(state.get('afterServer'))

    def signed_execute(args, **kwargs):
        args = list(args)
        if args[0] == 'xcodebuild': args.extend(auth.arguments())
        return execute(args, **kwargs)

    def choose_version(source):
        return next_version(release_number(source), used_versions(api.builds(app)[1], tf.RUNS))

    def tests(source, revision, cancel):
        from update_apps import Updater
        Updater(run, run, {}, execute=execute).release_log_notice(source, revision)
        state.update(revision=revision, phase='testing')
        atomic_json(path, state)
        if state.get('testedRevision') != revision:
            if skip_app_check:
                state['appCheckSkipped'] = skip_app_check
                print('App check SKIPPED:', skip_app_check, flush=True)
            else:
                # An earlier try may have left it out.
                state.pop('appCheckSkipped', None)
            state.pop('appCheckFollows', None)
            try:
                release_tests(source, run, execute, package_cache=tf.PACKAGE_CACHE, cancel=cancel,
                              app_check=not skip_app_check)
            finally:
                follows = None if skip_app_check else app_check_follows.read_json(run / 'app-check' / app_check_follows.RECORD)
                if follows:
                    state['appCheckFollows'] = follows
                    atomic_json(path, state)
            state['testedRevision'] = revision
            atomic_json(path, state)

    # A fresh upload in this process was verified moments ago; only an earlier upload needs proof again.
    resumed_upload = bool(state.get('uploadAttempted'))
    try:
        if not state.get('uploadAttempted'):
            prior = json.loads((run / 'receipt.json').read_text()) if (run / 'receipt.json').exists() else {}
            earlier_process = prior.get('phase') == 'prepared'
            if earlier_process:
                receipt = prior
            else:
                receipt = tf.prepare(run, state['buildNumber'], execute=signed_execute,
                                     gate=tests, resume=resume and (run / 'source').exists(),
                                     choose_version=choose_version, **audience)
            revision = receipt['revision']
            if state.get('testedRevision') != revision:
                raise UploadError('This source has not passed the release test gate.')
            with Progress().stage('Verify upload products'):
                archive_app = run / 'Ironroad.xcarchive/Products/Applications/Ironroad.app'
                if earlier_process:
                    # Prepared by an earlier process: the archive and export sat on disk, so prove them again.
                    tf.audit(run / 'export-audit/Payload/Ironroad.app', revision, state['buildNumber'],
                             distribution=True, **audience)
                    tf.audit(archive_app, revision, state['buildNumber'], **audience)
                    if tree_digest(run / 'Ironroad.xcarchive') != receipt['archiveSHA256']:
                        raise UploadError('Archive changed after audit; refusing upload.')
                # Within one process prepare audited the archive and the exported app once each and
                # hashed the archive once; that record is the proof, not a second pass.
                ipas = list((run / 'export').glob('*.ipa'))
                if len(ipas) != 1: raise UploadError('Expected one audited export IPA.')
                clean_source(run / 'source', revision)
                state.update(revision=revision, version=receipt['audit']['version'],
                             archiveSHA256=receipt['archiveSHA256'], ipaSHA256=digest(ipas[0]),
                             ipa=str(ipas[0]), phase='prepared')
                atomic_json(path, state)
            if api.builds(app, state['buildNumber'])[0]:
                raise UploadError('Build number appeared during preparation; refusing a duplicate upload.')
            if after_server:
                with Progress().stage('Wait for the server'):
                    state['serverSource'] = wait_for_server(tf.ROOT, revision)
                    atomic_json(path, state)
            options = tf.export_options(**audience); options['destination'] = 'upload'
            options_path = run / 'UploadOptions.plist'; options_path.write_bytes(plistlib.dumps(options))
            try:
                with Progress().stage('Upload'):
                    submit_once(run, state, lambda: signed_execute([
                    'xcodebuild', '-exportArchive', '-archivePath', run / 'Ironroad.xcarchive',
                    '-exportPath', run / 'upload', '-exportOptionsPlist', options_path,
                    '-allowProvisioningUpdates'], cwd=run / 'source', timeout=1800, build=True))
            except (UpdateError, subprocess.SubprocessError, OSError) as error:
                # Apple may have accepted the upload before a transport failure.
                # Poll the recorded identity; never send a second upload.
                print('Upload returned an error; checking whether Apple received it. No second upload will be attempted.', flush=True)
                state.update(uploadCommandError=type(error).__name__, phase='processing')
                atomic_json(path, state)
        if resumed_upload:
            with Progress().stage('Verify upload checkpoint'):
                validate_state(state, tf.MAIN_ID, app)
                clean_source(run / 'source', state['revision'])
                verify_uploaded_archive(run / 'Ironroad.xcarchive', state)
                ipa = Path(state['ipa']).resolve()
                if not ipa.is_relative_to(run.resolve()) or digest(ipa) != state['ipaSHA256']:
                    raise UploadError('Resume IPA digest differs from the audited upload receipt.')
        with Progress().stage('Apple processing and internal testing readiness'):
            row = poll(state, lambda: api.snapshot(state), timeout=timeout)
        state.pop('error', None)
        state.update(phase='available', appleBuildID=row['id'], processingState='VALID',
                     internalBuildState='IN_BETA_TESTING', uploadPerformed=True)
        atomic_json(path, state)
        return state
    except BaseException as error:
        state['error'] = type(error).__name__ + ': ' + str(error)
        if state.get('phase') != SHIPPED:  # a build on TestFlight stays there, whatever a later check says
            state['phase'] = 'needs-attention'
        atomic_json(path, state)
        raise


@contextmanager
def release_lock(runs):
    """Only one Iron Road release at a time. Builds and tests that other sessions run are
    deliberately not looked at: the release's own paths are private, so they run alongside it
    (owner standard, 12 October 2026)."""
    import fcntl
    with (runs / '.upload.lock').open('a') as lock:
        try: fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError: raise UploadError('Another Ironroad TestFlight release is running; wait for it to finish.') from None
        yield


SHIPPED = 'available'
# Everything a release rebuilds from its commit. Receipts, logs and option plists stay with every run;
# upload-state.json also keeps the build numbers the next release must not reuse.
REBUILDABLE = ('app-check', 'DerivedData', 'packages', 'module-cache', 'swift-tests', 'swift-config', 'swift-security',
               'test-modules', 'tmp', 'export', 'export-audit', 'upload')
# Archives carry the symbols that turn a TestFlight crash report into lines of code, so recent ones stay.
ARCHIVES_KEPT = 3


def _size(path):
    if path.is_file() or path.is_symlink():
        return path.lstat().st_size
    return sum(p.lstat().st_size for p in path.rglob('*') if p.is_file() and not p.is_symlink())


def _git(tf, *args):
    return subprocess.run(['git', *map(str, args)], cwd=tf.ROOT, check=True, capture_output=True, text=True).stdout


def trim_releases(tf, apply):
    """Strip finished release runs back to their receipts and logs. Ollie, 1 Nov 2026: 94 whole runs had filled 92 GB."""
    runs = []
    for folder in sorted(p for p in tf.RUNS.iterdir() if p.is_dir() and not p.is_symlink()):
        records = {}
        for name in ('upload-state.json', 'receipt.json'):
            try:
                records[name] = json.loads((folder / name).read_text())
            except (OSError, ValueError):
                pass
        if records:
            runs.append((folder, records.get('upload-state.json', {}), records.get('receipt.json', {})))
    shipped = [folder for folder, state, _ in runs if state.get('phase') == SHIPPED]
    keep_archive = set(shipped[-ARCHIVES_KEPT:])
    plans = []
    for folder, state, receipt in runs:
        # An unshipped run may still be resumed with --resume, until a later release supersedes it.
        if state.get('phase') != SHIPPED and not any(later.name > folder.name for later in shipped):
            continue
        parts = [folder / name for name in REBUILDABLE if (folder / name).exists()]
        if folder not in keep_archive and (folder / 'Ironroad.xcarchive').exists():
            parts.append(folder / 'Ironroad.xcarchive')
        source, held = folder / 'source', None
        revision = state.get('revision') or receipt.get('revision', '')
        if source.exists():
            # The source is a worktree of this checkout; a commit on no remote is the only copy, so it stays.
            try:
                if not revision or not _git(tf, 'branch', '-r', '--contains', revision).strip():
                    held = 'its commit is on no remote branch'
                elif _git(tf, '-C', source, 'status', '--porcelain').strip():
                    held = 'it has uncommitted changes'
            except (subprocess.CalledProcessError, OSError):
                held = 'git could not show its commit is on a remote'
        retire = source.exists() and held is None
        if not parts and not retire and held is None:
            continue
        plan = dict(folder=folder, bytes=sum(map(_size, parts)) + (_size(source) if retire else 0), held=held)
        plans.append(plan)
        if not apply or (not parts and not retire):
            continue
        for part in parts:
            shutil.rmtree(part) if part.is_dir() and not part.is_symlink() else part.unlink()
        if retire:
            try:
                _git(tf, 'worktree', 'remove', source)  # never --force: git refuses untracked files
            except (subprocess.CalledProcessError, OSError) as error:
                plan['bytes'] -= _size(source)
                plan['held'] = 'git worktree remove refused: ' + ((getattr(error, 'stderr', '') or str(error)).strip())
        atomic_json(folder / 'trim.json', dict(at=now(), freedBytes=plan['bytes'], held=plan['held'],
                                               removed=[p.name for p in parts] + (['source'] if retire and not plan['held'] else [])))
    return plans


def shipped_commits(tf):
    """This Mac's releases, oldest first."""
    commits = []
    for path in sorted(tf.RUNS.glob('*/upload-state.json')):
        try:
            state = json.loads(path.read_text())
        except (OSError, ValueError):
            continue
        if state.get('phase') == SHIPPED:
            commits.append(state.get('revision'))
    return commits


def after_release(tf):
    # The build is already on TestFlight here, so a tidy-up problem is reported, never a failed release.
    try:
        plans = trim_releases(tf, apply=True)
    except Exception as error:
        print(f'Release folders were not tidied ({error}); retry with: python3 tools/scripts/prepare_testflight.py trim --apply',
              file=sys.stderr)
        return
    freed = sum(plan['bytes'] for plan in plans)
    if freed:
        print(f'Tidied finished release folders on the SSD: {freed / 1024**3:.1f} GiB freed')
    for plan in plans:
        if plan['held']:
            print(f"Kept the source in {plan['folder'].name}: {plan['held']}")


def trim(tf, *, apply):
    if not tf.RUNS.is_dir():
        print('No release folders at', tf.RUNS)
        return 0
    with release_lock(tf.RUNS):
        plans = trim_releases(tf, apply)
    for plan in plans:
        note = f"  (source kept: {plan['held']})" if plan['held'] else ''
        print(f"{plan['bytes'] / 1024**3:6.2f} GiB  {plan['folder'].name}{note}")
    verb = 'Freed' if apply else 'Would free (rerun with --apply)'
    print(f"{verb}: {sum(plan['bytes'] for plan in plans) / 1024**3:.1f} GiB across {len(plans)} release folder(s)")
    return 0

def announce_available(state, directory, *, send=update_push.send):
    """Tell each mapped iPhone the build is ready, once per build, using the same
    ledger and stable APNs identity as direct-install notices."""
    import hashlib
    import uuid
    phones = [device for device, target in update_push.configuration(directory)['devices'].items()
              if target.get('platform') == 'iOS']
    if not phones:
        raise update_push.PushError('No iPhone is mapped in push-config.json, so nobody was told the build is ready.')
    path = directory / 'update-notices.json'
    messages = []
    for device in phones:
        ledger = json.loads(path.read_text()) if path.exists() else {}
        identity = json.dumps(['testflight-available', device, state['revision'], state['version'], str(state['buildNumber'])])
        key = hashlib.sha256(identity.encode()).hexdigest()
        if ledger.get(key, {}).get('state') == 'accepted':
            messages.append(f"iPhone already told that build {state['buildNumber']} is ready")
            continue
        notification_id = str(uuid.uuid5(uuid.NAMESPACE_URL, 'ironroad-app-update:' + key))
        ledger[key] = {'state': 'pending', 'apnsID': notification_id}
        atomic_json(path, ledger)
        send(directory, 'iOS', device, state['version'], str(state['buildNumber']), state['revision'],
             notification_id, kind='available')
        ledger[key] = {'state': 'accepted', 'apnsID': notification_id, 'acceptedAt': now()}
        atomic_json(path, ledger)
        messages.append(f"iPhone told that build {state['buildNumber']} is ready (accepted by Apple)")
    return messages


def main(tf, resume=None, *, timeout=1800, after_server=False, skip_app_check=None, for_friends=False):
    report = {}
    try:
        result = _main(tf, resume, timeout=timeout, report=report, after_server=after_server,
                       skip_app_check=skip_app_check, for_friends=for_friends)
        if report.get('run') is not None:
            (report['run'] / 'invocation-error.json').unlink(missing_ok=True)
        return result
    except BaseException as error:
        run = report.get('run')
        if run is not None:
            try:
                with (run / 'upload.log').open('a') as log:
                    log.write(type(error).__name__ + ': ' + str(error) + '\n')
            except OSError:
                pass
            # Keep a separate invocation receipt: do not overwrite a resumable upload ledger.
            try:
                atomic_json(run / 'invocation-error.json', dict(error=type(error).__name__ + ': ' + str(error)))
            except OSError:
                pass
        raise
    finally:
        run = report.get('run')
        if run is None or not (run / 'upload.log').is_file():
            print('No run log was created; console diagnostics are the available evidence.', file=sys.stderr)
        else:
            print('Full log:', run / 'upload.log', file=sys.stderr)
        if run is not None:
            for name in ('upload-state.json', 'receipt.json', 'invocation-error.json'):
                if (run / name).is_file():
                    print('Saved receipt:', run / name, file=sys.stderr)


def _main(tf, resume=None, *, timeout=1800, report, after_server=False, skip_app_check=None, for_friends=False):
    import signal
    from contextlib import redirect_stdout, redirect_stderr
    import uuid
    with Progress().stage('Checks: credentials and storage'):
        auth = credentials(repo=tf.ROOT)
        tf.check_storage(minimum_free=1024**3 if resume else tf.MINIMUM_FREE)
    tf.RUNS.mkdir(parents=True, exist_ok=True)
    with release_lock(tf.RUNS):
        run = Path(resume).resolve() if resume else tf.RUNS / (datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ') + '-' + uuid.uuid4().hex[:8])
        if run.parent.resolve() != tf.RUNS.resolve():
            raise UploadError('Resume must name a direct run directory under the approved TestFlight runs path.')
        if resume and not (run / 'upload-state.json').is_file():
            raise UploadError('Resume needs this uploader’s state file; existing/manual uploads are not re-uploaded.')
        os.umask(0o077)
        run.mkdir(exist_ok=bool(resume)); (run / 'tmp').mkdir(exist_ok=True)
        os.environ['TMPDIR'] = str(run / 'tmp')
        report['run'] = run
        state = json.loads((run / 'upload-state.json').read_text()) if resume else {}
        native = not state.get('uploadAttempted', False)
        stop = threading.Event(); low_space = []
        def guard():
            while not stop.wait(1):
                if tf.shutil.disk_usage(tf.VOLUME).free < 15 * 1024**3:
                    low_space.append(True)
                    os.kill(os.getpid(), signal.SIGINT)
                    return
        thread = threading.Thread(target=guard, daemon=True) if native else None
        if thread: thread.start()
        print('Upload run:', run)
        try:
            with (run / 'upload.log').open('a', buffering=1) as log:
                with redirect_stdout(tf.RunOutput(sys.stdout, log)), redirect_stderr(tf.RunOutput(sys.stderr, log)):
                    if native:
                        tf.check_storage()
                        print(full_check.reminder(tf.ROOT, shipped_commits(tf)), flush=True)
                    result = upload_run(run, tf, Connect(auth.token), auth, resume=bool(resume), timeout=timeout,
                                        after_server=after_server, skip_app_check=skip_app_check,
                                        for_friends=for_friends)
                    print(f"TestFlight ready: {result['version']} ({result['buildNumber']}); Apple build: {result['appleBuildID']}")
                    if result.get('forFriends'):
                        print('Friends may be given this build, and nobody has been. Ollie does that: '
                              'docs/operations/a-friend-comes-in.md')
                    print('Server: unchanged (this command releases the apps only).')
                    print('Then move the cards it shipped to live: python3 tools/roadmap/shipped.py --help')
                    if result.get('appCheckFollows'):
                        print(app_check_follows.summary(result['appCheckFollows']))
                    # The release has succeeded; a failed notice is reported and recorded, never fatal.
                    try:
                        result['notice'] = announce_available(result, state_directory(tf.ROOT))
                        result.pop('noticeError', None)
                        for message in result['notice']: print(message)
                    except Exception as error:
                        result['noticeError'] = str(error)
                        print('Notification failed:', error, file=sys.stderr)
                    atomic_json(run / 'upload-state.json', result)
                    after_release(tf)
                    print(full_check.left_out(tf.ROOT, result.get('revision')))
            return 0
        finally:
            stop.set()
            if thread: thread.join(timeout=2)
            if low_space:
                print('Stopped this run because external free space fell below 15 GiB.', file=sys.stderr)


def check_auth(tf):
    auth = credentials(repo=tf.ROOT)
    api = Connect(auth.token)
    app = api.app(tf.MAIN_ID, os.environ.get('ASC_APP_ID'))
    groups = automatic_groups(api.rows('/apps/' + app + '/betaGroups?limit=200'))
    builds, _ = api.builds(app)
    print('App Store Connect read access verified; app:', app)
    print('Existing automatic internal group:', ', '.join(groups))
    print('Next remote build number:', next_number(builds, []))
    print(friends_build(builds, datetime.now(timezone.utc).date()))
    print('Signing and upload permissions still require an actual release run.')
    return 0
