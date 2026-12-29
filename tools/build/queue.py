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
  queue.py take <commit> [--on <commit>] [--joined-by <branch> ...]
        A commit that somebody joined by reading, as the next batch. Whoever waited and is wholly in it leaves the queue, and
        their tests go with it. Nobody is taken out of such a batch: its faults are named, mended on top of it, and the mended
        commit is taken the same way. --on is what it stands on, and --joined-by names those who wrote lines of their own in joining.
  queue.py result <n> <log> [<log> ...] --minutes <m> [--tests [--known <file>]]
        Reads what the builder's compile printed, or with --tests what its tests did. Each error goes to the branch that brought
        it. Those branches are taken out and the rest is pushed as claude/batch-<n>-2, to be compiled once more. --minutes is
        how long the builder took, which counts as those of `run` do.
        A test's fault that nobody in the batch wrote is told as nobody's, for the lead, and sends nobody back. --known is the
        list of those that the base had already, one to a line and each with its reason:
          LiveRunTests.swift:680/683/686 # the practice clock, mended in deea421a8
          TrainServiceTests twoToday # a plan at midnight
          HouseNumberCommaScanTests.swift:331 TrainRunFinish.swift # only this file of all that the check names
        Everything before the # must be true of a fault, so a line excuses no other line of its test. One that a branch in the
        batch wrote is that branch's all the same. The list stays with the batch: add to it and read the same logs again.
  queue.py run
        All of that by itself, on the Mac it is started on: joins, compiles, blames, compiles again, runs the tests asked for.
        One at a time, and never beside a release. A batch has 25 minutes of compiling and testing in all, and two compiles: of the whole, and once more after the mends.
        What has not run by then is said, and waits for the next. ~/.claude/hooks/test-budget.py holds beside it: this is no way round.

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
    # Of one batch, in all its rounds together: 25 minutes, one compile of the whole and one more after the mends. What has not run by then is said.
    'minutes': 25, 'compiles': 2, 'free gigabytes': 15,
    'simulators': {'iphone': ['build-queue iPhone', 'iPhone 17 Pro', 'com.apple.CoreSimulator.SimRuntime.iOS-27-2'],
                   'watch': ['build-queue Watch', 'Apple Watch Series 11 (46mm)', 'com.apple.CoreSimulator.SimRuntime.watchOS-27-0']},
    # In place of those in `steps`: {"compile": {"app": ["compile.sh", "{commit}"]}, "test": {"package": ["test.sh", "{tests}"]}}.
    'commands': {},
    # {branch: why} of those that wait on, newer commits of them too. The why is a branch where that one carries it.
    'hold': {},
    # [[file, branch, branch]]: where these two clash in this file, the second is right.
    'sides': [],
}
BY = {'GIT_AUTHOR_NAME': 'Claude', 'GIT_AUTHOR_EMAIL': 'noreply@anthropic.com', 'GIT_COMMITTER_NAME': 'Claude', 'GIT_COMMITTER_EMAIL': 'noreply@anthropic.com'}
SIGNED = '\n\nCo-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>'
RELEASES, TREE, PROJECT = 'Apps/Shared/releases.json', 'docs/roadmap/tech-tree.json', 'Ironroad.xcodeproj/'


# Nothing is left to do for a batch in one of these.
OVER = ('passed', 'nobody left', 'untested', 'out of time', 'dropped')


class Stop(Exception):
    """Something that whoever typed the command can put right."""


class BaseUnknown(Stop):
    """Nobody has compiled the base by itself, and an error may be its own."""


def git(where, *arguments, check=True, text=True, given=None, index=None):
    done = subprocess.run(['git', '-C', str(where), *arguments], capture_output=True, text=text, input=given, env={**os.environ, **BY, **({'GIT_INDEX_FILE': str(index)} if index else {})})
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

    def give_way(self):
        """While a release has this Mac, this and all it starts get only what is left over, as `taskpolicy -b` does it."""
        if platform.system() == 'Darwin' and self.releasing():
            os.setpriority(4, 0, 0x1000)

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
    if branch == queue.settings['base']:
        raise Stop(f'{branch} is what the next batch stands on. That it is pushed is enough')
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
    new = {name: found for side in (yours, mine) for name, found in side.items() if name not in old}
    # The words over a step are the branch's that handed it on, and may differ.
    def code(found):
        return re.sub(r'^ *//.*\n', '', found[0], flags=re.M)
    if any(name in mine and name in yours and code(mine[name]) != code(yours[name]) for name in new) or len({int(found[2]) for found in new.values()}) < len(new):
        return None
    joined = merged(*(step.sub(lambda found: '' if found[1] in new else found[0], side) for side in sides))
    if joined is None:
        return None
    for found in sorted(new.values(), key=lambda found: int(found[2])):
        before = [there for there in step.finditer(joined) if int(there[2]) < int(found[2])]
        if not before:
            return None
        joined = joined[:before[-1].end()] + found[0] + joined[before[-1].end():]
    return re.sub(r'^( {8}"v\d+[^"]*"),(\n {4}\])', r'\1\2', joined, flags=re.M)


# How many routes a player has, which two branches that each add one both write as the same number.
COUNTS = {
    'Tests/IronroadServerTests/PlayerRouteAccessTests.swift': re.compile(r'(?<=\broutes\.count == )\d+'),
    'Tests/IronroadServerTests/WatchKeyRouteTests.swift': re.compile(r'(?<=\bplayerRoutes\.count == )\d+'),
}


def merged(fork, ours, theirs, *how):
    """Three texts joined line by line. Nil where they clash."""
    with tempfile.TemporaryDirectory() as folder:
        files = [Path(folder) / name for name in ('fork', 'ours', 'theirs')]
        for file, side in zip(files, (fork, ours, theirs)):
            file.write_text(side)
        done = git(folder, 'merge-file', '-p', *how, files[1], files[0], files[2], check=False)
    return None if done.returncode else done.stdout


def counted(forks, ours, theirs, joined, count):
    """What both sides added, together. Where there is more than one fork, the last of them has the most in common."""
    was, one, two = (int((count.search(side) or [0])[0]) for side in (max(forks, key=lambda text: int((count.search(text) or [0])[0])), ours, theirs))
    if 0 in (was, one, two) or was in (one, two):
        return None
    both = str(one + two - was)
    return count.sub(both, joined) if joined else merged(*(count.sub(both, side) for side in (forks[0], ours, theirs)))


def text_of(where, commit, path):
    shown = git(where, 'show', f'{commit}:{path}', check=False)
    return None if shown.returncode else shown.stdout


def by_rule(where, ours, entry, tree_of_both, unmerged, held, sides):
    """{path: its text} of the files that clash every time. The project is made again from the whole when everything is in."""
    theirs, made = entry['commit'], {}
    forks = git(where, 'merge-base', '--all', ours, theirs).splitlines()

    def all_of(path):
        return [text_of(where, commit, path) for commit in (forks[0], ours, theirs)]
    for path in (RELEASES, TREE):
        texts = all_of(path)
        if None in texts or len(set(texts)) < 3:
            continue
        joined = releases(*texts) if path == RELEASES else tree(*texts, entry['branch'], merge_tool(where, ours))
        made[path] = json.dumps(joined, ensure_ascii=False, indent=2) + '\n'
    for path, count in COUNTS.items():
        texts = all_of(path)
        if None not in texts:
            made[path] = counted([text for fork in forks if (text := text_of(where, fork, path))], *texts[1:], None if path in unmerged else text_of(where, tree_of_both, path), count)
    for path in unmerged:
        if path in STEPS and None not in (texts := all_of(path)):
            made[path] = database_steps(*texts, STEPS[path])
        if path.startswith(PROJECT):
            made[path] = text_of(where, ours, path)
        for file, loser, winner in sides:
            if path == file and entry['branch'] in (loser, winner) and {loser, winner} <= {entry['branch'], *held}:
                made[path] = merged(*all_of(path), '--theirs' if entry['branch'] == winner else '--ours')
    return {path: text for path, text in made.items() if text is not None}


@functools.lru_cache
def merge_tool(where, commit):
    with tempfile.TemporaryDirectory() as folder:
        file = Path(folder) / 'merge_graph.py'
        file.write_text(text_of(where, commit, 'tools/roadmap/merge_graph.py'))
        spec = importlib.util.spec_from_file_location('merge_graph', file)
        tool = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(tool)
    return tool


@functools.lru_cache(None)
def changed(where, base, commit):
    return frozenset(git(where, 'diff', '--name-only', f'{base}...{commit}').splitlines())


def place(queue):
    where = Path(queue.settings['worktree'])
    if not where.exists():
        print(f'Making {where}, once', flush=True)
        git(queue.settings['repository'], 'worktree', 'add', '-q', '--detach', where)
    return where


def paper(where, ours, theirs):
    """The tree of both, made without a folder, and the files in which they clash."""
    done = git(where, 'merge-tree', '--write-tree', '--name-only', '--no-messages', '-z', ours, theirs, check=False)
    if done.returncode not in (0, 1):
        raise Stop(f'{theirs[:9]}: {(done.stderr or done.stdout).strip()}')
    tree, *files = [part for part in done.stdout.split('\0') if part]
    return tree, files


def with_files(where, tree, made):
    """The same tree with these texts in it."""
    if not made:
        return tree
    with tempfile.TemporaryDirectory() as folder:
        index = Path(folder) / 'index'
        git(where, 'read-tree', tree, index=index)
        for path, text in made.items():
            mode = (git(where, 'ls-tree', tree, '--', path) or '100644').split()[0]
            blob = git(where, 'hash-object', '-w', '--stdin', given=text)
            git(where, 'update-index', '--add', '--cacheinfo', f'{mode},{blob},{path}', index=index)
        return git(where, 'write-tree', index=index)


def holds(where, base, entries):
    """{branch: {another whose work it stands on: whether it has all of it, or an older part}}"""
    own = {entry['branch']: set(git(where, 'rev-list', f'{base}..{entry["commit"]}').splitlines()) for entry in entries}
    line = {entry['branch']: set(git(where, 'rev-list', '--first-parent', f'{base}..{entry["commit"]}').splitlines()) for entry in entries}
    found = {entry['branch']: {} for entry in entries}
    for one in entries:
        for other in entries:
            a, b = one['branch'], other['branch']
            if a == b or one['commit'] == other['commit'] or one['commit'] in own[b]:
                continue
            if other['commit'] in own[a]:
                found[a][b] = True
            # A part of the other's own line that it took over. Where each has some of the other's, neither stands on the other.
            elif line[b] & own[a] and not line[a] & own[b]:
                found[a][b] = False
    return found


def in_order(entries, holding):
    """As they came, but each after those it stands on."""
    by_name, ordered = {entry['branch']: entry for entry in entries}, {}

    def put(entry):
        if entry['branch'] not in ordered:
            ordered[entry['branch']] = None
            for other in entries:
                if other['branch'] in holding[entry['branch']]:
                    put(other)
            # Again, so that it comes after them.
            del ordered[entry['branch']]
            ordered[entry['branch']] = entry
    for entry in entries:
        put(entry)
    return [by_name[branch] for branch in ordered]


def kept_out(entry, holding, out):
    """Who is left out whose work this one stands on. All of a clash may come in through one that has settled it, but no older part of it, and nothing that failed."""
    return [branch for branch, is_whole in holding.get(entry['branch'], {}).items() if branch in out and not (is_whole and out[branch] == 'clash' or out[branch] == entry['branch'])]


def join(queue, entries, name, base, out=(), told=False):
    """One commit of them all, one after another, who clashes, and who has to wait for another that is out. Nothing is on a disk until the project is made."""
    where, joined, clashes, waits, out = queue.settings['repository'], [], [], [], dict(out)
    gone = [{'branch': branch, 'commit': commit} for branch, (commit, _) in out.items()]
    out, head = {branch: state for branch, (_, state) in out.items()}, base
    names = {entry['branch'] for entry in entries}
    holding = holds(where, base, [*entries, *(entry for entry in gone if entry['branch'] not in names)])
    for entry in in_order(entries, holding):
        branch, commit = entry['branch'], entry['commit']
        if missing := kept_out(entry, holding, out):
            waits.append((entry, missing))
            out[branch] = 'waits'
            continue
        if not git(where, 'merge-base', '--is-ancestor', commit, head, check=False).returncode:
            joined.append(entry)
            continue
        tree, unmerged = paper(where, head, commit)
        made = by_rule(where, head, entry, tree, unmerged, [other['branch'] for other in joined], queue.settings['sides'])
        if files := [path for path in unmerged if path not in made]:
            clashes.append((entry, files, with_whom(where, base, entry, files, joined)))
            out[branch] = 'clash'
            if told:
                print(f'  {branch} clashes', flush=True)
            continue
        head = git(where, 'commit-tree', with_files(where, tree, made), '-p', head, '-p', commit, '-m', f'Join {branch} ({commit[:9]}) for {name}{SIGNED}')
        joined.append(entry)
        if told:
            print(f'  {branch} joins', flush=True)
    # One that clashed may have come in whole with another that had settled it.
    late = [clash[0] for clash in clashes if not git(where, 'merge-base', '--is-ancestor', clash[0]['commit'], head, check=False).returncode]
    return joined + late, [clash for clash in clashes if clash[0] not in late], waits, head


def with_whom(where, base, entry, files, joined):
    """Those it clashes with when only the two are joined. With none, it is the base, or several together."""
    near = [other for other in joined if changed(where, base, other['commit']) & set(files)]
    if set(paper(where, base, entry['commit'])[1]) & set(files):
        return []
    return [other['branch'] for other in near if set(paper(where, other['commit'], entry['commit'])[1]) & set(files)] or [other['branch'] for other in near]


def project(queue, commit, name):
    """The project, made again from all the files there are now."""
    where = place(queue)
    git(where, 'reset', '-q', '--hard'), git(where, 'checkout', '-q', '--detach', commit)
    script = where / 'scripts/regenerate-project.sh'
    if script.exists():
        made = subprocess.run([script], cwd=where, capture_output=True, text=True)
        if made.returncode:
            raise Stop(f'the project could not be made again: {(made.stderr or made.stdout).strip()}')
        if git(where, 'status', '--porcelain', '--', PROJECT):
            git(where, 'add', '--', PROJECT)
            git(where, 'commit', '-q', '-m', f'The project, made again for {name}{SIGNED}')
    return git(where, 'rev-parse', 'HEAD')


def asked_for(entries):
    return {kind: list(dict.fromkeys(word for entry in entries for word in entry['tests'][kind])) for kind in KINDS}


def clash_line(entry, files, others, on):
    return f'{entry["branch"]} clashes in {", ".join(files)} with {" and ".join(others) or on}'


def put_aside(queue, entry, files, others, name, on):
    line = clash_line(entry, files, others, on)
    queue.finish(entry, 'clash', batch=name, files=files, others=others, says=line)
    queue.log(f'{line}. Put aside: join {" and ".join(others) or on}, push and hand it in again')


def newest(queue, branch):
    where, remote = queue.settings['repository'], queue.settings['remote']
    commit = git(where, 'ls-remote', remote, f'refs/heads/{branch}').split('\t')[0]
    if not commit:
        raise Stop(f'{remote} has no {branch}')
    if git(where, 'cat-file', '-e', commit, check=False).returncode:
        git(where, 'fetch', '-q', remote, branch)
    return commit


def gathered(queue, base, now_going=False):
    """What the next batch is made of, in its order: first what passed before and is not in the base yet, then what waits. And who is out, as {branch: (commit, why)}."""
    where, on = queue.settings['repository'], queue.settings['base']
    entries, hold = [entry for entry in queue.waiting() if entry['branch'] != on], queue.settings['hold']
    waiting = [entry for entry in entries if entry['branch'] not in hold]
    held = [queue.read(file) for file in (queue.home / 'held').glob('[!.]*.json')]
    out = {entry['branch']: (entry['commit'], 'held') for entry in held if entry['branch'] not in [other['branch'] for other in entries]}
    out.update({entry['branch']: (entry['commit'], hold[entry['branch']]) for entry in entries if entry['branch'] in hold})
    known = {on, *out, *(entry['branch'] for entry in waiting)}
    passed = [entry for batch in queue.batches() if now_going and batch['state'] not in OVER for entry in batch['joined']]
    for entry in sorted((queue.read(file) for file in (queue.home / 'done').glob('[!.]*.json')), key=lambda entry: entry['since']):
        if entry['state'] in ('failed', 'clash') and entry['branch'] not in known:
            out[entry['branch']] = (entry['commit'], entry['state'])
        elif entry['state'] == 'passed' or entry['state'] == 'untested' and entry.get('compiled'):
            passed.append(entry)
    first = {entry['branch']: {**{key: entry[key] for key in ('branch', 'commit', 'since')}, 'tests': {kind: [] for kind in KINDS}, 'tested': True}
             for entry in passed if entry['branch'] not in known}
    for entry in [*first.values(), *waiting, *held]:
        if git(where, 'cat-file', '-e', entry['commit'], check=False).returncode:
            git(where, 'fetch', '-q', queue.settings['remote'], entry['branch'])
    there = {entry['branch'] for entry in [*first.values(), *waiting] if not git(where, 'merge-base', '--is-ancestor', entry['commit'], base, check=False).returncode}
    out = {branch: (commit, why) for branch, (commit, why) in out.items() if git(where, 'merge-base', '--is-ancestor', commit, base, check=False).returncode}
    return [entry for entry in [*first.values(), *waiting] if entry['branch'] not in there], [entry for entry in waiting if entry['branch'] in there], out


def waits_for(entry, others):
    return f'{entry["branch"]} {entry["commit"][:9]} waits for {" and ".join(others)}, whose work it holds and which is out'


def push(queue, batch):
    where = Path(queue.settings['worktree'])
    git(where, 'push', '-q', queue.settings['remote'], f'{batch["commit"]}:refs/heads/{batch["name"]}')
    queue.keep(batch)


def make(queue, by=None):
    with queue.lock('joining'):
        return made_of_all(queue, by)


def following(queue):
    taken = re.findall(r'refs/heads/claude/batch-(\d+)', git(queue.settings['repository'], 'ls-remote', queue.settings['remote'], 'refs/heads/claude/batch-*'))
    return max([0, *map(int, taken), *(batch['number'] for batch in queue.batches())]) + 1


def take(queue, commit, on=None, joiners=()):
    where, remote = queue.settings['repository'], queue.settings['remote']
    with queue.lock('joining'):
        commit = git(where, 'rev-parse', '--verify', f'{commit}^{{commit}}')
        batch = next((batch for batch in queue.batches() if batch['state'] not in OVER), None)
        if batch and not batch.get('by hand'):
            raise Stop(f'{batch["name"]} is not over: {batch["state"]}')
        if batch:
            if git(where, 'merge-base', '--is-ancestor', batch['commit'], commit, check=False).returncode:
                raise Stop(f'{commit[:9]} does not stand on {batch["name"]} {batch["commit"][:9]}')
            batch.update(commit=commit, round=batch['round'] + 1, state='to compile' if batch['state'] == 'to mend' else batch['state'])
        elif not on:
            raise Stop('say with --on what it stands on')
        else:
            number, base = following(queue), git(where, 'rev-parse', '--verify', f'{on}^{{commit}}')
            batch = {'number': number, 'round': 1, 'name': f'claude/batch-{number}', 'on': on, 'base': base, 'commit': commit, 'joined': [],
                     'state': 'to compile', 'made': now(), 'by': None, 'by hand': True}
        there = {entry['branch'] for entry in batch['joined']}
        # A merge of the base on top of what was joined is nobody's work.
        waited = [entry for entry in queue.waiting() if git(where, 'rev-list', '--count', '--no-merges', f'{commit}..{entry["commit"]}') == '0']
        # A joining branch may have been handed in as well: once is enough, with its tests.
        new = [{**entry, 'joiner': True} if entry['branch'] in joiners else entry for entry in waited]
        new += [{'branch': branch, 'commit': newest(queue, branch), 'tests': {kind: [] for kind in KINDS}, 'since': datetime.datetime.now().isoformat(), 'joiner': True}
                for branch in joiners if branch not in {entry['branch'] for entry in waited}]
        batch['joined'] = [entry for entry in batch['joined'] if entry['branch'] not in {entry['branch'] for entry in new}] + new
        batch['tests'] = asked_for(batch['joined'])
        place(queue)
        push(queue, batch)
        with queue.lock():
            for entry in waited:
                path = queue.home / 'waiting' / queue.name(entry['branch'])
                if queue.read(path) == entry:
                    path.unlink()
        queue.log(f'{batch["name"]} {commit[:9]}, joined by hand' + (', mended' if there else f' on {on} {batch["base"][:9]}') + f', takes in {", ".join(entry["branch"] for entry in new) or "nobody new"}: {batch["state"]}')
        return batch


def made_of_all(queue, by):
    on = queue.settings['base']
    if going := next((batch for batch in queue.batches() if batch['state'] not in OVER), None):
        raise Stop(f'{going["name"]} is not over: {going["state"]}. What passes in it goes first into the next. Finish it, or drop it')
    if not [entry for entry in queue.waiting() if entry['branch'] != on]:
        print('Nobody waits')
        return None
    base = newest(queue, on)
    if (alone := queue.read(queue.home / 'bases' / f'{base}.json')) and alone['errors']:
        raise Stop(f'{on} {base[:9]} does not compile by itself: {told(alone["errors"][0])}. Mend it there first; no branch is at fault')
    entries, there, out = gathered(queue, base)
    number = following(queue)
    name = f'claude/batch-{number}'
    joined, clashes, waits, commit = join(queue, entries, name, base, out)
    batch = {'number': number, 'round': 1, 'name': name, 'on': on, 'base': base, 'commit': commit, 'joined': joined, 'tests': asked_for(joined),
             'state': 'to compile', 'made': now(), 'by': by}
    if joined:
        commit = batch['commit'] = project(queue, commit, name)
        push(queue, batch)
    stay = [entry['branch'] for entry, _ in waits]
    with queue.lock():
        for entry in queue.waiting():
            # One handed in meanwhile stays, for the next.
            if entry['branch'] == on or entry in [*entries, *there] and entry['branch'] not in stay:
                (queue.home / 'waiting' / queue.name(entry['branch'])).unlink()
    for entry in there:
        queue.finish(entry, 'in the base', says=f'{entry["branch"]} is already in {on}')
        queue.log(f'{entry["branch"]} is already in {on}')
    for clash in clashes:
        put_aside(queue, *clash, name, on)
    for waiter in waits:
        queue.log(waits_for(*waiter))
    if joined:
        queue.log(f'{name} {commit[:9]} on {on} {base[:9]} holds {", ".join(entry["branch"] for entry in joined)}')
        if not alone:
            queue.log(f'{on} {base[:9]} is to be compiled by itself too, so that no fault of its own is anybody\'s: queue.py base {base[:9]} <log>')
        return batch


def attempt(queue):
    """What `batch` would do now, with what is in a batch that is not over as if it had passed. Nothing is pushed, written or put aside."""
    on = queue.settings['base']
    base = newest(queue, on)
    entries, there, out = gathered(queue, base, now_going=True)
    print(f'On {on} {base[:9]}, which has {", ".join(entry["branch"] for entry in there) or "none of them"} already', flush=True)
    joined, clashes, waits, commit = join(queue, entries, 'a try', base, out, told=True)
    print(f'{len(joined)} of {len(entries)} join, as {commit}')
    for clash in clashes:
        print(f'clash: {clash_line(*clash, on)}')
    for waiter in waits:
        print(waits_for(*waiter))
    return joined, clashes, waits, commit


def base_told(queue, commit, logs):
    """What the builder printed for the base with nothing joined to it."""
    where = queue.settings['repository']
    commit = git(where, 'rev-parse', '--verify', f'{commit}^{{commit}}')
    texts = [Path(log).read_text(errors='replace') for log in logs]
    files = set(git(where, 'ls-tree', '-r', '--name-only', commit).splitlines())
    found = list({told(error): error for text in texts for error in errors(text, files)}.values())
    if not found and any(BADLY.search(text) or not WELL.search(text) for text in texts):
        raise Stop('no error that I can read, and no word that all went well. Look at it, and at whether it ended')
    (queue.home / 'bases').mkdir(exist_ok=True)
    queue.write(queue.home / 'bases' / f'{commit}.json', {'commit': commit, 'errors': found, 'at': now()})
    queue.log(f'{commit[:9]} by itself ' + ('compiles' if not found else f'does not compile, and that is no branch\'s fault: {"; ".join(map(told, found[:3]))}' + (f'; and {len(found) - 3} more' if len(found) > 3 else '')))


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
        # Whoever joined them by reading holds everybody's work, and only the lines written in joining are their own.
        self.joiners = {entry['branch'] for entry in batch['joined'] if entry.get('joiner')}
        others = set().union(*(commits for branch, commits in self.commits.items() if branch not in self.joiners))
        for branch in self.joiners:
            self.commits[branch] -= others

    @functools.cached_property
    def declared(self):
        """What each branch changed, by its name."""
        declared = {}
        for entry in [entry for entry in self.batch['joined'] if entry['branch'] not in self.joiners]:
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
        lines, at = self.lines(path) if path else [], int(at)
        # What a test throws is told at its @Test, which stands above its name.
        if at <= len(lines) and '@Test' in lines[at - 1]:
            at = next((number for number in range(at, min(at + 12, len(lines)) + 1) if re.search(r'\bfunc `?\w', lines[number - 1])), at)
        for number in range(min(at, len(lines)), 0, -1):
            # The nearest above that is a test. A helper between them is passed over.
            if (found := re.search(r'\bfunc `?(\w+)', lines[number - 1])) and re.search(r'@Test\b|\bfunc test', '\n'.join(lines[max(0, number - 12 if at == number else number - 4):number])):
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
        return whose or [entry['branch'] for entry in self.batch['joined'] if entry['branch'] not in self.joiners and error['file'] in changed(self.where, self.batch['base'], entry['commit'])]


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


def result(queue, number, logs, is_test=False, known=(), minutes=0):
    with queue.lock('joining'):
        return read_of(queue, number, logs, is_test, known, minutes)


def read_of(queue, number, logs, is_test, known, minutes):
    batch = queue.read(queue.home / 'batches' / f'{number}.json')
    if not batch:
        raise Stop(f'there is no batch {number}')
    where, name = queue.settings['repository'], batch['name']
    # One that is stuck can be read again, with more on the list or after a mend of this tool.
    if batch.get('stuck at', batch['state']) != ('to test' if is_test else 'to compile'):
        raise Stop(f'{name} is not {"to test" if is_test else "to compile"}: {batch["state"]}')
    batch['seconds'] = batch.get('seconds', 0) + minutes * 60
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
            passed(queue, entry, batch, unseen(called, [word for kind in KINDS for word in entry['tests'][kind]], everything))
        batch['state'] = 'passed'
    else:
        batch['state'] = 'to test' if any(batch['tests'].values()) else 'passed'
        batch.pop('faults', None)
        for entry in batch['joined']:
            has_tests = any(entry['tests'].values())
            says = f'compiles in batch {number}' + (', its tests are next' if has_tests else ', and its tests passed before' if entry.get('tested') else ', and asked for no tests')
            queue.finish(entry, 'passed' if entry.get('tested') and not has_tests else 'compiles', batch=name, says=says)
            queue.log(f'{entry["branch"]} {entry["commit"][:9]} {says}')
    if batch['state'] == 'to test' and spent(queue, batch):
        return hand_on(queue, batch, steps(queue.settings, batch, True) or ['tests'])
    queue.keep(batch)
    queue.log(f'{name} {batch["commit"][:9]}: {batch["state"]}' + (f'. {len(batch["excused"])} faults were known in the base' if is_test and batch.get('excused') else '')
              + (f'. {len(batch["nobodys"])} were nobody\'s' if batch.get('nobodys') else ''))
    return batch


def failed(queue, batch, where, found, tested):
    """The batch as it goes on without those at fault, or as it is stuck. Nil where the base is known to have all of it."""
    blame, number = Blame(where, batch), batch['number']
    known = [line.partition(' # ')[0].split() for line in batch.get('known', [])]
    theirs, nobodys, excused = {}, [], []
    # A batch made before the base was told apart has no `on`. What was joined by hand has lines of the joiner's, and none are the base's fault.
    on, alone = None if batch.get('by hand') else batch.get('on'), queue.read(queue.home / 'bases' / f'{batch["base"]}.json')
    if tested is None and on:
        if not alone and (loose := [error for error in found if not blame.writers(error['file'], error['line'])]):
            raise BaseUnknown(f'{len(loose)} errors are in lines of {on} itself, like {told(loose[0])}. Compile {on} {batch["base"][:9]} by itself first, then: '
                              f'queue.py base {batch["base"][:9]} <log>, and this again')
        if alone and (same := [error for error in found if (error['file'], error['says']) in {(old['file'], old['says']) for old in alone['errors']}]):
            batch.update({'stuck at': batch['state'], 'state': f'stuck: {on} is broken by itself: {told(same[0])}'})
            queue.keep(batch)
            queue.log(f'{batch["name"]} is stuck: {on} {batch["base"][:9]} is broken by itself, and no branch is sent back for it: ' + '; '.join(map(told, same[:5]))
                      + f'. Mend it there and push, then: queue.py drop {number}, and queue.py batch')
            return batch
    holding = holds(where, batch['base'], batch['joined'])
    for error in found:
        whose = blame.whose(error) if tested is None else blame.of_a_test(error, known)
        if whose is None:
            excused.append(told(error))
            continue
        # Whoever stands on another's work has its faults too, and waits for it.
        whose = [branch for branch in whose if branch in blame.joiners or not set(holding[branch]) & set(whose)]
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
    if batch.get('by hand'):
        return to_mend(queue, batch, theirs, nobodys, tested)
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
    joined, clashes, waits, commit = join(queue, rest, name, batch['base'], {entry['branch']: (entry['commit'], 'failed') for entry in batch['joined'] if entry['branch'] in theirs})
    for clash in clashes:
        put_aside(queue, *clash, name, on or queue.settings['base'])
    for waiter in waits:
        queue.log(waits_for(*waiter))
        with queue.lock():
            put_back(queue, waiter[0])
        (queue.home / 'done' / queue.name(waiter[0]['branch'])).unlink(missing_ok=True)
    if joined:
        commit = project(queue, commit, name)
    batch.update(round=turn, name=name, commit=commit, joined=joined, tests=asked_for(joined), state='to compile' if joined else 'nobody left')
    if not joined:
        queue.keep(batch)
        return batch
    push(queue, batch)
    if turn <= queue.settings['compiles'] and not spent(queue, batch):
        queue.log(f'{name} {commit[:9]} is to be compiled again, without {", ".join(theirs)}')
        return batch
    queue.log(f'{name} {commit[:9]} holds the rest, without {", ".join(theirs)}. It is not compiled again: {batch.get("seconds", 0) / 60:.0f} minutes and {turn - 1} compiles are behind it')
    if tested is None:
        return hand_on(queue, batch, ['compiling'])
    # They compiled and passed beside those that are out now. The next batch begins with them, and compiles them without.
    for entry in joined:
        passed(queue, entry, batch, [word for kind in KINDS for word in entry['tests'][kind]])
    batch.update(state='passed', tests=asked_for([]))
    queue.keep(batch)
    return batch


def to_mend(queue, batch, theirs, nobodys, tested):
    """Nobody is taken out of what was joined by hand, because it cannot be joined again without them. After the sweep it is over, faults and all."""
    batch['faults'] = {branch: list(dict.fromkeys(map(told, mine))) for branch, mine in theirs.items()}
    batch['nobodys'] = list(dict.fromkeys(nobodys))
    for branch, mine in batch['faults'].items():
        queue.log(f'{branch} has {len(mine)} to mend in {batch["name"]}: {"; ".join(mine[:5])}' + (f'; and {len(mine) - 5} more in batches/{batch["number"]}.json' if len(mine) > 5 else ''))
    if tested is not None:
        return None
    batch.pop('stuck at', None)
    batch['state'] = 'to mend'
    queue.keep(batch)
    queue.log(f'{batch["name"]} {batch["commit"][:9]} is to be mended on top of what it is, then: queue.py take <commit>')
    return batch


def spent(queue, batch):
    return batch.get('seconds', 0) >= queue.settings['minutes'] * 60


def passed(queue, entry, batch, missing):
    faults = batch.get('faults', {}).get(entry['branch'], [])
    says = (f'is in batch {batch["number"]} with {len(faults)} still to mend: {"; ".join(faults[:3])}' if faults else f'passed in batch {batch["number"]}') + (f', and did not run: {" ".join(missing)}' if missing else '')
    queue.finish(entry, 'passed', batch=batch['name'], says=says, untested=missing)
    queue.log(f'{entry["branch"]} {entry["commit"][:9]} {says}')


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
            if spent(self.queue, batch):
                return logs, [name for name in todo if name not in logs]
            with self.turn():
                began, before = time.time(), batch.get('seconds', 0)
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
                        if before + time.time() - began > self.settings['minutes'] * 60:
                            over = [name for name, process in zip(group, self.running) if process.poll() is None]
                            for name in over:
                                logs.pop(name)
                            return logs, [name for name in todo if name not in logs]
                        time.sleep(0.2)
                finally:
                    self.stop()
                    batch['seconds'] = before + time.time() - began
                    if not batch.get('alone'):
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
        try:
            batch = result(queue, batch['number'], list(logs.values()), testing)
        except BaseUnknown:
            alone = {**batch, 'commit': batch['base'], 'name': f'{batch["name"]}-base', 'alone': True}
            builder.ready(alone)
            of_base, missed = builder.carry_out(alone)
            batch['seconds'] = alone['seconds']
            queue.keep(batch)
            if missed:
                raise Stop(f'{batch["name"]} has had its minutes, and {batch["on"]} is not compiled by itself yet')
            base_told(queue, batch['base'], of_base.values())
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
            goes_on = not entry.get('again') and not batch.get('by hand') and (not compiled or any(left.values())) and not path.exists()
            if goes_on:
                queue.write(path, {'branch': entry['branch'], 'commit': entry['commit'], 'tests': left, 'since': datetime.datetime.now().isoformat(), 'again': True})
        says = (f'compiles in batch {batch["number"]}' if compiled else f'was not compiled in batch {batch["number"]}') + (f', and did not run: {" ".join(untested)}' if untested else '')
        queue.finish(entry, 'untested' if untested or not compiled else 'passed', batch=batch['name'], says=says, untested=untested, compiled=compiled)
        queue.log(f'{entry["branch"]} {entry["commit"][:9]} {says}' + ('. It is in the next one' if goes_on else ''))
    batch['state'] = 'out of time' if missed else 'untested'
    queue.keep(batch)
    return batch


def status(queue):
    waiting = queue.waiting()
    print(f'{len(waiting)} waiting' + ':' * bool(waiting))
    for entry in waiting:
        asked = '; '.join(f'{kind} {" ".join(entry["tests"][kind])}' for kind in KINDS if entry['tests'][kind])
        print(f'  {entry["branch"]} {entry["commit"][:9]}, since {entry["since"][11:16]}: {asked or "no tests asked for"}' + (f'. Held: {why}' if (why := queue.settings['hold'].get(entry['branch'])) else ''))
    for batch in queue.batches():
        if batch['state'] not in OVER:
            print(f'{batch["name"]} {batch["commit"][:9]}, {batch["state"]}, {batch.get("seconds", 0) / 60:.0f} of its {queue.settings["minutes"]} minutes used: {", ".join(entry["branch"] for entry in batch["joined"])}')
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
        print(f'{today / 60:.0f} minutes of compiling and testing today, in all batches together')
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
    verbs.add_parser('try')
    taking = verbs.add_parser('take')
    taking.add_argument('commit')
    taking.add_argument('--on')
    taking.add_argument('--joined-by', nargs='+', default=[])
    alone = verbs.add_parser('base')
    alone.add_argument('commit')
    alone.add_argument('logs', nargs='+')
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
    telling.add_argument('--minutes', type=float, required=True)
    asked = parser.parse_args(arguments)
    queue = Queue()
    queue.give_way()
    if asked.verb == 'submit':
        submit(queue, Path.cwd(), {kind: getattr(asked, kind) for kind in KINDS})
    elif asked.verb == 'again':
        again(queue, asked.branches)
    elif asked.verb == 'drop':
        drop(queue, asked.number, asked.without)
    elif asked.verb == 'batch':
        make(queue)
    elif asked.verb == 'try':
        attempt(queue)
    elif asked.verb == 'take':
        take(queue, asked.commit, asked.on, asked.joined_by)
    elif asked.verb == 'base':
        base_told(queue, asked.commit, asked.logs)
    elif asked.verb == 'result':
        if asked.known and not asked.tests:
            raise Stop('--known goes with --tests')
        result(queue, asked.number, asked.logs, asked.tests, known_faults(asked.known) if asked.known else (), asked.minutes)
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
