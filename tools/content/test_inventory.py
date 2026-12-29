"""The inventory finds what is missing, and nothing ships that nobody has accounted for."""
import contextlib
import io
import json
import sqlite3
import unittest
from unittest import mock

import inventory


class InventoryTests(unittest.TestCase):
    def test_the_game_as_it_stands_is_accounted_for(self):
        said = io.StringIO()
        with contextlib.redirect_stdout(said), contextlib.redirect_stderr(said):
            code = inventory.run(["--check"])
        self.assertEqual(code, 0, said.getvalue())

    def test_a_gap_nobody_listed_is_refused_and_so_is_a_listed_gap_that_was_filled(self):
        thing = inventory.Thing("item", "new_sword", "New Sword", source="a workout", picture="")
        entry = {"card": "a-card", "kind": "item", "lacks": ["picture"], "why": "", "ids": ["old_sword"]}
        problems, _ = inventory.gap_problems([thing], [entry], {"a-card": "A card"})
        self.assertTrue(any("new_sword" in p and "no entry" in p for p in problems), problems)
        self.assertTrue(any("old_sword" in p and "delete it" in p for p in problems), problems)
        problems, grouped = inventory.gap_problems([thing], [entry | {"ids": ["new_sword"]}], {"a-card": "A card"})
        self.assertEqual(problems, [])
        self.assertEqual(grouped[0][1], [thing])
        problems, _ = inventory.gap_problems([thing], [entry | {"ids": ["new_sword"]}], {})
        self.assertTrue(any("not a card" in p for p in problems), problems)

    def test_a_shipped_file_nobody_spoke_for_is_refused(self):
        ledger = json.loads(inventory.text(inventory.RIGHTS))
        problems, _ = inventory.file_problems(inventory.shipped() + ["app/sources/iOS/Resources/Found.mp3"], ledger)
        self.assertEqual(len(problems), 1, problems)
        self.assertIn("Found.mp3", problems[0])

    def test_a_changed_picture_is_not_the_one_that_was_approved(self):
        ledger = json.loads(inventory.text(inventory.RIGHTS))
        with mock.patch.object(inventory, "digest", return_value="0" * 64):
            problems, _ = inventory.file_problems(inventory.shipped(), ledger)
        self.assertTrue(any("not the file that was recorded" in p for p in problems))

    def test_a_picture_from_an_image_model_that_does_not_say_so_is_refused(self):
        self.assertEqual(inventory.picture_label.problems(), [])
        with mock.patch.object(inventory.picture_label, "read", return_value=None):
            found = inventory.picture_label.problems()
        self.assertTrue(any("VisitorStokerBackdrop" in p for p in found), found)
        self.assertFalse(any("willow_wreath" in p for p in found), "our own script drew the wreath")

    def test_terms_that_leave_a_sale_open_are_said_as_that_and_not_as_unclear(self):
        said = io.StringIO()
        with contextlib.redirect_stdout(said), contextlib.redirect_stderr(said):
            inventory.run([])
        self.assertIn("open before it is sold: Five visitors", said.getvalue())
        self.assertNotIn("no clear right: Five visitors", said.getvalue())

    def test_developer_pictures_are_not_counted_as_shipped(self):
        self.assertTrue(inventory.left_out("AvatarProofBody.usdz"))
        self.assertTrue(inventory.left_out("Bakes"))
        self.assertFalse(any("AvatarProof" in p or "/Bakes/" in p for p in inventory.shipped()))

    def test_a_registry_that_changed_shape_is_never_a_clean_pass(self):
        with self.assertRaises(inventory.InventoryError):
            inventory.enough([], 1, "creatures")

    def test_the_item_words_can_be_put_back_and_leave_every_other_line_alone(self):
        wanted = "SELECT id, examine, rarity FROM item ORDER BY id"
        script = (inventory.ROOT / "tools/content/rows/item-words.sql").read_text(encoding="utf-8")
        with contextlib.closing(sqlite3.connect(f"file:{inventory.ROOT / inventory.CONTENT}?mode=ro", uri=True)) as live, \
                contextlib.closing(sqlite3.connect(":memory:")) as copy:
            live.backup(copy)
            before = copy.execute(wanted).fetchall()
            copy.executescript(script)
            self.assertEqual(copy.execute(wanted).fetchall(), before, "a second run must change nothing")
            copy.execute("UPDATE item SET examine = NULL, rarity = NULL WHERE id = 'blackiron_helm'")
            copy.execute("UPDATE item SET examine = 'Somebody wrote this since.' WHERE id = 'stew'")
            copy.executescript(script)
            after = {r[0]: r[1:] for r in copy.execute(wanted)}
            self.assertEqual(after["blackiron_helm"], {r[0]: r[1:] for r in before}["blackiron_helm"])
            self.assertEqual(after["stew"][0], "Somebody wrote this since.")

    def test_the_compiled_copy_says_the_same_words(self):
        built = inventory.text("game/sources/IronroadCore/Content/BuiltInContent.swift")
        body = built.split('##"""\n', 1)[1].rsplit('\n    """##', 1)[0]
        compiled = {i["id"]: (i.get("examine"), i.get("rarity")) for i in json.loads(body)["items"]}
        self.assertEqual(compiled, {r["id"]: (r["examine"], r["rarity"]) for r in inventory.rows("SELECT id, examine, rarity FROM item")})


if __name__ == "__main__":
    unittest.main()
