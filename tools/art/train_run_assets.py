"""Puts the run scene's and the medals' pictures into the app, from the approved ones.

    python3 tools/art/train_run_assets.py

Needs Pillow. It is not part of the test gate. Run train_medals.py first when a medal or the steps change.
"""
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
ART, OUT = ROOT / "design/concepts/train/art", ROOT / "Apps/Shared/TrainRunAssets.xcassets"
PICTURES = {
    "TrainRunFar": "far", "TrainRunGround": "ground", "TrainRunPaused": "run-paused", "TrainRunStride": "stride",
    "TrainRunFireworks": "fireworks", "TrainRunStone": "stone", "TrainMedalGold": "medal-gold", "TrainMedalSilver": "medal-silver",
    "TrainMedalBronze": "medal-bronze", "TrainCoinGold": "coin-gold", "TrainCoinSilver": "coin-silver",
    "TrainCoinBronze": "coin-bronze", "TrainMedalSteps": "steps", "TrainRowStroke": "rower", "TrainRowRiver": "river", "TrainRideTurn": "cyclist",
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


OUT.mkdir(exist_ok=True)
(OUT / "Contents.json").write_text("{\n" + INFO)
for name, source in PICTURES.items():
    folder = OUT / f"{name}.imageset"
    folder.mkdir(exist_ok=True)
    picture = Image.open(ART / f"{source}.png")
    picture = without_glow(picture) if source == "fireworks" else with_one_sun(picture) if source == "far" else picture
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
