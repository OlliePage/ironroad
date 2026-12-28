#!/usr/bin/env python3
"""Everybody's work compiled together, once, and every error sent back to the branch that brought it.

  queue.py submit [--package 'FooTests|BarTests'] [--iphone IronroadTests/FooTests] [--watch ...] [--journeys testFoo]
        From your worktree: puts your branch in the queue as it is pushed now, with the tests it wants. Handing in a newer
        commit replaces the older one and keeps your place. Then go on writing: nobody waits, and nobody builds.
  queue.py status
        Who waits, what runs, what failed and where.

The queue is a folder of small files: waiting/<branch>.json, done/<branch>.json, and one line for each thing that happened in
LOG.md. `settings.json` beside them, or IRONROAD_QUEUE for another folder, is what differs from one Mac to the next."""
import argparse, contextlib, datetime, fcntl, json, os, re, subprocess, sys
from pathlib import Path

HOME = Path(os.environ.get('IRONROAD_QUEUE', '/Volumes/1TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/builders/queue'))
KINDS = ('package', 'iphone', 'watch', 'journeys')


class Stop(Exception):
    """Something that whoever typed the command can put right."""


def git(where, *arguments, check=True, text=True):
    done = subprocess.run(['git', '-C', str(where), *arguments], capture_output=True, text=text)
    if check and done.returncode:
        raise Stop(f'git {" ".join(arguments[:3])}: {(done.stderr or done.stdout).strip()}')
    return done.stdout.strip() if text and check else done


def now():
    return datetime.datetime.now().isoformat(timespec='seconds')


class Queue:
    def __init__(self, home=HOME):
        self.home = Path(home)
        for name in ('waiting', 'done', 'batches'):
            (self.home / name).mkdir(parents=True, exist_ok=True)

    @contextlib.contextmanager
    def lock(self):
        # The system lets go of it when the process ends, however it ends.
        with open(self.home / 'lock', 'w') as file:
            fcntl.flock(file, fcntl.LOCK_EX)
            yield

    @staticmethod
    def name(branch):
        return branch.replace('/', '--') + '.json'

    @staticmethod
    def read(path):
        try:
            return json.loads(Path(path).read_text())
        except FileNotFoundError:
            return None

    @staticmethod
    def write(path, value):
        # Whole or not at all, for whoever reads it meanwhile.
        fresh = Path(path).with_name(f'.{Path(path).name}.{os.getpid()}')
        fresh.write_text(json.dumps(value, ensure_ascii=False, indent=1) + '\n')
        fresh.replace(path)

    def waiting(self):
        return sorted((self.read(file) for file in (self.home / 'waiting').glob('[!.]*.json')), key=lambda entry: entry['since'])

    def log(self, line):
        with open(self.home / 'LOG.md', 'a') as file:
            file.write(f'- {now()[:16].replace("T", " ")} {line}\n')
        print(line)


def filters(words):
    """'A|B', 'A B', 'A,B' and one after another are all the same."""
    return list(dict.fromkeys(part for word in words or [] for part in re.split(r'[|,\s]+', word) if part))


def submit(queue, where, tests, remote='origin'):
    branch = git(where, 'branch', '--show-current')
    if not branch:
        raise Stop('this worktree is on no branch')
    if branch == 'master' or branch.startswith('claude/batch-'):
        raise Stop(f'{branch} is not one to hand in')
    commit = git(where, 'rev-parse', 'HEAD')
    pushed = git(where, 'ls-remote', remote, f'refs/heads/{branch}').split('\t')[0]
    if pushed != commit:
        raise Stop(f'push first: {remote} has {pushed[:9] or "no " + branch}, and you are at {commit[:9]}')
    changed = git(where, 'status', '--porcelain', '--untracked-files=no')
    with queue.lock():
        path = queue.home / 'waiting' / queue.name(branch)
        older = queue.read(path)
        queue.write(path, {'branch': branch, 'commit': commit, 'tests': {kind: filters(tests.get(kind)) for kind in KINDS},
                           'since': older['since'] if older else datetime.datetime.now().isoformat()})
        queue.log(f'{branch} {commit[:9]} waits' + (f', in place of {older["commit"][:9]}' if older and older['commit'] != commit else ''))
    if changed:
        print('Not in it, because it is not committed:\n' + changed)


def status(queue):
    waiting = queue.waiting()
    print(f'{len(waiting)} waiting' + ':' * bool(waiting))
    for entry in waiting:
        asked = '; '.join(f'{kind} {" ".join(entry["tests"][kind])}' for kind in KINDS if entry['tests'][kind])
        print(f'  {entry["branch"]} {entry["commit"][:9]}, since {entry["since"][11:16]}: {asked or "no tests asked for"}')


def main(arguments):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    verbs = parser.add_subparsers(dest='verb', required=True)
    handing = verbs.add_parser('submit')
    for kind in KINDS:
        handing.add_argument(f'--{kind}', action='append', default=[])
    verbs.add_parser('status')
    asked = parser.parse_args(arguments)
    queue = Queue()
    if asked.verb == 'submit':
        submit(queue, Path.cwd(), {kind: getattr(asked, kind) for kind in KINDS})
    else:
        status(queue)


if __name__ == '__main__':
    try:
        main(sys.argv[1:])
    except Stop as stop:
        sys.exit(f'queue: {stop}')
