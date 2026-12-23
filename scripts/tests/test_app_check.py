"""Which app tests a release waits for. No Xcode: the commands are read, not run."""
import json
from pathlib import Path
import re
import sys
import tempfile
import unittest
from unittest.mock import patch
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).parents[1]))
import app_check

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
        source = (ROOT / 'Tests/iOSUITests/IronroadUISmokeTests.swift').read_text()
        for name in app_check.SCREENS:
            self.assertRegex(source, r'func ' + name.rsplit('/', 1)[1] + r'\(\)')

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


class SimulatorTests(unittest.TestCase):
    def choose(self, text, environment=None):
        calls = []

        def simctl(*arguments):
            calls.append(arguments)
            return text if arguments[0] == 'list' else 'MADE-1\n'
        return app_check.simulators(simctl, environment or {}), calls

    def test_the_iphone_is_one_kept_for_this_and_made_the_first_time(self):
        chosen, calls = self.choose(listing(('iPhone 17 Pro', 'IN-USE', True), WATCH))
        self.assertEqual(chosen, ('MADE-1', 'WATCH-1'))
        self.assertEqual(calls[-1], ('create', app_check.PHONE_NAME, app_check.PHONE_MODEL))

    def test_it_is_found_again_the_next_time(self):
        chosen, calls = self.choose(listing((app_check.PHONE_NAME, 'KEPT-1', True), WATCH))
        self.assertEqual((chosen, len(calls)), (('KEPT-1', 'WATCH-1'), 1))

    def test_a_simulator_can_be_named_and_a_wrong_name_is_said(self):
        text = listing(('My phone', 'MINE', True), ('My watch', 'WRIST', True))
        chosen, _ = self.choose(text, {'IRONROAD_PHONE_SIMULATOR': 'My phone', 'IRONROAD_WATCH_SIMULATOR': 'WRIST'})
        self.assertEqual(chosen, ('MINE', 'WRIST'))
        with self.assertRaisesRegex(app_check.AppCheckError, 'Nobody'):
            self.choose(text, {'IRONROAD_PHONE_SIMULATOR': 'Nobody'})

    def test_one_whose_system_is_missing_is_not_used(self):
        with self.assertRaisesRegex(app_check.AppCheckError, 'IRONROAD_WATCH_SIMULATOR'):
            self.choose(listing((app_check.WATCH_NAME, 'OLD', False)))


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

    def test_an_earlier_result_is_kept(self):
        with tempfile.TemporaryDirectory() as folder:
            output = Path(folder) / 'app-check'
            for _ in range(3):
                app_check.fresh_output(output)
                (output / 'Ironroad.xcresult').mkdir()
            self.assertEqual(len(list(output.glob('Ironroad*.xcresult'))), 3)


if __name__ == '__main__':
    unittest.main()
