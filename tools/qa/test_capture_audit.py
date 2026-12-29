"""The list of the audit's pictures against the app and its journeys; no simulator is started."""
from pathlib import Path
import re
import unittest

import capture_audit
from capture_audit import PICTURES, attached, named

REPOSITORY = Path(__file__).resolve().parents[2]
AUDIT = REPOSITORY / 'design/reviews/2026-10-03-app-audit'
JOURNEYS = (REPOSITORY / 'app/tests/iOSUITests/IronroadJourneyTests.swift').read_text()
APP = '\n'.join(path.read_text() for path in (REPOSITORY / 'app/sources').rglob('*.swift'))


class PictureTests(unittest.TestCase):
    def test_every_capture_of_the_audit_is_on_the_list_once(self):
        names = [picture.name for picture in PICTURES]
        self.assertEqual(len(names), len(set(names)))
        self.assertEqual({name.split('-')[0] for name in names}, {f'{number:02}' for number in range(29)})
        self.assertLessEqual({path.stem for path in (AUDIT / 'before').glob('*.jpg')}, set(names))

    def test_every_argument_and_variable_is_one_that_the_app_reads(self):
        for picture in PICTURES:
            for word in picture.arguments:
                if word.startswith('--'):
                    self.assertIn(f'"{word.split("=")[0]}', APP, picture.name)
            for variable in picture.environment:
                self.assertIn(f'"{variable}"', APP, picture.name)

    def test_no_launch_can_reach_a_server_or_a_key(self):
        for picture in PICTURES:
            if not picture.journey:
                self.assertTrue({'--ironroad-ui-smoke', '--ironroad-first-run'} & set(picture.arguments), picture.name)
                self.assertNotIn('--ironroad-live-demo', picture.arguments)

    def test_each_journey_keeps_the_picture_it_is_named_for(self):
        for picture in PICTURES:
            if picture.journey:
                body = re.search(rf'func {picture.journey}\(\).*?\n    }}\n', JOURNEYS, re.S)
                self.assertIsNotNone(body, picture.journey)
                self.assertIn(f'photograph("{picture.name}")', body.group(0))
                self.assertFalse(picture.arguments or picture.touch, picture.name)

    def test_the_runbook_lists_every_picture_as_the_program_does(self):
        book = (AUDIT / 'capture-runbook.md').read_text()
        for picture in PICTURES:
            row = next((line for line in book.splitlines() if line.startswith(f'| `{picture.name}` |')), '')
            for word in (*picture.arguments, *picture.proves.split(), picture.touch, picture.journey,
                         *(f'{key}={value}' for key, value in picture.environment.items())):
                self.assertIn(word, row, picture.name)

    def test_a_picture_goes_by_its_number_only_where_that_is_enough(self):
        self.assertEqual(named('15').name, '15-skills')
        self.assertEqual(named('08-notifications-panel').proves, 'F13 F14')
        for word in ('08', '99', 'skills'):
            with self.assertRaises(SystemExit):
                named(word)

    def test_an_exported_picture_is_found_by_the_name_the_journey_gave_it(self):
        manifest = [{'attachments': [
            {'suggestedHumanReadableName': '12-after-diary_0_ABC.png', 'exportedFileName': 'one.png'},
            {'suggestedHumanReadableName': 'What was on the screen_0_DEF.txt', 'exportedFileName': 'two.txt'}]}, {}]
        self.assertEqual(attached(manifest, ['12-after-diary', '03-settings-lower']), {'12-after-diary': 'one.png'})


if __name__ == '__main__':
    unittest.main()
