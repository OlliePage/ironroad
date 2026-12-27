"""A release moves what it carried to live, and only that."""
import copy
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import build_tech_tree as builder
import shipped


def tree(**statuses):
    return {"meta": {}, "nodes": [{"id": nid, "status": status} for nid, status in statuses.items()]}


def statuses(graph):
    return {n["id"]: n["status"] for n in graph["nodes"]}


class ShippedTests(unittest.TestCase):
    def ship(self, now, released, server=None, **options):
        return shipped.ship(now, released, server or released, label="Server v42", commit="abc", date="2026-12-27", **options)

    def test_only_cards_merged_when_the_release_was_cut_become_live(self):
        now = tree(old="merged", late="merged", going="active", has="live")
        _, left = self.ship(now, tree(old="merged", late="active", going="active", has="live"))
        self.assertEqual(statuses(now), {"old": "live", "late": "merged", "going": "active", "has": "live"})
        self.assertEqual(left, ["late"])
        self.assertEqual(now["meta"]["release"], {"label": "Server v42", "commit": "abc", "date": "2026-12-27"})

    def test_an_app_only_release_leaves_work_the_server_does_not_have(self):
        now = tree(old="merged", route="merged")
        _, left = self.ship(now, tree(old="merged", route="merged"), server=tree(old="merged", route="active"))
        self.assertEqual(statuses(now), {"old": "live", "route": "merged"})
        self.assertEqual(left, ["route"])

    def test_hidden_and_internal_work_is_never_called_live(self):
        now = tree(fight="merged", plan="merged", late="merged")
        self.ship(now, tree(fight="merged", plan="merged"), switched_off={"fight": "The world is hidden."},
                  behind={"plan"}, also={"late"})
        self.assertEqual(statuses(now), {"fight": "dark", "plan": "done", "late": "live"})
        self.assertEqual(now["nodes"][0]["switchedOffBy"], "The world is hidden.")

    def test_a_second_run_changes_nothing(self):
        now, released = tree(a="merged", b="merged"), tree(a="merged", b="merged")
        self.ship(now, released, switched_off={"b": "why"})
        once = copy.deepcopy(now)
        moves, _ = self.ship(now, released, switched_off={"b": "why"})
        self.assertEqual((now, moves), (once, []))

    def test_switching_a_card_on_drops_its_reason(self):
        now = tree(a="dark")
        now["nodes"][0]["switchedOffBy"] = "why"
        self.ship(now, tree(a="dark"), also={"a"})
        self.assertEqual(now["nodes"][0]["status"], "live")
        self.assertNotIn("switchedOffBy", now["nodes"][0])

    def test_unfinished_unknown_and_twice_named_cards_are_refused(self):
        for options in ({"also": {"going"}}, {"also": {"typo"}}, {"also": {"a"}, "behind": {"a"}}):
            with self.assertRaises(ValueError):
                self.ship(tree(a="merged", going="active"), tree(a="merged"), **options)


class PageTests(unittest.TestCase):
    def test_a_switched_off_card_must_say_why(self):
        graph = builder.load()
        node = next(n for n in graph["nodes"] if n["status"] == "dark")
        node.pop("switchedOffBy")
        self.assertTrue(any("switchedOffBy" in f for f in builder.validate(graph)))

    def test_the_headline_counts_every_status_once_and_has_a_colour_for_it(self):
        page = builder.TEMPLATE.read_text(encoding="utf-8")
        groups = re.search(r"\[\['Finished',.*?\]\]\]", page).group(0)
        ids = [s["id"] for s in builder.load()["statuses"]]
        self.assertEqual(sorted(re.findall(r"'([a-z]+)'", groups)), sorted(ids))
        for sid in ids:
            self.assertEqual(page.count(f"--s-{sid}: #"), 3, sid)


if __name__ == "__main__":
    unittest.main()
