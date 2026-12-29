#!/usr/bin/env python3
"""Everybody's work compiled together, once, and every error sent back to the branch that brought it.

  queue.py submit [--package 'FooTests|BarTests'] [--iphone IronroadTests/FooTests] [--watch ...] [--journeys testFoo]
        From your worktree: puts your branch in the queue as it is pushed now, with the tests it wants. Handing in a newer
        commit replaces the older one and keeps your place. Then go on writing: nobody waits, and nobody builds.
  queue.py status
        Who waits, what is with the builder, what failed and where.
  queue.py again <branch> [<branch> ...]
        Puts back, as it was handed in, one that was sent away for something that was not its fault.
  queue.py drop <n> [--without <branch> ...]
        Gives a batch up. Its branches wait again, all but those named.
  queue.py batch
        Joins everything that waits into one commit and pushes it as claude/batch-<n>. A branch that clashes in its text is put
        aside with the clash named.
  queue.py result <n> <log> [<log> ...] [--tests [--known <file>]]
        Reads what the builder's compile printed, or with --tests what its tests did. Each error goes to the branch that brought
        it. Those branches are taken out and the rest is pushed as claude/batch-<n>-2, to be compiled again.
        A test's fault that nobody in the batch wrote is told as nobody's, for the lead, and sends nobody back. --known is the
        list of those that the base had already, one to a line and each with its reason:
          LiveRunTests.swift:680/683/686 # the practice clock, mended in deea421a8
          TrainServiceTests twoToday # a plan at midnight
          HouseNumberCommaScanTests.swift:331 TrainRunFinish.swift # only this file of all that the check names
        Everything before the # must be true of a fault, so a line excuses no other line of its test. One that a branch in the
        batch wrote is that branch's all the same. The list stays with the batch: add to it and read the same logs again.
  queue.py run
        All of that by itself, on the Mac it is started on: joins, compiles, blames, compiles again, runs the tests asked for.
        One at a time, and never beside a release. It stops itself after 30 minutes of compiling and testing in one batch.

The queue is a folder of small files: waiting/<branch>.json, done/<branch>.json, and one line for each thing that happened in
LOG.md. `settings.json` beside them, or IRONROAD_QUEUE for another folder, is what differs from one Mac to the next."""
import argparse, contextlib, datetime, fcntl, functools, importlib.util, json, os, platform, re, shutil, signal, subprocess, sys, tempfile, time
from pathlib import Path

HOME = Path(os.environ.get('IRONROAD_QUEUE', '/Volumes/1TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/builders/queue'))
KINDS = ('package', 'iphone', 'watch', 'journeys')
SETTINGS = {
    'repository': '/Users/olliepage/Developer/ironroad', 'remote': 'origin', 'base': 'claude/pl-train-next',
    # The queue's own, where the branches are joined. Nobody else works in it.
    'worktree': '/Volumes/1TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/build-queue',
    # The rest is for `run`. A second worktree, which only ever goes from one batch's commit to the next, so that what is the same is not compiled again.
    'building': '/Volumes/1TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/build-queue-compiles',
    'scratch': '/Volumes/1TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/build-queue',
    'packages': '/Volumes/1TB_SSD_Storage/MacOffload/Development/Cache/ironroad-release-swiftpm',
    'products': '~/Library/Caches/ironroad-build-queue',
    # From the queue's own folder. Null where a Mac has none.
    'release': '../RELEASE-PID', 'turn': '../turn.py',
    # From nothing for every batch: right for a Mac that compiles it all in four minutes. In a folder that lasts, a test now and then
    # crashes because a saved type has changed its shape.
    'fresh': False,
    'side by side': False, 'jobs': {'package': 6, 'iphone': 6, 'watch': 6},
    # Behind everything else that wants the processor.
    'low': True,
    'minutes': 30, 'free gigabytes': 15,
    'simulators': {'iphone': ['build-queue iPhone', 'iPhone 17 Pro', 'com.apple.CoreSimulator.SimRuntime.iOS-27-2'],
                   'watch': ['build-queue Watch', 'Apple Watch Series 11 (46mm)', 'com.apple.CoreSimulator.SimRuntime.watchOS-27-0']},
    # In place of those in `steps`: {"compile": {"app": ["compile.sh", "{commit}"]}, "test": {"package": ["test.sh", "{tests}"]}}.
    'commands': {},
}
BY = {'GIT_AUTHOR_NAME': 'Claude', 'GIT_AUTHOR_EMAIL': 'noreply@anthropic.com', 'GIT_COMMITTER_NAME': 'Claude', 'GIT_COMMITTER_EMAIL': 'noreply@anthropic.com'}
SIGNED = '\n\nCo-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>'
RELEASES, TREE, PROJECT = 'Apps/Shared/releases.json', 'docs/roadmap/tech-tree.json', 'Ironroad.xcodeproj/'


# Nothing is left to do for a batch in one of these.
OVER = ('passed', 'nobody left', 'untested', 'out of time', 'dropped')


class Stop(Exception):
    """Something that whoever typed the command can put right."""


def git(where, *arguments, check=True, text=True):
    done = subprocess.run(['git', '-C', str(where), *arguments], capture_output=True, text=text, env={**os.environ, **BY})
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
        self.settings = {**SETTINGS, **(self.read(self.home / 'settings.json') or {})}

    @contextlib.contextmanager
    def lock(self, name='lock', waits=True):
        # The system lets go of it when the process ends, however it ends.
        with open(self.home / name, 'w') as file:
            try:
                fcntl.flock(file, fcntl.LOCK_EX | (0 if waits else fcntl.LOCK_NB))
            except BlockingIOError:
                raise Stop('somebody else is at it') from None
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

    def batches(self):
        return sorted((self.read(file) for file in (self.home / 'batches').glob('[!.]*.json')), key=lambda batch: batch['number'])

    def keep(self, batch):
        self.write(self.home / 'batches' / f'{batch["number"]}.json', batch)

    def finish(self, entry, state, **more):
        self.write(self.home / 'done' / self.name(entry['branch']), {**entry, 'state': state, 'at': now(), **more})

    def releasing(self):
        """RELEASE-PID holds the process of a release for as long as it lives."""
        try:
            os.kill(int((self.home / self.settings['release']).read_text()), 0)
            return True
        except PermissionError:
            return True
        except (OSError, ValueError, TypeError):
            return False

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
        (queue.home / 'done' / queue.name(branch)).unlink(missing_ok=True)
    if changed:
        print('Not in it, because it is not committed:\n' + changed)


def again(queue, branches):
    with queue.lock():
        for branch in branches:
            done = queue.home / 'done' / queue.name(branch)
            entry = queue.read(done)
            if not entry or entry['state'] not in ('failed', 'clash'):
                raise Stop(f'{branch} did not fail and was not put aside')
            put_back(queue, entry)
            done.unlink()


def put_back(queue, entry):
    """A newer one that was handed in meanwhile stays."""
    path = queue.home / 'waiting' / queue.name(entry['branch'])
    if not queue.read(path):
        queue.write(path, {key: entry[key] for key in ('branch', 'commit', 'tests', 'since')})
        queue.log(f'{entry["branch"]} {entry["commit"][:9]} waits again, as it was')


def drop(queue, number, without):
    with queue.lock('joining'), queue.lock():
        batch = queue.read(queue.home / 'batches' / f'{number}.json')
        if not batch or batch['state'] in OVER:
            raise Stop(f'there is no batch {number} to drop')
        if strangers := set(without) - {entry['branch'] for entry in batch['joined']}:
            raise Stop(f'not in {batch["name"]}: {", ".join(sorted(strangers))}')
        for entry in batch['joined']:
            if entry['branch'] in without:
                queue.finish(entry, 'failed', batch=batch['name'], says=f'taken out of {batch["name"]} by hand: {batch["state"]}')
                queue.log(f'{entry["branch"]} {entry["commit"][:9]} is taken out of {batch["name"]} by hand')
            else:
                put_back(queue, entry)
        queue.keep({**batch, 'state': 'dropped'})
        queue.log(f'{batch["name"]} is dropped')


# Joining

def releases(fork, ours, theirs):
    """Both sides' lines, each under its own date."""
    fork, ours, theirs = json.loads(fork), json.loads(ours), json.loads(theirs)
    before = {entry['date']: entry for entry in fork['releases']}
    here = {entry['date']: entry for entry in ours['releases']}
    was, told = ({note for entry in file['releases'] for note in entry['notes']} for file in (fork, ours))
    for entry in theirs['releases']:
        old, mine = before.get(entry['date'], {'notes': []}), here.setdefault(entry['date'], {'date': entry['date'], 'notes': []})
        gone = set(old['notes']) - set(entry['notes'])
        mine['notes'] = [note for note in mine['notes'] if note not in gone] + [note for note in entry['notes'] if note not in was | told]
        if entry.get('label') != old.get('label'):
            mine['label'] = entry['label']
    rows = [{'date': row['date'], **({'label': row['label']} if row.get('label') else {}), 'notes': row['notes']} for row in here.values() if row['notes']]
    return {**ours, 'releases': sorted(rows, key=lambda row: row['date'], reverse=True)}


def tree(fork, ours, theirs, branch, tool):
    """The map's own tool joins it. Where two changed one card and it stops, a branch is believed about its own card, and the batch about the rest."""
    fork, ours, theirs = json.loads(fork), json.loads(ours), json.loads(theirs)

    def agree(old, mine, yours, path, own):
        try:
            tool.merge(old, mine, yours, path)
            return mine, yours
        except ValueError:
            chosen = yours if own or mine is tool.MISSING else mine
            return chosen, chosen

    for key in (ours.keys() | theirs.keys()) - {'nodes'}:
        sides = agree(*(side.get(key, tool.MISSING) for side in (fork, ours, theirs)), f'graph.{key}', False)
        for side, value in zip((ours, theirs), sides):
            if value is not tool.MISSING:
                side[key] = value
    rows = [{node['id']: node for node in side['nodes']} for side in (fork, ours, theirs)]
    for node in rows[1].keys() | rows[2].keys():
        theirs_now = rows[2].get(node) or {}
        own = theirs_now.get('branch') == branch or theirs_now.get('session', '').startswith(branch + ' ')
        for side, value in zip(rows[1:], agree(*(side.get(node, tool.MISSING) for side in rows), f'nodes.{node}', own)):
            if value is not tool.MISSING:
                side[node] = value
    ours['nodes'], theirs['nodes'] = list(rows[1].values()), list(rows[2].values())
    # Its order is that of the side it calls theirs.
    return tool.merge(fork, theirs, ours)


# A step of the database, with the words over it, and its line in the test that pins their order.
STEPS = {
    'Sources/IronroadPersistence/Database.swift':
        re.compile(r'(?:^ {8}//.*\n)*^ {8}migrator\.registerMigration\("(v(\d+)[^"]*)"\).*\n(?:(?! {8}\}$).*\n)* {8}\}\n', re.M),
    'Tests/IronroadPersistenceTests/MigrationLedgerTests.swift': re.compile(r'^ {8}"(v(\d+)[^"]*)",\n', re.M),
}


def database_steps(fork, ours, theirs, step):
    """New steps from both sides, in the order of their numbers. Nil where two have one number, or where anything else in the file clashes."""
    # The last in the list has no comma.
    sides = [re.sub(r'^( {8}"v\d+[^"]*")\n', r'\1,\n', side, flags=re.M) for side in (fork, ours, theirs)]
    old, mine, yours = ({found[1]: found for found in step.finditer(side)} for side in sides)
    new = {name: found for side in (mine, yours) for name, found in side.items() if name not in old}
    if any(name in mine and name in yours and mine[name][0] != yours[name][0] for name in new) or len({int(found[2]) for found in new.values()}) < len(new):
        return None
    with tempfile.TemporaryDirectory() as folder:
        files = [Path(folder) / name for name in ('fork', 'ours', 'theirs')]
        for file, side in zip(files, sides):
            file.write_text(step.sub(lambda found: '' if found[1] in new else found[0], side))
        rest = git(folder, 'merge-file', '-p', files[1], files[0], files[2], check=False)
    if rest.returncode:
        return None
    joined = rest.stdout
    for found in sorted(new.values(), key=lambda found: int(found[2])):
        before = [there for there in step.finditer(joined) if int(there[2]) < int(found[2])]
        if not before:
            return None
        joined = joined[:before[-1].end()] + found[0] + joined[before[-1].end():]
    return re.sub(r'^( {8}"v\d+[^"]*"),(\n {4}\])', r'\1\2', joined, flags=re.M)


def by_rule(where, commit, branch):
    """The files that clash every time. The project is made again from the whole when everything is in."""
    fork = git(where, 'merge-base', 'HEAD', commit)
    unmerged = git(where, 'diff', '--name-only', '--diff-filter=U').splitlines()
    for path in (RELEASES, TREE):
        sides = [git(where, 'show', f'{ref}:{path}', check=False) for ref in (fork, 'HEAD', commit)]
        if any(side.returncode for side in sides) or len({side.stdout for side in sides}) < 3:
            continue
        texts = [side.stdout for side in sides]
        joined = releases(*texts) if path == RELEASES else tree(*texts, branch, merge_tool(where))
        (where / path).write_text(json.dumps(joined, ensure_ascii=False, indent=2) + '\n')
        git(where, 'add', path)
    for path in unmerged:
        if path in STEPS:
            sides = [git(where, 'show', f'{ref}:{path}', check=False).stdout for ref in (fork, 'HEAD', commit)]
            if joined := database_steps(*sides, STEPS[path]):
                (where / path).write_text(joined)
                git(where, 'add', path)
        if path.startswith(PROJECT):
            git(where, 'checkout', '--ours', '--', path), git(where, 'add', path)
    return git(where, 'diff', '--name-only', '--diff-filter=U').splitlines()


def merge_tool(where):
    spec = importlib.util.spec_from_file_location('merge_graph', where / 'tools/roadmap/merge_graph.py')
    tool = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(tool)
    return tool


def changed(where, base, commit):
    return set(git(where, 'diff', '--name-only', f'{base}...{commit}').splitlines())


def place(queue):
    where = Path(queue.settings['worktree'])
    if not where.exists():
        print(f'Making {where}, once', flush=True)
        git(queue.settings['repository'], 'worktree', 'add', '-q', '--detach', where)
    return where


def join(queue, entries, name, base):
    """One commit of them all, one after another, and who could not be joined."""
    where, joined, clashes = place(queue), [], []
    git(where, 'reset', '-q', '--hard'), git(where, 'checkout', '-q', '--detach', base)
    for entry in entries:
        branch, commit = entry['branch'], entry['commit']
        if not git(where, 'merge-base', '--is-ancestor', commit, 'HEAD', check=False).returncode:
            joined.append(entry)
            continue
        merging = git(where, 'merge', '-q', '--no-ff', '--no-commit', commit, check=False)
        if git(where, 'rev-parse', '-q', '--verify', 'MERGE_HEAD', check=False).returncode:
            raise Stop(f'{branch}: {(merging.stderr or merging.stdout).strip()}')
        files = by_rule(where, commit, branch)
        if files:
            git(where, 'merge', '--abort')
            others = [other['branch'] for other in joined if changed(where, base, other['commit']) & set(files)]
            clashes.append((entry, files, others))
            continue
        git(where, 'commit', '-q', '-m', f'Join {branch} ({commit[:9]}) for {name}{SIGNED}')
        joined.append(entry)
    script = where / 'scripts/regenerate-project.sh'
    if joined and script.exists():
        made = subprocess.run([script], cwd=where, capture_output=True, text=True)
        if made.returncode:
            raise Stop(f'the project could not be made again: {(made.stderr or made.stdout).strip()}')
        if git(where, 'status', '--porcelain', '--', PROJECT):
            git(where, 'add', '--', PROJECT)
            git(where, 'commit', '-q', '-m', f'The project, made again for {name}{SIGNED}')
    return joined, clashes, git(where, 'rev-parse', 'HEAD')


def asked_for(entries):
    return {kind: list(dict.fromkeys(word for entry in entries for word in entry['tests'][kind])) for kind in KINDS}


def put_aside(queue, entry, files, others, name):
    line = f'{entry["branch"]} clashes in {", ".join(files)} with {" and ".join(others) or queue.settings["base"]}'
    queue.finish(entry, 'clash', batch=name, files=files, others=others, says=line)
    queue.log(f'{line}. Put aside: join {" and ".join(others) or queue.settings["base"]}, push and hand it in again')


def push(queue, batch):
    where = Path(queue.settings['worktree'])
    git(where, 'push', '-q', queue.settings['remote'], f'{batch["commit"]}:refs/heads/{batch["name"]}')
    queue.keep(batch)


def make(queue, by=None):
    with queue.lock('joining'):
        return made_of_all(queue, by)


def made_of_all(queue, by):
    entries, remote = queue.waiting(), queue.settings['remote']
    if not entries:
        print('Nobody waits')
        return None
    where = place(queue)
    git(where, 'fetch', '-q', remote, queue.settings['base'])
    base = git(where, 'rev-parse', 'FETCH_HEAD')
    for entry in entries:
        if git(where, 'cat-file', '-e', entry['commit'], check=False).returncode:
            git(where, 'fetch', '-q', remote, entry['branch'])
    taken = re.findall(r'refs/heads/claude/batch-(\d+)', git(where, 'ls-remote', remote, 'refs/heads/claude/batch-*'))
    number = max([0, *map(int, taken), *(batch['number'] for batch in queue.batches())]) + 1
    name = f'claude/batch-{number}'
    fresh = [entry for entry in entries if git(where, 'merge-base', '--is-ancestor', entry['commit'], base, check=False).returncode]
    joined, clashes, commit = join(queue, fresh, name, base)
    batch = {'number': number, 'round': 1, 'name': name, 'base': base, 'commit': commit, 'joined': joined, 'tests': asked_for(joined),
             'state': 'to compile', 'made': now(), 'by': by}
    if joined:
        push(queue, batch)
    with queue.lock():
        for entry in entries:
            path = queue.home / 'waiting' / queue.name(entry['branch'])
            # One handed in meanwhile stays, for the next.
            if queue.read(path) == entry:
                path.unlink()
    for entry in entries:
        if entry not in fresh:
            queue.finish(entry, 'in the base', says=f'{entry["branch"]} is already in {queue.settings["base"]}')
            queue.log(f'{entry["branch"]} is already in {queue.settings["base"]}')
    for clash in clashes:
        put_aside(queue, *clash, name)
    if joined:
        queue.log(f'{name} {commit[:9]} holds {", ".join(entry["branch"] for entry in joined)}')
        return batch


# What the builder printed

# Colours, and the links the compiler puts in its messages.
COLOUR = re.compile(r'\x1b\[[0-9;]*m|\x1b\]8;[^\x1b\x07]*(?:\x1b\\|\x07)')
PLACED = re.compile(r'^(/[^:]+):(\d+):(?:(\d+):)? (?:fatal )?error: (.*)')
MACRO = re.compile(r'^macro expansion [^:]+:\d+:\d+: (?:fatal )?error: (.*)')
EXPANDED = re.compile(r'^\s*`- (/[^:]+):(\d+):\d+: note: expanded code originates here')
ISSUE = re.compile(r'(?:Test|Suite) (.+?) recorded an issue.*? at ([^\s:/]+\.swift):(\d+):\d+: (.*)')
# A check of the code itself lists each line it does not like under the fault: its file, and its number or its words.
NAMED = re.compile(r'^\s*([^\s:"]+\.swift)(?::(\d+))?(?:[: ]+(\S.*?))?(?: \(x\d+\))?$')
QUOTED = re.compile(r'"(?:[^"\\]|\\["\\nt])*"')
XCTEST = re.compile(r'(-\[\S+ \w+\])')
CRASH = re.compile(r'([^\s:]+\.swift):(\d+): (Fatal error: .*)')
LOOSE = re.compile(r'^(?:xcodebuild: |ld: |clang: )?(?:fatal )?error: (?!fatalError|Build failed|emit-module command failed|Swift\w+ normal )(.*)|^(Undefined symbols.*|Multiple commands produce.*)')
WELL = re.compile(r'\*\* (?:TEST )?BUILD SUCCEEDED \*\*|Build complete!|\*\* TEST(?: EXECUTE)? SUCCEEDED \*\*|✔ Test run with [1-9]\d* tests?|Executed [1-9]\d* tests?, with 0 failures')
BADLY = re.compile(r'\*\* [A-Z ]*FAILED \*\*|✘ Test run with|^error: Build failed|Executed \d+ tests?, with [1-9]\d* failure', re.M)
RAN = re.compile(r'Test run with ([1-9]\d*) tests?|Executed ([1-9]\d*) tests?')


def errors(text, files):
    """[{file, line, says, more}], each once. `more` are the notes under it, which name what is missing. `files` are the batch's own.
    A test's fault has `test`, as it is printed, and where it is `at`. One that names lines of the code is an error for each of them."""
    found, names = {}, {}
    for name in files:
        names.setdefault(name.rsplit('/', 1)[-1], []).append(name)

    def own(path):
        parts = path.split('/')
        return next((name for name in ('/'.join(parts[index:]) for index in range(len(parts))) if name in files), None)

    def add(path, line, says, more='', **test):
        if '/' in path:
            path = own(path)
        else:
            path = names[path][0] if len(names.get(path, [])) == 1 else None
        found.setdefault((path, line, says), {'file': path, 'line': line, 'says': says, 'more': more, **test})

    def sites(lines):
        found = [it for it in map(NAMED.match, lines) if it and (it[2] or it[3]) and (own(it[1]) if '/' in it[1] else len(names.get(it[1], [])) == 1)]
        return [(it[1], int(it[2] or 0), it[3] or '') for it in found]

    lines = [COLOUR.sub('', line) for line in text.splitlines()]
    for index, line in enumerate(lines):
        if match := PLACED.match(line):
            notes = []
            for later in lines[index + 1:index + 16]:
                if PLACED.match(later) or MACRO.match(later):
                    break
                notes += re.findall(r'note: (.*)', later)
            test = XCTEST.match(match[4])
            add(match[1], int(match[2]), match[4], ' '.join(notes), **({'test': test[1], 'at': f'{match[1].rsplit("/", 1)[-1]}:{match[2]}'} if test else {}))
        elif match := MACRO.match(line):
            spot = next((EXPANDED.match(later) for later in lines[index + 1:index + 4] if EXPANDED.match(later)), None)
            add(*(spot[1], int(spot[2])) if spot else ('', 0), match[1])
        elif match := ISSUE.search(line):
            test, under = {'test': match[1], 'at': f'{match[2]}:{match[3]}'}, []
            for later in lines[index + 1:]:
                if not re.match(r'\s|↳', later):
                    break
                under.append(later)
            named = sites([line for line in under if line[0] != '↳']) or sites([json.loads(it) for line in under for it in QUOTED.findall(line)])
            for path, line, words in named:
                add(path, line, f'{match[1]}: {words or f"{path}:{line}"}', text=words, **test)
            if not named:
                add(match[2], int(match[3]), f'{match[1]}: {match[4]}', **test)
        elif match := CRASH.search(line):
            add(match[1], int(match[2]), match[3])
        elif match := LOOSE.match(line):
            add('', 0, match[1] or match[2])
    return list(found.values())


DECLARED = re.compile(r'\b(?:func|var|let|case|class|struct|enum|actor|protocol|typealias)\s+`?(\w+)')
LABEL = re.compile(r'\b(\w+)(?:\s+\w+)?:\s')


# More than this at once is a guess, and a guess sends good work away.
SURE = 3


class Blame:
    """Whose an error is: whoever wrote the line, and whoever changed what the error names."""

    def __init__(self, where, batch):
        self.where, self.batch = where, batch
        self.files = {}
        self.paths = git(where, 'ls-tree', '-r', '--name-only', batch['commit']).splitlines()
        self.commits = {entry['branch']: set(git(where, 'rev-list', f'{batch["base"]}..{entry["commit"]}').splitlines()) for entry in batch['joined']}

    @functools.cached_property
    def declared(self):
        """What each branch changed, by its name."""
        declared = {}
        for entry in self.batch['joined']:
            names = set()
            for line in git(self.where, 'diff', '-U0', f'{self.batch["base"]}...{entry["commit"]}', '--', '*.swift').splitlines():
                if line[:1] in '+-' and line[:3] not in ('+++', '---'):
                    names.update(DECLARED.findall(line))
                    if re.search(r'\b(?:func|init|case)\b', line) or re.match(r'[+-]\s*\w+(?: \w+)?: .*[,)]$', line):
                        names.update(LABEL.findall(line))
            declared[entry['branch']] = names
        return declared

    def changers(self, quoted):
        """Who changed the rarest of these names: the one that the fewest in the batch changed."""
        words = {word for part in quoted for word in re.findall(r'[A-Za-z_]\w+', part)}
        theirs = [owners for word in words if (owners := {branch for branch, names in self.declared.items() if word in names})]
        fewest = min(map(len, theirs), default=0)
        return {branch for owners in theirs if len(owners) == fewest for branch in owners}

    def writers(self, file, line):
        if not file or not line:
            return []
        written = git(self.where, 'blame', '-l', '-s', '--porcelain', '-L', f'{line},{line}', self.batch['commit'], '--', file, check=False)
        writer = written.stdout.split(' ')[0] if not written.returncode else ''
        return [entry['branch'] for entry in self.batch['joined'] if writer in self.commits[entry['branch']]]

    def lines(self, file):
        if file not in self.files:
            self.files[file] = git(self.where, 'show', f'{self.batch["commit"]}:{file}', check=False).stdout.splitlines()
        return self.files[file]

    def find(self, error):
        """The line that a check of the code named by its words only."""
        if error.get('text') and not error['line']:
            # It is printed as one line, however many it is written over.
            lines, words = [''.join(line.split()) for line in self.lines(error['file'])], ''.join(error['text'].split())
            error['line'] = next((number for number, line in enumerate(lines, 1) if line and words.startswith(line) and ''.join(lines[number - 1:number + 11]).startswith(words)), 0)

    def test(self, error):
        """Every name of the test that failed, and the file and line it begins on."""
        # A crash is printed without its test.
        printed, (file, at) = error.get('test', ''), (error.get('at') or f'{(error["file"] or "").rsplit("/", 1)[-1]}:{error["line"]}').rsplit(':', 1)
        path = next((path for path in self.paths if path.rsplit('/', 1)[-1] == file), None)
        names, begins = {file.removesuffix('.swift'), *([printed.strip('"')] if printed.startswith('"') else re.findall(r'\w+', printed))}, 0
        lines = self.lines(path) if path else []
        for number in range(min(int(at), len(lines)), 0, -1):
            # The nearest above that is a test. A helper between them is passed over.
            if (found := re.search(r'\bfunc `?(\w+)', lines[number - 1])) and re.search(r'@Test\b|\bfunc test', '\n'.join(lines[max(0, number - 4):number])):
                names.add(found[1])
                begins = number
                break
        return names, (path, begins)

    def is_known(self, error, known):
        """Whether one line of the list is true of this fault in every part."""
        names, places = self.test(error)[0], [error.get('at', ''), f'{(error["file"] or "").rsplit("/", 1)[-1]}:{error["line"]}']
        def fits(part):
            if found := re.fullmatch(r'(\S+\.swift):(\d+(?:[/,]\d+)*)', part):
                return any(f'{found[1].rsplit("/", 1)[-1]}:{line}' in places for line in re.split('[/,]', found[2]))
            if part.endswith('.swift'):
                return part.rsplit('/', 1)[-1] in [place.rsplit(':', 1)[0] for place in places]
            return all(name in names for name in part.split('/'))
        return any(all(map(fits, parts)) for parts in known)

    def of_a_test(self, error, known):
        """Whoever wrote the line that is at fault, or the test. Nil for one the base is known to have. That somebody asked for the test says nothing."""
        self.find(error)
        whose = self.writers(error['file'], error['line'])
        if not whose and self.is_known(error, known):
            return None
        return whose or self.writers(*self.test(error)[1])

    def asked(self, error):
        names = self.test(error)[0]
        return [entry['branch'] for entry in self.batch['joined'] if any(names & {word.rstrip('()'), word.rstrip('()').rsplit('/', 1)[-1]} for words in entry['tests'].values() for word in words)]

    def whose(self, error):
        branches = [entry['branch'] for entry in self.batch['joined']]
        if not error['file']:
            return []
        whose = self.writers(error['file'], error['line'])
        # A note quotes a whole signature, and everybody changed something called `at` or `for`: of a note, only the name before
        # the bracket, and only where the error itself names nothing that anybody else changed.
        others = self.changers(re.findall(r"'([^']+)'", error['says'])) - set(whose) or self.changers(re.findall(r"'([^'(]+)[^']*'", error['more']))
        whose += [branch for branch in branches if branch not in whose and branch in others]
        return whose or [entry['branch'] for entry in self.batch['joined'] if error['file'] in changed(self.where, self.batch['base'], entry['commit'])]


def told(error):
    return (f'{error["file"]}:{error["line"]} ' if error['file'] else '') + error['says']


def titles(where, commit):
    """The titles that each suite and test of the tests is printed by, by its name. Read once, because it is slow."""
    found, last = {}, ('', 0, '')
    lines = git(where, 'grep', '--threads=1', '-n', '-E', r'@(Suite|Test)\("|^ *([a-z@]+ )*(struct|class|enum|actor|func) ', commit, '--', 'Tests/*.swift', 'AppsTests/*.swift', check=False).stdout
    for line in lines.splitlines():
        _, path, number, text = line.split(':', 3)
        if title := re.search(r'@(?:Suite|Test)\("([^"]+)"', text):
            last = path, int(number), title[1]
        if name := re.search(r'\b(?:struct|class|enum|actor|func) `?(\w+)', text):
            if last[0] == path and int(number) - last[1] <= 4:
                found.setdefault(name[1], set()).add(last[2])
                last = ('', 0, '')
    return found


def unseen(called, words, text):
    """The tests that somebody asked for and no log names. A test is printed by its title, where it has one."""
    names = {word: word.rstrip('()').rsplit('/', 1)[-1] for word in words}
    return [word for word, name in names.items() if not any(title in text for title in [name, *called.get(name, ())])]


def known_faults(file):
    """The lines of such a list, as they are."""
    lines = [line.strip() for line in Path(file).read_text().splitlines() if line.strip() and not line.strip().startswith('#')]
    for line in lines:
        if not all(part.strip() for part in line.partition(' # ')):
            raise Stop(f'{file}: "{line}" is not a test or a place, then " # " and the reason')
    return lines


def result(queue, number, logs, is_test=False, known=()):
    with queue.lock('joining'):
        return read_of(queue, number, logs, is_test, known)


def read_of(queue, number, logs, is_test, known):
    batch = queue.read(queue.home / 'batches' / f'{number}.json')
    if not batch:
        raise Stop(f'there is no batch {number}')
    where, name = place(queue), batch['name']
    # One that is stuck can be read again, with more on the list or after a mend of this tool.
    if batch.get('stuck at', batch['state']) != ('to test' if is_test else 'to compile'):
        raise Stop(f'{name} is not {"to test" if is_test else "to compile"}: {batch["state"]}')
    if known:
        batch['known'] = list(dict.fromkeys([*batch.get('known', []), *known]))
    texts = {str(log): Path(log).read_text(errors='replace') for log in logs}
    files = set(git(where, 'ls-tree', '-r', '--name-only', batch['commit']).splitlines())
    found = list({told(error): error for text in texts.values() for error in errors(text, files)}.values())
    unclear = [log for log, text in texts.items() if BADLY.search(text) or not WELL.search(text)]
    if not found and unclear:
        raise Stop(f'{", ".join(unclear)}: no error that I can read, and no word that all went well. Look at it, and at whether it ended')
    if is_test and not all(RAN.search(text) or errors(text, files) for text in texts.values()):
        raise Stop('a log in which no test ran')
    if found and (after := failed(queue, batch, where, found, '\n'.join(texts.values()) if is_test else None)):
        return after
    batch.pop('stuck at', None)
    if is_test:
        everything, called = '\n'.join(texts.values()), titles(where, batch['commit'])
        for entry in batch['joined']:
            missing = unseen(called, [word for kind in KINDS for word in entry['tests'][kind]], everything)
            untested = f', and did not run: {" ".join(missing)}' if missing else ''
            queue.finish(entry, 'passed', batch=name, says=f'passed in batch {number}{untested}', untested=missing)
            queue.log(f'{entry["branch"]} {entry["commit"][:9]} passed in batch {number}{untested}')
        batch['state'] = 'passed'
    else:
        batch['state'] = 'to test' if any(batch['tests'].values()) else 'passed'
        for entry in batch['joined']:
            has_tests = any(entry['tests'].values())
            says = f'compiles in batch {number}' + (', its tests are next' if has_tests else ', and its tests passed before' if entry.get('tested') else ', and asked for no tests')
            queue.finish(entry, 'passed' if entry.get('tested') and not has_tests else 'compiles', batch=name, says=says)
            queue.log(f'{entry["branch"]} {entry["commit"][:9]} {says}')
    queue.keep(batch)
    queue.log(f'{name} {batch["commit"][:9]}: {batch["state"]}' + (f'. {len(batch["excused"])} faults were known in the base' if is_test and batch.get('excused') else '')
              + (f'. {len(batch["nobodys"])} were nobody\'s' if batch.get('nobodys') else ''))
    return batch


def failed(queue, batch, where, found, tested):
    """The batch as it goes on without those at fault, or as it is stuck. Nil where the base is known to have all of it."""
    blame, number = Blame(where, batch), batch['number']
    known = [line.partition(' # ')[0].split() for line in batch.get('known', [])]
    theirs, nobodys, excused = {}, [], []
    for error in found:
        whose = blame.whose(error) if tested is None else blame.of_a_test(error, known)
        if whose is None:
            excused.append(told(error))
            continue
        if tested is None and len(whose) > SURE:
            nobodys.append(f'not sure whose of {", ".join(whose)}: {told(error)}')
            continue
        for branch in whose:
            theirs.setdefault(branch, []).append({'file': error['file'], 'line': error['line'], 'says': error['says'], 'with': [other for other in whose if other != branch]})
        if not whose:
            asked = '' if tested is None else ' and '.join(blame.asked(error))
            nobodys.append(f'nobody\'s, because nobody in it wrote it: {told(error)}' + (f' (asked for by {asked})' if asked else ''))
    if tested is not None:
        batch['excused'] = list(dict.fromkeys([*batch.get('excused', []), *excused]))
        for error in excused:
            queue.log(f'{batch["name"]}, known in the base: {error}')
    for error in nobodys:
        queue.log(f'{batch["name"]}, for the lead, {error}')
    if not theirs and not nobodys:
        return None
    if not theirs:
        batch.update({'stuck at': batch.get('stuck at', batch['state']), 'state': 'stuck: ' + '; '.join(nobodys)})
        queue.keep(batch)
        queue.log(f'{batch["name"]} is stuck. Find whose it is, then: queue.py drop {number} --without <branch>. The base may also be broken by itself, or it is the join'
                  + ('' if tested is None else '. If the base has it, put it on the --known list and read the same logs again'))
        return batch
    batch.pop('stuck at', None)
    if nobodys:
        batch['nobodys'] = list(dict.fromkeys([*batch.get('nobodys', []), *nobodys]))
    for entry in batch['joined']:
        if mine := theirs.get(entry['branch']):
            queue.finish(entry, 'failed', batch=batch['name'], errors=mine, says=told(mine[0]) + (f', and {len(mine) - 1} more' if len(mine) > 1 else ''))
            queue.log(f'{entry["branch"]} {entry["commit"][:9]} failed in batch {number}: ' + '; '.join(told(error) for error in mine[:3])
                      + (f'; and {len(mine) - 3} more in done/{queue.name(entry["branch"])}' if len(mine) > 3 else ''))
    rest = [entry for entry in batch['joined'] if entry['branch'] not in theirs]
    if not rest:
        batch.update(state='nobody left', joined=[])
        queue.keep(batch)
        return batch
    if tested is not None:
        # What passed is not run again. Only what no log named is still to be run.
        called = titles(where, batch['commit'])
        rest = [{**entry, 'tested': True, 'tests': {kind: unseen(called, entry['tests'][kind], tested) for kind in KINDS}} for entry in rest]
    turn = batch['round'] + 1
    name = f'claude/batch-{number}-{turn}'
    joined, clashes, commit = join(queue, rest, name, batch['base'])
    # One that stood on another's lines cannot be joined without them.
    for clash in clashes:
        put_aside(queue, *clash, name)
    batch.update(round=turn, name=name, commit=commit, joined=joined, tests=asked_for(joined), state='to compile' if joined else 'nobody left')
    if joined:
        push(queue, batch)
        queue.log(f'{name} {commit[:9]} is to be compiled again, without {", ".join(theirs)}')
    else:
        queue.keep(batch)
    return batch


# Compiling on this Mac

def steps(settings, batch, testing):
    """{name: command} for this batch, with the tests that its branches asked for."""
    products = os.path.expanduser(settings['products'])
    given = settings['commands'].get('test' if testing else 'compile')
    if given is not None:
        fill = {**{name: settings[name] for name in ('building', 'scratch')}, 'products': products, 'commit': batch['commit']}
        return {name: [part.format(**fill, tests='|'.join(batch['tests'].get(name, []))) for part in command]
                for name, command in given.items() if not testing or batch['tests'].get(name)}

    def xcode(kind, scheme, destination, action):
        return ['xcodebuild', action, '-project', 'Ironroad.xcodeproj', '-scheme', scheme, '-configuration', 'Debug', '-destination', destination,
                # Two at once in one folder wait for each other or fail.
                '-jobs', str(settings['jobs'][kind]), '-derivedDataPath', f'{products}/{kind}', '-clonedSourcePackagesDirPath', f'{settings["scratch"]}/packages-{kind}',
                '-packageCachePath', settings['packages'], '-disableAutomaticPackageResolution', '-onlyUsePackageVersionsFromResolvedFile',
                # Xcode's own "Continue building after errors", so that one compile finds them all.
                '-IDEBuildingContinueBuildingAfterErrors=YES', 'COMPILER_INDEX_STORE_ENABLE=NO', 'ONLY_ACTIVE_ARCH=YES', 'ARCHS=arm64']

    package = ['--scratch-path', f'{settings["scratch"]}/spm', '--cache-path', f'{settings["scratch"]}/cache', '--jobs', str(settings['jobs']['package'])]
    if not testing:
        return {'package': ['swift', 'build', '--build-tests', *package],
                'iphone': xcode('iphone', 'Ironroad', 'generic/platform=iOS Simulator', 'build-for-testing'),
                'watch': xcode('watch', 'IronroadWatch', 'generic/platform=watchOS Simulator', 'build-for-testing')}
    asked = batch['tests']
    found = {'package': ['./scripts/test.sh', *package, '--filter', '|'.join(asked['package'])]} if asked['package'] else {}
    for kind, scheme, system, bundle in (('iphone', 'Ironroad', 'iOS', 'IronroadTests'), ('watch', 'IronroadWatch', 'watchOS', 'IronroadWatchTests')):
        if asked[kind]:
            only = [f'-only-testing:{word if "/" in word else f"{bundle}/{word}"}' for word in asked[kind]]
            found[kind] = [*xcode(kind, scheme, f'platform={system} Simulator,name={settings["simulators"][kind][0]}', 'test-without-building'),
                           '-collect-test-diagnostics', 'never', '-parallel-testing-enabled', 'NO', *only]
    return found


class Builder:
    def __init__(self, queue):
        self.queue, self.settings, self.running = queue, queue.settings, []
        self.where, self.scratch = Path(self.settings['building']), Path(self.settings['scratch'])
        self.products = Path(self.settings['products']).expanduser()

    def releasing(self):
        return self.queue.releasing()

    @contextlib.contextmanager
    def turn(self):
        """This Mac's line of builders, for as long as some still build by themselves."""
        tool = self.settings['turn'] and self.queue.home / self.settings['turn']
        if not tool or not tool.exists():
            yield
            return
        subprocess.run([sys.executable, tool, 'take', 'build-queue'], check=True, stdout=subprocess.DEVNULL)
        try:
            yield
        finally:
            subprocess.run([sys.executable, tool, 'drop', 'build-queue'], stdout=subprocess.DEVNULL)

    def ready(self, batch):
        if not self.where.exists():
            git(self.settings['repository'], 'worktree', 'add', '-q', '--detach', self.where, batch['commit'])
        git(self.where, 'checkout', '-q', '-f', '--detach', batch['commit'])
        if self.settings['fresh'] and batch['state'] == 'to compile' or batch.pop('afresh', False):
            for folder in (self.products, self.scratch / 'spm'):
                shutil.rmtree(folder, ignore_errors=True)
        self.products.mkdir(parents=True, exist_ok=True), self.scratch.mkdir(parents=True, exist_ok=True)
        if shutil.disk_usage(self.products).free < self.settings['free gigabytes'] * 1e9:
            raise Stop(f'less than {self.settings["free gigabytes"]} GB is free for {self.products}')

    def carry_out(self, batch):
        """{name: its log}, and the names of what the batch's minutes did not reach."""
        testing = batch['state'] == 'to test'
        todo, logs = steps(self.settings, batch, testing), {}
        for group in [list(todo)] if self.settings['side by side'] else [[name] for name in todo]:
            if batch.get('seconds', 0) >= self.settings['minutes'] * 60:
                return logs, [name for name in todo if name not in logs]
            with self.turn():
                began, spent = time.time(), batch.get('seconds', 0)
                try:
                    for name in group:
                        logs[name] = self.scratch / f'{batch["name"].split("/")[-1]}-{"test" if testing else "compile"}-{name}.log'
                        with open(logs[name], 'w') as out:
                            self.running.append(subprocess.Popen(
                                ['nice', '-n', '19', *todo[name]] if self.settings['low'] else todo[name], cwd=self.where, stdin=subprocess.DEVNULL, stdout=out,
                                stderr=subprocess.STDOUT, start_new_session=True, env={**os.environ, 'SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH': '4'}))
                    while any(process.poll() is None for process in self.running):
                        if self.releasing():
                            raise Stop(f'a release began, so {batch["name"]} has stopped. The next `run` goes on with it')
                        if spent + time.time() - began > self.settings['minutes'] * 60:
                            over = [name for name, process in zip(group, self.running) if process.poll() is None]
                            for name in over:
                                logs.pop(name)
                            return logs, [name for name in todo if name not in logs]
                        time.sleep(0.2)
                finally:
                    self.stop()
                    batch['seconds'] = spent + time.time() - began
                    self.queue.keep(batch)
        return logs, []

    def stop(self):
        for process in self.running:
            if process.poll() is None:
                os.killpg(process.pid, signal.SIGTERM)
                try:
                    process.wait(20)
                except subprocess.TimeoutExpired:
                    os.killpg(process.pid, signal.SIGKILL)
        self.running = []

    @contextlib.contextmanager
    def simulators(self, batch):
        """Its own, by their names, and off again afterwards."""
        mine = [] if 'test' in self.settings['commands'] else [self.settings['simulators'][kind] for kind in ('iphone', 'watch') if batch['tests'][kind]]
        there = subprocess.run(['xcrun', 'simctl', 'list', 'devices'], capture_output=True, text=True).stdout if mine else ''
        for name, model, system in mine:
            if f'{name} (' not in there:
                subprocess.run(['xcrun', 'simctl', 'create', name, model, system], check=True, stdout=subprocess.DEVNULL)
        try:
            yield
        finally:
            for name, _, _ in mine:
                subprocess.run(['xcrun', 'simctl', 'shutdown', name], capture_output=True)


CRASHED = re.compile(r'unexpected signal|Restarting after unexpected exit|Crash: ')


def run(queue):
    builder, here = Builder(queue), platform.node()
    if builder.releasing():
        raise Stop('a release is on this Mac')
    going = ('to compile', 'to test')
    # One that it was stopped in goes first. Another Mac's are not its own.
    batch = next((batch for batch in queue.batches() if batch['state'] in going and batch.get('by') == here), None) or make(queue, here)
    while batch and batch['state'] in going:
        testing = batch['state'] == 'to test'
        if testing and not steps(queue.settings, batch, True):
            return hand_on(queue, batch, [])
        builder.ready(batch)
        with builder.simulators(batch) if testing else contextlib.nullcontext():
            logs, missed = builder.carry_out(batch)
        texts = {name: log.read_text(errors='replace') for name, log in logs.items()}
        if missed:
            queue.log(f'{batch["name"]} has had its {queue.settings["minutes"]} minutes, without {", ".join(missed)}')
        if testing and not queue.settings['fresh'] and not batch.get('crashed') and not missed and any(CRASHED.search(text) for text in texts.values()):
            batch.update(state='to compile', crashed=True, afresh=True)
            queue.keep(batch)
            queue.log(f'{batch["name"]} crashed in a test. That may be the lasting build folder, so it is compiled from nothing')
            continue
        files = set(git(builder.where, 'ls-files').splitlines())
        if missed and not any(errors(text, files) for text in texts.values()):
            return hand_on(queue, batch, missed)
        batch = result(queue, batch['number'], list(logs.values()), testing)
    return batch


def hand_on(queue, batch, missed):
    """What a batch had no time for goes into the next, once. After that it is only told. No Mac can run a journey here yet, so those are only told."""
    compiled = batch['state'] == 'to test'
    for entry in batch['joined']:
        left = {kind: words if not compiled or kind in missed else [] for kind, words in entry['tests'].items()}
        untested = [word for kind, words in entry['tests'].items() if words and (kind in missed or kind == 'journeys' or not compiled) for word in words]
        path = queue.home / 'waiting' / queue.name(entry['branch'])
        with queue.lock():
            goes_on = not entry.get('again') and (not compiled or any(left.values())) and not path.exists()
            if goes_on:
                queue.write(path, {'branch': entry['branch'], 'commit': entry['commit'], 'tests': left, 'since': datetime.datetime.now().isoformat(), 'again': True})
        says = (f'compiles in batch {batch["number"]}' if compiled else f'was not compiled in batch {batch["number"]}') + (f', and did not run: {" ".join(untested)}' if untested else '')
        queue.finish(entry, 'untested' if untested or not compiled else 'passed', batch=batch['name'], says=says, untested=untested)
        queue.log(f'{entry["branch"]} {entry["commit"][:9]} {says}' + ('. It is in the next one' if goes_on else ''))
    batch['state'] = 'out of time' if missed else 'untested'
    queue.keep(batch)
    return batch


def status(queue):
    waiting = queue.waiting()
    print(f'{len(waiting)} waiting' + ':' * bool(waiting))
    for entry in waiting:
        asked = '; '.join(f'{kind} {" ".join(entry["tests"][kind])}' for kind in KINDS if entry['tests'][kind])
        print(f'  {entry["branch"]} {entry["commit"][:9]}, since {entry["since"][11:16]}: {asked or "no tests asked for"}')
    for batch in queue.batches():
        if batch['state'] not in OVER:
            print(f'{batch["name"]} {batch["commit"][:9]}, {batch["state"]}: {", ".join(entry["branch"] for entry in batch["joined"])}')
            if batch['state'] == 'to test':
                print(''.join(f'  {kind}: {"|".join(words)}\n' for kind, words in batch['tests'].items() if words), end='')
    done = [queue.read(file) for file in sorted((queue.home / 'done').glob('[!.]*.json'))]
    for entry in done:
        # What became of an older one no longer matters once a newer waits.
        if entry['state'] in ('failed', 'clash') and entry['branch'] not in [other['branch'] for other in waiting]:
            print(f'{entry["state"]}: {entry["branch"]} {entry["commit"][:9]}')
            print(''.join(f'  {told(error)}{" (with " + ", ".join(error["with"]) + ")" if error["with"] else ""}\n' for error in entry.get('errors', []))
                  or f'  {entry["says"]}\n', end='')
        if entry['state'] == 'untested':
            print(f'untested: {entry["branch"]} {entry["says"]}')
    today = sum(batch.get('seconds', 0) for batch in queue.batches() if batch['made'][:10] == now()[:10])
    if today:
        print(f'{today / 60:.0f} minutes of compiling and testing by `run` today, in all batches together')
    for state in ('compiles', 'passed'):
        if branches := [entry['branch'] for entry in done if entry['state'] == state]:
            print(f'{state}: {", ".join(branches)}')


def main(arguments):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    verbs = parser.add_subparsers(dest='verb', required=True)
    handing = verbs.add_parser('submit')
    for kind in KINDS:
        handing.add_argument(f'--{kind}', action='append', default=[])
    verbs.add_parser('status')
    verbs.add_parser('batch')
    verbs.add_parser('again').add_argument('branches', nargs='+')
    dropping = verbs.add_parser('drop')
    dropping.add_argument('number', type=int)
    dropping.add_argument('--without', nargs='+', default=[])
    verbs.add_parser('run')
    telling = verbs.add_parser('result')
    telling.add_argument('number', type=int)
    telling.add_argument('logs', nargs='+')
    telling.add_argument('--tests', action='store_true')
    telling.add_argument('--known')
    asked = parser.parse_args(arguments)
    queue = Queue()
    if queue.releasing() and asked.verb in ('batch', 'result', 'drop') and platform.system() == 'Darwin' and 'IRONROAD_QUEUE_BEHIND' not in os.environ:
        # A release has this Mac to itself: this and all it starts are only given what is left over.
        os.execvpe('taskpolicy', ['taskpolicy', '-b', sys.executable, *sys.argv], {**os.environ, 'IRONROAD_QUEUE_BEHIND': 'yes'})
    if asked.verb == 'submit':
        submit(queue, Path.cwd(), {kind: getattr(asked, kind) for kind in KINDS})
    elif asked.verb == 'again':
        again(queue, asked.branches)
    elif asked.verb == 'drop':
        drop(queue, asked.number, asked.without)
    elif asked.verb == 'batch':
        make(queue)
    elif asked.verb == 'result':
        if asked.known and not asked.tests:
            raise Stop('--known goes with --tests')
        result(queue, asked.number, asked.logs, asked.tests, known_faults(asked.known) if asked.known else ())
    elif asked.verb == 'run':
        with queue.lock(f'builder-{platform.node()}', waits=False):
            run(queue)
    else:
        status(queue)


if __name__ == '__main__':
    try:
        main(sys.argv[1:])
    except Stop as stop:
        sys.exit(f'queue: {stop}')
