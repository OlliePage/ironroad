"""Exercise real Make routing without contacting Apple or running native builds."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import prepare_testflight as tf
import testflight_upload as upload

ROOT = Path(__file__).resolve().parents[3]


class UpdateRoutingTests(unittest.TestCase):
    def invoke(self, *goals, status=0):
        with tempfile.TemporaryDirectory() as directory:
            fake = Path(directory) / 'python3'
            fake.write_text('#!/bin/sh\nprintf "%s\\n" "$*"\nexit ' + str(status) + '\n')
            fake.chmod(0o700)
            return subprocess.run(['make', '--no-print-directory', '-C', 'tools', *goals], cwd=ROOT,
                                  env=dict(os.environ, PATH=directory + ':' + os.environ['PATH']),
                                  text=True, capture_output=True)

    def test_default_and_foreground_upload_once(self):
        for goals in ((), ('update',), ('update-foreground',), ('update', 'update-foreground')):
            with self.subTest(goals=goals):
                result = self.invoke(*goals)
                self.assertEqual(result.returncode, 0)
                self.assertEqual([line for line in result.stdout.splitlines() if line.startswith('tools/scripts/')],
                                 ['tools/scripts/prepare_testflight.py upload'])

    def test_check_uses_read_only_apple_preflight(self):
        result = self.invoke('update-check')
        self.assertEqual(result.stdout.strip(), 'tools/scripts/prepare_testflight.py check-auth')

    def test_release_failure_propagates_to_make(self):
        self.assertNotEqual(self.invoke('update', status=1).returncode, 0)

    def test_mixed_release_and_local_selection_fails_before_execution(self):
        for goals in (('update', 'update-local'), ('update', '--', '--watch'),
                      ('update-foreground', 'update-phone'), ('update-check', 'update-local-check')):
            with self.subTest(goals=goals):
                result = self.invoke(*goals)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(result.stdout, '')
                self.assertIn('Do not mix', result.stderr)

    def test_upload_entrypoint_uses_qualified_uploader_and_propagates_failure(self):
        with patch.object(upload, 'main', return_value=0) as run:
            self.assertEqual(tf.main(['upload']), 0)
            run.assert_called_once_with(tf, None, timeout=1800, after_server=False, skip_app_check=None, for_friends=False)
        with patch.object(upload, 'main', side_effect=upload.UploadError('processing failed')):
            self.assertNotEqual(tf.main(['upload']), 0)

    def test_waiting_for_the_server_and_leaving_the_app_check_out_reach_the_uploader(self):
        with patch.object(upload, 'main', return_value=0) as run:
            self.assertEqual(tf.main(['upload', '--after-server', '--skip-app-check', 'no simulators']), 0)
            run.assert_called_once_with(tf, None, timeout=1800, after_server=True, skip_app_check='no simulators', for_friends=False)
            for wrong in (['prepare', '--after-server'], ['check-auth', '--skip-app-check', 'x'], ['upload', '--skip-app-check', ' ']):
                self.assertEqual(tf.main(wrong), 1)
            run.assert_called_once()

    def test_uses_whichever_approved_ssd_is_mounted(self):
        mounted = {'/Volumes/2TB_SSD_Storage': '74D12A56-7E2E-3D69-8DC7-16D8FA0AA851',
                   '/Volumes/1TB_SSD_Storage': 'F4A058E2-EB97-4268-A3B0-E4D8147C3AD2'}
        for path, uuid in mounted.items():
            with self.subTest(path=path), patch.object(Path, 'is_mount', lambda self, p=path: str(self) == p):
                self.assertEqual(tf.approved_volume(), (Path(path), uuid))

    def test_no_approved_ssd_mounted_is_refused_without_fallback(self):
        with patch.object(Path, 'is_mount', return_value=False):
            volume, _ = tf.approved_volume()
            self.assertTrue(str(volume).startswith('/Volumes/'))
            with patch.multiple(tf, VOLUME=volume), self.assertRaisesRegex(tf.UpdateError, 'not mounted'):
                tf.check_storage()

    def test_runs_live_on_the_selected_ssd(self):
        self.assertTrue(tf.RUNS.is_relative_to(tf.VOLUME))
