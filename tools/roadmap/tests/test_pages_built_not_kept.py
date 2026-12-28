"""Two branches that move different cards must join by themselves, and the two
built pages must stay out of Git. Real merges and pushes in disposable repositories."""
import contextlib
import io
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
        self.assertIn("git rm -q --cached docs/roadmap/index.html docs/roadmap/tech-tree.html", refused.stderr)
        self.git("rm", "-q", "--cached", *PAGES)
        self.git("commit", "-qm", "take the pages out")
        accepted = self.push("old")
        self.assertEqual(accepted.returncode, 0, accepted.stderr)


if __name__ == "__main__":
    unittest.main()
