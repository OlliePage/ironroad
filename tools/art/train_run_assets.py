"""Puts the run scene's and the medals' pictures into the app, from the approved ones.

    python3 tools/art/train_run_assets.py

Needs Pillow. It is not part of the test gate. Run train_medals.py first when a medal or the steps change,
and train_walk_strip.py when the walk does.
"""
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
ART, OUT = ROOT / "design/concepts/train/art", ROOT / "app/sources/Shared/TrainRunAssets.xcassets"
PICTURES = {
    "TrainRunFar": "far", "TrainRunGround": "ground", "TrainRunPaused": "run-paused", "TrainRunStride": "stride",
    "TrainRunFireworks": "fireworks", "TrainRunStone": "stone", "TrainMedalGold": "medal-gold", "TrainMedalSilver": "medal-silver",
    "TrainMedalBronze": "medal-bronze", "TrainCoinGold": "coin-gold", "TrainCoinSilver": "coin-silver",
    "TrainCoinBronze": "coin-bronze", "TrainMedalSteps": "steps", "TrainRowStroke": "rower", "TrainRowRiver": "river", "TrainRideTurn": "cyclist",
    "TrainWalkStride": "walker",
}
INFO = """  "info": {
    "author": "xcode",
    "version": 1
  }
}
"""


def without_glow(picture: Image.Image) -> Image.Image:
    """Each firework has a faint flat disc behind it, whose edge shows against the sky. The sparks are kept."""
    red, green, blue, alpha = picture.convert("RGBA").split()
    kept = alpha.point(lambda value: value if value >= 48 else 0)
    return Image.composite(Image.merge("RGBA", (red, green, blue, kept)), Image.new("RGBA", picture.size), kept.point(lambda v: 255 if v else 0))


def with_one_sun(picture: Image.Image) -> Image.Image:
    """The hills are a picture and its mirror, side by side and again, so there were two suns wherever two mirrors met.
    The second is painted over with the sky at its left, row by row."""
    out = picture.convert("RGB")
    left, right, top, foot = 490, 507, 50, 66

    def is_sky(at: tuple[int, int]) -> bool:
        red, _, blue = out.getpixel(at)
        return red > 222 and blue < 118

    for y in range(top, foot):
        beside = []
        while len(beside) < 14 and is_sky((left - 1 - len(beside), y)):
            beside.append(out.getpixel((left - 1 - len(beside), y)))
        if not beside:
            beside = [out.getpixel((left, y - 1))]
        # There and back again, so that no edge shows where it starts over.
        beside += beside[-2:0:-1]
        for x in range(left, right + 1):
            if is_sky((x, y)):
                out.putpixel((x, y), beside[(x - left) % len(beside)])
    return out


# The milestone's own edge, in its picture's pixels: both sides of it are in the painting it was cut from
# (RoadwardenRoadForeground), and the drawing had kept the painting's grass, wall and road beside them.
STONE = [(30, 6), (33, 6.1), (36, 6.5), (39, 7.3), (41.5, 8.5), (44, 10), (46, 11.5), (47.5, 13.5), (48.4, 15.5), (49, 18), (49.6, 21),
         (50, 24), (50.7, 27), (51.2, 31), (51.6, 35), (51.9, 39), (52.4, 43), (53, 47), (53.8, 50.5), (54, 53), (54.5, 56), (54.9, 59),
         (55.3, 62), (55.7, 65), (56.1, 68), (56.2, 72), (40, 80), (8, 72), (5, 60), (5.2, 56), (5.5, 53), (5.8, 50), (6.2, 46), (6.7, 42),
         (7.3, 38), (8, 35), (8.8, 31), (9.3, 28), (10, 24.5), (10.8, 21), (11.6, 18.5), (12.3, 16), (13.5, 13.5), (15, 11.7), (18, 10),
         (21, 8.8), (24.5, 7.3), (28, 6.3)]
# The blades that grow in front of it, and the ragged roots it stands in.
GRASS = [(17.2, 42), (15, 44.3), (12.5, 47), (9.5, 50), (7, 53), (4.5, 57), (2.6, 62), (1.8, 65), (1, 67.6), (.4, 70), (0, 72), (.6, 73),
         (1.4, 73), (2.2, 72), (3.6, 72.5), (3.2, 74.5), (1.4, 76.8), (.8, 79), (2, 79), (3.6, 77.6), (5.2, 77.4), (4.8, 79.6), (3.2, 82),
         (2.9, 84), (5, 84), (7, 82.6), (9.4, 80.6), (9.6, 81.6), (8.2, 83), (8.2, 84), (10, 84), (12.4, 81.6), (14, 80.8), (14, 82), (13, 84),
         (17, 84), (19.2, 82.8), (21.6, 82), (21.8, 83), (21, 84), (23, 84), (24.4, 82.4), (26.2, 81.6), (26.2, 83), (25.4, 84), (29, 84),
         (30.4, 82.4), (31.6, 82), (32.4, 84), (34, 84), (35, 82.6), (36.6, 82), (37.2, 84), (39, 84), (40.4, 82.2), (41.6, 82.4), (42, 84),
         (44, 84), (45, 82.2), (46.2, 82), (46.6, 83), (48.2, 83), (49.4, 81.2), (50.4, 81), (50.6, 82), (52, 82), (52.8, 80.2), (54, 80),
         (54.8, 78.6), (55.4, 76), (56.2, 74), (57.4, 72), (58.8, 69.9), (58.2, 69.4), (59, 67), (59.2, 66), (58.4, 65.8), (57, 67.3),
         (56.2, 68.3), (50, 72), (20, 66)]


def cut_out(picture: Image.Image) -> Image.Image:
    """The stone and the grass at its foot, with all that was painted round them cleared. No pixel that stays is changed."""
    fine = 16
    shape = Image.new("L", (picture.width * fine, picture.height * fine))
    for edge in (STONE, GRASS):
        ImageDraw.Draw(shape).polygon([(x * fine, y * fine) for x, y in edge], fill=255)
    shape = shape.resize(picture.size, Image.BOX).point(lambda value: 255 if value >= 128 else 0)
    picture = picture.convert("RGBA")
    kept = ImageChops.multiply(picture.getchannel("A"), shape)
    return Image.composite(picture, Image.new("RGBA", picture.size), kept)


OUT.mkdir(exist_ok=True)
(OUT / "Contents.json").write_text("{\n" + INFO)
for name, source in PICTURES.items():
    folder = OUT / f"{name}.imageset"
    folder.mkdir(exist_ok=True)
    picture = Image.open(ART / f"{source}.png")
    mend = {"fireworks": without_glow, "far": with_one_sun, "stone": cut_out}.get(source)
    picture = mend(picture) if mend else picture
    picture.save(folder / f"{name}.png", optimize=True)
    images = f"""{{
  "images": [
    {{
      "filename": "{name}.png",
      "idiom": "universal",
      "scale": "1x"
    }}
  ],
"""
    (folder / "Contents.json").write_text(images + INFO)
