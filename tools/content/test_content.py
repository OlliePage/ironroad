#!/usr/bin/env python3
"""Tests for content.py (standard library `unittest` only).

Run: python3 -m unittest tools/content/test_content.py
"""

from __future__ import annotations

import importlib
import json
import os
import plistlib
import subprocess
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools" / "scripts"))
import content  # noqa: E402
import prepare_testflight  # noqa: E402


class ScratchPathTests(unittest.TestCase):
    def setUp(self):
        self.enterContext(mock.patch("content._ssd_mounted", return_value=True))
        self.enterContext(mock.patch("content.subprocess.check_output", return_value=plistlib.dumps({
            "VolumeUUID": content.SSD_UUID, "MountPoint": str(content.SSD_VOLUME), "Writable": True,
        })))
        self.enterContext(mock.patch("content.os.access", return_value=True))
        self.enterContext(mock.patch("shutil.disk_usage", return_value=SimpleNamespace(free=20 * 1024**3)))

    def test_env_override_is_explicit_absolute_machine_choice(self):
        path, source = content.scratch_choice({"IRONROAD_CONTENT_SCRATCH": "/tmp/my-scratch"})
        self.assertEqual(path, Path("/tmp/my-scratch").resolve())
        self.assertEqual(source, "IRONROAD_CONTENT_SCRATCH")

    def test_empty_or_relative_override_is_refused(self):
        for value in ["", "relative-build"]:
            with self.subTest(value=value), self.assertRaisesRegex(ValueError, "absolute"):
                content.scratch_choice({"IRONROAD_CONTENT_SCRATCH": value})

    def test_ssd_used_when_verified_and_no_override(self):
        path, source = content.scratch_choice({})
        self.assertEqual(path, content.SSD_ROOT / "Development/Scratch/ironroad/content-tool")
        self.assertEqual(source, "the external SSD")

    def test_each_mac_uses_the_drive_its_releases_use(self):
        # On Ollie's other Mac, publishing a diary list needed a setting nobody had written down.
        self.addCleanup(importlib.reload, content)
        for volume in ("/Volumes/2TB_SSD_Storage", "/Volumes/1TB_SSD_Storage"):
            with self.subTest(volume=volume), mock.patch("pathlib.Path.is_mount", lambda path: str(path) == volume):
                importlib.reload(content)
                self.assertEqual((content.SSD_VOLUME, content.SSD_UUID), prepare_testflight.approved_volume())
                self.assertEqual(content.SSD_VOLUME, Path(volume))

    @mock.patch("content._ssd_mounted", return_value=False)
    def test_absent_ssd_refuses_instead_of_repo_fallback(self, _mounted):
        with self.assertRaisesRegex(ValueError, "not mounted"):
            content.scratch_choice({})

    def test_wrong_uuid_mount_or_readonly_volume_is_refused(self):
        for update in [{"VolumeUUID": "other"}, {"MountPoint": "/Volumes/other"}, {"Writable": False}]:
            info = {"VolumeUUID": content.SSD_UUID, "MountPoint": str(content.SSD_VOLUME), "Writable": True}
            info.update(update)
            with self.subTest(update=update), mock.patch("content.subprocess.check_output", return_value=plistlib.dumps(info)):
                with self.assertRaisesRegex(ValueError, "identity|permission"):
                    content.scratch_choice({})

    @mock.patch("content._ssd_mounted", return_value=False)
    def test_external_override_cannot_bypass_missing_mount(self, _mounted):
        with self.assertRaisesRegex(ValueError, "not mounted"):
            content.scratch_choice({"IRONROAD_CONTENT_SCRATCH": str(content.SSD_ROOT / "custom")})

    def test_low_space_or_unwritable_ancestor_is_refused(self):
        with mock.patch("shutil.disk_usage", return_value=SimpleNamespace(free=1)):
            with self.assertRaisesRegex(ValueError, "free"):
                content.scratch_choice({})
        with mock.patch("content.os.access", return_value=False):
            with self.assertRaisesRegex(ValueError, "writable"):
                content.scratch_choice({})

    def test_unreadable_or_malformed_volume_identity_is_refused(self):
        for response in [b"not a plist", plistlib.dumps([])]:
            with self.subTest(response=response), mock.patch("content.subprocess.check_output", return_value=response):
                with self.assertRaises(ValueError):
                    content.scratch_choice({})
        with mock.patch("content.subprocess.check_output", side_effect=subprocess.TimeoutExpired("diskutil", 15)):
            with self.assertRaisesRegex(ValueError, "verify"):
                content.scratch_choice({})

    def test_resolved_scratch_or_cache_symlink_cannot_escape(self):
        default = content.SSD_ROOT / "Development/Scratch/ironroad/content-tool"
        original_resolve = Path.resolve
        for escaped in [default, default / "package-cache", default / "module-cache", default / "tmp"]:
            def resolve(path, *args, **kwargs):
                return Path("/private/tmp/escaped-cache") if path == escaped else original_resolve(path, *args, **kwargs)
            with self.subTest(escaped=escaped), mock.patch("content.Path.resolve", new=resolve):
                with self.assertRaisesRegex(ValueError, "outside"):
                    content.scratch_choice({})


class StorageFailureTests(unittest.TestCase):
    @mock.patch("content.scratch_choice", side_effect=ValueError("SSD not mounted"))
    @mock.patch("content.subprocess.run")
    def test_check_and_export_refuse_before_starting_swift(self, run, _choice):
        self.assertEqual(content.cmd_check(False), 1)
        self.assertEqual(content.run_export_json(), ("", 1))
        run.assert_not_called()


class CleanTests(unittest.TestCase):
    def test_strips_whitespace(self):
        self.assertEqual(
            content.clean("  https://ironroad.fly.dev  \n"), "https://ironroad.fly.dev"
        )

    def test_drops_stray_backslash_escapes(self):
        self.assertEqual(
            content.clean(r"https://localhost:8443\?x\=1\&y\=2"),
            "https://localhost:8443?x=1&y=2",
        )

    def test_leaves_other_backslashes_alone(self):
        # A real key generated with an unusual symbol set must not be mangled:
        # only a backslash immediately before ?, &, =, or whitespace is dropped.
        self.assertEqual(content.clean("abc\\Kdef"), "abc\\Kdef")


class CheckCommandTests(unittest.TestCase):
    def setUp(self):
        self.enterContext(mock.patch("content.scratch_choice", return_value=(Path("/external/test-build"), "test scratch")))
        self.enterContext(mock.patch("content.Path.mkdir"))

    @mock.patch("content.subprocess.run")
    def test_check_builds_expected_command_without_movements(self, mock_run):
        mock_run.return_value = subprocess.CompletedProcess(args=[], returncode=0)
        code = content.cmd_check(show_movements=False)
        self.assertEqual(code, 0)
        command = mock_run.call_args.args[0]
        self.assertEqual(command[:2], ["swift", "run"])
        self.assertIn("--scratch-path", command)
        self.assertEqual(command[command.index("--cache-path") + 1], "/external/test-build/package-cache")
        environment = mock_run.call_args.kwargs["env"]
        self.assertEqual(environment["TMPDIR"], "/external/test-build/tmp")
        self.assertEqual(environment["CLANG_MODULE_CACHE_PATH"], "/external/test-build/module-cache")
        self.assertEqual(command[-2:], ["ironroad-content", "check"])
        self.assertNotIn("--movements", command)
        self.assertEqual(mock_run.call_args.kwargs["cwd"], str(content.ROOT))

    @mock.patch("content.subprocess.run")
    def test_check_appends_movements_flag(self, mock_run):
        mock_run.return_value = subprocess.CompletedProcess(args=[], returncode=0)
        content.cmd_check(show_movements=True)
        command = mock_run.call_args.args[0]
        self.assertEqual(command[-1], "--movements")

    @mock.patch("content.subprocess.run")
    def test_check_passes_on_every_item_that_never_shipped(self, mock_run):
        mock_run.return_value = subprocess.CompletedProcess(args=[], returncode=0)
        content.main(["check", "--never-shipped", "moon_sickle", "--never-shipped", "moon_helm"])
        command = mock_run.call_args.args[0]
        self.assertEqual(
            command[command.index("check") + 1:],
            ["--never-shipped", "moon_sickle", "--never-shipped", "moon_helm"],
        )

    @mock.patch("content.subprocess.run")
    def test_check_passes_exit_code_through(self, mock_run):
        mock_run.return_value = subprocess.CompletedProcess(args=[], returncode=1)
        self.assertEqual(content.cmd_check(show_movements=False), 1)


class SslContextTests(unittest.TestCase):
    def test_live_uses_default_trust_store(self):
        context = content.ssl_context_for(is_live=True)
        self.assertIsNotNone(context)

    def test_test_server_refuses_when_certificate_missing(self):
        # Point at a path that is guaranteed not to exist, rather than asserting
        # something about content.QA_CERTIFICATE's real, environment-dependent
        # state: a checkout that has already run the QA server (this one has)
        # carries a real tools/qa/certs/localhost.crt, so this must not assume absence.
        missing = Path("/nonexistent-for-test/qa/certs/localhost.crt")
        with mock.patch.object(content, "QA_CERTIFICATE", missing):
            self.assertIsNone(content.ssl_context_for(is_live=False))

    @unittest.skipUnless(
        content.QA_CERTIFICATE.exists(),
        "no local QA certificate to test against in this checkout",
    )
    def test_test_server_trusts_certificate_when_present(self):
        # Opportunistic: proves the happy path for real when this checkout
        # already has a QA certificate (as this one does), without requiring
        # every environment to have run the QA server first.
        context = content.ssl_context_for(is_live=False)
        self.assertIsNotNone(context)


class FormatReceiptTests(unittest.TestCase):
    def test_no_changes(self):
        line = content.format_receipt(
            {
                "version": 5,
                "diaries": 7,
                "tasks": 125,
                "added": [],
                "changed": [],
                "removed": [],
            }
        )
        self.assertIn("Published version 5", line)
        self.assertIn("no changes", line)

    def test_added_changed_removed(self):
        line = content.format_receipt(
            {
                "version": 3,
                "diaries": 7,
                "tasks": 125,
                "added": ["road.easy.new-task"],
                "changed": ["hills.easy.hike"],
                "removed": [],
            }
        )
        self.assertIn("Published version 3", line)
        self.assertIn("1 tasks added (road.easy.new-task)", line)
        self.assertIn("1 changed (hills.easy.hike)", line)


class ExplainErrorTests(unittest.TestCase):
    def test_401_refused_key(self):
        self.assertEqual(
            content.explain_error(
                401, {"error": {"code": "unauthorized", "message": "no"}}
            ),
            "The server refused the publishing key.",
        )

    def test_413_too_large(self):
        self.assertIn("too large", content.explain_error(413, None))

    def test_503_publishing_unavailable_names_the_env_var(self):
        payload = {
            "error": {"code": "content_publishing_unavailable", "message": "off"}
        }
        message = content.explain_error(503, payload)
        self.assertIn("CONTENT_PUBLISH_API_KEY", message)
        self.assertIn("not been set", message)

    def test_400_content_invalid_lists_problems(self):
        payload = {
            "error": {
                "code": "content_invalid",
                "message": "The content has problems.",
                "problems": [
                    "diary_task road.easy.run-5km: activity_distance needs metres"
                ],
            }
        }
        message = content.explain_error(400, payload)
        self.assertIn("diary_task road.easy.run-5km", message)

    def test_400_invalid_request(self):
        payload = {"error": {"code": "invalid_request", "message": "bad body"}}
        self.assertIn("did not recognise", content.explain_error(400, payload))


class PublishFlowTests(unittest.TestCase):
    def setUp(self):
        self.enterContext(mock.patch("content.scratch_choice", return_value=(Path("/external/test-build"), "test scratch")))
        self.enterContext(mock.patch("content.Path.mkdir"))

    @mock.patch("content.urllib.request.urlopen")
    @mock.patch("builtins.input")
    @mock.patch("content.getpass.getpass")
    @mock.patch("content.subprocess.run")
    def test_publish_stops_when_check_fails(
        self, mock_run, mock_getpass, mock_input, mock_urlopen
    ):
        mock_run.return_value = subprocess.CompletedProcess(args=[], returncode=1)
        code = content.cmd_publish()
        self.assertEqual(code, 1)
        mock_input.assert_not_called()
        mock_getpass.assert_not_called()
        mock_urlopen.assert_not_called()
        mock_run.assert_called_once()

    @mock.patch("content.urllib.request.urlopen")
    @mock.patch("content.getpass.getpass", return_value="a-live-key")
    @mock.patch("builtins.input")
    @mock.patch("content.subprocess.run")
    def test_live_path_refuses_without_typed_PUBLISH(
        self, mock_run, mock_input, mock_getpass, mock_urlopen
    ):
        mock_run.return_value = subprocess.CompletedProcess(args=[], returncode=0)
        mock_input.side_effect = ["2", "", "no thanks"]
        code = content.cmd_publish()
        self.assertEqual(code, 1)
        mock_urlopen.assert_not_called()
        # check ran, but export-json must never have been reached either.
        self.assertEqual(mock_run.call_count, 1)

    @mock.patch.dict(os.environ)
    @mock.patch("content.urllib.request.urlopen")
    @mock.patch("content.getpass.getpass", return_value="a-live-key")
    @mock.patch("builtins.input")
    @mock.patch("content.subprocess.run")
    def test_request_carries_key_and_json_body(
        self, mock_run, mock_input, mock_getpass, mock_urlopen
    ):
        # Isolated from whatever the real shell happens to export: without this,
        # a CONTENT_PUBLISH_API_KEY already set in the environment running the
        # suite would silently skip getpass and break the assertion below.
        os.environ.pop("CONTENT_PUBLISH_API_KEY", None)
        exported_json = (
            '{"schemaVersion":1,"diaries":[],"movements":[],"tasks":[],"rewards":[]}'
        )
        mock_run.side_effect = [
            subprocess.CompletedProcess(args=[], returncode=0),  # check
            subprocess.CompletedProcess(
                args=[], returncode=0, stdout=exported_json
            ),  # export-json
        ]
        mock_input.side_effect = ["2", "", "PUBLISH"]
        receipt = {
            "version": 4,
            "diaries": 7,
            "tasks": 125,
            "added": [],
            "changed": [],
            "removed": [],
        }
        response = mock.MagicMock()
        response.read.return_value = json.dumps(receipt).encode("utf-8")
        response.__enter__.return_value = response
        mock_urlopen.return_value = response

        code = content.cmd_publish()

        self.assertEqual(code, 0)
        mock_getpass.assert_called_once()
        request = mock_urlopen.call_args.args[0]
        self.assertTrue(request.full_url.endswith("/content"))
        self.assertEqual(request.get_header("Authorization"), "a-live-key")
        self.assertEqual(request.data, exported_json.encode("utf-8"))

    @mock.patch.dict(os.environ, {"CONTENT_PUBLISH_API_KEY": "  key-with-a\\&b  "})
    @mock.patch("content.urllib.request.urlopen")
    @mock.patch("content.getpass.getpass")
    @mock.patch("builtins.input")
    @mock.patch("content.subprocess.run")
    def test_environment_key_is_used_cleaned_and_skips_getpass(
        self, mock_run, mock_input, mock_getpass, mock_urlopen
    ):
        exported_json = (
            '{"schemaVersion":1,"diaries":[],"movements":[],"tasks":[],"rewards":[]}'
        )
        mock_run.side_effect = [
            subprocess.CompletedProcess(args=[], returncode=0),  # check
            subprocess.CompletedProcess(
                args=[], returncode=0, stdout=exported_json
            ),  # export-json
        ]
        mock_input.side_effect = ["2", "", "PUBLISH"]
        receipt = {
            "version": 1,
            "diaries": 7,
            "tasks": 125,
            "added": [],
            "changed": [],
            "removed": [],
        }
        response = mock.MagicMock()
        response.read.return_value = json.dumps(receipt).encode("utf-8")
        response.__enter__.return_value = response
        mock_urlopen.return_value = response

        code = content.cmd_publish()

        self.assertEqual(code, 0)
        mock_getpass.assert_not_called()
        request = mock_urlopen.call_args.args[0]
        self.assertEqual(request.get_header("Authorization"), "key-with-a&b")


class InterruptedInputTests(unittest.TestCase):
    def setUp(self):
        self.enterContext(mock.patch("content.scratch_choice", return_value=(Path("/external/test-build"), "test scratch")))
        self.enterContext(mock.patch("content.Path.mkdir"))

    @mock.patch("content.subprocess.run")
    @mock.patch("builtins.input", side_effect=EOFError)
    def test_eof_at_prompt_exits_cleanly_instead_of_a_traceback(
        self, mock_input, mock_run
    ):
        mock_run.return_value = subprocess.CompletedProcess(args=[], returncode=0)
        self.assertEqual(content.main(["publish"]), 1)

    @mock.patch("content.subprocess.run")
    @mock.patch("builtins.input", side_effect=KeyboardInterrupt)
    def test_ctrl_c_at_prompt_exits_cleanly_instead_of_a_traceback(
        self, mock_input, mock_run
    ):
        mock_run.return_value = subprocess.CompletedProcess(args=[], returncode=0)
        self.assertEqual(content.main(["publish"]), 1)


if __name__ == "__main__":
    unittest.main()
