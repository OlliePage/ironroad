#!/usr/bin/env python3
"""Exercise the built QA CLI against a real isolated HTTPS QA server."""
import argparse
from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import socket
import sqlite3
import ssl
import subprocess
import tempfile
import time
import urllib.error
import urllib.request


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ('server', 'client', 'certificate', 'key'):
        parser.add_argument('--' + option, required=True, type=Path)
    args = parser.parse_args()
    server_binary = args.server.resolve(strict=True)
    client_binary = args.client.resolve(strict=True)
    certificate = args.certificate.resolve(strict=True)
    private_key = args.key.resolve(strict=True)
    with tempfile.TemporaryDirectory(prefix='ironroad-qa-cli-proof-') as directory:
        root = Path(directory)
        fixtures = root / 'fixtures'
        fixtures.mkdir()
        with socket.socket() as available:
            available.bind(('127.0.0.1', 0))
            port = available.getsockname()[1]
        url = f'https://localhost:{port}'
        webhook = 'Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8'
        read_key = 'qa-read-1234567890abcdefghijklmnopqrstuv'
        environment = os.environ.copy()
        environment.update(QA_DATA_DIR=str(root / 'data'), QA_FIXTURES_DIR=str(fixtures),
            QA_TLS_CERTIFICATE=str(certificate), QA_TLS_PRIVATE_KEY=str(private_key),
            QA_SERVER_URL=url, PORT=str(port), HEVY_WEBHOOK_SECRET=webhook, READ_API_KEY=read_key,
            APP_WRITE_API_KEY='qa-write-1234567890abcdefghijklmnopqrstuv',
            NOTIFICATION_WRITE_API_KEY='qa-notify-1234567890abcdefghijklmnopqrstuv',
            BODY_MASS_KG='80', PUSH_ENABLED='false', IRONROAD_IMPORT_INTERVAL_SECONDS='0',
            WORKOUT_XP_FINALIZATION_POLICY='immediateNeutral', LOG_LEVEL='critical')
        context = ssl.create_default_context(cafile=str(certificate))

        def request(path, method='GET', value=None, credential=None):
            data = None if value is None else json.dumps(value).encode()
            headers = {} if credential is None else {'Authorization': credential}
            if data is not None:
                headers['Content-Type'] = 'application/json'
            with urllib.request.urlopen(urllib.request.Request(url + path, data=data,
                    headers=headers, method=method), context=context, timeout=2) as response:
                body = response.read()
                return json.loads(body) if body else None

        def command(arguments, expected=0):
            result = subprocess.run([str(client_binary), *arguments], env=environment,
                capture_output=True, text=True, timeout=15)
            assert result.returncode == expected, f'{arguments[0]} expected exit {expected}; got {result.returncode}: {result.stderr[:512]}'
            if expected == 0:
                return json.loads(result.stdout.strip().splitlines()[-1])

        with (root / 'server.log').open('w') as log:
            server = subprocess.Popen([str(server_binary)], env=environment, stdout=log, stderr=log)
            try:
                deadline = time.monotonic() + 15
                while True:
                    assert server.poll() is None, 'Isolated QA server exited before readiness'
                    try:
                        request('/health')
                        break
                    except (OSError, urllib.error.URLError):
                        assert time.monotonic() < deadline, 'Isolated QA server did not become ready'
                        time.sleep(0.1)
                now = datetime.now(timezone.utc).replace(microsecond=0)
                iso = lambda instant: instant.isoformat(timespec='seconds').replace('+00:00', 'Z')
                workout = dict(id='qa-cli-workout', title='QA bench', start_time=iso(now - timedelta(minutes=30)),
                    end_time=iso(now - timedelta(minutes=1)), exercises=[dict(title='Bench',
                    exercise_template_id='qa-bench', sets=[dict(type='normal', weight_kg=50, reps=8)])])
                template = dict(id='qa-bench', title='Bench', type='weight_reps',
                    primary_muscle_group='chest', secondary_muscle_groups=['triceps'], is_custom=False)
                request('/dev/hevy/exercise-templates', 'PUT', [template], webhook)
                request('/dev/hevy/workouts', 'POST', workout, webhook)
                request('/webhooks/hevy', 'POST', {'workoutId': workout['id']}, webhook)
                deadline = time.monotonic() + 10
                while request('/dev/ingest/' + workout['id'], credential=webhook)['state'] != 'completed':
                    assert time.monotonic() < deadline, 'Workout did not complete through live QA ingest'
                    time.sleep(0.1)
                replay = command(['replay', '--from', workout['id']])
                assert replay['workoutsReplayed'] == 1 and replay['levelsChanged'] == {}
                workout['exercises'][0]['sets'][0]['reps'] = 18
                (fixtures / 'revision.json').write_text(json.dumps(workout))
                revision = ['revise', 'revision', '--revision', 'cli-edit-1']
                assert command(revision)['applied'] is True
                assert command(revision) == {'applied': False, 'run': None}
                measured = iso(now - timedelta(hours=1)).replace('Z', '.123Z')
                reading_id = 'mass-00000000-0000-0000-0000-000000000123'
                weighing = ['weigh-in', '40', '--at', measured, '--id', reading_id]
                first = command(weighing)
                assert first['measuredAt'] == measured, 'CLI changed explicit millisecond measurement time'
                assert first['duplicate'] is False
                repeated = command(weighing)
                assert repeated['duplicate'] is True and repeated['replayed'] is False
                assert repeated['projectionRunID'] == first['projectionRunID']
                command(['weigh-in', '41', '--at', measured, '--id', reading_id], expected=1)
                assert command(['revise', 'revision', '--revision', 'cli-delete-1', '--delete'])['applied'] is True
                assert request('/skills', credential=read_key)['totalLevel'] == 15
                with sqlite3.connect(root / 'data' / 'qa.sqlite') as database:
                    readings = database.execute('SELECT COUNT(*) FROM body_mass_reading').fetchone()[0]
                    assert readings == 1
                    assert database.execute('PRAGMA foreign_key_check').fetchall() == []
                print(json.dumps(dict(realHTTPS=True, replay=True, revisionRetry=True,
                    millisecondWeighIn=True, duplicateSameAudit=True, conflictingWriteRefused=True,
                    deletion=True, finalTotalLevel=15, bodyMassReadings=readings), sort_keys=True))
            finally:
                server.terminate()
                try:
                    server.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    server.kill()
                    server.wait()


if __name__ == '__main__':
    main()
