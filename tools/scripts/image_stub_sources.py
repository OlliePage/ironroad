#!/usr/bin/env python3
"""Stand-in source files for the package build in the Dockerfile.

    swift package --package-path game dump-package | python3 tools/scripts/image_stub_sources.py write
    python3 tools/scripts/image_stub_sources.py remove

SwiftPM refuses to load the manifest while any declared target has no folder with
a source file in it. The image builds the third-party packages before our own code
is copied in, so that a release reuses them. `write` gives every target one empty
file for that build. `remove` takes those files away again, with everything that
was compiled from them, so nothing of a stand-in can reach the server.
"""
import json
from pathlib import Path
import shutil
import sys

WRITTEN = '.build/stub-targets.json'


def folder(target):
    return Path(target.get('path') or ('Tests' if target['type'] == 'test' else 'Sources') + '/' + target['name'])


# The package, from the top of the repository.
PACKAGE = Path('game')


def write(package, root=PACKAGE):
    targets = package['targets']
    for target in targets:
        place = root / folder(target)
        if place.exists():
            raise SystemExit(f'{place} exists already: stand-ins are only for a folder without our sources.')
        for resource in target.get('resources') or []:
            file = place / resource['path']
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_text('')
        place.mkdir(parents=True, exist_ok=True)
        # An executable needs an entry point, and an empty main.swift is one.
        (place / ('main.swift' if target['type'] == 'executable' else 'Stub.swift')).write_text('')
    (root / WRITTEN).parent.mkdir(exist_ok=True)
    (root / WRITTEN).write_text(json.dumps([dict(name=t['name'], folder=str(folder(t))) for t in targets]))


def remove(root=PACKAGE):
    """The stand-ins, and in every build folder what has one of their names."""
    targets = json.loads((root / WRITTEN).read_text())
    for target in targets:
        shutil.rmtree(root / target['folder'])
    # A product keeps its hyphens, and its module has underscores for them.
    names = {name for target in targets for name in (target['name'], target['name'].replace('-', '_'))}
    for release in {path.resolve() for path in (root / '.build').glob('**/release') if path.is_dir()}:
        for place in (release, release / 'Modules'):
            for path in place.iterdir() if place.is_dir() else ():
                # IronroadCore.build, IronroadCore.swiftmodule, ironroad_server.build, ironroad-server.product, …
                if path.name.split('.')[0] in names:
                    shutil.rmtree(path) if path.is_dir() and not path.is_symlink() else path.unlink()
    (root / WRITTEN).unlink()


if __name__ == '__main__':
    if sys.argv[1:] == ['write']:
        write(json.load(sys.stdin))
    elif sys.argv[1:] == ['remove']:
        remove()
    else:
        raise SystemExit(__doc__)
