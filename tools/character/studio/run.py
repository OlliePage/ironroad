#!/usr/bin/env python3
"""Rebuild the traveller study using Blender and the verified external SSD."""
import argparse
import os
from pathlib import Path
import plistlib
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[3]
VOLUME = Path('/Volumes/2TB_SSD_Storage')
SCRATCH = VOLUME / 'MacOffload/Development/Scratch/ironroad/ch-traveller-model-polish'
PROFILE = VOLUME / 'MacOffload/Development/Cache/blender-ironroad-mpfb'
BLENDER = Path('/Applications/Blender.app/Contents/MacOS/Blender')


def main(argv=None):
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out',type=Path,default=SCRATCH/'renders')
    parser.add_argument('--cases',default='level-01,account-study,level-50,level-99,upper-body,runner,bench')
    parser.add_argument('--views',default='front,three-quarter,side,rear,portrait')
    parser.add_argument('--size',default=1200,type=int)
    parser.add_argument('--save',action='store_true')
    parser.add_argument('--all-keys',action='store_true')
    parser.add_argument('--pose',default='standing',choices=['standing'])
    args=parser.parse_args(argv)
    if args.save and 'account-study' not in args.cases.split(','):
        parser.error('--save requires account-study in --cases.')
    info=plistlib.loads(subprocess.check_output(['diskutil','info','-plist',str(VOLUME)]))
    if info.get('VolumeUUID')!='74D12A56-7E2E-3D69-8DC7-16D8FA0AA851' or not info.get('Writable'):
        raise SystemExit('Approved SSD identity/writability failed; no internal fallback.')
    out=args.out.resolve()
    if not out.is_relative_to(VOLUME) or shutil.disk_usage(VOLUME).free<5*1024**3:
        raise SystemExit('Output must be on the approved SSD with at least 5 GiB free.')
    if not PROFILE.is_dir() or not BLENDER.is_file():
        raise SystemExit('Existing Blender or isolated profile missing; do not install a replacement automatically.')
    out.mkdir(parents=True,exist_ok=True)
    tmp=out/'tmp'; tmp.mkdir(exist_ok=True)
    env=dict(os.environ,BLENDER_USER_RESOURCES=str(PROFILE),TMPDIR=str(tmp),PYTHONDONTWRITEBYTECODE='1')
    cmd=[str(BLENDER),'-b','--python-exit-code','1','--python',str(Path(__file__).with_name('build.py')),'--','--out',str(out),'--cases',args.cases,'--views',args.views,'--size',str(args.size),'--pose',args.pose]
    cmd += ['--save'] if args.save else []
    cmd += ['--all-keys'] if args.all_keys else []
    print('Blender output:',out,flush=True)
    print(' '.join(cmd),flush=True)
    subprocess.run(cmd,cwd=ROOT,env=env,check=True)
    if args.save:
        verify=[str(BLENDER),'-b',str(out/'traveller-account-study.blend'),'--python-exit-code','1','--python',str(Path(__file__).with_name('verify.py')),'--',str(out)]
        subprocess.run(verify,cwd=ROOT,env=env,check=True)


if __name__=='__main__': main()
