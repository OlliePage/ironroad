"""The day's full run of the tests, remembered so that nobody forgets it.

A release waits only for the tests that protect a player's history or would stop a broken app. The
others stand in `make -C tools app-check-full` alone, and nothing starts that by itself: a run that nobody
sees would escape Ollie's limit of 30 minutes. So that run leaves word of itself, in the folder that
every checkout on this Mac shares. A release says at its start when the last one ended, and at its
end what it left out. Neither ever stops a release.
"""
from datetime import datetime
import json
import subprocess

from update_apps import atomic_json, now, state_directory

RECORD = 'full-check.json'
COMMAND = 'make -C tools app-check-full'
CANNOT_TELL = (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError)


def git(root, *arguments):
    return subprocess.run(['git', '-C', str(root), *arguments], check=True, text=True, capture_output=True,
                          stdin=subprocess.DEVNULL).stdout


def where(root):
    """What a full run is about to test. Asked first, because the checkout may move on in the hour it takes."""
    return dict(commit=git(root, 'rev-parse', 'HEAD').strip(), changed=bool(git(root, 'status', '--porcelain').strip()))


def remember(root, tested, failed):
    """Called when a full run has come to its end, whatever it found."""
    atomic_json(state_directory(root) / RECORD, dict(tested, endedAt=now(), failed=failed))


def reminder(root, shipped):
    """What a release says at its start. `shipped`: the commits of this Mac's releases, oldest first."""
    ask = f'When this build is with Apple, start one: {COMMAND}'
    try:
        record = state_directory(root) / RECORD
        if not record.exists():
            return f'WARNING: no full run of the tests is known on this Mac. {ask}'
        last = json.loads(record.read_text())
        # A release counts until one whose commit the full run had. The clock would miss one that went
        # out while an older commit was being tested.
        had = set(git(root, 'rev-list', last['commit']).split())
        since = next((count for count, commit in enumerate(reversed(shipped)) if commit in had), len(shipped))
        ended = datetime.fromisoformat(last['endedAt']).astimezone().strftime('%-d %B %Y at %H:%M')
        changes = ' and changes that were not committed' if last['changed'] else ''
        found = f"FAILED: {', '.join(last['failed'])}" if last['failed'] else 'passed'
        said = (f"The last full run of the tests on this Mac ended on {ended}, on commit {last['commit'][:9]}{changes}, "
                f'and {found}. Releases since then: {since}.')
        return f'WARNING: {said} {ask}' if since or last['failed'] else said
    except CANNOT_TELL as error:
        return f'WARNING: nobody can tell when the last full run of the tests was ({error}). {ask}'


def left_out(root, revision):
    """What a release says at its end, going by the code that it released."""
    def count(words, folder):
        return len(git(root, 'grep', '-hoE', words, revision, '--', folder).splitlines())
    try:
        what = (f"{count(REASONED, 'app/tests')} tests of the apps, {count(REASONED, 'game/tests')} scans of the code "
                'and most of the screen tests')
    except CANNOT_TELL:
        what = 'the tests that only the full run has'
    return f'This release did not wait for {what}. Start them now, in the background: {COMMAND}'


# The first line of each test that a release leaves out, with its reason.
REASONED = r'(ReleaseCheck\.leavesOut|\.notBeforeARelease)\("'
