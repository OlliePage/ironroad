"""The release's notification check, run for real against a small stand-in server."""

import http.server
import json
import os
import pathlib
import shutil
import subprocess
import threading
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parents[1] / "verify-notifications.sh"
READ, APP, PUSH = (name * 32 for name in "rap")
UNSEEN = "/outcomes?state=unseen&limit=1"
CATEGORIES = ("bonusEvents", "decayWarnings", "levelUps", "lootReady", "workoutSummaries", "zeroXPDiagnostics")


def page(items=(), outcomes=(), unseen=0, more=False, **extra):
    return {"schemaVersion": 1, "items": list(items), "outcomes": list(outcomes), "unseenCount": unseen,
            "hasMore": more, **extra}


@unittest.skipUnless(shutil.which("jq") and shutil.which("curl"), "the check needs jq and curl")
class VerifyNotificationsTests(unittest.TestCase):
    def check(self, answer, categories=CATEGORIES):
        class Server(http.server.BaseHTTPRequestHandler):
            def reply(self):
                self.rfile.read(int(self.headers.get("Content-Length", 0)))
                key, body = self.headers.get("Authorization"), {}
                if self.path == "/health":
                    status = 200
                elif self.path == UNSEEN:
                    status, body = (200, answer) if key == READ else (401, {})
                elif self.path == "/notification-preferences" and self.command == "GET":
                    status = 200 if key == READ else 401
                    body = {"schemaVersion": 1, "revision": 1, "preferences": dict.fromkeys(categories, True)}
                elif self.path == "/notification-preferences":
                    status = 400 if key == APP else 401
                elif self.command == "PUT":
                    status = 400 if key == PUSH else 401
                else:
                    status = 404 if key == PUSH else 401
                data = json.dumps(body).encode()
                self.send_response(status)
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

            do_GET = do_PUT = reply

            def log_message(self, *_):
                pass

        with http.server.ThreadingHTTPServer(("127.0.0.1", 0), Server) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            environment = {
                "PATH": os.environ["PATH"], "ALLOW_INSECURE_LOCALHOST": "1", "READ_API_KEY": READ,
                "APP_WRITE_API_KEY": APP, "NOTIFICATION_WRITE_API_KEY": PUSH,
                "IRONROAD_SERVER_URL": f"http://127.0.0.1:{server.server_port}",
            }
            result = subprocess.run(["bash", str(SCRIPT)], env=environment, capture_output=True, text=True, timeout=60)
            server.shutdown()
        return result

    def test_a_healthy_server_passes_every_check(self):
        result = self.check(page())
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.count("PASS:"), 17)

    def test_a_waiting_notice_that_is_not_a_workout_passes(self):
        # A correction or a decay warning is an item and never an outcome.
        self.assertEqual(self.check(page(items=[{"kind": "correction"}], unseen=1)).returncode, 0)
        self.assertEqual(self.check(page(items=[{"kind": "decayDigest"}], unseen=3, more=True)).returncode, 0)

    def test_a_field_added_later_passes(self):
        self.assertEqual(self.check(page(somethingNew=1)).returncode, 0)

    def test_a_notification_switch_added_later_passes_and_a_lost_one_fails(self):
        self.assertEqual(self.check(page(), (*CATEGORIES, "somethingNew")).returncode, 0)
        self.assertEqual(self.check(page(), CATEGORIES[1:]).returncode, 1)

    def test_a_wrong_answer_still_fails(self):
        without_items = page()
        del without_items["items"]
        workout = {"kind": "outcome"}
        for wrong in (without_items, page(schemaVersion=2), page(items=[workout], outcomes=[workout], unseen=0),
                      page(items=[workout], outcomes=[workout], unseen=2, more=False), page(more="no"), []):
            result = self.check(wrong)
            self.assertEqual(result.returncode, 1, wrong)
            self.assertIn("unseen outcome response has an invalid shape", result.stderr)


if __name__ == "__main__":
    unittest.main()
