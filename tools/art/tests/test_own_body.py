"""A delivery of the player's own body is let in when it fits, and told what is wrong when it does not."""
import copy
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import own_body as own  # noqa: E402

NAME = "TrainRideTurn"
BOOK = {"pictures": {NAME: [{"name": "bicycle"}, {"name": "body", "skills": ["quads", "chest"], "stages": [1, 20]},
                            {"name": "top", "slot": "body", "items": ["leather_jerkin"]}]}}


class Delivery(unittest.TestCase):
    def setUp(self):
        self.held = tempfile.TemporaryDirectory()
        self.addCleanup(self.held.cleanup)
        self.art = Path(self.held.name)
        (self.art / NAME).mkdir()
        for file in own.promised(BOOK["pictures"][NAME]):
            own.stand_in(NAME).save(self.art / NAME / file)

    def wrong(self, book=BOOK):
        return own.problems(book, self.art)

    def test_todays_own_figure_fits(self):
        self.assertEqual(self.wrong(), [])

    def test_more_pixels_keep_the_same_frame_and_ground(self):
        book = dict(BOOK, scales={NAME: 2})
        self.assertTrue(self.wrong(book))
        template = own.stand_in(NAME)
        large = template.resize((template.width * 2, template.height * 2), own.Image.Resampling.NEAREST)
        for file in own.promised(book["pictures"][NAME]):
            large.save(self.art / NAME / file)
        self.assertEqual(self.wrong(book), [])
        for scale in (0, 1.5, 99):
            self.assertTrue(self.wrong(dict(BOOK, scales={NAME: scale})))

    def test_a_file_missing_extra_or_of_another_size(self):
        (self.art / NAME / "body-20.png").unlink()
        own.stand_in(NAME).save(self.art / NAME / "body-07.png")
        own.stand_in(NAME).crop((0, 0, 100, 72)).save(self.art / NAME / "bicycle.png")
        self.assertEqual([line.split(" ", 1)[1][:12] for line in self.wrong()], ["is missing", "is not in th", "is 100 by 72"])

    def test_feet_off_the_ground_and_a_body_cut_off(self):
        sheet = own.stand_in(NAME)
        for file in own.promised(BOOK["pictures"][NAME]):
            lifted = own.Image.new("RGBA", sheet.size)
            lifted.paste(sheet, (0, -own.MARGIN))
            lifted.save(self.art / NAME / file)
        said = " ".join(self.wrong())
        self.assertIn("the feet are on row", said)
        self.assertIn("touches the edge", said)

    def test_what_the_app_could_not_use(self):
        book = copy.deepcopy(BOOK)
        body, top = book["pictures"][NAME][1:]
        body["skills"], body["stages"], top["items"] = ["running"], [1, 10], ["plate_helm"]
        book["pictures"]["TrainRunStride"] = []
        said = " ".join(self.wrong(book))
        for part in ("running is not a lifting skill", "both of those", "plate_helm is not worn there", "cannot go in without"):
            self.assertIn(part, said)

    def test_picks_the_files_the_app_does(self):
        # The same cases as OwnBodyTests.swift.
        layers = [{"name": "legs", "skills": ["quads", "calves"], "stages": [20, 1, 10]}, {"name": "loincloth", "hiddenBy": ["legs"]},
                  {"name": "trousers", "skills": ["quads"], "stages": [1, 20], "slot": "legs", "items": ["leather_leggings"]}]
        self.assertEqual(own.files(layers, {"quads": 71, "calves": 71}, {}), ["legs-10.png", "loincloth.png"])
        self.assertEqual(own.files(layers, {"quads": 99}, {"legs": "leather_leggings"}), ["legs-10.png", "trousers-leather_leggings-20.png"])
        self.assertEqual(own.files(layers, {}, {"legs": "plate_greaves"}), ["legs-01.png", "loincloth.png"])


if __name__ == "__main__":
    unittest.main()
