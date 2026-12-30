"""Puts the run scene's and the medals' pictures into the app, from the approved ones.

    python3 tools/art/train_run_assets.py [--scenery-only]

Needs Pillow. It is not part of the test gate. Run train_medals.py first when a medal or the steps change,
and train_walk_strip.py when the walk does.
"""
import argparse
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
ART, OUT = ROOT / "design/concepts/train/art", ROOT / "app/sources/Shared/TrainRunAssets.xcassets"
PICTURES = {
    "TrainRunFar": "far", "TrainRunGround": "ground", "TrainRunPaused": "run-paused", "TrainRunStride": "stride",
    "TrainRunFireworks": "fireworks", "TrainRunStone": "stone", "TrainMedalGold": "medal-gold", "TrainMedalSilver": "medal-silver",
    "TrainMedalBronze": "medal-bronze", "TrainCoinGold": "coin-gold", "TrainCoinSilver": "coin-silver",
    "TrainCoinBronze": "coin-bronze", "TrainMedalSteps": "steps", "TrainRowStroke": "rower", "TrainRowRiver": "river", "TrainRideTurn": "cyclist",
    "TrainWalkStride": "walker",
}
# Width and height in the scene, then pixels per unit. Phone and Watch both draw
# in explicit rectangles, so the catalogue holds one universal image at full size.
SCENERY = {
    "far": (536, 180, 4),
    "ground": (268, 66, 6),
    "river": (268, 80, 6),
    "stone": (60, 84, 6),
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


def check_scenery(source: str, picture: Image.Image) -> None:
    width, height, scale = SCENERY[source]
    if picture.size != (width * scale, height * scale):
        raise ValueError(f"{source}.png must be {width * scale} by {height * scale} for the {width} by {height} frame")
    if source == "stone" and picture.convert("RGBA").getchannel("A").getextrema() != (0, 255):
        raise ValueError("stone.png needs an opaque milestone on a transparent background")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--scenery-only", action="store_true", help="Only replace the hills, road, river and milestone")
    args = parser.parse_args()
    for source in SCENERY:
        with Image.open(ART / f"{source}.png") as picture:
            check_scenery(source, picture)

    OUT.mkdir(exist_ok=True)
    (OUT / "Contents.json").write_text("{\n" + INFO)
    for name, source in PICTURES.items():
        if args.scenery_only and source not in SCENERY:
            continue
        folder = OUT / f"{name}.imageset"
        folder.mkdir(exist_ok=True)
        with Image.open(ART / f"{source}.png") as picture:
            image = without_glow(picture) if source == "fireworks" else picture
            image.save(folder / f"{name}.png", optimize=True)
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


if __name__ == "__main__":
    main()
