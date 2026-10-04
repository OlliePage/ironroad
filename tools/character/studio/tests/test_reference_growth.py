"""The new reference body itself must grow, not just the superseded proof."""
import importlib.util
from pathlib import Path
import sys
import unittest
import numpy as np

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE))
BASE = HERE.parents[2] / 'design/authoring/2026-10-04-traveller-reference-study/reference-base.npz'


class ReferenceGrowthContract(unittest.TestCase):
    def model(self):
        spec = importlib.util.find_spec('reference_growth')
        self.assertIsNotNone(spec, 'The improved reference model still has no growth implementation')
        from reference_growth import ReferenceTraveller
        return ReferenceTraveller(BASE)

    def test_new_base_contains_the_actual_pose_mapping(self):
        with np.load(BASE) as data:
            self.assertIn('pose_linear', data.files, 'Missing mapping from anatomical rest deltas to this body')
            self.assertEqual(data['pose_linear'].shape, (len(data['coords']), 3, 3))

    def test_regions_grow_independently_and_identity_does_not(self):
        model = self.model()
        for i, skill in enumerate(model.skills):
            delta = model.coordinates({skill: 99}) - model.base
            self.assertGreater(np.linalg.norm(delta, axis=1).max(), .005, skill)
            np.testing.assert_array_equal(delta[model.support[:, i] == 0], 0, err_msg=skill)
            np.testing.assert_array_equal(delta[model.identity], 0, err_msg=skill)

    def test_all_twenty_stages_are_finite_distinct_and_keep_stature(self):
        model = self.model()
        for skill in model.skills:
            previous = None
            self.assertEqual(len(model.stage_levels), 20)
            for level in model.stage_levels:
                current = model.coordinates({skill: level})
                self.assertTrue(np.isfinite(current).all(), (skill, level))
                self.assertAlmostEqual(np.ptp(current[model.visible, 2]), 1.8, places=3)
                if previous is not None:
                    self.assertGreater(np.abs(current-previous).max(), 1e-7, (skill, level))
                previous = current

    def test_mixed_training_adds_without_resetting_other_muscles(self):
        model = self.model()
        expected = model.base + model.delta('chest', 9) + model.delta('quads', 16)
        actual = model.coordinates({'chest': model.stage_levels[8], 'quads': model.stage_levels[15]})
        np.testing.assert_allclose(actual, expected, atol=1e-10)

    def test_maximum_leg_growth_does_not_cross_the_body_midline(self):
        model = self.model()
        x, _, z = model.base.T
        thigh = model.visible & (z > .59) & (z < .95) & (abs(x) > .005)
        for values in ({'quads': 99}, {'hamstrings': 99}, {'quads': 99, 'hamstrings': 99},
                       {s: 99 for s in model.skills}):
            current = model.coordinates(values)
            self.assertTrue(np.all(current[thigh, 0]*np.sign(x[thigh]) > 0), values)

    def test_hand_shape_does_not_inflate_with_forearms(self):
        model=self.model()
        columns=[i for i,b in enumerate(model.data['bone_names'])
                 if str(b).startswith(('wrist','finger','metacarpal'))]
        hands=model.data['skin_weights'][:,columns].sum(1)>.95
        self.assertGreater(hands.sum(),1000)
        np.testing.assert_array_equal(model.coordinates({'forearms':99})[hands],model.base[hands])

    def test_level_one_is_the_refined_reference_and_invalid_skill_is_rejected(self):
        model = self.model()
        np.testing.assert_array_equal(model.coordinates({}), model.base)
        np.testing.assert_array_equal(model.coordinates({s: 1 for s in model.skills}), model.base)
        with self.assertRaises(ValueError):
            model.coordinates({'shoulder': 99})


if __name__ == '__main__':
    unittest.main()
