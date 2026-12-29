#!/usr/bin/env python3
"""Take again the 29 pictures of the app audit of 3 October 2026, from one Debug build.

`list`  how each picture is reached
`take`  every picture that a launch alone reaches, or only those named
`open`  one that needs a touch: the app is launched and waits
`shoot` that picture, once the touch is made
`gather` the pictures that the screen journeys kept, from their result bundle

The simulator must be booted and have the app. Nothing here boots, shuts down or deletes one.
Every launch uses made-up data: no server is reached and no key is read.
"""
import argparse
from dataclasses import dataclass, field
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time

REPOSITORY = Path(__file__).resolve().parents[2]
OUTPUT = REPOSITORY / 'design/reviews/2026-10-03-app-audit/after/final'
APP = 'uk.co.ollie.ironroad'

SMOKE = '--ironroad-ui-smoke'
# A player with a connection, levels, coins and three workouts.
PLAYER = (SMOKE, '--ironroad-train-state', 'LogRow')
# A bag with a little of everything in it, and some of it worn.
KIT = (SMOKE, '--ironroad-inventory-review', '--ironroad-mixing-review', '--ironroad-kit-review')
CLUES = (SMOKE, '--ironroad-inventory-review', '--ironroad-review-art-slots', '--ironroad-review-casket-opens',
         '--ironroad-demo-inventory')
DIARIES = (SMOKE, '--ironroad-diaries-review-shell')
VISIT = (SMOKE, '--ironroad-diary-celebration-review')
VISIT_KIND = 'IRONROAD_DIARY_CELEBRATION_REVIEW_KIND'
VISIT_STEPS = 'IRONROAD_DIARY_CELEBRATION_REVIEW_STEPS'


@dataclass(frozen=True)
class Picture:
    name: str
    proves: str
    arguments: tuple = ()
    environment: dict = field(default_factory=dict)
    wait: float = 5
    touch: str = ''
    journey: str = ''


PICTURES = [
    Picture('00-first-launch-gate', 'F01 F02', ('--ironroad-first-run',)),
    Picture('01-home-fresh-install', 'F01 F02 F04 F05', (SMOKE, '--ironroad-home-first')),
    Picture('02-settings-top', '', (SMOKE, '--ironroad-open=settings')),
    Picture('03-settings-lower', '', journey='testTheMapAFightAndSettings'),
    Picture('04-settings-connection', 'F08 F09', (SMOKE, '--ironroad-open=settings/connection')),
    Picture('05-settings-connection-keyboard', 'F10', journey='testFirstSignInAndSetUp'),
    Picture('06-settings-access-details', 'F09',
            (SMOKE, '--ironroad-open=settings/connection/developer', '--ironroad-train-foot')),
    Picture('07-settings-strong-password-sheet', 'F11',
            (SMOKE, '--ironroad-open=settings/connection/developer', '--ironroad-train-foot'),
            touch='Tap the empty "Access key" field. The keyboard comes and no password offer does.'),
    Picture('08-notifications-after-connect', 'F12', (SMOKE, '--ironroad-open=banner/waiting')),
    Picture('08-notifications-panel', 'F13 F14', (SMOKE, '--ironroad-open=bell'), wait=8),
    Picture('09-diary-visit-1of3', 'F37 F38', VISIT, {VISIT_KIND: 'session'}),
    Picture('10-diary-visit-2of3', 'F37 F38', VISIT, {VISIT_KIND: 'session', VISIT_STEPS: 'next@2'}),
    Picture('11-diary-visit-3of3', 'F37 F38', VISIT, {VISIT_KIND: 'session', VISIT_STEPS: 'next@2,next@3'}, wait=6),
    Picture('12-after-diary', '', journey='testTheDiariesAndAVisitor'),
    Picture('13-home', 'F03 F06 F07 F16', PLAYER + ('--ironroad-open=home',)),
    Picture('14-home-scrolled', 'F15 F17', PLAYER + ('--ironroad-open=home',),
            touch='Drag Home up slowly until the latest workout stands whole.'),
    Picture('15-skills', 'F18 F19',
            (SMOKE, '--ironroad-inventory-review', '--ironroad-lamp-ritual-review', '--ironroad-open=skills')),
    Picture('16-skill-chest', 'F20 F21 F22', PLAYER + ('--ironroad-open=skills/chest',)),
    Picture('17-skill-xp-ledger', 'F23 F24 F25', PLAYER + ('--ironroad-open=skills/chest/history',)),
    Picture('18-challenges', '', DIARIES),
    Picture('19-challenges-scrolled', 'F47', DIARIES,
            {'IRONROAD_DIARY_REVIEW_PUSH_ID': 'barbell',
             'IRONROAD_DIARY_REVIEW_SCROLL_ID': 'barbell.medium.standard-bench-100pc'}),
    Picture('19-challenges-task', 'F48',
            DIARIES + ('--ironroad-open=challenges/barbell/task/barbell.medium.standard-bench-100pc',)),
    Picture('20-inventory', 'F26 F27 F28', KIT + ('--ironroad-demo-inventory',), {'IRONROAD_REVIEW_BALANCE': '12400'}),
    Picture('21-inventory-barbell-menu', 'F29', KIT + ('--ironroad-demo-inventory',),
            touch='Tap the Barbell in the bag. Its menu opens.'),
    Picture('22-inventory-casket-menu', 'F30 F33', CLUES,
            touch='Tap the casket in the bag. It comes up sealed inside the panel, and opens on the next tap.'),
    Picture('22-inventory-casket-open', 'F31', (SMOKE, '--ironroad-sealed-reward-review')),
    Picture('23-equipment', 'F34 F35', KIT + ('--ironroad-demo-equipment',)),
    Picture('23-equipment-barbell', 'F36', KIT + ('--ironroad-review-equipped', '--ironroad-demo-equipment')),
    Picture('24-wiki', '', (SMOKE, '--ironroad-open=wiki')),
    Picture('25-log', 'F39 F40 F41 F42', PLAYER),
    Picture('25-log-workout', 'F39 F40 F41 F42', (SMOKE, '--ironroad-train-state', 'LogDetail')),
    Picture('26-log-lifts', '', (SMOKE, '--ironroad-diaries-review-lifts')),
    Picture('27-log-collections', 'F43 F44 F45', (SMOKE, '--ironroad-demo-item-log')),
    Picture('28-item-collection', 'F46', (SMOKE, '--ironroad-demo-item-log'),
            touch='Tap the Barbell among the items. Its own page opens.'),
]


def named(name):
    found = [picture for picture in PICTURES if picture.name == name or picture.name.split('-')[0] == name]
    if len(found) != 1:
        raise SystemExit(f'{name} is not one picture. See: capture_audit.py list')
    return found[0]


def way(picture):
    if picture.journey:
        return f'journey IronroadJourneyTests/{picture.journey}'
    words = [f'{key}={value}' for key, value in picture.environment.items()] + list(picture.arguments)
    return ' '.join(words) + (f'\n    then: {picture.touch}' if picture.touch else '')


def launch(simulator, picture):
    if picture.journey:
        raise SystemExit(f'{picture.name} is kept by the journey {picture.journey}. Use: gather')
    environment = dict(os.environ, **{f'SIMCTL_CHILD_{key}': value for key, value in picture.environment.items()})
    subprocess.run(['xcrun', 'simctl', 'launch', '--terminate-running-process', simulator, APP, *picture.arguments],
                   check=True, env=environment, stdout=subprocess.DEVNULL)
    time.sleep(picture.wait)


def keep(source, name, output):
    """The size of the pictures in before/."""
    output.mkdir(parents=True, exist_ok=True)
    target = output / f'{name}.jpg'
    subprocess.run(['sips', '-s', 'format', 'jpeg', '-s', 'formatOptions', '85', '-Z', '1748', str(source),
                    '--out', str(target)], check=True, stdout=subprocess.DEVNULL)
    print(target)


def shoot(simulator, picture, output):
    # The simulator cannot write to an external drive, so the picture is made here first.
    with tempfile.TemporaryDirectory(prefix='ironroad-audit-') as folder:
        shot = Path(folder) / 'shot.png'
        subprocess.run(['xcrun', 'simctl', 'io', simulator, 'screenshot', '--type=png', str(shot)],
                       check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        keep(shot, picture.name, output)


def attached(manifest, names):
    """The file of each named picture, by what `xcresulttool export attachments` says it exported."""
    found = {}
    for test in manifest:
        for attachment in test.get('attachments', []):
            title = attachment.get('suggestedHumanReadableName', '')
            for name in names:
                if title == name or title.startswith((name + '_', name + '.')):
                    found[name] = attachment['exportedFileName']
    return found


def gather(bundle, output):
    names = [picture.name for picture in PICTURES if picture.journey]
    with tempfile.TemporaryDirectory(prefix='ironroad-audit-') as folder:
        subprocess.run(['xcrun', 'xcresulttool', 'export', 'attachments', '--path', str(bundle),
                        '--output-path', folder], check=True, stdout=subprocess.DEVNULL)
        found = attached(json.loads((Path(folder) / 'manifest.json').read_text()), names)
        for name, file in found.items():
            keep(Path(folder) / file, name, output)
    missing = [name for name in names if name not in found]
    if missing:
        raise SystemExit('Not in this result bundle: ' + ', '.join(missing))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('what', choices=['list', 'take', 'open', 'shoot', 'gather'])
    parser.add_argument('names', nargs='*', help='pictures, such as 15-skills or 15; for gather, the result bundle')
    parser.add_argument('--simulator', help='the identifier of a booted iPhone simulator that has the app')
    parser.add_argument('--output', type=Path, default=OUTPUT)
    options = parser.parse_args()
    if options.what == 'list':
        for picture in PICTURES:
            print(f'{picture.name}  {picture.proves}\n    {way(picture)}')
        return
    if options.what == 'gather':
        if len(options.names) != 1:
            parser.error('gather needs one result bundle')
        return gather(Path(options.names[0]), options.output)
    if not options.simulator:
        parser.error('--simulator is needed')
    if options.what == 'take':
        chosen = [named(name) for name in options.names] or [p for p in PICTURES if not p.touch and not p.journey]
        for picture in chosen:
            launch(options.simulator, picture)
            shoot(options.simulator, picture, options.output)
        return
    if len(options.names) != 1:
        parser.error(f'{options.what} needs one picture')
    picture = named(options.names[0])
    if options.what == 'open':
        launch(options.simulator, picture)
        print(picture.touch or 'Nothing to touch.')
    else:
        shoot(options.simulator, picture, options.output)


if __name__ == '__main__':
    main()
