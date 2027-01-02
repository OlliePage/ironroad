"""The item review must expose omissions even when the inventory passes."""
import json
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import item_review as review  # noqa: E402


class ItemReview(unittest.TestCase):
    def setUp(self):
        self.gear = review.ROOT / "design/assets/PortraitGear"
        self.book = json.loads((self.gear / "index.json").read_text())

    def rows(self, item):
        read = Path.read_text

        def read_with_changes(path):
            return json.dumps(self.book) if path == self.gear / "index.json" else read(path)

        with patch.object(Path, "read_text", read_with_changes):
            return dict(review.portrait_rows(review.ROOT, item, self.book["items"][item]["slot"]))

    def test_shield_must_not_claim_two_grips_or_training(self):
        text = review.card(review.ROOT, "wayfarer_shield")
        self.assertIn("Rook, empty kit | base 8/8", text)
        self.assertIn("Rook, one-hand pose | base 8/8, forearm 8/8, fingers 8/8, item layer 8/8", text)
        self.assertIn("shield blocked by grip", text)
        self.assertIn("TrainRowStroke × 12 | outside register", text)
        self.assertNotIn("Rook, two-hand", text)

    def test_barbell_uses_the_raised_pose_for_every_build(self):
        text = review.card(review.ROOT, "ironbound_barbell")
        self.assertIn("Rook, two-hand pose | base 8/8, forearm 8/8, fingers 8/8", text)
        self.assertIn("Large widget, two-hand pose | PortraitGear player source 8/8", text)
        self.assertNotIn("Rook, one-hand pose", text)
        self.assertNotIn("Grip at", text)
        self.assertNotIn("offsets", text)

    def test_missing_rook_paintings_cannot_pass_on_traveller_files(self):
        self.book["poses"]["one-TravellerFrontUpper"].pop("rival")
        fits = self.book["items"]["abbey_cowl"]["fits"]
        fits["two-TravellerFrontLower"]["rival"] = {"file": "missing-cowl"}
        # A neutral fitting without an override still uses the shared layer.
        fits["two-TravellerFront20"].pop("rival", None)
        rows = self.rows("abbey_cowl")
        self.assertIn("base 7/8", rows["Rook, empty kit"])
        self.assertIn("base 7/8", rows["Rook, one-hand pose"])
        self.assertIn("base 8/8", rows["Traveller, one-hand pose"])
        self.assertIn("item layer 7/8", rows["Rook, two-hand pose"])
        self.assertIn("item layer 8/8", rows["Traveller, two-hand pose"])
        for pose in ("one", "two"):
            self.assertIn("player source 8/8", rows[f"Large widget, {pose}-hand pose"])

    def test_each_pose_needs_six_registered_definition_regions(self):
        regions = ("chest", "core", "forearms", "upper", "legs", "shoulders")
        for build, region in enumerate(regions):
            frame = self.book["poses"]["one-" + review.FRONTS[build]]
            frame["definition"][region]["file"] = "missing-paint"
        rows = self.rows("leather_hood")
        for region in regions:
            self.assertIn(f"{region} 7/8", rows["Definition, one-hand pose"])
            self.assertIn(f"{region} 8/8", rows["Definition, two-hand pose"])
        self.assertIn("player source 2/8", rows["Large widget, one-hand pose"])
        self.assertIn("player source 8/8", rows["Large widget, two-hand pose"])

    def test_gloves_require_each_handle_angle_and_two_handed_overlap(self):
        item = "linen_wrist_wraps"
        handles = self.book["handles"][item]
        handles["42"]["palm"]["file"] = "missing-palm"
        handles["55"].pop("fingers")
        self.book["items"][item]["fits"]["two-TravellerFront1"].pop("over")
        rows = self.rows(item)
        self.assertEqual(rows["Grip at 42°"], f"palm 0/1 (missing {item}), curl 1/1")
        self.assertEqual(rows["Grip at 55°"], f"palm 1/1, curl 0/1 (missing {item})")
        self.assertEqual(rows["Grip at 71°"], "palm 1/1, curl 1/1")
        self.assertIn("item over 7/8", rows["Rook, two-hand pose"])
        self.assertIn("player source 0/8", rows["Large widget, one-hand pose"])
        self.assertIn("player source 7/8", rows["Large widget, two-hand pose"])

    def test_weapon_needs_bare_and_all_gloved_grips_at_its_own_angle(self):
        for weapon, angle in (("wood_axe", 42), ("iron_maul", 55), ("ash_spear", 71)):
            rows = self.rows(weapon)
            self.assertEqual(rows[f"Grip at {angle}°"], "palm 12/12, curl 12/12")
            self.assertIn("player source 8/8", rows["Large widget, one-hand pose"])
        self.book["handles"].pop("tidewalker_gloves")
        self.book["handles"]["bare"]["42"].pop("fingers")
        rows = self.rows("wood_axe")
        self.assertIn("palm 11/12 (missing tidewalker_gloves)", rows["Grip at 42°"])
        self.assertIn("curl 10/12 (missing bare, tidewalker_gloves)", rows["Grip at 42°"])
        self.assertNotIn("Grip at 71°", rows)
        self.book["items"]["wood_axe"].update(handle="71", twoHanded=True)
        rows = self.rows("wood_axe")
        self.assertIn("incorrect handedness", rows["Weapon stance"])
        self.assertIn("does not match", rows["Handle"])

    def test_record_distinguishes_item_icon_base_fit_and_workout_layers(self):
        scarf = review.card(review.ROOT, "llama_wool_scarf")
        self.assertIn("Inventory on watch | image present", scarf)
        self.assertIn("TrainRideTurn × 8 | drawn", scarf)
        self.assertIn("Fitted suits, two-hand pose | verify contact with collar", scarf)
        ring = review.card(review.ROOT, "lotus_band")
        self.assertIn("visible on bare, Twin Bell and linen fingers", ring)
        self.assertIn("TrainRunStride × 12 | outside register", ring)
        self.assertIn("Unreviewed", scarf)

    def test_fastening_counts_come_from_the_worn_fit(self):
        for item in ("tattered_cape", "book_of_the_dead"):
            fits = self.book["items"][item]["fits"]
            fits["one-TravellerFront20"].pop("over")
            rows = self.rows(item)
            self.assertIn("item over 7/8", rows["Rook, one-hand pose"])
            self.assertIn("player source 7/8", rows["Large widget, one-hand pose"])
        for item in ("ironbelly_sash", "wayfarer_shield"):
            self.assertNotIn("item over", self.rows(item)["Rook, one-hand pose"])

    def test_plan_before_catalogue_and_reject_mistyped_ids_or_slots(self):
        proposed = "example_scarf_for_review"
        with self.assertRaisesRegex(ValueError, "Unknown item"):
            review.card(review.ROOT, proposed)
        with self.assertRaisesRegex(ValueError, "catalogue"):
            review.card(review.ROOT, "wayfarer_shield", "neck")
        text = review.card(review.ROOT, proposed, "neck")
        self.assertIn("proposed", text)
        self.assertIn("missing image", text)
        self.assertIn("item layer 0/8", text)
        self.assertIn("TrainRunStride", text)
        self.assertNotIn("TrainRunStride", review.card(review.ROOT, "bread"))
