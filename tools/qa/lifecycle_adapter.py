#!/usr/bin/env python3
"""Ironroad's separately trusted launcher for the installed common lifecycle.

No checkout is used as the Foundry trust anchor. The caller trusts this source;
only the internal verifier authenticates shared runtime bytes. Native and hosted
qualification are distinct from the fake-core tests in this repository.
"""
from contextlib import contextmanager
from dataclasses import asdict
import argparse
import math
import os
from pathlib import Path
import pwd
import runpy
import signal
import stat
import subprocess
import sys
import time
import threading
import uuid

ROOT = Path(__file__).resolve().parents[2]
ENTRIES = {
    'notification': 'tools/qa/check_notification_surfaces.py',
    'workout': 'tools/qa/check_workout_phone.py',
    'watch_capture': 'tools/design/capture_watch_master.py',
    'kinetic_forge': 'tools/design/capture_kinetic_forge.py',
    'diary': 'tools/design/diary_celebration_compare.py',
    'bonus_weekend': 'tools/qa/capture_bonus_weekend.py',
    'new_best': 'tools/qa/capture_new_best_candidate.py',
}


class AdapterHold(RuntimeError):
    """A required ownership or platform capability has not been established."""


@contextmanager
def _authenticated():
    if not sys.flags.isolated or not sys.flags.no_site:
        raise AdapterHold('Use the isolated launcher (-I -S -B).')
    home = Path(pwd.getpwuid(os.getuid()).pw_dir)
    verifier = home / '.claude/state/lifecycle-verifier.py'
    # The installed internal file is the trust anchor. Refuse path redirection,
    # writable ancestors, foreign ownership and an SSD-local replacement before
    # executing any verifier byte. Installation/digest qualification belongs to C3.
    for path in (verifier, *verifier.parents):
        info = path.lstat()
        if path.resolve() != path or stat.S_ISLNK(info.st_mode):
            raise AdapterHold('Internal verifier path is redirected.')
        if path == verifier or path.is_relative_to(home):
            if info.st_uid != os.getuid() or info.st_mode & 0o022:
                raise AdapterHold('Internal verifier ownership/mode unsupported.')
        if path == home:
            break
    if verifier.stat().st_dev != home.stat().st_dev or verifier.stat().st_nlink != 1:
        raise AdapterHold('Verifier must be an internal private file.')
    trusted = runpy.run_path(str(verifier))
    release = trusted['verify_release'](home / '.claude/state/fleet-storage-policy.json')
    with trusted['authenticated_imports'](release):
        yield release


class FinalizedExit(Exception):
    """An admission/entered-context failure already has a terminal core outcome."""
    def __init__(self, code):
        self.code = code
        super().__init__(f'lifecycle finalized with exit {code}')


class AdmissionSignal(BaseException):
    def __init__(self, signum):
        self.signum = signum
        super().__init__(f'admission cancelled by signal {signum}')


def _outcome(exc):
    if isinstance(exc, KeyboardInterrupt):
        return None, int(signal.SIGINT)
    if isinstance(getattr(exc, 'signum', None), int):
        return None, int(exc.signum)
    if isinstance(exc, subprocess.CalledProcessError):
        code = exc.returncode
    elif isinstance(exc, SystemExit) and isinstance(exc.code, int):
        code = exc.code
    else:
        code = 1
    return (None, -code) if code < 0 else (code, None)


@contextmanager
def _admitted_run(factory):
    """Bridge begin to core context handlers without a default-signal interval.

    Handlers are process-wide: defer first, then block this main thread. This
    also covers process-directed signals delivered to an existing unmasked
    thread. Python dispatches the deferring handler on the main thread without
    raising through partially completed admission. Once the core enters, its
    handlers own cancellation; normalize every exception before its first exit.
    """
    if threading.current_thread() is not threading.main_thread():
        raise AdapterHold('Lifecycle admission requires the main Python thread.')
    signals = (signal.SIGINT, signal.SIGTERM)
    previous_handlers = {sig: signal.getsignal(sig) for sig in signals}
    deferred = []
    previous_mask = None
    run = None
    def defer(signum, frame):
        if not deferred:
            deferred.append(signum)
    try:
        for sig in signals:
            signal.signal(sig, defer)
        previous_mask = signal.pthread_sigmask(signal.SIG_BLOCK, signals)
        run = factory()
        try:
            with run:
                try:
                    if deferred:
                        raise AdmissionSignal(deferred[0])
                    signal.pthread_sigmask(signal.SIG_SETMASK, previous_mask)
                    yield run
                except FinalizedExit:
                    raise
                except BaseException as exc:
                    raise FinalizedExit(run.finish(*_outcome(exc)).cli_exit) from exc
        except FinalizedExit:
            raise
        except BaseException as exc:
            # Includes cancellation during __enter__ while another thread can
            # receive a process-directed signal. The context already exists.
            raise FinalizedExit(run.finish(*_outcome(exc)).cli_exit) from exc
    finally:
        try:
            if run is not None:
                run.finish(0)  # idempotent; preserves the first recorded outcome
        finally:
            # Drain pending admission/cleanup signals under our deferrer before
            # restoring the caller's handlers; no default TERM may skip cleanup.
            for sig in signals:
                signal.signal(sig, defer)
            try:
                if previous_mask is not None:
                    signal.pthread_sigmask(signal.SIG_SETMASK, previous_mask)
            finally:
                for sig, handler in previous_handlers.items():
                    signal.signal(sig, handler)


@contextmanager
def _owning_run(assessment):
    with _authenticated():
        from foundry.run_lifecycle import RunContext, configured_projects
        # This is the agreed C1 API, deliberately no locally invented caps or
        # single-project inventory fallback while its release is unavailable.
        try:
            from foundry.project_inventory import load_budget
        except ImportError as exc:
            raise AdapterHold('C1 validated project inventory/budget provider is unavailable.') from exc
        views = configured_projects()
        matches = [view for view in views if view.project.name == 'ironroad']
        if len(matches) != 1 or len(matches[0].run_roots) != 1:
            raise AdapterHold('Ironroad requires one validated configured run root.')
        view = matches[0]
        budget = load_budget(view.project, assessment)
        head = subprocess.check_output(['git','-C',str(ROOT),'rev-parse','HEAD'], text=True).strip()
        branch = subprocess.check_output(['git','-C',str(ROOT),'branch','--show-current'], text=True).strip()
        with _admitted_run(lambda: RunContext.begin('ironroad', head, branch, None,
                view.run_roots[0] / uuid.uuid4().hex, budget, projects=views)) as run:
            yield run


def _environment(run):
    root = run.record_path.parent
    for name in ('tmp', 'work', 'cache'):
        run.register_output(name, 'disposable')
    env = dict(os.environ)
    env.update(TMPDIR=str(root / 'tmp'), FOUNDRY_RUN_ROOT=str(root),
        FOUNDRY_RECORD=str(run.record_path), FOUNDRY_WORK_DIR=str(root / 'work'),
        XDG_CACHE_HOME=str(root / 'cache'), PYTHONDONTWRITEBYTECODE='1',
        COMPILATION_CACHE_ENABLE_CACHING='NO')
    return env


def _perform(run, operation):
    # The owning scope has already entered the core context. Catch here so its
    # idempotent __exit__/finish cannot cache a generic 1 before normalization.
    try:
        rc = operation()
        outcome = (None, -rc) if rc < 0 else (rc, None)
    except BaseException as exc:
        outcome = _outcome(exc)
        print(f'Lifecycle hold: {type(exc).__name__}: {str(exc)[:1000]}', file=sys.stderr)
    return run.finish(*outcome).cli_exit


def run_private(argv_factory, *, runtime, device_type, budget) -> int:
    """Allocate before callback; finish within the authenticated runtime scope."""
    try:
        with _owning_run(budget) as run:
            def payload():
                uid = run.create_device(runtime, device_type)
                env = _environment(run)
                argv = argv_factory(uid)
                if not isinstance(argv, list) or not argv or not all(isinstance(a, str) for a in argv):
                    raise AdapterHold('argv_factory must return a nonempty list of strings.')
                return run.execute(argv, env, 'command.log')
            return _perform(run, payload)

    except FinalizedExit as exc:
        return exc.code


def _scope(scope, seconds):
    if not isinstance(scope, dict) or set(scope) != {'operations','app_ids','exclusive'}:
        raise AdapterHold('Exact borrowed mutation scope required.')
    operations = scope['operations']
    if (not isinstance(operations, list) or not operations or
            any(op not in ('boot','shutdown','launch','terminate') for op in operations)):
        raise AdapterHold('unsupported borrowed mutation operation')
    if scope['exclusive'] is not True or not isinstance(scope['app_ids'], list):
        raise AdapterHold('Exact exclusive app scope required.')
    if not isinstance(seconds, (int,float)) or not math.isfinite(seconds) or not 0 < seconds <= 86400:
        raise AdapterHold('A finite borrowed lease of at most one day is required.')


def run_borrowed(argv_factory, *, udid, mutation_scope, lease_seconds, budget) -> int:
    """Only exact core mutation operations; never execute an opaque borrowed script.

    Payload launch arguments, install/uninstall, keychain, app-container writes and
    screenshot/video helpers need additional reviewed core operations. A lease is
    not authorization to bypass those operations through subprocess.
    """
    _scope(mutation_scope, lease_seconds)
    try:
        with _owning_run(budget) as run:
            def payload():
                uid = run.borrow_device(udid, mutation_scope, lease_seconds)
                argv = argv_factory(uid)
                if (not isinstance(argv,list) or len(argv) not in (4,5) or
                        argv[:2] != ['xcrun','simctl'] or argv[3] != uid):
                    raise AdapterHold('unsupported borrowed payload; use one exact core mutation')
                op = argv[2]
                app = argv[4] if len(argv) == 5 else None
                if op not in mutation_scope['operations'] or (
                        op in ('launch','terminate') and app not in mutation_scope['app_ids']):
                    raise AdapterHold('Borrowed payload is outside the exact mutation scope.')
                run.manager.mutate_device(uid, op, app_id=app)
                return 0
            return _perform(run, payload)

    except FinalizedExit as exc:
        return exc.code


def _capture_export_gate():
    raise AdapterHold('Capture export prerequisite: optional captures must be selected and bounded '
                      'after core writer quiescence; no capture or device was allocated by this entry.')


def _worker(name, uid, payload):
    """Accept only the exact registered child of a live owning receipt."""
    with _authenticated():
        from foundry.run_records import read_record_file, ProcessIdentity
        from foundry.run_resources import MacProbe
        root = Path(os.environ['FOUNDRY_RUN_ROOT'])
        record = Path(os.environ['FOUNDRY_RECORD'])
        if root.resolve() != root or record != root / '.teardown.json':
            raise AdapterHold('Worker receipt/root mismatch.')
        life = read_record_file(record)['lifecycle']
        probe = MacProbe()
        actor = probe.identity(os.getpid())
        if actor is None or probe.identity(life['owner']['pid']) != ProcessIdentity(**life['owner']):
            raise AdapterHold('Worker/owner birth identity unavailable.')
        processes = [r for r in life['resources'] if r['kind'] == 'process'
                     and r['identity'] == asdict(actor) and r['state'] == 'OWNED']
        devices = [r for r in life['resources'] if r['kind'] == 'device'
                   and r['ownership'] == 'private' and r['state'] == 'OWNED'
                   and r['identity']['uuid'] == uid]
        if (len(processes) != 1 or len(devices) != 1 or life['state'] != 'RUNNING'
                or not life['lease']['heartbeat_at'] <= time.time() < life['lease']['expires_at']):
            raise AdapterHold('No exact registered worker/private device authority.')
        actual = [d for d in probe.devices() if d['udid'] == uid]
        expected_device = devices[0]['identity']
        if len(actual) != 1 or any(actual[0].get(field) != expected_device[field]
                                  for field in ('name','runtime','device_type')):
            raise AdapterHold('Private device registry identity changed.')
        # No source-selected device, internal temporary fallback or durable output
        # destination survives this boundary. Full capture output is disposable;
        # optional evidence export needs the reviewed post-stop core prerequisite.
        root_stat = root.lstat()
        expected = life['root_identity']
        if any(expected[key] != (stat.S_IMODE(root_stat.st_mode) if key == 'mode' else getattr(root_stat, attr)) for key,attr in
               [('device','st_dev'),('inode','st_ino'),('uid','st_uid'),('mode','st_mode')]):
            raise AdapterHold('Worker root identity changed.')
        _capture_export_gate()
        output = root / 'work' / 'capture'
        private_app = None
        if '--lifecycle-app' in payload:
            index = payload.index('--lifecycle-app')
            private_app = Path(payload[index + 1]).resolve(strict=True)
            payload = payload[:index] + payload[index + 2:]
        payload = _private_arguments(name, uid, output, payload)
        subprocess.run(['xcrun','simctl','boot',uid], check=True)
        subprocess.run(['xcrun','simctl','bootstatus',uid,'-b'], check=True)
        if private_app is not None:
            subprocess.run(['codesign','--verify','--deep','--strict',str(private_app)], check=True)
            subprocess.run(['xcrun','simctl','install',uid,str(private_app)], check=True)
        sys.argv = [str(ROOT / ENTRIES[name]), *payload]
        runpy.run_path(sys.argv[0], run_name='__main__', init_globals={
            '_IRONROAD_MANAGED_WORKER': {'uuid':uid,'root':root,'output':output}})
        return 0


def _private_arguments(name, uid, output, argv):
    replacements = {
        'notification': {'--template-simulator':uid,'--derived-data':str(output.parent / 'DerivedData'),
                         '--output-prefix':str(output.parent / 'result')},
        'workout': {'--simulator':uid,'--derived-data':str(output.parent / 'DerivedData'),
                    '--output-prefix':str(output.parent / 'result')},
        'watch_capture': {'--device':uid,'--out':str(output)},
        'bonus_weekend': {'--udid':uid,'--output':str(output)},
        'new_best': {'--simulator':uid,'--output':str(output)},
        'diary': {'--device':uid,'--out':str(output)},
    }.get(name, {})
    result = []
    i = 0
    while i < len(argv):
        key = argv[i].split('=',1)[0]
        if key in replacements:
            i += 1 if '=' in argv[i] else 2
        else:
            result.append(argv[i]); i += 1
    for key,value in replacements.items():
        result.extend([key,value])
    return result


def _validate_diary_payload(payload):
    # Parse the supported payload before admission, using the same option names
    # as the worker with abbreviations disabled. Equals spellings normalize here.
    if not payload or payload[0] not in ('app', 'casket'):
        raise AdapterHold('diary: ref/compose/overlay producers need separate non-device enrollment.')
    parser = argparse.ArgumentParser(prog='diary lifecycle payload', allow_abbrev=False)
    parser.add_argument('command', choices=('app', 'casket'))
    parser.add_argument('--device')
    parser.add_argument('--out', type=Path)
    parser.add_argument('--wait', type=float)
    parser.add_argument('--only', nargs='*')
    parser.add_argument('--before-roadwarden', type=Path)
    parser.add_argument('--before-sealed', type=Path)
    options = parser.parse_args(payload)
    if options.before_roadwarden is not None or options.before_sealed is not None:
        raise AdapterHold('diary comparison requires a qualified Pillow payload interpreter.')


def entry(name, argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    if not sys.flags.isolated or not sys.flags.no_site:
        os.execv(sys.executable, [sys.executable,'-I','-S','-B',str(Path(__file__).resolve()),
                                 '--entry',name,*argv])
        raise AdapterHold('Interpreter replacement unexpectedly returned.')
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument('--runtime', required=True)
    parser.add_argument('--device-type', required=True)
    parser.add_argument('--assessment', type=Path, required=True)
    parser.add_argument('--private-app', type=Path)
    parser.add_argument('--borrowed-udid')
    parser.add_argument('--mutation-scope', type=Path)
    parser.add_argument('--lease-seconds', type=float)
    options, payload = parser.parse_known_args(argv)
    if options.borrowed_udid:
        # Every maintained native entry uses extra launch args and/or installation,
        # container access, keychain, screenshots or native tests. None is the
        # core's qualified single-mutation grammar.
        raise AdapterHold(f'{name}: borrowed native payload effects are unsupported; no device mutation occurred.')
    if name in ('notification','workout'):
        raise AdapterHold(f'{name}: caller prebuilt DerivedData cannot be adopted; '
                          'the new owned build/test producer and output grammar need qualification.')
    if name == 'fight':
        raise AdapterHold('fight: the owned native build/test producer and output grammar need qualification. '
                          'No build or device allocated.')
    if name in ('kinetic_forge','diary'):
        if options.private_app is None:
            raise AdapterHold(f'{name}: --private-app must name a signed simulator app input.')
        if name == 'diary':
            _validate_diary_payload(payload)
        payload = ['--lifecycle-app',str(options.private_app.resolve(strict=True)),*payload]
    if name not in ENTRIES:
        raise AdapterHold('Unknown entry point.')
    if name in ('watch_capture','bonus_weekend','new_best') and not any(
            arg == '--app' or arg.startswith('--app=') for arg in payload):
        raise AdapterHold('An explicit --app input is required for private capture.')
    _capture_export_gate()


def main(argv=None):
    args = list(sys.argv[1:] if argv is None else argv)
    try:
        if len(args) >= 3 and args[0] == '--worker' and args[1] in ENTRIES:
            return _worker(args[1], str(uuid.UUID(args[2])), args[3:])
        if len(args) >= 2 and args[0] == '--entry':
            return entry(args[1],args[2:])
        raise AdapterHold('Select a maintained --entry launcher.')
    except subprocess.CalledProcessError as exc:
        return exc.returncode if exc.returncode >= 0 else 128 - exc.returncode
    except (Exception, KeyboardInterrupt) as exc:
        print(f'Lifecycle hold: {type(exc).__name__}: {str(exc)[:1000]}',file=sys.stderr)
        return 130 if isinstance(exc,KeyboardInterrupt) else 1


if __name__ == '__main__':
    raise SystemExit(main())
