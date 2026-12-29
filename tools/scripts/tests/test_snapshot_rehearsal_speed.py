"""The 20-minute release: the release image applies the migrations itself,
its build starts early, and the receipt says how long the release took.

No network, Swift, Docker or live copy: Docker and Fly are the stand-ins of
test_snapshot_rehearsal_bootcheck."""

import contextlib
from contextlib import redirect_stderr, redirect_stdout
import datetime
import io
import os
from pathlib import Path
import sys
import threading
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).parents[1]))
sys.path.insert(0, str(Path(__file__).parent))
import snapshot_rehearsal as rehearsal
import test_snapshot_rehearsal_bootcheck as boot


class SpeedCase(boot.BootCheckCase):
    def setUp(self):
        super().setUp()
        # As it is after `stop`: downloaded, and nothing rehearsed or built.
        rehearsal.State("test").update(
            downloaded=True,
            rehearsal_passed_attempt=None,
            rehearsal_source=None,
            rehearsal_exit=None,
            rehearsed_ledger=None,
        )


class FlyHelperTests(unittest.TestCase):
    """Fly's shared background helper held a dead tunnel through 13 minutes of
    the release of 23 December 2026. Each command now runs a helper of its own."""

    def seen_by(self, program, **environment):
        ask = [program, "-c", "echo ${FLY_AGENT_ISOLATED:-shared}"]
        with (
            patch.object(rehearsal, "FLY", "sh"),
            patch.dict(os.environ, environment),
            redirect_stdout(io.StringIO()),
        ):
            if "FLY_AGENT_ISOLATED" not in environment:
                os.environ.pop("FLY_AGENT_ISOLATED", None)
            return rehearsal.run(ask).stdout.strip()

    def test_a_fly_command_runs_its_own_helper(self):
        self.assertEqual(self.seen_by("sh", TMPDIR="/tmp"), "1")

    def test_no_other_program_is_told_anything(self):
        self.assertEqual(self.seen_by("bash", TMPDIR="/tmp"), "shared")

    def test_the_operator_can_ask_for_the_shared_one(self):
        self.assertEqual(
            self.seen_by("sh", TMPDIR="/tmp", FLY_AGENT_ISOLATED="0"), "0"
        )

    def test_a_long_temporary_folder_keeps_the_shared_one(self):
        # The private helper's socket goes there, and Fly refuses a path over
        # the length a socket may have.
        self.assertEqual(self.seen_by("sh", TMPDIR="/tmp/" + "x" * 80), "shared")


class ReleaseImageRehearsalTests(SpeedCase):
    def test_rehearse_works_out_the_ledger_without_building_anything(self):
        with patch.object(rehearsal, "select_build_work_root") as root:
            output = self.step("rehearse")
        root.assert_not_called()
        self.assertEqual(self.host.commands, [])
        self.assertEqual(self.saved("rehearsed_ledger"), boot.MIGRATIONS)
        self.assertEqual(self.saved("appended_migrations"), ["v3-new"])
        self.assertEqual(self.saved("rehearsal_method"), "release image")
        self.assertIn("The boot check must see the release image append: v3-new", output)

    def test_the_release_image_then_applies_and_proves_them(self):
        self.step("rehearse")
        self.step("bootcheck")
        self.assertEqual(self.saved()["status"], "passed")
        self.assertEqual(self.way_back()["status"], "passed")
        self.assertIn("Ready to deploy: yes", self.step("report"))

    def test_it_is_not_called_passed_before_the_image_has_run(self):
        self.step("rehearse")
        output = self.step("report")
        self.assertNotIn("PASSED", output)
        self.assertIn("Rehearsal waits for the boot check (attempt 1)", output)
        self.assertIn("Ready to deploy: no", output)

    def test_an_image_that_leaves_a_migration_out_stops_the_release(self):
        self.step("rehearse")
        self.host.servers[boot.NEW_DIGEST] = boot.older_server
        with self.assertRaises(rehearsal.RehearsalError):
            self.step("bootcheck")
        self.assertIn("Ready to deploy: no", self.step("report"))

    def test_an_image_that_changes_a_protected_table_stops_the_release(self):
        # The local build compared these before and after the migrations. With
        # nothing built here, only the boot check does.
        self.step("rehearse")
        def migrates_and_loses_a_row(database):
            answer = boot.release_server(database)
            boot.change(database, "DELETE FROM xp_award WHERE id = 2")
            return answer

        self.host.servers[boot.NEW_DIGEST] = migrates_and_loses_a_row
        with self.assertRaises(rehearsal.RehearsalError) as stop:
            self.step("bootcheck")
        self.assertIn("Changed: {'xp_award': ['2', '1']}", str(stop.exception))
        checks = self.saved()["boots"][0]["checks"]
        self.assertEqual([name for name, ok in checks.items() if not ok], ["protected_tables_unchanged"])
        self.assertIn("Ready to deploy: no", self.step("report"))

    def test_the_protected_tables_are_the_same_ones_the_local_build_compares(self):
        self.step("rehearse")
        self.step("bootcheck")
        helper = (Path(rehearsal.ROOT) / "tools/scripts/rehearse-sqlite-migrations.sh").read_text()
        listed = helper.split("protected_tables=(\n", 1)[1].split("\n)", 1)[0].split()
        self.assertEqual(len(listed), 15)
        self.assertLessEqual(set(listed), set(self.saved()["protected_tables"]))

    def test_a_history_this_commit_does_not_know_stops_before_any_build(self):
        with patch.object(
            rehearsal, "check_git_tree", lambda: (boot.HEAD, boot.HEAD, ["v1", "v3-new"])
        ):
            with self.assertRaises(rehearsal.RehearsalError) as stop:
                self.step("rehearse")
        self.assertIn("unregistered migration", str(stop.exception))
        self.assertIsNone(self.saved("rehearsal_passed_attempt"))
        self.assertEqual(self.host.commands, [])

    def test_the_boot_check_cannot_be_skipped_when_it_is_the_rehearsal(self):
        self.step("rehearse")
        self.options.skip_bootcheck = True
        with self.assertRaises(rehearsal.RehearsalError) as stop:
            self.step("bootcheck")
        self.assertIn("--local-build", str(stop.exception))
        self.assertIsNone(self.saved())

    def test_skipping_it_is_refused_before_anything_is_created(self):
        with redirect_stderr(io.StringIO()) as errors, self.assertRaises(SystemExit):
            rehearsal.parse_arguments(["all", "--skip-bootcheck"])
        self.assertIn("--local-build", errors.getvalue())
        _, options = rehearsal.parse_arguments(["all", "--skip-bootcheck", "--local-build"])
        self.assertTrue(options.local_build)

    def test_the_local_checks_ask_for_neither_swift_nor_a_build_folder(self):
        commands = []

        def run(arguments, **_):
            commands.append(arguments)
            return rehearsal.Result(0, "", "")

        with (
            patch.object(rehearsal, "run", run),
            patch.object(rehearsal, "select_build_work_root") as root,
            redirect_stdout(io.StringIO()),
        ):
            rehearsal.preflight(rehearsal.State("test"), self.options, docker=False)
        root.assert_not_called()
        self.assertEqual(commands, [["sqlite3", "--version"]])


class EarlyImageBuildTests(SpeedCase):
    """`all --preapprove-rehearsal` builds the image while the snapshot is
    taken, restored and downloaded."""

    def setUp(self):
        super().setUp()
        rehearsal.State("test").update(
            release_image_source=None,
            release_image_pushed_at=None,
            release_image_tag_ref=None,
        )
        self.options.preapprove_rehearsal = True
        self.builds = []
        self.deployed_by_mistake = False
        self.fails = False
        # How many listings Fly fails to give once the image is built.
        self.unread = self.unread_after_build = 0
        original = self.host.fly

        def fly(arguments):
            if arguments[:2] == ["deploy", "--build-only"]:
                self.builds.append(arguments)
                if self.deployed_by_mistake:
                    self.host.serving = {"digest": boot.NEW_DIGEST, "version": 38, "tag": boot.NEW_TAG}
                if self.fails:
                    return 1, ""
                self.host.registry[self.tag] = boot.NEW_DIGEST
                self.unread = self.unread_after_build
                return 0, f"image: {self.tag}\n"
            if arguments[:2] == ["machine", "list"] and self.unread:
                self.unread -= 1
                return 1, ""
            return original(arguments)

        self.host.fly = fly
        self.tag = f"registry.fly.io/ironroad:rehearsed-{boot.HEAD[:12]}"

    def early(self):
        self.output = io.StringIO()
        with redirect_stdout(self.output):
            state = rehearsal.State("test")
            build = rehearsal.EarlyImageBuild(state, self.options)
            build.start()
            build.wait()
        return state, build

    def test_the_boot_check_uses_the_image_built_early(self):
        state, build = self.early()
        build.check()
        with redirect_stdout(io.StringIO()):
            rehearsal.rehearse(state, self.options)
            rehearsal.bootcheck(state, self.options)
        self.assertEqual(len(self.builds), 1)
        self.assertEqual(self.saved()["status"], "passed")
        self.assertEqual(self.saved("release_image_tag_ref"), self.tag)

    def test_it_never_prompts_so_it_waits_for_the_approval_given_at_the_start(self):
        self.options.preapprove_rehearsal = False
        _, build = self.early()
        self.assertFalse(build.started)
        self.assertEqual((self.builds, self.prompted), ([], 0))

    def test_an_image_already_built_from_this_commit_is_not_built_again(self):
        self.early()
        self.early()
        self.assertEqual(len(self.builds), 1)

    def test_a_rehearsal_whose_release_is_live_gets_no_new_image(self):
        # The app is uploaded once the newest release was seen live. Used again, this
        # label would take away the time that says which one that is.
        rehearsal.State("test").update(post_deploy_verified_at="2026-12-23T10:16:00+00:00")
        self.deploy()
        _, build = self.early()
        with self.assertRaises(rehearsal.RehearsalError) as stop:
            build.check()
        self.assertIn("--label <new name>", str(stop.exception))
        self.assertEqual(self.builds, [])
        self.assertTrue(self.saved("post_deploy_verified_at"))

    def test_a_deploy_by_mistake_stops_the_very_next_step(self):
        self.deployed_by_mistake = True
        _, build = self.early()
        with self.assertRaises(rehearsal.RehearsalError) as stop:
            build.check()
        self.assertIn("A DEPLOY MAY HAVE HAPPENED", str(stop.exception))
        self.assertTrue(self.saved("build_changed_production"))

    def test_a_listing_that_fails_once_is_read_again(self):
        # It used to count as a deploy, which no rehearsal under that label got past.
        self.unread_after_build = 2
        _, build = self.early()
        build.check()
        self.assertFalse(self.saved("build_changed_production"))
        self.assertTrue(self.saved("release_image_pushed_at"))

    def test_a_listing_that_keeps_failing_stops_the_release_until_there_is_one(self):
        self.unread_after_build = 99
        _, build = self.early()
        with self.assertRaises(rehearsal.RehearsalError) as stop:
            build.check()
        self.assertIn("A DEPLOY MAY HAVE HAPPENED", str(stop.exception))
        self.assertFalse(self.saved("build_changed_production"))
        self.unread = self.unread_after_build = 0
        _, build = self.early()
        build.check()
        self.assertTrue(self.saved("release_image_pushed_at"))

    def test_a_deploy_found_once_there_is_one_stops_it_for_good(self):
        self.unread_after_build, self.deployed_by_mistake = 99, True
        _, build = self.early()
        self.unread = 0
        _, build = self.early()
        with self.assertRaises(rehearsal.RehearsalError) as stop:
            build.check()
        self.assertIn("release v37 then, v38 now", str(stop.exception))
        self.assertEqual(len(self.builds), 1)

    def test_a_build_that_fails_stops_the_very_next_step(self):
        self.fails = True
        _, build = self.early()
        with self.assertRaises(rehearsal.RehearsalError):
            build.check()
        self.assertIsNone(self.saved("release_image_pushed_at"))

    def everything(self, *arguments, label=("--label", "test")):
        """`all`, with every step but the image build standing in."""
        order, release = [], threading.Event()
        seen = {name: self.saved(name) for name in ("release_version", "image_digest_ref")}
        original = self.host.fly

        def fly(arguments):
            if arguments[:2] == ["deploy", "--build-only"]:
                release.wait(10)
                order.append("image built")
            return original(arguments)

        def step(name):
            def stand_in(state, options):
                order.append(name)
                if name == "inventory":
                    state.update(**seen)
                if name == "stop":
                    release.set()

            return stand_in

        self.host.fly = fly
        with contextlib.ExitStack() as stack:
            for name in ("preflight", *rehearsal.STEPS):
                stand_in = (lambda *_, **__: None) if name == "preflight" else step(name)
                stack.enter_context(patch.object(rehearsal, name, stand_in))
            self.errors = stack.enter_context(redirect_stderr(io.StringIO()))
            self.said = stack.enter_context(redirect_stdout(io.StringIO()))
            code = rehearsal.main(["all", *label, *arguments])
        return code, order

    def test_the_other_steps_run_while_it_builds_and_the_boot_check_waits(self):
        code, order = self.everything("--preapprove-rehearsal")
        self.assertEqual(code, 0)
        self.assertLess(order.index("inventory"), order.index("snapshot"))
        self.assertLess(order.index("stop"), order.index("image built"))
        self.assertLess(order.index("image built"), order.index("bootcheck"))

    def test_a_failed_build_stops_the_release_before_the_boot_check(self):
        self.fails = True
        code, order = self.everything("--preapprove-rehearsal")
        self.assertEqual(code, 1)
        self.assertNotIn("bootcheck", order)
        self.assertIn("The release image", self.errors.getvalue())

    def test_a_second_release_on_one_day_rehearses_under_a_name_of_its_own(self):
        # 23 December 2026 had two. The first one's rehearsal has its snapshot,
        # copy and answers already, and none of them say anything about the second.
        today = datetime.date.today()
        for label in ("test", today.isoformat()):
            rehearsal.State(label).update(post_deploy_verified_at="2026-12-23T07:54:02+00:00")
        code, order = self.everything("--preapprove-rehearsal", label=())
        self.assertEqual((code, order[0]), (0, "inventory"))
        self.assertIn(f"--label {today:%m-%d}-2", self.said.getvalue())
        self.assertTrue((rehearsal.rehearsal_base() / f"{today:%m-%d}-2" / "state.json").exists())

    def test_two_writers_never_lose_each_others_notes(self):
        state = rehearsal.State("test")

        def write(name):
            for number in range(60):
                state.update(**{f"{name}{number}": number})

        threads = [threading.Thread(target=write, args=(name,)) for name in ("a", "b", "c")]
        for thread in threads:
            thread.start()
        for thread in threads:
            thread.join()
        saved = rehearsal.State("test")
        for name in ("a", "b", "c"):
            self.assertEqual([saved[f"{name}{n}"] for n in range(60)], list(range(60)))


class TimeTakenTests(SpeedCase):
    def test_the_receipt_says_how_long_each_part_took_against_the_limit(self):
        state = rehearsal.State("test")
        state.update(
            inventory_at="2026-12-23T10:00:00+00:00",
            snapshot_at="2026-12-23T10:01:00+00:00",
            fetched_at="2026-12-23T10:04:30+00:00",
            bootcheck={"finished_at": "2026-12-23T10:12:00+00:00"},
            post_deploy_verified_at="2026-12-23T10:16:00+00:00",
        )
        self.assertEqual(
            rehearsal.time_taken(state),
            "Time since the inventory: 16 minutes of the 20 allowed (snapshot 1.0, fetch 4.5, "
            "bootcheck 12.0, live 16.0).",
        )

    def test_over_the_limit_is_said_plainly(self):
        state = rehearsal.State("test")
        state.update(
            inventory_at="2026-12-23T10:00:00+00:00",
            post_deploy_verified_at="2026-12-23T10:31:00+00:00",
        )
        self.assertIn("31 minutes, OVER the 20 allowed", rehearsal.time_taken(state))

    def test_nothing_is_said_before_there_is_an_inventory(self):
        self.assertEqual(rehearsal.time_taken(rehearsal.State("test")), "")


if __name__ == "__main__":
    unittest.main()
