"""The check on a phone's fifteen minutes. The app's own page answers to the same runs (WorldRunTests.swift)."""
import contextlib
import copy
import io
import json
from pathlib import Path
import tempfile
import unittest

import world_run

RUNS = world_run.REPOSITORY / 'game/tests/Fixtures/world-run'
LIMITS = json.loads(world_run.LIMITS.read_text())


def changed(changes):
    run = json.loads((RUNS / 'held.json').read_text())
    for path, value in changes.items():
        *way, last = path.split('.')
        place = run
        for step in way:
            place = place[step]
        if value is None:
            del place[last]
        else:
            place[last] = value
    return run


class WorldRunTests(unittest.TestCase):
    def test_each_run_is_judged_as_the_app_judges_it(self):
        for case in json.loads((RUNS / 'cases.json').read_text()):
            with self.subTest(case['name']):
                run = changed(case['changes'])
                why = world_run.refusals(run, LIMITS)
                self.assertEqual(world_run.answer(run, LIMITS), case['answer'])
                self.assertEqual(len(why), case['refusals'])
                self.assertIn(case.get('says', ''), ' '.join(why))
                failed = [limit['id'] for limit, _, verdict in world_run.rows(run, LIMITS) if verdict == 'fails']
                self.assertCountEqual(failed, case.get('fails', []))

    def test_every_limit_is_one_number_with_its_reason(self):
        names = [limit['id'] for limit in LIMITS['limits']]
        self.assertEqual(len(names), len(set(names)))
        for limit in LIMITS['limits']:
            with self.subTest(limit['id']):
                self.assertEqual(('most' in limit) + ('least' in limit), 1)
                self.assertTrue(limit['why'])
                self.assertTrue(limit.get('source', 'https://developer.apple.com/').startswith('https://developer.apple.com/'))
                # What does not name Apple's page has to say that the number is ours.
                self.assertTrue('source' in limit or limit['why'].startswith('Ours'))

    def test_the_world_waits_for_every_machine(self):
        phone, pad = changed({}), changed({'device.model': 'iPad17,3', 'device.kind': 'iPad'})
        simulated = copy.deepcopy(pad)
        simulated['device']['isSimulator'] = True
        self.assertEqual(world_run.missing([phone], LIMITS), ['iPad'])
        self.assertEqual(world_run.missing([phone, simulated], LIMITS), ['iPad'])
        self.assertEqual(world_run.missing([phone, pad], LIMITS), [])
        # Another iPhone holding it says nothing of this one.
        self.assertEqual(world_run.missing([changed({'device.model': 'iPhone19,1'}), pad], LIMITS), ['iPhone 17 Pro'])

    def test_from_the_command_line(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'run.json'
            path.write_text(json.dumps(changed({'device.isSimulator': True})))
            with contextlib.redirect_stdout(io.StringIO()) as said:
                self.assertEqual(world_run.main([str(path)]), 1)
        self.assertIn('Simulator', said.getvalue())
        self.assertIn('Still to hold: iPhone 17 Pro, iPad.', said.getvalue())


if __name__ == '__main__':
    unittest.main()
