#!/usr/bin/env python3
"""Play Ironroad's training against a practice server, with nobody watching.

`journeys` runs the screen tests that need such a server: the ones named, or those whose
code this branch changed. It finds what is built, and makes the rest itself.
`phone` runs one of them, on a Simulator and with files you name.
`play` does one whole workout from a routine, on the server alone: forecast, workout,
payment, restart, repeat delivery, a day when Hevy is down, and a changed plan.

Each makes a server and a database of its own, never contacts Hevy, and removes
everything on every way out. See "Play a whole workout" in docs/operations/qa-rig.md.
"""
import argparse
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
import hmac
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import signal
import ssl
import subprocess
import tempfile
import threading
from urllib.parse import quote, urlencode
import uuid

import journeys
from practice_world import (REPOSITORY, PracticeWorld, iso, perform, practice_library, require, runnable, setup_code,
                            xcode_command)

ZONE = 'Europe/London'
APP = 'uk.co.ollie.ironroad'
PLAYERS = ('trained', 'beginner', 'strong', 'runner', 'fading')


# MARK: play

def fully_weighted(routine: dict) -> bool:
    return all(planned.get('weight_kg') for exercise in routine['exercises'] for planned in exercise['sets'])


def chosen_routine(library: dict, asked: str | None) -> dict:
    found = next((routine for routine in library['routines']
                  if (routine['id'] == asked if asked else fully_weighted(routine))), None)
    require(found is not None, 'no such routine in tools/qa/practice/routines.json.')
    # A run is paid as an activity, beside the workout and not in its total, and has no weights to change.
    require(any(planned.get('weight_kg') for exercise in found['exercises'] for planned in exercise['sets']),
            f'{found["title"]} has no lift with a weight, and this plays a lifting workout.')
    return found


def workout_from(forecast: dict, workout_id: str, ended_at: datetime) -> dict:
    """The workout the forecast's own answer describes, set for set, so that what is
    paid can be held against what was promised."""
    names = dict(kind='type', weightKilograms='weight_kg', repetitions='reps',
                 distanceMetres='distance_meters', durationSeconds='duration_seconds')
    return dict(
        id=workout_id, title=forecast['title'], routine_id=forecast['id'],
        start_time=iso(ended_at - timedelta(hours=1)), end_time=iso(ended_at),
        exercises=[dict(
            index=exercise['index'], title=exercise['title'], exercise_template_id=exercise['templateID'],
            sets=[dict({theirs: planned[ours] for ours, theirs in names.items() if planned.get(ours) is not None},
                       index=planned['index']) for planned in exercise['sets']],
        ) for exercise in forecast['exercises']])


def lifts(exercises: list[dict]) -> list:
    """What was lifted, in the server's own words, to compare a forecast with a workout's page."""
    return [(exercise['templateID'], [(planned.get('weightKilograms'), planned.get('repetitions'),
                                       planned.get('distanceMetres'), planned.get('durationSeconds'))
                                      for planned in exercise['sets']]) for exercise in exercises]


def play(world: PracticeWorld, routine_id: str | None) -> None:
    library, _ = practice_library()
    routine = chosen_routine(library, routine_id)

    world.seed()
    past = world.expect('/workouts')['workouts']
    require(len(past) == 32, f'{len(past)} past workouts are in the Log, not 32.')
    require(sum(skill['earnedXP'] for skill in world.expect('/skills')['skills']) > 0, 'eight weeks of training earned nothing.')
    listed = world.expect('/forecast/routines/refresh?' + urlencode(dict(timeZone=ZONE)), 'POST', key='write')
    found = [summary['id'] for folder in listed['folders'] for summary in folder['routines']]
    require(sorted(found) == sorted(value['id'] for value in library['routines']), f'the server lists {found}.')
    print(f'1. Seeded: {len(past)} past workouts scored, {len(found)} routines listed.', flush=True)

    now = world.now()
    query = urlencode(dict(plannedAt=iso(now + timedelta(seconds=60)), timeZone=ZONE, energy='normal'))
    forecast = world.expect(f'/forecast/routines/{quote(routine["id"], safe="")}?{query}')
    require([len(exercise['sets']) for exercise in forecast['exercises']]
            == [len(exercise['sets']) for exercise in routine['exercises']], 'the forecast is missing sets of the routine.')
    session = forecast.get('session')
    require(session and session['xp'] > 0, 'the forecast promises no XP.')
    print(f'2. Forecast for {forecast["title"]}: {session["xp"]:,.1f} XP.', flush=True)

    workout = workout_from(forecast, 'done-' + uuid.uuid4().hex, now)
    count = sum(len(exercise['sets']) for exercise in workout['exercises'])
    print(f'3. Did it: {len(workout["exercises"])} exercises, {count} sets.', flush=True)

    page = world.send(workout)
    require(page['totalXP'] > 0, 'the workout was paid nothing.')
    require(lifts(page['exercises']) == lifts(forecast['exercises']), 'the workout came back with different exercises or sets.')
    paid = {share['skill'] for share in page['attributions']}
    named = {amount['skill'] for amount in session['skills']}
    require(paid == named, f'paid {sorted(paid)}, but the forecast named {sorted(named)}.')
    print(f'4. Scored: every set came back, and it paid {", ".join(sorted(paid))}.', flush=True)

    difference = abs(page['totalXP'] - session['xp']) / session['xp']
    print(f'5. Forecast {session["xp"]:,.1f} XP, paid {page["totalXP"]:,.1f} XP: {difference:.3%} apart.', flush=True)
    require(difference <= 0.01, 'the forecast and the payment differ by more than 1 per cent.')

    address = '/workouts/' + workout['id']
    skills, page = world.expect('/skills'), world.expect(address)
    world.stop()
    world.start()
    require(world.expect('/skills') == skills, 'the skills changed when the server was restarted.')
    require(world.expect(address) == page, 'the workout changed when the server was restarted.')
    print('6. The server was stopped and started: skills and workout are unchanged.', flush=True)

    ingest = world.expect('/dev/ingest/' + workout['id'], key='webhook')
    world.fire_webhook(workout['id'])
    # A delivery that is taken up again is marked in progress before the webhook is answered,
    # so one unchanged reading here already means the repeat was refused.
    world.wait_until_scored(workout['id'])
    require(world.expect('/dev/ingest/' + workout['id'], key='webhook') == ingest, 'the repeated webhook was scored again.')
    same = [row for row in world.expect('/workouts')['workouts'] if row['id'] == workout['id']]
    require(len(same) == 1, f'the workout is in the Log {len(same)} times.')
    require(world.expect('/skills') == skills, 'the repeated webhook moved the skills.')
    print('7. The same webhook again: one workout, one payment.', flush=True)

    # Each of the last three stands alone, so one that fails does not hide the others.
    failures = []
    for step in (play_while_hevy_is_down, change_two_sets, log_a_lift):
        try:
            step(world, forecast)
        except SystemExit as failure:
            print(f'FAILED {step.__name__}: {failure}', flush=True)
            failures.append(step.__name__)
    require(not failures, 'failed: ' + ', '.join(failures))


def play_while_hevy_is_down(world: PracticeWorld, forecast: dict) -> None:
    world.take_hevy_down()
    try:
        # Two hours on, clear of the first workout: two lifts at the same time are one workout.
        world.expect('/dev/clock/advance', 'POST', {'seconds': 7200}, key='webhook')
        page = world.send(workout_from(forecast, 'hevy-down-' + uuid.uuid4().hex, world.now()))
        require(page['totalXP'] > 0, 'a workout done while Hevy was down was paid nothing.')
    finally:
        world.put_templates()
    print(f'8. Hevy down, two hours later: another workout scored, {page["totalXP"]:,.1f} XP.', flush=True)


def change_two_sets(world: PracticeWorld, forecast: dict) -> None:
    planned_at = iso(world.now() + timedelta(days=1))
    plan = world.expect('/forecast/plans', 'POST', dict(routineID=forecast['id'], plannedAt=planned_at, timeZone=ZONE),
                        key='write', status=201)
    exercise = next((value for value in forecast['exercises']
                     if sum(planned.get('weightKilograms') is not None for planned in value['sets']) > 1), None)
    require(exercise is not None, 'no exercise of this routine has two weighted sets to change.')
    weighted = [planned for planned in exercise['sets'] if planned.get('weightKilograms') is not None][-2:]
    overrides = [dict(exerciseIndex=exercise['index'], setIndex=planned['index'], kind=planned['kind'],
                      weightKilograms=planned['weightKilograms'] + 2.5 * step, repetitions=planned['repetitions'])
                 for step, planned in enumerate(weighted, start=1)]
    changed = dict(plannedAt=planned_at, timeZone=ZONE, refreshSource=False, overrides=overrides)
    world.expect('/forecast/plans/' + plan['id'], 'PUT', changed, key='write')
    kept = next((value for value in world.expect('/forecast/plans')['plans'] if value['id'] == plan['id']), None)
    require(kept is not None and kept['overrides'] == overrides, 'the plan did not keep both changed sets.')
    print('9. A plan with two changed sets was saved and read back.', flush=True)


def logged(start: dict, started_at: datetime, ended_at: datetime, keep_both: bool = False) -> dict:
    """The workout START describes, done as planned, as the app sends it."""
    return dict(
        schemaVersion=1, id=str(uuid.uuid4()), routineID=start['routineID'], title=start['title'],
        startedAt=iso(started_at), endedAt=iso(ended_at), keepBoth=keep_both,
        exercises=[dict({name: exercise[name] for name in ('templateID', 'title', 'supersetID') if exercise.get(name) is not None},
                        sets=exercise['targets']) for exercise in start['exercises']])


def log_a_lift(world: PracticeWorld, forecast: dict) -> None:
    """A lift sent as the app's Save sends it: paid once, whatever is sent again and whatever Hevy has."""
    world.pay_as_live(energy=60)
    library, _ = practice_library()
    routine = next(routine for routine in library['routines'] if routine['id'] == forecast['id'])
    lifts = Lifts(world, routine)
    world.expect('/dev/clock/advance', 'POST', {'seconds': 7200}, key='webhook')
    start = world.expect('/train/routines/' + quote(routine['id'], safe=''))
    now = world.now()
    first = logged(start, now - timedelta(minutes=50), now)
    answers = [world.expect('/train/workouts', 'POST', first, key='write') for _ in range(2)]
    require([answer['state'] for answer in answers] == ['scored', 'scored'] and [answer['duplicate'] for answer in answers] == [False, True],
            f'a lift sent twice was answered {answers}.')
    lifts.send_hevys_copy()
    lifts.check(ironroad=1, hevy=0)
    again = logged(start, now - timedelta(minutes=45), now)
    there = world.expect('/train/workouts', 'POST', again, key='write', status=409)
    require(there['error']['code'] == 'already_in_log' and there['workoutID'] == answers[0]['workoutID'], f'the second was answered {there}.')
    world.expect('/train/workouts', 'POST', dict(again, keepBoth=True), key='write')
    lifts.check(ironroad=2, hevy=0)
    print("10. Logged in Ironroad: paid once when sent twice and when Hevy's copy came, and asked about before a second.", flush=True)


class Lifts:
    """What has come into the Log, outings too, and what the skills have gained, since this was made."""

    def __init__(self, world: PracticeWorld, routine: dict):
        self._world, self._routine = world, routine
        self._known, self._xp, self._since = set(self._ids()), world.total_xp(), world.now()

    def _ids(self) -> list[str]:
        return [row['id'] for row in self._world.expect('/workouts')['workouts']]

    def send_hevys_copy(self) -> None:
        """Hevy hands over the same routine, begun as this was made and ended now."""
        workout = perform(self._routine, practice_library()[1], 'copy-' + uuid.uuid4().hex, self._world.now())
        workout['start_time'] = iso(self._since + timedelta(seconds=1))
        self._world.expect('/dev/hevy/workouts', 'POST', workout, key='webhook')
        self._world.fire_webhook(workout['id'])
        self._world.wait_until_scored(workout['id'])   # Also what it says of one it did not pay.

    def check(self, ironroad: int, hevy: int, outings: int = 0, shown: float | None = None, level: int | None = None,
              chestOpened: int | None = None) -> None:
        """So many of each are new in the Log, the server is well, and the skills have what the app showed: the XP they gained
        and their total level. For one lift or outing, check whether it won nothing (0) or the player opened its chest (1)."""
        new = [workout for workout in self._ids() if workout not in self._known]
        ours, out = (sum(workout.startswith(kind) for workout in new) for kind in ('ironroad-', 'activity-health-'))
        require((ours, len(new) - ours - out, out) == (ironroad, hevy, outings),
                f'not {ironroad} from Ironroad, {hevy} from Hevy and {outings} outings in the Log, but {new}.')
        if chestOpened is not None:
            require(type(chestOpened) is int and chestOpened in (0, 1), 'chestOpened must be 0 or 1.')
            require(len(new) == 1 and ours + out == 1, f'checking a chest needs one new Ironroad lift or outing, got {new}.')
            bundles = self._world.expect('/drops')['bundles']
            states = [bundle['state'] for bundle in bundles if bundle['workoutID'] == new[0]]
            # At SessionDropConstants.maximumBundlesListed the list can leave out an opened chest.
            require(states or len(bundles) < 100, f'the full /drops list cannot rule out a chest for {new[0]}.')
            expected = ['opened'] if chestOpened else []
            require(states == expected, f'expected {expected} for {new[0]} in /drops, got {states}.')
        gained = self._world.total_xp() - self._xp
        if shown is not None:
            print(f'   The app showed {shown:,.0f} XP, and the skills gained {gained:,.1f}.', flush=True)
            require(abs(gained - shown) <= 1, 'the app and the server differ by more than 1 XP.')
        if level is not None:
            stands = sum(skill['level'] for skill in self._world.expect('/skills')['skills'])
            require(stands == level, f'the app shows a total level of {level}, and the server has {stands}.')
        self._world.require_health()


# MARK: phone

def installs(simulator: str, before: Path | None, now: Path) -> dict:
    """For an update in the middle of a test: the app of the release before on an iPhone that never had one, and this build
    over it, which leaves all that the app kept, as TestFlight does."""
    def simctl(*arguments: str) -> None:
        subprocess.run(['xcrun', 'simctl', arguments[0], simulator, *arguments[1:]], check=True)

    def first() -> None:
        simctl('uninstall', APP)
        simctl('install', str(before))
    return {'/app/before': first, '/app/update': lambda: simctl('install', str(now))} if before else {}


def control_status(world: PracticeWorld, lifts: Lifts, key: str, offered: str | None, path: str, asked: dict, more: dict = {}) -> int:
    """What a screen test may do to the server, and to the app, from inside the Simulator."""
    if not hmac.compare_digest((offered or '').encode(), key.encode()):
        return 401
    action = {'/server/stop': world.stop, '/server/start': world.start,
              '/hevy/copy': lifts.send_hevys_copy, '/check': lambda: lifts.check(**asked), **more}.get(path)
    if action is None:
        return 404
    action()
    return 204


class Control:
    """The second listener, which stays up while the practice server is stopped."""

    def __init__(self, world: PracticeWorld, lifts: Lifts, certificate: Path, private_key: Path, more: dict = {}):
        self.key = 'qa-control-' + uuid.uuid4().hex
        key = self.key

        class Handler(BaseHTTPRequestHandler):
            timeout = 30

            def do_POST(self) -> None:
                try:
                    asked = json.loads(self.rfile.read(int(self.headers.get('Content-Length') or 0)) or '{}')
                    status = control_status(world, lifts, key, self.headers.get('Authorization'), self.path, asked, more)
                except SystemExit as failure:   # A server that would not start, or a check that fails: say so here, and to the test.
                    print(f'Refused {self.path}:', str(failure).removeprefix('Practice run stopped: '), flush=True)
                    status = 500
                self.send_response(status)
                self.send_header('Content-Length', '0')
                self.end_headers()

            def log_message(self, *_: object) -> None:
                pass

        self._listener = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(certificate, private_key)
        # The handshake waits for the request's own thread, so a connection that says nothing holds up no other.
        self._listener.socket = context.wrap_socket(self._listener.socket, server_side=True, do_handshake_on_connect=False)
        self.url = f'https://localhost:{self._listener.server_address[1]}'
        self.setup_code = setup_code(world.url, world.credentials)

    def __enter__(self) -> 'Control':
        threading.Thread(target=self._listener.serve_forever, daemon=True).start()
        return self

    def __exit__(self, *failure: object) -> None:
        self._listener.shutdown()
        self._listener.server_close()


def require_one_pass(summary: dict, tree: dict, test: str) -> None:
    """Xcode answers 0 when a test name matches nothing, so the result itself is read."""
    counts = dict(totalTestCount=1, passedTests=1, failedTests=0, skippedTests=0, expectedFailures=0)
    require(summary.get('result') == 'Passed' and all(summary.get(name) == count for name, count in counts.items()),
            'exactly one test must run and pass: ' + str({name: summary.get(name) for name in counts}))

    def cases(nodes: list) -> list:
        return [case for node in nodes
                for case in ([node] if node.get('nodeType') == 'Test Case' else []) + cases(node.get('children', []))]

    ran = [case.get('nodeIdentifier') for case in cases(tree.get('testNodes', []))]
    require(ran == [test + '()'], f'{ran} ran, not {test}.')


def require_own_simulator(name: str) -> None:
    """The app on it is removed and its keychain emptied, so it must be one a roadmap card made for itself."""
    require(re.match(r'[a-z0-9]+(-[a-z0-9]+)+ ', name), f'{name} is not named after a roadmap card, as in "sh-train-run iPhone".')


def prepare_simulator(simulator: str, derived_data: Path, certificate: Path) -> None:
    """The Simulator as a new phone: no Ironroad, no saved connection, and the practice certificate trusted."""
    devices = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devices', '--json']))
    device = next((value for group in devices['devices'].values() for value in group if value['udid'] == simulator), None)
    require(device is not None, 'there is no such Simulator.')
    require_own_simulator(device['name'])
    require(not (REPOSITORY / 'Secrets/worlds.json').exists(), 'Secrets/worlds.json must be absent.')
    app = derived_data / 'Build/Products/Debug-iphonesimulator/Ironroad.app'
    require(app.is_dir(), f'there is no built app at {app}.')
    require(not (app / 'BundledWorlds.json').exists(), 'the built app carries the keys of a real server.')
    if device['state'] != 'Booted':
        subprocess.run(['xcrun', 'simctl', 'boot', simulator], check=True)
        subprocess.run(['xcrun', 'simctl', 'bootstatus', simulator, '-b'], check=True, stdout=subprocess.DEVNULL)
    # Quiet when it was never installed. The keychain outlives the app, and would give this run
    # the last one's connection, to a server that is gone.
    subprocess.run(['xcrun', 'simctl', 'uninstall', simulator, APP], check=True)
    subprocess.run(['xcrun', 'simctl', 'keychain', simulator, 'reset'], check=True)
    subprocess.run(['xcrun', 'simctl', 'keychain', simulator, 'add-root-cert', str(certificate)], check=True)


def phone(world: PracticeWorld, options: argparse.Namespace) -> None:
    log, bundle = (options.output_prefix.resolve().with_suffix(suffix) for suffix in ('.log', '.xcresult'))
    require(not log.exists() and not bundle.exists(), 'use a fresh --output-prefix, so earlier evidence is kept.')
    log.parent.mkdir(parents=True, exist_ok=True)
    derived_data = options.derived_data.resolve(strict=True)
    prepare_simulator(options.simulator, derived_data, options.certificate)
    more = installs(options.simulator, options.before, derived_data / 'Build/Products/Debug-iphonesimulator/Ironroad.app')
    library = json.loads(options.routines.read_text()) if options.routines else practice_library()[0]
    routine = chosen_routine(library, options.routine) if options.routine else library['routines'][0]
    if options.player == 'trained':
        world.seed(library=library)
        # Low enough to cost XP, so that a preview that forgot it would be seen.
        world.pay_as_live(energy=15)
    else:
        world.seed_player(options.player)
    with Control(world, Lifts(world, routine), options.certificate, options.key, more) as control, walking(options):
        run_test(settings_for(options.player, world, control, routine), options, log, bundle, derived_data)


@contextmanager
def walking(options: argparse.Namespace):
    """Near 0,0 and nobody's road, for a run that the Simulator's own GPS measures."""
    location = ['xcrun', 'simctl', 'location', options.simulator]
    if options.walking:
        subprocess.run([*location, 'start', '--speed=4', '--interval=1', '0.001,0.001', '0.05,0.001'], check=True)
    try:
        yield
    finally:
        if options.walking:
            subprocess.run([*location, 'clear'], check=False)


def settings_for(player: str, world: PracticeWorld, control: Control, routine: dict) -> dict[str, str]:
    """What the test reads. The older ones have names of their own for the same things."""
    read, write = world.credentials['read'], world.credentials['write']
    values = dict(
        PRACTICE=dict(SETUP_CODE=control.setup_code, CONTROL=control.url, CONTROL_KEY=control.key,
                      ROUTINE_ID=routine['id'], ROUTINE_TITLE=routine['title']),
        ACCEPTANCE=dict(URL=world.url, READ_KEY=read, WRITE_KEY=write, EXPECT='knockout' if player == 'beginner' else 'win'),
        DECAY_ACCEPTANCE=dict(URL=world.url, READ_KEY=read, SETUP_CODE=control.setup_code, SKILL='prayer'),
        TASK6_QA=dict(URL=world.url, READ_KEY=read, WRITE_KEY=write))
    return {f'TEST_RUNNER_IRONROAD_{group}_{name}': value for group, named in values.items() for name, value in named.items()}


def run_test(settings: dict[str, str], options: argparse.Namespace, log: Path, bundle: Path, derived_data: Path) -> None:
    print(f'Seeded. Running {options.test}.', flush=True)
    environment = {name: value for name, value in os.environ.items() if not name.startswith('TEST_RUNNER_IRONROAD_')}
    environment.update(settings)
    command = xcode_command(journeys.identifier(options.test), options.simulator, derived_data, bundle)
    limit = journeys.time_limit(journeys.SECONDS)
    # Xcode records what the test types, the setup code with it: the log is private.
    with os.fdopen(os.open(log, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), 'w') as output:
        try:
            finished = subprocess.run(command, cwd=REPOSITORY, env=environment, stdout=output,
                                      stderr=subprocess.STDOUT, timeout=limit)
        except subprocess.TimeoutExpired:
            raise SystemExit(f'Practice run stopped: the test was still running after {limit:.0f} seconds. See {log}') from None
    require(finished.returncode == 0 and bundle.is_dir(),
            '\n'.join(['the test failed.', *journeys.faults(log)[:1], f'See {log} and {bundle}']))
    summary, tree = (json.loads(subprocess.check_output(
        ['xcrun', 'xcresulttool', 'get', 'test-results', kind, '--path', str(bundle)])) for kind in ('summary', 'tests'))
    require_one_pass(summary, tree, options.test)
    print(f'Passed: {options.test}, one test, on the practice server. {bundle}', flush=True)


def asked_to_stop(*_: object) -> None:
    raise SystemExit('Practice run stopped: asked to stop.')


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest='command', required=True)
    journeys.add_options(commands.add_parser('journeys', help='the screen tests that need a practice server'))
    for name in ('play', 'phone'):
        command = commands.add_parser(name)
        for option in ('server', 'certificate', 'key'):
            command.add_argument('--' + option, required=True, type=Path)
        command.add_argument('--routine', help='a routine ID from tools/qa/practice/routines.json')
        if name == 'phone':
            command.add_argument('--test', required=True, help='Class/testName')
            command.add_argument('--simulator', required=True, help='UDID; its name starts with a roadmap card, as in "sh-train-run iPhone"')
            command.add_argument('--derived-data', required=True, type=Path)
            command.add_argument('--output-prefix', required=True, type=Path, help='for the log and the result bundle')
            command.add_argument('--routines', type=Path, help='a file of other routines, such as tools/qa/practice/short-rests.json')
            command.add_argument('--panel', action='store_true', help="switch on the Lock Screen's panel, which the practice server leaves off")
            command.add_argument('--before', type=Path, help='the Ironroad.app of the release before, for a test that updates it')
            command.add_argument('--walking', action='store_true', help='have the Simulator walk while the test runs')
            command.add_argument('--player', choices=PLAYERS, default='trained', help='who plays; eight weeks of training unless told')
    options = parser.parse_args()

    # Being asked to stop is one more way out, and clears up like the others. So is a closed
    # terminal, unless the run was started with nohup to outlive it.
    signal.signal(signal.SIGTERM, asked_to_stop)
    if signal.getsignal(signal.SIGHUP) != signal.SIG_IGN:
        signal.signal(signal.SIGHUP, asked_to_stop)
    if options.command == 'journeys':
        journeys.main(options)
        return
    settings = {}
    if options.command == 'phone' and options.panel:
        settings.update(IRONROAD_TRAIN_PARTS='lift,lockScreen')
    if options.command == 'phone' and options.player == 'fading':
        settings.update(DECAY_DIGEST_ENABLED='true')
    with tempfile.TemporaryDirectory(prefix='ironroad-server-') as folder, \
            PracticeWorld(runnable(options.server, Path(folder)), options.certificate, options.key, settings) as world:
        if options.command == 'play':
            play(world, options.routine)
        else:
            phone(world, options)


if __name__ == '__main__':
    main()
