"""Console contracts exercised without Apple, signing, or native builds."""
import contextlib
import io
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0, str(Path(__file__).parents[1]))
import prepare_testflight as tf
import update_apps

class ReleaseProgressTests(unittest.TestCase):
    def test_commands_are_logged_without_terminal_command_noise(self):
        terminal, log = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(update_apps.RunOutput(terminal, log)):
            self.assertEqual(tf.logged_command([sys.executable, '-c', 'print("payload")']), 'payload')
        self.assertNotIn('-c', terminal.getvalue())
        self.assertIn('payload', log.getvalue())

    def until_shown(self, terminal, words):
        # A busy Mac can take far longer than the interval to run the thread that says it.
        limit = time.monotonic() + 20
        while words not in terminal.getvalue() and time.monotonic() < limit:
            time.sleep(.01)

    def test_stages_finish_and_show_activity_even_without_subprocesses(self):
        self.assertTrue(hasattr(tf, 'Progress'), 'Release stages need timed progress')
        terminal = io.StringIO()
        with contextlib.redirect_stdout(terminal):
            progress = tf.Progress(interval=.01)
            with progress.stage('Apple processing'):
                self.until_shown(terminal, 'Still working: Apple processing')
        self.assertIn('Still working: Apple processing', terminal.getvalue())
        self.assertIn('Done: Apple processing', terminal.getvalue())

    def test_failure_is_stopped_and_retains_diagnostics(self):
        self.assertTrue(hasattr(tf, 'Progress'), 'Release stages need failure progress')
        terminal, log = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(update_apps.RunOutput(terminal, log)):
            with self.assertRaises(update_apps.UpdateError):
                with tf.Progress().stage('Archive'):
                    tf.logged_command([sys.executable, '-c', 'print("error: fixture"); raise SystemExit(3)'])
        self.assertIn('Stopped: Archive', terminal.getvalue())
        self.assertIn('error: fixture', terminal.getvalue())
        self.assertIn('error: fixture', log.getvalue())

    def test_prelog_failure_does_not_invent_log_path(self):
        terminal = io.StringIO()
        with patch('testflight_upload.credentials', side_effect=tf.UpdateError('fixture credentials')), contextlib.redirect_stderr(terminal):
            self.assertEqual(tf.main(['upload']), 1)
        self.assertIn('No run log was created', terminal.getvalue())

    def test_timeout_retains_raw_output_and_stage_failure(self):
        terminal, log = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(update_apps.RunOutput(terminal, log)):
            with self.assertRaises(update_apps.UpdateError):
                with tf.Progress().stage('Archive'):
                    tf.logged_command([sys.executable, '-u', '-c', 'import time; print("partial output"); time.sleep(60)'], timeout=3)
        self.assertIn('partial output', log.getvalue())
        self.assertIn('Stopped: Archive', terminal.getvalue())

    def test_native_preflight_failure_reports_existing_log_and_error_receipt(self):
        import testflight_upload as up
        from types import SimpleNamespace
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            fake = SimpleNamespace(ROOT=root, RUNS=root / 'runs', VOLUME=root,
                                   MINIMUM_FREE=1, RunOutput=update_apps.RunOutput,
                                   check_storage=lambda **kw: None, shutil=tf.shutil)
            terminal = io.StringIO()
            with patch.object(up, 'credentials', return_value=SimpleNamespace(token=lambda: 'unused')), patch.object(up, 'upload_run', side_effect=up.UploadError('fixture failure')), patch.dict(tf.os.environ), contextlib.redirect_stdout(terminal), contextlib.redirect_stderr(terminal):
                with self.assertRaisesRegex(up.UploadError, 'fixture failure'):
                    up.main(fake)
            run = next(p for p in fake.RUNS.iterdir() if p.is_dir())
            self.assertIn(str(run / 'upload.log'), terminal.getvalue())
            self.assertIn('fixture failure', (run / 'upload.log').read_text())
            self.assertTrue((run / 'invocation-error.json').is_file())
            self.assertNotIn('TestFlight ready', terminal.getvalue())

    def test_interrupt_preserves_log_and_stops_stage(self):
        import subprocess
        script = '''import contextlib, signal, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
import prepare_testflight as tf
import update_apps
with open(sys.argv[2], 'w') as log:
    with contextlib.redirect_stdout(update_apps.RunOutput(sys.stdout, log)):
        def interrupted(*args): raise KeyboardInterrupt()
        signal.signal(signal.SIGALRM, interrupted)
        try:
            with tf.Progress().stage('Archive'):
                signal.setitimer(signal.ITIMER_REAL, 3)
                tf.logged_command([sys.executable, '-u', '-c', 'import time; print("before interruption"); time.sleep(60)'])
        except KeyboardInterrupt:
            signal.setitimer(signal.ITIMER_REAL, 0)
            raise SystemExit(130)
'''
        with tempfile.TemporaryDirectory() as folder:
            log = Path(folder) / 'run.log'
            result = subprocess.run([sys.executable, '-B', '-c', script, str(Path(tf.__file__).parent), str(log)], capture_output=True, text=True, timeout=40)
            self.assertEqual(result.returncode, 130)
            self.assertIn('before interruption', log.read_text())
            self.assertIn('Stopped: Archive', result.stdout)

    def test_first_error_survives_long_tail_without_raw_command_on_console(self):
        terminal, log = io.StringIO(), io.StringIO()
        code = 'print("error: root cause"); [print("noise " + str(i)) for i in range(1000)]; raise SystemExit(1)'
        with contextlib.redirect_stdout(update_apps.RunOutput(terminal, log)), self.assertRaises(update_apps.UpdateError):
            tf.logged_command([sys.executable, '-c', code, '-authenticationKeyPath', '/private/key.p8'])
        self.assertIn('error: root cause\n', terminal.getvalue())
        self.assertNotIn('/private/key.p8', terminal.getvalue())
        self.assertLess(len(terminal.getvalue()), 13000)
        self.assertIn('/private/key.p8', log.getvalue())

    def test_ready_summary_survives_optional_notification_failure(self):
        import json
        import testflight_upload as up
        from types import SimpleNamespace
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            fake = SimpleNamespace(ROOT=root, RUNS=root / 'runs', VOLUME=root,
                                   MINIMUM_FREE=1, RunOutput=update_apps.RunOutput,
                                   check_storage=lambda **kw: None, shutil=tf.shutil)
            terminal = io.StringIO()
            state = dict(version='0.1.0', buildNumber='1234', appleBuildID='apple-1234', phase='available')
            with patch.object(up, 'credentials', return_value=SimpleNamespace(token=lambda: 'unused')), patch.object(up, 'upload_run', return_value=state), patch.object(up, 'state_directory', return_value=root), patch.object(up, 'announce_available', side_effect=RuntimeError('notice fixture')), patch.dict(tf.os.environ), contextlib.redirect_stdout(terminal), contextlib.redirect_stderr(terminal):
                self.assertEqual(up.main(fake), 0)
            run = next(p for p in fake.RUNS.iterdir() if p.is_dir())
            self.assertIn('TestFlight ready: 0.1.0 (1234)', terminal.getvalue())
            self.assertIn('Server: unchanged', terminal.getvalue())
            self.assertIn('Notification failed: notice fixture', terminal.getvalue())
            self.assertIn(str(run / 'upload-state.json'), terminal.getvalue())
            self.assertEqual(json.loads((run / 'upload-state.json').read_text())['phase'], 'available')

    def test_split_first_error_is_kept_complete_and_excerpt_is_small(self):
        terminal, log = io.StringIO(), io.StringIO()
        code = 'import sys,time; sys.stdout.write("error:"); sys.stdout.flush(); time.sleep(.05); print(" actual archive failure"); [print("n"*1000) for i in range(1000)]; raise SystemExit(1)'
        with contextlib.redirect_stdout(update_apps.RunOutput(terminal, log)), self.assertRaises(update_apps.UpdateError):
            tf.logged_command([sys.executable, '-c', code])
        self.assertIn('error: actual archive failure', terminal.getvalue())
        self.assertLess(len(terminal.getvalue()), 4100)

    def test_stage_suppresses_generic_command_activity(self):
        terminal, log = io.StringIO(), io.StringIO()
        with patch.object(update_apps, 'PROGRESS_INTERVAL', .01), contextlib.redirect_stdout(update_apps.RunOutput(terminal, log)):
            with tf.Progress(interval=.01).stage('Archive'):
                tf.logged_command([sys.executable, '-c', 'import time; time.sleep(.5)'])
        self.assertIn('Still working: Archive', terminal.getvalue())
        self.assertNotIn('[INFO] Still', terminal.getvalue())

    def test_captured_output_preserves_data_stdout_separate_from_diagnostics(self):
        self.assertTrue(hasattr(tf, 'captured_command'))
        terminal, log = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(update_apps.RunOutput(terminal, log)):
            data = tf.captured_command([sys.executable, '-c', 'import sys; print("data"); print("signing detail", file=sys.stderr)'], timeout=5)
        self.assertEqual(data, b'data\n')
        self.assertNotIn('signing detail', terminal.getvalue())
        self.assertIn('signing detail', log.getvalue())

    def test_prelog_diskutil_error_exposes_actual_stderr(self):
        import subprocess
        terminal = io.StringIO()
        def denied(args, **kwargs):
            kwargs['stderr'].write(b'error: diskutil fixture denied\n')
            raise subprocess.CalledProcessError(1, args)
        with patch.object(tf.subprocess, 'run', side_effect=denied), contextlib.redirect_stderr(terminal), self.assertRaises(tf.UpdateError):
            tf.volume_info()
        self.assertIn('diskutil fixture denied', terminal.getvalue())

    def test_codesign_failure_retains_real_diagnostic(self):
        import subprocess
        terminal, log = io.StringIO(), io.StringIO()
        def denied(args, **kwargs):
            kwargs['stderr'].write(b'error: code object is not signed at all\n')
            raise subprocess.CalledProcessError(1, args)
        with patch.object(tf.subprocess, 'run', side_effect=denied), contextlib.redirect_stdout(update_apps.RunOutput(terminal, log)), contextlib.redirect_stderr(terminal), self.assertRaises(tf.UpdateError):
            tf.signed_entitlements(Path('/fixture.app'))
        self.assertIn('code object is not signed', terminal.getvalue())
        self.assertIn('code object is not signed', log.getvalue())


class ConcurrentLaneTests(unittest.TestCase):
    def test_cancelled_command_stops_its_process_quickly(self):
        import threading
        cancel = threading.Event()
        threading.Timer(.2, cancel.set).start()
        started = time.monotonic()
        with contextlib.redirect_stdout(io.StringIO()), self.assertRaises(update_apps.Cancelled):
            update_apps.command([sys.executable, '-c', 'import time; time.sleep(30)'], timeout=60, cancel=cancel)
        self.assertLess(time.monotonic() - started, 5)

    def test_command_started_after_cancel_never_runs(self):
        import threading
        cancel = threading.Event(); cancel.set()
        marker = Path(tempfile.mkdtemp()) / 'ran'
        with contextlib.redirect_stdout(io.StringIO()), self.assertRaises(update_apps.Cancelled):
            update_apps.command([sys.executable, '-c', f'open({str(marker)!r}, "w")'], cancel=cancel)
        self.assertFalse(marker.exists())

    def test_first_real_failure_wins_and_stops_the_other_lane(self):
        import threading
        cancel = threading.Event(); saw_cancel = []
        def slow():
            saw_cancel.append(cancel.wait(5))
            raise update_apps.Cancelled('stopped')
        def failing():
            raise update_apps.UpdateError('tests failed')
        with self.assertRaisesRegex(update_apps.UpdateError, 'tests failed'):
            update_apps.run_concurrently(cancel, [slow, failing])
        self.assertEqual(saw_cancel, [True])

    def test_lanes_really_overlap_and_all_finish_on_success(self):
        import threading
        barrier = threading.Barrier(2, timeout=5); done = []
        def lane(name):
            return lambda: (barrier.wait(), done.append(name))
        update_apps.run_concurrently(threading.Event(), [lane('a'), lane('b')])
        self.assertEqual(sorted(done), ['a', 'b'])

    def test_every_concurrent_stage_keeps_showing_activity(self):
        import threading
        terminal = io.StringIO()
        with contextlib.redirect_stdout(terminal):
            progress = tf.Progress(interval=.01)
            def lane(title):
                with progress.stage(title):
                    limit = time.monotonic() + 20
                    while f'Still working: {title}' not in terminal.getvalue() and time.monotonic() < limit:
                        time.sleep(.01)
            threads = [threading.Thread(target=lane, args=(title,)) for title in ('Tests', 'Archive')]
            [thread.start() for thread in threads]; [thread.join() for thread in threads]
        self.assertIn('Still working: Tests', terminal.getvalue())
        self.assertIn('Still working: Archive', terminal.getvalue())
