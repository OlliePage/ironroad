"""Synthetic boundary tests. No simulator, native build or installed release used."""
from contextlib import contextmanager
from pathlib import Path
import importlib.util
import runpy
import sys
from types import SimpleNamespace
from unittest.mock import patch

import pytest

ROOT = Path(__file__).resolve().parents[2]
ADAPTER = ROOT / 'tools/qa/lifecycle_adapter.py'
ENTRIES = {
    'notification': 'tools/qa/check_notification_surfaces.py',
    'workout': 'tools/qa/check_workout_phone.py',
    'watch_capture': 'tools/design/capture_watch_master.py',
    'kinetic_forge': 'tools/design/capture_kinetic_forge.py',
    'diary': 'tools/design/diary_celebration_compare.py',
    'bonus_weekend': 'tools/qa/capture_bonus_weekend.py',
    'new_best': 'tools/qa/capture_new_best_candidate.py',
}
UID = '11111111-1111-4111-8111-111111111111'


def adapter():
    spec = importlib.util.spec_from_file_location('ironroad_test_adapter', ADAPTER)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


@pytest.mark.parametrize('entry,path', ENTRIES.items())
def test_entry_delegates_before_any_native_effect(entry, path):
    original = runpy.run_path
    called = []
    def dispatch(name, *args, **kwargs):
        called.append(name)
        raise SystemExit(65)
    def loader(path, *args, **kwargs):
        if Path(path) == ADAPTER:
            return {'entry': dispatch}
        return original(path, *args, **kwargs)
    with patch('runpy.run_path', side_effect=loader), patch.object(sys, 'argv', [path]), \
            patch('subprocess.run', side_effect=AssertionError('unmanaged native command')), \
            pytest.raises(SystemExit) as result:
        original(ROOT / path, run_name='__main__')
    assert result.value.code == 65
    assert called == [entry]


def test_fight_shell_delegates_and_preserves_exit(tmp_path):
    import os
    import subprocess
    script = ROOT / 'scripts/fight-acceptance.sh'
    assert 'lifecycle_adapter.py' in script.read_text()
    fake = tmp_path / 'python'
    fake.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$FAKE_ARGS"\nexit 65\n')
    fake.chmod(0o700)
    result = subprocess.run(['bash', str(script), 'win'], env={**os.environ,
        'IRONROAD_LIFECYCLE_PYTHON': str(fake), 'FAKE_ARGS': str(tmp_path / 'args')})
    assert result.returncode == 65
    assert '--entry\nfight\nwin' in (tmp_path / 'args').read_text()
    assert 'booted' not in script.read_text()
    assert '|| true' not in script.read_text()


class FakeRun:
    def __init__(self, *, failure=None, cleanup='CLEANED'):
        self.events = []
        self.failure = failure
        self.cleanup = cleanup
        self.result = None
        self.record_path = Path('/fixture/run/.teardown.json')
        self.manager = SimpleNamespace(mutate_device=self.mutate)
    def __enter__(self): return self
    def __exit__(self, kind, exc, tb):
        self.finish(1 if exc else 0)
    def create_device(self, runtime, device_type):
        self.events.append('create')
        if self.failure == 'create': raise RuntimeError('create failed')
        return UID
    def borrow_device(self, uid, scope, seconds):
        self.events.append('borrow')
        if self.failure == 'caller': raise RuntimeError('active caller')
        return uid
    def register_output(self, name, kind): self.events.append(('output', name, kind))
    def execute(self, argv, env, log_name):
        self.events.append(('execute', argv, env))
        return 65
    def mutate(self, uid, operation, **kwargs): self.events.append(('mutate', uid, operation))
    def finish(self, rc, signal=None):
        self.events.append(('finish', rc, signal))
        if self.result is None:
            self.result = SimpleNamespace(cli_exit=128 + signal if signal else (rc or (1 if self.cleanup == 'HELD' else 0)))
        return self.result


def fake_boundary(module, run):
    @contextmanager
    def scope(budget):
        run.events.append('begin')
        with module._admitted_run(lambda: run) as admitted:
            yield admitted
    return patch.object(module, '_owning_run', scope)


@pytest.mark.parametrize('failure,cleanup', [(None,'CLEANED'), ('create','CLEANED'), (None,'HELD')])
def test_private_original_failure_and_create_failure_finalize(failure, cleanup):
    mod = adapter(); run = FakeRun(failure=failure, cleanup=cleanup)
    seen = []
    def argv(uid): seen.append(uid); return ['fixture', uid]
    with fake_boundary(mod, run):
        rc = mod.run_private(argv, runtime='runtime', device_type='phone', budget={})
    assert rc == (1 if failure else 65)
    assert run.events[0] == 'begin'
    assert any(isinstance(e, tuple) and e[0] == 'finish' for e in run.events)
    assert seen == ([] if failure else [UID])
    assert not any('delete' in str(e) for e in run.events)


@pytest.mark.parametrize('operation', ['install', 'uninstall', 'keychain', 'container-write'])
def test_unsupported_borrowed_scope_never_allocates(operation):
    mod = adapter()
    with patch.object(mod, '_owning_run', side_effect=AssertionError('allocated')):
        with pytest.raises(mod.AdapterHold, match='unsupported'):
            mod.run_borrowed(lambda uid: ['fixture',uid], udid=UID,
                mutation_scope={'operations':[operation], 'app_ids':['uk.co.ollie.ironroad'], 'exclusive':True},
                lease_seconds=60, budget={})


def test_missing_borrowed_scope():
    mod = adapter()
    with pytest.raises(mod.AdapterHold):
        mod.run_borrowed(lambda uid: [], udid=UID, mutation_scope=None, lease_seconds=60, budget={})


def test_borrowed_active_caller_finalizes_without_payload():
    mod = adapter(); run = FakeRun(failure='caller')
    with fake_boundary(mod, run):
        rc = mod.run_borrowed(lambda uid: pytest.fail('payload reached'), udid=UID,
            mutation_scope={'operations':['launch'], 'app_ids':['uk.co.ollie.ironroad'], 'exclusive':True},
            lease_seconds=60, budget={})
    assert rc == 1
    assert not any('execute' in str(e) or 'delete' in str(e) for e in run.events)


def test_borrowed_payload_cannot_escape_operation_scope():
    mod = adapter(); run = FakeRun()
    with fake_boundary(mod, run):
        rc = mod.run_borrowed(lambda uid: ['xcrun','simctl','uninstall',uid,'uk.co.ollie.ironroad'],
            udid=UID, mutation_scope={'operations':['launch'], 'app_ids':['uk.co.ollie.ironroad'],
            'exclusive':True}, lease_seconds=60, budget={})
    assert rc == 1
    assert not any('execute' in str(e) or 'mutate' in str(e) for e in run.events)


def test_isolated_launcher_and_no_environment_release_selection():
    mod = adapter()
    class Executed(BaseException): pass
    with patch.object(mod.sys, 'flags', SimpleNamespace(isolated=0, no_site=0)), \
            patch.object(mod.os, 'execv', side_effect=Executed) as call, pytest.raises(Executed):
        mod.entry('watch_capture', ['--app', 'app'])
    argv = call.call_args.args[1]
    assert argv[1:4] == ['-I','-S','-B']
    assert argv[4] == str(ADAPTER)


def test_private_arguments_replace_every_user_device_and_output():
    mod = adapter()
    result = mod._private_arguments('watch_capture', UID, Path('/owned/capture'),
        ['--device=foreign','--out','/foreign','--app','/protected/input.app','--size','46mm'])
    assert 'foreign' not in ' '.join(result)
    assert result[-4:] == ['--device',UID,'--out','/owned/capture']
    assert '/protected/input.app' in result


@pytest.mark.parametrize('name', list(ENTRIES) + ['fight'])
def test_all_native_borrowed_entries_refuse_before_allocation(name, tmp_path):
    mod = adapter()
    with patch.object(mod.sys, 'flags', SimpleNamespace(isolated=1, no_site=1, ignore_environment=1)), \
            patch.object(mod, '_owning_run', side_effect=AssertionError('allocated')), \
            pytest.raises(mod.AdapterHold, match='borrowed native payload effects'):
        mod.entry(name, ['--runtime','r','--device-type','t','--assessment',str(tmp_path/'absent'),
                         '--borrowed-udid',UID])


def test_pytest_template_uses_profile_and_explicit_bounds():
    template = runpy.run_path(str(ADAPTER.with_name('lifecycle_templates.py')))
    argv = template['command']('pytest-run', project='ironroad', source_head='a'*40,
        branch='Codex/fixture', budget=Path('/policy/budget.json'),
        interpreter=Path('/qualified/venv/bin/python'),max_entries=5000,max_depth=20,
        scan_seconds=8,arguments=['tools/qa/test_lifecycle_adapter.py','-q'])
    assert argv[0] == 'pytest-run'
    assert argv[argv.index('--')+1:] == ['tools/qa/test_lifecycle_adapter.py','-q']
    assert '-m' not in argv
    assert '--max-entries' in argv and '--scan-seconds' in argv
    with pytest.raises(ValueError,match='assessments'):
        template['command']('pytest-run',project='ironroad',source_head='a'*40,
            branch='Codex/test',budget=Path('/budget'),interpreter=Path('/venv/bin/python'),
            arguments=['test.py'])


def test_failed_evidence_export_changes_success_but_preserves_failure():
    mod = adapter(); run = FakeRun(cleanup='HELD')
    with fake_boundary(mod,run):
        assert mod.run_private(lambda uid:['fixture',uid],runtime='r',device_type='t',budget={}) == 65
    run = FakeRun(cleanup='HELD'); run.execute = lambda *args: 0
    with fake_boundary(mod,run):
        assert mod.run_private(lambda uid:['fixture',uid],runtime='r',device_type='t',budget={}) == 1


def test_cancellation_uses_common_finish():
    mod = adapter(); run = FakeRun()
    def cancelled(uid): raise KeyboardInterrupt()
    with fake_boundary(mod,run):
        mod.run_private(cancelled,runtime='r',device_type='t',budget={})
    assert ('finish',None,2) in run.events


def test_worker_native_exit_is_not_replaced_by_generic_error():
    import subprocess
    mod = adapter()
    with patch.object(mod,'_worker',side_effect=subprocess.CalledProcessError(65,['native'])):
        assert mod.main(['--worker','watch_capture',UID]) == 65


@pytest.mark.parametrize('fault', [None,'owner','worker','device','lease','root'])
def test_worker_rechecks_owning_receipt_before_native_effect(tmp_path, fault):
    from contextlib import nullcontext
    from dataclasses import dataclass, asdict
    import os
    import stat
    import time
    from types import ModuleType
    mod = adapter()
    @dataclass(frozen=True)
    class Identity:
        pid: int
        birth_sec: int
    actor = Identity(os.getpid(),123)
    owner = Identity(1,234)
    root = tmp_path
    info = root.stat()
    device = {'uuid':UID,'name':'fixture-private','runtime':'r','device_type':'t'}
    life = {'owner':asdict(owner),'state':'RUNNING',
        'lease':{'heartbeat_at':time.time()-1,'expires_at':time.time()+60},
        'root_identity':{'device':info.st_dev,'inode':info.st_ino,'uid':info.st_uid,
                         'mode':stat.S_IMODE(info.st_mode)},
        'resources':[{'kind':'process','state':'OWNED','identity':asdict(actor)},
                     {'kind':'device','state':'OWNED','ownership':'private','identity':device}]}
    if fault == 'worker': life['resources'][0]['identity']['birth_sec'] += 1
    if fault == 'device': life['resources'][1]['identity'] = {**device,'name':'changed'}
    if fault == 'lease': life['lease']['expires_at'] = 1
    if fault == 'root': life['root_identity']['inode'] += 1
    records = ModuleType('foundry.run_records')
    records.read_record_file = lambda path: {'lifecycle':life}
    records.ProcessIdentity = Identity
    resources = ModuleType('foundry.run_resources')
    resources.MacProbe = lambda: SimpleNamespace(
        identity=lambda pid: actor if pid == actor.pid else (None if fault == 'owner' else owner),
        devices=lambda: [{'udid':UID,**{k:v for k,v in device.items() if k != 'uuid'}}])
    with patch.dict(sys.modules, {'foundry':ModuleType('foundry'),
            'foundry.run_records':records,'foundry.run_resources':resources}), \
            patch.object(mod,'_authenticated',lambda:nullcontext()), \
            patch.dict(os.environ,{'FOUNDRY_RUN_ROOT':str(root),'FOUNDRY_RECORD':str(root/'.teardown.json')}), \
            patch.object(mod.subprocess,'run') as native, \
            patch.object(mod.runpy,'run_path') as worker, patch.object(sys,'argv',[]):
        if fault:
            with pytest.raises(mod.AdapterHold): mod._worker('watch_capture',UID,['--app','input'])
            native.assert_not_called(); worker.assert_not_called()
        else:
            with pytest.raises(mod.AdapterHold,match='Capture export prerequisite'):
                mod._worker('watch_capture',UID,['--app','input'])
            native.assert_not_called(); worker.assert_not_called()


def test_private_capture_requires_explicit_app_input(tmp_path):
    mod = adapter()
    with patch.object(mod.sys,'flags',SimpleNamespace(isolated=1,no_site=1,ignore_environment=1)), \
            pytest.raises(mod.AdapterHold,match='explicit --app'):
        mod.entry('bonus_weekend',['--runtime','r','--device-type','t',
                                  '--assessment',str(tmp_path/'absent')])


@pytest.mark.parametrize('path', ENTRIES.values())
def test_importing_entry_source_has_no_native_effect(path):
    with patch('subprocess.run',side_effect=AssertionError('effect during import')), \
            patch('subprocess.check_output',side_effect=AssertionError('effect during import')), \
            patch.object(sys,'argv',['fixture']):
        runpy.run_path(str(ROOT/path),run_name='fixture_import')
