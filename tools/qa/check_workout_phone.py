#!/usr/bin/env python3
"""Prove the workout-only phone loop against a disposable HTTPS QA server.

Build for testing first, without Secrets/worlds.json, and trust the supplied
localhost certificate on a dedicated disposable Simulator whose name contains
QA. This command removes that Simulator's Ironroad app profile, replays the
captured full-body-a training inputs under a fresh ID/current dates, and runs
normal Settings/import/level-up/weigh-in/correction UI actions. It never connects
to Hevy or Fly. Xcode logs contain disposable setup input and remain mode 0600.
The QA server and its temporary database are cleaned up on every exit.
"""
import argparse
import base64
from datetime import datetime, timedelta, timezone
import hashlib
import json
import os
from pathlib import Path
import socket
import ssl
import subprocess
import tempfile
import time
import urllib.error
import urllib.request
import uuid

parser = argparse.ArgumentParser(description=__doc__)
for option in ('server', 'certificate', 'key', 'derived-data', 'output-prefix'):
    parser.add_argument('--' + option, required=True, type=Path)
parser.add_argument('--simulator', required=True,
    help='Disposable Simulator UUID whose name contains QA; boots it and removes its Ironroad app profile.')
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
assert not result_bundle.exists(), 'Use a fresh label so prior evidence is preserved.'
assert server_binary.is_file() and certificate.is_file() and private_key.is_file()
# The caller supplies a dedicated QA Simulator. Refuse an ordinary personal
# device name or an app artifact carrying bundled world credentials.
devices = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devices', '--json']))
device = next(d for group in devices['devices'].values() for d in group if d['udid'] == simulator)
assert 'qa' in device['name'].lower()
if device['state'] == 'Shutdown':
    subprocess.run(['xcrun', 'simctl', 'boot', simulator], check=True, timeout=30)
    subprocess.run(['xcrun', 'simctl', 'bootstatus', simulator, '-b'], check=True, timeout=60,
                   stdout=subprocess.DEVNULL)
else:
    assert device['state'] == 'Booted'
assert not (repository / 'Secrets/worlds.json').exists()
assert not (Path(derived_data) / 'Build/Products/Debug-iphonesimulator/Ironroad.app/BundledWorlds.json').exists()
subprocess.run(['xcrun', 'simctl', 'uninstall', simulator, 'uk.co.ollie.ironroad'],
               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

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

    with (root / 'server.log').open('w') as server_log:
        server = subprocess.Popen([str(server_binary)], env=environment, stdout=server_log, stderr=server_log)
        try:
            deadline = time.monotonic() + 15
            while True:
                assert server.poll() is None, 'Disposable QA server exited before readiness'
                try:
                    request('/health')
                    break
                except (OSError, urllib.error.URLError):
                    assert time.monotonic() < deadline, 'Disposable QA server did not become ready'
                    time.sleep(0.1)
            now = datetime.now(timezone.utc).replace(microsecond=0)
            iso = lambda date: date.isoformat(timespec='seconds').replace('+00:00', 'Z')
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
            assert {value['id'] for value in templates} == template_ids
            request('/dev/hevy/exercise-templates', 'PUT', templates, credentials['webhook'])
            request('/dev/hevy/workouts', 'POST', workout, credentials['webhook'])
            setup = dict(v=1, u=url, r=credentials['read'], a=credentials['write'], n=credentials['notify'])
            code = 'IRONROAD1.' + base64.urlsafe_b64encode(json.dumps(setup, sort_keys=True,
                separators=(',', ':')).encode()).decode().rstrip('=')
            test_environment = environment.copy()
            config = dict(URL=url, READ_KEY=credentials['read'], WRITE_KEY=credentials['write'],
                NOTIFICATION_WRITE_KEY=credentials['notify'], WEBHOOK_SECRET=credentials['webhook'],
                WORKOUT_ID=workout_id, SETUP_CODE=code, EXPERIENCE='workouts')
            test_environment.update({'TEST_RUNNER_IRONROAD_OUTCOME_ACCEPTANCE_' + k: v for k, v in config.items()})
            command = ['xcodebuild', '-project', 'Ironroad.xcodeproj', '-scheme', 'Ironroad',
                '-configuration', 'Debug', '-destination', 'id=' + simulator, '-derivedDataPath', derived_data,
                '-parallel-testing-enabled', 'NO', '-jobs', '2', '-resultBundlePath', str(result_bundle),
                '-only-testing:IronroadUITests/IronroadWorkoutOutcomeAcceptanceTests/testRealWorkoutSkipAndStoredLevelActionReachStats',
                'test-without-building']
            # Xcode records typed setup codes. Keep its log private; public receipts
            # report only evidence and artifact paths, never configuration values.
            with os.fdopen(os.open(test_log, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), 'w') as log:
                result = subprocess.run(command, cwd=repository, env=test_environment,
                    stdout=log, stderr=subprocess.STDOUT, timeout=300)
            state = request('/skills', credential=credentials['read'])
            outcomes = request('/outcomes?state=unseen&limit=20', credential=credentials['read'])
            mass = request('/body-mass', credential=credentials['read'])
            receipt = dict(exitCode=result.returncode, realHTTPS=True, applicationFixtureMode=False,
                experience='workouts', fixture='qa/fixtures/full-body-a.json',
                fixtureSHA256=hashlib.sha256(fixture_bytes).hexdigest(),
                resultBundle=str(result_bundle), privateLog=str(test_log),
                finalTotalLevel=state['totalLevel'], finalMass=mass['averageKilograms'],
                finalUnseenCount=outcomes['unseenCount'], itemCount=len(outcomes['items']))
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
