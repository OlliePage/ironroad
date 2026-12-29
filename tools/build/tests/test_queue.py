import importlib.util, json, os, shutil, subprocess, sys, tempfile, time, unittest
from pathlib import Path

# By its path: the standard library has a `queue` of its own.
ROOT = Path(__file__).resolve().parents[3]
spec = importlib.util.spec_from_file_location('build_queue', Path(__file__).resolve().parents[1] / 'queue.py')
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)


def setUpModule():
    if build.HOME.exists():
        build.Queue().give_way()


class QueueCase(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        self.queue = build.Queue(self.folder / 'queue')
        self.lines = []
        self.queue.log = self.lines.append
        self.origin, self.work = self.folder / 'origin.git', self.folder / 'work'
        subprocess.run(['git', 'init', '-q', '--bare', '-b', 'base', self.origin], check=True)
        subprocess.run(['git', 'clone', '-q', self.origin, self.work], check=True, capture_output=True)
        self.git('config', 'user.name', 'Claude'), self.git('config', 'user.email', 'noreply@anthropic.com')
        self.git('checkout', '-q', '-b', 'base')
        (self.work / 'tools/roadmap').mkdir(parents=True), (self.work / 'scripts').mkdir()
        shutil.copy(ROOT / 'tools/roadmap/merge_graph.py', self.work / 'tools/roadmap')
        # As XcodeGen does: the project lists every file there is.
        script = self.work / 'scripts/regenerate-project.sh'
        script.write_text('#!/bin/sh\nls Sources > Ironroad.xcodeproj/project.pbxproj\n')
        script.chmod(0o755)
        self.commit({'Sources/A.swift': 'struct A {\n    func old() {}\n}\n', build.PROJECT + 'project.pbxproj': 'A.swift\n', build.TREE: self.tree('Work'),
                     build.RELEASES: self.releases('Older.')})
        self.git('push', '-q', 'origin', 'base')
        self.queue.settings = {**build.SETTINGS, 'repository': str(self.work), 'remote': 'origin', 'base': 'base', 'worktree': str(self.folder / 'joining')}

    def git(self, *arguments):
        return build.git(self.work, *arguments)

    @staticmethod
    def releases(*notes):
        return json.dumps({'version': 1, 'releases': [{'date': '2026-12-28', 'notes': list(notes)}]}, indent=2) + '\n'

    @staticmethod
    def tree(state, card='sh-one'):
        nodes = [{'id': 'sh-one', 'state': 'Work'}, {'id': 'sh-two', 'state': 'Work'}]
        next(node for node in nodes if node['id'] == card)['state'] = state
        return json.dumps({'meta': {'asOf': '2026-12-28'}, 'nodes': nodes}, indent=2) + '\n'

    def print(self, text, name='app.log'):
        (self.folder / name).write_text(text)
        return [self.folder / name]

    def done(self, branch):
        return self.queue.read(self.queue.home / 'done' / self.queue.name(branch))

    def commit(self, files):
        for name, text in files.items():
            (self.work / name).parent.mkdir(parents=True, exist_ok=True)
            (self.work / name).write_text(text)
        self.git('add', '-A'), self.git('commit', '-q', '--allow-empty', '-m', 'work')
        return self.git('rev-parse', 'HEAD')

    def branch(self, name, files, **tests):
        self.git('checkout', '-q', '-b', name, 'base')
        commit = self.commit(files)
        self.git('push', '-q', 'origin', name)
        build.submit(self.queue, self.work, tests)
        return commit


class HandingInTests(QueueCase):
    def test_a_newer_one_replaces_the_older_and_keeps_its_place(self):
        self.branch('claude/one', {'Sources/One.swift': 'struct One {}\n'}, package=['OneTests|TwoTests', 'OneTests'])
        self.branch('claude/two', {'Sources/Two.swift': 'struct Two {}\n'})
        self.git('checkout', '-q', 'claude/one')
        newer = self.commit({'Sources/One.swift': 'struct One { var two = 2 }\n'})
        with self.assertRaisesRegex(build.Stop, 'push first'):
            build.submit(self.queue, self.work, {})
        self.git('push', '-q', 'origin', 'claude/one')
        build.submit(self.queue, self.work, {'package': ['OneTests|TwoTests', 'OneTests']})
        waiting = self.queue.waiting()
        self.assertEqual([entry['branch'] for entry in waiting], ['claude/one', 'claude/two'])
        self.assertEqual((waiting[0]['commit'], waiting[0]['tests']['package']), (newer, ['OneTests', 'TwoTests']))

    def test_the_base_and_a_batch_are_not_handed_in(self):
        self.git('checkout', '-q', '-b', 'claude/batch-3')
        with self.assertRaises(build.Stop):
            build.submit(self.queue, self.work, {})


class JoiningTests(QueueCase):
    def test_what_clashes_every_time_is_joined_by_rule(self):
        self.branch('claude/one', {'Sources/One.swift': '1\n', build.PROJECT + 'project.pbxproj': 'A.swift\nOne.swift\n', build.RELEASES: self.releases('Older.', 'One.'),
                                   build.TREE: self.tree('Tested', 'sh-one')})
        self.branch('claude/two', {'Sources/Two.swift': '2\n', build.PROJECT + 'project.pbxproj': 'A.swift\nTwo.swift\n', build.RELEASES: self.releases('Older, mended.', 'Two.'),
                                   build.TREE: self.tree('Tested', 'sh-two')})
        batch = build.make(self.queue)
        self.assertEqual((batch['name'], self.queue.waiting()), ('claude/batch-1', []))
        self.assertEqual(self.git('ls-remote', 'origin', 'refs/heads/claude/batch-1').split()[0], batch['commit'])

        def held(path):
            return self.git('show', f'{batch["commit"]}:{path}')
        self.assertEqual(held(build.PROJECT + 'project.pbxproj'), 'A.swift\nOne.swift\nTwo.swift')
        self.assertEqual(json.loads(held(build.RELEASES))['releases'][0]['notes'], ['One.', 'Older, mended.', 'Two.'])
        self.assertEqual([node['state'] for node in json.loads(held(build.TREE))['nodes']], ['Tested', 'Tested'])

    def test_a_card_that_two_changed_is_its_own_branchs(self):
        def told(state, branch):
            return json.dumps({'meta': {'asOf': '2026-12-28'}, 'nodes': [{'id': 'sh-two', 'state': state, 'branch': branch}]}, indent=2)
        joined = build.tree(told('Work', 'master'), told('Paused', 'master'), told('Tested', 'claude/two'), 'claude/two', build.merge_tool(ROOT, 'HEAD'))
        self.assertEqual(joined['nodes'][0]['state'], 'Tested')
        joined = build.tree(told('Work', 'master'), told('Paused', 'master'), told('Tested', 'claude/two'), 'claude/three', build.merge_tool(ROOT, 'HEAD'))
        self.assertEqual(joined['nodes'][0]['state'], 'Paused')

    def test_steps_of_the_database_stand_in_the_order_of_their_numbers(self):
        def file(*steps):
            return 'head {\n' + ''.join(f'        // `{name}`\n        migrator.registerMigration("{name}") {{ db in\n            try {name[1]}()\n        }}\n' for name in steps) + '        return migrator\n}\n'

        def ledger(*steps):
            return '    static let expected = [\n' + ',\n'.join(f'        "{name}"' for name in steps) + '\n    ]\n'
        database, pinned = build.STEPS.values()
        for made, step in ((file, database), (ledger, pinned)):
            old = ('v1', 'v101-library')
            self.assertEqual(build.database_steps(made(*old), made(*old, 'v109-leg'), made(*old, 'v102-devices', 'v103-friends'), step),
                             made(*old, 'v102-devices', 'v103-friends', 'v109-leg'))
            self.assertIsNone(build.database_steps(made(*old), made(*old, 'v102-leg'), made(*old, 'v102-devices'), step))
        self.assertIsNone(build.database_steps(file('v1'), file('v1', 'v2').replace('head', 'one'), file('v1', 'v3').replace('head', 'two'), database))

    def test_a_clash_is_named_and_put_aside_and_the_rest_goes_on(self):
        self.branch('claude/one', {'Sources/A.swift': 'struct A { var one = 1 }\n'})
        self.branch('claude/two', {'Sources/A.swift': 'struct A { var two = 2 }\n'})
        self.branch('claude/three', {'Sources/Three.swift': '3\n'})
        batch = build.make(self.queue)
        self.assertEqual([entry['branch'] for entry in batch['joined']], ['claude/one', 'claude/three'])
        self.assertEqual(self.done('claude/two')['says'], 'claude/two clashes in Sources/A.swift with claude/one')
        self.assertEqual(self.queue.waiting(), [])

    def test_one_that_is_in_the_base_or_in_another_is_no_trouble(self):
        self.branch('claude/one', {'Sources/One.swift': '1\n'})
        self.git('checkout', '-q', '-b', 'claude/on-top'), self.commit({'Sources/Two.swift': '2\n'}), self.git('push', '-q', 'origin', 'claude/on-top')
        build.submit(self.queue, self.work, {})
        self.git('checkout', '-q', '-b', 'claude/old', 'base'), self.git('push', '-q', 'origin', 'claude/old')
        build.submit(self.queue, self.work, {})
        self.assertEqual(len(build.make(self.queue)['joined']), 2)
        self.assertEqual(self.done('claude/old')['state'], 'in the base')

    def onto(self, name, others, files, **tests):
        """A branch that joins others as they are, settles what clashes by its own files, and is handed in."""
        self.git('checkout', '-q', '-B', name, 'base'), self.commit({f'Sources/{name[7:]}.swift': name})
        for other in others:
            build.git(self.work, 'merge', '-q', '--no-edit', other, check=False)
            self.commit(files)
        self.git('push', '-qf', 'origin', name), build.submit(self.queue, self.work, tests)

    def test_one_comes_after_those_it_stands_on_and_waits_with_them(self):
        def names(entries):
            return [entry['branch'] for entry in entries]
        self.branch('claude/one', {'Sources/A.swift': 'struct A { var one = 1 }\n'})
        self.branch('claude/two', {'Sources/Two.swift': '2\n'})
        self.onto('claude/older', ['claude/two'], {'Sources/Older.swift': 'older\n'})
        self.git('checkout', '-q', 'claude/two')
        self.commit({'Sources/A.swift': 'struct A { var two = 2 }\n'}), self.git('push', '-q', 'origin', 'claude/two'), build.submit(self.queue, self.work, {})
        # Handed in first, and still after the two that it holds.
        early = self.queue.home / 'waiting' / self.queue.name('claude/both')
        self.onto('claude/both', ['claude/one'], {'Sources/A.swift': 'struct A { var one = 1 }\n'})
        self.queue.write(early, {**self.queue.read(early), 'since': '2026-01-01'})

        joined, clashes, waits, commit = build.attempt(self.queue)
        self.assertEqual(names(joined), ['claude/one', 'claude/both'])
        self.assertEqual([(clash[0]['branch'], clash[2]) for clash in clashes], [('claude/two', ['claude/one', 'claude/both'])])
        # It holds an older part of one that is left out.
        self.assertEqual([(entry['branch'], others) for entry, others in waits], [('claude/older', ['claude/two'])])
        self.assertEqual(len(self.queue.waiting()), 4)

        # Held, and carried by the one that is named; or held for a reason, and then whoever stands on it waits too.
        self.queue.settings['hold'] = {'claude/one': 'claude/both', 'claude/two': 'for the lead'}
        joined, clashes, waits, commit = build.attempt(self.queue)
        self.assertEqual((names(joined), clashes, [entry['branch'] for entry, _ in waits]), (['claude/both'], [], ['claude/older']))
        self.queue.settings['hold'] = {}

        # One that has settled the clash brings it in whole.
        self.onto('claude/both', ['claude/one', 'claude/two'], {'Sources/A.swift': 'struct A { var one = 1, two = 2 }\n'})
        joined, clashes, waits, commit = build.attempt(self.queue)
        self.assertEqual((sorted(names(joined)), clashes), (['claude/both', 'claude/one', 'claude/two'], []))
        batch = build.make(self.queue)
        self.assertEqual(self.git('show', f'{batch["commit"]}:Sources/A.swift'), 'struct A { var one = 1, two = 2 }')
        self.assertEqual(names(self.queue.waiting()), ['claude/older'])

    def test_what_passed_goes_first_into_the_next_until_the_base_has_it(self):
        self.branch('claude/one', {'Sources/One.swift': '1\n'}, package=['OneTests'])
        first = build.make(self.queue)
        self.branch('claude/two', {'Sources/Two.swift': '2\n'})
        with self.assertRaisesRegex(build.Stop, 'claude/batch-1 is not over'):
            build.make(self.queue)
        self.assertEqual([entry['branch'] for entry in build.attempt(self.queue)[0]], ['claude/one', 'claude/two'])
        build.result(self.queue, 1, self.print('Build complete!')), build.result(self.queue, 1, self.print('Test run with 1 test passed ✔ Test run with 1 test'), True)
        # The base is another branch by then, which was handed in too.
        self.branch('claude/night', {'Sources/Night.swift': '3\n'})
        self.queue.settings['base'] = 'claude/night'
        batch = build.make(self.queue)
        self.assertEqual(([entry['branch'] for entry in batch['joined']], batch['tests']['package'], self.queue.waiting()), (['claude/one', 'claude/two'], [], []))
        self.assertEqual(self.git('show', f'{batch["commit"]}:Sources/Night.swift'), '3')
        with self.assertRaisesRegex(build.Stop, 'what the next batch stands on'):
            build.submit(self.queue, self.work, {})
        self.assertNotEqual(first['base'], batch['base'])

    def test_what_both_count_is_added_up_and_a_side_that_was_chosen_is_taken(self):
        routes, shared = list(build.COUNTS)[0], 'Sources/Root.swift'
        self.git('checkout', '-q', 'base'), self.commit({routes: '#expect(routes.count == 112)\n', shared: 'a\nb\nc\n'}), self.git('push', '-q', 'origin', 'base')
        self.branch('claude/one', {routes: '#expect(routes.count == 113)\n', shared: 'a\none\nc\n'})
        self.branch('claude/two', {routes: '#expect(routes.count == 113)\n', shared: 'a\ntwo\nc\nd\n'})
        self.branch('claude/three', {routes: '#expect(routes.count == 116)\n'})
        self.queue.settings['sides'] = [[shared, 'claude/two', 'claude/one']]
        batch = build.make(self.queue)
        self.assertEqual(self.git('show', f'{batch["commit"]}:{routes}'), '#expect(routes.count == 118)')
        self.assertEqual(self.git('show', f'{batch["commit"]}:{shared}'), 'a\none\nc\nd')


class ResultTests(QueueCase):
    well = '** TEST BUILD SUCCEEDED **\n'

    def make(self):
        """A batch on a base that is known to compile by itself."""
        batch = build.make(self.queue)
        (self.queue.home / 'bases').mkdir(exist_ok=True)
        self.queue.write(self.queue.home / 'bases' / f'{batch["base"]}.json', {'errors': []})
        return batch

    def three(self):
        self.branch('claude/one', {'Sources/One.swift': 'struct One {\n    var a: Itn\n}\n'}, package=['OneTests'])
        self.branch('claude/two', {'Sources/A.swift': 'struct A {\n    func new() {}\n}\n'}, package=['TwoTests'])
        self.branch('claude/three', {'Sources/Three.swift': 'func three() { A().old() }\n', 'Tests/ThreeTests.swift': '@Suite("Of three")\nstruct ThreeTests {\n}\n'},
                    package=['ThreeTests'])
        return self.make()

    def test_an_error_goes_to_its_branch_and_the_rest_is_compiled_again(self):
        self.three()
        batch = build.result(self.queue, 1, self.print(
            "/elsewhere/ironroad/x/Sources/One.swift:2:12: error: cannot find type 'Itn' in scope\n    var a: Itn\n" * 2 + '** TEST BUILD FAILED **\n'))
        self.assertEqual([(error['file'], error['line']) for error in self.done('claude/one')['errors']], [('Sources/One.swift', 2)])
        self.assertEqual((batch['name'], [entry['branch'] for entry in batch['joined']], batch['tests']['package']),
                         ('claude/batch-1-2', ['claude/two', 'claude/three'], ['TwoTests', 'ThreeTests']))
        self.assertIn(batch['commit'], self.git('ls-remote', 'origin', 'refs/heads/claude/batch-1-2'))
        self.assertNotIn('Sources/One.swift', self.git('ls-tree', '-r', '--name-only', batch['commit']))
        self.assertEqual(build.result(self.queue, 1, self.print(self.well))['state'], 'to test')
        build.result(self.queue, 1, self.print('✔ Suite "Of three" passed\n✔ Test run with 4 tests in 1 suite passed after 1 seconds.\n'), is_test=True)
        self.assertEqual((self.done('claude/three')['untested'], self.done('claude/two')['untested']), ([], ['TwoTests']))

    def test_two_are_to_blame_where_one_took_away_what_the_other_uses(self):
        self.three()
        build.result(self.queue, 1, self.print("/x/Sources/Three.swift:1:20: error: value of type 'A' has no member 'old'\n"))
        self.assertEqual([self.done(f'claude/{name}') is None for name in ('one', 'two', 'three')], [True, False, False])
        self.assertEqual(self.done('claude/two')['errors'][0]['with'], ['claude/three'])

    def test_a_whole_signature_in_a_note_blames_only_who_changed_what_the_error_names(self):
        """The first real batch: its log blamed twelve branches for what one had done, because everybody had changed an `at` or a `for`."""
        test = 'Tests/IronroadPersistenceTests/SQLiteFightStoreTests.swift'
        self.git('checkout', '-q', 'base')
        self.commit({'Sources/Store.swift': 'func open(speciesID: Int,\n          at date: Int) {}\n', test: '\n' * 806 + 'let ticket = open(\n    speciesID: 1, at: 2)\n'})
        self.git('push', '-q', 'origin', 'base')
        self.branch('claude/wild', {'Sources/Store.swift': 'func open(speciesID: Int, onLeg leg: Int?,\n          at date: Int) {}\n'})
        for name in ('One', 'Two', 'Three', 'Four'):
            self.branch(f'claude/{name}', {f'Sources/{name}.swift': f'func open{name}(at date: Int, for user: Int, seed: Int, rules: Int) {{}}\nenum {name} {{ case open }}\n'})
        self.make()
        batch = build.result(self.queue, 1, [Path(__file__).with_name('batch-1-package.log')])
        self.assertEqual([(error['file'], error['line'], error['with']) for error in self.done('claude/wild')['errors']], [(test, 808, [])])
        self.assertEqual([entry['branch'] for entry in batch['joined']], ['claude/One', 'claude/Two', 'claude/Three', 'claude/Four'])

    def test_an_error_that_could_be_anybodys_sends_nobody_away(self):
        for name in ('One', 'Two', 'Three', 'Four'):
            self.branch(f'claude/{name}', {f'Sources/{name}.swift': f'enum {name} {{ case open }}\n'})
        self.make()
        batch = build.result(self.queue, 1, self.print("/x/Sources/A.swift:2:5: error: no exact matches in call\n  `- note: 'open(at:for:)' declared here\n"))
        self.assertTrue(batch['state'].startswith('stuck: not sure whose of claude/One, claude/Two, claude/Three, claude/Four: Sources/A.swift:2'))
        self.assertIsNone(self.done('claude/One'))
        build.drop(self.queue, 1, ['claude/Two'])
        self.assertEqual([entry['branch'] for entry in self.queue.waiting()], ['claude/One', 'claude/Three', 'claude/Four'])
        build.again(self.queue, ['claude/Two'])
        self.assertEqual([entry['branch'] for entry in self.queue.waiting()], ['claude/One', 'claude/Two', 'claude/Three', 'claude/Four'])
        self.assertIsNone(self.done('claude/Two'))
        with self.assertRaises(build.Stop):
            build.drop(self.queue, 1, [])

    def test_what_nobody_wrote_blames_nobody(self):
        self.three()
        self.assertIn('stuck', build.result(self.queue, 1, self.print("/x/Sources/A.swift:1:1: error: odd\nerror: no such module 'B'\n".split('\n', 1)[1]))['state'])

    def test_a_log_that_stopped_or_ran_nothing_is_no_success(self):
        self.three()
        for text in ('CompileSwift normal\n', self.well + '** TEST FAILED **\n'):
            with self.assertRaises(build.Stop):
                build.result(self.queue, 1, self.print(text))
        build.result(self.queue, 1, self.print(self.well))
        with self.assertRaises(build.Stop):
            build.result(self.queue, 1, self.print('** TEST EXECUTE SUCCEEDED **\nTest run with 0 tests passed\n'), is_test=True)

    def test_a_failing_test_goes_to_whoever_asked_and_the_others_are_not_run_again(self):
        self.three()
        build.result(self.queue, 1, self.print(self.well))
        batch = build.result(self.queue, 1, self.print('✘ Test "Three" recorded an issue at ThreeTests.swift:3:9: Expectation failed: 1 == 2\n✔ Test OneTests, TwoTests\n'), is_test=True)
        self.assertEqual(self.done('claude/three')['errors'][0]['file'], 'Tests/ThreeTests.swift')
        self.assertEqual((batch['state'], any(batch['tests'].values())), ('to compile', False))
        self.assertEqual(build.result(self.queue, 1, self.print(self.well))['state'], 'passed')
        self.assertEqual(self.done('claude/one')['state'], 'passed')

    def test_a_fault_the_base_has_is_nobodys_and_so_is_one_that_nobody_wrote(self):
        old = 'struct OldTests {\n    @Test("The clock")\n    func clock() {\n        #expect(a)\n        #expect(b)\n    }\n    @Test func scan() {\n        #expect(unlisted.isEmpty)\n    }\n}\n'
        self.git('checkout', '-q', 'base'), self.commit({'Tests/OldTests.swift': old, 'Sources/Caption.swift': 'Text(plain)\n'}), self.git('push', '-q', 'origin', 'base')
        self.branch('claude/one', {'Sources/One.swift': '1\n'}, package=['OldTests'])
        self.branch('claude/two', {'Tests/OldTests.swift': old.replace('(b)', '(b == 2)'), 'Sources/Two.swift': '\n    Text(two)\n        .bold()\n'}, package=['TwoTests'])
        self.make(), build.result(self.queue, 1, self.print(self.well))
        end = '✘ Test run with 2 tests failed after 1 second with 1 issue.\n✔ Suite TwoTests passed\n'

        def clock(line):
            return f'✘ Test "The clock" recorded an issue at OldTests.swift:{line}:9: Expectation failed: a\n↳ a → false\n'

        def scan(*named):
            return '✘ Test scan() recorded an issue at OldTests.swift:8:9: Expectation failed: unlisted.isEmpty\n↳ Use the comma:\n' + ''.join(f'  {it} (x1)\n' for it in named) \
                + f'↳ unlisted → ["{named[0]}"]\n'
        plain, two = 'Sources/Caption.swift: Text(plain)', 'Sources/Two.swift: Text(two).bold()'

        # It is the line that is known, and the lead hears of any other.
        known = ['OldTests.swift:4 # mended since', 'OldTests scan Caption.swift # mended since']
        batch = build.result(self.queue, 1, self.print(clock(4) + clock(3) + scan(plain) + end), True, known)
        self.assertRegex(batch['state'], r"^stuck: nobody's, .*OldTests\.swift:3 .*\(asked for by claude/one\)$")
        self.assertEqual((len(batch['joined']), len(batch['excused']), self.done('claude/one')['state']), (2, 2, 'compiles'))
        # Read again with that one on the list too, by its name. What a test throws is told at its @Test.
        batches = self.queue.home / 'batches/1.json'
        stuck = batches.read_text()
        self.assertEqual(build.result(self.queue, 1, self.print(clock(4) + clock(3) + clock(2) + scan(plain) + end), True, ['OldTests/clock # the clock'])['state'], 'passed')
        self.assertEqual(self.done('claude/two')['state'], 'passed')
        # What a branch wrote is its own, whatever is on the list, and so is a line that a check of the code names.
        batches.write_text(stuck)
        batch = build.result(self.queue, 1, self.print(clock(5) + scan(plain, two) + end), True, ['OldTests/clock # the clock'])
        self.assertEqual([(error['file'], error['line']) for error in self.done('claude/two')['errors']], [('Tests/OldTests.swift', 5), ('Sources/Two.swift', 2)])
        self.assertEqual([entry['branch'] for entry in batch['joined']], ['claude/one'])

    def test_an_error_of_the_base_itself_is_nobodys(self):
        base = self.three()['base']
        (self.queue.home / 'bases' / f'{base}.json').unlink()
        old = self.print("/x/Sources/A.swift:1:1: error: cannot find 'Gone' in scope\n", 'old.log')
        with self.assertRaisesRegex(build.BaseUnknown, 'by itself first'):
            build.result(self.queue, 1, old)
        build.base_told(self.queue, base, old)
        batch = build.result(self.queue, 1, old)
        self.assertRegex(batch['state'], '^stuck: base is broken by itself')
        self.assertEqual((len(batch['joined']), self.done('claude/two')), (3, None))
        build.drop(self.queue, 1, [])
        with self.assertRaisesRegex(build.Stop, 'no branch is at fault'):
            build.make(self.queue)
        # The base compiles after all, so it is somebody's.
        build.base_told(self.queue, base, self.print(self.well, 'old.log'))
        self.assertEqual(len(build.make(self.queue)['joined']), 3)
        with self.assertRaises(build.Stop):
            build.base_told(self.queue, base, self.print('CompileSwift normal\n', 'old.log'))

    def test_two_compiles_one_sweep_and_twenty_five_minutes_are_all_that_a_batch_has(self):
        def names(entries):
            return [entry['branch'] for entry in entries]
        self.three()
        build.result(self.queue, 1, self.print("/x/Sources/One.swift:2:12: error: cannot find type 'Itn' in scope\n"), minutes=9)
        build.result(self.queue, 1, self.print(self.well), minutes=5)
        # Whatever passed beside the one that failed has passed, and is the first of the next batch.
        batch = build.result(self.queue, 1, self.print('✘ Test "Three" recorded an issue at ThreeTests.swift:3:9: Expectation failed: 1 == 2\n✔ Test TwoTests\n'), True, minutes=8)
        self.assertEqual((batch['state'], batch['name'], batch['seconds'], self.done('claude/two')['state'], self.done('claude/three')['state']), ('passed', 'claude/batch-1-3', 22 * 60, 'passed', 'failed'))
        self.assertIn(batch['commit'], self.git('ls-remote', 'origin', 'refs/heads/claude/batch-1-3'))
        self.branch('claude/four', {'Sources/Four.swift': '4\n'}, package=['FourTests'])
        self.assertEqual(names(self.make()['joined']), ['claude/two', 'claude/four'])
        # A compile that took them all leaves nothing for the tests, which are said and wait.
        batch = build.result(self.queue, 2, self.print(self.well), minutes=26)
        self.assertEqual((batch['state'], self.done('claude/four')['untested'], names(self.queue.waiting())), ('out of time', ['FourTests'], ['claude/four']))

    def test_a_list_of_what_is_known_gives_its_reasons(self):
        for text in ('OldTests.swift:4\n', 'OldTests.swift:4 #\n'):
            with self.assertRaises(build.Stop):
                build.known_faults(self.print(text)[0])
        self.assertEqual(build.known_faults(self.print('# Of the base\n\nOldTests.swift:4/6 # why\n')[0]), ['OldTests.swift:4/6 # why'])

    def test_an_error_in_a_macro_is_where_the_macro_is_written(self):
        found = build.errors("macro expansion #expect:1:22: error: errors thrown from here are not handled\n`- /x/Tests/ThreeTests.swift:3:131: note: expanded code originates here\n"
                             "\x1b[1m/x/Tests/ThreeTests.swift:9:1: \x1b[31merror: switch must be exhaustive [#\x1b]8;;https://docs.swift.org/x\x1b\\Switch\x1b]8;;\x1b\\]\n  |- note: add missing case: '.gone'\n", {'Tests/ThreeTests.swift'})
        self.assertEqual([(error['file'], error['line']) for error in found], [('Tests/ThreeTests.swift', 3), ('Tests/ThreeTests.swift', 9)])
        self.assertEqual(found[1]['says'], 'switch must be exhaustive [#Switch]')
        self.assertIn('.gone', found[1]['more'])


class ByHandTests(QueueCase):
    def test_what_was_joined_by_hand_is_mended_and_keeps_everybody(self):
        self.branch('claude/one', {'Sources/One.swift': 'struct One {\n    let one = 1\n}\n'}, package=['OneTests'])
        self.branch('claude/two', {'Sources/Two.swift': 'struct Two {}\n'}, package=['TwoTests'])
        self.branch('claude/late', {'Sources/Late.swift': 'struct Late {}\n'})
        self.git('checkout', '-q', '-b', 'claude/join', 'base')
        for name in ('one', 'two'):
            self.git('merge', '-q', '--no-ff', '--no-edit', f'claude/{name}')
        first = self.commit({'Sources/Two.swift': 'struct Two { let two = one }\n'})
        self.git('push', '-q', 'origin', 'claude/join')
        build.submit(self.queue, self.work, {'package': ['JoinTests']})
        batch = build.take(self.queue, 'HEAD', 'base', ['claude/join'])
        self.assertEqual((batch['commit'], sorted(batch['tests']['package'])), (first, ['JoinTests', 'OneTests', 'TwoTests']))
        self.assertEqual([entry['branch'] for entry in self.queue.waiting()], ['claude/late'])
        here = self.queue.settings['worktree']
        batch = build.result(self.queue, 1, self.print(f"{here}/Sources/Two.swift:1:28: error: cannot find 'one' in scope\n{here}/Sources/A.swift:2:5: error: something else\n** BUILD FAILED **\n"))
        self.assertEqual((batch['state'], len(batch['joined']), len(batch['nobodys'])), ('to mend', 3, 1))
        self.assertIn('claude/join', batch['faults'])
        self.assertNotIn('claude/two', batch['faults'])
        with self.assertRaisesRegex(build.Stop, 'does not stand on'):
            build.take(self.queue, 'base')
        second = self.commit({'Sources/Two.swift': 'struct Two { let two = 2 }\n'})
        batch = build.take(self.queue, 'HEAD')
        self.assertEqual((batch['commit'], batch['state'], batch['name'], len(batch['joined'])), (second, 'to compile', 'claude/batch-1', 3))
        self.assertEqual(build.result(self.queue, 1, self.print('** BUILD SUCCEEDED **\n'))['state'], 'to test')
        batch = build.result(self.queue, 1, self.print('Test "OneTests" recorded an issue at One.swift:2:5: Expectation failed: no\nSuite "TwoTests" passed\n✘ Test run with 2 tests failed\n'), is_test=True)
        self.assertEqual(batch['state'], 'passed')
        self.assertIn('is in batch 1 with 1 still to mend', self.done('claude/one')['says'])
        self.assertEqual(self.done('claude/two')['says'], 'passed in batch 1')


class RunningTests(QueueCase):
    # The compiler is unhappy with whatever holds BAD, and each test it is asked for passes.
    compiler = 'grep -Hn BAD Sources/* | sed -E "s|^([^:]*:[0-9]*):.*|$PWD/\\1:1: error: this is BAD|"; grep -q BAD Sources/* || echo "Build complete! (1s)"; echo >> ../compiled'
    tester = 'echo "Test $1 passed"; echo "✔ Test run with 1 tests passed"; echo "$1" >> ../tested'

    def setUp(self):
        super().setUp()
        self.release = self.folder / 'RELEASE-PID'
        self.queue.settings = {**self.queue.settings, 'building': str(self.folder / 'building'), 'scratch': str(self.folder / 'scratch'), 'products': str(self.folder / 'products'),
                               'turn': None, 'free gigabytes': 0}
        self.compiles(self.compiler)

    def compiles(self, script):
        self.queue.settings['commands'] = {'compile': {'package': ['sh', '-c', script.replace('{', '{{').replace('}', '}}')]}, 'test': {'package': ['sh', '-c', self.tester, 'test', '{tests}']}}

    def count(self, name):
        return (self.folder / name).read_text().split() if name == 'tested' else (self.folder / name).read_text().count('\n')

    def test_all_of_it_by_itself(self):
        self.branch('claude/one', {'Sources/One.swift': 'fine\nBAD\n'}, package=['OneTests'])
        self.branch('claude/two', {'Sources/Two.swift': 'fine\n'}, package=['TwoTests'])
        self.assertEqual(build.run(self.queue)['state'], 'passed')
        self.assertEqual(self.done('claude/one')['says'], 'Sources/One.swift:2 this is BAD')
        self.assertEqual((self.done('claude/two')['state'], self.count('compiled'), self.count('tested')), ('passed', 2, ['TwoTests']))
        self.assertIsNone(build.run(self.queue))

    def test_never_beside_a_release(self):
        self.branch('claude/one', {'Sources/One.swift': 'fine\n'})
        self.release.write_text(str(os.getpid()))
        with self.assertRaisesRegex(build.Stop, 'release'):
            build.run(self.queue)
        self.assertEqual(len(self.queue.waiting()), 1)
        self.release.unlink()
        # One that begins in the middle stops it, and it goes on afterwards.
        self.compiles(f'echo {os.getpid()} > {self.release}; sleep 60')
        began = time.time()
        with self.assertRaisesRegex(build.Stop, 'release began'):
            build.run(self.queue)
        self.assertLess(time.time() - began, 30)
        self.release.unlink()
        self.compiles(self.compiler)
        self.assertEqual(build.run(self.queue)['name'], 'claude/batch-1')
        self.assertEqual(self.done('claude/one')['state'], 'compiles')

    def test_at_the_end_of_its_minutes_it_stops_and_the_rest_waits_for_the_next_once(self):
        self.branch('claude/one', {'Sources/One.swift': 'fine\n'}, package=['OneTests'])
        self.queue.settings['minutes'] = 0.01
        self.compiles('sleep 60')
        self.assertEqual(build.run(self.queue)['state'], 'out of time')
        self.assertEqual([entry['tests']['package'] for entry in self.queue.waiting()], [['OneTests']])
        self.assertEqual(build.run(self.queue)['name'], 'claude/batch-2')
        self.assertEqual((self.queue.waiting(), self.done('claude/one')['untested']), ([], ['OneTests']))

    def test_only_what_was_asked_for_is_run_and_each_app_has_its_own_folder(self):
        batch = {'commit': 'abc', 'tests': {'package': [], 'iphone': ['LiveRunTests', 'IronroadUITests/TrainRunTests/testAll'], 'watch': [], 'journeys': []}}
        settings = {**build.SETTINGS, 'commands': {}}
        test = build.steps(settings, batch, True)
        self.assertEqual((list(test), test['iphone'][-2:]), (['iphone'], ['-only-testing:IronroadTests/LiveRunTests', '-only-testing:IronroadUITests/TrainRunTests/testAll']))
        folders = [command[command.index('-derivedDataPath') + 1] for name, command in build.steps(settings, batch, False).items() if name != 'package']
        self.assertEqual(len(set(folders)), 2)

    def test_a_journey_is_said_to_be_untested(self):
        self.branch('claude/one', {'Sources/One.swift': 'fine\n'}, journeys=['testAll'])
        build.run(self.queue)
        self.assertEqual((self.done('claude/one')['state'], self.done('claude/one')['untested']), ('untested', ['testAll']))

    def test_a_builder_that_is_killed_leaves_no_lock(self):
        script = f'import importlib.util as u, time; s = u.spec_from_file_location("q", {str(ROOT / "tools/build/queue.py")!r}); q = u.module_from_spec(s); s.loader.exec_module(q)\n' \
                 f'with q.Queue({str(self.queue.home)!r}).lock("builder"): print("mine", flush=True); time.sleep(60)'
        other = subprocess.Popen([sys.executable, '-c', script], stdout=subprocess.PIPE, text=True)
        self.addCleanup(other.stdout.close)
        other.stdout.readline()
        with self.assertRaises(build.Stop), self.queue.lock('builder', waits=False):
            pass
        other.kill(), other.wait()
        with self.queue.lock('builder', waits=False):
            pass


if __name__ == '__main__':
    unittest.main()
