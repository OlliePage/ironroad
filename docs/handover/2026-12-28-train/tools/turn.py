#!/usr/bin/env python3
"""Whose turn it is to build on this Mac. Answers at once and never waits.
  turn.py take <node-id>   exit 0: build now. exit 1: carry on writing and ask again later.
  turn.py give <node-id>   when the build or the simulator check has ended, passed or failed.
Three turns; none while a release builds and tests here (a line of its note begins with UPLOADED once only Apple is at work): on 28 December 2026 sharing the Mac made one take over 20 minutes. A turn older than 15 minutes counts as given back."""
import pathlib, sys, time, fcntl
D = pathlib.Path(__file__).parent; S = D / 'slots'; act, node = sys.argv[1], sys.argv[2]
with open(D / 'lock', 'w') as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    mine = S / node
    if act == 'give':
        mine.unlink(missing_ok=True); print('given back'); sys.exit(0)
    held = [f for f in S.iterdir() if time.time() - f.stat().st_mtime < 900 and f != mine]
    note = D.parent / 'RELEASE-RUNNING'
    most = 0 if note.exists() and not any(l.startswith('UPLOADED') for l in note.read_text().splitlines()) else 3
    if len(held) < most:
        mine.touch(); print('your turn'); sys.exit(0)
    print('a release has this Mac' if most == 0 else 'taken by ' + ', '.join(f.name for f in held)); sys.exit(1)
