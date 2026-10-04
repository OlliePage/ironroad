"""Authored proportion corrections must stay attached to the right base mesh."""
from pathlib import Path
import sys
import unittest
import numpy as np

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE))
BASE = HERE.parents[2]/'design/authoring/2026-10-04-traveller-reference-study/reference-base.npz'


class BodySculptContract(unittest.TestCase):
    def setUp(self):
        self.data = dict(np.load(BASE))

    def test_fixed_identity_and_ground_contacts_are_unchanged(self):
        from reference_body_sculpt import apply_body_sculpt
        points = self.data['coords']
        result = apply_body_sculpt(points, self.data)
        fixed = (points[:, 2] > 1.515) | (points[:, 2] < .085)
        ids = [i for i, b in enumerate(self.data['bone_names'])
               if str(b).startswith(('wrist', 'finger', 'metacarpal'))]
        fixed |= self.data['skin_weights'][:, ids].sum(1) > .999
        np.testing.assert_array_equal(result[fixed], points[fixed])
        self.assertTrue(np.isfinite(result).all())
        self.assertGreater(np.linalg.norm(result-points, axis=1).max(), .020)
        self.assertLess(np.linalg.norm(result-points, axis=1).max(), .050)

    def test_reordered_source_vertices_are_rejected(self):
        from reference_body_sculpt import apply_body_sculpt
        data = dict(self.data)
        data['coords'] = data['coords'][::-1].copy()
        with self.assertRaisesRegex(ValueError, 'source'):
            apply_body_sculpt(data['coords'], data)

    def test_constant_sculpt_does_not_replace_a_training_deformation(self):
        from reference_body_sculpt import apply_body_sculpt
        points = self.data['coords']
        trained = points.copy()
        trained[200:400, 1] += .008
        actual = apply_body_sculpt(trained, self.data)-apply_body_sculpt(points, self.data)
        np.testing.assert_allclose(actual, trained-points, atol=2e-16)


if __name__ == '__main__':
    unittest.main()
