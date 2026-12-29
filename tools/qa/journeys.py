"""The screen tests that need a practice server, and `check_train.py journeys`, which runs them.

It takes the ones it is given, or those whose code this branch changed. It compiles nothing
unless told to, signs the server, makes the certificate and the Simulators, and gives each
journey a server and a player of its own. Those that can stand it run two at a time, the
others in turn. None gets more than its seconds, and each says how it went in one line.
"""
import argparse
from collections import deque
from concurrent.futures import ThreadPoolExecutor
from contextlib import suppress
from dataclasses import dataclass
from datetime import datetime
from itertools import groupby
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile
import threading
import time

from practice_world import REPOSITORY, built_tests, require, runnable

sys.path += [str(REPOSITORY / 'tools' / 'scripts'), str(REPOSITORY / 'tools/roadmap')]
import app_check                 # noqa: E402
import storage                   # noqa: E402
from slow_mac import time_limit  # noqa: E402

SECONDS = 300
# From here on a second Simulator makes both slower: it was tried on 24 and 25 December 2026.
BUSY = 100
MODELS = {'iPhone': app_check.PHONE_MODEL, 'iPad': app_check.PAD_MODEL}
LEGS = ('--routine', 'r-legs-a')


@dataclass(frozen=True)
class Journey:
    test: str
    code: str                    # What it goes through: looked for in the path of a changed file.
    needs: tuple[str, ...] = ()  # For `check_train.py phone`.
    device: str = 'iPhone'
    alone: bool = False          # It goes by a clock, by GPS or on the Lock Screen, so a busy Mac fails it.
    script: str = 'check_train.py'
    seconds: int = SECONDS       # With its server and its player.
    updates: bool = False        # It begins on the app of the release before, which only --before can give.


JOURNEYS = (
    Journey('IronroadJourneyTests/testALiftFromStartToPaid',
            r'/Train/|LoggedWorkout|LiftingXP|WorkoutScoring|SessionBonus|AdventureLog|ConnectionSettings|SetupCode|PhoneRootScreen'
            '|PracticeServer', LEGS),
    Journey('IronroadJourneyTests/testTheAppClosedBeforeTheResult', 'Outbox|Pour|SavedResult|OutcomeInbox|OutcomeBanner', LEGS),
    Journey('IronroadJourneyTests/testAnUpdateInTheMiddle', 'Outbox|SavedWorkout|LiveWorkout|Keychain|StoredWorld|ConnectionSettings', LEGS,
            updates=True),
    Journey('IronroadTrainOwnExerciseTests/testAnExerciseOfYourOwnFromItsNameToItsXP',
            'OwnExercise|ExerciseList|TrainExercise|RoutinePage|RoutineExercise|OwnRoutine'),
    Journey('TrainRunTests/testARunPlannedForTodayIsWhatTrainOpensAt', 'Chooser|XPForecast|ExercisesPage', LEGS),
    Journey('TrainRunTests/testTheLastPersonsMetresAreNotMine', 'Machine', LEGS),
    Journey('IronroadFightAcceptanceTests/testFightToTheEndingThisLedgerEarns', '/Fight|Combat|Species|Damage', ('--player', 'beginner')),
    Journey('IronroadFightAcceptanceTests/testFightToTheEndingThisLedgerEarns', '/Fight|Combat|Species|Damage|DropRoll',
            ('--player', 'strong'), seconds=480),   # Sixty workouts first: 108 seconds beside a release on 28 December 2026.
    Journey('IronroadFightAcceptanceTests/testFleeingReturnsToTheMapWithTheDenStillThere', '/Fight|/Flee', ('--player', 'runner')),
    Journey('IronroadDecayWarningAcceptanceTests/testMarkerAppearsForTheForecastSkillAndPauseRetiresIt',
            'Decay|Fading|Atrophy|SkillGrid', ('--player', 'fading')),
    Journey('PhoneEnergyLifecycleTests/realPhoneStoreUploadsToQAServer', 'RecoveryEnergy(Store|Persistence|Snapshot|Local|Device)'),
    Journey('IronroadPadTests/testAWholeLift', '/PadTrain|/PadResult|/PadLog|LiveWorkout', LEGS, device='iPad'),
    Journey('IronroadJourneyTests/testRestsOnTheRoad', 'Rest(?![a-z])|SetRoad', ('--routines', 'tools/qa/practice/short-rests.json'), alone=True),
    Journey('IronroadJourneyTests/testAHoldLogsItself', 'HoldRing|HoldClock|LiveSetTable', ('--routines', 'tools/qa/practice/holds.json'),
            alone=True),
    Journey('IronroadTrainPanelTests/testLogSetWithTheAppClosed', 'TrainPanel|LockScreen', (*LEGS, '--panel'), alone=True),
    Journey('TrainRunTests/testARealRunIsKeptAndPaid', r'/(Live|Train|Pad|Recorded)?Run(?!ner)|GPS|WorkoutRecorder|ActivityTrack|HealthActiv',
            (*LEGS, '--walking'), alone=True, seconds=420),
    Journey('TrainRunTests/testARowOnAMachineIsKeptAndPaid', 'Machine|TrainRow|WrittenRow', LEGS, alone=True, seconds=420),
    Journey('TrainRunTests/testARideOnAGymsBikeIsKeptAndPaid', 'TrainRunFinish|RunBody|WorkoutPour|ActivityScoring|HealthActiv', LEGS),
    Journey('TrainRunTests/testATreadmillRunIsKeptAndPaid', 'Machine', LEGS, alone=True),
    Journey('IronroadWorkoutOutcomeAcceptanceTests/testRealWorkoutSkipAndStoredLevelActionReachStats',
            'WorkoutOutcome|OutcomeInbox|KineticsForge|BodyMass|Correction(Outcome|Store)', alone=True, script='check_workout_phone.py',
            seconds=600),   # Four to five minutes on 25 December 2026, on a cool Mac.
    Journey('IronroadNotificationSurfaceAcceptanceTests/testSeparateSkillBannersExpandParchmentAndOpenApp',
            '/Notification(Content|Service|Support)/|LevelUpNoti', alone=True, script='check_notification_surfaces.py'),
)


def label(journey: Journey) -> str:
    player = journey.needs[1:] if journey.needs[:1] == ('--player',) else ()
    return ' '.join([journey.test, *(f'({name})' for name in player)])


def identifier(test: str) -> str:
    """The test as Xcode wants it: those in the app are functions, the others are methods."""
    return f'IronroadUITests/{test}' if '/test' in test else f'IronroadTests/{test}()'


# MARK: Which

def changed_files(since: str) -> list[str]:
    """All that this branch has and SINCE has not, committed or not."""
    def git(*arguments: str) -> list[str]:
        return subprocess.check_output(['git', *arguments], cwd=REPOSITORY, text=True).splitlines()
    return git('diff', '--name-only', git('merge-base', since, 'HEAD')[0]) + git('ls-files', '--others', '--exclude-standard')


def touched(journey: Journey, files: list[str]) -> bool:
    own = f'app/tests/iOSUITests/{journey.test.split("/")[0]}.swift'
    ran = [file for file in files if re.match(r'(app/sources/(?!watchOS|Watch)|game/sources/Ironroad(?!Calibration|Content|QA)|app/tests/iOSUITests/)', file)]
    return own in files or any(re.search(journey.code, file) for file in ran if file.endswith('.swift'))


def chosen(options: argparse.Namespace) -> list[Journey]:
    """Those asked for that can be run."""
    those = asked_for(options)
    ready = [journey for journey in those if options.before or not journey.updates]
    require(ready or not those, 'an update needs the app of the release before: --before <its Ironroad.app>.')
    return ready


def asked_for(options: argparse.Namespace) -> list[Journey]:
    if options.all:
        return list(JOURNEYS)
    if not options.names:
        files = changed_files(options.since)
        return [journey for journey in JOURNEYS if touched(journey, files)]
    found = [[journey for journey in JOURNEYS if name in (journey.test, *journey.test.split('/'))] for name in options.names]
    for name, those in zip(options.names, found):
        require(those, f'no journey is called {name}. They are:\n' + '\n'.join(map(label, JOURNEYS)))
    return [journey for journey in JOURNEYS if any(journey in those for those in found)]


def unlisted() -> list[str]:
    """The tests that ask for a practice server, themselves or through a helper of their file, and are in no row above."""
    found = []
    for file in sorted((REPOSITORY / 'app/tests/iOSUITests').glob('*Tests.swift')):
        # Each function with what is in it, up to the next one of the class.
        functions = dict(re.findall(r'^    (?:\w+ )*func (\w+)(.*?)(?=^    (?:\w+ )*func |\Z)', file.read_text(), re.M | re.S))
        asking = {name for name, body in functions.items() if 'PracticeServer(' in body}
        asking |= {name for name, body in functions.items() if any(f'{helper}(' in body for helper in asking)}
        found += [f'{file.stem}/{name}' for name in functions if name in asking and name.startswith('test')]
    return [test for test in found if test not in {journey.test for journey in JOURNEYS}]


# MARK: What is built

def node_of_branch() -> str:
    branch = subprocess.check_output(['git', 'branch', '--show-current'], cwd=REPOSITORY, text=True).strip()
    return branch.removeprefix('claude/')


def build(derived_data: Path, scratch: Path) -> None:
    """Only when told to. As docs/operations/qa-rig.md has it, and signed: an unsigned app cannot keep its key."""
    for command in (
        ['xcodebuild', 'build-for-testing', '-project', 'app/Ironroad.xcodeproj', '-scheme', 'Ironroad', '-configuration', 'Debug',
         '-destination', 'generic/platform=iOS Simulator', '-derivedDataPath', derived_data,
         '-clonedSourcePackagesDirPath', scratch / 'packages', '-packageCachePath', scratch / 'package-cache',
         '-disableAutomaticPackageResolution', '-onlyUsePackageVersionsFromResolvedFile',
         'COMPILER_INDEX_STORE_ENABLE=NO', 'ONLY_ACTIVE_ARCH=YES', 'ARCHS=arm64'],
        ['swift', 'build', '--package-path', 'game', '--product', 'ironroad-qa-server', '--scratch-path', scratch / 'spm', '--cache-path', scratch / 'cache'],
    ):
        with (scratch / f'build-{command[0]}.log').open('w') as log:
            code = subprocess.run(list(map(str, command)), cwd=REPOSITORY, stdin=subprocess.DEVNULL, stdout=log, stderr=log).returncode
        require(code == 0, f'{command[0]} did not build. See {log.name}')


def find_server(scratch: Path) -> Path:
    places = [folder / inside / 'ironroad-qa-server' for folder in (scratch / 'spm', REPOSITORY / '.build', REPOSITORY / 'game/.build')
              for inside in ('out/Products/Debug', 'debug')]
    found = next((place for place in places if place.is_file()), None)
    require(found, f'no practice server is built in {places[0].parent}. Name one with --server, or build with --build.')
    return found


def require_app(derived_data: Path) -> None:
    require(not derived_data.is_relative_to(app_check.TESTS_HANG_ON), f'tests hang when the app is on {app_check.TESTS_HANG_ON}.')
    app = built_tests(derived_data).parent / 'Debug-iphonesimulator/Ironroad.app'
    require_signed(app)
    print(f'The app was built {datetime.fromtimestamp(app.stat().st_mtime):%d %B at %H:%M}: {derived_data}', flush=True)


def require_signed(app: Path) -> None:
    signature = subprocess.run(['codesign', '--display', '--verbose', str(app)], capture_output=True, text=True)
    require(signature.returncode == 0 and 'linker-signed' not in signature.stderr,
            f'{app} is not there, or was built with CODE_SIGNING_ALLOWED=NO, so it cannot keep the key to a server. Build it signed.')


# MARK: Running them

FAULT = re.compile(r'([\w+]+\.swift:\d+)(?::\d+)?: (?:error: )?(?:-\[[^\]]*\] : )?(.+)')


def faults(log: Path) -> list[str]:
    """What failed, by file and line. Never the setup code, which is on a line when typing it failed."""
    lines = log.read_text(errors='replace').splitlines() if log.exists() else []
    found = [FAULT.search(line) for line in lines if '.swift' in line and (': error: ' in line or 'recorded an issue at' in line)]
    return list(dict.fromkeys(re.sub(r'(IRONROAD1\.|qa-\w+-)\S+', '<key>', f'{fault[1]}: {fault[2]}') for fault in found if fault))


def end(child: subprocess.Popen) -> None:
    """Asks it to clear up after itself, then ends whatever it started that is still there."""
    child.terminate()
    with suppress(subprocess.TimeoutExpired):
        child.wait(30)
    with suppress(ProcessLookupError, PermissionError):
        os.killpg(child.pid, signal.SIGKILL)
    child.wait()


class Run:
    def __init__(self, node: str, server: Path, derived_data: Path, certificates: Path, output: Path, before: Path | None = None):
        self.node, self.server, self.derived_data, self.output, self.before = node, server, derived_data, output, before
        self.certificate, self.key = certificates / 'localhost.crt', certificates / 'localhost.key'
        self.passed: dict[Journey, bool] = {}
        self._children: set[subprocess.Popen] = set()
        self._lock, self._stopping = threading.Lock(), False

    def all(self, those: list[Journey], lanes: int) -> None:
        for alone in (False, True):
            waiting = deque(journey for journey in those if journey.alone is alone)
            with ThreadPoolExecutor(1 if alone else lanes) as pool:
                try:
                    for lane in [pool.submit(self._lane, number, waiting) for number in range(1 if alone else lanes)]:
                        lane.result()
                except BaseException:   # Asked to stop, too: the threads end once their journeys have.
                    self.stop()
                    raise

    def stop(self) -> None:
        with self._lock:
            self._stopping = True
            running = list(self._children)
        for child in running:
            end(child)

    def _lane(self, number: int, waiting: deque) -> None:
        """One Simulator at a time, open from journey to journey."""
        def following():
            while waiting and not self._stopping:
                with suppress(IndexError):   # The other lane took the last one.
                    yield waiting.popleft()
        for device, those in groupby(following(), key=lambda journey: journey.device):
            try:
                simulator = self._simulator(device, number)
                with app_check.running(simulator):
                    for journey in those:
                        self._one(journey, simulator)
            except app_check.AppCheckError as error:
                print(f'The {device} did not work, so what is left waits for the other one, if there is one: {error}', flush=True)
                return

    def _simulator(self, device: str, number: int) -> str:
        """Named after the card, so that its teardown takes it away, and QA, because whatever is on it is wiped."""
        name = f'{self.node} QA {device}' + (f' {number + 1}' if number else '')
        found = app_check.find_simulator(app_check.simctl('list', 'devices', 'available', '--json'), name)
        if not found:
            app_check.check_room(Path.home(), app_check.MINIMUM_FREE_FOR_SIMULATORS, 'a new simulator')
            found = app_check.simctl('create', name, MODELS[device]).strip()
        return found

    def _command(self, journey: Journey, simulator: str, prefix: Path) -> list[str]:
        script = [sys.executable, str(Path(__file__).with_name(journey.script))]
        files = ['--certificate', str(self.certificate), '--key', str(self.key), '--derived-data', str(self.derived_data),
                 '--output-prefix', str(prefix)]
        if journey.script == 'check_notification_surfaces.py':   # No server, and a Simulator like this one that it makes.
            return [*script, '--template-simulator', simulator, *files]
        files += ['--server', str(self.server), '--simulator', simulator]
        if journey.script != 'check_train.py':
            return [*script, *files]
        before = ['--before', str(self.before)] if journey.updates else []
        return [*script, 'phone', '--test', journey.test, *journey.needs, *before, *files]

    def _one(self, journey: Journey, simulator: str) -> None:
        prefix = self.output / re.sub(r'\W+', '-', label(journey)).strip('-')
        said, began, hung = prefix.with_suffix('.txt'), time.monotonic(), False
        if journey.script != 'check_train.py':   # The others leave these two to whoever runs them.
            app_check.simctl('keychain', simulator, 'reset')
            app_check.simctl('keychain', simulator, 'add-root-cert', str(self.certificate))
        with said.open('w') as output, self._lock:
            if self._stopping:
                return
            child = subprocess.Popen(self._command(journey, simulator, prefix), cwd=REPOSITORY, stdin=subprocess.DEVNULL,
                                     stdout=output, stderr=subprocess.STDOUT, start_new_session=True)
            self._children.add(child)
        try:
            child.wait(time_limit(journey.seconds))
        except subprocess.TimeoutExpired:
            hung = True
            end(child)
        self._children.discard(child)
        self.passed[journey] = child.returncode == 0 and not hung
        minutes, seconds = divmod(round(time.monotonic() - began), 60)
        how = 'Passed ' if self.passed[journey] else 'STOPPED' if hung else 'FAILED '
        why = '' if self.passed[journey] else '  ' + self._why(prefix, said)
        print(f'{how} {minutes}:{seconds:02}  {label(journey)}{why}', flush=True)
        if hung:   # Whatever held it up may still be on the Simulator.
            app_check.simctl('shutdown', simulator)
            app_check.simctl('bootstatus', simulator, '-b')

    def _why(self, prefix: Path, said: Path) -> str:
        """The first fault by file and line, with what the server's side refused, or else the last thing it said."""
        words, found = [line for line in said.read_text(errors='replace').splitlines() if line.strip()], faults(prefix.with_suffix('.log'))
        refused = [line for line in words if line.startswith('Refused ')]
        parts = [*found[:1], *refused[:1]] or words[-1:]
        more = f' (and {len(found) - 1} more)' if len(found) > 1 else ''
        return ' | '.join(parts) + more + f'  See {prefix}.log'


def add_options(parser: argparse.ArgumentParser) -> None:
    parser.add_argument('names', nargs='*', help='journeys, as testAHoldLogsItself; without any, those whose code this branch changed')
    parser.add_argument('--all', action='store_true', help='every one there is')
    parser.add_argument('--since', default='origin/master', help='what this branch is compared with (origin/master)')
    parser.add_argument('--list', action='store_true', help='only say which they are')
    parser.add_argument('--build', action='store_true', help='compile the app and the server first; otherwise nothing is compiled')
    parser.add_argument('--node', help="the roadmap card whose build and Simulators are used (this branch's)")
    parser.add_argument('--derived-data', type=Path, help='the built app (~/Library/Caches/ironroad-<card>)')
    parser.add_argument('--before', type=Path, help='the Ironroad.app of the release before, built signed for the Simulator, to update from')
    parser.add_argument('--server', type=Path, help="the built ironroad-qa-server (from the card's Scratch folder, or .build)")


def main(options: argparse.Namespace) -> None:
    began, those = time.monotonic(), chosen(options)
    for test in unlisted():
        print(f'NOT LISTED    {test} needs a practice server too: give it a row in {Path(__file__).name}.', flush=True)
    if not those:
        print('This branch changed nothing that a journey goes through.')
        return
    if options.list:
        print('\n'.join(map(label, those)))
        return
    node = options.node or node_of_branch()
    require(re.fullmatch(r'[a-z0-9]+(-[a-z0-9]+)+', node), 'this branch is not named after a roadmap card, so name one with --node.')
    drive = storage.VOLUME / 'MacOffload/Development/Scratch/ironroad'
    scratch = (drive if drive.is_dir() else REPOSITORY / '.build') / node
    output = scratch / 'journeys' / f'{datetime.now():%Y%m%d-%H%M%S}'
    output.mkdir(parents=True)
    derived_data = (options.derived_data or Path.home() / f'Library/Caches/ironroad-{node}').resolve()
    if options.build:
        build(derived_data, scratch)
    server = options.server or find_server(scratch)
    require_app(derived_data)
    if options.before:
        require_signed(options.before)
    lanes, load = 2, os.getloadavg()[0]
    if load > BUSY:
        lanes = 1
        print(f'This Mac is busy (load {load:.0f}), so they run one at a time.', flush=True)
    with tempfile.TemporaryDirectory(prefix='ironroad-journeys-') as folder:
        subprocess.run([str(REPOSITORY / 'tools/scripts/make-qa-certificate.sh'), folder], check=True, capture_output=True, timeout=60)
        run = Run(node, runnable(server, Path(folder)), derived_data, Path(folder), output, options.before)
        run.all(those, lanes)
    for journey in those:
        if journey not in run.passed:
            print(f'NOT RUN       {label(journey)}', flush=True)
    passed = sum(run.passed.values())
    print(f'{passed} of {len(those)} passed, in {(time.monotonic() - began) / 60:.1f} minutes. Logs, which hold keys: {output}', flush=True)
    if passed < len(those):
        raise SystemExit(1)
