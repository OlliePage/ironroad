"""The practice server and its data, for programs that play Ironroad with nobody watching.

`PracticeWorld` starts a fresh `ironroad-qa-server` on this Mac with keys and a
database of its own, and removes all of it afterwards. The server never contacts
Hevy: the made-up routines and exercises in `tools/qa/practice/` stand in for it.
Standard library only.
"""
import contextlib
from contextlib import ExitStack
from datetime import datetime, timedelta, timezone
import importlib.util
import json
import math
import os
from pathlib import Path
import shutil
import socket
import sqlite3
import ssl
import subprocess
import tempfile
import time
import urllib.error
import urllib.request
import uuid

REPOSITORY = Path(__file__).resolve().parents[2]
PRACTICE = REPOSITORY / 'tools/qa/practice'


def require(condition: object, message: str) -> None:
    """Stops the run with a plain sentence. Not `assert`, which python -O drops."""
    if not condition:
        raise SystemExit('Practice run stopped: ' + message)


def runnable(server: Path, folder: Path) -> Path:
    """The server itself, or a copy of it in `folder` that is signed again. As it is built macOS kills it at once
    ("the practice server ended before it was ready"). It is then unsigned, or signed for a debugger."""
    signature = subprocess.run(['codesign', '--display', '--entitlements', '-', '--xml', str(server)], capture_output=True)
    if signature.returncode == 0 and not signature.stdout:
        return server
    copy = Path(shutil.copy2(server, folder))
    for bundle in server.parent.glob('*.bundle'):
        shutil.copytree(bundle, folder / bundle.name)
    subprocess.run(['codesign', '--force', '--sign', '-', str(copy)], check=True, capture_output=True)
    return copy


def built_tests(derived_data: Path) -> Path:
    found = sorted((derived_data / 'Build/Products').glob('Ironroad_*.xctestrun'), key=lambda file: file.stat().st_mtime)
    require(found, f'{derived_data} has no tests that are built: xcodebuild build-for-testing leaves them there.')
    return found[-1]


def xcode_command(test: str, simulator: str, derived_data: Path, bundle: Path) -> list[str]:
    """Runs one test that is already built. It opens no project, so it loads no packages, and two can run side by side."""
    return ['xcodebuild', 'test-without-building', '-xctestrun', str(built_tests(derived_data)),
            '-destination', 'id=' + simulator, '-derivedDataPath', str(bundle.with_suffix('.work')),
            '-resultBundlePath', str(bundle), '-parallel-testing-enabled', 'NO',
            '-collect-test-diagnostics', 'never',   # Xcode can take ten minutes over it after a test that failed.
            '-only-testing:' + test]


def iso(date: datetime) -> str:
    return date.astimezone(timezone.utc).replace(microsecond=0).isoformat().replace('+00:00', 'Z')


def practice_library() -> tuple[dict, dict[str, dict]]:
    """The routines file as Hevy's pages have it, and the exercises by ID."""
    library = json.loads((PRACTICE / 'routines.json').read_text())
    templates = json.loads((PRACTICE / 'exercise-templates.json').read_text())
    return library, {template['id']: template for template in templates}


def perform(routine: dict, templates: dict[str, dict], workout_id: str, ended_at: datetime, strength: float = 1.0) -> dict:
    """The routine done as planned: a Hevy workout one hour long.

    Weights are scaled by `strength` to the nearest 2.5 kg, halves up, as Swift's
    `.rounded()` does and Python's `round()` does not. A repetition range uses its
    lower end, the one count the planner scores. Exercises the player made up
    themselves are left out, as the forecast demo's own history leaves them out.
    """
    def performed(planned: dict) -> dict:
        values = {key: planned[key] for key in ('index', 'type', 'distance_meters', 'duration_seconds')
                  if planned.get(key) is not None}
        if planned.get('weight_kg') is not None:
            values['weight_kg'] = math.floor(planned['weight_kg'] * strength / 2.5 + 0.5) * 2.5
        repetitions = planned.get('reps') or (planned.get('rep_range') or {}).get('start')
        if repetitions:
            values['reps'] = repetitions
        return values

    exercises = [dict(index=exercise['index'], title=exercise['title'],
                      exercise_template_id=exercise['exercise_template_id'],
                      sets=[performed(planned) for planned in exercise['sets']])
                 for exercise in routine['exercises'] if not templates[exercise['exercise_template_id']]['is_custom']]
    # Lower case, because the practice server keeps each workout in a file named after its ID.
    return dict(id=workout_id.lower(), title=routine['title'], routine_id=routine['id'],
                start_time=iso(ended_at - timedelta(hours=1)), end_time=iso(ended_at), exercises=exercises)


def history(library: dict, templates: dict, now: datetime, weeks: int = 8) -> list[dict]:
    """The same four routines every week, getting stronger; oldest first, the last one yesterday."""
    days = (0, 1, 3, 5)
    first = now - timedelta(days=1 + 7 * (weeks - 1) + days[-1])
    return [perform(routine, templates, f'h{week}-{routine["id"]}', first + timedelta(days=7 * week + day),
                    strength=0.82 + week * 0.022)
            for week in range(weeks) for day, routine in zip(days, library['routines'][:4])]


def setup_code(url: str, credentials: dict[str, str]) -> str:
    """The one paste that connects the app. It carries keys: never print it."""
    # By path: `tools` is not a package, and the script is the one place that knows the format.
    spec = importlib.util.spec_from_file_location('ironroad_setup_code', REPOSITORY / 'tools/connection/setup_code.py')
    script = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(script)
    return script.encode(url, credentials['read'], credentials['write'], credentials['notify'])


class PracticeWorld:
    """A practice server of its own, used with `with`.

    `stop` and `start` keep the port, the keys and the data, as a server that was
    restarted does. Leaving the `with` removes everything, however it is left.
    """

    def __init__(self, server: Path, certificate: Path, key: Path, settings: dict[str, str] | None = None):
        self._server, self._certificate, self._key = (Path(path).resolve(strict=True) for path in (server, certificate, key))
        self._settings = settings or {}
        self._context = ssl.create_default_context(cafile=str(self._certificate))
        self._process: subprocess.Popen | None = None
        with socket.socket() as available:
            available.bind(('127.0.0.1', 0))
            port = available.getsockname()[1]
        self.url = f'https://localhost:{port}'
        self.credentials = {name: f'qa-{name}-{uuid.uuid4().hex}' for name in ('read', 'write', 'notify', 'webhook', 'operator')}
        self._environment = dict(
            # Not the caller's whole environment, which may hold a real server's settings.
            {name: os.environ[name] for name in ('PATH', 'HOME', 'TMPDIR') if name in os.environ},
            QA_TLS_CERTIFICATE=str(self._certificate), QA_TLS_PRIVATE_KEY=str(self._key),
            QA_SERVER_URL=self.url, PORT=str(port), HEVY_WEBHOOK_SECRET=self.credentials['webhook'],
            READ_API_KEY=self.credentials['read'], APP_WRITE_API_KEY=self.credentials['write'],
            NOTIFICATION_WRITE_API_KEY=self.credentials['notify'], OPERATOR_API_KEY=self.credentials['operator'], HEVY_API_KEY='qa-never-contacts-hevy',
            BODY_MASS_KG='80', PUSH_ENABLED='false', IRONROAD_IMPORT_INTERVAL_SECONDS='0',
            WORKOUT_XP_FINALIZATION_POLICY='immediateNeutral', LOG_LEVEL='critical')
        self._environment.update(self._settings)

    def __enter__(self) -> 'PracticeWorld':
        with ExitStack() as cleanup:
            self._root = Path(cleanup.enter_context(tempfile.TemporaryDirectory(prefix='ironroad-practice-')))
            self._environment.update(QA_DATA_DIR=str(self._root / 'data'))
            cleanup.callback(self.stop)
            self.start()
            # Only now is the clearing-up handed to `__exit__`; a start that failed has already done it.
            self._cleanup = cleanup.pop_all()
        return self

    def __exit__(self, *failure: object) -> None:
        self._cleanup.close()

    def start(self) -> None:
        require(self._process is None, 'the practice server is already running.')
        log = self._root / 'server.log'
        with os.fdopen(os.open(log, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600), 'a') as output:
            self._process = subprocess.Popen([str(self._server)], env=self._environment, stdout=output,
                                             stderr=output, umask=0o077)
        deadline = time.monotonic() + 120
        while True:
            require(self._process.poll() is None, 'the practice server ended before it was ready.\n' + self._last_lines(log))
            try:
                if self.request('/health')[0] == 200:
                    return
            except OSError:
                pass   # Not listening yet.
            require(time.monotonic() < deadline, 'the practice server was not ready within two minutes.')
            time.sleep(0.1)

    def stop(self) -> None:
        process, self._process = self._process, None
        if process is None:
            return
        process.terminate()
        try:
            process.wait(timeout=10)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()

    def _last_lines(self, log: Path) -> str:
        text = '\n'.join(log.read_text(errors='replace').splitlines()[-10:])
        for secret in self.credentials.values():
            text = text.replace(secret, '<key>')
        return text

    def request(self, path: str, method: str = 'GET', value: object = None, credential: str | None = None) -> tuple[int, object]:
        """The status and the decoded body. A refusal is an answer, not an error; no answer at all raises `OSError`."""
        headers = {} if credential is None else {'Authorization': credential}
        body = None if value is None else json.dumps(value).encode()
        if body is not None:
            headers['Content-Type'] = 'application/json'
        request = urllib.request.Request(self.url + path, data=body, headers=headers, method=method)
        try:
            with urllib.request.urlopen(request, context=self._context, timeout=60) as response:
                status, data = response.status, response.read()
        except urllib.error.HTTPError as refusal:
            with refusal:
                status, data = refusal.code, refusal.read()
        return status, json.loads(data) if data else None

    def expect(self, path: str, method: str = 'GET', value: object = None, key: str = 'read', status: int = 200) -> object:
        """The body of an answer that must have `status`. `key` names one of `credentials`."""
        try:
            answered, body = self.request(path, method, value, self.credentials[key])
        except OSError as failure:
            # Its log is removed with its folder, so the last of it is given here.
            raise SystemExit(f'Practice run stopped: {method} {path.split("?")[0]} was not answered ({failure}).\n'
                             + self._last_lines(self._root / 'server.log')) from None
        require(answered == status, f'{method} {path.split("?")[0]} answered {answered}, not {status}: {body}')
        return body

    def pay_as_live(self, energy: int) -> None:
        """From now on workouts are paid by the player's Energy, as on the live server, and a phone has
        just said how much there is. The history is sent without any Energy, so it is seeded first, and a
        workout that began before this has none to go by, which the health report warns of."""
        self.stop()
        self._environment['WORKOUT_XP_FINALIZATION_POLICY'] = 'energyEvidence'
        self.start()
        snapshot, now = str(uuid.uuid4()), iso(self.now())
        self.expect('/energy/snapshots/' + snapshot, 'PUT', dict(
            schemaVersion=1, snapshotID=snapshot, storeInstanceID=str(uuid.uuid4()), ledgerRevision=1, energyRulesVersion=3,
            balance=energy, asOf=now, workoutCursor=0, passiveAnchor=now, sleepSource='assumed', timeZoneIdentifier='Europe/London'),
            key='write')

    def total_xp(self) -> float:
        return sum(skill['totalXP'] for skill in self.expect('/skills')['skills'])

    def require_health(self) -> None:
        """The report that sends the owner a message when it is not ok. It answers 503 when it is critical."""
        _, report = self.request('/health/report', credential=self.credentials['operator'])
        wrong = [signal for signal in report.get('signals', []) if signal['status'] != 'ok']
        require(report.get('status') == 'ok', f'the health report says {report.get("status")}: {wrong}')

    def put_templates(self) -> None:
        templates = json.loads((PRACTICE / 'exercise-templates.json').read_text())
        self.expect('/dev/hevy/exercise-templates', 'PUT', templates, key='webhook')

    def put_routines(self, library: dict) -> None:
        self.expect('/dev/hevy/routines', 'PUT', library, key='webhook')

    def take_hevy_down(self) -> None:
        """From now on Hevy's exercise list cannot be read, as on a day when Hevy is down."""
        stashed = self._root / 'data/stash/exercise-templates.json'
        require(stashed.is_file(), 'there is no stashed exercise list to take away.')
        stashed.unlink()

    def now(self) -> datetime:
        """The practice clock, which a test may have moved on."""
        return datetime.fromisoformat(self.expect('/dev/clock', key='webhook')['now'].replace('Z', '+00:00'))

    def seed(self, weeks: int = 8, library: dict | None = None) -> None:
        """The exercise list, the routines or those of another `library`, then the history through the
        real webhook, its news already read."""
        self.put_templates()
        self.put_routines(library or practice_library()[0])
        for workout in history(*practice_library(), self.now(), weeks):
            self.send(workout)
        self.read_the_news()

    def seed_player(self, player: str) -> None:
        """Somebody who has not trained for eight weeks. Each is as docs/operations/qa-rig.md found them."""
        now = self.now()
        if player == 'strong':   # One captured session, sixty times: wins at the moor den.
            fixtures = REPOSITORY / 'tools/qa/fixtures'
            captured = json.loads((fixtures / 'full-body-a.json').read_text())
            used = {exercise['exercise_template_id'] for exercise in captured['exercises']}
            self.expect('/dev/hevy/exercise-templates', 'PUT', [template for template in json.loads(
                (fixtures / 'exercise-templates.json').read_text()) if template['id'] in used], key='webhook')
            for days in range(120, 0, -2):
                began, ended = iso(now - timedelta(days=days, hours=1)), iso(now - timedelta(days=days))
                self.send(dict(captured, id=f'strong-{days}', start_time=began, end_time=ended, created_at=ended, updated_at=ended))
            self.read_the_news()
        elif player == 'runner':   # Four long runs, for the Endurance that running away takes.
            for days in (8, 6, 4, 2):
                run, began = str(uuid.uuid4()), now - timedelta(days=days)
                self.expect('/activities/health', 'POST', dict(
                    submissionID='health-' + run, workoutUUID=run, sourceRevision=1, activity='running', startedAt=iso(began),
                    endedAt=iso(began + timedelta(minutes=100)), activeSeconds=6000, distanceMetres=20000,
                    method='performanceDistance', formulaVersion=6), key='write')
            self.read_the_news()
        elif player == 'fading':   # Prayer's seven days of grace have just ended, so level 5 falls to 4 within two.
            self.expect('/awards/derived', 'POST', dict(
                awardID='derived-' + str(uuid.uuid4()), source='healthkit.mindful-minutes', skill='prayer', xp=408,
                occurredAt=iso(now - timedelta(days=7.5)), formulaVersion=5), key='write')
        else:
            require(player == 'beginner', f'there is no player called {player}.')
        if player != 'fading':
            self.stand_at_the_moor_den()

    def stand_at_the_moor_den(self) -> None:
        """The server opens a fight only with what the latest walk met, and the fight journeys give the
        app a journey of its own, so the walk to the den is written down here. It costs one Move Point."""
        with contextlib.closing(sqlite3.connect(self._root / 'data/qa.sqlite', timeout=10)) as database, database:
            database.execute('''INSERT INTO journey_spend (user_id, ordinal, region_id, from_leg, to_leg, cost, spent_at)
                                VALUES ('owner', 1, 'lowlands', 0, 8, 1, ?)''', (self.now().timestamp(),))

    def read_the_news(self) -> None:
        """What a player who trained for eight weeks has long since seen. Left unread, the app
        opens on old results and celebrations, which cover whatever a screen test came for."""
        while results := self.expect('/outcomes?state=unseen&limit=50')['items']:
            for result in results:
                self.expect(f'/outcomes/{result[result["kind"]]["id"]}/seen', 'POST', {'schemaVersion': 1}, key='notify')
        # Twenty at a time: the route takes a body of 4 KiB at most.
        while notices := self.expect('/diaries')['notices'][:20]:
            self.expect('/diaries/seen', 'POST', {'taskIDs': [notice['taskID'] for notice in notices]}, key='write')

    def send(self, workout: dict) -> dict:
        """Hands over a finished workout as Hevy does, waits until it is scored and returns its page."""
        self.expect('/dev/hevy/workouts', 'POST', workout, key='webhook')
        self.fire_webhook(workout['id'])
        self.wait_until_scored(workout['id'])
        return self.expect('/workouts/' + workout['id'])

    def fire_webhook(self, workout_id: str) -> None:
        self.expect('/webhooks/hevy', 'POST', {'workoutId': workout_id}, key='webhook')

    def wait_until_scored(self, workout_id: str) -> None:
        deadline = time.monotonic() + 60
        while True:
            ingest = self.expect('/dev/ingest/' + workout_id, key='webhook')
            if ingest['state'] == 'completed':
                return
            require(ingest['state'] != 'failed', f'{workout_id} was not scored: {ingest.get("error")}')
            require(time.monotonic() < deadline, f'{workout_id} was still not scored after a minute.')
            time.sleep(0.05)
