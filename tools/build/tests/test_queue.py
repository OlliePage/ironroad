import importlib.util, json, os, subprocess, tempfile, unittest
from pathlib import Path

# By its path: the standard library has a `queue` of its own.
spec = importlib.util.spec_from_file_location('build_queue', Path(__file__).resolve().parents[1] / 'queue.py')
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)


class QueueCase(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        self.queue = build.Queue(self.folder / 'queue')
        self.queue.log = lambda line: self.lines.append(line)
        self.lines = []
        self.origin, self.work = self.folder / 'origin.git', self.folder / 'work'
        subprocess.run(['git', 'init', '-q', '--bare', '-b', 'base', self.origin], check=True)
        subprocess.run(['git', 'clone', '-q', self.origin, self.work], check=True, capture_output=True)
        self.git('config', 'user.name', 'Claude'), self.git('config', 'user.email', 'noreply@anthropic.com')
        self.git('checkout', '-q', '-b', 'base')
        self.commit({'Sources/A.swift': 'struct A {}\n'})
        self.git('push', '-q', 'origin', 'base')

    def git(self, *arguments):
        return build.git(self.work, *arguments)

    def commit(self, files):
        for name, text in files.items():
            (self.work / name).parent.mkdir(parents=True, exist_ok=True)
            (self.work / name).write_text(text)
        self.git('add', '-A'), self.git('commit', '-q', '-m', 'work')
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


if __name__ == '__main__':
    unittest.main()
