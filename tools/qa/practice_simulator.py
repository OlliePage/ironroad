"""Disposable practice devices. A UUID supplied on the command line is only a model reference.

A journey lane may reuse its own device across tests. Its children inherit the open,
locked receipt, never the authority to find somebody else's Simulator by name.
"""

from contextlib import contextmanager
import ctypes
import fcntl
import json
import os
from pathlib import Path
import signal
import threading
import subprocess
import sys
import uuid

from practice_world import REPOSITORY, require

sys.path += [str(REPOSITORY / 'tools' / 'scripts'), str(REPOSITORY / 'tools/roadmap')]
import app_check  # noqa: E402
import teardown  # noqa: E402

LEASE = 'IRONROAD_PRACTICE_LEASE_FD'
APP = 'uk.co.ollie.ironroad'


def devices():
    listing = json.loads(app_check.simctl('list', 'devices', '--json'))
    return {d['udid']: (runtime, d) for runtime, group in listing['devices'].items() for d in group}


def birth(pid):
    value = subprocess.check_output(['ps', '-p', str(pid), '-o', 'lstart='], text=True, timeout=10).strip()
    require(value, 'cannot verify the practice runner.')
    return value


def runtime_launcher(pid, runtime):
    """ps shows only launchd_sim. Check its actual executable against this device's runtime."""
    binary = ctypes.create_string_buffer(4096)  # PROC_PIDPATHINFO_MAXSIZE
    if ctypes.CDLL('/usr/lib/libproc.dylib').proc_pidpath(pid, binary, len(binary)) <= 0:
        return False
    runtimes = json.loads(app_check.simctl('list', 'runtimes', '--json'))['runtimes']
    return any(item['identifier'] == runtime and
               os.fsdecode(binary.value) == str(Path(item['runtimeRoot']) / 'sbin/launchd_sim')
               for item in runtimes)


class Lease:
    def __init__(self, fd, record):
        self.fd, self.record = fd, record
        self.udid = record['udid']

    def verify(self):
        r = self.record
        require(r['cleanup'] == 'pending' and r['name'].endswith(' ' + r['run'])
                and r['owner'] in (os.getpid(), os.getppid()) and birth(r['owner']) == r['birth'],
                'the original practice runner has gone.')
        with open(r['receipt'], 'rb') as other:
            require(os.path.samestat(os.fstat(self.fd), os.fstat(other.fileno())) and json.load(other) == r,
                    'the practice receipt changed.')
            try:
                fcntl.flock(other, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                # A separately opened file is locked. Only the inherited handle may hold that lock.
                fcntl.flock(self.fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            else:
                require(False, 'there is no active Simulator lease.')
        entry = devices().get(self.udid)
        require(entry, f'no Simulator with UUID {self.udid}.')
        _, d = entry
        path = Path(d['dataPath']).parent.resolve(strict=True)
        require(d['name'] == r['name'] and str(path) == r['directory'] and path.stat().st_ino == r['inode'],
                f'Simulator {self.udid} has changed identity.')
        return d

    def idle(self, *, updating=False):
        """Check callers before resetting or retiring. Running apps have their device's path in argv."""
        commands = subprocess.check_output(['ps', '-Aww', '-o', 'pid=,pgid=,command='], text=True, timeout=15)
        require(commands.strip(), 'cannot check Simulator callers.')
        bootstrap = 'launchd_sim ' + self.record['directory'] + '/data/var/run/launchd_bootstrap.plist'
        for line in commands.splitlines():
            pid, group, command = line.strip().split(None, 2)
            # The UI test driving an update must itself stay open.
            if int(pid) in (os.getpid(), self.record['owner']) or (updating and int(group) == os.getpgrp()):
                continue
            # Ignore an app running *from* this device. A tool naming the same path
            # as an argument is an external caller and must block the reset.
            if command.startswith(self.record['directory'] + '/data/'):
                continue
            if command == bootstrap and runtime_launcher(int(pid), self.record['runtime']):
                continue
            require(self.udid.lower() not in command.lower(),
                    f'another process ({pid}) is using Simulator {self.udid}.')
        return self.verify()

    def prepare(self, certificate):
        self.idle()
        app_check.simctl('uninstall', self.udid, APP)
        self.idle()
        app_check.simctl('keychain', self.udid, 'reset')
        self.verify()
        app_check.simctl('keychain', self.udid, 'add-root-cert', str(certificate))

    def close(self):
        d = self.idle()
        if d['state'] != 'Shutdown':
            app_check.simctl('shutdown', self.udid)
        require(not teardown.fresh_lsof(Path(self.record['directory'])), f'Simulator {self.udid} still has open files.')
        require(self.idle()['state'] == 'Shutdown', f'Simulator {self.udid} is still running.')
        app_check.simctl('delete', self.udid)
        require(self.udid not in devices(), f'Simulator {self.udid} was not removed.')
        self.record['dataPathSize'] = d.get('dataPathSize')


@contextmanager
def fresh(output, name, model, *runtime):
    """One new device per lane, never an existing UUID, even for the same card."""
    app_check.check_room(Path.home(), 20 + 4, 'a new practice Simulator')
    before, run = devices(), uuid.uuid4().hex
    path = output.resolve(strict=True) / f'simulator-{run}.json'
    record = dict(run=run, owner=os.getpid(), birth=birth(os.getpid()), receipt=str(path),
                  group=os.getpgrp(), name=f'{name} {run}', model=model, reservedGiB=4, cleanup='pending')
    with path.open('x+') as receipt:
        fcntl.flock(receipt, fcntl.LOCK_EX | fcntl.LOCK_NB)

        def write():
            receipt.seek(0)
            json.dump(record, receipt)
            receipt.truncate()
            receipt.flush()
            os.fsync(receipt.fileno())

        write()
        device = None
        try:
            udid = app_check.simctl('create', record['name'], model, *runtime).strip()
            record['udid'] = udid
            require(str(uuid.UUID(udid)).upper() == udid.upper() and udid not in before, 'no new Simulator UUID returned.')
            runtime_id, created = devices()[udid]
            directory = Path(created['dataPath']).parent.resolve(strict=True)
            require(directory.name == udid and created['name'] == record['name'], 'unrecognised Simulator after creation.')
            record.update(directory=str(directory), inode=directory.stat().st_ino, runtime=runtime_id)
            write()
            device = Lease(receipt.fileno(), record)
            app_check.simctl('bootstatus', udid, '-b')
            yield device
        finally:
            try:
                if device:
                    device.close()
                    record['cleanup'] = 'deleted'
                else:
                    record['cleanup'] = 'creation unconfirmed, no device touched'
            except BaseException as error:
                record['cleanup'] = f'held: {error}'
                raise
            finally:
                write()


@contextmanager
def for_test(reference, output, certificate, *, phone_only=False):
    """The parent owns the lane. A manual run gets a new device matching the given reference."""
    inherited = os.environ.pop(LEASE, None)
    if inherited is not None:
        fd = int(inherited)
        device = Lease(fd, json.loads(os.pread(fd, 16384, 0)))
        require(device.record['owner'] == os.getppid(), 'only a child of the practice runner may use this lease.')
        require(reference == device.udid, 'the journey requested a different Simulator.')
        device.prepare(certificate)
        yield device
        return

    entry = devices().get(reference)
    require(entry, 'no such Simulator to use as a model.')
    runtime, template = entry
    model = template['deviceTypeIdentifier']
    require(template.get('isAvailable') and ('iPhone' in model or (not phone_only and 'iPad' in model)),
            'choose an available iPhone.' if phone_only else 'choose an available iPhone or iPad.')
    # Give manual commands the same finally path when the caller closes its terminal.
    interrupts = [sig for sig in (signal.SIGTERM, signal.SIGHUP)
                  if threading.current_thread() is threading.main_thread() and signal.getsignal(sig) == signal.SIG_DFL]
    try:
        for sig in interrupts:
            signal.signal(sig, signal.default_int_handler)
        with fresh(output, 'qa-practice QA', model, runtime) as device:
            device.verify()
            app_check.simctl('keychain', device.udid, 'add-root-cert', str(certificate))
            yield device
    finally:
        for sig in interrupts:
            signal.signal(sig, signal.SIG_DFL)
