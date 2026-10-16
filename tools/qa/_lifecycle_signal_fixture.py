"""Controlled process fixture only; never a production lifecycle fallback.

Inputs and process births live in a preallocated outer synthetic fixture receipt.
The child is a sleeping Python process, never a simulator/app/build. Pinned context
methods exercise handler/exit order; this is not a full installed core run.
"""
import ctypes
import importlib.util
import json
import os
from pathlib import Path
import signal
import struct
import subprocess
import sys
import threading
import time


def identity(pid):
    buf=ctypes.create_string_buffer(136)
    lib=ctypes.CDLL('/usr/lib/libproc.dylib',use_errno=True)
    count=lib.proc_pidinfo(pid,3,0,buf,136)
    if count==0:
        try:os.kill(pid,0)
        except ProcessLookupError:return None
        raise RuntimeError('Live process has unreadable birth')
    if count!=136:raise RuntimeError('Unqualified process identity')
    boot=ctypes.create_string_buffer(128);size=ctypes.c_size_t(128)
    libc=ctypes.CDLL(None)
    if libc.sysctlbyname(b'kern.bootsessionuuid',boot,ctypes.byref(size),None,0):
        raise RuntimeError('Boot identity unavailable')
    sec,usec=struct.unpack_from('QQ',buf.raw,120)
    return dict(pid=pid,birth_sec=sec,birth_usec=usec,
                pgid=struct.unpack_from('I',buf.raw,100)[0],boot_id=boot.value.decode())


def write(path,value):
    path.write_text(json.dumps(value,indent=2)+'\n')


def checkpoint(root,phase):
    write(root/'ready.json',dict(owner=identity(os.getpid()),phase=phase,
        isolated=bool(sys.flags.isolated),no_site=bool(sys.flags.no_site)))
    deadline=time.monotonic()+15
    while not (root/'continue').exists():
        if time.monotonic()>deadline:raise TimeoutError('fixture controller did not release checkpoint')
        time.sleep(.01)


def main():
    root=Path(os.environ['IRONROAD_SIGNAL_CASE'])
    source=Path(os.environ['IRONROAD_SIGNAL_ADAPTER'])
    spec=importlib.util.spec_from_file_location('signal_test_adapter',source)
    adapter=importlib.util.module_from_spec(spec);spec.loader.exec_module(adapter)
    if not sys.flags.isolated:
        # Redirect only the harness's exec target to this driver. The production
        # entry implementation performs the actual exec/subprocess boundary.
        adapter.__file__=__file__
        return adapter.entry('signal-fixture',[])
    snapshot=json.loads(Path(os.environ['IRONROAD_PINNED_CONTEXT']).read_text())
    if snapshot['source_head']!='0c3cfa10363d64e19fee3497b89ab4a227db753b':
        raise RuntimeError('Unreviewed core fixture snapshot')
    scope={'signals':signal,'threading':threading,'OwnershipHold':RuntimeError}
    exec(compile(snapshot['selected_code'],'<pinned-core-context>','exec'),scope)
    phase=os.environ['IRONROAD_SIGNAL_PHASE']
    receipt={'state':'OWNER','owner':identity(os.getpid()),'payload_intent':{'kind':'sleeping stdlib child'},'payload':None}
    write(root/'processes.json',receipt)
    stop_thread=threading.Event()
    background=None
    if phase=='reserve-thread':
        def unmasked_thread():
            signal.pthread_sigmask(signal.SIG_UNBLOCK,{signal.SIGINT,signal.SIGTERM})
            stop_thread.wait(20)
        background=threading.Thread(target=unmasked_thread);background.start()
    class Run(scope['PinnedContext']):
        def __init__(self):
            self._entered=False;self._finalizing=False;self._handlers={};self._original=None
            self.result=None;self.child=None
        def _active(self):pass
        def __enter__(self):
            if phase=='after-begin':checkpoint(root,phase)
            return super().__enter__()
        def finish(self,rc,signal=None):
            if self.result is not None:return self.result
            self._finalizing=True
            previous=__import__('signal').pthread_sigmask(__import__('signal').SIG_BLOCK,
                {__import__('signal').SIGINT,__import__('signal').SIGTERM})
            try:
                if self.child is not None:
                    expected=receipt['payload']
                    current=identity(self.child.pid)
                    if current is not None:
                        if current!=expected:raise RuntimeError('Payload birth changed')
                        self.child.terminate()
                    self.child.wait(timeout=5)
                    if identity(self.child.pid) is not None:raise RuntimeError('Payload still live')
                code=128+signal if signal else rc
                self.result=type('Outcome',(),{'cli_exit':code})()
                receipt.update(state='FINALIZED',command_exit=rc,signal=signal,payload_absent=True)
                write(root/'processes.json',receipt)
                return self.result
            finally:
                self._restore_handlers()
                self._finalizing=False
                __import__('signal').pthread_sigmask(__import__('signal').SIG_SETMASK,previous)
    run=Run()
    def begin():
        # INTENT was persisted before Popen. Child cannot begin work until its
        # exact native identity is recorded and the parent releases stdin.
        run.child=subprocess.Popen([sys.executable,'-I','-S','-B','-c',
            'import sys,time,signal; signal.pthread_sigmask(signal.SIG_UNBLOCK,{signal.SIGINT,signal.SIGTERM}); sys.stdin.readline(); time.sleep(30)'],
            stdin=subprocess.PIPE,start_new_session=True)
        receipt['payload']=identity(run.child.pid)
        if receipt['payload'] is None:raise RuntimeError('Payload identity unavailable')
        write(root/'processes.json',receipt)
        run.child.stdin.write(b'GO\n');run.child.stdin.flush();run.child.stdin.close()
        if phase in ('reserve','reserve-thread'):checkpoint(root,phase)
        return run
    def operation():
        checkpoint(root,'active')
        # Active cancellation should throw from the pinned core handler before
        # the controller's continue marker is reached; this wait is bounded.
        time.sleep(15)
        return 0
    try:
        if hasattr(adapter,'_admitted_run'):
            try:
                with adapter._admitted_run(begin) as owned:
                    return adapter._perform(owned,operation)
            except adapter.FinalizedExit as exc:return exc.code
        else:
            # Baseline RED path intentionally exposes the old begin/enter gap.
            owned=begin()
            return adapter._perform(owned,operation)
    finally:
        stop_thread.set()
        if background is not None:background.join(timeout=5)


if __name__=='__main__':
    raise SystemExit(main())
