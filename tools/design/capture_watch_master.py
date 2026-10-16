#!/usr/bin/env python3
"""Capture the real Watch routes with isolated DEBUG read fixtures.

Supply a normally signed simulator .app and an existing dedicated simulator.
The script never modifies system text preferences or reads real credentials.
"""
import argparse, hashlib, json, subprocess, time
from pathlib import Path

# Public execution always enters the shared owner before any producer or device effect.
if __name__ == '__main__' and '_IRONROAD_MANAGED_WORKER' not in globals():
    import runpy as _lifecycle_runpy
    raise SystemExit(_lifecycle_runpy.run_path(
        str(Path(__file__).resolve().parents[2] / 'tools/qa/lifecycle_adapter.py')
    )['entry']('watch_capture'))

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--app', required=True, type=Path)
    parser.add_argument('--device', required=True)
    parser.add_argument('--size', required=True, choices=['40mm','46mm'])
    parser.add_argument('--screens', nargs='+', help='Recapture selected routes, preserving other capture records')
    parser.add_argument('--out', type=Path, default=Path('design/reviews/2026-09-09-watch-native-master'))
    args = parser.parse_args()
    subprocess.run(['codesign','--verify','--deep','--strict',str(args.app)], check=True)
    subprocess.run(['xcrun','simctl','terminate',args.device,'uk.co.ollie.ironroad.watch'], capture_output=True)
    subprocess.run(['xcrun','simctl','install',args.device,str(args.app)], check=True)
    folder = args.out/args.size
    folder.mkdir(parents=True,exist_ok=True)
    cases = [(s,[]) for s in ['launcher','home','skills','skill','levelup','equipment','unarmed','inventory','item','settings','quest','energy','recovery','resources','move','history','receipt','notification']]
    cases += [(s,['--watch-proof-bottom']) for s in ['home','inventory','equipment','settings','resources']]
    records = {r['path']: r for r in json.loads((folder/'captures.json').read_text())} if args.screens and (folder/'captures.json').exists() else {}
    if args.screens and set(args.screens) - {screen for screen, _ in cases}:
        parser.error('Unknown screen route in --screens')
    for screen, options in cases:
        if args.screens and screen not in args.screens:
            continue
        suffix = '-bottom' if '--watch-proof-bottom' in options else ''
        name = screen+suffix
        subprocess.run(['xcrun','simctl','terminate',args.device,'uk.co.ollie.ironroad.watch'],capture_output=True)
        command=['xcrun','simctl','launch',args.device,'uk.co.ollie.ironroad.watch','--watch-master-proof',screen]+options
        subprocess.run(command,capture_output=True,check=True)
        time.sleep(2)
        output=folder/(name+'.png')
        subprocess.run(['xcrun','simctl','io',args.device,'screenshot',str(output)],capture_output=True,check=True)
        metadata={'screen':screen,'device':args.device,'size':args.size,'options':options,
                  'sha256':hashlib.sha256(output.read_bytes()).hexdigest(),'method':'Unaltered simctl screenshot of native app with injected DEBUG read fixtures'}
        output.with_suffix('.prompt.txt').write_text('Native capture, not an image generation.\n'+json.dumps(metadata,indent=2)+'\nLaunch: '+' '.join(command)+'\nSource: Apps/watchOS/WatchMasterProof.swift; shipping views and models.\n')
        records[output.name] = dict(metadata,path=output.name)
        print(args.size,name,flush=True)
    (folder/'captures.json').write_text(json.dumps(list(records.values()),indent=2)+'\n')


if __name__ == '__main__':
    main()
