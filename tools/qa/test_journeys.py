"""Which journeys run, side by side or in turn, and what is said of each. Nothing is built, and no Simulator started."""
import contextlib
import io
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from unittest.mock import Mock, patch

import check_train
import journeys
from journeys import JOURNEYS, REPOSITORY, Journey


def named(*names):
    return [journey for journey in JOURNEYS if journey.test.split('/')[1] in names]


class TableTests(unittest.TestCase):
    def test_every_test_that_needs_a_practice_server_has_a_row(self):
        self.assertEqual(journeys.unlisted(), [])
        # One asks for the server itself, the other through a helper that it shares.
        gone = named('testRestsOnTheRoad', 'testATreadmillRunIsKeptAndPaid')
        with patch.object(journeys, 'JOURNEYS', [journey for journey in JOURNEYS if journey not in gone]):
            self.assertEqual(sorted(journeys.unlisted()), sorted(journey.test for journey in gone))

    def test_every_row_is_of_something_there_is(self):
        swift = {path.stem: path for folder in journeys.TEST_FOLDERS for path in (REPOSITORY / folder).glob('**/*.swift')}
        code = [str(path.relative_to(REPOSITORY)) for folder in ('app/sources', 'game/sources') for path in (REPOSITORY / folder).glob('**/*.swift')]
        for journey in JOURNEYS:
            with self.subTest(journeys.label(journey)):
                suite, name = journey.test.split('/')
                self.assertTrue(journeys.touched(journey, [str(swift[suite].relative_to(REPOSITORY))]), 'its own test change was missed')
                self.assertRegex(swift[suite].read_text(), rf'func {name}\(')
                self.assertTrue(any(journeys.touched(journey, [path]) for path in code), 'no change would ever choose it')
                self.assertTrue(Path(journeys.__file__).with_name(journey.script).is_file())
                self.assertTrue(all((REPOSITORY / need).is_file() for need in journey.needs if '/' in need))


class ChoiceTests(unittest.TestCase):
    def chosen(self, *arguments, changed=()):
        with patch('sys.argv', ['check_train.py', 'journeys', *arguments]), patch('signal.signal'), \
                patch.object(journeys, 'changed_files', return_value=list(changed)), patch.object(journeys, 'main') as main:
            check_train.main()
            return [journeys.label(journey).split('/')[1] for journey in journeys.chosen(main.call_args.args[0])]

    def test_a_change_chooses_the_journeys_through_it(self):
        self.assertIn('testLogSetWithTheAppClosed', self.chosen(changed=['app/sources/iOS/Train/TrainPanelHost.swift']))
        self.assertEqual(self.chosen(changed=['app/tests/iOSUITests/IronroadPadTests.swift']), ['testAWholeLift'])
        self.assertEqual(self.chosen(changed=['docs/Train/Machine.md', 'app/sources/watchOS/RestMachine.swift', 'game/tests/IronroadCoreTests/DecayTests.swift']), [])

    def test_an_update_is_run_only_with_the_app_to_update_from(self):
        self.assertNotIn('testAnUpdateInTheMiddle', self.chosen('--all'))
        self.assertIn('testAnUpdateInTheMiddle', self.chosen('--all', '--before', 'Ironroad.app'))
        with self.assertRaises(SystemExit) as refusal:
            self.chosen('testAnUpdateInTheMiddle')
        self.assertIn('--before', str(refusal.exception))
        update, = named('testAnUpdateInTheMiddle')
        run = journeys.Run('qa-a-card', Path('server'), Path('built'), Path('keys'), Path('out'), Path('old/Ironroad.app'))
        self.assertIn('--before old/Ironroad.app', ' '.join(run._command(update, 'ONE', Path('out/x'))))
        self.assertNotIn('--before', run._command(*named('testRestsOnTheRoad'), 'ONE', Path('out/x')))

    def test_a_name_chooses_its_own_and_a_wrong_one_is_refused(self):
        self.assertEqual(self.chosen('testAHoldLogsItself', 'IronroadPadTests'), ['testAWholeLift', 'testAHoldLogsItself'])
        self.assertEqual(len(self.chosen('testFightToTheEndingThisLedgerEarns')), 2, 'the beginner and the strong one')
        with self.assertRaises(SystemExit) as refusal:
            self.chosen('testAHoldLogsItsself')
        self.assertIn('testAHoldLogsItself', str(refusal.exception))


class RunTests(unittest.TestCase):
    """Small programs stand in for the journeys, and nothing is asked of a real Simulator."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        self.run_ = journeys.Run('qa-a-card', Path('server'), Path('built'), self.folder, self.folder)
        @contextlib.contextmanager
        def fresh(output, name, model):
            with tempfile.TemporaryFile() as receipt:
                yield Mock(udid=name, fd=receipt.fileno())

        self.simctl = Mock()
        for patcher in (patch.object(journeys.app_check, 'simctl', self.simctl), patch.object(journeys, 'fresh', fresh)):
            patcher.start()
            self.addCleanup(patcher.stop)

    def play(self, *those, lanes=1, **programs):
        """What is said when each journey is the Python program given for it."""
        command = lambda journey, *_: [sys.executable, '-c', programs[journey.test.split('/')[1]]]
        with patch.object(self.run_, '_command', command), contextlib.redirect_stdout(io.StringIO()) as said:
            self.run_.all(list(those), lanes)
        return said.getvalue()

    def test_each_is_said_to_have_passed_or_why_not(self):
        (self.folder / 'T-bad.log').write_text(
            "/x/A.swift:7: error: -[T bad] : XCTAssertTrue failed - It was not paid\n/x/A.swift:9: error: -[T bad] : And more\n")
        said = self.play(Journey('T/good', 'x'), Journey('T/bad', 'x'), good='pass',
                         bad='print("Refused /check: not 1 from Ironroad"); raise SystemExit(1)').splitlines()
        self.assertRegex(said[0], r'^Passed +0:0\d  T/good$')
        self.assertRegex(said[1], r'^FAILED +0:0\d  T/bad  A\.swift:7: XCTAssertTrue failed - It was not paid \| Refused /check: '
                                  r'not 1 from Ironroad \(and 1 more\)  See .*T-bad\.log$')
        self.assertEqual(list(self.run_.passed.values()), [True, False])

    def test_a_hung_one_is_stopped_with_all_it_started_and_the_next_one_runs(self):
        inner = 'import time; time.sleep(60)'
        hung = f'import subprocess, sys; print(subprocess.Popen([sys.executable, "-c", {inner!r}]).pid, flush=True); ' + inner
        said = self.play(Journey('T/hung', 'x', seconds=1), Journey('T/good', 'x'), hung=hung, good='pass').splitlines()
        self.assertRegex(said[0], '^STOPPED .*T/hung')
        self.assertRegex(said[1], '^Passed .*T/good')
        started = (self.folder / 'T-hung.txt').read_text().strip()
        state = subprocess.run(['ps', '-o', 'state=', '-p', started], capture_output=True, text=True).stdout.strip()
        self.assertIn(state[:1], ('', 'Z'), 'what the journey started is still running')
        self.simctl.assert_any_call('shutdown', 'qa-a-card QA iPhone 1')

    def test_two_at_a_time_but_those_by_a_clock_in_turn(self):
        together, running, most = threading.Barrier(2, timeout=10), [], []

        def one(journey, simulator):
            running.append(simulator)
            if journey.alone:
                time.sleep(0.05)
                most.append(len(running))
            else:
                together.wait()   # Only passes when the other one is under way as well.
            running.remove(simulator)

        with patch.object(self.run_, '_one', one):
            self.run_.all([Journey('T/a', 'x'), Journey('T/b', 'x'), Journey('T/c', 'x', alone=True), Journey('T/d', 'x', alone=True)], 2)
        self.assertEqual(most, [1, 1])

    def test_notifications_begin_on_their_own_device_for_a_new_permission_prompt(self):
        leases = []
        notification, = named('testSeparateSkillBannersExpandParchmentAndOpenApp')
        with patch.object(self.run_, '_one', lambda journey, lease: leases.append(lease)):
            self.run_.all([Journey('T/other', 'x', alone=True), notification], 1)
        self.assertEqual(len(leases), 2)
        self.assertIsNot(leases[0], leases[1])

    def test_being_asked_to_stop_ends_the_journeys_under_way(self):
        before = signal.signal(signal.SIGALRM, check_train.asked_to_stop)
        self.addCleanup(signal.signal, signal.SIGALRM, before)
        signal.setitimer(signal.ITIMER_REAL, 1)
        began = time.monotonic()
        with self.assertRaises(SystemExit):
            self.play(Journey('T/long', 'x'), Journey('T/next', 'x'), long='import time; time.sleep(60)', next='pass')
        self.assertLess(time.monotonic() - began, 20)
        self.assertNotIn('T/next', [journey.test for journey in self.run_.passed])

    def test_one_that_did_not_run_fails_the_command(self):
        options = Mock(list=False, before=None, node='qa-a-card', build=False, derived_data=self.folder, server=self.folder / 'server')
        those = [Journey('T/good', 'x'), Journey('T/missed', 'x')]
        run = Mock(passed={those[0]: True})
        with patch.object(journeys, 'chosen', return_value=those), patch.object(journeys, 'require_app'), patch.object(journeys, 'runnable'), \
                patch.object(journeys, 'Run', return_value=run), patch.object(journeys.storage, 'VOLUME', self.folder), \
                patch.object(journeys, 'REPOSITORY', self.folder), patch.object(journeys, 'unlisted', return_value=[]), \
                patch('subprocess.run'), contextlib.redirect_stdout(io.StringIO()) as said:
            with self.assertRaises(SystemExit) as ended:
                journeys.main(options)
            self.assertEqual(ended.exception.code, 1)
            self.assertRegex(said.getvalue(), r'NOT RUN +T/missed\n1 of 2 passed')
            run.passed[those[1]], options.node = True, 'qa-another-card'
            journeys.main(options)


class FaultTests(unittest.TestCase):
    def test_a_fault_is_named_by_line_and_never_with_a_key(self):
        with tempfile.TemporaryDirectory() as folder:
            log = Path(folder) / 'log'
            log.write_text(
                "/x/PracticeServer.swift:70: error: -[T t] : Failed to type 'IRONROAD1.c2VjcmV0'\n" * 2
                + '✘ Test realPhone() recorded an issue at PhoneEnergyLifecycleTests.swift:40:9: Refused with qa-control-0a1b2c\n'
                + '/x/Other.swift:3:1: warning: never used\n')
            self.assertEqual(journeys.faults(log), ["PracticeServer.swift:70: Failed to type '<key>",
                                                    'PhoneEnergyLifecycleTests.swift:40: Refused with <key>'])


if __name__ == '__main__':
    unittest.main()
