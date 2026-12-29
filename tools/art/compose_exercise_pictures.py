"""Composes exercise pictures from drawings Ollie has already approved, pixel for pixel. No picture is generated.

    uv run --with pillow python tools/art/compose_exercise_pictures.py <a folder>

Each is an approved man with approved equipment, or the top of one with the legs of another. Where two men were drawn
to different sizes, the full drawing of one is brought to 64 pixels again at the other's size, as every picture was.
"""
import sys
from collections import deque
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
ART, DESIGN = ROOT / "Apps/Shared/ExercisePictures.xcassets", ROOT / "design"


def art(name):
    return Image.open(ART / f"Exercise{name}.imageset/Exercise{name}.png").convert("RGBA")


def empty():
    return Image.new("RGBA", (64, 64))


def drawn_again(path, side):
    """A full drawing brought down to another size than 64, by the steps of clean_exercise_picture.py. That file stays
    as it is, because the records of the approved pictures name its checksum."""
    full = Image.open(DESIGN / path).convert("RGBA")
    (width, height), pixels = full.size, full.load()
    seen = set()
    for start in ((x, y) for y in range(height) for x in range(width)):
        if start in seen or max(pixels[start][:3]) >= 22:
            continue
        ground, waiting = [], deque([start])
        seen.add(start)
        while waiting:
            x, y = waiting.popleft()
            ground.append((x, y))
            for near in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                if 0 <= near[0] < width and 0 <= near[1] < height and near not in seen and max(pixels[near][:3]) < 22:
                    seen.add(near)
                    waiting.append(near)
        if len(ground) >= 400:
            for place in ground:
                pixels[place] = (0, 0, 0, 0)
    full = full.crop(full.getbbox())
    longest = max(full.size)
    square = Image.new("RGBA", (longest, longest))
    square.paste(full, ((longest - full.width) // 2, (longest - full.height) // 2))
    small = square.resize((side, side), Image.BOX)
    small.putalpha(small.split()[3].point(lambda alpha: 255 if alpha > 110 else 0))
    return small


def is_metal(pixel):
    red, _, blue, alpha = pixel
    return alpha > 0 and red - blue < 14


def part(picture, box, keep=lambda pixel: True):
    """The pixels of one box, left where they are, on an empty picture."""
    out, source, target = empty(), picture.load(), None
    target = out.load()
    for y in range(box[1], box[3]):
        for x in range(box[0], box[2]):
            if source[x, y][3] and keep(source[x, y]):
                target[x, y] = source[x, y]
    return out


def without(picture, *boxes, only=lambda pixel: True):
    out = picture.copy()
    pixels = out.load()
    for left, top, right, bottom in boxes:
        for y in range(top, bottom):
            for x in range(left, right):
                if only(pixels[x, y]):
                    pixels[x, y] = (0, 0, 0, 0)
    return out


def moved(picture, dx=0, dy=0):
    out = empty()
    out.paste(picture, (dx, dy))
    return out


def stack(*layers):
    """The first is furthest away."""
    out = empty()
    for layer in layers:
        out.alpha_composite(layer)
    return out


def centred(picture):
    left, top, right, bottom = picture.getbbox()
    return moved(picture, (64 - right - left) // 2, (64 - bottom - top) // 2)


def smith(beam=True):
    """The frame of the approved Smith machine shrug, without its bar, plates or man."""
    source = art("ShrugSmithMachine")
    frame = stack(part(source, (9, 0, 24, 64), is_metal), part(source, (42, 0, 57, 64), is_metal))
    if beam:
        frame = stack(part(source, (13, 0, 52, 5), is_metal), frame)
    pixels = frame.load()
    for y in range(26, 47):  # the bar and its plates cross the rails here: the rail above goes on through
        for x in range(64):
            pixels[x, y] = pixels[x, y - 20] if 13 <= x <= 17 or 46 <= x <= 49 else (0, 0, 0, 0)
    for y in range(5, 54):
        for x in [*range(0, 13), *range(18, 46), *range(50, 64)]:
            pixels[x, y] = (0, 0, 0, 0)
    return frame


def painted(picture, colours):
    out = picture.copy()
    for place, colour in colours.items():
        out.putpixel(place, (*colour, 255))
    return out


OUTLINE, HANDLE, SHADE = (48, 24, 10), (132, 134, 136), (62, 64, 66)
SKIN, SHADED_SKIN, RED, DEEP_RED = (239, 169, 90), (190, 122, 60), (238, 60, 46), (200, 40, 34)


def squat_smith():
    return stack(smith(), moved(art("SquatBarbell"), 0, 4))


def squat_bodyweight():
    man = without(art("ZercherSquat"), (0, 18, 16, 38), (48, 18, 64, 37))
    man = without(man, (15, 26, 24, 30), (41, 26, 50, 30), only=is_metal)
    for y in range(24, 32):  # the bar ran through the crook of both arms
        for x in range(28, 40):
            if is_metal(man.getpixel((x, y))):
                man.putpixel((x, y), (*OUTLINE, 255))
    return centred(painted(man, {(41, 27): OUTLINE, (41, 28): OUTLINE}))


def overhead_smith():
    frame = without(smith(beam=False), (18, 0, 46, 5))
    return stack(frame, art("OverheadPressBarbell"))


def bench_dumbbell():
    man = without(art("BenchPressBarbell"), (0, 0, 64, 22), only=is_metal)
    held = art("OverheadPressDumbbell")
    near, far = part(held, (17, 0, 32, 9), is_metal), part(held, (33, 0, 48, 10), is_metal)
    handles = {(x, y): HANDLE if y == 11 else SHADE for x in (35, 36, 46, 50) for y in (11, 12)}
    return stack(moved(far, 8, 7), moved(near, 9, 7), painted(empty(), handles), man)


def shrug_barbell():
    man = without(part(art("ShrugSmithMachine"), (24, 5, 43, 61)), (24, 35, 25, 38), (41, 52, 43, 61), only=is_metal)
    lift = art("CleanPull")
    bar = stack(part(lift, (3, 26, 22, 43), is_metal), part(lift, (44, 26, 62, 43), is_metal))
    for x in range(17, 48):
        for y in (33, 34):
            bar.putpixel((x, y), lift.getpixel((19, y)))
    return centred(stack(moved(bar, 0, 3), man))


def squat_dumbbell():
    man = art("HackSquat")
    man = without(man, (0, 36, 20, 56), (50, 36, 64, 56), (23, 44, 31, 48), (39, 44, 43, 48), only=is_metal)
    near = part(art("SplitSquat"), (18, 37, 36, 48), is_metal)
    far = part(art("OverheadPressDumbbell"), (17, 0, 32, 9), is_metal)
    handle = {(x, y): HANDLE if y == 45 else SHADE for x in (19, 23, 24, 25) for y in (45, 46)}
    return centred(stack(moved(far, 23, 42), moved(near, -6, 4), painted(empty(), handle), man))


def at_rest(picture, box):
    """The red of a muscle that this lift does not work, turned back to skin."""
    out = picture.copy()
    for y in range(box[1], box[3]):
        for x in range(box[0], box[2]):
            red, green, _, alpha = out.getpixel((x, y))
            if alpha and red > 110 and green < red * 0.55:
                out.putpixel((x, y), (*(SKIN if red > 190 else SHADED_SKIN), 255))
    return out


def is_skin(pixel):
    red, _, blue, alpha = pixel
    return alpha > 0 and red - blue >= 14


def dumbbell():
    """The approved overhead press's near one, 13 wide. Its handle is at (25, 4)."""
    return part(art("OverheadPressDumbbell"), (17, 0, 32, 9), is_metal)


def bar(*pieces, y):
    return painted(empty(), {(x, y + row): colour for start, end in pieces for x in range(start, end)
                             for row, colour in ((0, HANDLE), (1, SHADE))})


def deadlift_dumbbell():
    man = without(art("DeadliftBarbell"), (0, 36, 21, 57), (46, 36, 64, 58), (26, 44, 32, 48), (36, 44, 47, 48), only=is_metal)
    held = art("RomanianDeadliftDumbbell")
    end = part(held, (41, 38, 48, 51), is_metal)  # the clear end of the near one, for both of its ends
    hand = part(man, (38, 40, 45, 50), is_skin)
    return centred(stack(man, moved(end, -7, 1), moved(end, 3, 1), bar((37, 46), y=45), hand))


def curl_cable():
    man = without(art("BicepCurlBarbell"), (0, 10, 19, 30), (44, 10, 64, 30))
    man = moved(without(man, (43, 10, 47, 30), only=is_metal), -10)
    stand = part(art("SingleArmCurl"), (42, 0, 60, 64))
    chain = {}
    for step in range(28):  # from the middle of the bar to the pulley
        colour = HANDLE if step % 2 else SHADE
        chain[(23 + round(step * 21 / 27), 22 + step)] = colour
    return centred(stack(stand, man, painted(empty(), chain)))


def calf_barbell():
    source = art("StandingCalfRaiseSmith")
    man = stack(part(source, (20, 0, 46, 56)), part(source, (22, 55, 43, 63)))
    man = without(man, (43, 52, 46, 58))
    weights = art("OverheadPressBarbell")
    plates = stack(part(weights, (6, 0, 19, 14), is_metal), part(weights, (45, 0, 58, 14), is_metal))
    return centred(stack(moved(plates, 0, 5), bar((17, 21), (45, 48), y=11), man))


def suitcase():
    man = without(art("FarmersWalk"), (43, 31, 52, 43), (40, 31, 41, 36), only=is_metal)
    for y in range(32, 36):  # its inner end stood before his shorts
        for x in range(36, 40):
            if is_metal(man.getpixel((x, y))):
                man.putpixel((x, y), (62, 61, 65, 255))
    return centred(at_rest(man, (38, 23, 44, 34)))  # the empty arm is not working


def deadlift_smith():
    return stack(without(smith(beam=False), (18, 0, 46, 5)), art("DeadliftBarbell"))


def row_smith():
    return stack(without(smith(beam=False), (18, 0, 46, 5)), art("BentOverRowBarbell"))


def is_red(pixel):
    red, green, _, alpha = pixel
    return alpha > 0 and red > 110 and green < red * 0.45


def working(picture, top, rows):
    """A muscle at work, row by row from the top: red, and deeper along its right and its foot, as they are drawn."""
    return painted(picture, {(x, y): DEEP_RED if x == right - 1 or y == top + len(rows) - 1 else RED
                             for y, (left, right) in enumerate(rows, top) for x in range(left, right)})


def racked():
    """The front squat above the thighs: the bar on the shoulders, elbows high."""
    top = part(art("FrontSquat"), (0, 0, 64, 35))
    for y in (33, 34):
        for x in range(64):
            if x < 22 or x > 35 or is_red(top.getpixel((x, y))):
                top.putpixel((x, y), (0, 0, 0, 0))
    top = working(top, 21, ((24, 25), (23, 25), (23, 26), (23, 26), (23, 26), (23, 25)))
    return working(top, 23, ((39, 41), (40, 43), (40, 44), (41, 44)))


def clean_deep():
    """Caught in a full squat: the elbows are down at the knees."""
    legs = part(art("FrontSquat"), (0, 33, 64, 64))
    for y in range(33, 36):
        for x in range(23, 36):
            if not is_red(legs.getpixel((x, y))):
                legs.putpixel((x, y), (0, 0, 0, 0))
    return centred(stack(moved(racked(), 0, 4), legs))


def hang_clean():
    """Caught high. The legs of the clean and press, whole rows of them moved sideways so that the knees give a little."""
    man = drawn_again("concepts/records/exercises/held-candidates-2026-10-15/archive/pr218/clean-and-press.png", 74)
    for left, right in ((29, 37), (37, 46)):  # shorter shorts, for the thighs to show
        for y in range(47, 51):
            shorts = [x for x in range(left, right) if man.getpixel((x, y))[3]]
            for x in shorts:
                edge = min(x - shorts[0], shorts[-1] - x)
                man.putpixel((x, y), (*(OUTLINE if edge == 0 else SHADED_SKIN if edge == 1 else SKIN), 255))
    man = working(man, 47, ((31, 34), (31, 35), (31, 35), (31, 35), (31, 35), (31, 35), (31, 34), (32, 34)))
    man = working(man, 47, ((39, 42), (39, 43), (39, 44), (39, 44), (39, 44), (40, 44), (40, 43), (41, 43)))
    hip, knee, ankle, split = 43, 56, 66, 37
    legs, row = empty(), 29  # one row under where the racked man, moved up by 5, ends
    for y in range(38, man.height):
        if y in (44, 52):  # a bent thigh is shorter
            continue
        for x in range(man.width):
            pixel = man.getpixel((x, y))
            if not pixel[3]:
                continue
            at_knee, at_foot = (2, -2) if x < split else (4, 2)
            if y <= knee:
                aside = round(at_knee * max(0, y - hip) / (knee - hip))
            else:
                aside = round(at_knee + (at_foot - at_knee) * min(1, (y - knee) / (ankle - knee)))
            if row < 64:
                legs.putpixel((x + aside - 7, row), pixel)
        row += 1
    return centred(stack(legs, moved(racked(), 0, -5)))


def snatch():
    """Caught in a full squat: the hang snatch above the waist, on the legs of the front squat at the same size."""
    top = part(art("HangSnatch"), (0, 0, 64, 38), lambda pixel: True)
    top = without(top, (0, 35, 26, 38), (37, 35, 64, 38))
    legs = empty()
    legs.paste(drawn_again("concepts/records/exercises/front-squat.png", 50).crop((0, 26, 50, 50)), (8, 35))
    for y in range(35, 38):
        for x in range(26, 37):
            if not is_red(legs.getpixel((x, y))):
                legs.putpixel((x, y), (0, 0, 0, 0))
    return centred(stack(top, legs))


def bell():
    """The weight of the approved kettlebell, without its handle, which a hand covers there. 9 wide, 7 high, at 0, 0."""
    return moved(part(art("KettlebellAroundTheWorld"), (15, 35, 24, 42), is_metal), -15, -35)


def kettlebell_clean():
    """The bell rests on the outside of the forearm, the fist at the shoulder."""
    man = without(part(art("SingleArmCurl"), (0, 0, 33, 64)), (28, 10, 33, 18), only=is_metal)
    man = at_rest(man, (26, 16, 32, 24))
    man = working(man, 13, ((24, 27), (24, 28), (25, 28)))
    man = working(man, 41, ((16, 19), (16, 19), (16, 19), (16, 18), (15, 18)))
    man = working(man, 41, ((25, 27), (25, 28), (25, 28), (25, 28), (25, 27)))
    handle = {**{(x, 12): HANDLE for x in range(32, 37)}, (37, 13): HANDLE, (37, 14): SHADE, (33, 13): SHADE, (33, 14): SHADE}
    return centred(stack(man, moved(bell(), 32, 15), painted(empty(), handle)))


def kettlebell_snatch():
    """The bell rests on the back of the forearm of a straight arm."""
    man = without(art("DumbbellSnatch"), (0, 0, 15, 10), (18, 0, 30, 10), only=is_metal)
    handle = {**{(x, 3): HANDLE for x in range(10, 15)}, (9, 4): HANDLE, (9, 5): SHADE, (13, 4): SHADE, (13, 5): SHADE}
    return centred(stack(man, moved(bell(), 6, 6), painted(empty(), handle)))


def kettlebell_swing():
    """At the top of the swing the bell is straight out from the hands."""
    man = at_rest(without(art("PlateFrontRaise"), (40, 0, 64, 25)), (12, 9, 31, 18))
    man = working(man, 30, ((16, 18), (16, 19), (16, 20), (16, 20), (16, 20), (16, 20), (16, 19), (16, 18)))
    link = {**{(x, 12): HANDLE for x in (40, 41, 42)}, **{(x, 16): SHADE for x in (40, 41, 42)},
            **{(40, y): OUTLINE for y in (13, 14, 15)}}
    return centred(stack(man, moved(bell(), 42, 11), painted(empty(), link)))


def lunge_barbell():
    top = part(art("SquatBarbell"), (0, 0, 64, 33))
    top = without(top, (0, 30, 24, 33), (36, 32, 64, 33))
    legs = part(art("OverheadDumbbellLunge"), (0, 40, 64, 64))
    return centred(stack(moved(legs, -4), moved(top, 0, 8)))


def seated_press_barbell():
    man = without(art("ShoulderPressDumbbell"), (0, 0, 64, 11), only=is_metal)
    weights = art("OverheadPressBarbell")
    near, far = part(weights, (6, 0, 19, 14), is_metal), part(weights, (45, 0, 58, 14), is_metal)
    return centred(stack(moved(near, -4, 0), moved(far, -2, 0), bar((13, 46), y=6), man))


def single_calf_dumbbell():
    man = art("SingleLegStandingCalfRaise")
    hand = part(man, (24, 27, 29, 33), is_skin)
    return centred(stack(man, moved(dumbbell(), 1, 27), hand))


PICTURES = {
    "lunge-barbell": lunge_barbell,
    "seated-overhead-press-barbell": seated_press_barbell,
    "single-leg-standing-calf-raise-dumbbell": single_calf_dumbbell,
    "snatch": snatch,
    "kettlebell-clean": kettlebell_clean,
    "kettlebell-snatch": kettlebell_snatch,
    "kettlebell-swing": kettlebell_swing,
    "clean": clean_deep,
    "hang-clean": hang_clean,
    "bench-press-dumbbell": bench_dumbbell,
    "squat-smith-machine": squat_smith,
    "squat-bodyweight": squat_bodyweight,
    "shrug-barbell": shrug_barbell,
    "squat-dumbbell": squat_dumbbell,
    "overhead-press-smith-machine": overhead_smith,
    "deadlift-dumbbell": deadlift_dumbbell,
    "bicep-curl-cable": curl_cable,
    "standing-calf-raise-barbell": calf_barbell,
    "suitcase-carry-dumbbell": suitcase,
    "deadlift-smith-machine": deadlift_smith,
    "bent-over-row-smith-machine": row_smith,
}

if __name__ == "__main__":
    folder = Path(sys.argv[1])
    folder.mkdir(parents=True, exist_ok=True)
    for name, draw in PICTURES.items():
        draw().save(folder / f"{name}-64.png")
