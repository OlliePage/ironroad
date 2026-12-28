"""Finished work against total scope: the one-decimal figure and the burn-up series."""

import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

TOOLS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS))
import build_tech_tree as builder

STATUSES = [
    {"id": "live", "progress": 1.0},
    {"id": "merged", "progress": 0.85},
    {"id": "active", "progress": 0.4},
    {"id": "open", "progress": 0.0},
    {"id": "out", "progress": None},
]


def graph(*nodes):
    return {
        "meta": {},
        "statuses": STATUSES,
        "areas": [{"id": "quality"}, {"id": "goal"}],
        "nodes": list(nodes),
    }


def node(nid, status, size="S", area="quality"):
    return {"id": nid, "area": area, "status": status, "size": size, "depends": []}


class ExactPercentageTests(unittest.TestCase):
    def test_overall_carries_one_decimal_beside_the_whole_number(self):
        tree = graph(
            node("a", "merged", "M"),
            node("b", "open"),
            node("c", "active", "L"),
            node("d", "out"),
            node("g", "live", "L", area="goal"),
        )
        overall = builder.compute(tree)["overall"]
        # (2 × 0.85 + 3 × 0.4) / (2 + 1 + 3); out-of-scope and goal items count for nothing.
        self.assertEqual(overall["weighted"], 6)
        self.assertAlmostEqual(overall["earned"], 2.9)
        self.assertEqual(overall["exact"], 48.3)
        self.assertEqual(overall["percent"], 48)

    def test_update_log_shows_each_change_to_one_decimal(self):
        moved = [{"kind": "status"}]
        self.assertEqual(
            builder.summarise(moved, 56.5, 56.6), "1 moved · 56.5 → 56.6 %"
        )
        self.assertEqual(builder.summarise(moved, 56.6, 56.6), "1 moved")
        self.assertEqual(
            builder.percent_of(graph(node("a", "merged", "M"), node("b", "open"))), 56.7
        )


class ThinningTests(unittest.TestCase):
    def test_recent_changes_all_stay_and_older_ones_keep_the_last_of_each_hour(self):
        points = [
            {"t": t, "hash": t[11:16], "total": 1, "done": 0.0, "pct": 0.0}
            for t in (
                "2026-09-19T10:05:00+01:00",  # the roadmap's first state always stays
                "2026-09-19T10:20:00+01:00",  # superseded within its hour
                "2026-09-19T10:40:00+01:00",
                "2026-09-19T11:10:00+01:00",
                "2026-09-22T09:00:00+01:00",  # these three are within 48 hours of the newest
                "2026-09-22T09:01:00+01:00",
                "2026-09-22T09:02:00+01:00",
            )
        ]
        kept = [p["hash"] for p in builder.thin_points(points)]
        self.assertEqual(kept, ["10:05", "10:40", "11:10", "09:00", "09:01", "09:02"])


class BurnupHistoryTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="ironroad-burnup-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.env = dict(
            os.environ,
            GIT_CONFIG_GLOBAL=os.devnull,
            GIT_CONFIG_NOSYSTEM="1",
            GIT_AUTHOR_NAME="test",
            GIT_AUTHOR_EMAIL="test@example.invalid",
            GIT_COMMITTER_NAME="test",
            GIT_COMMITTER_EMAIL="test@example.invalid",
        )
        patcher = patch.dict(os.environ, self.env)
        patcher.start()
        self.addCleanup(patcher.stop)
        self.git("init", "-q", "-b", "master")

    def git(self, *args, when=None):
        env = dict(
            self.env,
            **({"GIT_AUTHOR_DATE": when, "GIT_COMMITTER_DATE": when} if when else {}),
        )
        return subprocess.check_output(
            ["git", "-C", str(self.root), *args], text=True, env=env
        ).strip()

    def commit_graph(self, tree, when):
        path = self.root / builder.GRAPH_REL
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(tree), encoding="utf-8")
        self.git("add", ".")
        self.git("commit", "-qm", f"graph at {when}", when=when)
        return self.git("rev-parse", "--short", "HEAD")

    def payload(self, folder):
        page = (folder / "tech-tree.html").read_text(encoding="utf-8")
        return json.loads(
            re.search(r'id="tree-data">(.*?)</script>', page, re.S).group(1)
        )

    def test_each_change_to_the_graph_becomes_one_point_oldest_first(self):
        first = self.commit_graph(graph(node("a", "open")), "2026-09-20T10:00:00+01:00")
        second = self.commit_graph(
            graph(node("a", "merged"), node("b", "open", "M")),
            "2026-09-21T10:00:00+01:00",
        )
        (self.root / "README").write_text("not the graph", encoding="utf-8")
        self.git("add", ".")
        self.git("commit", "-qm", "unrelated", when="2026-09-21T12:00:00+01:00")
        third = self.commit_graph(
            graph(node("a", "merged"), node("b", "active", "M")),
            "2026-09-22T10:00:00+01:00",
        )
        points = builder.burnup(self.root, "HEAD")["points"]
        self.assertEqual(
            [(p["hash"], p["t"], p["total"], p["done"], p["pct"]) for p in points],
            [
                (first, "2026-09-20T10:00:00+01:00", 1, 0.0, 0.0),
                (second, "2026-09-21T10:00:00+01:00", 3, 0.85, 28.3),
                (third, "2026-09-22T10:00:00+01:00", 3, 1.65, 55.0),
            ],
        )

    def test_a_commit_dated_before_its_parent_does_not_run_the_line_backwards(self):
        self.commit_graph(graph(node("a", "open")), "2026-09-21T12:00:00+01:00")
        self.commit_graph(graph(node("a", "merged")), "2026-09-21T11:00:00+01:00")
        points = builder.burnup(self.root, "HEAD")["points"]
        self.assertEqual([p["t"] for p in points], ["2026-09-21T12:00:00+01:00"] * 2)
        self.assertEqual([p["done"] for p in points], [0.0, 0.85])

    def test_a_repository_without_graph_history_has_no_burnup(self):
        self.assertIsNone(builder.burnup(self.root, "HEAD"))

    def test_older_history_is_thinned_before_any_graph_is_read(self):
        times = (
            "2026-09-19T10:05:00+01:00",
            "2026-09-19T10:20:00+01:00",
            "2026-09-19T10:40:00+01:00",
            "2026-09-22T09:00:00+01:00",
        )
        for i, when in enumerate(times):
            self.commit_graph(
                graph(*(node(f"n{k}", "open") for k in range(i + 1))), when
            )
        read = []
        real = builder.graphs_at

        def counting(root, refs):
            read.extend(refs)
            return real(root, refs)

        with patch.object(builder, "graphs_at", counting):
            points = builder.burnup(self.root, "HEAD")["points"]
        # 10:20 was superseded within its hour, so its graph is never read.
        self.assertEqual(len(read), 3)
        self.assertEqual(
            [(p["t"][11:16], p["total"]) for p in points],
            [("10:05", 1), ("10:40", 3), ("09:00", 4)],
        )

    def test_each_point_counts_the_cards_finished_and_on_the_page(self):
        self.commit_graph(graph(node("a", "open"), node("d", "out")), "2026-09-20T10:00:00+01:00")
        self.commit_graph(
            graph(node("a", "merged", "L"), node("b", "live"), node("c", "active"),
                  node("d", "out"), node("g", "live", area="goal")),
            "2026-09-21T10:00:00+01:00",
        )
        points = builder.burnup(self.root, "HEAD")["points"]
        self.assertEqual([(p["finished"], p["cards"]) for p in points], [(0, 1), (2, 3)])

    def test_the_private_page_carries_masters_burnup_and_then_its_own_graph(self):
        self.commit_graph(graph(node("a", "open")), "2026-09-20T10:00:00+01:00")
        on_master = self.git("rev-parse", "--short", "HEAD")
        self.git("update-ref", "refs/remotes/origin/master", "HEAD")
        self.commit_graph(graph(node("a", "active")), "2026-09-21T10:00:00+01:00")
        private = self.root / "private"
        builder.main(["--root", str(self.root), "--out", str(private)])
        computed = self.payload(private)["computed"]
        self.assertEqual([p["hash"] for p in computed["burnup"]["points"]], [on_master, "this copy"])
        self.assertEqual(computed["burnup"]["points"][-1]["pct"], computed["overall"]["exact"])
        self.assertEqual(len(computed["history"]), 1)

    def test_a_graph_that_has_not_moved_adds_no_point(self):
        tree = graph(node("a", "merged"))
        self.commit_graph(tree, "2026-09-20T10:00:00+01:00")
        series = builder.burnup(self.root, "HEAD")
        overall = builder.compute(tree)["overall"]
        self.assertEqual(len(builder.with_this_copy(series, overall)["points"]), 1)

    def test_without_a_master_to_read_the_page_has_no_burnup(self):
        self.commit_graph(graph(node("a", "open")), "2026-09-20T10:00:00+01:00")
        published, committed = self.root / "published", self.root / "committed"
        builder.main(
            ["--history", "HEAD", "--root", str(self.root), "--out", str(published)]
        )
        builder.main(["--root", str(self.root), "--out", str(committed)])
        self.assertEqual(
            len(self.payload(published)["computed"]["burnup"]["points"]), 1
        )
        self.assertIsNone(self.payload(committed)["computed"]["burnup"])


if __name__ == "__main__":
    unittest.main()
