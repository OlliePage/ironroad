"""Reads what a phone wrote after fifteen minutes of the closed world, and says of each limit whether it held.

    python3 tools/qa/world_run.py world-run-iPhone18,1-20261229-0915.json [another.json ...]

The limits and the reason for each are in app/sources/iOS/Resources/WorldRun/world-run-limits.json, and nowhere else:
the app's own page (WorldRunLimits.swift) reads the same file, and both are held to the runs in game/tests/Fixtures/world-run.
A run from a Simulator never counts. The answer is 0 only when every machine that is needed has a run that holds.
"""
import argparse
import json
from pathlib import Path
import sys

REPOSITORY = Path(__file__).resolve().parents[2]
LIMITS = REPOSITORY / 'app/sources/iOS/Resources/WorldRun/world-run-limits.json'
VERSION = 1


def words(value, unit=''):
    number = str(int(value)) if value == int(value) else str(value)
    return number + unit if unit == '%' else f'{number} {unit}'.strip()


def allowed(limit):
    return f"at most {words(limit['most'], limit['unit'])}" if 'most' in limit else f"at least {words(limit['least'], limit['unit'])}"


def refusals(run, limits):
    """Why a run counts for nothing, whatever its numbers are."""
    why, device = [], run['device']
    if run['version'] != VERSION:
        why.append(f"It was written by another version of the run ({run['version']}).")
    if device['isSimulator']:
        why.append(f"It was made in the Simulator ({device['model']}), on a Mac's processor and a Mac's graphics. "
                   'Only a real iPhone or iPad counts.')
    if device['isDebugBuild']:
        why.append('It was made by a build for finding faults, not by one that players get.')
    if not run['isFinished']:
        why.append('It never finished: the app was closed, or the system ended it.')
    if run['minutes'] < limits['minutes']:
        why.append(f"It played {words(run['minutes'])} minutes, not {words(limits['minutes'])}.")
    if run['wasLeft']:
        why.append('Somebody left the app during the fifteen minutes, so it had a rest.')
    return why


def rows(run, limits):
    """Each limit, what was measured, and the verdict. Nothing passes for want of having been looked at."""
    for limit in limits['limits']:
        value = run['measured'].get(limit['id'])
        if value is None:
            verdict = 'not measured'
        else:
            verdict = 'passes' if limit.get('least', value) <= value <= limit.get('most', value) else 'fails'
        yield limit, value, verdict


def answer(run, limits):
    if refusals(run, limits):
        return 'DOES NOT COUNT'
    verdicts = [verdict for _, _, verdict in rows(run, limits)]
    failed, missing = verdicts.count('fails'), verdicts.count('not measured')
    if failed + missing == 0:
        return 'IT HOLDS'
    parts = ([f'{failed} FAILED'] if failed else []) + ([f'{missing} NOT MEASURED'] if missing else [])
    return 'IT DOES NOT HOLD: ' + ', '.join(parts)


def missing(runs, limits):
    """The machines that have no run that holds yet."""
    held = [run['device']['model'] for run in runs if answer(run, limits) == 'IT HOLDS']
    return [needed['name'] for needed in limits['needed'] if not any(model.startswith(tuple(needed['models'])) for model in held)]


def told(run, limits):
    device, scene = run['device'], run['scene']
    yield f"{device['kind']} {device['model']}, {device['system']}, Ironroad {device['appVersion']} ({device['revision']}): {answer(run, limits)}"
    yield from (f'  {why}' for why in refusals(run, limits))
    for limit, value, verdict in rows(run, limits):
        yield f"  {verdict:<13} {limit['name']}: {'-' if value is None else words(value, limit['unit'])}, {allowed(limit)}"
        if verdict == 'fails':
            yield f"                {limit['why']}"
    if scene['modelsReady'] < scene['modelsAsked']:
        yield (f"  {scene['modelsReady']} of the {scene['modelsAsked']} models on this road were finished, the rest were plain blocks as heavy: "
               'run it again when the art is in.')


def main(arguments=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('runs', nargs='+', type=Path, metavar='run.json')
    limits = json.loads(LIMITS.read_text())
    runs = [json.loads(path.read_text()) for path in parser.parse_args(arguments).runs]
    for run in runs:
        print('\n'.join(told(run, limits)), end='\n\n')
    wanted = missing(runs, limits)
    print(f"Still to hold: {', '.join(wanted)}." if wanted else 'Every machine that is needed holds it.')
    return 1 if wanted else 0


if __name__ == '__main__':
    sys.exit(main())
