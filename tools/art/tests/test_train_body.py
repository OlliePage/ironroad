"""Each lifting skill must show on the training figure, and only gear that is worn."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import train_body as body


class TrainBody(unittest.TestCase):
    def test_every_skill_changes_the_figure(self):
        plain = body.stand(body.Body(all=20)).tobytes()
        for skill in body.SKILLS:
            self.assertNotEqual(plain, body.stand(body.Body(all=20, **{skill: 99})).tobytes(), skill)

    def test_every_one_of_the_twenty_stages_is_a_new_drawing(self):
        first = {}
        for level in range(1, 100):
            first.setdefault(body.Body(all=level).chest, level)
        drawings = {body.stand(body.Body(all=level)).tobytes() for level in first.values()}
        self.assertEqual(20, len(drawings))

    def test_no_drawing_is_cut_off_at_its_edge(self):
        big = body.Body(all=99)
        drawings = [body.runner(big, i, "blackiron") for i in range(12)] + [body.stand(big, "blackiron"), body.sit(big, "blackiron")]
        for drawing in drawings:
            left, top, right, _ = drawing.getchannel("A").getbbox()
            self.assertTrue(left > 0 and top > 0 and right < drawing.width)


if __name__ == "__main__":
    unittest.main()
