import unittest
from energy_slice4 import snapshot_payload, lower_attestation, assert_timeline, original_score, assert_levels

class Slice4ContractTests(unittest.TestCase):
    def test_snapshot_is_nine_field_immutable_identity(self):
        a = snapshot_payload(22, 0, 1000.125, 900, 'U')
        b = snapshot_payload(22, 0, 1000.125, 900, 'U')
        self.assertEqual(len(a), 9)
        self.assertNotEqual(a['snapshotID'], b['snapshotID'])
        self.assertEqual(a['asOf'], '1970-01-01T00:16:40.125Z')
        self.assertTrue(a['storeInstanceID'].startswith('qa-slice4'))

    def test_attestation_uses_reference_date_and_exact_cursor(self):
        challenge = dict(workoutID='D', challenge='token', formulaVersion=1, evidenceVersion=1,
                         energyRulesVersion=1, requiredDebitCursor=8)
        p = lower_attestation(challenge, 978307210.5)
        self.assertEqual(p['computedAt'], 10.5)
        self.assertEqual(p['workoutCursor'], 8)
        self.assertEqual(p['preWorkoutBalance'], 7)
        self.assertEqual(p['storeInstanceID'], 'qa-slice4-lower-attestation')

    def test_reject_future_and_rounding_boundary(self):
        assert_timeline(100.001, 102, 104, 114, 114.5)
        for values in [(102,102,104,114,115), (100,102,102,112,114), (100,102,104,114,113.99)]:
            with self.assertRaises(AssertionError): assert_timeline(*values)

    def test_original_preserves_null_and_levels_use_all_skills(self):
        self.assertEqual(original_score({'scored_balance':None,'scored_tier':'normal','tier':'lowEnergy'}),
                         {'scored_balance':None,'scored_tier':'normal'})
        assert_levels([dict(skill='chest',level=2),dict(skill='back',level=3)],
                      [dict(skill='back',level=3),dict(skill='chest',level=2)])
        with self.assertRaises(AssertionError): assert_levels([dict(skill='chest',level=2)], [dict(skill='chest',level=1)])
        with self.assertRaises(AssertionError): assert_levels([dict(skill='chest',level=2)], [])

if __name__ == '__main__': unittest.main()
