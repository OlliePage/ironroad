"""Which app tests a release waits for. No Xcode: the commands are read, not run."""
import json
import os
from pathlib import Path
import re
import sys
import tempfile
import unittest
from unittest.mock import patch
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).parents[1]))
import app_check
import update_apps

ROOT = Path(__file__).parents[2]


def listing(*devices):
    return json.dumps({'devices': {'runtime': [
        {'name': name, 'udid': udid, 'isAvailable': available} for name, udid, available in devices]}})


WATCH = (app_check.WATCH_NAME, 'WATCH-1', True)


class CommandTests(unittest.TestCase):
    def only(self, command):
        return [part.split(':', 1)[1] for part in command if part.startswith('-only-testing:')]

    def test_a_release_waits_for_every_unit_test_and_four_screen_tests(self):
        phone, watch = app_check.commands('P', 'W', Path('/out'))
        self.assertEqual(self.only(phone[1]), ['IronroadTests', *app_check.SCREENS])
        self.assertEqual(len(app_check.SCREENS), 4)
        self.assertEqual(self.only(watch[1]), ['IronroadWatchTests'])

    def test_the_full_run_leaves_nothing_out(self):
        full = app_check.commands('P', 'W', Path('/out'), full=True)
        tested = [name for _, command in full for name in self.only(command)]
        bundles = re.findall(r'^  (Ironroad\w*Tests):', (ROOT / 'project.yml').read_text(), re.M)
        self.assertEqual(sorted(tested), sorted(set(bundles)))

    def test_every_screen_test_a_release_waits_for_exists(self):
        # In the class it is named under: xcodebuild says nothing about a name it
        # cannot find, so the release would go ahead without that test.
        source = '\n'.join(path.read_text() for path in sorted((ROOT / 'Tests/iOSUITests').glob('*.swift')))
        classes = dict(re.findall(r'(?ms)^final class (\w+): XCTestCase \{(.*?)^\}', source))
        for name in app_check.SCREENS:
            target, owner, test = name.split('/')
            self.assertEqual(target, 'IronroadUITests')
            self.assertIn(test, re.findall(r'(?m)^    func (test\w+)\(\)', classes[owner]), name)

    def test_the_schemes_exist(self):
        project = (ROOT / 'project.yml').read_text()
        for _, command in app_check.commands('P', 'W', Path('/out'), full=True):
            scheme = command[command.index('-scheme') + 1]
            self.assertRegex(project, rf'(?m)^  {scheme}:')

    def test_builds_stay_in_the_folder_given_and_packages_stay_pinned(self):
        for _, command in app_check.commands('P', 'W', Path('/out'), package_cache=Path('/cache')):
            for option in ('-derivedDataPath', '-clonedSourcePackagesDirPath', '-resultBundlePath'):
                self.assertTrue(command[command.index(option) + 1].startswith('/out/'))
            self.assertEqual(command[command.index('-packageCachePath') + 1], '/cache')
            self.assertIn('-onlyUsePackageVersionsFromResolvedFile', command)

    def test_a_slow_mac_has_time_to_start_a_simulator(self):
        # A hot Mac runs at a fifth of its speed or less. A hang is still caught: the
        # release has a limit of its own for the whole check.
        for _, command in app_check.commands('P', 'W', Path('/out'), full=True):
            self.assertGreaterEqual(int(command[command.index('-destination-timeout') + 1]), 600)

    def test_only_the_compiled_apps_move_to_a_folder_of_their_own(self):
        for _, command in app_check.commands('P', 'W', Path('/out'), build=Path('/internal/apps')):
            self.assertEqual(command[command.index('-derivedDataPath') + 1], '/internal/apps')
            self.assertTrue(command[command.index('-resultBundlePath') + 1].startswith('/out/'))


class SimulatorTests(unittest.TestCase):
    def choose(self, text, environment=None):
        calls = []

        def simctl(*arguments):
            calls.append(arguments)
            return text if arguments[0] == 'list' else 'MADE-1\n'
        return app_check.simulators(simctl, environment or {}), calls

    def test_both_are_kept_for_this_and_made_the_first_time(self):
        # Not whatever Xcode brought along: the Mac of build 3608 had no Series 11 to find.
        chosen, calls = self.choose(listing((app_check.PHONE_MODEL, 'IN-USE', True),
                                            (app_check.WATCH_MODEL, 'IN-USE-2', True)))
        self.assertEqual(chosen, ('MADE-1', 'MADE-1'))
        self.assertEqual(calls[1:], [('create', app_check.PHONE_NAME, app_check.PHONE_MODEL),
                                     ('create', app_check.WATCH_NAME, app_check.WATCH_MODEL)])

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

    def test_one_whose_system_is_missing_is_not_used(self):
        chosen, _ = self.choose(listing((app_check.PHONE_NAME, 'KEPT-1', True), (app_check.WATCH_NAME, 'OLD', False)))
        self.assertEqual(chosen, ('KEPT-1', 'MADE-1'))


class RunTests(unittest.TestCase):
    def run_check(self, codes, *arguments):
        codes, ran = list(codes), []
        with tempfile.TemporaryDirectory() as folder, \
                patch.object(app_check, 'simulators', return_value=('P', 'W')), \
                patch.object(app_check.subprocess, 'run',
                             side_effect=lambda command, **_: ran.append(command) or SimpleNamespace(returncode=codes.pop(0))):
            return app_check.main(['--output', folder, *arguments]), len(ran)

    def test_both_devices_must_pass(self):
        self.assertEqual(self.run_check([0, 0]), (0, 2))
        self.assertEqual(self.run_check([0, 65]), (1, 2))

    def test_a_release_stops_at_the_first_failure_and_the_full_run_carries_on(self):
        self.assertEqual(self.run_check([65]), (1, 1))
        self.assertEqual(self.run_check([65, 0, 0], '--full'), (1, 3))

    def test_the_folder_for_the_apps_comes_from_the_environment(self):
        used = []
        def commands(*_, build=None, **__):
            used.append(build)
            return []
        for environment in ({}, {'IRONROAD_APP_CHECK_BUILD': '/internal/apps'}):
            with patch.object(app_check, 'commands', commands), patch.dict(os.environ, environment):
                self.run_check([])
        self.assertEqual(used, [None, Path('/internal/apps')])

    def test_a_disk_without_room_for_the_apps_is_left_alone(self):
        # The folder above may be on the Mac's own disk, which nothing else in a release watches.
        for free, expected in ((9 * 1024**3, (1, 0)), (11 * 1024**3, (0, 2))):
            with patch.object(app_check.shutil, 'disk_usage', return_value=SimpleNamespace(free=free)) as asked, \
                    patch.dict(os.environ, {'IRONROAD_APP_CHECK_BUILD': str(ROOT / 'scripts/not/yet/made')}):
                self.assertEqual(self.run_check([0, 0]), expected)
            self.assertEqual(asked.call_args.args, (ROOT / 'scripts',))

    def test_an_earlier_result_is_kept(self):
        with tempfile.TemporaryDirectory() as folder:
            output = Path(folder) / 'app-check'
            for _ in range(3):
                app_check.fresh_output(output)
                (output / 'Ironroad.xcresult').mkdir()
            self.assertEqual(len(list(output.glob('Ironroad*.xcresult'))), 3)

    def test_a_release_hands_its_settings_over_and_no_secret(self):
        # A release runs this through update_apps.command, which passes on only a short list.
        settings = {name: name.lower() for name in app_check.SETTINGS}
        write = 'import json, os, sys; json.dump(dict(os.environ), open(sys.argv[1], "w"))'
        with tempfile.TemporaryDirectory() as folder, \
                patch.dict(os.environ, {**settings, 'HEVY_API_KEY': 'secret'}):
            output = Path(folder) / 'seen.json'
            update_apps.command([sys.executable, '-c', write, output], build=True)
            seen = json.loads(output.read_text())
        self.assertEqual({name: seen.get(name) for name in settings}, settings)
        self.assertNotIn('HEVY_API_KEY', seen)
        source = (ROOT / 'scripts/app_check.py').read_text()
        self.assertEqual(set(re.findall(r'IRONROAD_[A-Z_]+', source)), set(app_check.SETTINGS))


if __name__ == '__main__':
    unittest.main()
