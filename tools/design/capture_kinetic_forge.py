#!/usr/bin/env python3
"""Capture the native DEBUG forge fixture; never connects to the server.

Run with no arguments for stills, or --video for the native motion proof.
Staging uses the registered owning run directory. If simulator IO refuses
that destination, the original failure is preserved; no unregistered internal
staging is allocated. Each successful output transfer is hash-verified.
"""
from __future__ import annotations

import argparse
import os
import datetime as dt
import hashlib
import json
from pathlib import Path

# Public execution always enters the shared owner before any producer or device effect.
if __name__ == '__main__' and '_IRONROAD_MANAGED_WORKER' not in globals():
    import runpy as _lifecycle_runpy
    raise SystemExit(_lifecycle_runpy.run_path(
        str(Path(__file__).resolve().parents[2] / 'tools/qa/lifecycle_adapter.py')
    )['entry']('kinetic_forge'))
import shutil
import signal
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
SCRATCH = _IRONROAD_MANAGED_WORKER['root'] / 'work' if '_IRONROAD_MANAGED_WORKER' in globals() else None
OUTPUT = _IRONROAD_MANAGED_WORKER['output'] if '_IRONROAD_MANAGED_WORKER' in globals() else None
DEVICE = _IRONROAD_MANAGED_WORKER['uuid'] if '_IRONROAD_MANAGED_WORKER' in globals() else None
COMPACT = DEVICE
BUNDLE = 'uk.co.ollie.ironroad'


def run(*args: str) -> None:
    print(' '.join(args), flush=True)
    subprocess.run(args, check=True)


def digest(path: Path) -> str:
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def copy_verified(source: Path, destination: Path) -> dict:
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, destination)
    sha = digest(source)
    if digest(destination) != sha:
        raise RuntimeError(f'Copy verification failed: {destination}')
    record = {'path': destination.name, 'bytes': destination.stat().st_size, 'sha256': sha}
    source.unlink()
    return record


def launch(device: str, *args: str) -> None:
    run('xcrun', 'simctl', 'launch', '--terminate-running-process', device, BUNDLE,
        '--ironroad-ui-smoke', '--ironroad-demo-forge', *args)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--video', action='store_true')
    parser.add_argument('--compact', action='store_true')
    args = parser.parse_args()
    info = subprocess.check_output(['diskutil', 'info', '/Volumes/2TB_SSD_Storage'], text=True)
    if '74D12A56-7E2E-3D69-8DC7-16D8FA0AA851' not in info:
        raise SystemExit('Expected SSD is not mounted; no internal output fallback.')
    if shutil.disk_usage(SCRATCH).free < 5 * 1024**3:
        raise SystemExit('Less than 5 GiB remains on the SSD.')
    if shutil.disk_usage('/private/tmp').free < 20 * 1024**3:
        raise SystemExit('Internal free space is below the temporary capture floor.')
    OUTPUT.mkdir(parents=True, exist_ok=True)
    records = []
    with tempfile.TemporaryDirectory(prefix='ironroad-sh-kinetic-forge-', dir=os.environ['TMPDIR']) as folder:
        temporary = Path(folder)
        if args.video:
            launch(DEVICE, '--ironroad-forge-time', '0')
            time.sleep(1)
            raw = temporary / 'forge-sequence.mov'
            command = ['xcrun', 'simctl', 'io', DEVICE, 'recordVideo', '--codec=h264', str(raw)]
            print(' '.join(command), flush=True)
            recording = subprocess.Popen(command, stderr=subprocess.PIPE, text=True)
            try:
                assert recording.stderr is not None
                for line in recording.stderr:
                    print(line.rstrip(), flush=True)
                    if 'Recording started' in line:
                        break
                launch(DEVICE, '--ironroad-forge-motion-proof')
                time.sleep(12)
            finally:
                recording.send_signal(signal.SIGINT)
                recording.communicate(timeout=30)
            archive = SCRATCH / 'forge-sequence-original.mov'
            original = copy_verified(raw, archive)
            encoded = SCRATCH / 'forge-sequence-encoded.mp4'
            run('ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', '-i', str(archive),
                '-vf', 'scale=804:-2', '-c:v', 'libx264', '-crf', '20', '-pix_fmt', 'yuv420p',
                '-movflags', '+faststart', '-an', str(encoded))
            records.append(copy_verified(encoded, OUTPUT / 'forge-sequence.mp4'))
            records.append({**original, 'path': str(archive), 'purpose': 'Original native recording'})
        else:
            device = COMPACT if args.compact else DEVICE
            frames = [('compact-ready', '2.9', []), ('compact-result', '9.5', [])] if args.compact else [
                ('ready', '2.9', []), ('gathering', '3.6', []), ('strike', '4.6', []),
                ('blank', '6.95', []), ('turning', '7.75', []), ('result', '9.5', []), ('carry', '9.5', ['--ironroad-forge-carry-proof'])]
            for name, moment, extra in frames:
                launch(device, '--ironroad-forge-time', moment, *extra)
                time.sleep(5)
                image = temporary / f'{name}.png'
                run('xcrun', 'simctl', 'io', device, 'screenshot', str(image))
                records.append(copy_verified(image, OUTPUT / image.name))
    receipt = {
        'created': dt.datetime.now(dt.timezone.utc).isoformat(),
        'sourceRevision': subprocess.check_output(['git', '-C', str(ROOT), 'rev-parse', 'HEAD'], text=True).strip(),
        'sourceSHA256': digest(ROOT / 'Apps/iOS/PhoneKineticsForgeView.swift'),
        'device': COMPACT if args.compact else DEVICE,
        'kind': 'video' if args.video else 'compact-stills' if args.compact else 'stills',
        'fixture': {'xp': 46208.02, 'forged': 12, 'balanceAfter': 31, 'remainderXP': 1083.02},
        'stagingReason': 'Owning run temporary directory; unsupported external IO fails without fallback.',
        'temporaryPath': folder,
        'temporaryCleanup': 'Verified copies; staged captures removed and directory closed.',
        'outputs': records,
    }
    name = 'video' if args.video else 'compact' if args.compact else 'stills'
    (OUTPUT / f'{name}-receipt.json').write_text(json.dumps(receipt, indent=2) + '\n')
    print(f'Captured {len(records)} files; receipt: {OUTPUT / (name + "-receipt.json")}')


if __name__ == '__main__':
    main()
