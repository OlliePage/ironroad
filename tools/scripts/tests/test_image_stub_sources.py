"""The stand-in sources the server image compiles its packages with."""
import json
from pathlib import Path
import re
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).parents[1]))
import image_stub_sources as stubs

ROOT = Path(__file__).parents[3]
PACKAGE = {'targets': [
    {'name': 'Core', 'type': 'regular', 'resources': []},
    {'name': 'Shared', 'type': 'regular', 'path': 'app/sources/Shared/Rules', 'resources': []},
    {'name': 'the-server', 'type': 'executable'},
    {'name': 'CoreTests', 'type': 'test', 'resources': [{'path': 'Fixtures/one.json'}]},
]}


class StubTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(); self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)

    def files(self):
        return sorted(str(p.relative_to(self.root)) for p in self.root.rglob('*') if p.is_file() or p.is_symlink())

    def test_every_target_gets_a_file_where_swiftpm_looks_for_it(self):
        stubs.write(PACKAGE, self.root)
        self.assertEqual(self.files(), ['.build/stub-targets.json', 'app/sources/Shared/Rules/Stub.swift', 'game/sources/Core/Stub.swift',
                                        'game/sources/the-server/main.swift', 'game/tests/CoreTests/Fixtures/one.json',
                                        'game/tests/CoreTests/Stub.swift'])

    def test_real_sources_are_never_written_over(self):
        (self.root / 'game/sources/Core').mkdir(parents=True)
        with self.assertRaisesRegex(SystemExit, 'exists already'):
            stubs.write(PACKAGE, self.root)

    def test_nothing_of_a_stand_in_is_left_and_the_packages_stay(self):
        stubs.write(PACKAGE, self.root)
        release = self.root / '.build/x86_64/release'
        ours = ['Core.build/Stub.swift.o', 'Modules/Core.swiftmodule', 'the-server',
                'the-server.product/Objects.LinkFileList', 'the_server.build/main.swift.o']
        packages = ['CoreMetrics.build/Metrics.swift.o', 'Modules/CoreMetrics.swiftmodule', 'NIO.build/a.o']
        for name in ours + packages:
            (release / name).parent.mkdir(parents=True, exist_ok=True); (release / name).write_text('')
        (self.root / '.build/release').symlink_to(release)
        stubs.remove(self.root)
        self.assertEqual(self.files(), ['.build/release'] + sorted('.build/x86_64/release/' + name for name in packages))


class DockerfileTests(unittest.TestCase):
    def test_the_packages_are_built_before_any_of_our_code_is_copied(self):
        lines = (ROOT / 'Dockerfile').read_text()
        packages, ours = lines.index('image_stub_sources.py remove'), lines.index('COPY game/sources')
        self.assertLess(packages, ours)
        copied = re.findall(r'(?m)^COPY (.+)$', lines[:ours])
        self.assertEqual(copied, ['Package.swift Package.resolved ./', 'tools/scripts/image_stub_sources.py ./tools/scripts/'])

    def test_both_builds_are_the_same_command(self):
        # Another product or configuration would compile the packages a second time.
        builds = re.findall(r'swift build [^\\\n]+', (ROOT / 'Dockerfile').read_text())
        self.assertEqual([build.strip() for build in builds], ['swift build -c release --product ironroad-server'] * 2)


if __name__ == '__main__':
    unittest.main()
