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


OUT.mkdir(exist_ok=True)
(OUT / "Contents.json").write_text("{\n" + INFO)
for name, source in PICTURES.items():
    folder = OUT / f"{name}.imageset"
    folder.mkdir(exist_ok=True)
    picture = Image.open(ART / f"{source}.png")
    (without_glow(picture) if source == "fireworks" else picture).save(folder / f"{name}.png", optimize=True)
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
