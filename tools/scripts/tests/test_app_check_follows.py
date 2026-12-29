"""What a second try of the app check may leave out. No Xcode: the results are written here, in the
shape that `xcresulttool get test-results tests` gave for the run of 29 December 2026."""
import contextlib
import io
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).parents[1]))
import app_check
import app_check_follows as follows

ROOT = Path(__file__).parents[3]
JOURNEYS = ('IronroadUITests/IronroadJourneyTests/testFirst', 'IronroadUITests/IronroadJourneyTests/testMap')

FILES = {
    'app/tests/iOS/AlphaTests.swift': '@Suite("Alpha, first")\nstruct AlphaTests {\n    @Test("One") func one() {}\n    @Test func two() {}\n}\n',
    'app/tests/iOS/BagTests.swift': 'final class BagTests: XCTestCase {\n    func testOpens() { BagPage() }\n    @MainActor\n    func testShuts() async throws {}\n}\n',
    'app/tests/iOS/LampTests.swift': 'struct LampTests {\n    // @Test func gone() {}\n    @Test(arguments: [1, 2]) func burns(hours: Int) {}\n}\n',
    'app/tests/iOS/WordScanTests.swift': 'struct WordScanTests {\n    @Test func words() { _ = #filePath }\n}\n',
    'app/tests/watchOS/WristTests.swift': 'struct WristTests {\n    @Test func taps() {}\n}\n',
    'app/tests/watchOS/AllTests.swift': 'struct AllTests {\n    @Test func any() {}\n}\n',
    'app/sources/iOS/BagPage.swift': 'struct BagPage: View {}\n',
    'app/sources/iOS/Colours.swift': 'enum Colours {}\n',
    'docs/note.md': 'a note\n',
}
PHONE = {'AlphaTests': ['one()', 'two()'], 'BagTests': ['testOpens()', 'testShuts()'], 'LampTests': ['burns(hours:)'],
         'WordScanTests': ['words()']}
WATCH = {'AllTests': ['any()'], 'WristTests': ['taps()']}


def bundle(name, suites, results=None, kind='Unit test bundle'):
    """One target's results. `results` names the tests that did not pass."""
    results = results or {}
    nodes = []
    for suite, tests in suites.items():
        cases = [{'nodeType': 'Test Case', 'name': 'What it says', 'nodeIdentifier': f'{suite}/{test}',
                  'result': results.get(test, 'Passed'), 'children': [{'nodeType': 'Arguments', 'name': '1', 'result': 'Passed'}]}
                 for test in tests]
        failed = any(case['result'] == 'Failed' for case in cases)
        # A suite with a skipped test calls itself passed.
        nodes.append({'nodeType': 'Test Suite', 'name': 'A name to read', 'result': 'Failed' if failed else 'Passed', 'children': cases})
    return {'nodeType': kind, 'name': name, 'children': nodes}


def results(*bundles):
    return {'testNodes': [{'nodeType': 'Test Plan', 'name': 'Ironroad', 'result': 'Failed', 'children': list(bundles)}]}


def journeys(**results_by_name):
    return bundle('IronroadUITests', {'IronroadJourneyTests': ['testFirst()', 'testMap()']}, results_by_name, 'UI test bundle')


class FollowUpTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name).resolve() / 'source'
        self.root.mkdir()
        self.git('init', '-q')
        for path, text in FILES.items():
            self.write(path, text)
        self.first = self.commit()
        self.run = self.a_run('20261229T020458Z-one', self.first)
        self.phone = results(bundle('IronroadTests', PHONE), journeys())
        self.watch = results(bundle('IronroadWatchTests', WATCH))
        self.said = io.StringIO()

    def git(self, *arguments):
        return subprocess.run(['git', '-c', 'user.name=t', '-c', 'user.email=t@example.com', '-c', 'commit.gpgsign=false',
                               *arguments], cwd=self.root, check=True, capture_output=True, text=True).stdout.strip()

    def write(self, path, text):
        (self.root / path).parent.mkdir(parents=True, exist_ok=True)
        (self.root / path).write_text(text)

    def commit(self):
        self.git('add', '-A')
        self.git('commit', '-qm', 'a change')
        return self.git('rev-parse', 'HEAD')

    def change(self, path, text=None):
        self.write(path, text if text is not None else FILES.get(path, '') + '// changed\n')
        self.commit()

    def a_run(self, name, commit, phase='needs-attention'):
        run = self.root.parent / 'runs' / name
        (run / 'app-check').mkdir(parents=True)
        (run / 'receipt.json').write_text(json.dumps({'revision': commit}))
        (run / 'upload-state.json').write_text(json.dumps({'phase': phase}))
        return run

    def read(self, path):
        found = self.phone if path.name == 'Ironroad.xcresult' else self.watch
        if found is None:
            raise subprocess.CalledProcessError(64, 'xcresulttool')
        return found

    def plan(self, run=None):
        with contextlib.redirect_stdout(self.said):
            return follows.plan(str(run or self.run), self.root, JOURNEYS, self.read)

    def left_out(self, device='iPhone'):
        return [name.split('/', 1)[1] for name in self.plan()['leftOut'].get(device, [])]

    def assertEverythingRuns(self, because, run=None):
        record = self.plan(run)
        self.assertNotIn('leftOut', record)
        self.assertRegex(record['everythingRan'], because)
        self.assertIn('everything runs', self.said.getvalue())

    # What is left out

    def test_nobody_asked(self):
        self.assertIsNone(follows.plan(None, self.root, JOURNEYS, self.read))
        self.assertIsNone(follows.plan('', self.root, JOURNEYS, self.read))

    def test_what_passed_and_was_not_touched_is_left_out_but_for_one_suite(self):
        # The one that stays starts the app on each device.
        self.assertEqual(self.plan(), {
            'run': str(self.run), 'commit': self.first, 'inARow': 1,
            'leftOut': {'iPhone': ['IronroadTests/BagTests', 'IronroadTests/LampTests', 'IronroadTests/WordScanTests', *JOURNEYS],
                        'Watch': ['IronroadWatchTests/WristTests']}})
        self.assertIn('NOT A WHOLE ONE', self.said.getvalue())
        for told in (self.run.name, self.first, 'IronroadTests/BagTests', 'IronroadWatchTests/WristTests'):
            self.assertIn(told, self.said.getvalue())

    def test_a_suite_that_did_not_pass_whole_runs_again(self):
        for result in ('Failed', 'Skipped', 'Expected Failure', 'unknown'):
            self.phone = results(bundle('IronroadTests', PHONE, {'testShuts()': result}), journeys())
            self.assertNotIn('BagTests', self.left_out(), result)
            self.assertIn('LampTests', self.left_out(), result)

    def test_a_suite_with_a_test_that_never_started_runs_again(self):
        # The app may end in the middle of a suite; what had not begun is then not in the results at all.
        self.phone = results(bundle('IronroadTests', {**PHONE, 'BagTests': ['testOpens()']}), journeys())
        self.assertNotIn('BagTests', self.left_out())

    def test_a_suite_that_never_ran_runs(self):
        self.phone = results(bundle('IronroadTests', {name: tests for name, tests in PHONE.items() if name != 'LampTests'}), journeys())
        self.assertNotIn('LampTests', self.left_out())

    def test_a_suite_whose_name_or_tests_are_in_two_places_runs_again(self):
        for other in ('private struct BagTests {}\n', 'extension BagTests {\n    func help() {}\n}\n'):
            self.write('app/tests/Shared/Other.swift', other)
            self.first = self.commit()
            (self.run / 'receipt.json').write_text(json.dumps({'revision': self.first}))
            self.assertNotIn('BagTests', self.left_out())

    def test_a_changed_test_file_runs_again(self):
        self.change('app/tests/iOS/LampTests.swift')
        self.assertEqual(self.left_out(), ['BagTests', *(name.split('/', 1)[1] for name in JOURNEYS)])

    def test_a_suite_that_names_what_changed_runs_again_and_so_does_every_scan(self):
        self.change('app/sources/iOS/BagPage.swift')
        self.assertEqual(self.left_out(), ['LampTests'])
        self.assertEqual(self.left_out('Watch'), ['WristTests'])

    def test_a_picture_or_list_that_a_suite_names_brings_it_back(self):
        self.write('app/tests/iOS/LampTests.swift', FILES['app/tests/iOS/LampTests.swift'].replace('gone', 'old-lamp'))
        (self.run / 'receipt.json').write_text(json.dumps({'revision': self.commit()}))
        self.assertIn('LampTests', self.left_out())
        self.change('design/assets/old-lamp.png', 'a picture')
        self.assertNotIn('LampTests', self.left_out())

    def test_the_journeys_run_again_whenever_an_app_may_have_changed(self):
        names = [name.split('/', 1)[1] for name in JOURNEYS]
        for path, stay in (('docs/note.md', True), ('app/tests/iOS/LampTests.swift', True), ('docs/roadmap/tech-tree.json', True),
                           ('app/tests/iOSUITests/IronroadJourneyTests.swift', False), ('design/assets/world/one.json', False),
                           ('app/sources/iOS/Colours.swift', False)):
            self.change(path)
            self.assertEqual([name for name in names if name in self.left_out()], names if stay else [], path)
            (self.run / 'receipt.json').write_text(json.dumps({'revision': self.git('rev-parse', 'HEAD')}))

    def test_one_failed_journey_brings_both_back(self):
        self.phone = results(bundle('IronroadTests', PHONE), journeys(**{'testFirst()': 'Failed'}))
        self.assertFalse(set(self.plan()['leftOut']['iPhone']) & set(JOURNEYS))

    def test_a_device_without_results_runs_whole(self):
        # The run of 01:46 was stopped before its iPhone had finished, and its Watch never started.
        self.phone = None
        self.assertEqual(self.plan()['leftOut'], {'Watch': ['IronroadWatchTests/WristTests']})
        self.assertIn('no results for the iPhone', self.said.getvalue())
        self.watch = None
        self.assertEverythingRuns('nothing in that run')

    # When everything runs

    def test_a_run_that_is_not_there(self):
        self.assertEverythingRuns('there is no run', self.root / 'nowhere')
        self.assertEverythingRuns('there is no run', Path('20261229T020458Z-one'))
        (self.run / 'receipt.json').unlink()
        self.assertEverythingRuns('which commit')

    def test_a_commit_that_is_not_known_here(self):
        (self.run / 'receipt.json').write_text(json.dumps({'revision': 'a' * 40}))
        self.assertEverythingRuns('is not known here')

    def test_changes_that_reach_too_far(self):
        start = self.first
        for path, because in (
                ('game/Package.swift', 'put together'), ('app/project.yml', 'put together'), ('tools/Makefile', 'release tool'),
                ('tools/scripts/app_check.py', 'release tool'), ('game/sources/IronroadPersistence/Database.swift', 'saving or a migration'),
                ('app/sources/iOS/PhoneEnergyStore.swift', 'saving'), ('app/sources/Shared/Train/WorkoutOutbox.swift', 'saving'),
                ('game/sources/IronroadCore/LiftingXP.swift', 'scoring'), ('game/sources/IronroadCore/Train/LiveWorkoutScorer.swift', 'scoring'),
                ('game/sources/IronroadServer/ScoringService.swift', 'scoring')):
            self.git('reset', '-q', '--hard', start)
            self.change(path, 'struct Any {}\n')
            self.assertEverythingRuns(f'{re.escape(path)}.*{because}')
        for path in ('game/sources/IronroadCore/World/Scene.swift', 'game/sources/IronroadCore/FightCopy.swift', 'game/sources/IronroadServer/Page.swift'):
            self.git('reset', '-q', '--hard', start)
            self.change(path, 'struct Any {}\n')
            self.assertIn('leftOut', self.plan(), path)

    def test_a_file_that_was_taken_away_or_moved_counts_as_changed(self):
        self.change('game/sources/IronroadPersistence/Old.swift', 'struct Old {}\n')
        (self.run / 'receipt.json').write_text(json.dumps({'revision': self.git('rev-parse', 'HEAD')}))
        self.git('mv', 'game/sources/IronroadPersistence/Old.swift', 'app/sources/iOS/Old.swift')
        self.commit()
        self.assertEverythingRuns('saving or a migration')

    def test_two_follow_ups_in_a_row_and_no_third(self):
        for name, expected in (('20261229T030000Z-two', 1), ('20261229T040000Z-three', 2)):
            record = self.plan()
            self.assertEqual(record['inARow'], expected)
            self.run = self.a_run(name, self.git('rev-parse', 'HEAD'))
            follows.keep_record(self.run / 'app-check', record)
        self.assertEverythingRuns('second follow-up in a row')
        # What ran whole after that can be followed again.
        whole = self.a_run('20261229T050000Z-four', self.first)
        follows.keep_record(whole / 'app-check', self.plan())
        self.assertEqual(self.plan(whole)['inARow'], 1)

    def test_what_a_follow_up_left_out_is_not_taken_as_shown_by_it(self):
        follows.keep_record(self.run / 'app-check', {'inARow': 1, 'leftOut': {'iPhone': ['IronroadTests/LampTests']}})
        self.phone = results(bundle('IronroadTests', {'AlphaTests': PHONE['AlphaTests'], 'BagTests': PHONE['BagTests']}), journeys())
        self.assertNotIn('LampTests', self.left_out())

    def test_a_setting_left_over_from_the_last_release(self):
        self.a_run('20261229T060000Z-out', self.first, phase='available')
        self.assertEverythingRuns('release has gone out')

    def test_a_release_before_that_run_does_not_matter(self):
        self.a_run('20261228T060000Z-out', self.first, phase='available')
        self.assertIn('leftOut', self.plan())

    def test_anything_unforeseen_runs_everything(self):
        self.phone = {'testNodes': 'not a list'}
        self.assertEverythingRuns('could not be read')

    # What is asked of Xcode, and what is written down

    def test_the_command_leaves_out_exactly_those(self):
        phone, _ = app_check.commands('P', 'W', Path('/out'))
        journey = app_check.SCREENS[0]
        command = follows.without(phone[1], ['IronroadTests/BagTests', journey])
        self.assertIn('-only-testing:IronroadTests', command)
        self.assertIn('-skip-testing:IronroadTests/BagTests', command)
        self.assertNotIn(journey, ' '.join(command))
        self.assertIn(f'-only-testing:{app_check.SCREENS[1]}', command)
        self.assertEqual(command[-1], 'test')
        self.assertEqual(follows.without(phone[1], ()), phone[1])

    def test_a_record_of_an_earlier_try_does_not_stay(self):
        output = self.run / 'app-check'
        follows.keep_record(output, self.plan())
        self.assertEqual(follows.read_json(output / follows.RECORD)['commit'], self.first)
        follows.keep_record(output, None)
        self.assertFalse((output / follows.RECORD).exists())

    def test_nobody_can_read_it_as_a_whole_check(self):
        self.assertRegex(follows.summary(self.plan()), f'NOT A WHOLE ONE. 6 suites and journeys .*{self.run.name} at {self.first}')
        self.change('game/Package.swift', 'x')
        self.assertRegex(follows.summary(self.plan()), 'a whole one, although .*Package.swift')

    def test_the_tests_are_where_the_project_says(self):
        project = (ROOT / 'app/project.yml').read_text()
        for _, target, folders in follows.DEVICES.values():
            sources = re.search(rf'(?ms)^  {target}:\n(.*?)^    dependencies:', project).group(1)
            for path in re.findall(r'- path: (tests/\S+)', sources):
                self.assertTrue(any(f'app/{path}/'.startswith(folder + '/') for folder in folders), path)


if __name__ == '__main__':
    unittest.main()
