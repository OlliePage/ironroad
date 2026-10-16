"""Bounded real PID-target cancellation tests in an explicitly owned fixture root."""
import importlib.util
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import time

import pytest

HELPER=Path(__file__).with_name('_lifecycle_signal_fixture.py')
spec=importlib.util.spec_from_file_location('signal_fixture_identity',HELPER)
probe=importlib.util.module_from_spec(spec);spec.loader.exec_module(probe)


def wait_for(predicate,seconds=8):
    end=time.monotonic()+seconds
    while time.monotonic()<end:
        value=predicate()
        if value:return value
        time.sleep(.01)
    raise TimeoutError('process fixture deadline exceeded')


def checked_signal(value,signum):
    current=probe.identity(value['pid'])
    if current is None:return
    if current!=value:raise RuntimeError('Refusing changed process identity')
    os.kill(value['pid'],signum)


@pytest.mark.parametrize('phase',['active','reserve','after-begin','reserve-thread'])
def test_pid_target_term_finalizes_owner_and_payload(tmp_path,phase):
    snapshot=os.environ.get('IRONROAD_PINNED_CONTEXT')
    receipt_path=os.environ.get('IRONROAD_SIGNAL_OUTER_RECEIPT')
    if not snapshot or not receipt_path:
        pytest.skip('Requires explicitly owned outer fixture receipt and pinned core context snapshot')
    outer=json.loads(Path(receipt_path).read_text())
    if not tmp_path.resolve().is_relative_to(Path(outer['root'])) or outer['state']!='ALLOCATED':
        pytest.fail('Process fixtures must remain inside the allocated synthetic root')
    source=Path(os.environ.get('IRONROAD_SIGNAL_TEST_ADAPTER',Path(__file__).with_name('lifecycle_adapter.py')))
    env={**os.environ,'IRONROAD_SIGNAL_CASE':str(tmp_path),'IRONROAD_SIGNAL_ADAPTER':str(source),
         'IRONROAD_SIGNAL_PHASE':phase,'IRONROAD_PINNED_CONTEXT':snapshot,
         'TMPDIR':str(tmp_path),'PYTHONDONTWRITEBYTECODE':'1'}
    inventory=tmp_path/'harness-process.json'
    probe.write(inventory,{'state':'INTENT','argv':[sys.executable,str(HELPER)],'phase':phase})
    child=None;actor=None;ready=None;final=None;original_error=None
    try:
        launch=[sys.executable,*(['-B'] if phase=='active' else ['-I','-S','-B']),str(HELPER)]
        child=subprocess.Popen(launch,env=env,
            stdout=subprocess.PIPE,stderr=subprocess.PIPE,start_new_session=True)
        actor=probe.identity(child.pid)
        if actor is None:raise RuntimeError('Launcher exited before identity acquisition')
        probe.write(inventory,{'state':'OWNED','identity':actor,'phase':phase})
        ready=wait_for(lambda: json.loads((tmp_path/'ready.json').read_text())
                       if (tmp_path/'ready.json').exists() else None)
        # This assertion detects the outer waiting-PID bug before cancellation.
        assert ready['isolated'] and ready['no_site']
        checked_signal(actor,signal.SIGTERM)
        assert ready['owner']['pid']==child.pid
        if phase!='active':(tmp_path/'continue').touch()
        stdout,stderr=child.communicate(timeout=8)
        assert child.returncode==143,(child.returncode,stdout,stderr)
        final=json.loads((tmp_path/'processes.json').read_text())
        assert final['state']=='FINALIZED' and final['signal']==15 and final['payload_absent']
        assert probe.identity(final['payload']['pid']) is None
    finally:
        # Recovery is limited to this fixture's recorded real process identities.
        # Stop owner first so its finally can stop its separate-session payload.
        states=[]
        process_file=tmp_path/'processes.json'
        row=json.loads(process_file.read_text()) if process_file.exists() else {}
        for value in [row.get('owner'),actor]:
            if value is not None and value not in states:states.append(value)
        for value in states:
            checked_signal(value,signal.SIGTERM)
        if child is not None:
            try:child.wait(timeout=5)
            except subprocess.TimeoutExpired:
                checked_signal(actor,signal.SIGKILL);child.wait(timeout=5)
        # Baseline RED may die before context handlers exist. Its exact payload
        # identity was recorded before its stdin barrier opened; reclaim only it.
        row=json.loads(process_file.read_text()) if process_file.exists() else row
        payload=row.get('payload')
        if payload is not None:
            checked_signal(payload,signal.SIGTERM)
            try:
                wait_for(lambda: probe.identity(payload['pid']) is None,seconds=3)
            except TimeoutError:
                checked_signal(payload,signal.SIGKILL)
                wait_for(lambda: probe.identity(payload['pid']) is None)
        for value in states:
            try:
                wait_for(lambda value=value: probe.identity(value['pid']) is None,seconds=3)
            except TimeoutError:
                checked_signal(value,signal.SIGKILL)
                wait_for(lambda value=value: probe.identity(value['pid']) is None)
        if child is not None:
            child.communicate(timeout=3)
        probe.write(inventory,{'state':'CLEANED','identity':actor,'phase':phase,
            'owner':row.get('owner'),'payload':payload,'absence_verified_at':time.time(),
            'original_result':child.returncode if child else None})
