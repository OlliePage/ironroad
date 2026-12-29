"""What a second try of the app check may leave out, because the first try showed it.

A release that stopped over one fault used to test everything again. With
IRONROAD_APP_CHECK_FOLLOWS naming the folder of the run that stopped, app_check.py leaves
out the suites that ran whole and passed there, unless

- a file of that suite's tests has changed since, or it names something in a changed file;
- it reads the source itself, as the scans do, and anything has changed;
- it cannot be told exactly what its tests are, or that every one of them ran.

The release's journeys run again if anything that goes into the app has changed. Both apps
are always built whole, and one suite always runs, so that the app is started on each device.

Some changes reach further than any list of suites, and `STOPS` names them: then everything
runs. So it does when the first run is missing, was the second follow-up in a row, or when a
release has gone out since. It says which, and all of it goes on the receipt: a follow-up is
not a whole check.
"""

import json
from pathlib import Path
import re
import subprocess

from slow_mac import time_limit

SETTING = 'IRONROAD_APP_CHECK_FOLLOWS'
RECORD = 'follow-up.json'
JOURNEYS = 'IronroadUITests'
# What each device leaves behind, which tests are in it, and where project.yml says they are written.
DEVICES = {
    'iPhone': ('Ironroad.xcresult', 'IronroadTests', ('app/tests/iOS', 'app/tests/Shared')),
    'Watch': ('IronroadWatch.xcresult', 'IronroadWatchTests', ('app/tests/watchOS', 'app/tests/Shared')),
}
# After these no list of suites can be trusted, or the fault would cost a player too much. Scoring is spread
# over the whole of IronroadCore, so there everything counts but what is named.
STOPS = (
    ('says how the apps are put together', r'(game/Package\.(swift|resolved)|app/project\.yml)$'),
    ('is part of the release tool', r'tools/(Makefile$|scripts/)'),
    ('is about saving or a migration', r'game/sources/IronroadPersistence/'
                                       r'|(app|game)/sources/.*(Migrat|Persist|Store|Outbox|Ledger|Save|Saving|Keychain)[^/]*\.swift$'),
    ('is about scoring', r'(app|game)/sources/.*Scor(e|ing)[^/]*\.swift$'
                         r'|game/sources/IronroadCore/(?!World/|Avatar/|Fight|Species|.*(Copy|Presentation)[^/]*\.swift$)'),
)
# Changes that no app is made from. Anything else may be in one.
NOT_IN_AN_APP = re.compile(r'(docs|game/tests|app/tests/(iOS|watchOS|Shared)|tools|\.claude|\.github|game/sources/IronroadServer)/|[^/]*\.md$')
# Every claim of a card moves this, and no test reads it.
ROADMAP = 'docs/roadmap/'
LONGEST_CHAIN = 2

LEADING = r'(?m)^(?:@\w+(?:\([^)\n]*\))?\s+|(?:public|private|fileprivate|internal|final|nonisolated)\s+)*'
DECLARED = re.compile(LEADING + r'(?:struct|class|actor|enum)\s+(\w+)')
EXTENDED = re.compile(LEADING + r'extension\s+(\w+)')
NAMED = re.compile(LEADING + r'(?:struct|class|actor|enum|protocol|extension|typealias|func|let|var)\s+(\w+)')
COMMENT = re.compile(r'(?m)^\s*//.*$')
TEST = re.compile(r'@Test\b')
OLDER_TEST = re.compile(r'(?m)^\s*(?:@\w+\s+)*func\s+test\w*\(')


class Whole(Exception):
    """Why everything runs after all."""


def git(root, *arguments):
    return subprocess.run(['git', *arguments], cwd=root, check=True, text=True, capture_output=True,
                          stdin=subprocess.DEVNULL, timeout=time_limit(120)).stdout


def read_json(path):
    try:
        found = json.loads(path.read_text())
    except (OSError, ValueError):
        return {}
    return found if isinstance(found, dict) else {}


def read_results(bundle):
    """Every test of one device's results. Xcode reads them for Swift Testing and XCTest alike."""
    return json.loads(subprocess.run(
        ['xcrun', 'xcresulttool', 'get', 'test-results', 'tests', '--compact', '--path', str(bundle)],
        check=True, text=True, capture_output=True, stdin=subprocess.DEVNULL, timeout=time_limit(600)).stdout)


def tests_in(results, target):
    """{test: whether it passed, and everything it is part of}, for one target. One that was
    skipped, or never came to an end, did not pass."""
    found = {}

    def walk(node, inside, clean):
        kind = node.get('nodeType', '')
        if kind.endswith('test bundle'):
            inside, clean = node.get('name') == target, True
        elif inside:
            clean = clean and node.get('result') == 'Passed'
            if kind == 'Test Case':
                name = node.get('nodeIdentifier') or ''
                found[name] = clean and found.get(name, True)
                return
        for child in node.get('children', ()):
            walk(child, inside, clean)

    for node in results.get('testNodes', ()):
        walk(node, False, True)
    return found


def suites_shown(tests, files):
    """{suite: the file it is written in}, for the files whose every test ran and passed. The file
    says how many tests there are, so one that a crash kept from starting is missed."""
    ran = {}
    for test, passed in tests.items():
        ran.setdefault(test.split('/')[0] if '/' in test else '', []).append(passed)
    homes, elsewhere = {}, {}
    for path, text in files.items():
        for name in DECLARED.findall(text):
            homes.setdefault(name, []).append(path)
        for name in EXTENDED.findall(text):
            elsewhere.setdefault(name, set()).add(path)
    shown = {}
    for path, text in files.items():
        suites = [name for name in DECLARED.findall(text) if name in ran]
        if any(homes[name] != [path] or elsewhere.get(name, set()) - {path} for name in suites):
            continue
        code = COMMENT.sub('', text)
        written = len(TEST.findall(code)) + len(OLDER_TEST.findall(code))
        results = [passed for name in suites for passed in ran[name]]
        if suites and all(results) and len(results) == written:
            shown.update(dict.fromkeys(suites, path))
    return shown


def touched(path, text, changed, contents):
    """Whether anything that changed can be seen to concern this file of tests."""
    if path in changed or (changed and '#filePath' in text):
        return True
    words = set(re.findall(r'\w+', text))
    for other in changed:
        if words.intersection(NAMED.findall(contents.get(other, ''))):
            return True
        if not other.endswith('.swift') and Path(other).stem in text:
            return True
    return False


def find_run(run):
    """The commit that run tested, and how many follow-ups in a row it was."""
    if not run.is_absolute() or not run.is_dir():
        raise Whole(f'there is no run at {run}')
    commit = read_json(run / 'receipt.json').get('revision') or ''
    if not re.fullmatch(r'[a-f0-9]{40}', commit):
        raise Whole('that run did not write down which commit it tested')
    # A setting left behind in a terminal must not reach into the next release.
    if any(state.parent.name >= run.name and read_json(state).get('phase') == 'available'
           for state in run.parent.glob('*/upload-state.json')):
        raise Whole('a release has gone out since that run')
    chain = read_json(run / 'app-check' / RECORD).get('inARow', 0)
    if chain >= LONGEST_CHAIN:
        raise Whole('that run was itself the second follow-up in a row')
    return commit, chain


def changes(root, commit):
    try:
        listed = git(root, 'diff', '--name-only', '--no-renames', '-z', commit, 'HEAD').split('\0')
    except subprocess.CalledProcessError as error:
        raise Whole(f'the commit it tested, {commit}, is not known here') from error
    changed = [path for path in listed if path and not path.startswith(ROADMAP)]
    for path in changed:
        for what, pattern in STOPS:
            if re.match(pattern, path):
                raise Whole(f'{path} has changed since, and it {what}')
    return changed


def left_out(run, root, changed, journeys, read=read_results):
    """{device: the tests it need not run}, each as xcodebuild names it."""
    contents = {path: (root / path).read_text() for path in changed
                if path.endswith('.swift') and (root / path).is_file()}
    result = {}
    for device, (bundle, target, folders) in DEVICES.items():
        try:
            results = read(run / 'app-check' / bundle)
        except (OSError, ValueError, subprocess.SubprocessError):
            print(f'App check: that run left no results for the {device} that can be read, so all its tests run.', flush=True)
            continue
        files = {str(path.relative_to(root)): path.read_text()
                 for folder in folders for path in sorted((root / folder).rglob('*.swift'))}
        shown = suites_shown(tests_in(results, target), files)
        names = sorted(suite for suite, path in shown.items() if not touched(path, files[path], changed, contents))
        result[device] = [f'{target}/{name}' for name in names[1:]]
        if device == 'iPhone' and all(NOT_IN_AN_APP.match(path) and not path.startswith('app/tests/iOSUITests/') for path in changed):
            passed = {f"{JOURNEYS}/{name.removesuffix('()')}" for name, good in tests_in(results, JOURNEYS).items() if good}
            result[device] += [name for name in journeys if name in passed]
    if not any(result.values()):
        raise Whole('nothing in that run can be left out')
    return result


def plan(named, root, journeys, read=read_results):
    """What goes on the receipt: which run this follows and what it leaves out, or why it leaves out
    nothing. None when nobody asked, and then the check is the whole one."""
    if not named:
        return None
    run = Path(named)
    try:
        commit, chain = find_run(run)
        leaves = left_out(run, root, changes(root, commit), journeys, read)
    except Whole as why:
        print(f'App check: {SETTING} is set, but everything runs, because {why}.', flush=True)
        return {'run': str(run), 'everythingRan': str(why)}
    except Exception as error:  # Whatever it is, it must never be a reason to test less.
        print(f'App check: {SETTING} is set, but everything runs, because that run could not be read: {error}', flush=True)
        return {'run': str(run), 'everythingRan': f'that run could not be read: {type(error).__name__}'}
    print(f'App check: NOT A WHOLE ONE. It follows {run.name}, which tested {commit}.', flush=True)
    for device, names in leaves.items():
        print(f'App check, {device}: {len(names)} left out, which passed there: {", ".join(names) or "none"}.', flush=True)
    return {'run': str(run), 'commit': commit, 'inARow': chain + 1, 'leftOut': leaves}


def without(command, names):
    """The same xcodebuild command, without these tests."""
    asked = {f'-only-testing:{name}' for name in names}
    kept = [part for part in command if part not in asked]
    skipped = [f'-skip-testing:{name}' for name in names if f'-only-testing:{name}' not in command]
    return [*kept[:-1], *skipped, kept[-1]]


def keep_record(output, record):
    """Beside the results, for the receipt and for a run that follows this one. One left by an earlier
    try of the same run goes."""
    path = output / RECORD
    if record is None:
        path.unlink(missing_ok=True)
    else:
        path.write_text(json.dumps(record, indent=2, sort_keys=True) + '\n')


def summary(record):
    """One line for whoever reads that the build is ready."""
    if 'leftOut' not in record:
        return f"App check: a whole one, although it was told to follow {Path(record['run']).name}: {record['everythingRan']}."
    count = sum(map(len, record['leftOut'].values()))
    return (f"App check: NOT A WHOLE ONE. {count} suites and journeys were left out, which passed in "
            f"{Path(record['run']).name} at {record['commit']}.")
