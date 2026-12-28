"""Two branches that move different cards must join by themselves, and the two
built pages must stay out of Git. Real merges and pushes in disposable repositories."""
import contextlib
import io
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

TOOLS = Path(__file__).resolve().parents[1]
REPO = TOOLS.parents[1]
sys.path.insert(0, str(TOOLS))
import claim

GRAPH = "docs/roadmap/tech-tree.json"
PAGES = ("docs/roadmap/index.html", "docs/roadmap/tech-tree.html")
# What a checkout needs for claims, hooks and publishing.
FILES = (GRAPH, "docs/roadmap/tech-tree.template.html", ".gitignore",
         *(f"tools/roadmap/{path.name}" for pattern in ("*.py", "*.sh") for path in TOOLS.glob(pattern)))


class RepositoryTest(unittest.TestCase):
    """A small copy of this repository's roadmap, with its own origin."""

    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="ironroad-pages-test-")
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name).resolve()
        self.root, self.origin, self.mirror = (self.folder / name for name in ("repo", "origin.git", "mirror.git"))
        self.env = {**os.environ, "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_NOSYSTEM": "1",
                    "GIT_AUTHOR_NAME": "test", "GIT_AUTHOR_EMAIL": "test@example.invalid",
                    "GIT_COMMITTER_NAME": "test", "GIT_COMMITTER_EMAIL": "test@example.invalid",
                    "IRONROAD_ROADMAP_SCRATCH_ROOT": str(self.folder / "scratch"),
                    "ROADMAP_PAGES_REMOTE": str(self.mirror)}
        self.env.pop("IRONROAD_ROADMAP_GUARD", None)
        environment = patch.dict(os.environ, self.env, clear=True)
        environment.start()
        self.addCleanup(environment.stop)
        for bare, branch in ((self.origin, "master"), (self.mirror, "main")):
            subprocess.run(["git", "init", "-q", "--bare", "-b", branch, str(bare)], check=True)
        subprocess.run(["git", "init", "-q", "-b", "master", str(self.root)], check=True)
        for name in FILES:
            (self.root / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(REPO / name, self.root / name)
        # Two cards next to each other in the file: the closest two different cards can be.
        tree = json.loads((self.root / GRAPH).read_text())
        cards = [n for n in tree["nodes"] if n["area"] == "quality"][:2]
        self.first, self.second = (n["id"] for n in cards)
        for card in cards:
            for key in ("session", "branch", "blocker", "switchedOffBy", "pauseReason"):
                card.pop(key, None)
            card["status"] = "open"
        self.write(tree)
        self.build()
        self.commit("base")
        self.git("remote", "add", "origin", str(self.origin))
        self.git("push", "-q", "-u", "origin", "master")

    def git(self, *args):
        return subprocess.run(["git", "-C", str(self.root), *args], check=True, text=True, capture_output=True).stdout.strip()

    def write(self, tree):
        (self.root / GRAPH).write_text(json.dumps(tree, ensure_ascii=False, indent=2) + "\n")

    def build(self):
        return subprocess.run([sys.executable, str(self.root / "tools/roadmap/build_tech_tree.py")],
                              capture_output=True, text=True, check=True)

    def commit(self, message):
        self.git("add", "-A")
        self.git("commit", "-qm", message)

    def claim(self, *args, day="2026-12-28"):
        with patch.object(claim, "ROOT", self.root), patch.object(claim, "GRAPH", self.root / GRAPH), \
                patch.object(claim, "BUILD", self.root / "tools/roadmap/build_tech_tree.py"), \
                patch.object(claim, "today", return_value=day), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(claim.main(list(args)), 0)
        self.commit("claim")

    def new_card(self, nid, **options):
        self.claim("work", "--new", nid, "--area", "quality", "--title", nid, "--size", "S",
                   "--depends", self.first, "--summary", "A test card.", **options)

    def join(self, other):
        """Merge `other` into the branch checked out; the ids in the joined graph."""
        result = subprocess.run(["git", "-C", str(self.root), "merge", "--no-edit", other], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.build()
        return {n["id"]: n for n in json.loads((self.root / GRAPH).read_text())["nodes"]}


class JoinTests(RepositoryTest):
    def two_branches(self, one, two):
        for name, move in (("one", one), ("two", two)):
            self.git("checkout", "-q", "-b", name, "master")
            move()
        return self.join("one")

    def test_two_different_cards_join_without_a_conflict(self):
        nodes = self.two_branches(lambda: self.claim(self.first, "one"), lambda: self.claim(self.second, "two"))
        self.assertEqual([nodes[n]["session"] for n in (self.first, self.second)], ["one — one", "two — two"])

    def test_cards_moved_on_different_days_join(self):
        self.two_branches(lambda: self.claim(self.first, "one", day="2026-12-29"),
                          lambda: self.claim(self.second, "two", day="2026-12-30"))

    def test_a_card_added_on_each_branch_joins(self):
        nodes = self.two_branches(lambda: self.new_card("qa-aaa-test"), lambda: self.new_card("qa-zzz-test"))
        self.assertLessEqual({"qa-aaa-test", "qa-zzz-test"}, set(nodes))

    def test_a_card_joins_after_its_own_copy_reached_master(self):
        """A claim goes to master ahead of its branch, and master has moved by then."""
        self.git("checkout", "-q", "-b", "two", "master")
        self.new_card("qa-aaa-test")
        self.git("checkout", "-q", "master")
        self.claim(self.first, "work")
        self.git("push", "-q", "origin", "master")
        self.git("checkout", "-q", "two")
        self.publish()
        self.claim("qa-aaa-test", "--release", "branch", "--evidence", "a test")
        self.publish()
        self.assertEqual(self.join("origin/master")["qa-aaa-test"]["status"], "branch")

    def test_the_readme_command_joins_two_cards_added_in_the_same_place(self):
        self.git("checkout", "-q", "-b", "two", "master")
        self.new_card("qa-aaa-two")
        self.git("checkout", "-q", "master")
        self.new_card("qa-aaa-one")
        self.git("push", "-q", "origin", "master")
        self.git("checkout", "-q", "two")
        joined = subprocess.run(["git", "-C", str(self.root), "merge", "origin/master"], capture_output=True)
        self.assertNotEqual(joined.returncode, 0)  # Git alone cannot tell which card comes first
        readme = (REPO / "docs/roadmap/README.md").read_text()
        command = next(line for line in readme.splitlines() if line.startswith("python3 tools/roadmap/merge_graph.py"))
        subprocess.run(command, shell=True, cwd=self.root, check=True)
        self.git("commit", "-q", "--no-edit")
        self.build()
        ids = [n["id"] for n in json.loads((self.root / GRAPH).read_text())["nodes"]]
        self.assertEqual([ids.count(nid) for nid in ("qa-aaa-one", "qa-aaa-two")], [1, 1])

    def test_a_new_card_can_be_added_in_the_order_the_instructions_give(self):
        """CLAUDE.md ends the command with what you are doing, straight after --summary."""
        self.git("checkout", "-q", "-b", "one", "master")
        self.claim("--new", "qa-aaa-test", "--area", "quality", "--title", "A card", "--size", "M",
                   "--depends", self.first, "--summary", "A test card.", "what you are doing")
        card = next(n for n in json.loads((self.root / GRAPH).read_text())["nodes"] if n["id"] == "qa-aaa-test")
        self.assertEqual((card["summary"], card["session"]), ("A test card.", "one — what you are doing"))

    def publish(self):
        result = subprocess.run(["bash", str(self.root / "tools/roadmap/push_roadmap_to_master.sh"), "a card"],
                                cwd=self.root, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.git("fetch", "-q", "origin")


class PagesTests(RepositoryTest):
    """Master as it was: both pages still in Git, and an old branch cut from it."""

    def setUp(self):
        super().setUp()
        self.git("add", "-f", *PAGES)
        self.commit("master still keeps the pages")
        self.git("push", "-q", "origin", "master")
        self.git("branch", "old")
        self.hook = self.root / ".git/hooks/pre-push"
        self.hook.symlink_to(self.root / "tools/roadmap/git_hooks.py")

    publish = JoinTests.publish

    def kept(self, ref):
        return self.git("ls-tree", "--name-only", ref, "--", *PAGES).split()

    def take_out(self):
        self.git("checkout", "-q", "-b", "claiming", "master")
        self.claim(self.first, "work")
        self.publish()

    def later_branch(self):
        """Cut after the pages left master, with both built in the checkout."""
        self.git("checkout", "-q", "-b", "later", "origin/master")
        self.build()

    def push(self, branch):
        return subprocess.run(["git", "-C", str(self.root), "push", "origin", branch], capture_output=True, text=True)

    def test_the_first_roadmap_push_takes_the_pages_out_and_still_publishes_them(self):
        self.take_out()
        self.assertEqual(self.kept("origin/master"), [])
        master = self.git("rev-parse", "origin/master")
        shown = lambda name: subprocess.check_output(["git", "--git-dir", str(self.mirror), "show", f"main:{name}"], text=True)
        self.assertEqual(json.loads(shown("source.json"))["sourceCommit"], master)
        self.assertIn('"session": "claiming \u2014 work"', shown("index.html"))

    def test_an_old_branch_can_push_but_nobody_can_put_the_pages_back(self):
        self.take_out()
        self.git("checkout", "-q", "old")
        self.claim(self.second, "old work")  # the pages change here and are gone from master
        self.assertEqual(self.kept("old"), list(PAGES))
        self.assertEqual(self.push("old").returncode, 0)
        subprocess.run(["git", "-C", str(self.root), "merge", "origin/master"], capture_output=True)
        self.git("add", "-f", *PAGES)
        self.commit("joined, but the pages were kept")
        refused = self.push("old")
        self.assertNotEqual(refused.returncode, 0)
        self.assertIn("git rm -q --cached --ignore-unmatch docs/roadmap/index.html docs/roadmap/tech-tree.html", refused.stderr)
        self.git("rm", "-q", "--cached", *PAGES)
        self.git("commit", "-qm", "take the pages out")
        accepted = self.push("old")
        self.assertEqual(accepted.returncode, 0, accepted.stderr)

    def test_the_command_in_the_refusal_works_when_only_one_page_came_back(self):
        self.take_out()
        self.later_branch()
        self.git("add", "-f", PAGES[0])
        self.commit("one page back")
        refused = self.push("later")
        self.assertNotEqual(refused.returncode, 0)
        command = re.search(r"`(git rm [^`]+)`", refused.stderr)[1].split()
        self.git(*command[1:])
        self.git("commit", "-qm", "take it out")
        self.assertEqual(self.push("later").returncode, 0)

    def test_the_pages_stay_off_master_when_this_clone_has_not_heard_they_left(self):
        before = self.git("rev-parse", "master")
        self.take_out()
        self.later_branch()
        self.git("add", "-f", *PAGES)
        self.commit("the pages again")
        self.git("update-ref", "refs/remotes/origin/master", before)
        self.assertNotEqual(self.push("later:master").returncode, 0)
        self.git("fetch", "-q", "origin")
        self.assertEqual(self.kept("origin/master"), [])

    def test_an_old_branch_running_its_own_script_is_told_how_to_join(self):
        """That script checks out master with both pages listed, builds there with master's
        builder, then stops where Git says only that the pages are ignored."""
        def old_script_builds():
            work = self.folder / "work"
            self.git("worktree", "add", "-q", "--no-checkout", "--detach", str(work), "origin/master")
            in_work = ["git", "-C", str(work)]
            subprocess.run([*in_work, "sparse-checkout", "set", "--no-cone", f"/{GRAPH}", "/docs/roadmap/tech-tree.template.html",
                            *(f"/{page}" for page in PAGES), "/tools/roadmap/build_tech_tree.py"], check=True)
            subprocess.run([*in_work, "checkout", "-q", "--detach", "origin/master"], check=True)
            result = subprocess.run([sys.executable, str(work / "tools/roadmap/build_tech_tree.py")], capture_output=True, text=True)
            self.git("worktree", "remove", "--force", str(work))
            return result
        self.assertEqual(old_script_builds().returncode, 0)  # master still keeps them: nothing to say
        self.take_out()
        stopped = old_script_builds()
        self.assertEqual(stopped.returncode, 1)
        self.assertIn("git rm -q --cached --ignore-unmatch docs/roadmap/index.html docs/roadmap/tech-tree.html", stopped.stderr)

    def test_a_graph_left_with_conflict_markers_is_refused_and_named(self):
        self.git("checkout", "-q", "-b", "clash", "master")
        graph = self.root / GRAPH
        graph.write_text("<<<<<<< HEAD\n" + graph.read_text())
        self.commit("markers left in")
        self.assertIn("not valid JSON", self.push("clash").stderr)
        asked = subprocess.run([sys.executable, str(self.root / "tools/roadmap/roadmap_guard.py"), "bash"], cwd=self.root,
                               input=json.dumps({"tool_input": {"command": "gh pr merge 1"}}), capture_output=True, text=True)
        self.assertIn('"deny"', asked.stdout)
        self.assertIn("not valid JSON", asked.stdout)


if __name__ == "__main__":
    unittest.main()
