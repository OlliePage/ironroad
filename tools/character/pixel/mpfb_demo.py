# out: design/reviews/2026-10-04-pixel-traveller-proof-v2/demo/growth.gif
# out: design/reviews/2026-10-04-pixel-traveller-proof-v2/demo/one-muscle.gif
# out: design/reviews/2026-10-04-pixel-traveller-proof-v2/demo/widget.gif
"""Demo animations of the pixel traveller (AD-040), presentation only.

- growth.gif: every lifting skill rising together through the 20 stages,
  labelled with the level at the start of each stage, at the proof's large
  size (190 px figure, enlarged x3).
- one-muscle.gif: from Ollie's account, three sequences in one loop: LEG DAY
  (quads, hamstrings, glutes, calves to 99 and back), ARMS (biceps, triceps,
  forearms), CHEST & BACK (chest, back, shoulders).
- widget.gif: growth.gif at true widget size (150 px figure) in the large
  widget's dark portrait panel.

Same body, renderer and EEVEE light pass as the review sheets; every frame
uses one fixed frame box so the figure never jumps; nearest-neighbour scaling
only; labels in a small built-in pixel font.

    python3 tools/character/pixel/mpfb_demo.py [--light-dir SCRATCH/light-demo]
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import levels as levelmap  # noqa: E402
import mpfb_blender_light as B  # noqa: E402
import mpfb_body as mb  # noqa: E402
import mpfb_render as R  # noqa: E402
import mpfb_sheets as sheets  # noqa: E402
import quantise  # noqa: E402

OUT = sheets.OUT / "demo"
BG = (20, 15, 11)
TEXT = (242, 230, 201)
MUTED = (168, 158, 126)
LARGE_PX, LARGE_SCALE, WIDGET_PX = sheets.LARGE_PX, sheets.LARGE_SCALE, sheets.WIDGET_PX
FRAME_MS, HOLD_MS = 150, 1200
LEGS = ("quads", "hamstrings", "glutes", "calves")
SEQUENCES = (
    ("LEG DAY", LEGS),
    ("ARMS", ("biceps", "triceps", "forearms")),
    ("CHEST & BACK", ("chest", "back", "shoulders")),
)
RISE_FRAMES = 12

# A 5 x 7 pixel font for the labels ('#' is ink).
GLYPHS = {
    "A": ".###.#...##...#######...##...##...#",
    "B": "####.#...##...#####.#...##...#####.",
    "C": ".####.#...#....#....#....#.....####",
    "D": "####.#...##...##...##...##...#####.",
    "E": "######....#....####.#....#....#####",
    "G": ".####.#...#....#.####...##...#.####",
    "H": "#...##...##...#######...##...##...#",
    "K": "#...##..#.#.#..##...#.#..#..#.#...#",
    "L": "#....#....#....#....#....#....#####",
    "M": "#...###.###.#.##...##...##...##...#",
    "R": "####.#...##...#####.#.#..#..#.#...#",
    "T": "#####..#....#....#....#....#....#..",
    "V": "#...##...##...##...##...#.#.#...#..",
    "Y": "#...##...#.#.#...#....#....#....#..",
    "&": ".##..#..#..#.#...#...#.#.##..#.##.#",
    " ": "." * 35,
    "0": ".###.#...##..###.#.###..##...#.###.",
    "1": "..#...##....#....#....#....#...###.",
    "2": ".###.#...#....#...#...#...#...#####",
    "3": "####.....#....#.###.....#....#####.",
    "4": "...#...##..#.#.#..#.#####...#....#.",
    "5": "######....####.....#....##...#.###.",
    "6": ".###.#....#....####.#...##...#.###.",
    "7": "#####....#...#...#...#....#....#...",
    "8": ".###.#...##...#.###.#...##...#.###.",
    "9": ".###.#...##...#.####....#....#.###.",
}
GLYPHS["S"] = ".#####....#.....###.....#....#####."


def text_image(text, colour, scale):
    """Pixel lettering: 5 x 7 glyphs, one pixel between letters, enlarged."""
    w = len(text) * 6 - 1
    im = np.zeros((7, max(w, 1), 4), dtype=np.uint8)
    for i, ch in enumerate(text):
        g = np.array([c == "#" for c in GLYPHS[ch]]).reshape(7, 5)
        im[:, i * 6 : i * 6 + 5][g] = (*colour, 255)
    return quantise.enlarge(im, scale)


def stage_starts():
    return [
        min(lv for lv in range(1, 100) if levelmap.stage(lv) == s) for s in range(1, 21)
    ]


def one_muscle_frames():
    """(label, levels, duration) for the three sequences."""
    frames = []
    base = dict(sheets.OLLIE)
    for label, skills in SEQUENCES:
        ramp = []
        for k in range(RISE_FRAMES):
            f = k / (RISE_FRAMES - 1)
            ramp.append(
                {
                    **base,
                    **{s: int(round(base[s] + f * (99 - base[s]))) for s in skills},
                }
            )
        frames.append((label, base, HOLD_MS // 2))
        frames += [(label, lv, FRAME_MS) for lv in ramp[1:-1]]
        frames.append((label, ramp[-1], HOLD_MS))
        frames += [(label, lv, FRAME_MS) for lv in reversed(ramp[1:-1])]
    frames.append((SEQUENCES[0][0], base, HOLD_MS // 2))
    return frames


def render_figure(levels, height, light_dir):
    light = B.load_light(
        light_dir, sheets.light_key(levels, height, "standing"), sheets.LIGHT_ENGINE
    )
    rgba = quantise.quantise(
        R.render(levels, height, width_px=int(height * 1.5), skin_light=light)
    )
    return rgba


def prepare(requests, light_dir):
    light_dir.mkdir(parents=True, exist_ok=True)
    for lv, height in requests:
        key = sheets.light_key(lv, height, "standing")
        if not (light_dir / f"{key}.npz").exists():
            B.export({key: lv}, light_dir, height, int(height * 1.5), "standing")
    B.run_blender(light_dir, sheets.LIGHT_ENGINE)


def frame_box(images):
    boxes = np.array([Image.fromarray(im).getbbox() for im in images])
    return boxes[:, 0].min(), boxes[:, 1].min(), boxes[:, 2].max(), boxes[:, 3].max()


def compose(figure, box, scale, label, sub=None, pad=24):
    x0, y0, x1, y1 = box
    fig = quantise.enlarge(figure[y0:y1, x0:x1], scale)
    lab = text_image(label, TEXT, 3 if scale > 1 else 1)
    subim = text_image(sub, MUTED, 2 if scale > 1 else 1) if sub else None
    top = pad + lab.shape[0] + (subim.shape[0] + 6 if sub else 0) + pad
    h = top + fig.shape[0] + pad
    w = max(fig.shape[1], lab.shape[1]) + 2 * pad
    canvas = Image.new("RGB", (w, h), BG)
    canvas.paste(
        Image.fromarray(lab), ((w - lab.shape[1]) // 2, pad), Image.fromarray(lab)
    )
    if sub:
        s = Image.fromarray(subim)
        canvas.paste(s, ((w - subim.shape[1]) // 2, pad + lab.shape[0] + 6), s)
    f = Image.fromarray(fig)
    canvas.paste(f, ((w - fig.shape[1]) // 2, top), f)
    return canvas


def widget_frame(figure, box, label):
    """The figure at true size in the large widget's portrait panel."""
    x0, y0, x1, y1 = box
    fig = Image.fromarray(figure[y0:y1, x0:x1])
    panel_w, panel_h = fig.width + 14, fig.height + 14
    outer = 10
    lab = Image.fromarray(text_image(label, MUTED, 1))
    W, H = panel_w + 2 * outer, panel_h + 2 * outer + lab.height + 6
    canvas = Image.new("RGB", (W, H), BG)
    stone = Image.new("RGBA", (panel_w, panel_h), (0, 0, 0, 0))
    from PIL import ImageDraw

    d = ImageDraw.Draw(stone)
    d.rounded_rectangle(
        (0, 0, panel_w - 1, panel_h - 1),
        radius=6,
        fill=(14, 11, 9),
        outline=(0x51, 0x45, 0x36),
    )
    d.rounded_rectangle(
        (1, 1, panel_w - 2, panel_h - 2), radius=5, outline=(0x2E, 0x27, 0x1E)
    )
    canvas.paste(stone, (outer, outer), stone)
    canvas.paste(fig, (outer + 7, outer + 7), fig)
    canvas.paste(lab, ((W - lab.width) // 2, outer + panel_h + 4), lab)
    return canvas


def save_gif(frames, durations, path):
    pal = frames[0].quantize(
        colors=64, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE
    )
    out = [f.quantize(palette=pal, dither=Image.Dither.NONE) for f in frames]
    out[0].save(
        path,
        save_all=True,
        append_images=out[1:],
        duration=durations,
        loop=0,
        optimize=False,
        disposal=1,
    )
    return path.stat().st_size


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out", type=Path, default=OUT)
    p.add_argument(
        "--light-dir",
        type=Path,
        default=Path(
            "/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/ch-pixel-traveller-proof/v2/light-demo"
        ),
    )
    a = p.parse_args(argv)
    a.out.mkdir(parents=True, exist_ok=True)
    R.SKIN_LIGHT_RELIEF = True

    starts = stage_starts()
    growth = [{s: lv for s in mb.SKILLS} for lv in starts]
    muscle = one_muscle_frames()
    requests = [(lv, LARGE_PX) for lv in growth] + [(lv, WIDGET_PX) for lv in growth]
    requests += [(lv, LARGE_PX) for _, lv, _ in muscle]
    prepare(requests, a.light_dir)

    # growth.gif and widget.gif
    big = [render_figure(lv, LARGE_PX, a.light_dir) for lv in growth]
    small = [render_figure(lv, WIDGET_PX, a.light_dir) for lv in growth]
    box_big, box_small = frame_box(big), frame_box(small)
    durations = [
        HOLD_MS if i in (0, len(starts) - 1) else FRAME_MS for i in range(len(starts))
    ]
    frames = [
        compose(im, box_big, LARGE_SCALE, f"LEVEL {lv}") for im, lv in zip(big, starts)
    ]
    size = save_gif(frames, durations, a.out / "growth.gif")
    print(f"growth.gif {len(frames)} frames, {size / 1e6:.2f} MB")
    frames = [
        widget_frame(im, box_small, f"LEVEL {lv}") for im, lv in zip(small, starts)
    ]
    size = save_gif(frames, durations, a.out / "widget.gif")
    print(f"widget.gif {len(frames)} frames, {size / 1e6:.2f} MB")

    # one-muscle.gif
    imgs = [render_figure(lv, LARGE_PX, a.light_dir) for _, lv, _ in muscle]
    box = frame_box(imgs)
    frames = []
    for (label, lv, _), im in zip(muscle, imgs):
        trained = dict(SEQUENCES)[label]
        sub = f"LEVEL {lv[trained[0]]}"
        frames.append(compose(im, box, LARGE_SCALE, label, sub))
    size = save_gif(frames, [d for _, _, d in muscle], a.out / "one-muscle.gif")
    print(f"one-muscle.gif {len(frames)} frames, {size / 1e6:.2f} MB")


if __name__ == "__main__":
    main()
