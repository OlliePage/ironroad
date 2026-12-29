"""The figure with its arms in the air, for a ghost that has won. Made from the approved standing figure's own pixels.

    python3 tools/art/train_ghost_cheer.py

Needs Pillow. It is not part of the test gate. Its feet stand where the standing figure's do; the picture is 12 pixels taller, for the arms.
"""
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "design/concepts/train/art/run-paused.png"
OUT = ROOT / "app/sources/Shared/TrainRunAssets.xcassets/TrainGhostCheer.imageset"
WIDTH, HEIGHT, OVER = 72, 56, 12
EDGE, SHADE, SKIN = (112, 68, 26, 255), (204, 134, 56, 255), (244, 170, 80, 255)
CONTENTS = """{
  "images": [
    {
      "filename": "TrainGhostCheer.png",
      "idiom": "universal",
      "scale": "1x"
    }
  ],
  "info": {
    "author": "xcode",
    "version": 1
  }
}
"""


def body(figure: Image.Image) -> Image.Image:
    """Without the arm it holds and the one that holds it."""
    out = Image.new("RGBA", (WIDTH, HEIGHT + OVER))
    out.paste(figure, (0, OVER))
    for y in range(8, 21):
        for x in range(33, 54):
            out.putpixel((x, y + OVER), (0, 0, 0, 0))
    # The side of the chest that the arm had covered: a shoulder, and then the ribs going in to the waist.
    for y in range(10, 21):
        edge = 35 if y < 14 else 34 if y < 18 else 33
        for x in range(33, edge):
            out.putpixel((x, y + OVER), SKIN if y < 14 else SHADE)
        if y >= 13:
            out.putpixel((edge, y + OVER), EDGE)
    return out


def limb(figure: Image.Image, lean: float) -> Image.Image:
    """An arm going up from the shoulder, `lean` pixels further out with each row: the one it stretched, stood on end."""
    fist = figure.crop((37, 8, 50, 15)).rotate(90, expand=True)
    upper = figure.crop((34, 12, 38, 21)).resize((5, 9), Image.NEAREST)
    height = fist.height + 8
    straight, out = Image.new("RGBA", (8, height)), Image.new("RGBA", (26, height))
    straight.alpha_composite(upper, (1, height - upper.height))
    straight.alpha_composite(fist, (0, 0))
    for y in range(height):
        out.alpha_composite(straight.crop((0, y, 8, y + 1)), (9 + round((height - 1 - y) * lean), y))
    return out


def cheering(figure: Image.Image, lean: float, lower: int) -> Image.Image:
    right = limb(figure, lean)
    left = right.transpose(Image.FLIP_LEFT_RIGHT)
    out, top = Image.new("RGBA", (WIDTH, HEIGHT + OVER)), OVER + 14 - right.height + lower
    out.alpha_composite(left, (9, top))
    out.alpha_composite(right, (22, top))
    out.alpha_composite(body(figure))
    return out


def main() -> None:
    figure = Image.open(SOURCE).convert("RGBA")
    assert figure.size == (WIDTH, HEIGHT), figure.size
    strip = Image.new("RGBA", (2 * WIDTH, HEIGHT + OVER))
    strip.paste(cheering(figure, 0.25, 0), (0, 0))
    strip.paste(cheering(figure, 0.45, 1), (WIDTH, 0))
    OUT.mkdir(exist_ok=True)
    strip.save(OUT / "TrainGhostCheer.png", optimize=True)
    (OUT / "Contents.json").write_text(CONTENTS)


if __name__ == "__main__":
    main()
