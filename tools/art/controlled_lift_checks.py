"""Finite read-only verification of the selected correction package.

Run only through the owning common lifecycle; --out is its private directory.
No rendering or source mutation. Actual-pixel acceptance is a separate review.
"""
import argparse
import copy
import hashlib
import json
from pathlib import Path
import struct
import re
import sys
import subprocess
import validate_art

ROOT=Path(__file__).resolve().parents[2]
REVIEW=ROOT/'design/reviews/2026-10-25-lift-mechanics-controlled'
EXPECTED={'front-lever-hold','front-lever-raise','calf-extension','clean-pull',
          'clean-and-jerk','hang-snatch','clean','hang-clean',
          'seated-wrist-curl','seated-wrist-extension'}

def validate_selection(selected):
    assert selected['scope']=='STATIC_SOURCE_EXPORT_REVIEW_ONLY'
    assets=selected['assets']
    assert len(assets)==10 and {a['name'] for a in assets}==EXPECTED
    all_paths=set()
    for asset in assets:
        assert asset['rootVerdict']==asset['independentVerdict']=='GO'
        assert re.fullmatch(r'(?:pilot|batch)-[0-9]{2}',asset['revision'])
        expected={str((REVIEW/asset['revision']/(asset['name']+suffix)).relative_to(ROOT))
                  for suffix in ('.svg','-64.png','-128.png','-proof.png')}
        paths=[item['path'] for item in asset['files']]
        assert len(paths)==4 and len(set(paths))==4 and set(paths)==expected
        assert not all_paths.intersection(paths)
        all_paths.update(paths)
        for item in asset['files']:
            path=ROOT/item['path']
            assert not path.is_symlink() and path.resolve()==path
            assert path.is_relative_to(REVIEW) and path.is_file()
    return assets


def main(out):
    if sys.flags.optimize:raise ValueError('Assertions must remain enabled')
    if not out.is_absolute() or out.resolve()!=out or not out.is_dir() or out.is_symlink():
        raise ValueError('Existing owned canonical private directory required')
    selected=json.loads((REVIEW/'selected-candidates.json').read_text())
    assets=validate_selection(selected)
    # Regressions for the demonstrated false-inventory acceptance, using the
    # real selected records with one invalid role/path mutation at a time.
    invalid=[]
    bad=copy.deepcopy(selected);bad['assets'][0]['files'][1]=copy.deepcopy(bad['assets'][0]['files'][0]);invalid.append(bad)
    bad=copy.deepcopy(selected);bad['assets'][0]['files']=copy.deepcopy(bad['assets'][1]['files']);invalid.append(bad)
    bad=copy.deepcopy(selected);bad['assets'][0]['revision']='batch-99';invalid.append(bad)
    bad=copy.deepcopy(selected);bad['assets'][0]['files'][0]['path']=bad['assets'][0]['files'][0]['path'].replace('/pilot-05/','/pilot-05/../pilot-05/');invalid.append(bad)
    for bad in invalid:
        try:validate_selection(bad)
        except (AssertionError,ValueError):pass
        else:raise AssertionError('Invalid inventory accepted')
    verified=0
    for asset in assets:
        for item in asset['files']:
            path=ROOT/item['path'];raw=path.read_bytes()
            assert len(raw)==item['bytes'] and hashlib.sha256(raw).hexdigest()==item['sha256']
            if path.suffix=='.png':
                assert raw[:8]==b'\x89PNG\r\n\x1a\n'
                width,height=struct.unpack('>II',raw[16:24])
                size=64 if path.name.endswith('-64.png') else 128 if path.name.endswith('-128.png') else 1024
                assert width==height==size
            verified+=1
    node=Path('/Users/olliepage/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/bin/node')
    boundary=subprocess.run([str(node),str(ROOT/'tools/art/test_controlled_lift_inputs.cjs'),str(out)],
                            capture_output=True,text=True,timeout=20)
    if boundary.returncode:raise RuntimeError(boundary.stdout+boundary.stderr)
    reader=json.loads(boundary.stdout)
    sources=sorted((ROOT/'tools/art').glob('controlled_lift*.py'))
    for path in sources:compile(path.read_bytes(),str(path),'exec')
    breaches=validate_art.validate(ROOT)
    diff=subprocess.run(['git','diff','--check','HEAD'],cwd=ROOT,capture_output=True,text=True,timeout=20)
    report={'scope':'Static repository/source/inventory verification only',
            'selectedAssets':len(assets),'verifiedFiles':verified,'syntaxSources':len(sources),
            'invalidInventoryRegressions':len(invalid),'inputReader':reader,
            'artBreaches':breaches,'diffCheckExit':diff.returncode,
            'diffCheckOutput':diff.stdout+diff.stderr}
    target=out/'checks.json'
    with target.open('x') as stream:json.dump(report,stream,indent=2);stream.write('\n')
    print(json.dumps(report))
    return 1 if breaches or diff.returncode else 0

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out',type=Path,required=True)
    raise SystemExit(main(parser.parse_args().out))
