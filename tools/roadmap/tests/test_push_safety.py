"""Offline tests with disposable Git repositories; no GitHub or credentials."""
import copy
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

TOOLS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS))
import git_hooks as hooks
import build_tech_tree as builder
import roadmap_guard as guard
from merge_graph import merge, publication_base


class CoverageTests(unittest.TestCase):
    def test_real_graph_has_full_game_paths(self):
        graph = builder.load()
        self.assertEqual(builder.validate(graph), [])
        node = copy.deepcopy(next(n for n in graph["nodes"] if n["id"] == "wd-movement-markers"))
        node.update(id="wd-orphan-test", depends=[])
        graph["nodes"].append(node)
        self.assertTrue(any("wd-orphan-test: no path" in finding for finding in builder.validate(graph)))
        node.pop("releaseRequired", None)
        node["releaseExemption"] = "Explicitly development-only test tool"
        self.assertEqual(builder.validate(graph), [])

    def test_required_qa_cannot_be_exempted_or_orphaned(self):
        graph = builder.load()
        target = "qa-release-rehearsal"
        for node in graph["nodes"]:
            node["depends"] = [d for d in node["depends"] if d != target]
            if node["id"] == target:
                node["releaseExemption"] = "Not a valid way to hide required QA"
        self.assertTrue(any(target + ": no path" in f for f in builder.validate(graph)))

    def test_claim_matches_exact_branch(self):
        graph = {"nodes": [{"id": "x", "status": "active", "session": "topic-long — work"}]}
        self.assertEqual(guard.claims(graph, "topic"), [])
        self.assertEqual(len(guard.claims(graph, "topic-long")), 1)

    def test_failed_claude_push_does_not_publish(self):
        with patch.object(guard, "read_stdin", return_value={
            "tool_input": {"command": "git push origin master"}, "tool_response": {"exit_code": 1}
        }), patch.object(guard, "repo_root") as root:
            guard.mode_published()
            root.assert_not_called()


class MergeTests(unittest.TestCase):
    def setUp(self):
        self.base = {"meta": {"asOf": "2026-09-01"}, "nodes": [
            {"id": "a", "status": "open", "summary": "first"},
            {"id": "b", "status": "open", "summary": "second"}]}

    def test_preserves_other_branch_and_merges_separate_fields(self):
        ours, theirs = copy.deepcopy(self.base), copy.deepcopy(self.base)
        ours["nodes"][0]["status"] = "active"
        theirs["nodes"][0]["summary"] = "clarified"
        theirs["nodes"][1]["status"] = "merged"
        theirs["nodes"].append({"id": "c", "status": "open"})
        result = merge(self.base, ours, theirs)
        self.assertEqual(result["nodes"][0], {"id": "a", "status": "active", "summary": "clarified"})
        self.assertEqual(result["nodes"][1]["status"], "merged")
        self.assertEqual(result["nodes"][2]["id"], "c")
        self.assertEqual(merge(self.base, ours, result), result)  # repeat publication

    def test_conflicting_status_and_delete_edit_fail_closed(self):
        ours, theirs = copy.deepcopy(self.base), copy.deepcopy(self.base)
        ours["nodes"][0]["status"] = "active"
        theirs["nodes"][0]["status"] = "merged"
        with self.assertRaisesRegex(ValueError, "nodes.a.status"):
            merge(self.base, ours, theirs)
        ours["nodes"].pop(0)
        with self.assertRaises(ValueError):
            merge(self.base, ours, theirs)

    def test_additions_deletions_and_freshest_date(self):
        ours, theirs = copy.deepcopy(self.base), copy.deepcopy(self.base)
        ours["nodes"].pop(1)
        ours["nodes"].append({"id": "d", "status": "open"})
        ours["meta"]["asOf"] = "2026-09-03"
        theirs["meta"]["asOf"] = "2026-09-04"
        result = merge(self.base, ours, theirs)
        self.assertEqual([n["id"] for n in result["nodes"]], ["a", "d"])
        self.assertEqual(result["meta"]["asOf"], "2026-09-04")


class GitTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="ironroad-hook-test-")
        self.addCleanup(self.temp.cleanup)
        self.folder = Path(self.temp.name)
        self.root = self.folder / "repo"
        self.root.mkdir()
        self.env = dict(os.environ, GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1",
                        GIT_AUTHOR_NAME="test", GIT_AUTHOR_EMAIL="test@example.invalid",
                        GIT_COMMITTER_NAME="test", GIT_COMMITTER_EMAIL="test@example.invalid")
        self.patcher = patch.dict(os.environ, self.env)
        self.patcher.start()
        self.addCleanup(self.patcher.stop)
        self.run_git("init", "-q", "-b", "master")
        for name in hooks.SNAPSHOT_FILES:
            target = self.root / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(TOOLS.parents[1] / name, target)
        # Rebuild: real graph may legitimately be mid-edit in the parent workspace.
        subprocess.run([sys.executable, str(self.root / hooks.SNAPSHOT_FILES[-1])],
                       check=True, capture_output=True)
        self.commit("base")
        self.base = self.run_git("rev-parse", "HEAD")
        self.run_git("update-ref", "refs/remotes/origin/master", self.base)

    def run_git(self, *args):
        return subprocess.check_output(["git", "-C", str(self.root), *args],
                                       text=True, stderr=subprocess.PIPE, env=self.env).strip()

    def commit(self, message):
        self.run_git("add", ".")
        self.run_git("commit", "-qm", message)

    def test_snapshot_ignores_dirty_worktree_but_rejects_pushed_stale_page(self):
        page = self.root / "docs/roadmap/index.html"
        page.write_text("stale")
        hooks.check_snapshot(self.root, self.base)  # only pushed commit counts
        self.commit("stale page")
        with self.assertRaisesRegex(ValueError, "stale pages"):
            hooks.check_snapshot(self.root, "HEAD")

    def test_releasing_a_previously_published_new_node_uses_receipt(self):
        self.run_git("checkout", "-qb", "topic")
        graph_path = self.root / hooks.GRAPH
        graph = json.loads(graph_path.read_text())
        graph["nodes"].append({"id": "qa-new-test", "area": "quality", "status": "active",
                               "title": "test", "summary": "test", "depends": [], "size": "S",
                               "evidence": [], "updated": "2026-09-08", "session": "topic — test"})
        graph_path.write_text(json.dumps(graph))
        self.commit("claim new node")
        source = self.run_git("rev-parse", "HEAD")
        claimed = graph_path.read_text()
        self.run_git("checkout", "-q", "master")
        graph_path.write_text(claimed)
        self.run_git("add", hooks.GRAPH)
        self.run_git("commit", "-qm", "Roadmap: claim", "-m",
                     f"From topic at {source}; roadmap files only (contract rule 5).")
        self.run_git("update-ref", "refs/remotes/origin/master", "HEAD")
        self.run_git("checkout", "-q", "topic")
        graph["nodes"][-1].update(status="branch", branch="topic", evidence=["test"])
        graph["nodes"][-1].pop("session")
        graph_path.write_text(json.dumps(graph))
        self.commit("release new node")
        base = publication_base(self.root, "topic")
        self.assertEqual(base, source)
        read = lambda ref: json.loads(self.run_git("show", f"{ref}:{hooks.GRAPH}"))
        result = merge(read(base), read("HEAD"), read("origin/master"))
        self.assertEqual(result["nodes"][-1]["status"], "branch")

    def test_incremental_push_must_move_graph_with_work(self):
        (self.root / "work.swift").write_text("changed")
        self.commit("work without roadmap")
        update = ("refs/heads/topic", self.run_git("rev-parse", "HEAD"), "refs/heads/topic", self.base)
        with self.assertRaisesRegex(ValueError, "without moving"):
            hooks.validate_updates(self.root, [update])

    def test_deleted_refs_and_tags_are_not_source_pushes(self):
        hooks.validate_updates(self.root, [("(delete)", "0" * 40, "refs/heads/old", self.base),
                                           ("refs/tags/v1", self.base, "refs/tags/v1", "0" * 40)])
        with self.assertRaises(ValueError):
            hooks.parse_updates("malformed")

    def test_installer_preserves_existing_hooks_and_global_config(self):
        local = self.root / ".git/hooks/pre-push"
        local.write_text("user hook")
        with self.assertRaisesRegex(ValueError, "preserved"):
            hooks.install(self.root)
        self.assertEqual(local.read_text(), "user hook")
        local.unlink()
        self.run_git("config", "core.hooksPath", str(self.folder / "dispatcher"))
        with self.assertRaisesRegex(ValueError, "core.hooksPath"):
            hooks.install(self.root)
        hooks.install(self.root, delegated=True)
        self.assertTrue(local.is_symlink())
        self.assertEqual(self.run_git("config", "core.hooksPath"), str(self.folder / "dispatcher"))

    def test_installed_native_hook_rejects_a_real_push(self):
        origin = self.folder / "origin.git"
        subprocess.run(["git", "init", "-q", "--bare", str(origin)], check=True, env=self.env)
        self.run_git("remote", "add", "origin", str(origin))
        self.run_git("push", "-q", "origin", "master")
        hook = hooks.install(self.root)
        # Executing via the symlink must resolve imports at the source script.
        result = subprocess.run([str(hook), "origin", str(origin)], input="", text=True,
                                capture_output=True, cwd=self.root, env=self.env)
        self.assertEqual(result.returncode, 0, result.stderr)
        (self.root / "work.swift").write_text("untracked game change")
        self.commit("no graph update")
        result = subprocess.run(["git", "push", "origin", "master"], cwd=self.root,
                                capture_output=True, text=True, env=self.env)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("without moving the roadmap", result.stderr)
        self.assertEqual(self.run_git("ls-remote", "origin", "refs/heads/master").split()[0], self.base)

    def test_worker_publishes_only_after_remote_acceptance(self):
        origin = self.folder / "origin.git"
        subprocess.run(["git", "init", "-q", "--bare", str(origin)], check=True, env=self.env)
        self.run_git("remote", "add", "origin", str(origin))
        self.run_git("push", "-q", "origin", "master")
        marker = self.folder / "published"
        publisher = [sys.executable, "-c", "from pathlib import Path; import sys; Path(sys.argv[1]).touch()", str(marker)]
        (self.root / "unpublished").touch()
        self.commit("not pushed")
        expected = self.run_git("rev-parse", "HEAD")
        self.assertEqual(hooks.watch(self.root, expected, duration=0, publisher=publisher), 1)
        self.assertFalse(marker.exists())
        self.run_git("push", "-q", "origin", "master")
        self.assertEqual(hooks.watch(self.root, expected, duration=0, publisher=publisher), 0)
        self.assertTrue(marker.exists())
        self.assertTrue(hooks.confirmed(self.root, self.base))  # later descendant

    def test_publisher_uses_master_metadata_and_fails_if_fetch_fails(self):
        origin, mirror = self.folder / "origin.git", self.folder / "mirror.git"
        for path in (origin, mirror):
            subprocess.run(["git", "init", "-q", "--bare", str(path)], check=True, env=self.env)
        self.run_git("remote", "add", "origin", str(origin))
        self.run_git("push", "-q", "origin", "master")
        graph = self.root / hooks.GRAPH
        graph.write_text("uncommitted garbage")
        env = dict(self.env, ROADMAP_PAGES_REMOTE=str(mirror))
        def publish():
            return subprocess.run(["bash", str(TOOLS / "publish_pages.sh")], cwd=self.root,
                                  env=env, capture_output=True, text=True)
        result = publish()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        stamp = json.loads(subprocess.check_output(["git", "--git-dir", str(mirror), "show", "main:source.json"], text=True))
        self.assertEqual(stamp["sourceCommit"], self.base)
        self.run_git("remote", "set-url", "origin", str(self.folder / "missing-origin"))
        self.assertNotEqual(publish().returncode, 0)


if __name__ == "__main__":
    unittest.main()
