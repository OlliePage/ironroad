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

ROOT = Path(__file__).resolve().parents[2]


class UpdateRoutingTests(unittest.TestCase):
    def invoke(self, *goals, status=0):
        with tempfile.TemporaryDirectory() as directory:
            fake = Path(directory) / 'python3'
            fake.write_text('#!/bin/sh\nprintf "%s\\n" "$*"\nexit ' + str(status) + '\n')
            fake.chmod(0o700)
            return subprocess.run(['make', '--no-print-directory', *goals], cwd=ROOT,
                                  env=dict(os.environ, PATH=directory + ':' + os.environ['PATH']),
                                  text=True, capture_output=True)

    def test_default_and_foreground_upload_once(self):
        for goals in ((), ('update',), ('update-foreground',), ('update', 'update-foreground')):
            with self.subTest(goals=goals):
                result = self.invoke(*goals)
                self.assertEqual(result.returncode, 0)
                self.assertEqual([line for line in result.stdout.splitlines() if line.startswith('scripts/')],
                                 ['scripts/prepare_testflight.py upload'])

    def test_check_uses_read_only_apple_preflight(self):
        result = self.invoke('update-check')
        self.assertEqual(result.stdout.strip(), 'scripts/prepare_testflight.py check-auth')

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
            run.assert_called_once_with(tf, None, timeout=1800)
        with patch.object(upload, 'main', side_effect=upload.UploadError('processing failed')):
            self.assertNotEqual(tf.main(['upload']), 0)

    def test_current_approved_ssd(self):
        self.assertEqual(str(tf.VOLUME), '/Volumes/1TB_SSD_Storage')
        self.assertEqual(tf.VOLUME_UUID, 'F4A058E2-EB97-4268-A3B0-E4D8147C3AD2')
        self.assertTrue(tf.RUNS.is_relative_to(tf.VOLUME))
