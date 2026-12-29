"""Approved recipe content must ship from the canonical editable catalogue."""
import json
from pathlib import Path
import sqlite3
import unittest

ROOT = Path(__file__).resolve().parents[2]

class MixingContentTests(unittest.TestCase):
    def test_approved_recipe_rows_and_registered_items(self):
        with sqlite3.connect(f'file:{ROOT / "game/content/ironroad-content.sqlite"}?mode=ro', uri=True) as db:
            ids = {r[0] for r in db.execute('SELECT id FROM item')}
            expected = {'whey_shake', 'creatine_shake', 'whey_lump', 'creatine_salts',
                        'fortified_whey_shake', 'fortified_creatine_shake'}
            self.assertTrue(expected <= ids, f'Missing approved mixing items: {expected - ids}')
            source = json.loads((ROOT / 'design/items/approved/armoury-v1/balance-draft/catalogue.json').read_text())
            actual = list(db.execute('SELECT id, output_id, output_quantity FROM item_recipe ORDER BY id'))
            approved = sorted((r['recipe_id'], r['output_id'], r['output_quantity']) for r in source['recipes'])
            self.assertEqual(actual, approved)
            for recipe in source['recipes']:
                actual_inputs = list(db.execute('SELECT item_id, quantity FROM item_recipe_input WHERE recipe_id=? ORDER BY item_id', (recipe['recipe_id'],)))
                self.assertEqual(actual_inputs, sorted((r['item_id'], r['quantity']) for r in recipe['inputs']))

if __name__ == '__main__':
    unittest.main()
