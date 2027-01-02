"""The item review must expose omissions even when the inventory passes."""
import json
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import item_review as review  # noqa: E402


class ItemReview(unittest.TestCase):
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
        self.assertNotIn("Rook, one-hand pose", text)

    def test_missing_rook_paintings_cannot_pass_on_traveller_files(self):
        book = json.loads((review.ROOT / "design/assets/PortraitGear/index.json").read_text())
        book["poses"]["one-TravellerFrontUpper"].pop("rival")
        fits = book["items"]["abbey_cowl"]["fits"]
        fits["two-TravellerFrontLower"]["rival"] = {"file": "missing-cowl"}
        # A neutral fitting without an override still uses the shared layer.
        fits["two-TravellerFront20"].pop("rival", None)
        with patch.object(review.json, "loads", side_effect=[book, {}, {}]):
            rows = dict(review.portrait_rows(review.ROOT, "abbey_cowl", "head"))
        self.assertIn("base 7/8", rows["Rook, one-hand pose"])
        self.assertIn("base 8/8", rows["Traveller, one-hand pose"])
        self.assertIn("item layer 7/8", rows["Rook, two-hand pose"])
        self.assertIn("item layer 8/8", rows["Traveller, two-hand pose"])

    def test_record_distinguishes_item_icon_base_fit_and_workout_layers(self):
        scarf = review.card(review.ROOT, "llama_wool_scarf")
        self.assertIn("Inventory on watch | image present", scarf)
        self.assertIn("TrainRideTurn × 8 | drawn", scarf)
        self.assertIn("Fitted suits, two-hand pose | extra layer", scarf)
        ring = review.card(review.ROOT, "lotus_band")
        self.assertIn("Fitted suits, two-hand pose | no dedicated extra", ring)
        self.assertIn("TrainRunStride × 12 | outside register", ring)
        self.assertIn("Unreviewed", scarf)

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
