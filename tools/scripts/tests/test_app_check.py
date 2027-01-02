"""Which app tests a release waits for. No Xcode: the commands are read, not run."""
import contextlib
import io
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).parents[1]))
import app_check
import update_apps

ROOT = Path(__file__).parents[3]


def listing(*devices):
    return json.dumps({'devices': {'runtime': [
        {'name': name, 'udid': udid, 'isAvailable': available} for name, udid, available in devices]}})


WATCH = (app_check.WATCH_NAME, 'WATCH-1', True)


class CommandTests(unittest.TestCase):
    def only(self, command):
        return [part.split(':', 1)[1] for part in command if part.startswith('-only-testing:')]

    def test_a_release_waits_for_the_unit_tests_and_three_journeys(self):
        phone, watch = app_check.commands('P', 'W', Path('/out'))
        self.assertEqual(self.only(phone[1]), ['IronroadTests', *app_check.SCREENS])
        self.assertEqual(len(app_check.SCREENS), 2)
        self.assertEqual(self.only(app_check.first_launch('P', Path('/out'))), [app_check.FIRST_LAUNCH])
        self.assertEqual(self.only(watch[1]), ['IronroadWatchTests'])

    def test_the_full_run_leaves_nothing_out(self):
        full = app_check.commands('P', 'W', Path('/out'), pad='T', full=True)
        tested = [name for _, command in full for name in self.only(command)]
        bundles = re.findall(r'^  (Ironroad\w*Tests):', (ROOT / 'app/project.yml').read_text(), re.M)
        self.assertEqual(sorted(tested), sorted({*bundles, *app_check.PAD_SCREENS}))

    def test_the_ipad_opens_the_same_build_and_keeps_its_own_result(self):
        commands = dict(app_check.commands('P', 'W', Path('/out'), pad='T', full=True))
        phone, pad = commands['iPhone'], commands['iPad']
        def value(command, option): return command[command.index(option) + 1]
        self.assertEqual(value(pad, '-derivedDataPath'), value(phone, '-derivedDataPath'))
        self.assertEqual(value(pad, '-resultBundlePath'), '/out/IronroadPad.xcresult')
        self.assertIn('id=T', value(pad, '-destination'))
        for name in (test.split('/')[1] for test in app_check.PAD_SCREENS):
            self.assertIn(f'final class {name}: XCTestCase', (ROOT / f'app/tests/iOSUITests/{name}.swift').read_text())

    def test_every_screen_test_a_release_waits_for_exists(self):
        # In the class it is named under: xcodebuild says nothing about a name it
        # cannot find, so the release would go ahead without that test.
        source = '\n'.join(path.read_text() for path in sorted((ROOT / 'app/tests/iOSUITests').glob('*.swift')))
        classes = dict(re.findall(r'(?ms)^final class (\w+): XCTestCase \{(.*?)^\}', source))
        for name in (app_check.FIRST_LAUNCH, *app_check.SCREENS):
            target, owner, test = name.split('/')
            self.assertEqual(target, 'IronroadUITests')
            self.assertIn(test, re.findall(r'(?m)^    func (test\w+)\(\)', classes[owner]), name)

    def test_the_schemes_exist(self):
        project = (ROOT / 'app/project.yml').read_text()
        for _, command in app_check.commands('P', 'W', Path('/out'), full=True):
            scheme = command[command.index('-scheme') + 1]
            self.assertRegex(project, rf'(?m)^  {scheme}:')

    def test_builds_stay_in_the_folder_given_and_packages_stay_pinned(self):
        for _, command in app_check.commands('P', 'W', Path('/out'), package_cache=Path('/cache')):
            for option in ('-derivedDataPath', '-clonedSourcePackagesDirPath', '-resultBundlePath'):
                self.assertTrue(command[command.index(option) + 1].startswith('/out/'))
            self.assertEqual(command[command.index('-packageCachePath') + 1], '/cache')
            self.assertIn('-onlyUsePackageVersionsFromResolvedFile', command)

    def test_a_failed_test_is_reported_at_once(self):
        # Xcode otherwise spends up to ten minutes on a report about the Mac first.
        for _, command in app_check.commands('P', 'W', Path('/out'), full=True):
            self.assertEqual(command[command.index('-collect-test-diagnostics') + 1], 'never')

    def test_only_the_compiled_apps_move_to_a_folder_of_their_own(self):
        for _, command in app_check.commands('P', 'W', Path('/out'), build=Path('/internal/apps')):
            self.assertEqual(command[command.index('-derivedDataPath') + 1], '/internal/apps')
            self.assertTrue(command[command.index('-resultBundlePath') + 1].startswith('/out/'))


class SimulatorTests(unittest.TestCase):
    def setUp(self):
        self.disk = self.enterContext(patch.object(app_check.shutil, 'disk_usage',
                                                   return_value=SimpleNamespace(free=15 * 1024**3)))

    def choose(self, text, environment=None, full=False):
        calls = []

        def simctl(*arguments):
            calls.append(arguments)
            return text if arguments[0] == 'list' else 'MADE-1\n'
        return app_check.simulators(simctl, environment or {}, full=full), calls

    def test_both_are_kept_for_this_and_made_the_first_time(self):
        # Not whatever Xcode brought along: the Mac of build 3608 had no Series 11 to find.
        chosen, calls = self.choose(listing((app_check.PHONE_MODEL, 'IN-USE', True),
                                            (app_check.WATCH_MODEL, 'IN-USE-2', True)))
        self.assertEqual(chosen, ('MADE-1', 'MADE-1'))
        self.assertEqual(calls[1:], [('create', app_check.PHONE_NAME, app_check.PHONE_MODEL),
                                     ('create', app_check.WATCH_NAME, app_check.WATCH_MODEL)])

    def test_only_the_full_run_needs_an_ipad(self):
        chosen, calls = self.choose(listing((app_check.PHONE_NAME, 'KEPT-1', True), WATCH), full=True)
        self.assertEqual(chosen, ('KEPT-1', 'WATCH-1', 'MADE-1'))
        self.assertEqual(calls[1:], [('create', app_check.PAD_NAME, app_check.PAD_MODEL)])

    def test_they_are_found_again_the_next_time(self):
        chosen, calls = self.choose(listing((app_check.PHONE_NAME, 'KEPT-1', True), WATCH))
        self.assertEqual((chosen, len(calls)), (('KEPT-1', 'WATCH-1'), 1))

    def test_a_simulator_can_be_named_and_a_wrong_name_is_said(self):
        text = listing(('My phone', 'MINE', True), ('My watch', 'WRIST', True))
        chosen, _ = self.choose(text, {'IRONROAD_PHONE_SIMULATOR': 'My phone', 'IRONROAD_WATCH_SIMULATOR': 'WRIST'})
        self.assertEqual(chosen, ('MINE', 'WRIST'))
        for setting in ('IRONROAD_PHONE_SIMULATOR', 'IRONROAD_WATCH_SIMULATOR'):
            with self.assertRaisesRegex(app_check.AppCheckError, f"'Nobody'.*{setting}"):
                self.choose(text, {setting: 'Nobody'})

    def test_one_that_cannot_be_made_says_why_and_what_can_be_done(self):
        def refuse(command, **_):
            raise subprocess.CalledProcessError(161, command, stderr='Invalid device type: Apple Watch Series 11\n')
        def simctl(*arguments):
            return listing() if arguments[0] == 'list' else app_check.simctl(*arguments)
        with patch.object(app_check.subprocess, 'run', refuse), \
                self.assertRaisesRegex(app_check.AppCheckError, 'Invalid device type.*IRONROAD_PHONE_SIMULATOR'):
            app_check.simulators(simctl, {})

    def test_they_are_not_made_on_a_disk_without_room(self):
        # They go on the Mac's own disk, wherever the apps are compiled.
        self.disk.return_value = SimpleNamespace(free=14 * 1024**3)
        with self.assertRaisesRegex(app_check.AppCheckError, 'Only 14.0 GiB free .*simulator.* 15 are needed'):
            self.choose(listing())
        self.assertEqual(self.disk.call_args.args, (Path.home(),))
        self.choose(listing((app_check.PHONE_NAME, 'KEPT-1', True), WATCH))

    def test_each_is_started_for_its_tests_and_stopped_after_them(self):
        # Xcode gives one 60 seconds to start, whatever it is told. On 22 December 2026 that
        # was too short for a hot Mac, and the tests failed before the first one ran.
        for on, expected in (([], ['bootstatus P -b', 'tests', 'shutdown P']),
                             ([('Mine', 'P', True)], ['bootstatus P -b', 'tests'])):
            order = []

            def simctl(*arguments):
                if arguments[0] == 'list':
                    return listing(*on)
                order.append(' '.join(arguments))
                return ''
            with app_check.running('P', simctl):
                order.append('tests')
            self.assertEqual(order, expected)

    def test_only_its_own_iphone_is_made_as_new(self):
        # The keychain of a simulator that somebody named may hold a sign-in.
        for named, secrets, expected in ((False, False, ['uninstall P uk.co.ollie.ironroad', 'keychain P reset']),
                                         (True, False, []), (False, True, [])):
            order = []
            with tempfile.TemporaryDirectory() as folder, patch.object(app_check, 'ROOT', Path(folder)), \
                    patch.dict(os.environ, {'IRONROAD_PHONE_SIMULATOR': 'Mine'} if named else {}), \
                    contextlib.redirect_stdout(io.StringIO()):
                if not named:
                    os.environ.pop('IRONROAD_PHONE_SIMULATOR', None)
                if secrets:
                    (Path(folder) / 'Secrets').mkdir()
                    (Path(folder) / 'Secrets/worlds.json').touch()
                told = app_check.as_new('P', lambda *arguments: order.append(' '.join(arguments)))
            self.assertEqual((order, bool(told)), (expected, bool(expected)))

    def test_one_that_will_not_stop_does_not_fail_its_tests(self):
        def simctl(*arguments):
            if arguments[0] == 'shutdown':
                raise app_check.AppCheckError('Unable to shutdown device in current state: Shutdown')
            return listing()
        with app_check.running('P', simctl):
            pass

    def test_one_whose_system_is_missing_is_not_used(self):
        chosen, _ = self.choose(listing((app_check.PHONE_NAME, 'KEPT-1', True), (app_check.WATCH_NAME, 'OLD', False)))
        self.assertEqual(chosen, ('KEPT-1', 'MADE-1'))


class RunTests(unittest.TestCase):
    def setUp(self):
        # Whatever this Mac has set, or has left on its disk, must not decide these.
        self.enterContext(patch.dict(os.environ))
        for name in app_check.SETTINGS:
            os.environ.pop(name, None)
        self.disk = self.enterContext(patch.object(app_check.shutil, 'disk_usage',
                                                   return_value=SimpleNamespace(free=11 * 1024**3)))
        self.enterContext(patch.object(app_check, 'TESTS_HANG_ON', Path('/no/such/drive')))
        self.started = []

        @contextlib.contextmanager
        def running(simulator):
            self.started.append(simulator)
            yield
        self.enterContext(patch.object(app_check, 'running', running))
        # The word that a full run leaves for the next release is not this test's to write.
        self.scanned = self.enterContext(patch.object(app_check, 'scans', return_value=True))
        self.tested = {'commit': 'a' * 40, 'changed': False}
        self.enterContext(patch.object(app_check.full_check, 'where', return_value=self.tested))
        self.remembered = self.enterContext(patch.object(app_check.full_check, 'remember'))
        self.made_new = self.enterContext(patch.object(app_check, 'as_new', return_value={}))

    def run_check(self, codes, *arguments):
        codes, ran = list(codes), []
        with tempfile.TemporaryDirectory() as folder, \
                patch.object(app_check, 'simulators',
                             side_effect=lambda full: ('P', 'W', 'T') if full else ('P', 'W')), \
                patch.object(app_check.subprocess, 'run',
                             side_effect=lambda command, **_: ran.append(command) or SimpleNamespace(returncode=codes.pop(0))):
            return app_check.main(['--output', folder, *arguments]), len(ran)

    def test_both_devices_must_pass(self):
        self.assertEqual(self.run_check([0, 0]), (0, 2))
        self.assertEqual(self.run_check([0, 65]), (1, 2))
        self.assertEqual([call.args for call in self.made_new.call_args_list], [('P',), ('P',)])
        self.assertEqual(self.started, ['P', 'W', 'P', 'W'])

    def test_a_release_alone_leaves_out_what_it_does_not_wait_for(self):
        for arguments, expected in (([], ['1', '1']), (['--full'], [None] * 4)):
            told = []
            with tempfile.TemporaryDirectory() as folder, \
                    patch.object(app_check, 'simulators', side_effect=lambda full: ('P', 'W', 'T') if full else ('P', 'W')), \
                    patch.object(app_check.subprocess, 'run',
                                 side_effect=lambda _, env, **__: told.append(env) or SimpleNamespace(returncode=0)):
                self.assertEqual(app_check.main(['--output', folder, *arguments]), 0)
            self.assertEqual([env.get('TEST_RUNNER_RELEASE_CHECK') for env in told], expected)

    def test_a_full_run_has_the_scans_and_leaves_word_whatever_it_found(self):
        self.assertEqual(self.run_check([0, 0]), (0, 2))
        self.scanned.assert_not_called()
        self.remembered.assert_not_called()
        self.assertEqual(self.run_check([0] * 4, '--full'), (0, 4))
        self.remembered.assert_called_with(app_check.ROOT, self.tested, [])
        self.scanned.return_value = False
        self.assertEqual(self.run_check([0, 65, 0, 0], '--full'), (1, 4))
        self.remembered.assert_called_with(app_check.ROOT, self.tested, ['iPad', 'scans of the code'])

    def test_every_scan_that_a_release_leaves_out_is_in_the_full_run(self):
        source = (ROOT / 'tools/scripts/app_check.py').read_text()
        words, = re.findall(r"'--filter', '([^']+)'", source)
        left_out = [path for path in (ROOT / 'game/tests').rglob('*.swift') if '.notBeforeARelease("' in path.read_text()]
        self.assertTrue(left_out)
        for path in left_out:
            suite, = re.findall(r'(?m)^       \.notBeforeARelease\("[^"]+"\)\)\nstruct (\w+)', path.read_text())
            self.assertRegex(suite, words)

    def test_the_tests_look_for_the_same_name(self):
        name, = app_check.FOR_A_RELEASE
        reads = f'environment["{name.removeprefix("TEST_RUNNER_")}"]'
        for helper in ('app/tests/iOS/PhoneWorkoutPresentationTests.swift', 'game/tests/IronroadCoreTests/ReleaseCheck.swift'):
            self.assertIn(reads, (ROOT / helper).read_text())
        self.assertIn('export RELEASE_CHECK=1', (ROOT / 'tools/scripts/test.sh').read_text())

    def test_a_first_launch_is_tried_before_any_other_test_has_used_the_phone(self):
        # The unit tests save made-up sign-ins on it, and the app then rightly takes it for one in use.
        self.made_new.return_value = {'TEST_RUNNER_NEW_PHONE': '1'}
        ran = []
        def run(command, env, **_):
            ran.append(([part.split(':', 1)[1] for part in command if part.startswith('-only-testing:')],
                        'TEST_RUNNER_NEW_PHONE' in env, self.made_new.call_count))
            return SimpleNamespace(returncode=65 if len(ran) == 1 else 0)
        with tempfile.TemporaryDirectory() as folder, patch.object(app_check, 'simulators', return_value=('P', 'W')), \
                patch.object(app_check.subprocess, 'run', side_effect=run), contextlib.redirect_stderr(io.StringIO()) as said:
            self.assertEqual(app_check.main(['--output', folder]), 1)
        self.assertEqual(ran, [([app_check.FIRST_LAUNCH], True, 1), (['IronroadTests', *app_check.SCREENS], False, 2),
                               (['IronroadWatchTests'], False, 2)])
        self.assertIn('a new iPhone tests failed', said.getvalue())
        self.assertEqual(self.started, ['P', 'W'])

    def test_one_try_names_the_faults_of_every_device(self):
        # Version 57 was stopped at the iPhone, and nobody knew how the Watch would have done.
        with contextlib.redirect_stderr(io.StringIO()) as said:
            self.assertEqual(self.run_check([65, 65]), (1, 2))
        self.assertIn('iPhone, Watch tests failed', said.getvalue())
        self.assertEqual(self.started, ['P', 'W'])
        self.started.clear()
        self.assertEqual(self.run_check([65, 0, 0, 0], '--full'), (1, 4))
        self.assertEqual(self.started, ['P', 'T', 'W', 'W'])

    def test_a_second_try_leaves_out_what_the_first_showed_and_a_full_run_never_does(self):
        asked = []
        def plan(named, root, journeys):
            asked.append((named, journeys))
            return {'leftOut': {'Watch': ['IronroadWatchTests/One']}} if named else None
        ran = []
        with patch.object(app_check.app_check_follows, 'plan', plan), \
                patch.object(app_check.app_check_follows, 'without', side_effect=lambda command, names: ran.append(list(names)) or command):
            self.assertEqual(self.run_check([0, 0]), (0, 2))
            os.environ[app_check.app_check_follows.SETTING] = '/runs/one'
            self.assertEqual(self.run_check([0, 0]), (0, 2))
            self.assertEqual(self.run_check([0, 0, 0, 0], '--full'), (0, 4))
        self.assertEqual(asked, [(None, app_check.SCREENS), ('/runs/one', app_check.SCREENS)])
        self.assertEqual(ran, [[], [], [], ['IronroadWatchTests/One'], [], [], [], []])

    def test_a_second_try_has_the_first_launch_again_whatever_it_leaves_out(self):
        self.made_new.return_value = {'TEST_RUNNER_NEW_PHONE': '1'}
        os.environ[app_check.app_check_follows.SETTING] = '/runs/one'
        with patch.object(app_check.app_check_follows, 'plan', return_value={'leftOut': {'iPhone': [app_check.FIRST_LAUNCH]}}):
            self.assertEqual(self.run_check([0, 0, 0]), (0, 3))

    def test_the_folder_for_the_apps_comes_from_the_environment(self):
        used = []
        def commands(*_, build=None, **__):
            used.append(build)
            return []
        for environment in ({}, {'IRONROAD_APP_CHECK_BUILD': '/internal/apps'}):
            with patch.object(app_check, 'commands', commands), patch.dict(os.environ, environment):
                self.run_check([])
        self.assertEqual(used, [None, Path('/internal/apps')])

    def test_apps_are_never_compiled_where_their_tests_would_hang(self):
        # Such a test waits until the release gives up on the whole check, an hour later.
        used = []
        def commands(*_, build=None, **__):
            used.append(build)
            return []
        with tempfile.TemporaryDirectory() as drive, patch.object(app_check, 'TESTS_HANG_ON', Path(drive)), \
                patch.object(app_check, 'commands', commands), contextlib.redirect_stderr(io.StringIO()) as said:
            output = ['--output', f'{drive}/run/app-check']
            self.assertEqual(self.run_check([], *output), (0, 0))
            os.environ['IRONROAD_APP_CHECK_BUILD'] = '/internal/apps'
            self.assertEqual(self.run_check([], *output), (0, 0))
            self.assertEqual(used, [app_check.INTERNAL_BUILD, Path('/internal/apps')])
            os.environ['IRONROAD_APP_CHECK_BUILD'] = f'{drive}/apps'
            self.assertEqual(self.run_check([], *output), (1, 0))
            self.assertIn('IRONROAD_APP_CHECK_BUILD', said.getvalue())

    def test_a_disk_without_room_for_the_apps_is_left_alone(self):
        # The folder above may be on the Mac's own disk, which nothing else in a release watches.
        os.environ['IRONROAD_APP_CHECK_BUILD'] = str(ROOT / 'tools/scripts/not/yet/made')
        for free, expected in ((9 * 1024**3, (1, 0)), (11 * 1024**3, (0, 2))):
            self.disk.return_value = SimpleNamespace(free=free)
            self.assertEqual(self.run_check([0, 0]), expected)
            self.assertEqual(self.disk.call_args.args, (ROOT / 'tools' / 'scripts',))

    def test_apps_that_are_there_already_need_less_room(self):
        # They stay for the next release, which compiles over them.
        with tempfile.TemporaryDirectory() as folder:
            os.environ['IRONROAD_APP_CHECK_BUILD'] = folder
            self.disk.return_value = SimpleNamespace(free=7 * 1024**3)
            self.assertEqual(self.run_check([0, 0]), (1, 0))
            (Path(folder) / 'Build').mkdir()
            self.assertEqual(self.run_check([0, 0]), (0, 2))
            self.disk.return_value = SimpleNamespace(free=5 * 1024**3)
            self.assertEqual(self.run_check([0, 0]), (1, 0))

    def test_the_refusal_never_contradicts_itself(self):
        self.disk.return_value = SimpleNamespace(free=int(9.97 * 1024**3))
        with self.assertRaisesRegex(app_check.AppCheckError, r'Only 9\.9 GiB free .* 10 are needed'):
            app_check.check_room(Path('/out'), 10, 'the compiled apps')

    def test_an_earlier_result_is_kept(self):
        with tempfile.TemporaryDirectory() as folder:
            output = Path(folder) / 'app-check'
            for _ in range(3):
                app_check.fresh_output(output)
                (output / 'Ironroad.xcresult').mkdir()
            self.assertEqual(len(list(output.glob('Ironroad*.xcresult'))), 3)

    def seen_by(self, **options):
        """What a program that a release starts finds in its environment."""
        write = 'import json, os, sys; json.dump(dict(os.environ), open(sys.argv[1], "w"))'
        with tempfile.TemporaryDirectory() as folder:
            output = Path(folder) / 'seen.json'
            update_apps.command([sys.executable, '-c', write, output], build=True, **options)
            return json.loads(output.read_text())

    def test_a_release_hands_its_settings_over_and_no_secret(self):
        # A release runs this through update_apps.command, which passes on only a short list.
        settings = {name: '2' for name in app_check.SETTINGS}
        os.environ.update(settings, HEVY_API_KEY='secret')
        seen = self.seen_by(keep=app_check.SETTINGS)
        self.assertEqual({name: seen.get(name) for name in settings}, settings)
        self.assertNotIn('HEVY_API_KEY', seen)
        source = (ROOT / 'tools/scripts/app_check.py').read_text()
        self.assertEqual(set(re.findall(r'IRONROAD_[A-Z_]+', source)), set(app_check.SETTINGS))

    def test_no_other_part_of_a_release_is_told_them(self):
        # The script tests run beside it, and one of them failed on a Mac that had set the folder.
        os.environ.update({name: '2' for name in app_check.SETTINGS})
        self.assertEqual(set(self.seen_by()) & set(app_check.SETTINGS), set())

    def test_every_build_is_told_where_pillow_is(self):
        # Version 79.2 stopped here: the archive could not fit the Watch's artwork on the M4 Mac mini.
        os.environ.update(IRONROAD_WARDROBE_PYTHON='/a/python3', HEVY_API_KEY='secret')
        seen = self.seen_by()
        self.assertEqual(seen.get('IRONROAD_WARDROBE_PYTHON'), '/a/python3')
        self.assertNotIn('HEVY_API_KEY', seen)


if __name__ == '__main__':
    unittest.main()
