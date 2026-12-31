"""Check the live inventory export contract and the places a naive set count misses."""
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import item_audit as audit  # noqa: E402


class ItemArt(unittest.TestCase):
    def test_bags_wardrobe_and_unregistered_art_are_distinct(self):
        rows = audit.audit(audit.ROOT)
        by_id = {row["id"]: row for row in rows}
        lamp = by_id["lamp_lesser"]
        self.assertIn("RoadwardenLampLesser.imageset", lamp["phone"])
        self.assertIn("RoadwardenLampLesserIcon.imageset", lamp["watch"])
        self.assertIn("Item_road_amulet_compact.imageset", by_id["road_amulet"]["phone"])
        self.assertEqual(by_id["fortified_whey_shake"]["phone"], by_id["whey_shake"]["phone"])
        self.assertEqual(by_id["coins"]["origin"], "retired")
        self.assertEqual({r["id"] for r in rows if not r["phone"] or not r["watch"]}, {"coins"})
        additions = {r["id"] for r in rows if r["origin"] == audit.GUIDE.name}
        self.assertEqual(additions, audit.guide_assets(audit.ROOT))
        self.assertIn("abbot_blade", additions)
        self.assertIn("whetstone", additions)
        for key in additions:
            expected = f"Item_{key}.imageset/Item_{key}@3x.png"
            self.assertTrue(by_id[key]["phone"].endswith(expected))
            self.assertEqual(by_id[key]["watch"], by_id[key]["phone"])
        keepsakes = {r["id"] for r in rows if r["origin"] == "rook-visitor"}
        self.assertEqual(keepsakes, {"rook_plum_knot", "rook_missing_page", "rook_last_laugh"})
        for key in keepsakes:
            self.assertTrue(by_id[key]["phone"].endswith(f"Item_{key}.imageset/Item_{key}@3x.png"))
            self.assertEqual(by_id[key]["watch"], by_id[key]["phone"])
            self.assertFalse(by_id[key]["slot"])
        self.assertGreater(by_id["leather_jerkin"]["poses"], 0)
        approved = audit.exports(audit.ROOT, rows)
        # Some approved manifests lack a game_item_id even after registration.
        self.assertEqual(next(r for r in approved if r["id"] == "creatine_shake")["item"], "creatine_shake")
        for row in approved:
            if row["status"] == "deferred":
                self.assertNotIn(row["id"], by_id)
                self.assertTrue((audit.ROOT / row["export"]).is_file())
        audit.publish(audit.ROOT / audit.ITEMS, rows, write=False)
        audit.publish(audit.ROOT / audit.EXPORTS, approved, write=False)

    def test_reject_opaque_empty_or_wrong_sized_art_even_when_declared(self):
        folder = audit.ROOT / audit.SHARED / "Items/Item_leather_jerkin.imageset"
        for size, alpha, error in ((256, 0, "transparency"), (256, 255, "transparency"), (255, 255, "dimensions")):
            image = Image.new("RGBA", (size, size), (80, 32, 10, alpha))
            image.format = "PNG"
            with self.subTest(size=size, alpha=alpha), patch.object(Image, "open", return_value=image):
                with self.assertRaisesRegex(ValueError, error):
                    audit.inspect_set(folder)

    def test_unclaimed_set_and_watch_only_gap_are_not_silent(self):
        aliases = audit.artwork_names(audit.ROOT)
        shared, phone = audit.drawables(audit.ROOT, aliases)
        with patch.object(audit, "drawables", return_value=(dict(shared, Item_orphan="stray.png"), phone)):
            with self.assertRaisesRegex(ValueError, "Item_orphan"):
                audit.audit(audit.ROOT)
        del shared["RoadwardenBootsIcon"]
        with patch.object(audit, "drawables", return_value=(shared, phone)):
            with self.assertRaisesRegex(ValueError, "Only one bag has roadwarden_boots"):
                audit.audit(audit.ROOT)


if __name__ == "__main__":
    unittest.main()
