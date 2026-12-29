"""No real push traffic: read-only lookup boundaries and secret-safe failures."""
import base64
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
        source = Path(__file__).parents[3] / "tools/connection/update_push_target.c"
        subprocess.run(["cc", "-Wall", "-Wextra", "-Werror", source, "-o", cls.binary], check=True, capture_output=True)

    @classmethod
    def tearDownClass(cls):
        cls.temporary.cleanup()

    def setUp(self):
        self.database = self.root / (self.id().split(".")[-1] + ".sqlite")
        with sqlite3.connect(self.database) as db:
            db.execute("CREATE TABLE device_push_registration (user_id, installation_id, platform, environment, topic, enabled, "
                       "token BLOB, revision INTEGER, updated_at DOUBLE, disabled_reason TEXT)")
            db.executemany("INSERT INTO device_push_registration VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)", [
                ("test-owner", "phone-id", "ios", "sandbox", "uk.co.ollie.ironroad", 1, b"selected", 3, 1790964300.5, None),
                ("other-owner", "phone-id", "ios", "sandbox", "uk.co.ollie.ironroad", 1, b"other-user", 1, 1790964200, None),
                ("test-owner", "watch-id", "watchos", "sandbox", "uk.co.ollie.ironroad.watch", 1, b"watch", 1, 1790964100, None),
                ("test-owner", "old-phone", "ios", "production", "uk.co.ollie.ironroad", 0, b"old-phone", 2, 1789905600, None),
                ("test-owner", "disabled", "ios", "sandbox", "uk.co.ollie.ironroad", 0, b"disabled", 6, 1790964005.75, "apns_invalid_token"),
                ("other-owner", "disabled", "ios", "sandbox", "uk.co.ollie.ironroad", 0, b"other-off", 9, 1790964005, "app_request"),
                ("test-owner", "prod", "ios", "production", "uk.co.ollie.ironroad", 1, b"prod", 1, 1790964000, None),
                ("test-owner", "wrong-topic", "ios", "sandbox", "other.app", 1, b"wrong-topic", 1, 1790964000, None),
                ("test-owner", "wrong-topic-off", "ios", "sandbox", "other.app", 0, b"wrong-off", 1, 1790964000, "app_request")])

    # Devices that are on, as the one-time setup copies them.
    ON = ["ios phone-id sandbox", "watchos watch-id sandbox", "ios prod production"]

    def run_reader(self, *arguments):
        """Every run also proves that it wrote nothing, a journal included."""
        def files():
            return {path.name: hashlib.sha256(path.read_bytes()).digest() for path in self.root.glob(self.database.name + "*")}
        before = files()
        result = subprocess.run([self.binary, self.database, "test-owner", *arguments], capture_output=True, text=True)
        self.assertEqual(files(), before)
        return result

    def test_returns_only_confirmed_owner_platform_and_installation(self):
        result = self.run_reader("ios", "phone-id")
        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stdout.strip(), "sandbox " + b"selected".hex())

    def test_testflight_installation_returns_its_production_environment(self):
        # A TestFlight build re-registers the same Keychain installation as production.
        result = self.run_reader("ios", "prod")
        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stdout.strip(), "production " + b"prod".hex())

    def test_setup_listing_contains_no_tokens_or_ineligible_rows(self):
        result = self.run_reader()
        self.assertEqual(result.returncode, 0)
        self.assertEqual([line for line in result.stdout.splitlines() if not line.startswith("off ")], self.ON)

    def test_listing_says_when_and_why_a_device_was_switched_off(self):
        result = self.run_reader()
        self.assertEqual(result.returncode, 0)
        # The latest first, and nothing for another owner or another app.
        self.assertEqual(result.stdout.splitlines(), self.ON + [
            "off ios disabled sandbox revision=6 reason=apns_invalid_token since=2026-10-02T18:00:05Z",
            "off ios old-phone production revision=2 reason=not-recorded since=2026-09-20T12:00:00Z"])

    def test_listing_never_shows_a_token_even_if_one_was_stored_as_the_reason(self):
        token = bytes(range(0xa0, 0xc0))
        shown = "off ios disabled sandbox revision=6 reason={} since=2026-10-02T18:00:05Z"
        for reason, word in ((token.hex(), "unrecognised"), (token.hex()[:16], "unrecognised"),
                             (base64.b64encode(token).decode(), "unrecognised"),
                             ("abcdef" * 6, "unrecognised"), ("two words", "unrecognised"), ("", "unrecognised"),
                             ("token_reassigned", "token_reassigned"), ("app_request", "app_request"),
                             # A word a later server may add.
                             ("signed_out", "signed_out")):
            with self.subTest(reason=reason):
                with sqlite3.connect(self.database) as db:
                    db.execute("UPDATE device_push_registration SET token=?, disabled_reason=? WHERE installation_id='disabled'",
                               (token, reason))
                result = self.run_reader()
                self.assertEqual(result.returncode, 0)
                self.assertIn(shown.format(word), result.stdout.splitlines())
                for secret in (token.hex(), token.hex()[:8], token.hex()[-8:], base64.b64encode(token).decode()[:8],
                               hashlib.sha256(token).hexdigest()[:8]):
                    self.assertNotIn(secret, result.stdout)

    def test_database_from_before_the_reason_was_recorded_says_so(self):
        with sqlite3.connect(self.database) as db:
            db.execute("CREATE TABLE before_v80 AS SELECT user_id, installation_id, platform, environment, topic, enabled, "
                       "token, revision, updated_at FROM device_push_registration")
            db.execute("DROP TABLE device_push_registration")
            db.execute("ALTER TABLE before_v80 RENAME TO device_push_registration")
        result = self.run_reader()
        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stdout.splitlines(), self.ON + [
            "off ios disabled sandbox revision=6 reason=not-recorded since=2026-10-02T18:00:05Z",
            "off ios old-phone production revision=2 reason=not-recorded since=2026-09-20T12:00:00Z",
            "Note: this database is from before migration v80, so it has no disabled_reason column "
            "and cannot say why a device was switched off."])
        # Update notices do not need the column.
        self.assertEqual(self.run_reader("ios", "phone-id").stdout.strip(), "sandbox " + b"selected".hex())

    def test_unknown_environment_never_returns_token(self):
        with sqlite3.connect(self.database) as db:
            db.execute("UPDATE device_push_registration SET environment='staging' WHERE installation_id='phone-id'")
        result = self.run_reader("ios", "phone-id")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout, "")

    def test_missing_disabled_wrong_topic_or_wrong_platform_never_returns_token(self):
        for platform, installation in (("ios", "missing"), ("ios", "disabled"),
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


class HelperBuildTests(unittest.TestCase):
    def test_helper_builds_over_stdin_without_sharing_host_folders_with_docker(self):
        # Colima on the M5 Mac shares only the SSD, so bind mounts of .git paths do not exist.
        calls = []
        def transport(arguments, *, data=None, timeout=90):
            calls.append((arguments, data))
            return b"\x7fELF-helper"
        with tempfile.TemporaryDirectory() as directory, \
                patch.object(update_push, "private_command", side_effect=transport), \
                patch.object(update_push.subprocess, "run", return_value=subprocess.CompletedProcess([], 0)):
            remote = update_push.reader(Path(directory), {"flyApp": "app", "machine": "m"})
            built = list((Path(directory) / "push-tools").glob("push-target-*"))
            self.assertEqual([path.read_bytes() for path in built], [b"\x7fELF-helper"])
            self.assertTrue(built[0].stat().st_mode & 0o100)
        arguments, data = calls[0]
        self.assertNotIn("--mount", arguments)
        self.assertIn(b"device_push_registration", data)
        self.assertTrue(remote.startswith("/tmp/ironroad-push-target-"))

    def test_non_executable_build_output_is_not_cached(self):
        with tempfile.TemporaryDirectory() as directory, \
                patch.object(update_push, "private_command", return_value=b"clang: error"):
            with self.assertRaisesRegex(update_push.PushError, "Linux executable"):
                update_push.reader(Path(directory), {"flyApp": "app", "machine": "m"})
            self.assertEqual(list((Path(directory) / "push-tools").iterdir()), [])


class SendTests(unittest.TestCase):
    CONFIG = {"keyPath": "/k.p8", "keyID": "KEY1234567", "teamID": "TEAM123456",
              "devices": {"phone-udid": {"platform": "iOS", "installationID": "phone-id"}}}

    def sent_payload(self, registration, **options):
        sent = []
        def transport(arguments, *, data=None, timeout=90):
            sent.append(json.loads(data))
            return json.dumps({"accepted": True, "apnsID": "notice-id"}).encode()
        with tempfile.TemporaryDirectory() as directory, \
                patch.object(update_push, "configuration", return_value=self.CONFIG), \
                patch.object(update_push, "lookup", return_value=registration), \
                patch.object(update_push, "private_command", side_effect=transport):
            (Path(directory) / "push-tools").mkdir()
            with patch.object(Path, "exists", return_value=True):
                update_push.send(Path(directory), "iOS", "phone-udid", "0.1.0", "3558", "a" * 40, "notice-id", **options)
        return sent[0]

    def test_production_registration_is_sent_through_production_apns(self):
        payload = self.sent_payload("production " + "ab" * 32, kind="available")
        self.assertEqual(payload["environment"], "production")
        self.assertEqual(payload["kind"], "available")
        self.assertEqual(payload["token"], "ab" * 32)

    def test_direct_install_notice_keeps_sandbox_and_installed_wording(self):
        payload = self.sent_payload("sandbox " + "cd" * 32)
        self.assertEqual(payload["environment"], "sandbox")
        self.assertEqual(payload["kind"], "installed")

    def test_notice_refuses_a_registration_left_by_the_other_kind_of_build(self):
        # A direct install right after a TestFlight build still finds the production row;
        # Apple would accept that push but the development-signed app never receives it.
        for registration, kind in (("production " + "ab" * 32, "installed"), ("sandbox " + "ab" * 32, "available")):
            with self.subTest(kind=kind):
                with self.assertRaisesRegex(update_push.PushError, "re-registers"):
                    self.sent_payload(registration, kind=kind)

    def test_unrecognised_lookup_output_sends_nothing(self):
        for registration in ("ab" * 32, "staging " + "ab" * 32, "production not-hex"):
            with self.subTest(registration=registration):
                with self.assertRaisesRegex(update_push.PushError, "valid push"):
                    self.sent_payload(registration)


if __name__ == "__main__":
    unittest.main()
