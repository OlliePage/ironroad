"""One version number everywhere: it comes from What's new, and never goes down."""
import json
import sys
import tempfile
import unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parents[1]))
from release_version import RELEASES, VersionError, next_version, release_number

ROOT = Path(__file__).resolve().parents[2]


class ReleaseVersionTests(unittest.TestCase):
    def number(self, *labels):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / RELEASES
            path.parent.mkdir(parents=True)
            path.write_text(json.dumps({'releases': [{'date': 'x', 'label': label} if label else {'date': 'x'}
                                                     for label in labels]}))
            return release_number(folder)

    def test_the_newest_label_is_the_release(self):
        self.assertEqual(self.number('Version 60', 'Version 56'), 60)
        self.assertEqual(self.number(None, 'Welcome', 'Version 60'), 60)

    def test_any_other_wording_is_refused(self):
        for labels in (('Server v61', 'Version 60'), ('Version 60.1',), ('v60',), ()):
            with self.subTest(labels=labels), self.assertRaises(VersionError):
                self.number(*labels)

    def test_the_first_app_is_whole_and_the_next_ones_count_up(self):
        self.assertEqual(next_version(60, {'0.1.0', '0.2.0', '59.3'}), '60')
        self.assertEqual(next_version(60, {'60'}), '60.1')
        self.assertEqual(next_version(60, {'60', '60.9', '60.10'}), '60.11')

    def test_it_never_goes_down(self):
        with self.assertRaisesRegex(VersionError, 'already has 61'):
            next_version(60, {'61'})

    def test_the_real_whats_new_gives_a_number(self):
        self.assertGreaterEqual(release_number(ROOT), 60)


if __name__ == '__main__':
    unittest.main()
