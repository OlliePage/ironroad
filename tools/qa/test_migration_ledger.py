import unittest

from migration_ledger import expected_applied_identifiers


class MigrationLedgerTests(unittest.TestCase):
    registered = ['v22', 'v23', 'v33', 'v29', 'v34', 'v24', 'v25', 'v35']

    def test_reserved_migration_appends_after_actual_deployed_history(self):
        expected = ['v22', 'v33', 'v23', 'v29', 'v34', 'v24', 'v25', 'v35']
        self.assertNotEqual(expected, self.registered)
        self.assertEqual(expected_applied_identifiers(['v22', 'v33'], self.registered), expected)

    def test_already_upgraded_history_is_idempotent(self):
        applied = ['v22', 'v33', 'v23', 'v29', 'v34', 'v24', 'v25', 'v35']
        self.assertEqual(expected_applied_identifiers(applied, self.registered), applied)

    def test_empty_and_ordinary_prefixes_follow_registration_order(self):
        for before in [[], ['v22'], self.registered]:
            with self.subTest(before=before):
                self.assertEqual(expected_applied_identifiers(before, self.registered), self.registered)

    def test_unknown_applied_migration_is_refused(self):
        with self.assertRaises(ValueError):
            expected_applied_identifiers(['v22', 'unexpected'], self.registered)

    def test_duplicate_applied_migration_is_refused(self):
        with self.assertRaises(ValueError):
            expected_applied_identifiers(['v22', 'v22'], self.registered)

    def test_empty_or_duplicate_registration_is_refused(self):
        for registered in [[], ['v22', 'v22']]:
            with self.subTest(registered=registered), self.assertRaises(ValueError):
                expected_applied_identifiers([], registered)
