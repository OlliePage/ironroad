"""Acceptance-runner controls; no Simulator, server or network is started."""
from copy import deepcopy
from datetime import datetime
import io
import json
from pathlib import Path
import runpy
import stat
import subprocess
import tempfile
import unittest
from unittest.mock import Mock, patch
from urllib.parse import urlsplit


SCRIPT = Path(__file__).with_name('check_workout_phone.py')
TEST_ID = 'IronroadUITests/IronroadWorkoutOutcomeAcceptanceTests/testRealWorkoutSkipAndStoredLevelActionReachStats'
SUMMARY = dict(result='Passed', totalTestCount=1, passedTests=1,
               failedTests=0, skippedTests=0, expectedFailures=0)
TESTS = dict(testNodes=[dict(nodeType='Test Plan', children=[dict(
    nodeType='Test Case', result='Passed',
    nodeIdentifier=TEST_ID.split('/', 1)[1] + '()',
    nodeIdentifierURL='test://com.apple.xcode/Ironroad/' + TEST_ID)])])


class WorkoutPhoneRunnerTests(unittest.TestCase):
    def run_harness(self, *, summary=None, tests=None, bundle=True, mass=None,
                    total_level=15, unseen=0, items=None, xcode_exit=0,
                    uninstall_exit=0, installed=True, xcode_timeout=False, unreadable_bundle=False):
        summary = deepcopy(SUMMARY if summary is None else summary)
        tests = deepcopy(TESTS if tests is None else tests)
        mass = deepcopy(mass if mass is not None else dict(
            averageKilograms=82.4, latest=dict(kilograms=82.4, source='manual')))
        server = Mock()
        server.poll.return_value = None
        server.wait.return_value = 0
        requests = []
        output = io.StringIO()

        with tempfile.TemporaryDirectory(prefix='ironroad-phone-runner-control-') as directory:
            root = Path(directory)
            for name in ('ironroad-qa-server', 'localhost.crt', 'localhost.key'):
                (root / name).touch()
            derived = root / 'build'
            (derived / 'Build/Products/Debug-iphonesimulator/Ironroad.app').mkdir(parents=True)
            prefix = root / 'receipt'
            argv = [str(SCRIPT), '--server', str(root / 'ironroad-qa-server'),
                    '--certificate', str(root / 'localhost.crt'), '--key', str(root / 'localhost.key'),
                    '--derived-data', str(derived), '--simulator', 'disposable-qa',
                    '--output-prefix', str(prefix)]

            def check_output(command, **kwargs):
                if command[:4] == ['xcrun', 'simctl', 'list', 'devices']:
                    value = dict(devices={'iOS': [dict(udid='disposable-qa', name='Ironroad QA', state='Booted')]})
                elif command[:3] == ['xcrun', 'simctl', 'listapps']:
                    return b'private app list passed directly to plutil'
                elif command[0] == 'plutil':
                    value = {'uk.co.ollie.ironroad': {}} if installed else {}
                elif command[:4] == ['xcrun', 'xcresulttool', 'get', 'test-results']:
                    if unreadable_bundle:
                        return b'not a result summary'
                    value = summary if command[4] == 'summary' else tests
                else:
                    self.fail('Unexpected external command in phone runner control.')
                return json.dumps(value).encode()

            def run(command, **kwargs):
                if command[0] == 'xcodebuild':
                    if xcode_timeout:
                        raise subprocess.TimeoutExpired(command, 300)
                    if bundle:
                        Path(command[command.index('-resultBundlePath') + 1]).mkdir()
                    return subprocess.CompletedProcess(command, xcode_exit)
                if command[:3] == ['xcrun', 'simctl', 'uninstall']:
                    if uninstall_exit and kwargs.get('check'):
                        raise subprocess.CalledProcessError(uninstall_exit, command)
                    return subprocess.CompletedProcess(command, uninstall_exit)
                self.fail('Unexpected external action in phone runner control.')

            def urlopen(request, **kwargs):
                path = urlsplit(request.full_url).path
                requests.append((path, None if request.data is None else json.loads(request.data)))
                value = {'/skills': dict(totalLevel=total_level, kinetics=dict(balance=0, remainderUnits=0)),
                         '/outcomes': dict(unseenCount=unseen, items=[] if items is None else items, outcomes=[]),
                         '/body-mass': mass}.get(path)
                return io.BytesIO(b'' if value is None else json.dumps(value).encode())

            with patch('sys.argv', argv), patch('sys.stdout', output), \
                 patch('subprocess.check_output', side_effect=check_output), \
                 patch('subprocess.run', side_effect=run) as process, \
                 patch('subprocess.Popen', return_value=server) as popen, \
                 patch('ssl.create_default_context'), patch('urllib.request.urlopen', side_effect=urlopen):
                try:
                    runpy.run_path(str(SCRIPT), run_name='__main__',
                        init_globals={'_IRONROAD_MANAGED_WORKER': {'fixture': True}})
                except SystemExit as error:
                    exit_code = error.code
                except subprocess.TimeoutExpired:
                    exit_code = 'timed out'
                else:
                    self.fail('The runner did not report an exit status.')

            receipt_path = prefix.with_suffix('.json')
            receipt = json.loads(receipt_path.read_text()) if receipt_path.exists() else None
            if popen.called:
                server.terminate.assert_called_once()
                server.wait.assert_called_once()
                environment = popen.call_args.kwargs['env']
                self.assertFalse(Path(environment['QA_DATA_DIR']).parent.exists(), 'Temporary QA data must be removed.')
                public = output.getvalue() + (receipt_path.read_text() if receipt else '')
                for name in ('READ_API_KEY', 'APP_WRITE_API_KEY', 'NOTIFICATION_WRITE_API_KEY', 'HEVY_WEBHOOK_SECRET'):
                    self.assertNotIn(environment[name], public, 'Public receipt exposed a credential.')
                for call in process.call_args_list:
                    if call.args[0][0] == 'xcodebuild':
                        self.assertNotIn(call.kwargs['env']['TEST_RUNNER_IRONROAD_OUTCOME_ACCEPTANCE_SETUP_CODE'], public)
                log = prefix.with_suffix('.log')
                if log.exists():
                    self.assertEqual(stat.S_IMODE(log.stat().st_mode), 0o600)
            return exit_code, receipt, requests, popen.called

    def test_exact_passed_case_and_confirmed_final_state_produce_receipt(self):
        code, receipt, _, _ = self.run_harness()
        self.assertEqual(code, 0)
        self.assertEqual(receipt['executedTests'], 1)
        self.assertEqual(receipt['verifiedTestIdentifier'], TEST_ID)
        self.assertEqual(receipt['finalMass'], 82.4)

    def test_exit_zero_with_no_cases_is_refused(self):
        code, receipt, _, _ = self.run_harness(summary=dict(SUMMARY, totalTestCount=0, passedTests=0),
                                               tests=dict(testNodes=[]))
        self.assertNotEqual(code, 0)
        self.assertIsNone(receipt)

    def test_skipped_failed_expected_failure_and_missing_counts_are_refused(self):
        for summary in [dict(SUMMARY, passedTests=0, skippedTests=1),
                        dict(SUMMARY, passedTests=0, failedTests=1),
                        dict(SUMMARY, expectedFailures=1), dict(SUMMARY, result='Failed'),
                        dict(SUMMARY, totalTestCount=2, passedTests=2), dict(result='Passed')]:
            with self.subTest(summary=summary):
                code, receipt, _, _ = self.run_harness(summary=summary)
                self.assertNotEqual(code, 0)
                self.assertIsNone(receipt)

    def test_wrong_test_identity_or_missing_case_is_refused(self):
        for tests in [dict(testNodes=[]), dict(TESTS, testNodes=[dict(
                nodeType='Test Case', result='Passed', nodeIdentifier='Other/test()',
                nodeIdentifierURL='test://com.apple.xcode/Ironroad/Other/test')])]:
            with self.subTest(tests=tests):
                code, receipt, _, _ = self.run_harness(tests=tests)
                self.assertNotEqual(code, 0)
                self.assertIsNone(receipt)

    def test_missing_result_bundle_is_refused(self):
        code, receipt, _, _ = self.run_harness(bundle=False)
        self.assertNotEqual(code, 0)
        self.assertIsNone(receipt)

    def test_unreadable_result_bundle_is_refused(self):
        code, receipt, _, _ = self.run_harness(unreadable_bundle=True)
        self.assertNotEqual(code, 0)
        self.assertIsNone(receipt)

    def test_default_invalid_or_nonmanual_mass_is_refused(self):
        for mass in [dict(averageKilograms=80, latest=None),
                     dict(averageKilograms=float('nan'), latest=dict(kilograms=82.4, source='manual')),
                     dict(averageKilograms=82.4, latest=dict(kilograms=80, source='manual')),
                     dict(averageKilograms=82.4, latest=dict(kilograms=82.4, source='hevy'))]:
            with self.subTest(mass=mass):
                code, receipt, _, _ = self.run_harness(mass=mass)
                self.assertNotEqual(code, 0)
                self.assertIsNone(receipt)

    def test_incomplete_delete_or_acknowledgement_is_refused(self):
        for state in [dict(total_level=151), dict(unseen=1), dict(items=[{'kind': 'correction'}])]:
            with self.subTest(state=state):
                code, receipt, _, _ = self.run_harness(**state)
                self.assertNotEqual(code, 0)
                self.assertIsNone(receipt)

    def test_failed_app_profile_removal_stops_before_starting_server(self):
        code, receipt, _, server_started = self.run_harness(uninstall_exit=1)
        self.assertNotEqual(code, 0)
        self.assertFalse(server_started)
        self.assertIsNone(receipt)

    def test_fresh_simulator_without_installed_app_is_supported(self):
        code, _, _, _ = self.run_harness(installed=False, uninstall_exit=1)
        self.assertEqual(code, 0)

    def test_xcode_failure_and_timeout_still_clean_up(self):
        for state in [dict(xcode_exit=65), dict(xcode_timeout=True)]:
            with self.subTest(state=state):
                code, _, _, server_started = self.run_harness(**state)
                self.assertNotEqual(code, 0)
                self.assertTrue(server_started)

    def test_rebase_preserves_every_training_input_and_exact_date_intervals(self):
        code, _, requests, _ = self.run_harness()
        self.assertEqual(code, 0)
        original = json.loads((SCRIPT.resolve().parents[2] / 'qa/fixtures/full-body-a.json').read_text())
        rebased = next(body for path, body in requests if path == '/dev/hevy/workouts')
        self.assertNotEqual(rebased['id'], original['id'])
        parse = lambda value: datetime.fromisoformat(value.replace('Z', '+00:00'))
        shift = parse(rebased['end_time']) - parse(original['end_time'])
        for key in ('start_time', 'end_time', 'created_at', 'updated_at'):
            self.assertEqual(parse(rebased.pop(key)) - parse(original.pop(key)), shift, key)
        rebased.pop('id')
        original.pop('id')
        self.assertEqual(rebased, original)


if __name__ == '__main__':
    unittest.main()
