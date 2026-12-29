"""Caller contracts and synthetic SQLite reads; no network, Swift, or live copies."""

from contextlib import closing, redirect_stderr, redirect_stdout
import io
from pathlib import Path
import plistlib
import subprocess
import shutil
import sqlite3
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).parents[1]))
import approved_ssd
import snapshot_rehearsal as rehearsal


class FakeState:
    def __init__(self, directory):
        self.directory = directory
        self.values = {
            "label": "test",
            "downloaded": True,
            "download_dir": str(directory),
        }

    def __getitem__(self, key):
        return self.values.get(key)

    def require(self, *keys):
        assert all(self[key] for key in keys)

    def update(self, **values):
        self.values.update(values)


SERVING_DIGEST = "sha256:" + "5" * 64


class RehearsalMachineImageTests(unittest.TestCase):
    def setUp(self):
        self.state = FakeState(Path("/unused"))
        self.state.update(
            image_digest_ref=f"registry.fly.io/ironroad@{SERVING_DIGEST}",
            image_ref={
                "registry": "registry.fly.io",
                "repository": "ironroad",
                "tag": "power-forge-553cb806",
                "digest": SERVING_DIGEST,
            },
            rehearsal_machine="rehearsal01",
            rehearsal_volume="vol_rehearsal",
            canonical_volume="vol_canonical",
        )

    def machine(self, digest):
        return {
            "id": "rehearsal01",
            "state": "started",
            "image_ref": {"digest": digest},
            "config": {
                "mounts": [{"volume": "vol_rehearsal"}],
                "init": {"cmd": ["sleep", "infinity"]},
            },
        }

    def test_machine_run_names_the_tag_so_flyctl_can_append_the_digest(self):
        # A digest reference came back from flyctl v0.4.107 as
        # `ironroad@sha256:X@sha256:X` and Fly refused to launch it.
        self.assertEqual(
            rehearsal.rehearsal_run_image(self.state),
            "registry.fly.io/ironroad:power-forge-553cb806",
        )

    def test_without_a_tag_the_digest_reference_is_used(self):
        self.state.update(image_ref={"digest": SERVING_DIGEST})
        self.assertEqual(
            rehearsal.rehearsal_run_image(self.state),
            f"registry.fly.io/ironroad@{SERVING_DIGEST}",
        )

    def test_a_machine_on_the_serving_digest_is_accepted(self):
        machine = self.machine(SERVING_DIGEST)
        with redirect_stderr(io.StringIO()), patch("builtins.print"):
            accepted = rehearsal.verify_rehearsal_machine(
                self.state, [machine], {"id": "serving01"}
            )
        self.assertIs(accepted, machine)

    def test_deploy_names_the_boot_check_tag(self):
        self.state.update(
            release_image_tag_ref="registry.fly.io/ironroad:rehearsal-0407b61b",
            release_image_digest_ref=f"registry.fly.io/ironroad@{SERVING_DIGEST}",
            serving_machine="serving01",
        )
        command = rehearsal.deploy_command(self.state)
        self.assertIn("--image registry.fly.io/ironroad:rehearsal-0407b61b ", command)
        self.assertNotIn("@sha256", command)

    def test_a_tag_that_moved_to_another_image_is_refused(self):
        machine = self.machine("sha256:" + "6" * 64)
        with (
            patch("builtins.print"),
            self.assertRaises(rehearsal.RehearsalError) as refused,
        ):
            rehearsal.verify_rehearsal_machine(
                self.state, [machine], {"id": "serving01"}
            )
        self.assertIn("not the serving image", str(refused.exception))


class RegisteredMigrationTests(unittest.TestCase):
    def test_a_name_on_the_line_after_register_migration_is_counted(self):
        text = (
            'migrator.registerMigration("v8-equipment-drops") { db in }\n'
            "migrator.registerMigration(\n"
            '    "v9-user-scoping",\n'
            "    foreignKeyChecks: .deferred\n"
            ") { db in }\n"
            'migrator.registerMigration("v10-workout-outcomes-and-push") { db in }\n'
        )
        self.assertEqual(
            rehearsal.registered_migrations(text),
            ["v8-equipment-drops", "v9-user-scoping", "v10-workout-outcomes-and-push"],
        )

    def test_the_real_database_file_matches_the_servers_own_list_length(self):
        source = (
            Path(__file__).parents[3] / "game/sources/IronroadPersistence/Database.swift"
        ).read_text()
        self.assertIn("v9-user-scoping", rehearsal.registered_migrations(source))


class SnapshotRehearsalWorkdirTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="caller contract ")
        self.addCleanup(self.temporary.cleanup)
        # The selected root is resolved, and macOS's default TMPDIR is under
        # the /var -> /private/var symlink, so compare against the real path.
        self.root = Path(self.temporary.name).resolve()
        self.state = FakeState(self.root)
        # These are the --local-build rehearsal; the default builds nothing here.
        self.options = SimpleNamespace(build_work_root=False, local_build=True)

    def test_rehearse_passes_per_attempt_workdir_and_records_it(self):
        build_root = self.root / "build root with spaces"
        with (
            patch.object(rehearsal, "select_build_work_root", return_value=build_root),
            patch.object(
                rehearsal, "check_git_tree", return_value=("head", "head", ["v1"])
            ),
            patch.object(rehearsal, "ledger", return_value=["v1"]),
            patch.object(
                rehearsal, "run", return_value=subprocess.CompletedProcess([], 0)
            ) as run,
        ):
            rehearsal.rehearse(self.state, self.options)
        command = run.call_args_list[-1].args[0]
        work = build_root / "test" / "attempt-1"
        cache = build_root / "package-cache"
        self.assertEqual(
            command[-4:], ["--work-dir", work, "--package-cache", cache]
        )
        self.assertEqual(self.state["rehearsal_attempts"][0]["work_dir"], str(work))

    def test_rehearse_shares_one_package_cache_across_attempts(self):
        build_root = self.root / "build root"
        commands = []
        for _ in range(2):
            with (
                patch.object(
                    rehearsal, "select_build_work_root", return_value=build_root
                ),
                patch.object(
                    rehearsal, "check_git_tree", return_value=("head", "head", ["v1"])
                ),
                patch.object(rehearsal, "ledger", return_value=["v1"]),
                patch.object(
                    rehearsal, "run", return_value=subprocess.CompletedProcess([], 1)
                ) as run,
            ):
                with self.assertRaises(rehearsal.RehearsalError):
                    rehearsal.rehearse(self.state, self.options)
            commands.append(run.call_args_list[-1].args[0])
        first, second = commands
        self.assertNotEqual(first[first.index("--work-dir") + 1],
                            second[second.index("--work-dir") + 1])
        self.assertEqual(first[-2:], ["--package-cache", build_root / "package-cache"])
        self.assertEqual(second[-2:], first[-2:])

    def test_explicit_prompted_local_root_is_persisted_and_reused(self):
        local = self.root / "laptop build root"
        with (
            patch.object(rehearsal, "answer", return_value=str(local)),
            patch.object(
                rehearsal, "BUILD_SSD", Path("/Volumes/test-only-other-volume")
            ),
            patch.object(rehearsal, "run") as run,
        ):
            selected = rehearsal.select_build_work_root(
                self.state, SimpleNamespace(build_work_root=True)
            )
            reused = rehearsal.select_build_work_root(self.state, self.options)
        self.assertEqual(selected, local)
        self.assertEqual(reused, local)
        self.assertEqual(self.state["build_work_root"], str(local))
        run.assert_not_called()

    def test_path_value_is_used_without_prompt_then_persisted_and_reused(self):
        local = self.root / "laptop build root"
        with (
            patch.object(rehearsal, "answer") as answer,
            patch.object(
                rehearsal, "BUILD_SSD", Path("/Volumes/test-only-other-volume")
            ),
            patch.object(rehearsal, "run") as run,
        ):
            selected = rehearsal.select_build_work_root(
                self.state, SimpleNamespace(build_work_root=str(local))
            )
            reused = rehearsal.select_build_work_root(self.state, self.options)
        self.assertEqual(selected, local)
        self.assertEqual(reused, local)
        self.assertEqual(self.state["build_work_root"], str(local))
        answer.assert_not_called()
        run.assert_not_called()

    def test_the_builds_go_to_the_drive_this_mac_has(self):
        self.assertEqual((rehearsal.BUILD_SSD, rehearsal.BUILD_SSD_UUID), approved_ssd.approved_volume())
        self.assertTrue(rehearsal.DEFAULT_BUILD_ROOT.is_relative_to(rehearsal.BUILD_SSD))

    def test_path_value_gets_the_same_ssd_and_space_checks(self):
        on_ssd = SimpleNamespace(
            build_work_root=str(rehearsal.BUILD_SSD / "Scratch/rehearsal")
        )
        with patch.object(
            rehearsal, "run", side_effect=rehearsal.RehearsalError("missing disk")
        ):
            with self.assertRaises(rehearsal.RehearsalError):
                rehearsal.select_build_work_root(self.state, on_ssd)
        local = SimpleNamespace(build_work_root=str(self.root / "laptop"))
        with (
            patch.object(
                rehearsal, "BUILD_SSD", Path("/Volumes/test-only-other-volume")
            ),
            patch.object(
                rehearsal.shutil, "disk_usage", return_value=SimpleNamespace(free=1024)
            ),
        ):
            with self.assertRaises(rehearsal.RehearsalError):
                rehearsal.select_build_work_root(self.state, local)
        self.assertIsNone(self.state["build_work_root"])

    def test_build_work_root_takes_a_path_a_bare_prompt_or_nothing(self):
        _, given = rehearsal.parse_arguments(
            ["all", "--build-work-root", "/abs/path with space"]
        )
        _, bare = rehearsal.parse_arguments(["all", "--build-work-root"])
        _, absent = rehearsal.parse_arguments(["all"])
        self.assertEqual(
            (given.step, given.build_work_root), ("all", "/abs/path with space")
        )
        self.assertEqual(bare.step, "all")
        self.assertIs(bare.build_work_root, True)
        self.assertIs(absent.build_work_root, False)
        # A relative path, or a step name swallowed as the path, stops at parsing.
        for argv in (
            ["all", "--build-work-root", "relative"],
            ["--build-work-root", "all"],
            ["all", "--build-work-root", ""],
        ):
            with (
                self.subTest(argv=argv),
                redirect_stderr(io.StringIO()),
                self.assertRaises(SystemExit) as stop,
            ):
                rehearsal.parse_arguments(argv)
            self.assertEqual(stop.exception.code, 2)

    @unittest.skipUnless(shutil.which("sqlite3"), "SQLite CLI is required")
    def test_ledger_reads_closed_wal_without_sidecars_and_refuses_sql_writes(self):
        database = self.root / "copy ?# with spaces.rehearsal.sqlite"
        db = sqlite3.connect(database)
        try:
            db.execute("PRAGMA journal_mode=WAL")
            db.execute("CREATE TABLE grdb_migrations (identifier TEXT PRIMARY KEY)")
            db.execute("INSERT INTO grdb_migrations VALUES ('v40-decay-pause')")
            db.commit()
        finally:
            db.close()
        self.assertFalse(Path(str(database) + "-wal").exists())
        self.assertFalse(Path(str(database) + "-shm").exists())
        self.assertEqual(rehearsal.ledger(database), ["v40-decay-pause"])
        with self.assertRaises(rehearsal.CommandFailed):
            rehearsal.sqlite(database, "DELETE FROM grdb_migrations;")
        self.assertEqual(rehearsal.ledger(database), ["v40-decay-pause"])

    @unittest.skipUnless(shutil.which("sqlite3"), "SQLite CLI is required")
    def test_sqlite_inspection_never_creates_a_missing_database(self):
        database = self.root / "missing.sqlite"
        with self.assertRaises(rehearsal.CommandFailed):
            rehearsal.sqlite(database, "PRAGMA integrity_check;")
        self.assertFalse(database.exists())

    def test_preflight_accepts_an_ssd_checkout_path_with_spaces(self):
        checkout = self.root / "repository with spaces"
        build_root = self.root / "build root with spaces"
        with (
            patch.object(rehearsal, "ROOT", checkout),
            patch.object(
                rehearsal, "check_git_tree", return_value=("head", "head", ["v1"])
            ),
            patch.object(
                rehearsal, "select_build_work_root", return_value=build_root
            ) as select,
            patch.object(
                rehearsal, "run", return_value=subprocess.CompletedProcess([], 0)
            ) as run,
        ):
            rehearsal.preflight(self.state, self.options, docker=False)
        select.assert_called_once_with(self.state, self.options)
        self.assertEqual(
            [call.args[0] for call in run.call_args_list],
            [["swift", "--version"], ["sqlite3", "--version"]],
        )

    def test_preflight_stops_on_a_missing_ssd_before_anything_reaches_fly(self):
        ok = subprocess.CompletedProcess([], 0, "")
        with (
            patch.object(
                rehearsal, "check_git_tree", return_value=("head", "head", ["v1"])
            ),
            patch.object(rehearsal, "check_docker") as docker,
            patch.object(
                rehearsal,
                "run",
                side_effect=[ok, ok, rehearsal.RehearsalError("missing disk")],
            ),
        ):
            with self.assertRaises(rehearsal.RehearsalError) as stop:
                rehearsal.preflight(self.state, self.options)
        self.assertIn("--build-work-root /absolute/local/path", str(stop.exception))
        self.assertIsNone(self.state["build_work_root"])
        docker.assert_not_called()

    def test_prompt_is_answered_once_in_preflight_and_reused_by_rehearse(self):
        local = self.root / "laptop build root"
        options = SimpleNamespace(build_work_root=True, local_build=True)
        with (
            patch.object(rehearsal, "answer", return_value=str(local)) as answer,
            patch.object(
                rehearsal, "BUILD_SSD", Path("/Volumes/test-only-other-volume")
            ),
            patch.object(rehearsal, "check_docker"),
            patch.object(
                rehearsal, "check_git_tree", return_value=("head", "head", ["v1"])
            ),
            patch.object(rehearsal, "ledger", return_value=["v1"]),
            patch.object(
                rehearsal, "run", return_value=subprocess.CompletedProcess([], 0, "")
            ) as run,
        ):
            rehearsal.preflight(self.state, options)
            rehearsal.rehearse(self.state, options)
        answer.assert_called_once()
        self.assertEqual(
            run.call_args_list[-1].args[0][-4:-2],
            ["--work-dir", local / "test" / "attempt-1"],
        )

    def test_preflight_leaves_storage_alone_once_this_commit_has_passed(self):
        self.state.update(rehearsal_passed_attempt=1, rehearsal_source="head")
        with (
            patch.object(
                rehearsal, "check_git_tree", return_value=("head", "head", ["v1"])
            ),
            patch.object(
                rehearsal, "run", return_value=subprocess.CompletedProcess([], 0, "")
            ),
            patch.object(rehearsal, "select_build_work_root") as select,
        ):
            rehearsal.preflight(self.state, self.options, docker=False)
        select.assert_not_called()

    def test_missing_ssd_does_not_fall_back_or_create_attempt(self):
        with (
            patch.object(
                rehearsal, "run", side_effect=rehearsal.RehearsalError("missing disk")
            ),
            patch.object(
                rehearsal, "check_git_tree", return_value=("head", "head", ["v1"])
            ),
        ):
            with self.assertRaises(rehearsal.RehearsalError):
                rehearsal.rehearse(self.state, self.options)
        self.assertFalse((self.root / "attempts").exists())
        self.assertIsNone(self.state["build_work_root"])

    def test_relative_or_empty_prompt_is_rejected(self):
        for value in ["relative", "", "/"]:
            with (
                self.subTest(value=value),
                patch.object(rehearsal, "answer", return_value=value),
            ):
                with self.assertRaises(rehearsal.RehearsalError):
                    rehearsal.select_build_work_root(
                        self.state, SimpleNamespace(build_work_root=True)
                    )

    def test_ssd_identity_capacity_and_writability_fail_before_saving(self):
        valid = dict(
            MountPoint=str(rehearsal.BUILD_SSD),
            VolumeUUID=rehearsal.BUILD_SSD_UUID,
            Writable=True,
            WritableMedia=True,
            WritableVolume=True,
            FreeSpace=7 * 1024**3,
        )
        for changed in [
            dict(VolumeUUID="wrong"),
            dict(MountPoint="/"),
            dict(WritableVolume=False),
            dict(FreeSpace=1024),
        ]:
            result = subprocess.CompletedProcess(
                [], 0, plistlib.dumps(dict(valid, **changed)).decode()
            )
            with (
                self.subTest(changed=changed),
                patch.object(rehearsal, "run", return_value=result),
                patch.object(rehearsal.os.path, "ismount", return_value=True),
                patch.object(rehearsal.os, "access", return_value=True),
            ):
                with self.assertRaises(rehearsal.RehearsalError):
                    rehearsal.select_build_work_root(self.state, self.options)
                self.assertIsNone(self.state["build_work_root"])

    def test_insufficient_local_space_does_not_save_choice(self):
        with (
            patch.object(rehearsal, "answer", return_value=str(self.root / "laptop")),
            patch.object(
                rehearsal, "BUILD_SSD", Path("/Volumes/test-only-other-volume")
            ),
            patch.object(
                rehearsal.shutil, "disk_usage", return_value=SimpleNamespace(free=1024)
            ),
        ):
            with self.assertRaises(rehearsal.RehearsalError):
                rehearsal.select_build_work_root(
                    self.state, SimpleNamespace(build_work_root=True)
                )
        self.assertIsNone(self.state["build_work_root"])

    def test_malformed_volume_record_fails_closed(self):
        for value in [[], {"FreeSpace": "many"}]:
            result = subprocess.CompletedProcess([], 0, plistlib.dumps(value).decode())
            with (
                self.subTest(value=value),
                patch.object(rehearsal, "run", return_value=result),
            ):
                with self.assertRaises(rehearsal.RehearsalError):
                    rehearsal.select_build_work_root(self.state, self.options)
            self.assertIsNone(self.state["build_work_root"])


class ConfirmPreapproveTests(unittest.TestCase):
    """--preapprove-rehearsal replaces the typed answer, but only on a call site marked
    preapprovable=True (the isolated rehearsal steps); anything not so marked — which
    covers any future confirm() that could touch the serving Machine — still asks."""

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.state = FakeState(Path(self.temporary.name))

    def test_without_the_flag_a_preapprovable_confirm_still_reads_input(self):
        with patch.object(rehearsal, "answer", return_value="yes") as answer:
            rehearsal.confirm(
                "do the thing", state=self.state, preapprove=False, preapprovable=True
            )
        answer.assert_called_once()
        self.assertIsNone(self.state["preapproved"])

    def test_with_the_flag_a_preapprovable_confirm_does_not_call_input_and_prints_the_preapproved_line(
        self,
    ):
        out = io.StringIO()
        with patch.object(rehearsal, "answer") as answer, redirect_stdout(out):
            rehearsal.confirm(
                "stop the isolated Machine",
                kind="PRODUCTION MUTATION",
                state=self.state,
                preapprove=True,
                preapprovable=True,
            )
        answer.assert_not_called()
        printed = out.getvalue()
        self.assertIn("PRODUCTION MUTATION: stop the isolated Machine", printed)
        self.assertIn("Pre-approved at start (--preapprove-rehearsal): yes", printed)

    def test_with_the_flag_a_non_preapprovable_confirm_still_reads_input_and_a_non_yes_answer_stops(
        self,
    ):
        with patch.object(rehearsal, "answer", return_value="no") as answer:
            with self.assertRaises(rehearsal.RehearsalError):
                rehearsal.confirm(
                    "deploy to the serving Machine",
                    state=self.state,
                    preapprove=True,
                    preapprovable=False,
                )
        answer.assert_called_once()
        self.assertIsNone(self.state["preapproved"])

    def test_with_the_flag_every_preapproved_kind_is_recorded_in_state_with_a_timestamp(
        self,
    ):
        with (
            patch.object(rehearsal, "answer") as answer,
            redirect_stdout(io.StringIO()),
        ):
            rehearsal.confirm(
                "push the boot-check image",
                kind="REGISTRY PUSH",
                state=self.state,
                preapprove=True,
                preapprovable=True,
            )
            rehearsal.confirm(
                "pull the release image",
                kind="LOCAL CHANGE",
                state=self.state,
                preapprove=True,
                preapprovable=True,
            )
        answer.assert_not_called()
        recorded = self.state["preapproved"]
        self.assertEqual(len(recorded), 2)
        self.assertEqual(recorded[0]["action"], "push the boot-check image")
        self.assertEqual(recorded[0]["kind"], "REGISTRY PUSH")
        self.assertTrue(recorded[0]["at"])
        self.assertEqual(recorded[1]["kind"], "LOCAL CHANGE")

    def test_the_flag_is_not_a_saved_state_field(self):
        # Unlike --build-work-root, --preapprove-rehearsal must apply only to the
        # invocation it is given on; state.json never records the flag itself.
        with (
            patch.object(rehearsal, "answer") as answer,
            redirect_stdout(io.StringIO()),
        ):
            rehearsal.confirm(
                "do the thing", state=self.state, preapprove=True, preapprovable=True
            )
        answer.assert_not_called()
        self.assertNotIn("preapprove", self.state.values)
        self.assertNotIn("preapprove_rehearsal", self.state.values)


class BootEnvironmentTests(unittest.TestCase):
    def read(self, toml):
        with tempfile.TemporaryDirectory() as root:
            Path(root, rehearsal.FLY_TOML).parent.mkdir(parents=True)
            Path(root, rehearsal.FLY_TOML).write_text(toml)
            path = Path(root, "boot.env")
            with patch.object(rehearsal, "ROOT", Path(root)):
                rehearsal.boot_environment(path)
            lines = path.read_text().splitlines()
        return dict(line.split("=", 1) for line in lines)

    def test_deployed_feature_switches_reach_the_boot_check(self):
        # A v6 scoring image refuses to boot without the switch it ships with.
        env = self.read(
            '[env]\n  ACTIVITY_SCORING_ENABLED = "true"\n  DIARIES_ENABLED = "true"\n'
        )
        self.assertEqual(env["ACTIVITY_SCORING_ENABLED"], "true")
        self.assertEqual(env["DIARIES_ENABLED"], "true")

    def test_decay_warnings_are_rehearsed_as_deployed_with_no_way_to_send_one(self):
        env = self.read('[env]\n  DECAY_DIGEST_ENABLED = "true"\n  PUSH_ENABLED = "true"\n')
        self.assertEqual(env["DECAY_DIGEST_ENABLED"], "true")
        self.assertEqual(env["PUSH_ENABLED"], "false")

    def test_the_copy_takes_its_own_keys_once_the_live_server_takes_none(self):
        for live, rehearsed in [("friends", "owner"), ("open", "owner"), ("owner", "owner")]:
            with self.subTest(live=live):
                env = self.read(
                    '[env]\n  IRONROAD_SHARED_KEYS = "false"\n  IRONROAD_SIGN_IN = "' + live + '"\n'
                )
                self.assertEqual(env["IRONROAD_SHARED_KEYS"], "true")
                self.assertEqual(env["IRONROAD_SIGN_IN"], rehearsed)

    def test_rehearsal_policy_comes_from_fly_toml(self):
        for policy in ["energyEvidence", "immediateNeutral"]:
            with self.subTest(policy=policy):
                env = self.read('[env]\n  WORKOUT_XP_FINALIZATION_POLICY = "' + policy + '"\n')
                self.assertEqual(env["WORKOUT_XP_FINALIZATION_POLICY"], policy)

    def test_rehearsal_disables_energy_check_sweep(self):
        env = self.read('[env]\n  ENERGY_CHECK_INTERVAL_SECONDS = "300"\n')
        self.assertEqual(env["ENERGY_CHECK_INTERVAL_SECONDS"], "0")

    def test_the_copy_is_scored_with_the_body_mass_it_was_scored_with_live(self):
        # Before the first weigh-in the setting counts, afterwards the weigh-ins do.
        with tempfile.TemporaryDirectory() as root:
            Path(root, rehearsal.FLY_TOML).parent.mkdir(parents=True)
            Path(root, rehearsal.FLY_TOML).write_text("[env]\n")
            database, first, second = (Path(root, name) for name in ("copy.sqlite", "boot.env", "v1.env"))
            with closing(sqlite3.connect(database)) as connection:
                connection.executescript("""
                    CREATE TABLE workout_log (user_id TEXT, workout_id TEXT, ended_at DOUBLE);
                    CREATE TABLE workout_scoring_input (user_id TEXT, workout_id TEXT, input_json TEXT);
                    CREATE TABLE body_mass_reading (user_id TEXT, measured_at DOUBLE);
                    INSERT INTO workout_log VALUES ('owner', 'a', 10), ('owner', 'b', 30), ('friend', 'c', 15);
                    INSERT INTO workout_scoring_input VALUES
                        ('owner', 'a', '{"bodyMassAtIngestKilograms": 91.5}'),
                        ('owner', 'b', '{"bodyMassAtIngestKilograms": 90}'),
                        ('friend', 'c', '{"bodyMassAtIngestKilograms": 60}');
                    INSERT INTO body_mass_reading VALUES ('owner', 20), ('friend', 5);
                """)
            with patch.object(rehearsal, "ROOT", Path(root)):
                rehearsal.boot_environment(first, database=database)
                rehearsal.boot_environment(second, keys_from=first)
            for path in (first, second):
                self.assertIn("BODY_MASS_KG=91.5", path.read_text().splitlines())

    def test_pending_count_reads_only_pending_rows_in_the_copy(self):
        with tempfile.TemporaryDirectory() as root:
            database = Path(root, "copy.sqlite")
            with closing(sqlite3.connect(database)) as connection:
                with connection:
                    connection.execute("CREATE TABLE recovery_energy_xp_outcome(status TEXT)")
                    connection.executemany("INSERT INTO recovery_energy_xp_outcome VALUES (?)",
                                           [("pending",), ("applied",), ("pending",), ("neutralUnavailable",)])
            self.assertEqual(rehearsal.pending_outcome_count(database), 2)

    def test_report_names_actual_boot_policy_and_pending_count(self):
        state = FakeState(Path("/unused"))
        state.path = Path("/unused/state.json")
        state.update(bootcheck={"status": "passed", "attempt": 1, "image": "test",
                               "workout_xp_finalization_policy": "energyEvidence", "pending_outcome_count": 3},
                     rehearsal_passed_attempt=1, rehearsal_exit=0)
        output = io.StringIO()
        with redirect_stdout(output):
            rehearsal.report(state, SimpleNamespace())
        self.assertIn("Workout XP policy: energyEvidence", output.getvalue())
        self.assertIn("Pending workout outcomes: 3", output.getvalue())

    def test_safety_overrides_win_over_fly_toml(self):
        env = self.read(
            '[env]\n  PUSH_ENABLED = "true"\n  IRONROAD_IMPORT_INTERVAL_SECONDS = "300"\n'
            '  FAILED_INGEST_RETRY_INTERVAL_SECONDS = "300"\n'
        )
        self.assertEqual(env["PUSH_ENABLED"], "false")
        self.assertEqual(env["IRONROAD_IMPORT_INTERVAL_SECONDS"], "0")
        self.assertEqual(env["FAILED_INGEST_RETRY_INTERVAL_SECONDS"], "86400")
        self.assertEqual(env["ACTIVITY_SETTLEMENT_INTERVAL_SECONDS"], "0")


if __name__ == "__main__":
    unittest.main()
