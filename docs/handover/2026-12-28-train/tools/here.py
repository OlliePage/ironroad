#!/usr/bin/env python3
"""Waits for a build turn on this Mac, runs one command at low priority in the worktree you stand in, and gives the turn back.
  here.py <node-id> '<command>'     with your tool's background option; it wakes you when it has ended
For `swift build`, `swift test` and compiling. Exit 75: 40 minutes without a turn. 25 minutes at most for the command."""
import os, pathlib, subprocess, sys, time
B = pathlib.Path(__file__).parent; node, command = sys.argv[1], sys.argv[2]; began = time.time()
turn = lambda act: subprocess.run([sys.executable, B / 'turn.py', act, node], capture_output=True).returncode
while turn('take'):
    if time.time() - began > 2400: print('Forty minutes without a turn.'); sys.exit(75)
    time.sleep(3)
print(f'Its turn came after {time.time() - began:.0f} s', flush=True); began = time.time()
try:
    run = subprocess.Popen(['/bin/zsh', '-c', command], preexec_fn=lambda: os.nice(15), stdin=subprocess.DEVNULL, start_new_session=True)
    while run.poll() is None:
        (B / 'slots' / node).touch()  # a turn that is not touched for 15 minutes counts as given back
        if time.time() - began > 1500: os.killpg(run.pid, 15); print('Stopped after 25 minutes.')
        time.sleep(2)
finally: turn('give')
print(f'It worked for {time.time() - began:.0f} s, exit {run.returncode}'); sys.exit(run.returncode)
