"""Review regressions; cached-finalizer contract is pinned to Foundry 0c3cfa10363d.

These fakes model the first-result cache and context exit ordering explicitly.
They do not authenticate or qualify an installed release or any native producer.
"""
from contextlib import contextmanager
from pathlib import Path
import importlib.util
import signal
import subprocess
import sys
from types import SimpleNamespace
from unittest.mock import patch

import pytest

ADAPTER = Path(__file__).with_name('lifecycle_adapter.py')
UID = '11111111-1111-4111-8111-111111111111'


def adapter():
    spec = importlib.util.spec_from_file_location('review_adapter', ADAPTER)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class CachedRun:
    """Pinned __exit__ policy and first finish caching, with fake resources."""
    def __init__(self, original=None):
        self.result = None
        self.original = original
        self.record_path = Path('/owned/fixture/.teardown.json')
        self.events = []
    def __enter__(self):
        self.events.append('enter'); return self
    def __exit__(self, kind, exc, tb):
        self.events.append('exit')
        if isinstance(exc,KeyboardInterrupt): self.finish(None,signal.SIGINT)
        elif exc is not None: self.finish(1)
        else: self.finish(*(self.original or (0,None)))
        return False
    def finish(self, rc, signum=None):
        if self.result is None:
            rc,signum = self.original or (rc,signum)
            self.events.append(('first_finish',rc,signum))
            self.result=SimpleNamespace(cli_exit=128+signum if signum else rc)
        return self.result
    def register_output(self,name,kind): self.events.append(('output',name,kind))


@pytest.mark.parametrize('error,expected',[
    (subprocess.CalledProcessError(65,['simctl']),65),
    (subprocess.CalledProcessError(-15,['simctl']),143),
    (SystemExit(65),65), (KeyboardInterrupt(),130)])
def test_known_failure_normalized_before_cached_exit(error,expected):
    mod=adapter(); run=CachedRun()
    def operation():raise error
    with run:
        assert mod._perform(run,operation)==expected
    assert run.result.cli_exit==expected


def test_first_recorded_failure_survives_later_mutation_error():
    mod=adapter(); run=CachedRun(original=(65,None))
    def operation():raise subprocess.CalledProcessError(70,['simctl'])
    with run:
        assert mod._perform(run,operation)==65


def test_outer_launcher_replaces_pid():
    mod=adapter()
    class Executed(BaseException):pass
    with patch.object(mod.sys,'flags',SimpleNamespace(isolated=0,no_site=0)), \
            patch.object(mod.os,'execv',side_effect=Executed) as execute, \
            patch.object(mod.subprocess,'call',side_effect=AssertionError('outer waiter remains')), \
            pytest.raises(Executed):
        mod.entry('watch_capture',['--app','fixture'])
    argv=execute.call_args.args[1]
    assert argv[1:4]==['-I','-S','-B']
    assert execute.call_args.args[0]==argv[0]


def test_capture_is_disposable_not_required_evidence():
    mod=adapter();run=CachedRun();mod._environment(run)
    assert not any(e[0]=='output' and e[2]=='evidence' for e in run.events if isinstance(e,tuple))


@pytest.mark.parametrize('option',[
    '--before-roadwarden','--before-roadwarden=/input.png',
    '--before-road=/input.png','--before-sealed=/input.png','--before-s','--bef=/input.png'])
def test_diary_comparison_spelling_refused_before_allocation(tmp_path,option):
    mod=adapter();app=tmp_path/'app';app.mkdir();assessment=tmp_path/'assessment';assessment.write_text('{}')
    payload=[option]+(['/input.png'] if '=' not in option else [])
    with patch.object(mod.sys,'flags',SimpleNamespace(isolated=1,no_site=1,ignore_environment=1)), \
            patch.object(mod,'run_private',side_effect=AssertionError('allocation reached')), \
            pytest.raises((mod.AdapterHold,SystemExit)) as result:
        mod.entry('diary',['--runtime','r','--device-type','t','--assessment',str(assessment),
            '--private-app',str(app),'casket',*payload])
    assert 'comparison' in str(result.value) or result.value.code==2


def test_admission_handoff_always_finalizes_and_restores_handlers():
    mod=adapter();run=CachedRun(); before={s:signal.getsignal(s) for s in (signal.SIGINT,signal.SIGTERM)}
    with mod._admitted_run(lambda:run):
        pass
    assert run.result.cli_exit==0
    assert before=={s:signal.getsignal(s) for s in before}


def test_admission_exception_preserves_code_before_exit():
    mod=adapter();run=CachedRun()
    with pytest.raises(mod.FinalizedExit) as result:
        with mod._admitted_run(lambda:run):
            raise SystemExit(65)
    assert result.value.code==65
    assert run.events.index(('first_finish',65,None)) < run.events.index('exit')


@pytest.mark.parametrize('mode',['missing','reject'])
def test_c1_provider_rejects_before_begin(mode):
    from contextlib import nullcontext
    from types import ModuleType
    mod=adapter()
    package=ModuleType('foundry');package.__path__=[]
    lifecycle=ModuleType('foundry.run_lifecycle')
    begin=[]
    lifecycle.RunContext=SimpleNamespace(begin=lambda *a,**kw:begin.append(True))
    lifecycle.configured_projects=lambda:[SimpleNamespace(project=SimpleNamespace(name='ironroad'),run_roots=[Path('/configured')])]
    modules={'foundry':package,'foundry.run_lifecycle':lifecycle}
    if mode=='reject':
        provider=ModuleType('foundry.project_inventory')
        def reject(*args):raise ValueError('validated policy rejects assessment')
        provider.load_budget=reject;modules['foundry.project_inventory']=provider
    with patch.dict(sys.modules,modules),patch.object(mod,'_authenticated',lambda:nullcontext()), \
            pytest.raises((mod.AdapterHold,ValueError)):
        with mod._owning_run({'internal_additional':1,'external_additional':2}):
            pytest.fail('admitted without validated provider')
    assert not begin


@pytest.mark.parametrize('name,extra',[
    ('watch_capture',['--app','input.app']),('bonus_weekend',['--app','input.app']),
    ('new_best',['--app','input.app']),('kinetic_forge',[]),('diary',['app'])])
def test_optional_capture_prerequisite_holds_before_allocation(tmp_path,name,extra):
    mod=adapter();app=tmp_path/'app';app.mkdir()
    with patch.object(mod.sys,'flags',SimpleNamespace(isolated=1,no_site=1,ignore_environment=1)), \
            patch.object(mod,'run_private',side_effect=AssertionError('allocated')), \
            pytest.raises(mod.AdapterHold,match='Capture export prerequisite'):
        mod.entry(name,['--runtime','r','--device-type','t','--assessment',str(tmp_path/'absent'),
                        '--private-app',str(app),*extra])


def pinned_finalizer():
    """Execute exact pinned finalizer bytes in an explicit fake authority scope."""
    from dataclasses import dataclass
    import hashlib
    import json
    import os
    import stat
    import time
    snapshot_path=os.environ.get('IRONROAD_PINNED_CONTEXT',
        Path(__file__).parent/'fixtures/lifecycle-core-0c3cfa.json')
    snapshot=json.loads(Path(snapshot_path).read_text())
    assert snapshot['source_head']=='0c3cfa10363d64e19fee3497b89ab4a227db753b'
    @dataclass
    class Outcome:
        command_exit: int|None
        signal: int|None
        cleanup_state: str
        holds: tuple
    scope={'os':os,'stat':stat,'Path':Path,'hashlib':hashlib,
        'RunOutcome':Outcome,'OwnershipHold':RuntimeError,
        'SystemClock':lambda:SimpleNamespace(time=time.time),
        '_file_identity':lambda s:dict(device=s.st_dev,inode=s.st_ino,uid=s.st_uid,mode=stat.S_IMODE(s.st_mode))}
    exec(compile(snapshot['evidence_code'],'<pinned-finalizer>','exec'),scope)
    return scope


@pytest.mark.parametrize('capture_kind,payload,expected',[
    ('evidence',b'x'*32,'HELD'), # required oversize remains held in pinned core
    ('evidence',b'partial','CLEANED'), # small partial is blindly required evidence
    ('directory',b'x'*32,'CLEANED'), # corrected staging follows disposal decisions
])
def test_pinned_evidence_state_and_log_metadata(tmp_path,capture_kind,payload,expected):
    import hashlib,json,os,stat
    scope=pinned_finalizer()
    capture=tmp_path/'work';capture.mkdir();(capture/'frame.partial').write_bytes(payload)
    log=tmp_path/'command.log';log.write_bytes(b'log');log.chmod(0o600)
    s=capture.stat()
    original=b'log'+b'omitted'*10
    metadata=dict(original_bytes=len(original),retained_bytes=3,
                  original_sha256=hashlib.sha256(original).hexdigest(),representation='prefix')
    resources=[dict(resource_id='capture',kind=capture_kind,path=str(capture),
        identity=dict(device=s.st_dev,inode=s.st_ino,uid=s.st_uid,mode=stat.S_IMODE(s.st_mode)),
        state='OWNED',hold=None,intent={},ownership='private'),
        dict(resource_id='log',kind='process',path=str(log),state='DISPOSED',
             identity={},intent={'log_limit':3},hold=None,ownership='private')]
    life=dict(state='RUNNING',outcome=None,holds=[],resources=resources,
        budget={'evidence_limit':16},cleanup_results=[dict(resource_id='log',state='LOG_PREFIX',
        detail=json.dumps(metadata),at=0)],evidence=[],generation=1,reservation=None,run_token='fixture')
    store=SimpleNamespace(read=lambda:{'lifecycle':life},path=tmp_path/'.teardown.json')
    disposed=[]
    def edit(change):change(life);return life
    def dispose(rid,generation):
        disposed.append(rid)
        next(r for r in resources if r['resource_id']==rid)['state']='DISPOSED'
    manager=SimpleNamespace(_edit=edit,_assert_actor=lambda life:None,
        _find=lambda life,rid:next(r for r in life['resources'] if r['resource_id']==rid),
        stop_owned=lambda:[],dispose=dispose)
    result=scope['finalize_run'](store,manager,SimpleNamespace(callers=lambda r:[]),65)
    assert result.command_exit==65 and result.cleanup_state==expected
    preserved_metadata=json.loads(next(r['detail'] for r in life['cleanup_results'] if r['state']=='LOG_PREFIX'))
    assert preserved_metadata==metadata
    if capture_kind=='directory':
        assert disposed==['capture']
        assert not any(e['resource_id']=='capture' for e in life['evidence'])
    else:
        assert not disposed
        assert any(e['resource_id']=='capture' for e in life['evidence'])==(len(payload)<=16)
