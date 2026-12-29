"""Exercise real Git moves, preserved dirty work, collisions and interrupted runs."""

import fcntl
import importlib.util
import json
import os
from pathlib import Path
import stat
import tempfile
import unittest
from unittest.mock import patch


SPEC = importlib.util.spec_from_file_location("relocate_workspace", Path(__file__).parents[1] / "relocate_workspace.py")
move = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(move)


class RelocationTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.base = Path(temporary.name).resolve()
        self.source = self.base / "original project"
        self.destination = self.base / "renamed project"
        self.evidence = self.base / "preservation"
        self.source.mkdir()
        move.git(self.source, "init", "-b", "main")
        move.git(self.source, "config", "user.name", "Relocation Test")
        move.git(self.source, "config", "user.email", "relocation@example.invalid")
        (self.source / ".gitignore").write_text(".claude/worktrees/\nlocal-private/\n")
        (self.source / "tracked.txt").write_text("base\n")
        (self.source / "image.bin").write_bytes(b"\x00base\xff")
        move.git(self.source, "add", ".")
        move.git(self.source, "commit", "-m", "fixture")
        self.mock_processes = patch.object(move, "processes", return_value={"available": True, "entries": []})
        self.mock_processes.start()
        self.addCleanup(self.mock_processes.stop)

    def worktree(self, path, branch=None):
        args = ["worktree", "add"]
        args += ["-b", branch] if branch else ["--detach"]
        move.git(self.source, *args, str(path), "HEAD")
        return path

    def plan(self, **kwargs):
        return move.create_plan(self.source, self.destination, self.evidence, **kwargs)

    def test_root_nested_updater_and_external_worktrees_preserve_dirty_work(self):
        nested = self.worktree(self.source / ".claude/worktrees/nested task", "nested")
        updater = self.worktree(self.source / ".git/ironroad-updates/source")
        external = self.worktree(self.base / "external task", "external")
        container = self.base / "legacy container"
        legacy = self.worktree(container / "older task", "legacy")
        (self.source / "tracked.txt").unlink()
        (legacy / "image.bin").write_bytes(b"\x00staged\xff")
        move.git(legacy, "add", "image.bin")
        (legacy / "image.bin").write_bytes(b"\x00unstaged\xfe")
        (legacy / "new file\nwith newline.txt").write_text("untracked content\n")
        (legacy / "relative link").symlink_to("tracked.txt")
        private = nested / "local-private"
        private.mkdir()
        (private / "ignored.txt").write_text("ignored content retained by directory rename\n")
        original_ignored = (private / "ignored.txt").stat().st_ino
        original_refs = move.refs(self.source)
        plan = self.plan(container=container)
        self.assertTrue(self.source.exists())
        self.assertFalse(self.destination.exists())
        self.assertEqual(stat.S_IMODE(self.evidence.stat().st_mode), 0o700)
        row = next(row for row in plan["worktrees"] if row["source"] == str(legacy))
        backup = self.evidence / row["snapshot"] / row["files"]["image.bin"]["backup"]
        self.assertEqual(backup.read_bytes(), b"\x00unstaged\xfe")
        with self.assertRaisesRegex(move.RelocationError, "writers-paused"):
            move.apply(self.evidence)
        self.assertEqual(move.apply(self.evidence, writers_paused=True)["worktrees"], 5)
        self.assertEqual(move.refs(self.destination), original_refs)
        self.assertFalse(self.source.exists())
        self.assertFalse(container.exists())
        self.assertFalse((self.destination / "tracked.txt").exists())
        relocated = self.destination / ".claude/worktrees/older task"
        self.assertEqual((relocated / "image.bin").read_bytes(), b"\x00unstaged\xfe")
        self.assertEqual(move.git(relocated, "show", ":image.bin"), b"\x00staged\xff")
        self.assertEqual(os.readlink(relocated / "relative link"), "tracked.txt")
        self.assertEqual((self.destination / ".claude/worktrees/nested task/local-private/ignored.txt").stat().st_ino,
                         original_ignored)
        self.assertEqual(move.git(external, "rev-parse", "HEAD").strip(), move.git(self.destination, "rev-parse", "HEAD").strip())
        self.assertEqual(move.git(self.destination / ".git/ironroad-updates/source", "rev-parse", "--show-toplevel").decode().strip(),
                         str(self.destination / ".git/ironroad-updates/source"))
        self.assertEqual(move.apply(self.evidence, writers_paused=True), move.verify(self.evidence))

    def test_destination_collision_rejects_before_snapshot_or_move(self):
        self.destination.mkdir()
        with self.assertRaisesRegex(move.RelocationError, "Destination already exists"):
            self.plan()
        self.assertTrue(self.source.exists())
        self.assertFalse(self.evidence.exists())

    def test_worktree_name_collision_requires_explicit_container_move(self):
        self.worktree(self.source / ".claude/worktrees/same task", "nested")
        container = self.base / "legacy container"
        self.worktree(container / "same task", "legacy")
        with self.assertRaisesRegex(move.RelocationError, "name collision"):
            self.plan(container=container)
        target = self.base / "new container"
        self.plan(container=container, container_destination=target)
        move.apply(self.evidence, writers_paused=True)
        self.assertTrue((target / "same task").exists())
        self.assertFalse(container.exists())
        self.assertEqual(move.verify(self.evidence)["worktrees"], 3)

    def test_unregistered_container_contents_are_not_discarded(self):
        container = self.base / "legacy container"
        self.worktree(container / "task", "legacy")
        (container / "notes.txt").write_text("preserve me")
        with self.assertRaisesRegex(move.RelocationError, "other contents"):
            self.plan(container=container)
        target = self.base / "new container"
        self.plan(container=container, container_destination=target)
        move.apply(self.evidence, writers_paused=True)
        self.assertEqual((target / "notes.txt").read_text(), "preserve me")

    def test_work_added_after_plan_blocks_relocation_without_reset(self):
        self.plan()
        (self.source / "new.txt").write_text("new user work")
        with self.assertRaisesRegex(move.RelocationError, "changed since the plan"):
            move.apply(self.evidence, writers_paused=True)
        self.assertTrue(self.source.exists())
        self.assertFalse(self.destination.exists())
        self.assertEqual((self.source / "new.txt").read_text(), "new user work")

    def test_ref_change_after_plan_blocks_relocation(self):
        self.plan()
        move.git(self.source, "branch", "new-branch")
        with self.assertRaisesRegex(move.RelocationError, "Refs or worktrees changed"):
            move.apply(self.evidence, writers_paused=True)
        self.assertTrue(self.source.exists())

    def test_resume_after_atomic_move_before_journal_write(self):
        container = self.base / "legacy container"
        self.worktree(container / "task", "legacy")
        self.worktree(self.source / ".git/ironroad-updates/source")
        self.plan(container=container)
        real_move = move.relocate_one
        calls = 0

        def fail_after_move(operation):
            nonlocal calls
            real_move(operation)
            calls += 1
            if calls == 1:
                raise OSError("simulated process interruption after rename")

        with patch.object(move, "relocate_one", side_effect=fail_after_move):
            with self.assertRaisesRegex(OSError, "simulated process interruption"):
                move.apply(self.evidence, writers_paused=True)
        self.assertFalse(self.source.exists())
        self.assertTrue(self.destination.exists())
        self.assertEqual(json.loads((self.evidence / "manifest.json").read_text())["completedOperations"], [])
        self.assertEqual(move.apply(self.evidence, writers_paused=True)["worktrees"], 3)

    def test_resume_does_not_overwrite_a_recreated_source(self):
        plan = self.plan()
        plan["phase"] = "moving"
        move.write_json(self.evidence / "manifest.json", plan)
        os.rename(self.source, self.destination)
        self.source.mkdir()
        (self.source / "new user file").write_text("preserve")
        with self.assertRaisesRegex(move.RelocationError, "Both relocation paths exist"):
            move.apply(self.evidence, writers_paused=True)
        self.assertEqual((self.source / "new user file").read_text(), "preserve")

    def test_resume_rejects_new_work_before_moving_remaining_worktrees(self):
        container = self.base / "legacy container"
        legacy = self.worktree(container / "task", "legacy")
        plan = self.plan(container=container)
        plan["phase"] = "moving"
        move.write_json(self.evidence / "manifest.json", plan)
        os.rename(self.source, self.destination)
        (legacy / "new.txt").write_text("new work after interruption")
        with self.assertRaisesRegex(move.RelocationError, "changed since the plan"):
            move.apply(self.evidence, writers_paused=True)
        self.assertTrue(legacy.exists())
        self.assertFalse((self.destination / ".claude/worktrees/task").exists())
        self.assertEqual((legacy / "new.txt").read_text(), "new work after interruption")

    def test_container_target_collision_after_root_move_is_rejected_early(self):
        container = self.base / "legacy container"
        self.worktree(container / "task", "legacy")
        occupied = self.source / "occupied"
        occupied.mkdir()
        (occupied / "user notes").write_text("retained")
        with self.assertRaisesRegex(move.RelocationError, "after the root move"):
            self.plan(container=container, container_destination=self.destination / "occupied")
        self.assertTrue(self.source.exists())
        self.assertFalse(self.destination.exists())

    def test_updater_and_git_locks_block_even_with_writers_paused_assertion(self):
        lock = self.source / ".git/ironroad-updates/update.lock"
        lock.parent.mkdir()
        lock.touch()
        with lock.open("r") as handle:
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
            with self.assertRaisesRegex(move.RelocationError, "app update is running"):
                self.plan()
        self.plan()
        index_lock = self.source / ".git/index.lock"
        index_lock.touch()
        with self.assertRaisesRegex(move.RelocationError, "Git lock files exist"):
            move.apply(self.evidence, writers_paused=True)
        self.assertTrue(self.source.exists())

    def test_manifest_inside_source_is_rejected(self):
        with self.assertRaisesRegex(move.RelocationError, "outside all relocated"):
            move.create_plan(self.source, self.destination, self.source / "evidence")
        self.assertFalse((self.source / "evidence").exists())


if __name__ == "__main__":
    unittest.main()
