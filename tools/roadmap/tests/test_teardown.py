"""Build output and a claimed worktree must be gone before an item counts as merged/live."""

from datetime import datetime, timedelta
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import claim
import teardown


def make_dir_with_file(path: Path, size: int = 1024) -> Path:
    path.mkdir(parents=True, exist_ok=True)
    (path / "object.o").write_bytes(b"x" * size)
    return path


def age(path: Path, hours_ago: float) -> None:
    stamp = (datetime.now() - timedelta(hours=hours_ago)).timestamp()
    os.utime(path, (stamp, stamp))
    for child in path.rglob("*"):
        os.utime(child, (stamp, stamp))


class FindBuildOutputTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="teardown-find-test-")
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

    def test_finds_only_named_build_output_and_leaves_everything_else(self):
        scratch = self.root / "pl-x"
        make_dir_with_file(scratch / "sub" / ".build")
        make_dir_with_file(scratch / "DerivedData")
        make_dir_with_file(scratch / "spm-packages")
        (scratch / "receipt.log").write_text("keep me")
        (scratch / "reports").mkdir(parents=True)
        (scratch / "reports" / "QA-NOTES.md").write_text("keep me too")
        (scratch / "screenshots").mkdir()
        (scratch / "screenshots" / "shot.png").write_bytes(b"png")

        found = teardown.find_build_output(scratch, max_depth=3)
        names = sorted(p.relative_to(scratch).as_posix() for p in found)
        self.assertEqual(names, ["DerivedData", "spm-packages", "sub/.build"])
        self.assertTrue((scratch / "receipt.log").exists())
        self.assertTrue((scratch / "reports" / "QA-NOTES.md").exists())
        self.assertTrue((scratch / "screenshots" / "shot.png").exists())

    def test_respects_max_depth(self):
        scratch = self.root / "pl-depth"
        make_dir_with_file(scratch / "a" / "b" / "c" / "build")  # depth 4, beyond 3
        make_dir_with_file(scratch / "a" / "b" / "build")  # depth 3
        found = teardown.find_build_output(scratch, max_depth=3)
        names = sorted(p.relative_to(scratch).as_posix() for p in found)
        self.assertEqual(names, ["a/b/build"])

    def test_missing_root_returns_nothing(self):
        self.assertEqual(
            teardown.find_build_output(self.root / "does-not-exist", max_depth=3), []
        )


class DeleteBuildOutputTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="teardown-delete-test-")
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

    def test_deletes_and_reports_freed_size(self):
        scratch = self.root / "pl-y"
        make_dir_with_file(scratch / ".build", size=5000)
        found = teardown.find_build_output(scratch, max_depth=3)
        deleted, skipped = teardown.delete_build_output(found, lsof=lambda p: False)
        self.assertEqual(skipped, [])
        self.assertEqual(len(deleted), 1)
        self.assertFalse((scratch / ".build").exists())
        self.assertGreaterEqual(deleted[0][1], 5000)

    def test_open_directory_is_kept_and_reported_not_deleted(self):
        scratch = self.root / "pl-z"
        make_dir_with_file(scratch / "build")
        busy = {scratch / "build"}
        found = teardown.find_build_output(scratch, max_depth=3)
        deleted, skipped = teardown.delete_build_output(found, lsof=lambda p: p in busy)
        self.assertEqual(deleted, [])
        self.assertEqual(skipped, [scratch / "build"])
        self.assertTrue((scratch / "build").exists())


class EvidenceLineTests(unittest.TestCase):
    def test_freed_and_worktree_removed(self):
        line = teardown.evidence_line(
            {
                "freed_bytes": 2_500_000_000,
                "worktree_removed": True,
                "worktree_reason": "clean and merged into origin/master",
            },
            "2026-09-28",
        )
        self.assertEqual(line, "teardown 2026-09-28: freed 2.5 GB; worktree removed")

    def test_freed_zero_and_worktree_kept_with_reason(self):
        line = teardown.evidence_line(
            {
                "freed_bytes": 0,
                "worktree_removed": False,
                "worktree_reason": "worktree has uncommitted or untracked changes",
            },
            "2026-09-28",
        )
        self.assertEqual(
            line,
            "teardown 2026-09-28: freed 0.0 GB; worktree kept (worktree has uncommitted or untracked changes)",
        )


class GateStatusTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="teardown-gate-test-")
        self.addCleanup(self.tmp.cleanup)
        self.scratch_root = Path(self.tmp.name) / "Scratch"
        self.worktrees_root = Path(self.tmp.name) / "Worktrees"
        self.scratch_root.mkdir()
        self.worktrees_root.mkdir()

    def test_clear_when_nothing_remains(self):
        reasons = teardown.gate_status(
            "pl-clear",
            scratch_root=self.scratch_root,
            worktrees_root=self.worktrees_root,
        )
        self.assertEqual(reasons, [])

    def test_flags_remaining_scratch_build_output(self):
        make_dir_with_file(self.scratch_root / "ironroad" / "pl-x" / ".build")
        reasons = teardown.gate_status(
            "pl-x", scratch_root=self.scratch_root, worktrees_root=self.worktrees_root
        )
        self.assertTrue(any("build output" in r for r in reasons))

    def test_flags_remaining_worktree_top_level_build_output(self):
        make_dir_with_file(self.worktrees_root / "ironroad" / "pl-w" / "build")
        reasons = teardown.gate_status(
            "pl-w", scratch_root=self.scratch_root, worktrees_root=self.worktrees_root
        )
        self.assertTrue(any("build output" in r for r in reasons))

    def test_flags_remaining_worktree_when_not_current_checkout(self):
        wt = self.worktrees_root / "ironroad" / "pl-y"
        wt.mkdir(parents=True)
        reasons = teardown.gate_status(
            "pl-y",
            scratch_root=self.scratch_root,
            worktrees_root=self.worktrees_root,
            cwd=Path(self.tmp.name),
        )
        self.assertTrue(any("worktree still exists" in r for r in reasons))

    def test_worktree_not_gated_when_it_is_the_current_checkout(self):
        wt = self.worktrees_root / "ironroad" / "pl-z"
        wt.mkdir(parents=True)
        reasons = teardown.gate_status(
            "pl-z",
            scratch_root=self.scratch_root,
            worktrees_root=self.worktrees_root,
            cwd=wt,
        )
        self.assertEqual(reasons, [])


class GitWorktreeRemovalTests(unittest.TestCase):
    """Real disposable Git repositories with a fake origin; no GitHub, no credentials."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="teardown-git-test-")
        self.addCleanup(self.tmp.cleanup)
        self.folder = Path(self.tmp.name)
        self.origin = self.folder / "origin.git"
        self.main = self.folder / "main"
        self.env = dict(
            os.environ,
            GIT_CONFIG_GLOBAL=os.devnull,
            GIT_CONFIG_NOSYSTEM="1",
            GIT_AUTHOR_NAME="test",
            GIT_AUTHOR_EMAIL="test@example.invalid",
            GIT_COMMITTER_NAME="test",
            GIT_COMMITTER_EMAIL="test@example.invalid",
        )
        subprocess.run(
            ["git", "init", "-q", "--bare", str(self.origin)], check=True, env=self.env
        )
        subprocess.run(
            ["git", "clone", "-q", str(self.origin), str(self.main)],
            check=True,
            env=self.env,
        )
        (self.main / "README.md").write_text("root")
        self.git(self.main, "checkout", "-q", "-b", "master")
        self.git(self.main, "add", ".")
        self.git(self.main, "commit", "-q", "-m", "init")
        self.git(self.main, "push", "-q", "-u", "origin", "master")

    def git(self, cwd, *args):
        return subprocess.run(
            ["git", "-C", str(cwd), *args],
            env=self.env,
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()

    def add_worktree(self, name):
        path = self.folder / "Worktrees" / "ironroad" / name
        self.git(
            self.main, "worktree", "add", "-q", "-b", name, str(path), "origin/master"
        )
        return path

    def test_clean_merged_worktree_is_removed(self):
        path = self.add_worktree("pl-clean")
        removed, reason = teardown.remove_worktree(path, cwd=self.main)
        self.assertTrue(removed, reason)
        self.assertFalse(path.exists())

    def test_dirty_worktree_is_kept(self):
        path = self.add_worktree("pl-dirty")
        (path / "scratch.txt").write_text("uncommitted")
        removed, reason = teardown.remove_worktree(path, cwd=self.main)
        self.assertFalse(removed)
        self.assertIn("uncommitted", reason)
        self.assertTrue(path.exists())

    def test_worktree_ahead_of_origin_master_is_kept(self):
        path = self.add_worktree("pl-ahead")
        (path / "new.txt").write_text("work")
        self.git(path, "add", ".")
        self.git(path, "commit", "-q", "-m", "ahead of master")
        removed, reason = teardown.remove_worktree(path, cwd=self.main)
        self.assertFalse(removed)
        self.assertIn("not contained", reason)
        self.assertTrue(path.exists())

    def test_current_checkout_is_left_with_a_command_to_run_elsewhere(self):
        path = self.add_worktree("pl-current")
        removed, reason = teardown.remove_worktree(path, cwd=path)
        self.assertFalse(removed)
        self.assertIn(str(path), reason)
        self.assertTrue(path.exists())

    def test_missing_worktree_path_reports_none_to_remove(self):
        removed, reason = teardown.remove_worktree(
            self.folder / "no-such-worktree", cwd=self.main
        )
        self.assertFalse(removed)
        self.assertIn("no worktree", reason)


class RunTeardownTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="teardown-run-test-")
        self.addCleanup(self.tmp.cleanup)
        self.scratch_root = Path(self.tmp.name) / "Scratch"
        self.worktrees_root = Path(self.tmp.name) / "Worktrees"
        self.scratch_root.mkdir()
        self.worktrees_root.mkdir()

    def test_deletes_build_output_and_reports_missing_worktree(self):
        make_dir_with_file(
            self.scratch_root / "ironroad" / "pl-solo" / ".build", size=2048
        )
        result = teardown.run_teardown(
            "pl-solo",
            scratch_root=self.scratch_root,
            worktrees_root=self.worktrees_root,
            lsof=lambda p: False,
        )
        self.assertEqual(result["skipped"], [])
        self.assertGreaterEqual(result["freed_bytes"], 2048)
        self.assertFalse(result["worktree_removed"])
        self.assertIn("no worktree", result["worktree_reason"])
        self.assertFalse(
            (self.scratch_root / "ironroad" / "pl-solo" / ".build").exists()
        )


class ClaimTeardownWiringTests(unittest.TestCase):
    """claim.py --teardown and the merged/live gate, with teardown's own logic stubbed."""

    def make_tree(self, status="branch", evidence=None):
        return {
            "statuses": [
                {"id": s}
                for s in (
                    "active",
                    "branch",
                    "merged",
                    "live",
                    "paused",
                    "designed",
                    "open",
                    "blocked",
                    "out",
                )
            ],
            "nodes": [
                {
                    "id": "pl-demo",
                    "area": "platform",
                    "title": "demo",
                    "status": status,
                    "size": "M",
                    "summary": "demo",
                    "branch": "claude/pl-demo",
                    "evidence": evidence or [],
                    "updated": "2026-09-01",
                }
            ],
        }

    def test_teardown_flag_runs_and_records_evidence(self):
        tree = self.make_tree()
        fake_result = {
            "deleted": [Path("/scratch/.build")],
            "skipped": [],
            "freed_bytes": 5_000_000_000,
            "worktree_removed": True,
            "worktree_reason": "clean and merged into origin/master",
        }
        with (
            patch.object(claim, "load", return_value=tree),
            patch.object(claim, "save") as save,
            patch.object(claim, "rebuild", return_value=0),
            patch.object(teardown, "run_teardown", return_value=fake_result) as run,
        ):
            self.assertEqual(claim.main(["pl-demo", "--teardown"]), 0)
            run.assert_called_once_with("pl-demo")
        evidence = tree["nodes"][0]["evidence"]
        self.assertEqual(len(evidence), 1)
        self.assertIn("freed 5.0 GB", evidence[0])
        self.assertIn("worktree removed", evidence[0])
        save.assert_called_once()

    def test_merged_release_refused_while_gate_finds_remaining_resources(self):
        tree = self.make_tree()
        with (
            patch.object(claim, "load", return_value=tree),
            patch.object(claim, "branch", return_value="claude/pl-demo"),
            patch.object(claim, "save") as save,
            patch.object(claim, "rebuild", return_value=0),
            patch.object(
                teardown,
                "gate_status",
                return_value=["build output remains under Scratch/ironroad/pl-demo"],
            ),
        ):
            with self.assertRaises(SystemExit):
                claim.main(["pl-demo", "--release", "merged", "--evidence", "tests"])
            save.assert_not_called()

    def test_merged_release_allowed_once_gate_is_clear(self):
        tree = self.make_tree()
        with (
            patch.object(claim, "load", return_value=tree),
            patch.object(claim, "branch", return_value="claude/pl-demo"),
            patch.object(claim, "save") as save,
            patch.object(claim, "rebuild", return_value=0),
            patch.object(teardown, "gate_status", return_value=[]) as gate,
        ):
            self.assertEqual(
                claim.main(["pl-demo", "--release", "merged", "--evidence", "tests"]), 0
            )
            gate.assert_called_once_with("pl-demo")
            save.assert_called_once()
        self.assertEqual(tree["nodes"][0]["status"], "merged")

    def test_live_release_is_gated_too(self):
        tree = self.make_tree()
        with (
            patch.object(claim, "load", return_value=tree),
            patch.object(claim, "branch", return_value="claude/pl-demo"),
            patch.object(claim, "save") as save,
            patch.object(claim, "rebuild", return_value=0),
            patch.object(
                teardown, "gate_status", return_value=["worktree still exists"]
            ),
        ):
            with self.assertRaises(SystemExit):
                claim.main(["pl-demo", "--release", "live", "--evidence", "tests"])
            save.assert_not_called()

    def test_keep_resources_bypasses_gate_and_records_reason(self):
        tree = self.make_tree()
        with (
            patch.object(claim, "load", return_value=tree),
            patch.object(claim, "branch", return_value="claude/pl-demo"),
            patch.object(claim, "save") as save,
            patch.object(claim, "rebuild", return_value=0),
            patch.object(teardown, "gate_status") as gate,
        ):
            self.assertEqual(
                claim.main(
                    [
                        "pl-demo",
                        "--release",
                        "merged",
                        "--evidence",
                        "tests",
                        "--keep-resources",
                        "rehearsal",
                        "machine",
                        "kept",
                        "for",
                        "sign-off",
                    ]
                ),
                0,
            )
            gate.assert_not_called()
            save.assert_called_once()
        self.assertTrue(
            any(
                "kept resources" in e and "rehearsal machine kept for sign-off" in e
                for e in tree["nodes"][0]["evidence"]
            )
        )

    def test_empty_keep_resources_reason_is_refused(self):
        tree = self.make_tree()
        with (
            patch.object(claim, "load", return_value=tree),
            patch.object(claim, "branch", return_value="claude/pl-demo"),
            patch.object(claim, "save") as save,
        ):
            with self.assertRaises(SystemExit):
                claim.main(
                    [
                        "pl-demo",
                        "--release",
                        "merged",
                        "--evidence",
                        "tests",
                        "--keep-resources",
                    ]
                )
            save.assert_not_called()

    def test_branch_release_is_never_gated(self):
        tree = self.make_tree()
        with (
            patch.object(claim, "load", return_value=tree),
            patch.object(claim, "branch", return_value="claude/pl-demo"),
            patch.object(claim, "save") as save,
            patch.object(claim, "rebuild", return_value=0),
            patch.object(teardown, "gate_status") as gate,
        ):
            self.assertEqual(
                claim.main(["pl-demo", "--release", "branch", "--evidence", "tests"]), 0
            )
            gate.assert_not_called()
            save.assert_called_once()

    def test_paused_and_designed_and_open_and_blocked_and_out_are_never_gated(self):
        for status, extra in (
            ("paused", ["--reason", "checkpoint"]),
            ("designed", []),
            ("open", []),
            ("blocked", ["--blocker", "ollie: pick a design"]),
            ("out", []),
        ):
            tree = self.make_tree()
            with (
                patch.object(claim, "load", return_value=tree),
                patch.object(claim, "branch", return_value="claude/pl-demo"),
                patch.object(claim, "save") as save,
                patch.object(claim, "rebuild", return_value=0),
                patch.object(teardown, "gate_status") as gate,
            ):
                self.assertEqual(
                    claim.main(["pl-demo", "--release", status, *extra]), 0
                )
                gate.assert_not_called()
                save.assert_called_once()


class SweepTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="teardown-sweep-test-")
        self.addCleanup(self.tmp.cleanup)
        self.volume = Path(self.tmp.name) / "FakeSSD"
        self.volume.mkdir()
        self.scratch = self.volume / "MacOffload" / "Development" / "Scratch"
        self.worktrees = self.volume / "MacOffload" / "Development" / "Worktrees"
        self.scratch.mkdir(parents=True)
        self.worktrees.mkdir(parents=True)
        self.fake_info = {
            "VolumeUUID": "FAKE-UUID",
            "MountPoint": str(self.volume),
            "Writable": True,
        }

    def sweep(self, **kwargs):
        defaults = dict(
            root=self.scratch,
            worktrees_root=self.worktrees,
            lsof=lambda p: False,
            volume=self.volume,
            uuid="FAKE-UUID",
            is_mount=lambda p: True,
            volume_info=lambda: self.fake_info,
        )
        defaults.update(kwargs)
        return teardown.sweep(**defaults)

    def test_respects_48_hour_age_and_ignores_other_names(self):
        old_build = make_dir_with_file(
            self.scratch / "ironroad" / "pl-a" / ".build", size=10_000
        )
        age(old_build, 72)
        fresh_build = make_dir_with_file(
            self.scratch / "ironroad" / "pl-b" / "build", size=10_000
        )
        age(fresh_build, 1)
        other_dir = make_dir_with_file(
            self.scratch / "ironroad" / "pl-c" / "not-build-output", size=10_000
        )
        age(other_dir, 200)

        result = self.sweep(dry_run=False)
        deleted_paths = {p for p, _ in result["deleted"]}
        self.assertIn(old_build, deleted_paths)
        self.assertNotIn(fresh_build, deleted_paths)
        self.assertFalse(old_build.exists())
        self.assertTrue(fresh_build.exists())
        self.assertTrue(other_dir.exists())

    def test_dry_run_deletes_nothing(self):
        old_build = make_dir_with_file(
            self.scratch / "ironroad" / "pl-d" / ".build", size=10_000
        )
        age(old_build, 72)
        result = self.sweep(dry_run=True)
        self.assertTrue(old_build.exists())
        self.assertEqual({p for p, _ in result["deleted"]}, {old_build})
        self.assertGreater(result["total_bytes"], 0)
        self.assertFalse((self.scratch / "_sweeps").exists())

    def test_worktree_top_level_build_output_is_swept_when_stale_but_worktree_itself_is_kept(
        self,
    ):
        wt = self.worktrees / "ironroad" / "pl-e"
        build = make_dir_with_file(wt / "DerivedData", size=1000)
        age(build, 72)
        result = self.sweep(dry_run=False)
        self.assertFalse(build.exists())
        self.assertTrue(wt.exists())

    def test_open_build_output_is_kept_and_reported(self):
        old_build = make_dir_with_file(
            self.scratch / "ironroad" / "pl-f" / "cache", size=1000
        )
        age(old_build, 72)
        result = self.sweep(dry_run=False, lsof=lambda p: True)
        self.assertTrue(old_build.exists())
        self.assertIn(old_build, result["skipped"])

    def test_refuses_root_outside_allowed_prefix(self):
        outside = Path(self.tmp.name) / "elsewhere"
        outside.mkdir()
        with self.assertRaises(SystemExit):
            self.sweep(root=outside, dry_run=True)

    def test_missing_ssd_refuses_without_touching_anything(self):
        old_build = make_dir_with_file(
            self.scratch / "ironroad" / "pl-g" / "build", size=1000
        )
        age(old_build, 72)
        with self.assertRaises(SystemExit):
            self.sweep(dry_run=False, is_mount=lambda p: False)
        self.assertTrue(old_build.exists())

    def test_wrong_uuid_refuses_without_touching_anything(self):
        old_build = make_dir_with_file(
            self.scratch / "ironroad" / "pl-h" / "build", size=1000
        )
        age(old_build, 72)
        with self.assertRaises(SystemExit):
            self.sweep(dry_run=False, uuid="a-different-uuid")
        self.assertTrue(old_build.exists())

    def test_writes_a_receipt_after_a_real_sweep_but_not_a_dry_run(self):
        old_build = make_dir_with_file(
            self.scratch / "ironroad" / "pl-i" / "cache", size=500
        )
        age(old_build, 72)
        self.sweep(dry_run=True)
        receipts = self.scratch / "_sweeps"
        self.assertFalse(receipts.exists())
        self.sweep(dry_run=False)
        self.assertTrue(receipts.exists())
        logs = list(receipts.glob("*.log"))
        self.assertEqual(len(logs), 1)
        content = logs[0].read_text()
        self.assertIn(str(old_build), content)
        self.assertIn("total", content.lower())


if __name__ == "__main__":
    unittest.main()
