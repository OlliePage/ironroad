"""The one version number: TestFlight, Settings, What's new and every session say the same.

The release number is the server's Fly release number, set as the label of the day's entry in
`app/sources/Shared/releases.json` ("Version 60"). The first app sent with it is version 60. An app sent
again with the same server is 60.1, then 60.2. Nobody types an app version: this works it out.
"""
import json
import re
from pathlib import Path

RELEASES = Path('app/sources/Shared/releases.json')


class VersionError(ValueError):
    pass


def release_number(source):
    """The number in the newest entry that has one. A day with no server release has none."""
    path = Path(source) / RELEASES
    try:
        entries = json.loads(path.read_text())['releases']
        labels = [entry.get('label') or '' for entry in entries]
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
        raise VersionError(f"Could not read What's new: {RELEASES}") from error
    for label in labels:
        if label and label != 'Welcome':
            found = re.fullmatch(r'Version ([1-9][0-9]*)', label)
            if not found:
                raise VersionError(f'{RELEASES}: the newest label is "{label}". Write it as "Version 60".')
            return int(found.group(1))
    raise VersionError(f'{RELEASES} has no entry labelled "Version N".')


def next_version(number, used):
    """`number`, or the next app-only release of it when Apple already has that one."""
    taken = [tuple(int(part) for part in version.split('.')) for version in used
             if re.fullmatch(r'[0-9]+(\.[0-9]+){0,2}', version)]
    newest = max((version[0] for version in taken), default=0)
    if newest > number:
        raise VersionError(f"What's new says version {number}, but TestFlight already has {newest}. "
                           f'Set the newest label in {RELEASES} to the release number that is live.')
    same = [version[1] if len(version) > 1 else 0 for version in taken if version[0] == number]
    return f'{number}.{max(same) + 1}' if same else str(number)
