"""What the guided script asks, and what it runs. Nothing here goes near Fly."""
import contextlib
import io
from pathlib import Path
import re
import shlex
import sys
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).parents[1]))
import player_accounts

ROOT = Path(__file__).parents[3]


class PlayerAccountsTests(unittest.TestCase):
    def go(self, action, *answers, exit_code=0, fly_app="ironroad", program="ironroad-server"):
        """Runs an action, giving each question its answer. Every answer has to be asked for."""
        self.ran, left = [], list(answers)

        def fly(command, **_):
            self.ran.append(command)
            return SimpleNamespace(stdout="Connecting to fdaa::1\nthe answer\n", stderr="", returncode=exit_code)

        self.output = io.StringIO()
        with patch("builtins.input", lambda _: left.pop(0)), patch.object(player_accounts.subprocess, "run", fly), \
                contextlib.redirect_stdout(self.output):
            code = player_accounts.main([action] if action else [])
        self.assertEqual(left, [])
        # Everything goes to the chosen server's own program, as the server's own user.
        self.commands = []
        for command in self.ran:
            self.assertEqual(command[:-1], [player_accounts.FLY, "ssh", "console", "-a", fly_app, "-C"])
            words = shlex.split(command[-1])
            self.assertEqual(words[:5], [*player_accounts.AS_SERVER_USER, f"/app/{program}"])
            self.commands.append(words[5:])
        return code

    def test_a_new_player(self):
        self.assertEqual(self.go("let-in", "live", " Amber  Otter ", "n", "Sam O'Hara", "yes"), 0)
        self.assertEqual(self.commands, [["account-list"], ["account-admit", "--words", "amber-otter", "--label", "Sam O'Hara"]])
        self.assertNotIn("Connecting to", self.output.getvalue())

    def test_somebody_who_already_plays(self):
        self.go("let-in", "live", "amber-otter", "y", "owner", "n", "yes")
        self.assertEqual(self.commands[1], ["account-link", "--words", "amber-otter", "--user", "owner"])
        self.go("let-in", "live", "amber, otter", "yes", "owner", "y", "yes")
        self.assertEqual(self.commands[1], ["account-link", "--words", "amber-otter", "--user", "owner", "--replace"])

    def test_the_other_changes(self):
        self.go("refuse", "live", "amber otter", "yes")
        self.assertEqual(self.commands[1], ["account-refuse", "--words", "amber-otter"])
        self.go("sign-out", "live", "n", "owner", "yes")
        self.assertEqual(self.commands[1], ["account-sign-out", "--user", "owner"])
        self.go("sign-out", "live", "y", "yes")
        self.assertEqual(self.commands[1], ["account-sign-out", "--all"])
        self.go("close", "live", "a-friend", "yes")
        self.assertEqual(self.commands[1], ["account-close", "--user", "a-friend"])

    def test_nothing_changes_without_a_typed_yes(self):
        for answers in (["refuse", "live", "amber otter"], ["close", "live", "a-friend"], ["sign-out", "live", "y"],
                        ["let-in", "live", "amber otter", "n", "Sam"]):
            for answer in ("", "y", "YES", "no"):
                self.assertEqual(self.go(*answers, answer), 1)
                self.assertEqual(self.commands, [["account-list"]])

    def test_nothing_changes_when_the_players_cannot_be_listed(self):
        self.assertEqual(self.go("let-in", "live", exit_code=74), 2)
        self.assertEqual(self.commands, [["account-list"]])

    def test_an_answer_that_makes_no_sense_runs_nothing(self):
        for answers in (["let-in", "live", "amber"], ["let-in", "live", "amber otter", "perhaps"],
                        ["let-in", "live", "amber otter", "n", "--words"], ["let-in", "live", "amber otter", "n", "a" * 41],
                        ["let-in", "live", "amber otter", "y", "own er"], ["close", "live", "--all"]):
            self.assertEqual(self.go(*answers), 2)
            self.assertEqual(self.commands, [["account-list"]])
        self.assertEqual(self.go("list", "production"), 2)
        self.assertEqual(self.ran, [])

    def test_the_test_server_is_asked_in_its_own_name_and_the_live_one_is_not(self):
        test = {"fly_app": "ironroad-dev", "program": "ironroad-qa-server"}
        self.assertEqual(self.go("let-in", "test", "amber otter", "n", "Sam", "yes", **test), 0)
        self.assertEqual(self.commands, [["account-list"], ["account-admit", "--words", "amber-otter", "--label", "Sam"]])
        self.assertIn("$ ironroad-qa-server account-admit", self.output.getvalue())
        self.go("costs", "test", "", "", **test)
        self.assertEqual(self.commands, [["account-usage"]])

    def test_the_question_names_the_server(self):
        for server in ("live", "test"):
            prompts, answers = [], [server, "a-friend", ""]

            def answer(prompt):
                prompts.append(prompt)
                return answers.pop(0)

            fly = SimpleNamespace(stdout="", stderr="", returncode=0)
            with patch("builtins.input", answer), patch.object(player_accounts.subprocess, "run", lambda *_, **__: fly), \
                    contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(player_accounts.main(["close"]), 1)
            self.assertIn(f"on the {server.upper()} server", prompts[-1])

    def test_each_server_is_the_one_that_is_deployed(self):
        for (app, program), config, image in ((player_accounts.SERVERS["live"], "game/deploy/fly.toml", "game/deploy/Dockerfile"),
                                              (player_accounts.SERVERS["test"], "game/deploy/fly.dev.toml", "game/deploy/Dockerfile.dev")):
            self.assertIn(f'app = "{app}"\n', (ROOT / config).read_text())
            recipe = (ROOT / image).read_text()
            self.assertIn("WORKDIR /app\n", recipe)
            self.assertIn(f"/release/{program} ./{program}\n", recipe)

    def test_looking_asks_for_no_yes(self):
        self.go(None, "live", "list")
        self.assertEqual(self.commands, [["account-list"]])
        self.go("costs", "live", "", "")
        self.assertEqual(self.commands, [["account-usage"]])
        self.go("costs", "live", "2027-01", "£3.42")
        self.assertEqual(self.commands, [["account-usage", "--month", "2027-01", "--bill", "3.42"]])
        self.assertEqual(self.go("costs", "live", "january"), 2)
        self.go("xp", "live", "a-friend", "", "")
        self.assertEqual(self.commands, [["account-list"], ["account-xp", "--user", "a-friend"]])
        self.go("xp", "live", "a-friend", "Chest", "2026-12-29")
        self.assertEqual(self.commands[1], ["account-xp", "--user", "a-friend", "--skill", "chest", "--since", "2026-12-29"])
        self.assertEqual(self.go("xp", "live", "a-friend", "chest", "yesterday"), 2)

    def test_every_command_is_one_the_server_has(self):
        grammar = (ROOT / "game/sources/IronroadServer/ServerCommandLine.swift").read_text()
        for name in set(re.findall(r'"(account-[a-z-]+)"', (ROOT / "tools/scripts/player_accounts.py").read_text())):
            self.assertIn(f"ironroad-server {name}", grammar)


if __name__ == "__main__":
    unittest.main()
