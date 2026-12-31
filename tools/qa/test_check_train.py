"""The practice workout program's own rules; no server, Simulator or network is started."""
import base64
from copy import deepcopy
from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import signal
import tempfile
import unittest
from unittest.mock import MagicMock, Mock, patch

import practice_world
import check_train

REPOSITORY = Path(__file__).resolve().parents[2]
NOW = datetime(2026, 12, 27, 18, 0, tzinfo=timezone.utc)
TEST = 'IronroadJourneyTests/testALiftFromStartToPaid'
SUMMARY = dict(result='Passed', totalTestCount=1, passedTests=1, failedTests=0, skippedTests=0, expectedFailures=0)
CASE = dict(nodeType='Test Case', result='Passed', nodeIdentifier=TEST + '()',
            nodeIdentifierURL='test://com.apple.xcode/Ironroad/IronroadUITests/' + TEST)
TREE = dict(testNodes=[dict(nodeType='Test Plan', children=[CASE])])


def parse(text):
    return datetime.fromisoformat(text.replace('Z', '+00:00'))


class PerformTests(unittest.TestCase):
    templates = {'lift': dict(id='lift', is_custom=False), 'own': dict(id='own', is_custom=True),
                 'far': dict(id='far', is_custom=False)}

    def perform(self, *exercises, strength=1.0):
        routine = dict(id='r-one', title='One', exercises=list(exercises))
        return practice_world.perform(routine, self.templates, 'Done-ONE', NOW, strength)

    @staticmethod
    def exercise(template, **values):
        return dict(index=0, title=template, exercise_template_id=template, rest_seconds=90,
                    sets=[dict(index=0, type='normal', **values)])

    def test_performs_a_routine_as_planned(self):
        done = self.perform(self.exercise('lift', weight_kg=80, reps=8), self.exercise('own', reps=6), strength=0.82)
        self.assertEqual([e['exercise_template_id'] for e in done['exercises']], ['lift'])
        self.assertEqual(done['exercises'][0]['sets'][0]['weight_kg'], 65.0)
        self.assertEqual((done['id'], done['routine_id'], done['title']), ('done-one', 'r-one', 'One'))
        self.assertEqual(parse(done['end_time']), NOW)
        self.assertEqual(parse(done['end_time']) - parse(done['start_time']), timedelta(hours=1))

        half = self.perform(self.exercise('lift', weight_kg=122.5, reps=5), strength=0.5)
        self.assertEqual(half['exercises'][0]['sets'][0]['weight_kg'], 62.5, 'halves go up, as they do in Swift')

        ranged = self.perform(self.exercise('lift', weight_kg=90, rep_range=dict(start=8, end=10)))
        self.assertEqual(ranged['exercises'][0]['sets'][0]['reps'], 8)

        run = self.perform(self.exercise('far', distance_meters=5000, duration_seconds=1620), strength=0.82)
        self.assertEqual(run['exercises'][0]['sets'][0],
                         dict(index=0, type='normal', distance_meters=5000, duration_seconds=1620))

    def test_history_is_in_order_and_past(self):
        library, templates = practice_world.practice_library()
        workouts = practice_world.history(library, templates, NOW)
        self.assertEqual(len(workouts), 32)
        ends = [parse(workout['end_time']) for workout in workouts]
        self.assertEqual(ends, sorted(set(ends)))
        self.assertLess(ends[-1], NOW)
        self.assertEqual({workout['routine_id'] for workout in workouts},
                         {routine['id'] for routine in library['routines'][:4]})
        ids = [workout['id'] for workout in workouts]
        self.assertEqual(len(set(ids)), 32)
        for value in ids:
            self.assertEqual(value, value.lower())
            self.assertNotIn('/', value)

    def test_setup_code_carries_what_the_app_reads(self):
        keys = dict(read='read-key', write='write-key', notify='notify-key', webhook='webhook-secret')
        code = practice_world.setup_code('https://localhost:8443', keys)
        prefix, _, body = code.partition('.')
        self.assertEqual(prefix, 'IRONROAD1')
        plain = base64.urlsafe_b64decode(body + '=' * (-len(body) % 4)).decode()
        self.assertEqual(json.loads(plain), dict(v=1, u='https://localhost:8443', r='read-key', a='write-key', n='notify-key'))
        self.assertNotIn('webhook-secret', plain)


class WorldTests(unittest.TestCase):
    def test_the_world_is_removed_after_a_failure(self):
        ended = Mock()
        ended.poll.return_value = 1
        ended.wait.return_value = 1
        with tempfile.TemporaryDirectory() as directory:
            files = [Path(directory) / name for name in ('server', 'crt', 'key')]
            for file in files:
                file.touch()
            with patch('ssl.create_default_context'), patch('subprocess.Popen', return_value=ended) as popen:
                with self.assertRaises(SystemExit):
                    with practice_world.PracticeWorld(*files):
                        self.fail('A server that ended must not be used.')
            folder = Path(popen.call_args.kwargs['env']['QA_DATA_DIR']).parent
            self.assertFalse(folder.exists())

    def test_a_server_that_dies_says_so(self):
        """Its log goes with its folder, so the refusal must carry the last of it."""
        process = Mock()
        process.poll.return_value = None

        def started(*_, stdout, **__):
            stdout.write('Fatal error: the last words\n')
            return process

        with tempfile.TemporaryDirectory() as directory:
            files = [Path(directory) / name for name in ('server', 'crt', 'key')]
            for file in files:
                file.touch()
            with patch('ssl.create_default_context'), patch('subprocess.Popen', side_effect=started), \
                    patch.object(practice_world.PracticeWorld, 'request', return_value=(200, None)) as request, \
                    practice_world.PracticeWorld(*files) as world:
                request.side_effect = ConnectionRefusedError()
                with self.assertRaises(SystemExit) as refusal:
                    world.expect('/skills')
        self.assertIn('/skills', str(refusal.exception))
        self.assertIn('the last words', str(refusal.exception))


class PhoneTests(unittest.TestCase):
    def test_one_passing_case_is_required(self):
        check_train.require_one_pass(SUMMARY, TREE, TEST)
        other = deepcopy(TREE)
        other['testNodes'][0]['children'][0]['nodeIdentifier'] = 'IronroadJourneyTests/testAnother()'
        for summary, tree in [
            (dict(SUMMARY, totalTestCount=0, passedTests=0), dict(testNodes=[])),
            (dict(SUMMARY, totalTestCount=2, passedTests=2), dict(testNodes=[CASE, CASE])),
            (dict(SUMMARY, passedTests=0, skippedTests=1), TREE),
            (dict(SUMMARY, passedTests=0, expectedFailures=1), TREE),
            (SUMMARY, other),
        ]:
            with self.subTest(summary=summary, tree=tree), self.assertRaises(SystemExit):
                check_train.require_one_pass(summary, tree, TEST)

    def test_bundled_worlds_are_refused_before_touching_a_device(self):
        with tempfile.TemporaryDirectory() as folder, patch('check_train.for_test') as use:
            app = Path(folder) / 'Build/Products/Debug-iphonesimulator/Ironroad.app'
            app.mkdir(parents=True)
            (app / 'BundledWorlds.json').touch()
            options = Mock(derived_data=Path(folder), output_prefix=Path(folder) / 'run')
            with self.assertRaisesRegex(SystemExit, 'keys of a real server'):
                check_train.phone(Mock(), options)
            use.assert_not_called()

    def test_the_routines_of_another_file_are_the_ones_sent(self):
        short = REPOSITORY / 'tools/qa/practice/short-rests.json'
        world = Mock(now=Mock(return_value=NOW), credentials=dict(read='r', write='w'))
        world.put_routines = lambda library: practice_world.PracticeWorld.put_routines(world, library)
        world.seed = lambda **asked: practice_world.PracticeWorld.seed(world, weeks=0, **asked)
        options = Mock(routines=short, routine=None, player='trained', walking=False, before=None)
        with patch('check_train.for_test'), patch('check_train.Control', MagicMock()), patch('check_train.Lifts'), patch('check_train.run_test') as run, \
                tempfile.TemporaryDirectory() as folder:
            options.output_prefix, options.derived_data = Path(folder) / 'run', Path(folder)
            (Path(folder) / "Build/Products/Debug-iphonesimulator/Ironroad.app").mkdir(parents=True)
            check_train.phone(world, options)
        library = json.loads(short.read_text())
        world.expect.assert_any_call('/dev/hevy/routines', 'PUT', library, key='webhook')
        self.assertEqual(run.call_args.args[0]['TEST_RUNNER_IRONROAD_PRACTICE_ROUTINE_ID'], library['routines'][0]['id'])

    def test_a_failure_says_where_and_never_the_key(self):
        """Xcode writes what a test was typing into the line that says it failed."""
        typed = "/x/Tests/PracticeServer.swift:70: error: -[T t] : Failed to type 'IRONROAD1.c2VjcmV0'\n"
        def failed(*_, stdout, **__):
            stdout.write('Test Case started\n' + typed)
            return Mock(returncode=65)
        with tempfile.TemporaryDirectory() as folder, patch('subprocess.run', side_effect=failed), \
                patch('check_train.xcode_command', return_value=[]), self.assertRaises(SystemExit) as refusal:
            check_train.run_test({}, Mock(test=TEST), Path(folder) / 'log', Path(folder) / 'bundle', Path(folder))
        self.assertIn("PracticeServer.swift:70: Failed to type '<key>", str(refusal.exception))
        self.assertNotIn('c2VjcmV0', str(refusal.exception))

    def test_the_control_needs_its_key(self):
        world, lifts = Mock(), Mock()
        for offered in (None, '', 'wrong'):
            self.assertEqual(check_train.control_status(world, lifts, 'right', offered, '/server/stop', {}), 401)
        world.stop.assert_not_called()
        self.assertEqual(check_train.control_status(world, lifts, 'right', 'right', '/elsewhere', {}), 404)
        self.assertEqual(check_train.control_status(world, lifts, 'right', 'right', '/server/stop', {}), 204)
        world.stop.assert_called_once_with()
        self.assertEqual(check_train.control_status(world, lifts, 'right', 'right', '/check', dict(ironroad=1, hevy=0)), 204)
        lifts.check.assert_called_once_with(ironroad=1, hevy=0)

    def test_an_update_keeps_what_the_app_before_it_kept(self):
        world, lifts, more = Mock(), Mock(), check_train.installs(Mock(udid='ONE'), Path('old.app'), Path('new.app'))
        with patch('subprocess.run') as run:
            for path in ('/app/before', '/app/update'):
                self.assertEqual(check_train.control_status(world, lifts, 'right', 'right', path, {}, more), 204)
        self.assertEqual([call.args[0][2:] for call in run.call_args_list],
                         [['uninstall', 'ONE', check_train.APP], ['install', 'ONE', 'old.app'], ['install', 'ONE', 'new.app']])
        self.assertEqual(check_train.installs(Mock(udid='ONE'), None, Path('new.app')), {})

    def test_a_workout_paid_twice_or_not_as_shown_is_refused(self):
        world, rows = Mock(), [dict(id='h1-r')]
        world.expect.side_effect = lambda _: dict(workouts=rows)
        world.total_xp.return_value = 100.0
        lifts = check_train.Lifts(world, {})
        rows += [dict(id='ironroad-1'), dict(id='activity-health-1')]
        world.total_xp.return_value = 350.4
        lifts.check(ironroad=1, hevy=0, outings=1, shown=250)
        world.require_health.assert_called_once_with()
        for asked in (dict(ironroad=1, hevy=0, outings=1, shown=248), dict(ironroad=1, hevy=1, outings=1), dict(ironroad=2, hevy=0, outings=1),
                      dict(ironroad=1, hevy=1), dict(ironroad=1, hevy=0, outings=2)):
            with self.subTest(asked=asked), self.assertRaises(SystemExit):
                lifts.check(**asked)

    def test_the_chest_belongs_to_the_new_outing_or_lift(self):
        for workout, outings in (('activity-health-run', 1), ('ironroad-lift', 0)):
            rows = [dict(id='old')]
            past = dict(workoutID='old', state='opened')
            bundles = [past]
            world = Mock(**{'total_xp.return_value': 0.0})
            world.expect.side_effect = {'/workouts': dict(workouts=rows), '/drops': dict(bundles=bundles)}.__getitem__
            lifts = check_train.Lifts(world, {})
            rows.append(dict(id=workout))
            asked = dict(ironroad=1 - outings, hevy=0, outings=outings)
            lifts.check(**asked, chestOpened=0)
            bundles.append(dict(workoutID=workout, state='opened'))
            lifts.check(**asked, chestOpened=1)
            for flag, states in ((1, []), (1, ['pending']), (1, ['unopened']), (1, ['opened', 'opened']),
                                 (0, ['pending']), (0, ['unopened']), (0, ['opened'])):
                bundles[:] = [past] + [dict(workoutID=workout, state=state) for state in states]
                with self.subTest(workout=workout, flag=flag, states=states), self.assertRaises(SystemExit):
                    lifts.check(**asked, chestOpened=flag)

    def test_the_chest_check_refuses_to_guess(self):
        rows, bundles = [], []
        world = Mock(**{'total_xp.return_value': 0.0})
        world.expect.side_effect = {'/workouts': dict(workouts=rows), '/drops': dict(bundles=bundles)}.__getitem__
        lifts = check_train.Lifts(world, {})
        rows.append(dict(id='ironroad-lift'))
        for flag in (-1, 2, False, 0.0, '0'):
            with self.subTest(flag=flag), self.assertRaises(SystemExit):
                lifts.check(ironroad=1, hevy=0, chestOpened=flag)
        bundles.extend(dict(workoutID=f'old-{i}', state='unopened') for i in range(100))
        with self.assertRaises(SystemExit):
            lifts.check(ironroad=1, hevy=0, chestOpened=0)
        bundles.clear()
        rows.append(dict(id='activity-health-run'))
        with self.assertRaises(SystemExit):
            lifts.check(ironroad=1, hevy=0, outings=1, chestOpened=0)

    def test_a_level_that_is_not_the_servers_is_refused(self):
        world = Mock(**{'total_xp.return_value': 0.0})
        world.expect.side_effect = lambda path: dict(workouts=[]) if path == '/workouts' else dict(skills=[dict(level=40), dict(level=2)])
        lifts = check_train.Lifts(world, {})
        lifts.check(ironroad=0, hevy=0, level=42)
        with self.assertRaises(SystemExit):
            lifts.check(ironroad=0, hevy=0, level=41)

    def test_what_the_live_server_has_off_is_on_only_when_asked_for(self):
        arguments = ['check_train.py', 'phone', '--server', 's', '--certificate', 'c', '--key', 'k', '--test', 'T/t',
                     '--simulator', 'u', '--derived-data', 'd', '--output-prefix', 'o']
        for asked, settings in (([], {}), (['--panel'], dict(IRONROAD_TRAIN_PARTS='lift,lockScreen')),
                                (['--player', 'fading'], dict(DECAY_DIGEST_ENABLED='true'))):
            before = {value: signal.getsignal(value) for value in (signal.SIGTERM, signal.SIGHUP)}
            try:
                with self.subTest(asked=asked), patch('sys.argv', arguments + asked), patch('check_train.phone'), \
                        patch('check_train.runnable'), patch('check_train.PracticeWorld', return_value=MagicMock()) as world:
                    check_train.main()
                    self.assertEqual(world.call_args.args[3], settings)
            finally:
                for value, handler in before.items():
                    signal.signal(value, handler)


class StoppedTests(unittest.TestCase):
    def test_being_stopped_from_outside_still_clears_up(self):
        """Closing the terminal sends SIGHUP, which by itself ends Python with no clearing-up at all."""
        arguments = ['check_train.py', 'play', '--server', 's', '--certificate', 'c', '--key', 'k']
        for number in (signal.SIGTERM, signal.SIGHUP):
            before = {value: signal.getsignal(value) for value in (signal.SIGTERM, signal.SIGHUP)}
            world = MagicMock()
            signal.signal(signal.SIGHUP, signal.SIG_DFL)   # As in a terminal, however these tests were started.
            try:
                with self.subTest(signal=number.name), patch('sys.argv', arguments), \
                        patch('check_train.runnable'), patch('check_train.PracticeWorld', return_value=world), \
                        patch('check_train.play', side_effect=lambda *_: os.kill(os.getpid(), number)):
                    with self.assertRaises(SystemExit):
                        check_train.main()
                    world.__exit__.assert_called_once()
            finally:
                for value, handler in before.items():
                    signal.signal(value, handler)


if __name__ == '__main__':
    unittest.main()
