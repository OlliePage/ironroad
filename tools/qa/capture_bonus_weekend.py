#!/usr/bin/env python3
"""Capture the isolated bonus weekend fixture after explicit simulator handoff.

Never boots, creates or shuts down a simulator. Install/launch is restricted to
one supplied, already-booted UDID. No live server credentials are used.
"""
from __future__ import annotations

import argparse
import os
import hashlib
import json
from pathlib import Path

# Public execution always enters the shared owner before any producer or device effect.
if __name__ == '__main__' and '_IRONROAD_MANAGED_WORKER' not in globals():
    import runpy as _lifecycle_runpy
    raise SystemExit(_lifecycle_runpy.run_path(
        str(Path(__file__).resolve().parents[2] / 'tools/qa/lifecycle_adapter.py')
    )['entry']('bonus_weekend'))
import plistlib
import shlex
import shutil
import subprocess
import sys
import time
import tempfile

REPO = Path(__file__).resolve().parents[2]
SCRATCH = Path('/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/pr-bonus-events')
BUNDLE = 'uk.co.ollie.ironroad'


def run(args: list[str], *, check: bool = True) -> subprocess.CompletedProcess[str]:
    print(shlex.join(args), flush=True)
    result = subprocess.run(args, check=False, text=True, capture_output=True)
    if check and result.returncode:
        sys.stdout.write(result.stdout)
        sys.stderr.write(result.stderr)
        result.check_returncode()
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--udid', nargs='?', help='The simulator explicitly handed to this lane; prompts if omitted.')
    parser.add_argument('--app', type=Path, default=SCRATCH / 'DerivedData/Build/Products/Debug-iphonesimulator/Ironroad.app')
    parser.add_argument('--output', type=Path, default=REPO / 'design/reviews/2026-10-03-app-audit/after/bonus-weekend')
    parser.add_argument('--dry-run', action='store_true')
    args = parser.parse_args()
    udid = args.udid or input('Handed-off simulator UDID: ').strip()
    if not udid or any(char not in '0123456789abcdefABCDEF-' for char in udid):
        parser.error('Supply the exact handed-off simulator UDID.')
    app = args.app.resolve()
    output = args.output.resolve()
    if not args.dry_run:
        volume = plistlib.loads(subprocess.check_output(['diskutil', 'info', '-plist', '/Volumes/2TB_SSD_Storage']))
        if volume.get('VolumeUUID') != '74D12A56-7E2E-3D69-8DC7-16D8FA0AA851':
            raise SystemExit('Expected external SSD is unavailable; no captures written.')
        if not output.is_relative_to(Path('/Volumes/2TB_SSD_Storage')):
            raise SystemExit('Capture destination must stay on the external SSD.')
        if shutil.disk_usage(output.parent if output.parent.exists() else REPO).free < 2 * 1024**3:
            raise SystemExit('Less than 2 GiB free at capture destination.')
        devices = json.loads(run(['xcrun', 'simctl', 'list', 'devices', '--json']).stdout)
        matches = [d for group in devices['devices'].values() for d in group if d['udid'] == udid]
        if len(matches) != 1 or matches[0]['state'] != 'Booted':
            raise SystemExit('The handed-off device must already be booted. This script does not boot it.')
        if not (app / 'Info.plist').is_file():
            raise SystemExit(f'Build product missing: {app}')
        if output.exists() and any(output.iterdir()):
            raise SystemExit('Capture folder already contains work; choose a fresh output path.')
        output.mkdir(parents=True, exist_ok=True)
        run(['xcrun', 'simctl', 'install', udid, str(app)])
    captures: list[dict[str, str | int]] = []
    # Stage only in the owning run's registered temporary directory. Unsupported
    # simulator IO destinations fail; internal staging needs core registration.
    stage = Path(tempfile.mkdtemp(prefix='ironroad-bonus-capture-', dir=os.environ['TMPDIR'])) if not args.dry_run else None
    staging_receipts: list[dict[str, str | int | bool]] = []
    if stage:
        print(f'Owning-run screenshot staging: {stage}', flush=True)
    scenarios = [('live', []), ('off', ['--bonus-weekend-off']), ('receipt', ['--bonus-weekend-receipt'])]
    for name, flags in scenarios:
        launch = ['xcrun', 'simctl', 'launch', udid, BUNDLE, '--ironroad-bonus-weekend-proof', *flags]
        if args.dry_run:
            print(shlex.join(launch))
            print('Capture:', output / f'{name}.png')
            continue
        run(['xcrun', 'simctl', 'terminate', udid, BUNDLE], check=False)
        run(launch)
        time.sleep(2)
        names = [name, 'live-mid-shine'] if name == 'live' else [name]
        for index, filename in enumerate(names):
            if index:
                time.sleep(3)
            path = output / f'{filename}.png'
            assert stage is not None
            staged = stage / path.name
            run(['xcrun', 'simctl', 'io', udid, 'screenshot', str(staged)])
            raw = staged.read_bytes()
            digest = hashlib.sha256(raw).hexdigest()
            shutil.copy2(staged, path)
            if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
                raise SystemExit(f'Transfer verification failed; preserve internal source {staged}')
            staged.unlink()
            staging_receipts.append({'path': str(staged), 'bytes': len(raw), 'sha256': digest, 'removedAfterVerifiedTransfer': True})
            captures.append({'path': path.name, 'bytes': len(raw), 'sha256': digest})
    if args.dry_run:
        return
    manifest = {'sourceCommit': run(['git', '-C', str(REPO), 'rev-parse', 'HEAD']).stdout.strip(),
        'simulatorUDID': udid, 'bundleID': BUNDLE, 'fixture': 'isolated DEBUG; actual Home and receipt components',
        'activation': 'production OFF; no server calls', 'captures': captures,
        'internalStaging': {'reason': 'CoreSimulator external-volume write denied', 'directory': str(stage), 'files': staging_receipts}}
    (output / 'capture-manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
    if stage:
        stage.rmdir()
    print(f'Captured {len(captures)} images in {output}; internal staging removed; visual review remains required.')


if __name__ == '__main__':
    main()
