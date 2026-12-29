"""Draws the bench press of the welcome's "Lift. Level up.": five drawings that take the bar from straight arms to the chest.

    uv run --with pillow python tools/art/first_run_bench_lift.py

No picture is generated. The man, the bench and the bar are cut from the full drawing of the approved bench press, which
is also the first position. His arms hang on joints; what they hid of his ribs and far shoulder is filled in his own
colours. Each is brought to 64 pixels by the steps of clean_exercise_picture.py, with the approved picture's own bounds,
so that nothing but the arms and the bar moves. Ollie approved the drawings on 29 December 2026.
"""
from math import hypot
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "design/concepts/records/exercises/bench-press-barbell-control-v3.png"
APPROVED = ROOT / "app/sources/Shared/ExercisePictures.xcassets/ExerciseBenchPressBarbell.imageset/ExerciseBenchPressBarbell.png"
OUT = ROOT / "app/sources/iOS/TrainAssets.xcassets"
CONTENTS = '{\n  "images": [\n    {\n      "filename": "%s.png",\n      "idiom": "universal",\n      "scale": "1x"\n    }\n  ],\n' \
           '  "info": {\n    "author": "xcode",\n    "version": 1\n  }\n}\n'
TAN, SHADE, EDGE = (248, 176, 96, 255), (214, 142, 66, 255), (52, 28, 8, 255)
STEPS, DROP = 5, 288
# Where each elbow is with the arms straight, half way down, and with the bar on the chest.
NEAR_ELBOW = (690, 470), (640, 622), (640, 728)
FAR_ELBOW = (935, 450), (974, 590), (985, 680)
NEAR_WRIST, FAR_WRIST, NEAR_SHOULDER, FAR_SHOULDER = (663, 290), (945, 300), (790, 668), (938, 618)

Point = tuple[float, float]


def cleared() -> Image.Image:
    """The full drawing without its black ground, still in its own place."""
    full = Image.open(SOURCE).convert("RGBA")
    width, height = full.size
    pixels = full.load()
    seen = bytearray(width * height)

    def is_dark(x: int, y: int) -> bool:
        return max(pixels[x, y][:3]) < 22

    for start_y in range(height):
        for start_x in range(width):
            if seen[start_y * width + start_x] or not is_dark(start_x, start_y):
                continue
            seen[start_y * width + start_x] = 1
            field = [(start_x, start_y)]
            for x, y in field:
                for a, b in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                    if 0 <= a < width and 0 <= b < height and not seen[b * width + a] and is_dark(a, b):
                        seen[b * width + a] = 1
                        field.append((a, b))
            if len(field) >= 400:
                for place in field:
                    pixels[place] = (0, 0, 0, 0)
    return full


CLEAR = cleared()
BOUNDS = CLEAR.getbbox()


def box(left: int, top: int, right: int, bottom: int) -> list[Point]:
    return [(left, top), (right, top), (right, bottom), (left, bottom)]


def cut(outline: list[Point]) -> Image.Image:
    mask, out = Image.new("L", CLEAR.size), Image.new("RGBA", CLEAR.size)
    ImageDraw.Draw(mask).polygon(outline, fill=255)
    out.paste(CLEAR, (0, 0), ImageChops.multiply(mask, CLEAR.split()[3]))
    return out


def without(picture: Image.Image, *outlines: list[Point]) -> Image.Image:
    mask, out = Image.new("L", picture.size, 255), picture.copy()
    for outline in outlines:
        ImageDraw.Draw(mask).polygon(outline, fill=0)
    out.putalpha(ImageChops.multiply(picture.split()[3], mask))
    return out


def stack(*layers: Image.Image) -> Image.Image:
    """The first is furthest away."""
    out = Image.new("RGBA", CLEAR.size)
    for layer in layers:
        out.alpha_composite(layer)
    return out


def lowered(picture: Image.Image, by: int) -> Image.Image:
    out = Image.new("RGBA", picture.size)
    out.paste(picture, (0, by))
    return out


def limb(piece: Image.Image, start: Point, end: Point, new_start: Point, new_end: Point) -> Image.Image:
    """The piece whose bone runs from `start` to `end`, laid along the new bone: as wide as it was, and as long as that."""
    ux, uy, vx, vy = end[0] - start[0], end[1] - start[1], new_end[0] - new_start[0], new_end[1] - new_start[1]
    was, now = hypot(ux, uy), hypot(vx, vy)
    ux, uy, vx, vy, k = ux / was, uy / was, vx / now, vy / now, was / now
    a, b, d, e = k * vx * ux + vy * uy, k * vy * ux - vx * uy, k * vx * uy - vy * ux, k * vy * uy + vx * ux
    across, down = start[0] - a * new_start[0] - b * new_start[1], start[1] - d * new_start[0] - e * new_start[1]
    return piece.transform(piece.size, Image.AFFINE, (a, b, across, d, e, down), Image.NEAREST)


def lined(piece: Image.Image, width: int) -> Image.Image:
    """A dark line all the way round, as every limb has. A cut one has lost it at its ends."""
    out = Image.new("RGBA", piece.size)
    out.paste(Image.new("RGBA", piece.size, EDGE), (0, 0), piece.split()[3].filter(ImageFilter.MaxFilter(2 * width + 1)))
    out.alpha_composite(piece)
    return out


def elbow(centre: Point, radius: int) -> Image.Image:
    out = Image.new("RGBA", CLEAR.size)
    ImageDraw.Draw(out).ellipse((centre[0] - radius, centre[1] - radius, centre[0] + radius, centre[1] + radius), fill=TAN)
    return out


NEAR_HAND = cut(box(612, 212, 712, 296))
BAR = without(stack(cut(box(195, 70, 612, 412)), cut(box(612, 212, 1000, 284)), cut(box(896, 232, 1000, 306)), NEAR_HAND,
                    cut(box(1000, 140, 1240, 425))), box(612, 296, 1000, 430))
NEAR_UPPER = cut([(645, 452), (742, 452), (778, 580), (812, 640), (800, 700), (735, 715), (700, 668), (655, 600)])
FAR_UPPER = cut([(880, 440), (1000, 440), (1000, 600), (975, 630), (900, 610), (880, 600)])
# The forearms stop above the triceps, so none of its red comes along.
NEAR_FOREARM = cut([(620, 282), (715, 282), (740, 462), (700, 478), (640, 464)])
FAR_FOREARM = cut([(885, 296), (1000, 296), (1000, 452), (885, 452)])


def body() -> Image.Image:
    """The man on his bench without his arms."""
    out = without(CLEAR, box(195, 70, 612, 412), box(612, 60, 1250, 425), [(618, 400), (800, 400), (785, 592), (618, 592)],
                  [(860, 400), (1010, 400), (1000, 596), (975, 572), (880, 590)])
    draw = ImageDraw.Draw(out)
    # The ribs that the raised arm hid.
    draw.polygon([(652, 594), (780, 584), (800, 612), (816, 640), (828, 680), (820, 740), (735, 745), (690, 650), (652, 618)], fill=TAN)
    draw.line([(700, 650), (725, 700), (765, 745)], fill=SHADE, width=10)
    draw.line([(600, 604), (660, 596), (720, 590), (790, 586)], fill=EDGE, width=11)
    # The far shoulder, round, where the raised arm grew out of it.
    draw.ellipse((888, 572, 986, 668), fill=EDGE)
    draw.ellipse((898, 582, 976, 668), fill=TAN)
    out.alpha_composite(cut([(800, 560), (893, 592), (985, 655), (985, 800), (800, 800)]))
    out.alpha_composite(cut([(972, 600), (1160, 590), (1160, 790), (972, 790)]))
    return out


BODY = body()


def between(points: tuple[Point, Point, Point], at: float) -> Point:
    """A curve through the three, from the first at 0 to the last at 1."""
    first, middle, last = (1 - at) * (1 - 2 * at), 4 * at * (1 - at), at * (2 * at - 1)
    x, y = (first * points[0][axis] + middle * points[1][axis] + last * points[2][axis] for axis in (0, 1))
    return x, y


def position(at: float) -> Image.Image:
    """The bar `at` of its way down."""
    drop, near, far = round(DROP * at), between(NEAR_ELBOW, at), between(FAR_ELBOW, at)
    near_hand, far_hand = (NEAR_WRIST[0], NEAR_WRIST[1] + drop), (FAR_WRIST[0], FAR_WRIST[1] + drop)
    far_arm = lined(stack(limb(FAR_UPPER, (935, 450), (940, 600), far, FAR_SHOULDER), elbow(far, 26),
                          limb(FAR_FOREARM, (945, 300), (935, 440), far_hand, far)), 3)
    upper = limb(NEAR_UPPER, (690, 470), (772, 660), near, NEAR_SHOULDER)
    forearm = stack(elbow(near, 30), limb(NEAR_FOREARM, (663, 290), (690, 470), near_hand, near))
    # The upper arm is lined where it leaves the ribs, and not across the shoulder that it grows out of.
    upper_line = without(lined(upper, 5), box(NEAR_SHOULDER[0] - 40, 0, 1254, 1254))
    bar = lowered(BAR, drop)
    return stack(without(bar, box(0, 0, 1000, 1254)), far_arm, BODY, without(bar, box(1000, 0, 1254, 1254)), upper_line, upper,
                 lined(forearm, 5), lowered(NEAR_HAND, drop))


def small(picture: Image.Image) -> Image.Image:
    drawn = picture.crop(BOUNDS)
    side = max(drawn.size)
    square = Image.new("RGBA", (side, side))
    square.paste(drawn, ((side - drawn.width) // 2, (side - drawn.height) // 2))
    out = square.resize((64, 64), Image.BOX)
    out.putalpha(out.split()[3].point(lambda alpha: 255 if alpha > 110 else 0))
    return out


def main() -> None:
    if small(CLEAR).tobytes() != Image.open(APPROVED).convert("RGBA").tobytes():
        raise SystemExit("The full drawing is no longer the one that the app's bench press was made from.")
    for step in range(1, STEPS + 1):
        name = f"FirstRunBenchLift{step}"
        folder = OUT / f"{name}.imageset"
        folder.mkdir(exist_ok=True)
        small(position(step / STEPS)).save(folder / f"{name}.png", optimize=True)
        (folder / "Contents.json").write_text(CONTENTS % name)


if __name__ == "__main__":
    main()
