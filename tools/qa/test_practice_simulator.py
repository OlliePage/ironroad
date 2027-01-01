"""No CoreSimulator calls. Model a borrowed device and the lifecycle of two concurrent leases."""
from contextlib import contextmanager
import fcntl
import json
import os
import signal
import subprocess
import sys
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import uuid

import practice_simulator as sims


class LeaseTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.folder = Path(directory.name)
        self.reference = str(uuid.uuid4()).upper()
        self.inventory = {self.reference: dict(udid=self.reference, name='qa-card QA iPhone 1', isAvailable=True,
                                               deviceTypeIdentifier='iPhone 17', state='Booted')}
        self.actions = []
        for patcher in (patch.object(sims.app_check, 'simctl', self.command),
                        patch.object(sims.app_check, 'check_room'),
                        patch.object(sims.teardown, 'fresh_lsof', return_value=False)):
            patcher.start()
            self.addCleanup(patcher.stop)

    def command(self, action, *args):
        if action == 'list' and args[0] == 'runtimes':
            return json.dumps(dict(runtimes=[dict(identifier='iOS', runtimeRoot='/runtime')]))
        if action == 'list':
            return json.dumps(dict(devices={'iOS': list(self.inventory.values())}))
        self.actions.append((action, *args))
        if action == 'create':
            udid = str(uuid.uuid4()).upper()
            (self.folder / udid).mkdir()
            self.inventory[udid] = dict(udid=udid, name=args[0], dataPath=str(self.folder / udid / 'data'),
                                        isAvailable=True, state='Shutdown')
            return udid
        self.assertNotEqual(args[0], self.reference, 'a borrowed device must never be touched')
        if action == 'delete':
            del self.inventory[args[0]]
        elif action in ('bootstatus', 'shutdown'):
            self.inventory[args[0]]['state'] = 'Booted' if action == 'bootstatus' else 'Shutdown'
        else:
            self.assertIn(action, ('uninstall', 'keychain'))

    def lane(self):
        return sims.fresh(self.folder, 'qa-card QA iPhone 1', 'iPhone 17')

    @contextmanager
    def child(self, lease, udid=None):
        with patch.dict(os.environ, {sims.LEASE: str(lease.fd)}), patch('os.getppid', return_value=os.getpid()):
            with sims.for_test(udid or lease.udid, self.folder, 'cert') as device:
                yield device

    def test_manual_reference_only_supplies_model_and_runtime_even_on_interruption(self):
        with self.assertRaises(KeyboardInterrupt):
            with sims.for_test(self.reference, self.folder, 'cert') as device:
                self.assertNotEqual(device.udid, self.reference)
                os.kill(os.getpid(), signal.SIGTERM)
        self.assertEqual(self.actions[0][-2:], ('iPhone 17', 'iOS'))
        self.assertEqual(set(self.inventory), {self.reference})
        self.assertEqual(json.loads(Path(device.record['receipt']).read_text())['cleanup'], 'deleted')

    def test_two_lanes_of_the_same_card_get_separate_devices_and_cannot_swap_them(self):
        with self.lane() as first, self.lane() as second:
            self.assertNotEqual(first.udid, second.udid)
            with self.assertRaises(SystemExit), self.child(first, second.udid):
                self.fail()
            self.assertFalse(any('reset' in call for call in self.actions))
            with self.child(first):
                self.assertIn(('keychain', first.udid, 'reset'), self.actions)
        self.assertEqual(set(self.inventory), {self.reference})

    def test_a_real_child_inherits_the_locked_receipt_for_the_duration_of_a_test(self):
        script = """
import json, os
import practice_simulator as sims
calls = []
def simctl(*args):
    if args[0] == 'list':
        return os.environ['FAKE_DEVICES']
    calls.append(args)
sims.app_check.simctl = simctl
with sims.for_test(os.environ['EXPECTED_DEVICE'], None, 'cert'):
    print(json.dumps(calls))
"""
        with self.lane() as lease:
            env = dict(os.environ, PYTHONPATH=str(Path(sims.__file__).parent), FAKE_DEVICES=self.command('list'),
                       EXPECTED_DEVICE=lease.udid, **{sims.LEASE: str(lease.fd)})
            result = subprocess.check_output([sys.executable, '-B', '-c', script], env=env, pass_fds=(lease.fd,), timeout=20)
            self.assertEqual(json.loads(result), [['uninstall', lease.udid, sims.APP], ['keychain', lease.udid, 'reset'],
                                                  ['keychain', lease.udid, 'add-root-cert', 'cert']])
        self.assertEqual(set(self.inventory), {self.reference})

    def test_the_devices_own_app_is_ignored_but_not_a_caller_of_its_path(self):
        with self.lane() as lease, patch.object(sims, 'birth', return_value=lease.record['birth']):
            app = lease.record['directory'] + '/data/Containers/Bundle/app'
            with patch.object(sims.subprocess, 'check_output', return_value='9 9 ' + app):
                lease.idle()
            with patch.object(sims.subprocess, 'check_output', return_value='9 9 rsync ' + app), self.assertRaises(SystemExit):
                lease.idle()

    def test_bootstrap_requires_the_devices_exact_plist_and_its_runtime_executable(self):
        def executable(pid, buffer, size):
            self.assertEqual(pid, 9)
            buffer.value = binary
            return len(binary)

        with self.lane() as lease, patch.object(sims, 'birth', return_value=lease.record['birth']):
            command = '9 9 launchd_sim ' + lease.record['directory'] + '/data/var/run/launchd_bootstrap.plist'
            with patch.object(sims.subprocess, 'check_output', return_value=command) as ps, \
                    patch.object(sims.ctypes, 'CDLL') as library:
                library.return_value.proc_pidpath.side_effect = executable
                binary = b'/runtime/sbin/launchd_sim'
                lease.idle()
                for other in (command + '.copy', command.replace('launchd_sim ', 'rsync ')):
                    ps.return_value = other
                    with self.assertRaises(SystemExit):
                        lease.idle()
                ps.return_value = command
                for binary in (b'/other/sbin/launchd_sim', b''):
                    with self.assertRaises(SystemExit):
                        lease.idle()

    def test_same_pid_after_restart_and_unlocked_receipts_are_refused(self):
        with self.lane() as lease:
            with patch.object(sims, 'birth', return_value='later'), self.assertRaises(SystemExit), self.child(lease):
                self.fail()
            fcntl.flock(lease.fd, fcntl.LOCK_UN)
            with self.assertRaises(SystemExit), self.child(lease):
                self.fail()
            fcntl.flock(lease.fd, fcntl.LOCK_EX)
            self.assertFalse(any(call[0] == 'uninstall' for call in self.actions))

    def test_a_caller_arriving_after_uninstall_prevents_the_keychain_reset(self):
        with self.lane() as lease:
            with patch.object(sims.subprocess, 'check_output', side_effect=['1 1 init', lease.record['birth'],
                                                                            '2 2 xcodebuild -destination id=' + lease.udid]), \
                    self.assertRaisesRegex(SystemExit, 'another process'), self.child(lease):
                self.fail()
            self.assertIn(('uninstall', lease.udid, sims.APP), self.actions)
            self.assertFalse(any('reset' in call for call in self.actions))

    def test_replaced_device_or_open_files_prevent_deletion(self):
        for reason in ('identity', 'open'):
            with self.subTest(reason=reason), self.assertRaises(SystemExit), self.lane() as lease:
                if reason == 'identity':
                    self.inventory[lease.udid]['name'] = 'a different device'
                else:
                    sims.teardown.fresh_lsof.return_value = True
            self.assertNotIn(('delete', lease.udid), self.actions)
            self.assertIn('held', json.loads(Path(lease.record['receipt']).read_text())['cleanup'])


if __name__ == '__main__':
    unittest.main()
