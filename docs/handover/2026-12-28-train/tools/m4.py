#!/usr/bin/env python3
"""Runs one build or test on the M4 Mac mini, from the worktree you stand in.
  m4.py <node-id> '<command>'      run it with your tool's background option, and carry on writing
Copies what Git knows of the worktree (never an ignored file), stands in line (one at a time there, first come first served, but for the names in
the file `m4-first`), and runs the command at low priority for 25 minutes at most. Your first build starts from master's finished build, so only what
you changed is compiled. In the command:
  $OUT   your folder for output there: -clonedSourcePackagesDirPath $OUT/packages -packageCachePath $OUT/package-cache, and --scratch-path $OUT/spm
  $DD    your derived data there, on the disk simulators can use: -derivedDataPath $DD
  $PHONE $PAD $WRIST   simulators everybody shares, one user at a time, with Ironroad taken off before you start: -destination id=$PHONE
Exit 75: an hour in line without a turn."""
import fcntl, os, pathlib, shlex, subprocess, sys, time
node, command = sys.argv[1], sys.argv[2]
B = pathlib.Path(__file__).parent; LINE = B / 'm4-line'; SEED = 'lead-seed'
H = '/Volumes/1TB_SSD_Storage/MacOffload/Development/Scratch/ironroad-builder'; C = '/Users/olliepage/Library/Caches/ironroad-builder'
assert node.replace('-', '').isalnum()
SSH = ['ssh', '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=10', '-o', 'ServerAliveInterval=20', 'm4']
top = subprocess.check_output(['git', 'rev-parse', '--show-toplevel'], text=True).strip()
place = lambda n: pathlib.Path(top, n)
names = [n for n in subprocess.check_output(['git', 'ls-files', '-coz', '--exclude-standard'], cwd=top, text=True).split('\0') if n and (place(n).is_symlink() or place(n).is_file())]
listed = '\n'.join(sorted(set(names))) + '\n'
own = open(B / f'm4-node-{node}.lock', 'w'); fcntl.flock(own, fcntl.LOCK_EX)  # a second run of the same node waits for the first
lock = open(B / 'm4.lock', 'w'); began = time.time()

# Every build happens at the same two paths, `work`, because a build is only good at the path it was made at.
HOMEWARD = f'for r in {H} {C}; do [ -d $r/work ] && mv $r/work "$r/n/$(cat $r/work/.node)"; done; true'
if subprocess.run(SSH + [f'test -d {H}/n/{node}']).returncode:
    while subprocess.run(SSH + [f'test -d {H}/n/{SEED} && test -d {C}/n/{SEED}']).returncode: time.sleep(5)
    subprocess.run(SSH + [f'for r in {H} {C}; do cp -Rpc $r/n/{SEED} $r/n/{node} && echo {node} > $r/n/{node}/.node; done'], check=True)
src = f'{H}/n/{node}/src'
# No times are sent: a file that is the same is left alone, so it is not compiled again.
subprocess.run(['rsync', '-rlpc', '--files-from=-', '-e', 'ssh -o BatchMode=yes', top + '/', f'm4:{src}/'], input=listed, text=True, check=True)
tidy = ("import os,sys;keep=set(sys.stdin.read().split('\\n'));top=sys.argv[1]\n"
        "for d,ds,fs in os.walk(top):\n"
        "  for f in fs:\n"
        "    p=os.path.join(d,f)\n"
        "    if os.path.relpath(p,top) not in keep: os.remove(p)\n")
subprocess.run(SSH + [f'python3 -c {shlex.quote(tidy)} {src}'], input=listed, text=True, check=True)
print(f'{len(names)} files are on the M4 after {time.time() - began:.0f} s', flush=True)

def alive(f):
    try: os.kill(int(f.read_text()), 0); return True
    except (ValueError, OSError): return False
def order(f):
    first = (B / 'm4-first').read_text().split() if (B / 'm4-first').exists() else []
    name = f.name.split('--', 1)[1]
    return (first.index(name) if name in first else len(first), f.name)
mine = LINE / f'{time.time():.3f}--{node}'; mine.write_text(str(os.getpid()))
try:
    while True:
        waiting = sorted((f for f in LINE.iterdir() if alive(f)), key=order)
        if waiting and waiting[0] == mine:
            try: fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB); break
            except BlockingIOError: pass
        if time.time() - began > 3600: print('An hour in line without a turn.'); sys.exit(75)
        time.sleep(2)
finally: mine.unlink(missing_ok=True)
print(f'Its turn came after {time.time() - began:.0f} s', flush=True)
began = time.time(); sims = (B / 'm4-simulators').read_text().strip()
# A node that has built nothing yet takes the seed's finished build (a clone: no time, no room).
GIFT = (f'S={H}/n/{SEED}/out; N={H}/n/{node}/out; [ -d $N/spm ] || [ ! -d $S/spm ] || cp -Rpc $S/spm $N/spm; '
        f'S={C}/n/{SEED}; N={C}/n/{node}; [ -d $N/dd ] || [ ! -d $S/dd ] || cp -Rpc $S/dd $N/dd')
run = (f'{HOMEWARD}; {GIFT}; for r in {H} {C}; do mv $r/n/{node} $r/work || exit 70; done; export OUT={H}/work/out DD={C}/work/dd {sims}; '
       f'for s in $PHONE $PAD $WRIST; do xcrun simctl uninstall $s uk.co.ollie.ironroad >/dev/null 2>&1; done; '
       f'cd {H}/work/src && nice -n 10 perl -e "alarm 1500; exec @ARGV" /bin/zsh -c {shlex.quote(command)}; R=$?; cd /; {HOMEWARD}; exit $R')
code = subprocess.run(SSH + [run], stdin=subprocess.DEVNULL).returncode
print(f'The M4 worked for {time.time() - began:.0f} s, exit {code}'); sys.exit(code)
