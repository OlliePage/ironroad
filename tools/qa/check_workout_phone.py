#!/usr/bin/env python3
"""Prove Ironroad's workout loop against a disposable HTTPS QA server.

Build for testing first, without Secrets/worlds.json, and trust the supplied
localhost certificate on a dedicated disposable Simulator whose name contains
QA and has held only disposable local QA profiles. This command uninstalls
that Simulator's Ironroad app container, replays the
captured full-body-a training inputs under a fresh ID/current dates, and runs
normal Settings/import/level-up/weigh-in/correction UI actions. Uninstalling an
app does not prove its Keychain is empty: normal launch may read surviving
settings before the UI saves local QA, so the isolated-device premise matters.
The QA server uses only stashed fixtures, with push delivery disabled. Neither
source nor built bundled-world credentials are allowed. Xcode logs contain
disposable setup input and remain mode 0600.
The QA server and its temporary database are cleaned up on every exit.
Success requires the intended case to pass once and the final real server state
to confirm the manual 82.4 kg reading, deleted workout XP and empty unseen inbox.
"""
import argparse
import base64
from datetime import datetime, timedelta, timezone
import hashlib
import json
import math
import os
from pathlib import Path

# Public execution always enters the shared owner before any producer or device effect.
if __name__ == '__main__' and '_IRONROAD_MANAGED_WORKER' not in globals():
    import runpy as _lifecycle_runpy
    raise SystemExit(_lifecycle_runpy.run_path(
        str(Path(__file__).resolve().parents[2] / 'tools/qa/lifecycle_adapter.py')
    )['entry']('workout'))
import socket
import ssl
import subprocess
import tempfile
import time
import urllib.error
import urllib.request
import uuid

TEST_IDENTIFIER = 'IronroadUITests/IronroadWorkoutOutcomeAcceptanceTests/testRealWorkoutSkipAndStoredLevelActionReachStats'


def require(condition, message):
    # These are execution gates, including under python -O.
    if not condition:
        raise SystemExit('Phone acceptance refused: ' + message)


def verified_test_result(bundle):
    require(bundle.is_dir(), 'Xcode did not write a result bundle.')
    try:
        def read_result(kind):
            return json.loads(subprocess.check_output(
                ['xcrun', 'xcresulttool', 'get', 'test-results', kind, '--path', str(bundle)],
                stderr=subprocess.DEVNULL, timeout=30))
        summary = read_result('summary')
        tree = read_result('tests')
    except (OSError, ValueError, subprocess.SubprocessError):
        # Never copy arbitrary xcresult diagnostics or test activity into a
        # public receipt: Xcode records credential-bearing typing actions.
        raise SystemExit('Phone acceptance refused: the result bundle could not be read.') from None
    require(isinstance(summary, dict), 'Missing test summary.')
    counts = dict(totalTestCount=1, passedTests=1, failedTests=0, skippedTests=0, expectedFailures=0)
    require(summary.get('result') == 'Passed' and all(
        type(summary.get(key)) is int and summary[key] == value for key, value in counts.items()),
        'Exactly one passing case and zero failed, skipped or expected-failure cases are required.')

    def cases(nodes):
        require(isinstance(nodes, list), 'Missing test case hierarchy.')
        found = []
        for node in nodes:
            require(isinstance(node, dict), 'Malformed test case hierarchy.')
            if node.get('nodeType') == 'Test Case':
                found.append(node)
            found.extend(cases(node.get('children', [])))
        return found

    require(isinstance(tree, dict), 'Missing test case hierarchy.')
    executed = cases(tree.get('testNodes'))
    require(len(executed) == 1 and executed[0].get('result') == 'Passed'
        and executed[0].get('nodeIdentifier') == TEST_IDENTIFIER.split('/', 1)[1] + '()'
        and executed[0].get('nodeIdentifierURL') == 'test://com.apple.xcode/Ironroad/' + TEST_IDENTIFIER,
        'The passing case must be the selected Ironroad workout phone acceptance test.')
    return dict(executedTests=summary['totalTestCount'], passedTests=summary['passedTests'],
        failedTests=summary['failedTests'], skippedTests=summary['skippedTests'],
        expectedFailures=summary['expectedFailures'], verifiedTestIdentifier=TEST_IDENTIFIER)


def verified_final_state(state, outcomes, mass):
    def is_recorded_mass(value):
        return type(value) in (int, float) and math.isfinite(value) and math.isclose(
            value, 82.4, rel_tol=0, abs_tol=0.0001)

    require(isinstance(state, dict) and type(state.get('totalLevel')) is int and state['totalLevel'] == 15,
        'Deleted workout XP must leave the initial total level 15.')
    require(isinstance(outcomes, dict) and type(outcomes.get('unseenCount')) is int
        and outcomes['unseenCount'] == 0 and outcomes.get('items') == [] and outcomes.get('outcomes') == [],
        'The workout and correction must both be acknowledged with no unseen items.')
    require(isinstance(mass, dict) and is_recorded_mass(mass.get('averageKilograms')),
        'The real server must confirm the expected 82.4 kg average.')
    latest = mass.get('latest')
    require(isinstance(latest, dict) and is_recorded_mass(latest.get('kilograms'))
        and latest.get('source') == 'manual', 'The latest reading must be the manual 82.4 kg entry.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ('server', 'certificate', 'key', 'derived-data', 'output-prefix'):
        parser.add_argument('--' + option, required=True, type=Path)
    parser.add_argument('--simulator', required=True,
        help='Isolated QA Simulator UUID; boots it and uninstalls its Ironroad app container. Keychain may survive.')
    args = parser.parse_args()
    repository = Path(__file__).resolve().parents[2]
    server_binary = args.server.resolve(strict=True)
    certificate = args.certificate.resolve(strict=True)
    private_key = args.key.resolve(strict=True)
    simulator = args.simulator
    derived_data = str(args.derived_data.resolve(strict=True))
    output_base = args.output_prefix.resolve()
    output_base.parent.mkdir(parents=True, exist_ok=True)
    test_log = output_base.with_suffix('.log')
    result_bundle = output_base.with_suffix('.xcresult')
    require(not any(path.exists() or path.is_symlink() for path in
        (result_bundle, test_log, output_base.with_suffix('.json'))),
        'Use a fresh label so prior evidence is preserved.')
    require(server_binary.is_file() and certificate.is_file() and private_key.is_file(),
        'Server binary and TLS files must exist.')
    # The caller supplies a dedicated QA Simulator. Refuse an ordinary personal
    # device name or an app artifact carrying bundled world credentials.
    devices = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devices', '--json']))
    device = next(d for group in devices['devices'].values() for d in group if d['udid'] == simulator)
    require('qa' in device['name'].lower(), 'Use a dedicated disposable QA Simulator.')
    if device['state'] == 'Shutdown':
        subprocess.run(['xcrun', 'simctl', 'boot', simulator], check=True, timeout=30)
        subprocess.run(['xcrun', 'simctl', 'bootstatus', simulator, '-b'], check=True, timeout=60,
                       stdout=subprocess.DEVNULL)
    else:
        require(device['state'] == 'Booted', 'The QA Simulator must be booted.')
    require(not (repository / 'Secrets/worlds.json').exists(), 'Build without bundled world credentials.')
    require(not (Path(derived_data) / 'Build/Products/Debug-iphonesimulator/Ironroad.app/BundledWorlds.json').exists(),
        'The built app must not contain bundled world credentials.')
    # listapps uses Apple's text plist format. A fresh Simulator needs no uninstall;
    # remove an existing app container before normal launch. Keychain may survive,
    # so the caller must still supply a Simulator with only disposable QA profiles.
    try:
        installed = json.loads(subprocess.check_output(['plutil', '-convert', 'json', '-o', '-', '-'],
            input=subprocess.check_output(['xcrun', 'simctl', 'listapps', simulator],
                stderr=subprocess.DEVNULL, timeout=30), stderr=subprocess.DEVNULL, timeout=30))
        require(isinstance(installed, dict), 'Could not verify the Simulator app profiles.')
        if 'uk.co.ollie.ironroad' in installed:
            subprocess.run(['xcrun', 'simctl', 'uninstall', simulator, 'uk.co.ollie.ironroad'],
                check=True, timeout=30, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except (OSError, ValueError, subprocess.SubprocessError):
        raise SystemExit('Phone acceptance refused: could not remove the existing Ironroad profile.') from None

    with tempfile.TemporaryDirectory(prefix='ironroad-w7-phone-data-') as directory:
        root = Path(directory)
        fixtures = root / 'fixtures'
        fixtures.mkdir()
        with socket.socket() as available:
            available.bind(('127.0.0.1', 0))
            port = available.getsockname()[1]
        url = f'https://localhost:{port}'
        credentials = {name: 'qa-' + name + '-' + uuid.uuid4().hex for name in ('read', 'write', 'notify', 'webhook')}
        environment = os.environ.copy()
        environment.update(QA_DATA_DIR=str(root / 'data'), QA_FIXTURES_DIR=str(fixtures),
            QA_TLS_CERTIFICATE=str(certificate), QA_TLS_PRIVATE_KEY=str(private_key),
            QA_SERVER_URL=url, PORT=str(port), HEVY_WEBHOOK_SECRET=credentials['webhook'],
            READ_API_KEY=credentials['read'], APP_WRITE_API_KEY=credentials['write'],
            NOTIFICATION_WRITE_API_KEY=credentials['notify'], HEVY_API_KEY='qa-never-contacts-hevy',
            BODY_MASS_KG='80', PUSH_ENABLED='false', IRONROAD_IMPORT_INTERVAL_SECONDS='0',
            WORKOUT_XP_FINALIZATION_POLICY='immediateNeutral', LOG_LEVEL='critical')
        context = ssl.create_default_context(cafile=str(certificate))

        def request(path, method='GET', value=None, credential=None):
            headers = {} if credential is None else {'Authorization': credential}
            body = None if value is None else json.dumps(value).encode()
            if body is not None:
                headers['Content-Type'] = 'application/json'
            with urllib.request.urlopen(urllib.request.Request(url + path, data=body,
                    headers=headers, method=method), context=context, timeout=3) as response:
                data = response.read()
                return json.loads(data) if data else None

        with os.fdopen(os.open(root / 'server.log', os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), 'w') as server_log:
            server = subprocess.Popen([str(server_binary)], env=environment, stdout=server_log, stderr=server_log)
            try:
                deadline = time.monotonic() + 15
                while True:
                    require(server.poll() is None, 'Disposable QA server exited before readiness.')
                    try:
                        request('/health')
                        break
                    except (OSError, urllib.error.URLError):
                        require(time.monotonic() < deadline, 'Disposable QA server did not become ready.')
                        time.sleep(0.1)
                request("/dev/clock/advance", "POST", {"seconds": 120}, credentials["webhook"])
                now = datetime.now(timezone.utc).replace(microsecond=0) + timedelta(seconds=120)
                # Preserve fractional created/updated intervals in the captured
                # fixture as well as every exercise/set value; only ID/dates move.
                iso = lambda date: date.isoformat().replace('+00:00', 'Z')
                workout_id = 'phone-' + uuid.uuid4().hex
                fixture_path = repository / 'qa/fixtures/full-body-a.json'
                fixture_bytes = fixture_path.read_bytes()
                workout = json.loads(fixture_bytes)
                parse = lambda value: datetime.fromisoformat(value.replace('Z', '+00:00'))
                shift = (now - timedelta(minutes=1)) - parse(workout['end_time'])
                for field in ('start_time', 'end_time', 'created_at', 'updated_at'):
                    if workout.get(field):
                        workout[field] = iso(parse(workout[field]) + shift)
                workout['id'] = workout_id
                template_ids = {exercise['exercise_template_id'] for exercise in workout['exercises']}
                templates = [value for value in json.loads(
                    (repository / 'qa/fixtures/exercise-templates.json').read_text())
                    if value['id'] in template_ids]
                require({value['id'] for value in templates} == template_ids, 'Captured exercise templates are incomplete.')
                request('/dev/hevy/exercise-templates', 'PUT', templates, credentials['webhook'])
                request('/dev/hevy/workouts', 'POST', workout, credentials['webhook'])
                setup = dict(v=1, u=url, r=credentials['read'], a=credentials['write'], n=credentials['notify'])
                code = 'IRONROAD1.' + base64.urlsafe_b64encode(json.dumps(setup, sort_keys=True,
                    separators=(',', ':')).encode()).decode().rstrip('=')
                # Do not inherit an earlier run's optional test configuration.
                test_environment = {key: value for key, value in environment.items()
                    if not key.startswith('TEST_RUNNER_IRONROAD_OUTCOME_ACCEPTANCE_')}
                config = dict(URL=url, READ_KEY=credentials['read'], WRITE_KEY=credentials['write'],
                    NOTIFICATION_WRITE_KEY=credentials['notify'], WEBHOOK_SECRET=credentials['webhook'],
                    WORKOUT_ID=workout_id, SETUP_CODE=code)
                test_environment.update({'TEST_RUNNER_IRONROAD_OUTCOME_ACCEPTANCE_' + k: v for k, v in config.items()})
                command = ['xcodebuild', '-project', 'Ironroad.xcodeproj', '-scheme', 'Ironroad',
                    '-configuration', 'Debug', '-destination', 'id=' + simulator, '-derivedDataPath', derived_data,
                    '-parallel-testing-enabled', 'NO', '-jobs', '2', '-resultBundlePath', str(result_bundle),
                    '-only-testing:' + TEST_IDENTIFIER,
                    'test-without-building']
                # Xcode records typed setup codes. Keep its log private; public receipts
                # report only evidence and artifact paths, never configuration values.
                with os.fdopen(os.open(test_log, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), 'w') as log:
                    result = subprocess.run(command, cwd=repository, env=test_environment,
                        stdout=log, stderr=subprocess.STDOUT, timeout=300)
                if result.returncode != 0:
                    raise SystemExit(result.returncode)
                verification = verified_test_result(result_bundle)
                state = request('/skills', credential=credentials['read'])
                outcomes = request('/outcomes?state=unseen&limit=20', credential=credentials['read'])
                mass = request('/body-mass', credential=credentials['read'])
                verified_final_state(state, outcomes, mass)
                require(state.get('kinetics') == {'balance': 0, 'remainderUnits': 0},
                    'Deleting the test workout must remove its Kinetics and carry.')
                receipt = dict(exitCode=result.returncode, realHTTPS=True, applicationFixtureMode=False,
                    fixture='qa/fixtures/full-body-a.json',
                    fixtureSHA256=hashlib.sha256(fixture_bytes).hexdigest(),
                    resultBundle=str(result_bundle), privateLog=str(test_log),
                    finalTotalLevel=state['totalLevel'], finalMass=mass['averageKilograms'],
                    finalUnseenCount=outcomes['unseenCount'], itemCount=len(outcomes['items']), **verification)
                output_base.with_suffix('.json').write_text(json.dumps(receipt, sort_keys=True, indent=2) + '\n')
                print(json.dumps(receipt, sort_keys=True), flush=True)
                raise SystemExit(result.returncode)
            finally:
                server.terminate()
                try:
                    server.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    server.kill()
                    server.wait()


if __name__ == '__main__':
    main()
