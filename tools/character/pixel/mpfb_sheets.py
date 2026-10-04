# out: design/reviews/2026-10-04-pixel-traveller-proof-v2/comparison.png
# out: design/reviews/2026-10-04-pixel-traveller-proof-v2/comparison-widget-size.png
# out: design/reviews/2026-10-04-pixel-traveller-proof-v2/ladder.png
# out: design/reviews/2026-10-04-pixel-traveller-proof-v2/pose.png
# out: design/reviews/2026-10-04-pixel-traveller-proof-v2/skills-alone.png
# out: design/reviews/2026-10-04-pixel-traveller-proof-v2/mixed-accounts.png
"""Review sheets for the MakeHuman pixel traveller proof (AD-040).

- comparison.png: approved level 1 | all level 1 | biceps 99 | legs 99 |
  Ollie's account | all 99 | approved level 99, at the approved ladder's
  apparent pixel size (190 px figures enlarged x3 = 570 px, the ladder's
  large figures being 571 px).
- comparison-widget-size.png: the same cases in true pixels, at 150 px
  beside the ladder's own widget row, and at 64 px.
- ladder.png: levels 1/20/40/60/80/99 with every skill at that level, laid
  out on the same canvas and positions as 51-ladder-v3.png.
- pose.png: Ollie's account seated cross-legged, the same body re-posed.
- skills-alone.png: each lifting skill alone at level 99 (every other skill
  at level 1), large and at widget size, to check that a lone top-stage
  muscle still reads as a body.
- mixed-accounts.png: five realistic, unbalanced accounts (MIXED), large and
  at widget size.

    python3 tools/character/pixel/mpfb_sheets.py [--out DIR] [--only NAME]
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import mpfb_body as mb  # noqa: E402
import mpfb_render as R  # noqa: E402
import quantise  # noqa: E402

REPO = HERE.parents[2]
OUT = REPO / "design/reviews/2026-10-04-pixel-traveller-proof-v2"
BG = (20, 15, 11, 255)
TEXT = (226, 205, 170, 255)
LEGS = ("quads", "hamstrings", "glutes", "calves")
ALL = {s: 99 for s in mb.SKILLS}
OLLIE = {
    "biceps": 40,
    "back": 30,
    "chest": 25,
    "shoulders": 25,
    "triceps": 25,
    "forearms": 25,
    "quads": 20,
    "hamstrings": 20,
    "glutes": 20,
    "calves": 20,
}
UPPER = ("chest", "back", "shoulders", "biceps", "triceps", "forearms")
MIXED = (
    ("Ollie's account", OLLIE),
    ("Upper-body lifter", {**{s: 70 for s in UPPER}, **{s: 15 for s in LEGS}}),
    ("Runner legs", {**{s: 10 for s in UPPER}, **{s: 60 for s in LEGS}}),
    (
        "Bench bro",
        {"chest": 80, "shoulders": 80, "triceps": 80, "back": 30, "biceps": 30,
         "forearms": 30, **{s: 20 for s in LEGS}},
    ),
    ("Balanced 50", {s: 50 for s in ("chest", "back", "shoulders", "biceps", "triceps", "forearms",
                                     "quads", "hamstrings", "glutes", "calves")}),
)
CASES = (
    ("All level 1", {}),
    ("Biceps 99 only", {"biceps": 99}),
    ("Legs 99 only", {s: 99 for s in LEGS}),
    ("Ollie's account", OLLIE),
    ("Every skill 99", ALL),
)
LADDER_L1, LADDER_L99 = (0, 80, 262, 680), (1338, 80, 1672, 680)
WIDGET_L1, WIDGET_L99 = (96, 712, 212, 880), (1424, 712, 1580, 880)
# 51-ladder-v3.png layout: label centres, label row, large and widget figure feet.
LADDER_COLUMNS = (159, 431, 692, 953, 1231, 1511)
LADDER_LEVELS = (1, 20, 40, 60, 80, 99)
LARGE_FEET, WIDGET_FEET = 665, 873
LARGE_PX, LARGE_SCALE, WIDGET_PX = 190, 3, 150


def font(size):
    return ImageFont.load_default(size=size)


# Skin light from a Blender EEVEE pass (mpfb_blender_light.py), with the drawn
# muscle heads on top; None renders with the numpy shading alone.
LIGHT_DIR = None
LIGHT_ENGINE = "EEVEE"


def light_key(levels, height, pose):
    import hashlib

    blob = json.dumps([sorted(levels.items()), height, pose, R.SUPERSAMPLE]).encode()
    return hashlib.sha256(blob).hexdigest()[:16]


def requests():
    """Every figure the sheets draw: (levels, height, pose)."""
    out = []
    for _, lv in CASES:
        out += [(lv, LARGE_PX, "standing"), (lv, WIDGET_PX, "standing"), (lv, 64, "standing")]
    for level in LADDER_LEVELS:
        lv = {s: level for s in mb.SKILLS}
        out += [(lv, LARGE_PX, "standing"), (lv, WIDGET_PX, "standing")]
    for pose in ("standing", "seated"):
        out += [(OLLIE, LARGE_PX, pose), (OLLIE, WIDGET_PX, pose)]
    for skill in mb.SKILLS:
        out += [({skill: 99}, LARGE_PX, "standing"), ({skill: 99}, WIDGET_PX, "standing")]
    for _, lv in MIXED:
        out += [(lv, LARGE_PX, "standing"), (lv, WIDGET_PX, "standing")]
    return out


def prepare_lights(light_dir):
    import mpfb_blender_light as B

    light_dir.mkdir(parents=True, exist_ok=True)
    for lv, height, pose in requests():
        key = light_key(lv, height, pose)
        if not (light_dir / f"{key}.npz").exists():
            B.export({key: lv}, light_dir, height, int(height * 1.5), pose)
    B.run_blender(light_dir, LIGHT_ENGINE)


def figure(levels, height, scale=1, pose="standing"):
    """Quantised render, enlarged, cropped to its content; returns (image, x of the body's centre line)."""
    light = None
    if LIGHT_DIR is not None:
        import mpfb_blender_light as B

        light = B.load_light(LIGHT_DIR, light_key(levels, height, pose), LIGHT_ENGINE)
    rgba = quantise.quantise(
        R.render(levels, height, width_px=int(height * 1.5), pose_name=pose, skin_light=light)
    )
    im = Image.fromarray(quantise.enlarge(rgba, scale), "RGBA")
    box = im.getbbox()
    centre = im.width // 2 - box[0]
    return im.crop(box), centre


def sheet(columns, label_size, gap, title=None):
    """columns: (label, image, note); images bottom-aligned."""
    f, small = font(label_size), font(max(10, label_size * 3 // 4))
    top = label_size * 2 + gap + (label_size * 2 if title else 0)
    height = top + max(im.height for _, im, _ in columns) + label_size * 2 + gap
    widths = [max(im.width, label_size * 9) for _, im, _ in columns]
    canvas = Image.new("RGBA", (sum(widths) + gap * (len(columns) + 1), height), BG)
    draw = ImageDraw.Draw(canvas)
    if title:
        draw.text((gap, gap // 2), title, font=f, fill=TEXT)
    x = gap
    bottom = height - label_size * 2 - gap
    for (label, im, note), w in zip(columns, widths):
        draw.text((x + w // 2, top - gap), label, font=f, fill=TEXT, anchor="ms")
        canvas.alpha_composite(im, (x + (w - im.width) // 2, bottom - im.height))
        if note:
            draw.text(
                (x + w // 2, bottom + label_size),
                note,
                font=small,
                fill=TEXT,
                anchor="mm",
            )
        x += w + gap
    return canvas


def comparison(out):
    ladder = Image.open(quantise.LADDER).convert("RGBA")
    large = [("Approved level 1", ladder.crop(LADDER_L1), "target")]
    large += [
        (label, figure(lv, LARGE_PX, LARGE_SCALE)[0], "MakeHuman render")
        for label, lv in CASES
    ]
    large += [("Approved level 99", ladder.crop(LADDER_L99), "target")]
    sheet(large, 22, 24).convert("RGB").save(
        out / "comparison.png", optimize=False, compress_level=9
    )

    widget = [("Approved L1", ladder.crop(WIDGET_L1), "")]
    widget += [(label, figure(lv, WIDGET_PX)[0], "") for label, lv in CASES]
    widget += [("Approved L99", ladder.crop(WIDGET_L99), "")]
    row150 = sheet(
        widget,
        13,
        14,
        "Widget size, true pixels: approved widget row (152 px) and renders (150 px)",
    )
    row64 = sheet(
        [(label, figure(lv, 64)[0], "") for label, lv in CASES],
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
        out / "comparison-widget-size.png", optimize=False, compress_level=9
    )


def ladder_sheet(out):
    ref = Image.open(quantise.LADDER)
    canvas = Image.new("RGBA", ref.size, BG)
    draw = ImageDraw.Draw(canvas)
    f = font(26)
    for x, level in zip(LADDER_COLUMNS, LADDER_LEVELS):
        draw.text((x, 69), f"LEVEL {level}", font=f, fill=TEXT, anchor="ms")
        levels = {s: level for s in mb.SKILLS}
        for px, scale, feet in (
            (LARGE_PX, LARGE_SCALE, LARGE_FEET),
            (WIDGET_PX, 1, WIDGET_FEET),
        ):
            im, centre = figure(levels, px, scale)
            canvas.alpha_composite(im, (x - centre, feet - im.height + 1))
    canvas.convert("RGB").save(out / "ladder.png", optimize=False, compress_level=9)


def pose_sheet(out):
    stand, _ = figure(OLLIE, LARGE_PX, LARGE_SCALE)
    seat, _ = figure(OLLIE, LARGE_PX, LARGE_SCALE, pose="seated")
    small_stand, _ = figure(OLLIE, WIDGET_PX)
    small_seat, _ = figure(OLLIE, WIDGET_PX, pose="seated")
    sheet(
        [
            ("Standing", stand, "rig pose: standing"),
            ("Seated, cross-legged", seat, "same body, rig pose: seated"),
            ("Widget, standing", small_stand, "true pixels"),
            ("Widget, seated", small_seat, "true pixels"),
        ],
        22,
        24,
        "Ollie's account (biceps 40, back 30, chest/shoulders/triceps/forearms 25, legs 20)",
    ).convert("RGB").save(out / "pose.png", optimize=False, compress_level=9)


def skills_alone_sheet(out):
    large = [(skill.capitalize(), figure({skill: 99}, LARGE_PX, 2)[0], "99 alone") for skill in mb.SKILLS]
    top = sheet(large, 18, 16, "Each lifting skill alone at level 99 (the rest at level 1), 190 px enlarged x2")
    small = [(skill.capitalize(), figure({skill: 99}, WIDGET_PX)[0], "") for skill in mb.SKILLS]
    bottom = sheet(small, 13, 14, "The same at widget size, true pixels (150 px)")
    both = Image.new("RGBA", (max(top.width, bottom.width), top.height + bottom.height), BG)
    both.alpha_composite(top, (0, 0))
    both.alpha_composite(bottom, (0, top.height))
    both.convert("RGB").save(out / "skills-alone.png", optimize=False, compress_level=9)


def mixed_accounts_sheet(out):
    def note(lv):
        up = "/".join(str(lv.get(k, 1)) for k in ("chest", "back", "shoulders", "biceps", "triceps", "forearms"))
        return f"upper {up}, legs {lv.get('quads', 1)}"

    large = [(label, figure(lv, LARGE_PX, 2)[0], note(lv)) for label, lv in MIXED]
    top = sheet(large, 18, 16, "Realistic accounts (chest/back/shoulders/biceps/triceps/forearms, legs), 190 px x2")
    small = [(label, figure(lv, WIDGET_PX)[0], "") for label, lv in MIXED]
    bottom = sheet(small, 13, 14, "The same at widget size, true pixels (150 px)")
    both = Image.new("RGBA", (max(top.width, bottom.width), top.height + bottom.height), BG)
    both.alpha_composite(top, (0, 0))
    both.alpha_composite(bottom, (0, top.height))
    both.convert("RGB").save(out / "mixed-accounts.png", optimize=False, compress_level=9)


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out", type=Path, default=OUT)
    p.add_argument("--only", choices=("comparison", "ladder", "pose", "skills-alone", "mixed-accounts"))
    p.add_argument("--light-dir", type=Path, help="scratch folder for the Blender light pass")
    p.add_argument("--numpy-light", action="store_true", help="skip Blender; numpy shading only")
    a = p.parse_args(argv)
    a.out.mkdir(parents=True, exist_ok=True)
    global LIGHT_DIR
    if not a.numpy_light:
        LIGHT_DIR = a.light_dir or Path(
            "/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/ch-pixel-traveller-proof/v2/light-sheets"
        )
        R.SKIN_LIGHT_RELIEF = True
        prepare_lights(LIGHT_DIR)
    for name, fn in (
        ("comparison", comparison),
        ("ladder", ladder_sheet),
        ("pose", pose_sheet),
        ("skills-alone", skills_alone_sheet),
        ("mixed-accounts", mixed_accounts_sheet),
    ):
        if a.only in (None, name):
            fn(a.out)
            print(f"wrote {name} sheet(s) to {a.out}")


if __name__ == "__main__":
    main()
