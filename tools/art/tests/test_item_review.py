"""The item review must expose omissions even when the inventory passes."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import item_review as review  # noqa: E402


class ItemReview(unittest.TestCase):
    def test_shield_must_not_claim_two_grips_or_training(self):
        text = review.card(review.ROOT, "wayfarer_shield")
        self.assertIn("Rook, one-hand pose | base 1/1, forearm 1/1, fingers 1/1, item layer 1/1", text)
        self.assertIn("shield blocked by grip", text)
        self.assertIn("TrainRowStroke × 12 | outside register", text)
        self.assertNotIn("Rook, two-hand", text)

    def test_barbell_uses_the_raised_pose_and_its_own_finger_files(self):
        text = review.card(review.ROOT, "ironbound_barbell")
        self.assertIn("Rook, two-hand pose | base 1/1, forearm 1/1, fingers 1/1", text)
        self.assertNotIn("Rook, one-hand pose", text)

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
