#!/usr/bin/env python3
"""Rebuild and reopen the level-one reference study on the approved SSD."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
VOLUME = Path('/Volumes/2TB_SSD_Storage')
OFFLOAD = VOLUME / 'MacOffload'
PROFILE = OFFLOAD / 'Development/Cache/blender-ironroad-mpfb'
BLENDER = Path('/Applications/Blender.app/Contents/MacOS/Blender')
BASE = ROOT / 'design/authoring/2026-10-04-traveller-reference-study/reference-base.npz'
REFERENCES = OFFLOAD / 'Libraries/GeneratedArt/2026-10-04/traveller-reference-pack-01a10792'
OUTPUT = OFFLOAD / 'Development/Scratch/ironroad/ch-traveller-model-polish/reference-rebuilt'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, default=OUTPUT)
    parser.add_argument('--references', type=Path, default=REFERENCES)
    parser.add_argument('--size', type=int, default=1400)
    args = parser.parse_args()
    info = plistlib.loads(subprocess.check_output(['diskutil', 'info', '-plist', str(VOLUME)]))
    if info.get('VolumeUUID') != '74D12A56-7E2E-3D69-8DC7-16D8FA0AA851' or not info.get('Writable'):
        raise SystemExit('Approved SSD is missing, different or not writable. No fallback.')
    out = args.out.resolve()
    if not out.is_relative_to(VOLUME) or not PROFILE.resolve().is_relative_to(VOLUME):
        raise SystemExit('Output and Blender profile must resolve to the approved SSD.')
    before = {str(p): shutil.disk_usage(p).free for p in (VOLUME, Path('/'))}
    if before[str(VOLUME)] < 5 * 1024**3:
        raise SystemExit('Reserve at least 5 GiB external space; estimated task growth below 1 GiB.')
    for p in (BLENDER, BASE, PROFILE, *(args.references / f'R{i:02d}.png' for i in (1, 2, 3, 4))):
        if not p.exists():
            raise SystemExit(f'Required existing input missing: {p}')
    from reference_body_skin import TEXTURE_PATH, TEXTURE_SHA256
    if not TEXTURE_PATH.is_file() or hashlib.sha256(TEXTURE_PATH.read_bytes()).hexdigest() != TEXTURE_SHA256:
        raise SystemExit(f'Required pinned CC0 skin texture is missing or changed: {TEXTURE_PATH}')
    out.mkdir(parents=True, exist_ok=True)
    tmp = out / 'tmp'; tmp.mkdir(exist_ok=True)
    env = dict(os.environ, BLENDER_USER_RESOURCES=str(PROFILE), TMPDIR=str(tmp), PYTHONDONTWRITEBYTECODE='1')
    commands = [
        [str(BLENDER), '-b', '--python-exit-code', '1', '--python', str(HERE / 'reference_study.py'), '--',
         '--base', str(BASE), '--references', str(args.references), '--out', str(out), '--size', str(args.size),
         '--views', 'front,side,rear,three-quarter,portrait,face-front,face-side', '--clay', '--growth-previews'],
        [str(BLENDER), '-b', str(out / 'traveller-reference-level01.blend'), '--python-exit-code', '1',
         '--python', str(HERE / 'reference_verify.py'), '--', str(out)],
        [str(BLENDER), '-b', str(out / 'traveller-reference-level01.blend'), '--python-exit-code', '1',
         '--python', str(HERE / 'reference_growth_verify.py'), '--', '--base', str(BASE), '--out', str(out)],
        [str(BLENDER), '-b', str(out / 'traveller-reference-level01.blend'), '--python-exit-code', '1',
         '--python', str(HERE / 'reference_surface_verify.py'), '--', str(out)],
        [str(BLENDER), '-b', str(out / 'traveller-reference-level01.blend'), '--python-exit-code', '1',
         '--python', str(HERE / 'reference_body_hair_verify.py'), '--', str(out)],
        [str(BLENDER), '-b', str(out / 'traveller-reference-level01.blend'), '--python-exit-code', '1',
         '--python', str(HERE / 'reference_growth_preview.py'), '--', '--out', str(out/'growth-clay'),
         '--size', str(args.size), '--cases', 'level50,level99', '--views', 'front,three-quarter', '--clay'],
        [sys.executable, str(HERE / 'reference_review.py'), '--renders', str(out), '--references', str(args.references),
         '--out', str(out / 'review')],
    ]
    # Preserve explicit startup safety for every source reopen as well as the
    # initial build. All scripts in this sequence are repository-owned.
    for command in commands:
        if command[0] == str(BLENDER):
            command.insert(1, '--disable-autoexec')
    for command in commands:
        print(' '.join(command), flush=True)
        subprocess.run(command, cwd=ROOT, env=env, check=True)
    receipt = {
        'owner': 'ch-traveller-model-polish', 'output': str(out), 'profile': str(PROFILE), 'temporary': str(tmp),
        'estimated_peak_growth_bytes': 1024**3, 'free_before': before,
        'free_after': {str(p): shutil.disk_usage(p).free for p in (VOLUME, Path('/'))},
        'output_bytes': sum(p.stat().st_size for p in out.rglob('*') if p.is_file()),
        'qualification': 'Art checkpoint only; source, review and hashes must be preserved before scratch cleanup.',
    }
    (out / 'storage-receipt.json').write_text(json.dumps(receipt, indent=2) + '\n')
    print('Review:', out / 'review/index.html')


if __name__ == '__main__':
    main()
