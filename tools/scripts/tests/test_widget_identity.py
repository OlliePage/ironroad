"""Placed widgets and complications must survive every build.

iOS remembers a Home Screen widget, and watchOS a complication, by the
extension's bundle identifier and the widget's kind string. Changing either
leaves every one already placed as a blank card the app cannot repair; the
player has to remove it and add it again. That happened on 30 September 2026,
when the skills widget's identifier changed from
`uk.co.ollie.ironroad.widgets.skills` to `uk.co.ollie.ironroad.skillswidget`
for TestFlight validation.

These values are frozen. If one must change, change it here deliberately, ship
a player-visible "add it again" note in `app/sources/Shared/releases.json` in the same
PR, and expect every placed copy to go blank.
"""
import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'tools' / 'scripts'))
import prepare_testflight as tf  # noqa: E402
import update_apps as up  # noqa: E402

EXTENSIONS = {
    'IronroadSkillsWidget': 'uk.co.ollie.ironroad.skillswidget',
    'IronroadComplications': 'uk.co.ollie.ironroad.watch.complications',
}
KINDS = {
    'app/sources/SkillsWidgetSupport/SkillsWidgetData.swift': ['static let kind = "uk.co.ollie.ironroad.skills"'],
    'app/sources/WatchComplicationSupport/WatchComplicationData.swift':
        ['var kind: String { "uk.co.ollie.ironroad.complication.\\(rawValue)" }',
         'case fitness, energy, kinetics'],
    'app/sources/WatchComplicationSupport/WatchSkillComplication.swift':
        ['static let kind = "uk.co.ollie.ironroad.complication.skills"'],
}


def target_identifier(target):
    """The PRODUCT_BUNDLE_IDENTIFIER inside one top-level target of app/project.yml."""
    text = (ROOT / 'app/project.yml').read_text()
    block = re.search(rf'^  {target}:\n(.*?)(?=^  \S|\Z)', text, re.M | re.S)
    if block is None:
        return None
    found = re.findall(r'^\s+PRODUCT_BUNDLE_IDENTIFIER:\s*(\S+)\s*$', block.group(1), re.M)
    return found[0] if len(found) == 1 else found


class PlacedWidgetIdentityTests(unittest.TestCase):
    def test_extension_identifiers_are_frozen_in_the_project(self):
        for target, identifier in EXTENSIONS.items():
            with self.subTest(target=target):
                self.assertEqual(target_identifier(target), identifier,
                                 'Changing this blanks every placed widget or complication; see this file.')

    def test_generated_project_carries_the_same_identifiers(self):
        pbxproj = (ROOT / 'app/Ironroad.xcodeproj/project.pbxproj').read_text()
        for identifier in EXTENSIONS.values():
            with self.subTest(identifier=identifier):
                self.assertIn(f'PRODUCT_BUNDLE_IDENTIFIER = {identifier};', pbxproj)

    def test_widget_and_complication_kinds_are_frozen(self):
        for path, lines in KINDS.items():
            source = (ROOT / path).read_text()
            for line in lines:
                with self.subTest(path=path, line=line):
                    self.assertIn(line, source,
                                  'Changing a kind blanks every placed widget or complication; see this file.')

    def test_the_iphone_extension_starts_one_bundle_of_both_widgets(self):
        # Two starts do not build. One widget left out of the bundle does, and vanishes from the phone.
        folders = [ROOT / 'app/sources' / name for name in ('SkillsWidgets', 'SkillsWidgetSupport')]
        source = '\n'.join(path.read_text() for folder in folders for path in sorted(folder.rglob('*.swift')))
        starts = re.findall(r'^@main\s+struct (\w+): (\w+) \{(.*?)^\}', source, re.M | re.S)
        self.assertEqual(len(re.findall(r'^\s*@main\b', source, re.M)), 1)
        self.assertEqual([(name, kind) for name, kind, _ in starts], [('IronroadWidgets', 'WidgetBundle')])
        self.assertEqual(re.findall(r'(\w+)\(\)', starts[0][2]), ['IronroadSkillsWidget', 'TrainLiveActivity'])

    def test_both_install_routes_audit_the_frozen_identifiers(self):
        self.assertEqual(tf.BUNDLES['PlugIns/IronroadSkillsWidget.appex'], EXTENSIONS['IronroadSkillsWidget'])
        self.assertEqual(tf.BUNDLES['Watch/Ironroad.app/PlugIns/IronroadComplications.appex'],
                         EXTENSIONS['IronroadComplications'])
        self.assertEqual(up.BUNDLES['iOS'] + '.skillswidget', EXTENSIONS['IronroadSkillsWidget'])
        self.assertEqual(up.BUNDLES['watchOS'] + '.complications', EXTENSIONS['IronroadComplications'])


if __name__ == '__main__':
    unittest.main()
