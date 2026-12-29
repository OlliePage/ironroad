"""Release time limits on a Mac that runs far below its normal speed. No network, Swift, Docker or live data."""
import contextlib
import io
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).parents[1]))
import prepare_testflight as tf
import slow_mac
import snapshot_rehearsal as rehearsal
import update_apps

# Longer than the limit below on any Mac, and far shorter than ten times it.
WORK = [sys.executable, '-c', 'import time; time.sleep(1.5); print("finished")']
LIMIT = 1


def speed(value):
    return patch.dict(os.environ, {'IRONROAD_SLOW_MAC': value})


@contextlib.contextmanager
def quiet():
    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
        yield


class SlowMacTests(unittest.TestCase):
    def setUp(self):
        # Whatever the person running these tests has set must not decide them.
        clean = patch.dict(os.environ); clean.start(); self.addCleanup(clean.stop)
        os.environ.pop('IRONROAD_SLOW_MAC', None)

    def test_a_limit_is_as_written_until_the_mac_is_called_slow(self):
        self.assertEqual(slow_mac.time_limit(3600), 3600)
        with speed('6'):
            self.assertEqual(slow_mac.time_limit(3600), 21600)

    def test_the_setting_can_only_lengthen_a_limit_and_within_reason(self):
        for value in ('0.5', '0', '-3', 'fast', '', 'nan', 'inf', '21'):
            with self.subTest(value=value), speed(value), self.assertRaisesRegex(ValueError, 'IRONROAD_SLOW_MAC'):
                slow_mac.time_limit(60)

    def test_a_release_command_gets_the_longer_limit(self):
        with quiet(), self.assertRaises(update_apps.UpdateError):
            update_apps.command(WORK, timeout=LIMIT)
        with quiet(), speed('10'):
            self.assertIn('finished', update_apps.command(WORK, timeout=LIMIT))

    def test_a_signature_check_gets_the_longer_limit(self):
        with quiet(), self.assertRaises(update_apps.UpdateError):
            tf.captured_command(WORK, timeout=LIMIT)
        with quiet(), speed('10'):
            self.assertIn(b'finished', tf.captured_command(WORK, timeout=LIMIT))

    def test_a_rehearsal_command_gets_the_longer_limit(self):
        with quiet(), self.assertRaises(rehearsal.CommandTimedOut):
            rehearsal.run(WORK, timeout=LIMIT)
        with quiet(), speed('10'):
            self.assertIn('finished', rehearsal.run(WORK, timeout=LIMIT).stdout)

    def test_a_rehearsal_says_what_is_wrong_with_the_setting(self):
        with quiet(), speed('fast'), self.assertRaisesRegex(rehearsal.RehearsalError, 'IRONROAD_SLOW_MAC'):
            rehearsal.run(WORK, timeout=LIMIT)

    def boot(self, listens_after, ends_after=0):
        """Starts a stand-in container whose server is listening after so many seconds, and has ended
        so many after it was asked to. Returns whether the checks saw it listen, and whether it could
        end by itself before `docker stop` came for it."""
        clock, asked, ended = [0.0], [], []

        def running():
            return not asked or clock[0] < asked[0] + ends_after

        def run(arguments, **_):
            words = [str(word) for word in arguments]
            if words[1] == 'logs':
                return rehearsal.Result(0, rehearsal.LISTENING if clock[0] >= listens_after else '', '')
            if words[1] == 'kill':
                asked.append(clock[0])
            if words[1] == 'stop':
                ended.append(not running())
            if words[1] == 'inspect':
                return rehearsal.Result(0, f'{running()}\n'.lower() if 'Running' in words[3] else '0\n', '')
            return rehearsal.Result(0, '', '')

        def sleep(seconds):
            clock[0] += seconds

        with tempfile.TemporaryDirectory() as folder, quiet(), \
                patch.object(rehearsal, 'run', run), patch.object(rehearsal, 'sqlite', lambda *_, **__: 'ok'), \
                patch.object(rehearsal, 'ledger', lambda *_: ['v1']), \
                patch.object(rehearsal, 'fingerprints', lambda *_: {}), \
                patch.object(rehearsal, 'exercise_rows', lambda *_: None), \
                patch.object(rehearsal, 'POLL_SECONDS', 60), \
                patch.object(rehearsal.time, 'monotonic', lambda: clock[0]), \
                patch.object(rehearsal.time, 'sleep', sleep):
            data = Path(folder) / 'data'; data.mkdir()
            result = rehearsal.boot_on_copy('image', 'name', data, Path(folder) / 'boot.log',
                                            {'directory': folder, 'protected_tables': [], 'fingerprints_before': {}}, ['v1'])
        return result['checks']['listened'], ended == [True]

    def test_a_slow_start_is_not_a_bad_release_on_a_slow_mac(self):
        self.assertTrue(self.boot(listens_after=600)[0])
        self.assertFalse(self.boot(listens_after=3000)[0])
        with speed('6'):
            self.assertTrue(self.boot(listens_after=3000)[0])

    def test_a_slow_stop_is_not_cut_short_on_a_slow_mac(self):
        self.assertTrue(self.boot(listens_after=600, ends_after=90)[1])
        self.assertFalse(self.boot(listens_after=600, ends_after=500)[1])
        with speed('6'):
            self.assertTrue(self.boot(listens_after=600, ends_after=500)[1])


if __name__ == '__main__':
    unittest.main()
