"""The figure with its arms hanging, for whoever has lost a race. Made from the approved figure of the Smith machine shrug,
with the machine, the bar and the red of the worked muscle taken away.

    python3 tools/art/train_ghost_beaten.py

Needs Pillow. It is not part of the test gate. Two drawings, as large as the standing figure's and with their feet
where its feet are: at ease for a race that nobody won, and beaten, with the head down.
"""
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "app/sources/Shared/ExercisePictures.xcassets/ExerciseShrugSmithMachine.imageset/ExerciseShrugSmithMachine.png"
OUT = ROOT / "app/sources/Shared/TrainRunAssets.xcassets/TrainGhostBeaten.imageset"
WIDTH, HEIGHT = 72, 56
# From the shrug's picture to this one: its soles are on row 59, and the standing figure's on row 54.
LEFT, UP = 3, 5
EDGE, SHADE, SKIN = (74, 40, 16), (160, 100, 46), (240, 165, 88)
CONTENTS = """{
  "images": [
    {
      "filename": "TrainGhostBeaten.png",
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


def alone(picture: Image.Image) -> Image.Image:
    """The figure without the machine it stands in."""
    out = Image.new("RGBA", picture.size)
    for y in range(6, 60):
        first, last = (24, 42) if y < 40 else (26, 41)
        for x in range(first, last + 1):
            red, green, blue, alpha = picture.getpixel((x, y))
            if alpha < 128:
                continue
            if 36 <= y <= 37 and 29 <= x <= 38:
                # The bar lies across the shorts.
                red, green, blue, _ = picture.getpixel((x, 35 if y == 36 else 38))
            elif 12 <= y <= 16 and red > 90 and red > 1.6 * green:
                # The muscle that the shrug works is drawn in red.
                shade = min(1, red / 235)
                red, green, blue = SHADE if red < 150 else tuple(round(part * shade) for part in SKIN)
            elif 36 <= y <= 37 and x in (first, last):
                # Where the bar went into the hands.
                red, green, blue = EDGE
            out.putpixel((x, y), (red, green, blue, 255))
    return out


def placed(figure: Image.Image) -> Image.Image:
    out = Image.new("RGBA", (WIDTH, HEIGHT))
    out.alpha_composite(figure, (0, 0), (LEFT, UP))
    return out


def beaten(figure: Image.Image) -> Image.Image:
    """The head hangs forward and the shoulders with it: the face goes down further than the back of the head."""
    head, out = figure.crop((28, 6, 38, 14)), figure.copy()
    for y in range(6, 14):
        for x in range(27, 39):
            out.putpixel((x, y), (0, 0, 0, 0))
    for x in range(head.width):
        out.alpha_composite(head.crop((x, 0, x + 1, head.height)), (28 + x + 1, 6 + (2 if x < 6 else 3)))
    return out


def main() -> None:
    figure = alone(Image.open(SOURCE).convert("RGBA"))
    strip = Image.new("RGBA", (2 * WIDTH, HEIGHT))
    strip.paste(placed(figure), (0, 0))
    strip.paste(placed(beaten(figure)), (WIDTH, 0))
    OUT.mkdir(exist_ok=True)
    strip.save(OUT / "TrainGhostBeaten.png", optimize=True)
    (OUT / "Contents.json").write_text(CONTENTS)


if __name__ == "__main__":
    main()
