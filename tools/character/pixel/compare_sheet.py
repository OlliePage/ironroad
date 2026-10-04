# out: design/reviews/2026-10-04-pixel-traveller-proof/comparison.png
# out: design/reviews/2026-10-04-pixel-traveller-proof/comparison-widget-size.png
"""The pixel traveller proof's comparison sheets (AD-040).

Five renders of the proof body between the approved ladder's level 1 and
level 99 (`51-ladder-v3.png`):

1. every muscle at level 1;
2. biceps 99 alone;
3. the four leg muscles 99 alone;
4. biceps 40, legs 20 (Ollie's approximate account; back 30 has no
   control yet, so the back stays at its level-1 base);
5. every available control (biceps and the four legs) at 99.

`comparison.png` renders them at 143 px native height enlarged x4, the
approved ladder's own apparent pixel size (its large figures are 571 px
tall). `comparison-widget-size.png` shows them at true pixel size: 150 px,
beside the ladder's widget row (153 px), and 64 px.

    PYTHONPATH=tools/character python3 tools/character/pixel/compare_sheet.py
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import quantise  # noqa: E402
import render_pixel  # noqa: E402

REPO = HERE.parents[2]
OUT = REPO / "design/reviews/2026-10-04-pixel-traveller-proof"
BG = (20, 15, 11, 255)
TEXT = (226, 205, 170, 255)
LEGS = ("quads", "hamstrings", "glutes", "calves")
CASES = (
    ("All level 1", {}),
    ("Biceps 99 only", {"biceps": 99}),
    ("Legs 99 only", {s: 99 for s in LEGS}),
    ("Biceps 40, legs 20", {"biceps": 40, **{s: 20 for s in LEGS}}),
    ("Every control 99", {"biceps": 99, **{s: 99 for s in LEGS}}),
)
# Crops of the approved ladder (x0, y0, x1, y1): large figures, then the widget row.
LADDER_L1, LADDER_L99 = (0, 80, 262, 680), (1338, 80, 1672, 680)
WIDGET_L1, WIDGET_L99 = (96, 712, 212, 880), (1424, 712, 1580, 880)


def font(size):
    return ImageFont.load_default(size=size)


def render_case(levels, height, scale):
    rgba = quantise.quantise(render_pixel.render(levels, height))
    return Image.fromarray(quantise.enlarge(rgba, scale), "RGBA")


def sheet(columns, label_size, gap, title=None):
    """columns: list of (label, image, note); images are bottom-aligned."""
    f, small = font(label_size), font(max(10, label_size * 3 // 4))
    top = label_size * 2 + gap + (label_size * 2 if title else 0)
    height = top + max(im.height for _, im, _ in columns) + label_size * 2 + gap
    width = sum(max(im.width, label_size * 9) for _, im, _ in columns) + gap * (
        len(columns) + 1
    )
    canvas = Image.new("RGBA", (width, height), BG)
    draw = ImageDraw.Draw(canvas)
    if title:
        draw.text((gap, gap // 2), title, font=f, fill=TEXT)
    x = gap
    body_bottom = height - label_size * 2 - gap
    for label, im, note in columns:
        w = max(im.width, label_size * 9)
        draw.text((x + w // 2, top - gap), label, font=f, fill=TEXT, anchor="ms")
        canvas.alpha_composite(im, (x + (w - im.width) // 2, body_bottom - im.height))
        if note:
            draw.text(
                (x + w // 2, body_bottom + label_size),
                note,
                font=small,
                fill=TEXT,
                anchor="mm",
            )
        x += w + gap
    return canvas


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=OUT)
    args = parser.parse_args(argv)
    args.out.mkdir(parents=True, exist_ok=True)
    ladder = Image.open(quantise.LADDER).convert("RGBA")

    large = [("Approved level 1", ladder.crop(LADDER_L1), "target")]
    large += [
        (label, render_case(levels, 143, 4), "proof render") for label, levels in CASES
    ]
    large += [("Approved level 99", ladder.crop(LADDER_L99), "target")]
    sheet(large, 22, 24).convert("RGB").save(
        args.out / "comparison.png", optimize=False, compress_level=9
    )

    widget = [("Approved L1", ladder.crop(WIDGET_L1), "")]
    widget += [(label, render_case(levels, 150, 1), "") for label, levels in CASES]
    widget += [("Approved L99", ladder.crop(WIDGET_L99), "")]
    row150 = sheet(
        widget,
        13,
        14,
        "Widget size, true pixels: approved widget row (153 px) and proof renders (150 px)",
    )
    row64 = sheet(
        [(label, render_case(levels, 64, 1), "") for label, levels in CASES],
        13,
        14,
        "64 px figures, true pixels",
    )
    both = Image.new(
        "RGBA", (max(row150.width, row64.width), row150.height + row64.height), BG
    )
    both.alpha_composite(row150, (0, 0))
    both.alpha_composite(row64, (0, row150.height))
    both.convert("RGB").save(
        args.out / "comparison-widget-size.png", optimize=False, compress_level=9
    )
    print(
        f"wrote {args.out / 'comparison.png'} and {args.out / 'comparison-widget-size.png'}"
    )


if __name__ == "__main__":
    main()
