"""No real push traffic: read-only lookup boundaries and secret-safe failures."""
import hashlib
import json
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).parents[1]))
import update_push


class RegistrationLookupTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temporary = tempfile.TemporaryDirectory()
        cls.root = Path(cls.temporary.name)
        cls.binary = cls.root / "push-target"
        source = Path(__file__).parents[2] / "tools/connection/update_push_target.c"
        subprocess.run(["cc", "-Wall", "-Wextra", "-Werror", source, "-o", cls.binary], check=True, capture_output=True)

    @classmethod
    def tearDownClass(cls):
        cls.temporary.cleanup()

    def setUp(self):
        self.database = self.root / (self.id().split(".")[-1] + ".sqlite")
        with sqlite3.connect(self.database) as db:
            db.execute("CREATE TABLE device_push_registration (user_id, installation_id, platform, environment, topic, enabled, token BLOB)")
            db.executemany("INSERT INTO device_push_registration VALUES (?, ?, ?, ?, ?, ?, ?)", [
                ("test-owner", "phone-id", "ios", "sandbox", "uk.co.ollie.ironroad", 1, b"selected"),
                ("other-owner", "phone-id", "ios", "sandbox", "uk.co.ollie.ironroad", 1, b"other-user"),
                ("test-owner", "watch-id", "watchos", "sandbox", "uk.co.ollie.ironroad.watch", 1, b"watch"),
                ("test-owner", "disabled", "ios", "sandbox", "uk.co.ollie.ironroad", 0, b"disabled"),
                ("test-owner", "prod", "ios", "production", "uk.co.ollie.ironroad", 1, b"prod"),
                ("test-owner", "wrong-topic", "ios", "sandbox", "other.app", 1, b"wrong-topic")])

    def run_reader(self, *arguments):
        before = hashlib.sha256(self.database.read_bytes()).digest()
        result = subprocess.run([self.binary, self.database, "test-owner", *arguments], capture_output=True, text=True)
        self.assertEqual(hashlib.sha256(self.database.read_bytes()).digest(), before)
        return result

    def test_returns_only_confirmed_owner_platform_and_installation(self):
        result = self.run_reader("ios", "phone-id")
        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stdout.strip(), b"selected".hex())

    def test_setup_listing_contains_no_tokens_or_ineligible_rows(self):
        result = self.run_reader()
        self.assertEqual(result.returncode, 0)
        self.assertEqual(set(result.stdout.splitlines()), {"ios phone-id", "watchos watch-id"})

    def test_missing_disabled_production_wrong_topic_or_wrong_platform_never_returns_token(self):
        for platform, installation in (("ios", "missing"), ("ios", "disabled"), ("ios", "prod"),
                                       ("ios", "wrong-topic"), ("watchos", "phone-id"), ("ios", "' OR 1=1--")):
            with self.subTest(platform=platform, installation=installation):
                result = self.run_reader(platform, installation)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(result.stdout, "")

    def test_ambiguous_registration_emits_no_partial_secret(self):
        with sqlite3.connect(self.database) as db:
            db.execute("INSERT INTO device_push_registration SELECT * FROM device_push_registration WHERE user_id='test-owner' AND installation_id='phone-id'")
        result = self.run_reader("ios", "phone-id")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout, "")


class PrivateTransportTests(unittest.TestCase):
    def test_failure_does_not_leak_captured_provider_or_fly_output(self):
        result = subprocess.CompletedProcess(["transport"], 1, b"secret token", b"private key details")
        with patch.object(update_push.subprocess, "run", return_value=result):
            with self.assertRaises(update_push.PushError) as raised:
                update_push.private_command(["transport"])
        self.assertNotIn("secret", str(raised.exception))
        self.assertNotIn("private key", str(raised.exception))

    def test_unmapped_device_cannot_select_someone_elses_registered_token(self):
        with patch.object(update_push, "configuration", return_value={"devices": {}}), \
                patch.object(update_push, "lookup") as lookup:
            with self.assertRaisesRegex(update_push.PushError, "no confirmed"):
                update_push.send(Path("/unused"), "iOS", "unknown-phone", "0.1.0", "100", "a" * 40, "notice-id")
        lookup.assert_not_called()


if __name__ == "__main__":
    unittest.main()
