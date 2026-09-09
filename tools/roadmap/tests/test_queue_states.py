"""A saved partial branch must not look like an active worker or completed work."""
import copy
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import build_tech_tree as builder
import claim
from merge_graph import merge


class QueueStatesTests(unittest.TestCase):
    def setUp(self):
        self.tree = builder.load()
        if not any(s["id"] == "paused" for s in self.tree["statuses"]):
            self.tree["statuses"].append({"id": "paused", "label": "Paused", "glyph": "Ⅱ", "progress": 0.4})
        self.node = next(n for n in self.tree["nodes"] if n["id"] == "nt-decay-warnings")
        self.node.update(status="paused", branch="n1-digest", pauseReason="Pure fold saved; resume copy and persistence.")
        self.node.pop("session", None)

    def test_partial_work_is_preserved_without_becoming_active_or_ready(self):
        self.assertEqual(builder.validate(self.tree), [])
        paused = builder.compute(self.tree)
        self.assertNotIn(self.node["id"], paused["active"])
        self.assertNotIn(self.node["id"], paused["frontier"])
        self.node.update(status="active", session="n1-digest — resumed")
        active = builder.compute(self.tree)
        self.assertEqual(paused["overall"]["percent"], active["overall"]["percent"])

    def test_paused_requires_a_recoverable_branch_and_next_step(self):
        for field in ("branch", "pauseReason"):
            tree = copy.deepcopy(self.tree)
            node = next(n for n in tree["nodes"] if n["id"] == self.node["id"])
            node.pop(field)
            self.assertTrue(any("paused node must name" in f for f in builder.validate(tree)))
        self.node["session"] = "n1-digest — stale claim"
        self.assertTrue(any("cannot retain" in f for f in builder.validate(self.tree)))

    def test_pause_preserves_original_owner_branch_and_resume_transfers_claim(self):
        self.node.pop("branch")
        self.node.update(status="active", session="n1-digest — original work")
        with patch.object(claim, "load", return_value=self.tree), patch.object(claim, "branch", return_value="audit"), \
                patch.object(claim, "save") as save, patch.object(claim, "rebuild", return_value=0):
            self.assertEqual(claim.main([self.node["id"], "--release", "paused", "--reason", "Saved; resume persistence"]), 0)
            self.assertEqual(self.node["branch"], "n1-digest")
            self.assertNotIn("session", self.node)
            self.assertEqual(claim.main([self.node["id"], "Resume persistence"]), 0)
            self.assertEqual(self.node["branch"], "audit")
            self.assertNotIn("pauseReason", self.node)
            self.assertEqual(save.call_count, 2)

    def test_rejects_pause_without_reason_before_saving(self):
        with patch.object(claim, "load", return_value=self.tree), patch.object(claim, "branch", return_value="audit"), \
                patch.object(claim, "save") as save:
            with self.assertRaises(SystemExit):
                claim.main([self.node["id"], "--release", "paused"])
            save.assert_not_called()

    def test_publication_preserves_concurrent_work_and_rejects_conflicting_status(self):
        base = {"nodes": [{"id": "a", "status": "active"}, {"id": "b", "status": "active"}]}
        ours, theirs = copy.deepcopy(base), copy.deepcopy(base)
        ours["nodes"][0]["status"] = "paused"
        theirs["nodes"][1]["status"] = "merged"
        result = merge(base, ours, theirs)
        self.assertEqual([n["status"] for n in result["nodes"]], ["paused", "merged"])
        theirs["nodes"][0]["status"] = "branch"
        with self.assertRaises(ValueError):
            merge(base, ours, theirs)


if __name__ == "__main__":
    unittest.main()
