"""Material study boundaries: original bytes, exclusive output and geometry parity."""
import hashlib
from array import array
import importlib.util
import os
from pathlib import Path
import tempfile
import unittest

MODULE = Path(__file__).parents[1] / 'traveller_material_candidate.py'


class CandidatePolicyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        spec = importlib.util.spec_from_file_location('candidate', MODULE)
        cls.module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(cls.module)

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(dir=os.environ.get('IRONROAD_CANDIDATE_TEST_SCRATCH'))
        self.addCleanup(self.tmp.cleanup)
        # macOS keeps its temporary folder behind a link (/var), which the tool refuses.
        self.root = Path(self.tmp.name).resolve()
        self.source = self.root / 'original.blend'
        self.source.write_bytes(b'preserved source')
        self.pin = hashlib.sha256(b'preserved source').hexdigest()

    def test_changed_source_fails_without_creating_output(self):
        self.source.write_bytes(b'changed source')
        with self.assertRaisesRegex(ValueError, 'SHA256'):
            self.module.prepare(self.source, self.pin, self.root / 'out', self.root)
        self.assertFalse((self.root / 'out').exists())

    def test_new_output_preserves_original_bytes(self):
        out = self.module.prepare(self.source, self.pin, self.root / 'out', self.root)
        self.assertTrue(out.is_dir())
        self.assertEqual(self.source.read_bytes(), b'preserved source')
        self.assertEqual(list(out.iterdir()), [])

    def test_existing_output_is_never_reused(self):
        out = self.root / 'out'
        out.mkdir()
        (out / 'unique.txt').write_text('keep')
        with self.assertRaises(FileExistsError):
            self.module.prepare(self.source, self.pin, out, self.root)
        self.assertEqual((out / 'unique.txt').read_text(), 'keep')

    def test_output_symlink_and_source_ancestor_refused(self):
        target = self.root / 'target'
        target.mkdir()
        alias = self.root / 'alias'
        alias.symlink_to(target, target_is_directory=True)
        for out in (alias / 'new', self.root):
            with self.subTest(out=out), self.assertRaises(ValueError):
                self.module.prepare(self.source, self.pin, out, self.root)
        self.assertFalse((target / 'new').exists())

    def test_output_escape_refused(self):
        with self.assertRaises(ValueError):
            self.module.prepare(self.source, self.pin, self.root.parent / 'escape', self.root)

    def test_parity_refuses_geometry_and_driver_drift(self):
        before = {'geometry': {'body': 'mesh-a'}, 'rig': {'drivers': ['a']}}
        for after in ({'geometry': {'body': 'mesh-b'}, 'rig': before['rig']},
                      {'geometry': before['geometry'], 'rig': {'drivers': ['b']}}):
            with self.subTest(after=after), self.assertRaisesRegex(ValueError, 'parity'):
                self.module.require_parity(before, after)
        self.module.require_parity(before, dict(before))

    def test_resource_policy_refuses_unpacked_or_unexpected_images(self):
        expected = {'R01.png': 'a', 'native.png': 'b'}
        self.module.require_images({'R01.png': 'a', 'native.png': 'b'}, expected)
        for images in ({'R01.png': 'a'}, {'R01.png': 'c', 'native.png': 'b'},
                       {'R01.png': 'a', 'native.png': 'b', 'extra.png': 'c'}):
            with self.subTest(images=images), self.assertRaisesRegex(ValueError, 'packed image'):
                self.module.require_images(images, expected)

    def test_budget_detects_overrun_without_removing_files(self):
        out = self.root / 'out'
        out.mkdir()
        keep = out / 'file'
        keep.write_bytes(b'12345')
        with self.assertRaisesRegex(ValueError, 'budget'):
            self.module.check_budget(out, 4)
        self.assertEqual(keep.read_bytes(), b'12345')

    def test_unexpected_handler_refused(self):
        baseline = {'load_post': ['factory.handler']}
        self.module.require_handlers({'load_post': ['factory.handler']}, baseline)
        with self.assertRaisesRegex(ValueError, 'handler'):
            self.module.require_handlers({'load_post': ['factory.handler', 'embedded.run']}, baseline)

    def test_integer_pair_attribute_hashes_both_components(self):
        class PairValues:
            def __len__(self):
                return 2

            def foreach_get(self, name, destination):
                assert name == 'value'
                destination[:] = array('i', [1, 20, 3, 40])

        want = hashlib.sha256(array('i', [1, 20, 3, 40]).tobytes()).hexdigest()
        self.assertEqual(self.module.attribute_digest(PairValues(), 'INT32_2D'), want)
        with self.assertRaisesRegex(ValueError, 'attribute type'):
            self.module.attribute_digest(PairValues(), 'UNQUALIFIED')

    def test_eye_diagnostic_whitelist_preserves_iris_pupil_and_other_slots(self):
        original = {self.module.BODY: ['skin'], 'Cornea | l': ['glass'],
                    'Cornea | r': ['glass'], 'Iris | l': ['brown'], 'Pupil | r': ['black']}
        wanted = {self.module.BODY: ['new-skin'], 'Cornea | l': ['coat'],
                  'Cornea | r': ['coat'], 'Iris | l': ['brown'], 'Pupil | r': ['black']}
        self.assertEqual(self.module.expected_assignments(original, 'new-skin', 'coat'), wanted)
        self.assertEqual(original['Cornea | l'], ['glass'])
        missing = dict(original); del missing['Cornea | r']
        with self.assertRaisesRegex(ValueError, 'single material slot'):
            self.module.expected_assignments(missing, 'new-skin', 'coat')


if __name__ == '__main__':
    unittest.main()
