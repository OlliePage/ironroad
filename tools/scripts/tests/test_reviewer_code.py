"""The setup code for Apple's reviewer. Nothing here goes near a server or the clipboard."""
import base64
import contextlib
import hashlib
import io
import json
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).parents[3] / "tools/connection"))
import reviewer_code

KEYS = {"status": "signedIn", "readKey": "irk1_read", "appWriteKey": "irk1_app", "notificationWriteKey": "irk1_notice",
        "accountTag": "a" * 64}


class ReviewerCodeTests(unittest.TestCase):
    def go(self, answer, secret="the-secret"):
        self.sent, self.copied = [], []

        def post(path, body=None, authorization=None):
            self.sent.append((path, body, authorization))
            return {"/auth/apple/challenge": {"nonce": "n1", "ticket": "t1"},
                    "/dev/apple/note": {"identityToken": "note"}, "/auth/apple/sign-in": answer}[path]

        self.output = io.StringIO()
        with patch.object(reviewer_code, "post", post), patch.object(reviewer_code.getpass, "getpass", lambda _: secret), \
                patch.object(reviewer_code.subprocess, "run", lambda *a, **k: self.copied.append(k["input"].decode())), \
                contextlib.redirect_stdout(self.output), contextlib.redirect_stderr(self.output):
            return reviewer_code.main()

    def test_the_code_holds_one_players_own_keys_and_their_name(self):
        self.assertEqual(self.go(KEYS), 0)
        code, = self.copied
        body = code.removeprefix("IRONROAD1.")
        payload = json.loads(base64.urlsafe_b64decode(body + "=" * (-len(body) % 4)))
        self.assertEqual(payload, {"v": 1, "u": "https://ironroad-dev.fly.dev", "r": "irk1_read", "a": "irk1_app",
                                   "n": "irk1_notice", "t": "a" * 64})
        # It goes to the clipboard and is never shown.
        for hidden in (code, body, "irk1_", "the-secret"):
            self.assertNotIn(hidden, self.output.getvalue())

    def test_the_note_is_for_the_test_server_and_only_it_sees_the_secret(self):
        self.go(KEYS)
        self.assertTrue(reviewer_code.SERVER.startswith("https://ironroad-dev."))
        nonce = hashlib.sha256(b"https://ironroad-dev.fly.dev\nn1").hexdigest()
        self.assertEqual(self.sent, [
            ("/auth/apple/challenge", None, None),
            ("/dev/apple/note", {"subject": "test.apple-reviewer", "nonce": nonce}, "the-secret"),
            ("/auth/apple/sign-in", {"schemaVersion": 1, "ticket": "t1", "identityToken": "note"}, None)])

    def test_somebody_not_let_in_yet_gets_words_and_no_code(self):
        self.assertEqual(self.go({"status": "waiting", "words": ["amber", "otter"]}), 0)
        self.assertIn("amber otter", self.output.getvalue())
        self.assertEqual(self.copied, [])

    def test_no_secret_and_an_odd_answer_make_no_code(self):
        self.assertEqual(self.go(KEYS, secret=" "), 1)
        self.assertEqual(self.sent, [])
        self.assertEqual(self.go({"status": "signedIn"}), 1)
        self.assertEqual(self.copied, [])


if __name__ == "__main__":
    unittest.main()
