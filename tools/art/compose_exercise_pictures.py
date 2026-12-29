"""Composes exercise pictures from drawings Ollie has already approved, pixel for pixel. No picture is generated.

    uv run --with pillow python tools/art/compose_exercise_pictures.py <a folder>

Each is an approved man with approved equipment, or the top of one with the legs of another. Where two men were drawn
to different sizes, the full drawing of one is brought to 64 pixels again at the other's size, as every picture was.
Plain equipment that no approved picture has, such as a band, a rope or a pad, is drawn here in the same colours.
"""
import math
import sys
from functools import cache
from pathlib import Path

from PIL import Image, ImageChops

ROOT = Path(__file__).resolve().parents[2]
ART, DESIGN = ROOT / "app/sources/Shared/ExercisePictures.xcassets", ROOT / "design"
RECORDS = "concepts/records/exercises/"


def art(name):
    return Image.open(ART / f"Exercise{name}.imageset/Exercise{name}.png").convert("RGBA")


def empty():
    return Image.new("RGBA", (64, 64))


@cache
def full_drawing(path):
    """A full drawing without its ground, by the steps of clean_exercise_picture.py. That file stays as it is, because
    the records of the approved pictures name its checksum."""
    full = Image.open(DESIGN / path).convert("RGBA")
    width, height = full.size
    red, green, blue, _ = full.split()
    dark = bytearray(ImageChops.lighter(ImageChops.lighter(red, green), blue).point(lambda value: 1 if value < 22 else 0).tobytes())
    solid = bytearray(b"\xff") * len(dark)
    start = dark.find(1)
    while start >= 0:  # each dark field in turn; a large one is the ground
        dark[start] = 0
        field = [start]
        for place in field:
            column = place % width
            for near, inside in ((place + 1, column + 1 < width), (place - 1, column > 0),
                                 (place + width, place + width < len(dark)), (place - width, place >= width)):
                if inside and dark[near]:
                    dark[near] = 0
                    field.append(near)
        if len(field) >= 400:
            for place in field:
                solid[place] = 0
        start = dark.find(1, start)
    clear = Image.new("RGBA", full.size)
    clear.paste(full, (0, 0), Image.frombytes("L", full.size, bytes(solid)))
    return clear.crop(clear.getbbox())


@cache
def drawn_again(path, side, lean=0):
    """A full drawing brought down to another size than 64, and turned before that where the man leans. Clockwise."""
    full = full_drawing(path)
    scale = side / max(full.size)
    if lean:
        full = full.rotate(-lean, Image.NEAREST, expand=True)
        full = full.crop(full.getbbox())
    longest = max(full.size)
    square = Image.new("RGBA", (longest, longest))
    square.paste(full, ((longest - full.width) // 2, (longest - full.height) // 2))
    side = round(scale * longest)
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


def on_canvas(small, box, keep=lambda pixel: True):
    """A part of a picture of another size, on an empty one of 64."""
    whole = empty()
    whole.paste(small, (0, 0))
    return part(whole, box, keep)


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
SHORTS, DARK_SHORTS, GREEN, DEEP_GREEN = (62, 61, 65), (42, 41, 45), (96, 214, 58), (52, 140, 36)
IRON, DARK_IRON = (96, 97, 101), (42, 43, 47)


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
            elif alpha and green < red * 0.3:
                out.putpixel((x, y), (*OUTLINE, 255))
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


def knees_soft():
    """The legs of the clean and press, whole rows of them moved sideways so that the knees give a little."""
    man = drawn_again("concepts/records/exercises/held-candidates-2026-10-15/archive/pr218/clean-and-press.png", 74).copy()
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
    return legs


def hang_clean():
    """Caught high."""
    return centred(stack(knees_soft(), moved(racked(), 0, -5)))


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


def crunch():
    top = part(art("ObliqueCrunch"), (0, 0, 35, 48), is_skin)
    top = without(top, (30, 36, 35, 48))
    small = drawn_again(RECORDS + "sit-up.png", 54)
    legs = stack(on_canvas(small, (20, 25, 54, 48), is_metal), on_canvas(small, (31, 21, 54, 48)))
    return centred(stack(moved(legs, 8, 4), top))


def calf_raise(held):
    source = art("StandingCalfRaiseSmith")
    legs = stack(part(source, (26, 25, 42, 56)), part(source, (22, 55, 43, 63)))
    small = at_rest(on_canvas(drawn_again(RECORDS + "shrug-dumbbell.png", 54), (0, 0, 54, 34)), (18, 5, 34, 15))
    top = stack(part(small, (0, 0, 54, 22)), part(small, (0, 22, 22, 32), is_skin), part(small, (32, 22, 40, 32), is_skin))
    weights = stack(part(small, (12, 24, 21, 35), is_metal), part(small, (32, 24, 41, 35), is_metal)) if held else empty()
    return centred(stack(legs, moved(weights, 5, 3), moved(top, 5, 3)))


def jumping_jack():
    source = art("StandingYRaise")
    man = stack(part(source, (8, 0, 57, 5), is_skin), part(source, (10, 5, 56, 30), is_skin), part(source, (20, 26, 45, 64)))
    out = part(man, (0, 0, 64, 31))
    for y in range(31, 64):
        aside = round(9 * (y - 31) / 25) if y < 56 else 9
        for x in range(20, 45):
            pixel = man.getpixel((x, y))
            if pixel[3]:
                out.putpixel((x + (-aside if x < 33 else aside), y), pixel)
        if y < 41:
            for x in range(33 - aside, 33 + aside):
                out.putpixel((x, y), (46, 45, 49, 255))
    return centred(out)


def high_knees():
    return centred(without(art("StepUp"), (32, 48, 64, 64)))


def shrug_cable():
    man = without(part(art("ShrugSmithMachine"), (24, 5, 43, 61)), (24, 35, 25, 38), (41, 52, 43, 61), only=is_metal)
    stand = part(art("SingleArmCurl"), (42, 0, 60, 64))
    chain = line((21, 37), (43, 52), HANDLE, SHADE)
    return centred(stack(stand, bar((8, 35), y=35), moved(man, -12, -1), chain))


def front_raise_cable():
    man = without(art("PlateFrontRaise"), (40, 0, 64, 25))
    stand = part(art("SingleArmCurl"), (42, 0, 60, 64)).transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    chain = {(21 + round(step * 39 / 37), 52 - step): HANDLE if step % 2 else SHADE for step in range(38)}
    return centred(stack(stand, painted(empty(), chain), moved(man, 21), painted(empty(), {(x, y): HANDLE if x == 60 else SHADE for x in (60, 61) for y in range(11, 18)})))


def get_up():
    top = part(kettlebell_snatch(), (0, 0, 64, 38), lambda pixel: True)
    legs = part(art("OverheadDumbbellLunge"), (0, 40, 64, 64))
    return centred(stack(moved(legs, -8, -2), without(top, (0, 35, 21, 38), (31, 36, 64, 38))))


def line(start, end, light, dark):
    """A cable, a rope or a band, one pixel wide."""
    (x0, y0), (x1, y1) = start, end
    steps = max(abs(x1 - x0), abs(y1 - y0))
    return painted(empty(), {(round(x0 + (x1 - x0) * step / steps), round(y0 + (y1 - y0) * step / steps)):
                             light if step % 2 else dark for step in range(steps + 1)})


def filled(picture, box, colour, only=is_metal):
    """What stood behind something that is taken away."""
    out = picture.copy()
    for y in range(box[1], box[3]):
        for x in range(box[0], box[2]):
            if only(out.getpixel((x, y))):
                out.putpixel((x, y), (*colour, 255))
    return out


def jump_rope():
    path = "reviews/2026-10-16-lift-support-corrections/pulls/clean-pull.phase-v1.candidate.png"
    man = on_canvas(drawn_again(path, 56), (0, 0, 56, 56))
    man = without(man, (0, 20, 23, 40), (35, 20, 56, 40), only=is_metal)
    man = filled(man, (23, 29, 35, 30), SHORTS)
    man = filled(man, (23, 30, 35, 31), DARK_SHORTS)
    man = filled(man, (20, 21, 36, 27), DARK_SHORTS, only=lambda pixel: pixel[3] and pixel[1] < pixel[0] * 0.65 and pixel[0] < 170)
    man = at_rest(at_rest(man, (18, 5, 36, 12)), (22, 30, 36, 38))
    man = working(man, 38, ((23, 25), (23, 26), (23, 26), (23, 26), (23, 26), (24, 26), (24, 25)))
    man = working(man, 38, ((30, 32), (30, 33), (30, 33), (30, 33), (30, 33), (31, 33), (31, 32)))
    rope = {}
    for step in range(181):
        angle = math.radians(step)
        rope[(round(28.5 - 18 * math.cos(angle)), round(30 + 28 * math.sin(angle)))] = HANDLE
    grips = {(x, 30): SHADE for x in [*range(11, 19), *range(39, 47)]}
    return centred(stack(painted(empty(), rope), painted(empty(), grips), man))


def wall_ball():
    small = on_canvas(drawn_again(RECORDS + "jump-squat.png", 54), (0, 0, 54, 54))
    ball = on_canvas(drawn_again(RECORDS + "held-candidates-2026-10-15/archive/pr219/ball-slams.png", 48), (24, 34, 38, 48), is_metal)
    ball = moved(ball, -ball.getbbox()[0], -ball.getbbox()[1])
    return centred(stack(moved(small, 0, 9), moved(ball, 34, 0)))


def thruster_kettlebell():
    man = without(art("OverheadPressDumbbell"), (0, 0, 64, 10), only=is_metal)
    man = working(man, 44, ((26, 29), (26, 29), (26, 29), (26, 28)))
    man = working(man, 45, ((35, 38), (35, 38), (35, 38), (36, 38)))
    near = painted(moved(bell(), 14, 6), {**{(x, 3): HANDLE for x in range(18, 24)}, (17, 4): HANDLE, (17, 5): SHADE, (21, 4): SHADE, (21, 5): SHADE})
    far = bell().transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    far = moved(far, 43 - far.getbbox()[0], 7)
    far = painted(far, {**{(x, 4): HANDLE for x in range(42, 48)}, (48, 5): HANDLE, (48, 6): SHADE, (44, 5): SHADE, (44, 6): SHADE})
    return centred(stack(near, far, man))


def empty_fists():
    """The man of the hammer curl with nothing in his hands. The dumbbells hid his chest: it is that of the arm circles."""
    man = without(art("HammerCurlDumbbell"), (38, 12, 50, 28), only=is_metal)
    chest = art("ArmCircles")
    for y in range(13, 28):
        for x in range(27, 35):
            red, _, _, alpha = man.getpixel((x, y))
            if not 19 <= y < 23 or not alpha or red < 130:
                man.putpixel((x, y), chest.getpixel((x + 1, y + 1)))
    fist = part(man, (40, 19, 45, 24), is_skin)
    edge = {(x, y): (112, 62, 28) for x in range(28, 34) for y in (18, 23)}
    return stack(painted(man, {**edge, (33, 19): (112, 62, 28), (33, 22): (112, 62, 28)}), moved(fist, -11))


def battle_ropes():
    top = part(empty_fists(), (0, 0, 64, 28))
    ropes = {}
    for (x0, y0), (x1, y1), high in (((44, 21), (77, 46), 3), ((34, 21), (77, 60), 4)):
        for x in range(x0, x1):
            along = (x - x0) / (x1 - x0)
            y = round(y0 + (y1 - y0) * along - high * math.sin(along * 4 * math.pi) * min(1, 4 * along))
            ropes[(x - 14, y)], ropes[(x - 14, y + 1)] = HANDLE, SHADE
    return stack(moved(knees_soft(), -14), moved(top, -14, 1), painted(empty(), ropes))


def russian_twist():
    top = part(art("DeclineRussianTwist"), (0, 0, 29, 38), is_skin)
    fists = part(top, (13, 30, 20, 38))
    top = stack(top, moved(fists, -3), moved(fists, -6))
    top = filled(top, (8, 33, 18, 36), SKIN, only=lambda pixel: pixel[3] and pixel[0] < 130)
    legs = without(part(art("RussianTwistWeighted"), (31, 32, 64, 54)), (31, 32, 34, 37))
    legs = stack(part(art("RussianTwistWeighted"), (22, 38, 40, 54), is_metal), legs)
    return centred(stack(moved(legs, 2, -9), top))


def front_raise_barbell():
    man = without(art("PlateFrontRaise"), (40, 0, 64, 25))
    lift = drawn_again(RECORDS + "romanian-deadlift-barbell.png", 46)
    plate = stack(on_canvas(lift, (25, 24, 46, 42), is_metal), on_canvas(lift, (27, 42, 46, 46), is_metal))
    left, top, right, bottom = plate.getbbox()
    return centred(stack(man, moved(plate, 37 - left, 14 - (top + bottom) // 2)))


def front_raise_band():
    man = without(art("PlateFrontRaise"), (40, 0, 64, 25))
    return centred(stack(man, line((38, 17), (28, 59), GREEN, DEEP_GREEN), line((39, 17), (29, 59), DEEP_GREEN, GREEN)))


def lateral_raise_band():
    man = without(art("ArmCircles"), (0, 8, 12, 24), (52, 8, 64, 24), only=is_metal)
    return centred(stack(line((4, 18), (24, 60), GREEN, DEEP_GREEN), line((59, 18), (39, 60), GREEN, DEEP_GREEN), man))


def hammer_curl_band():
    man = empty_fists()
    return centred(stack(man, line((31, 23), (27, 60), GREEN, DEEP_GREEN), line((42, 23), (36, 59), GREEN, DEEP_GREEN)))


def deadlift_band():
    man = without(art("DeadliftBarbell"), (0, 36, 21, 57), (46, 36, 64, 58), (26, 44, 32, 48), (36, 44, 47, 48), only=is_metal)
    return centred(stack(man, line((41, 48), (30, 60), GREEN, DEEP_GREEN), line((41, 48), (44, 60), GREEN, DEEP_GREEN)))


def pulldown_band():
    picture = art("KneelingPulldown")
    out = picture.copy()
    for y in range(5, 28):
        for x in range(32, 46):
            if is_metal(picture.getpixel((x, y))) and max(picture.getpixel((x, y))[:3]) > 70:
                out.putpixel((x, y), (*(GREEN if y % 2 else DEEP_GREEN), 255))
    return out


def block(left, top, right, bottom, light=IRON, dark=DARK_IRON):
    """A beam or a pad: lit down its left, dark round its right and its foot."""
    return {(x, y): dark if x == right - 1 or y == bottom - 1 else light if x == left or y == top else (66, 67, 71)
            for y in range(top, bottom) for x in range(left, right)}


def muscle_up():
    man = without(art("ChestDip"), (0, 29, 13, 64), (0, 58, 17, 64), (50, 28, 64, 64), (0, 20, 12, 29), (53, 20, 64, 29))
    ends = art("PullUp")
    return centred(stack(moved(part(ends, (3, 9, 9, 19), is_metal), 1, 12), moved(part(ends, (55, 9, 61, 19), is_metal), -1, 12),
                         bar((9, 54), y=25), man))


def seated_apart():
    """The man of the seated cable fly on his seat, without the cables and their stands."""
    source = art("SeatedChestFlys")
    man = stack(part(source, (17, 9, 51, 62), is_skin), part(source, (23, 26, 48, 52), is_metal), part(source, (10, 47, 54, 51), is_metal),
                part(source, (16, 52, 52, 62)), part(source, (26, 9, 37, 20)))
    man = filled(without(man, (43, 20, 48, 30)), (28, 20, 34, 25), SKIN, only=lambda pixel: 0 < pixel[0] < 130)
    return at_rest(man, (27, 18, 42, 27))


def hip_abduction_machine():
    man = working(seated_apart(), 37, ((23, 27), (22, 27), (22, 26), (22, 25)))
    man = working(man, 37, ((41, 45), (41, 46), (42, 46), (43, 46)))
    frame = {**block(16, 36, 20, 45), **block(49, 36, 53, 45), **block(17, 45, 19, 48), **block(50, 45, 52, 48)}
    return centred(stack(man, painted(empty(), frame)))


def hip_adduction_machine():
    man = working(seated_apart(), 38, ((25, 28), (24, 28), (24, 28), (25, 28)))
    man = working(man, 38, ((40, 43), (40, 44), (40, 44), (40, 43)))
    frame = {**block(27, 40, 31, 48), **block(36, 40, 40, 48)}
    return centred(stack(man, painted(empty(), frame)))


def calf_machine(man):
    """A tall frame with the pads that the shoulders push up."""
    column = part(art("LegExtensionMachine"), (30, 5, 36, 30), is_metal)
    column = stack(column, moved(column, 0, 25), moved(part(column, (30, 5, 36, 15)), 0, 45))
    left = moved(column.transpose(Image.Transpose.FLIP_LEFT_RIGHT), -10)
    frame = stack(left, moved(column, 13), painted(empty(), {**block(19, 1, 48, 5), **block(16, 59, 26, 62), **block(41, 59, 51, 62)}))
    pads = {**block(24, 9, 29, 12), **block(37, 9, 42, 12)}
    return centred(stack(frame, man, painted(empty(), pads)))


def calf_raise_machine():
    return calf_machine(moved(calf_raise(False), 1))


def weight_tower():
    return part(art("RopeStraightArmPulldown"), (44, 0, 58, 62), is_metal)


def preacher_machine():
    man = without(art("PreacherCurlBarbell"), (0, 9, 14, 28), (47, 10, 64, 29))
    lever = {**block(45, 18, 47, 34), **block(44, 32, 49, 37)}
    man = stack(man, painted(empty(), lever))
    return centred(stack(moved(weight_tower(), 6), bar((36, 52), y=35), moved(man, -12)))


def squat_suspension():
    """Both feet down: the leg held out is taken away. The straps go up to a hook."""
    man = without(art("AssistedPistolSquats"), (29, 36, 64, 50), (30, 50, 64, 64))
    man = without(without(man, (47, 0, 64, 64)), (40, 0, 48, 64), only=is_metal)
    edge = {(29, y): OUTLINE for y in range(38, 41)}
    straps = stack(line((46, 12), (61, 0), HANDLE, SHADE), line((46, 23), (61, 1), HANDLE, SHADE))
    return centred(stack(straps, painted(man, edge)))


def landmine_press():
    source = art("SingleArmLandminePress")
    man = without(art("CableTwistDownToUp"), (0, 0, 33, 64))
    man = without(man, (30, 0, 37, 12), only=is_metal)
    man = at_rest(man, (42, 18, 58, 34))
    man = working(man, 39, ((44, 47), (43, 47), (43, 47), (42, 46), (42, 45)))
    man = working(man, 40, ((55, 59), (56, 60), (56, 60), (57, 60)))
    base = moved(part(source, (0, 44, 12, 55), is_metal), 0, 8)
    plate = moved(part(source, (20, 8, 33, 23), is_metal), 1, -7)
    return centred(stack(base, line((5, 52), (23, 13), (150, 150, 152), IRON), plate, man))


def stair_machine():
    man = moved(without(art("StepUp"), (32, 48, 64, 64)), -9)
    rail = art("Treadmill")
    rail = stack(part(rail, (42, 14, 64, 29), is_metal), part(rail, (47, 28, 64, 63), is_metal))
    steps = {**block(1, 60, 48, 63), **block(13, 54, 48, 60), **block(25, 48, 48, 54)}
    return stack(rail, painted(empty(), steps), man)


def bands(picture, *pairs):
    return stack(picture, *(line(start, end, GREEN, DEEP_GREEN) for start, end in pairs))


def row_band():
    man = without(art("BentOverRowDumbbell"), (33, 19, 44, 33), only=is_metal)
    man = without(man, (26, 19, 32, 26), (28, 26, 32, 29), only=is_metal)
    return centred(bands(man, ((33, 26), (24, 58)), ((33, 26), (36, 61))))


def squat_band():
    man = without(art("FrontSquat"), (0, 0, 21, 34), (48, 0, 64, 34))
    man = filled(man, (27, 19, 40, 23), SHADED_SKIN, only=lambda pixel: pixel[3] and pixel[0] - pixel[2] < 40 and pixel[0] > 60)
    man = without(man, (43, 18, 64, 32), only=is_metal)
    return centred(bands(man, ((22, 22), (23, 55)), ((46, 25), (45, 54))))


def hip_abduction_cable():
    """The leg away from the stand is held out to the side, row by row further from the hip down, the cable at its ankle."""
    source = art("SingleArmCurl")
    man = without(part(source, (0, 0, 33, 64)), (28, 10, 33, 18), only=is_metal)
    man = moved(at_rest(man, (26, 16, 32, 24)), 10)
    whole = stack(part(man, (0, 0, 64, 32)), part(man, (31, 32, 64, 64)))
    row = 32
    for y in range(32, 64):
        if y in (43, 48, 53):  # held out, it is a little off the floor
            continue
        aside = round(13 * (row - 32) / 24)
        for x in range(0, 31):
            pixel = man.getpixel((x, y))
            if pixel[3]:
                whole.putpixel((max(0, x - aside), row), pixel)
        if row < 41:
            for x in range(31 - aside, 31):
                whole.putpixel((x, row), (*SHORTS, 255))
        row += 1
    whole = working(whole, 33, ((25, 27), (24, 27), (24, 27), (23, 27), (23, 26), (23, 25)))
    stand = part(source, (42, 0, 60, 64))
    return centred(stack(stand, line((44, 53), (15, 55), HANDLE, SHADE), whole))


def ski_erg():
    source = art("RopeStraightArmPulldown")
    man, tower = without(part(source, (0, 0, 31, 64)), (27, 24, 31, 37), only=is_metal), without(part(source, (36, 0, 64, 64)), (36, 0, 45, 40))
    wheel = part(art("GymBike"), (38, 39, 58, 57), is_metal)
    cords = stack(line((28, 40), (43, 12), HANDLE, SHADE), line((25, 40), (43, 9), HANDLE, SHADE))
    return centred(stack(tower, cords, moved(wheel, 4, -39), man))


def split_squat_barbell():
    man = on_canvas(drawn_again(RECORDS + "bulgarian-split-squat-dumbbell.png", 54), (0, 0, 54, 54))
    legs = stack(part(man, (0, 28, 17, 37)), part(man, (0, 37, 14, 54)), part(man, (24, 28, 29, 36)),
                 part(man, (25, 40, 34, 54)), part(man, (28, 26, 54, 54)))
    legs = without(legs, (13, 36, 25, 45))
    thigh = {}
    for y in range(35, 42):  # the arm and the dumbbells hid the back thigh and the shorts
        left, right = 18 + round((y - 35) * 1.0), 28 + round((y - 35) * 0.6)
        thigh.update({(x, y): OUTLINE if x in (left, right) else SHADED_SKIN if x == left + 1 else SKIN for x in range(left, right + 1)})
    shorts = {(x, y): DARK_SHORTS if y == 36 or x > 22 else SHORTS for y in range(28, 37) for x in range(16, 25)}
    top = on_canvas(drawn_again(RECORDS + "squat-barbell.png", 54), (0, 0, 54, 28)).transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    for corner in ((16, 35), (16, 36), (17, 36), (24, 36), (16, 28)):
        shorts.pop(corner)
    lower = moved(stack(painted(empty(), thigh), painted(empty(), shorts), legs), 8)
    return centred(stack(lower, moved(top, -10, 1)))


def kettlebell_high_pull():
    man = without(art("DeadliftHighPull"), (0, 10, 24, 30), (38, 10, 64, 30), only=is_metal)
    man = filled(man, (25, 17, 37, 20), SKIN, only=lambda pixel: pixel[0] < 150)
    weight = painted(moved(bell(), 17, 24), {**{(x, 21): HANDLE for x in range(18, 25)}, (17, 22): HANDLE, (17, 23): SHADE, (25, 22): SHADE, (25, 23): SHADE})
    return centred(stack(weight, moved(weight, 22), man))


def post(left, top, right, bottom):
    """An upright on a foot, for a band to be tied to."""
    return painted(empty(), {**block(left, top, right, bottom), **block(left - 3, bottom - 3, right + 3, bottom)})


def chest_press_band():
    man = at_rest(without(art("PlateFrontRaise"), (40, 0, 64, 25)), (12, 9, 31, 18))
    man = working(man, 11, ((22, 28), (21, 29), (21, 28)))
    man = moved(man, 20)
    return centred(stack(post(3, 6, 6, 62), line((5, 12), (58, 13), GREEN, DEEP_GREEN), man, line((5, 16), (33, 18), GREEN, DEEP_GREEN)))


def chest_fly_band():
    man = without(art("CableFlyCrossovers"), (0, 0, 16, 64), (47, 0, 64, 64))
    man = without(man, (16, 0, 32, 24), (41, 0, 48, 29), only=is_metal)
    return centred(stack(post(5, 8, 8, 62), post(58, 8, 61, 62), line((60, 18), (44, 25), GREEN, DEEP_GREEN), man,
                         line((6, 18), (29, 20), GREEN, DEEP_GREEN)))


def hip_adduction_cable():
    """The leg next to the stand is pulled in from the side."""
    source = art("SingleArmCurl")
    man = without(part(source, (0, 0, 33, 64)), (28, 10, 33, 18), only=is_metal)
    man = at_rest(man, (26, 16, 32, 24))
    whole = stack(part(man, (0, 0, 64, 32)), part(man, (0, 32, 21, 64)))
    row = 32
    for y in range(32, 64):
        if y in (43, 48, 53):
            continue
        aside = round(13 * (row - 32) / 24)
        for x in range(21, 40):
            pixel = man.getpixel((x, y))
            if pixel[3]:
                whole.putpixel((x + aside, row), pixel)
        if row < 41:
            for x in range(21, 21 + aside):
                whole.putpixel((x, row), (*SHORTS, 255))
        row += 1
    whole = working(whole, 41, ((29, 31), (29, 32), (30, 33), (31, 33), (31, 34)))
    stand = part(source, (42, 0, 60, 64))
    return centred(stack(moved(stand, 4), line((40, 55), (49, 53), HANDLE, SHADE), moved(whole, -6)))


def single_calf_legs():
    legs = without(art("SingleLegStandingCalfRaise"), (0, 0, 64, 24), (45, 0, 64, 64), (23, 24, 26, 34))
    return without(legs, (24, 24, 29, 34), only=is_skin)


def single_calf_barbell():
    top = part(calf_barbell(), (0, 0, 64, 27))
    return centred(stack(single_calf_legs(), moved(top, -1, 0)))


def squat_row():
    man = without(art("AssistedPistolSquats"), (29, 36, 64, 50), (30, 50, 64, 64))
    man = without(without(man, (47, 0, 64, 64)), (40, 0, 48, 64), only=is_metal)
    man = painted(man, {(29, y): OUTLINE for y in range(38, 41)})
    stand = part(art("SingleArmCurl"), (42, 0, 60, 64))
    return centred(stack(moved(stand, 4), line((46, 19), (50, 19), HANDLE, SHADE), painted(empty(), {(45, y): SHADE if y % 2 else HANDLE for y in range(10, 28)}), man))


def bench_smith():
    """One rail stands before the bench and one behind it."""
    frame = smith()
    far = moved(part(frame, (46, 0, 57, 64)), 5)
    near = moved(part(frame, (9, 0, 18, 64)), 14)
    beam = moved(part(frame, (18, 0, 46, 5)), 11)
    return stack(beam, far, art("BenchPressBarbell"), without(near, (31, 0, 32, 54)))


def shrugging():
    """The man of the shrug in the Smith machine with no bar before his shorts."""
    man = without(part(art("ShrugSmithMachine"), (24, 5, 43, 61)), (24, 35, 25, 38), (41, 52, 43, 61), only=is_metal)
    return filled(man, (27, 34, 39, 40), SHORTS, only=lambda pixel: is_metal(pixel) and (pixel[0] > 80 or pixel[0] < 40))


def trap_bar():
    """At the top of the lift, inside the frame of the bar: its near side before the thighs, its far side behind them."""
    man = shrugging()
    man = at_rest(man, (24, 10, 43, 24))
    man = working(man, 41, ((27, 30), (27, 31), (27, 31), (27, 31), (27, 31), (27, 30)))
    man = working(man, 41, ((35, 38), (34, 38), (34, 38), (34, 38), (35, 38), (35, 37)))
    lift = art("CleanPull")
    ends = stack(part(lift, (3, 26, 20, 43), is_metal), moved(part(lift, (46, 26, 62, 43), is_metal), 1))
    far = {**{(x, 32): SHADE for x in range(23, 44)}, (22, 33): SHADE, (44, 33): SHADE}
    near = {**{(x, 39): HANDLE for x in range(23, 44)}, **{(x, 40): SHADE for x in range(23, 44)},
            (22, 38): HANDLE, (21, 37): HANDLE, (20, 36): HANDLE, (44, 38): HANDLE, (45, 37): HANDLE, (46, 36): HANDLE,
            (22, 39): SHADE, (21, 38): SHADE, (44, 39): SHADE, (45, 38): SHADE, (21, 34): SHADE, (45, 34): SHADE}
    return centred(stack(moved(ends, 0, 1), painted(empty(), far), man, painted(empty(), near)))


def boxing():
    """The man of the lateral band walks without the band, one fist at his chin, the other arm of the arm circles straight out."""
    man = art("LateralBandWalks")
    out = man.copy()
    for y in range(39, 44):
        for x in range(14 if y > 39 else 33, 46):
            if is_metal(out.getpixel((x, y))):
                out.putpixel((x, y), (0, 0, 0, 0))
    legs = {}
    for y, left, right in ((40, 15, 22), (41, 14, 21), (42, 14, 20), (39, 32, 39), (40, 31, 41), (41, 33, 42), (42, 35, 43), (43, 36, 43)):
        legs.update({(x, y): OUTLINE if x in (left, right) else SHADED_SKIN if x == right - 1 else SKIN for x in range(left, right + 1)})
    out = painted(out, legs)
    for y in range(27, 40):
        for x in range(12, 34):
            red, green, blue, alpha = out.getpixel((x, y))
            if alpha and green < red * 0.55 or alpha and red < 130 and red - blue > 8 and y < 37:
                out.putpixel((x, y), (*(SHORTS if red > 180 else DARK_SHORTS), 255))
    jab = moved(part(art("ArmCircles"), (40, 13, 57, 20), lambda pixel: is_skin(pixel) and not is_red(pixel) and pixel[1] > pixel[0] * 0.4), 1, -2)
    hand = moved(part(art("StepUp"), (42, 16, 49, 22), is_skin), 14, -5)
    out = working(out, 13, ((23, 26), (22, 26), (21, 26), (21, 25), (22, 24)))
    return centred(stack(jab, hand, out))


def leaning(lean):
    """The man of the plate front raise, leaning, with nothing in his hands."""
    man = on_canvas(drawn_again(RECORDS + "plate-front-raise.png", 60, lean), (0, 0, 64, 64))
    return without(man, (36, 0, 64, 34), only=is_metal)


def leaning_back():
    """The further leg is set down to the ground, longer in the thigh, which the shorts cover."""
    man = without(leaning(-25), (43, 0, 64, 18))
    thigh, shin = (35, 36, 50, 44), (34, 44, 56, 59)
    rest = without(without(man, thigh, only=is_skin), shin)
    leg = part(man, thigh, is_skin)
    return stack(moved(part(man, shin), 0, 4), *(moved(leg, 0, step) for step in range(4, -1, -1)), rest)


def straps(*ends):
    """Two straps up to a hook out of the picture."""
    return without(stack(*(line(start, end, HANDLE, SHADE) for start, end in ends)), (0, 40, 64, 64))


def curl_suspension():
    man = at_rest(leaning_back(), (14, 11, 32, 24))
    man = working(man, 16, ((26, 28), (24, 29), (23, 28), (23, 26)))
    return centred(stack(straps(((40, 9), (60, 0)), ((40, 11), (62, 1))), man))


def front_raise_suspension():
    return centred(stack(straps(((40, 9), (60, 0)), ((40, 11), (62, 1))), leaning_back()))


def leaning_in():
    return without(leaning(30), (49, 0, 64, 34), (47, 26, 64, 34))


def fly_suspension():
    man = at_rest(leaning_in(), (22, 7, 40, 18))
    man = working(man, 12, ((32, 34), (32, 36), (33, 37), (34, 37)))
    return centred(stack(straps(((45, 18), (47, 0)), ((48, 18), (51, 0))), man))





def sled_push():
    man = at_rest(leaning_in(), (22, 7, 40, 18))
    man = working(man, 32, ((14, 17), (13, 18), (12, 18), (11, 17), (10, 16)))
    man = working(man, 37, ((19, 23), (18, 23), (17, 22), (17, 21), (17, 20)))
    posts = painted(empty(), {**block(46, 12, 49, 57), **block(43, 56, 64, 59)})
    plate = moved(part(art("OverheadPressBarbell"), (6, 0, 19, 14), is_metal), 45, 42)
    return centred(stack(posts, plate, painted(empty(), block(56, 38, 58, 43)), man))


def sled_pull():
    """Walking away from it, leaning well forward, with the strap in the hand behind."""
    man = on_canvas(drawn_again(RECORDS + "step-up.png", 54, 20), (0, 0, 64, 64))
    man = without(man, (18, 36, 64, 64))
    shoe = on_canvas(drawn_again(RECORDS + "walking.png", 54), (34, 46, 44, 54))
    man = moved(stack(man, moved(shoe, -1, -10)), 15, 12)
    plate = moved(part(art("OverheadPressBarbell"), (6, 0, 19, 14), is_metal), -4, 38)
    load = painted(empty(), {**block(0, 52, 20, 55), **block(7, 34, 9, 40)})
    return centred(stack(load, plate, line((19, 52), (34, 31), HANDLE, HANDLE), line((20, 52), (35, 31), SHADE, SHADE), man))


def single_calf_machine():
    top = part(calf_raise(False), (0, 0, 64, 30))
    top = without(top, (0, 24, 26, 30), (37, 24, 64, 30), only=lambda pixel: not is_skin(pixel))
    return calf_machine(stack(moved(single_calf_legs(), 2, 0), moved(top, 1)))


def elliptical():
    man = on_canvas(drawn_again(RECORDS + "walking.png", 54), (0, 0, 54, 54))
    man = without(man, (0, 52, 15, 54), (20, 52, 32, 54), (43, 50, 54, 54), only=is_metal)
    wheel = part(art("GymBike"), (38, 39, 58, 57), is_metal)
    pedals = {**block(8, 53, 50, 55), **block(3, 60, 62, 62), **block(6, 55, 8, 60)}
    pole = {**block(50, 12, 53, 46), **block(45, 9, 54, 13)}
    lever = stack(line((39, 19), (50, 46), HANDLE, HANDLE), line((40, 19), (51, 46), SHADE, SHADE))
    return centred(stack(painted(empty(), pole), moved(wheel, 5, 3), painted(empty(), pedals), lever, man))


def outlined(picture, colour=(20, 20, 22)):
    """A dark line round it, to stand clear of what is behind."""
    edge = {(x + dx, y + dy): colour for x in range(1, 63) for y in range(1, 63) if picture.getpixel((x, y))[3]
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)) if not picture.getpixel((x + dx, y + dy))[3]}
    return painted(picture, edge)


def fist(left, top):
    return {(left + x, top + y): OUTLINE if x in (0, 4) or y == 4 else SHADED_SKIN if y == 0 else SHADED_SKIN if x == 3 or y == 3 else SKIN
            for x in range(5) for y in range(5) if (x, y) not in ((0, 0), (4, 0), (0, 4), (4, 4))}


def spider_barbell():
    """At the start of the curl, the arms hanging straight down from the bench."""
    man = on_canvas(drawn_again(RECORDS + "spider-curl-dumbbell.png", 54), (0, 0, 54, 54))
    man = without(without(man, (34, 23, 54, 33), only=is_metal), (37, 24, 42, 30), (47, 23, 54, 30))
    man = without(man, (31, 27, 37, 30), (42, 26, 48, 30))
    lunge = on_canvas(drawn_again(RECORDS + "lunge-dumbbell.png", 54), (0, 0, 54, 54))
    arm = part(lunge, (19, 26, 25, 36), lambda pixel: is_skin(pixel) and not is_red(pixel))
    arm = without(arm, (24, 27, 25, 36), only=lambda pixel: pixel[1] < 60 and pixel[0] > 90)
    weights = art("OverheadPressBarbell")
    near, far = part(weights, (6, 0, 19, 14), is_metal), part(weights, (45, 0, 58, 14), is_metal)
    held = stack(moved(arm, 23, -2), moved(arm, 11, -1), man, moved(far, 5, 28), bar((26, 52), y=34), outlined(moved(near, 7, 28)))
    return centred(painted(held, {**fist(31, 32), **fist(43, 32)}))


def lateral_raise_machine():
    man = without(art("SeatedLateralRaiseDumbbell"), (0, 10, 13, 26), (54, 10, 64, 26))
    man = without(man, (0, 10, 16, 26), (50, 10, 64, 26), only=is_metal)
    levers = {**block(8, 20, 26, 23), **block(39, 20, 57, 23), **block(10, 13, 12, 21), **block(53, 13, 55, 21)}
    tower = without(part(art("LegExtensionMachine"), (19, 0, 36, 46), is_metal), (19, 32, 36, 46))
    return centred(stack(moved(tower, 5, 0), moved(part(tower, (19, 18, 36, 32)), 5, 14), painted(empty(), levers), man))


def shrug_machine():
    man = shrugging()
    lift = art("CleanPull")
    ends = stack(part(lift, (3, 26, 20, 43), is_metal), moved(part(lift, (46, 26, 62, 43), is_metal), 1))
    frame = {**block(17, 20, 20, 62), **block(47, 20, 50, 62), **block(12, 60, 55, 63), **block(17, 18, 50, 21)}
    return centred(stack(painted(empty(), frame), bar((19, 25), (41, 48), y=36), moved(ends, 0, 2), man))


def beam(*box):
    return painted(empty(), block(*box))


def plate():
    """The round plate of the weighted twist, at 0, 0. 15 wide, 18 high."""
    return moved(part(art("RussianTwistWeighted"), (3, 36, 17, 54), is_metal), -3, -36)


def belt_plate():
    return moved(part(art("PullUpWeighted"), (27, 37, 36, 49), is_metal), -27, -37)


def held(x, y):
    """A dumbbell with the middle of its handle at this place."""
    return moved(dumbbell(), x - 25, y - 4)


def chin_weighted():
    man = art("ChinUp")
    frame = part(man, (0, 0, 14, 64)), part(man, (50, 0, 64, 64)), part(man, (14, 0, 50, 28))
    return stack(*frame, moved(part(art("PullUpWeighted"), (16, 26, 44, 60)), -2, 1))


def decline_dumbbell():
    man = without(art("DeclineBenchPress"), (0, 12, 13, 29), (13, 18, 38, 23), only=is_metal)
    man = without(man, (36, 12, 47, 28), only=is_metal)
    hip = {}
    for y in range(16, 30):  # the shorts, and the thigh that leaves them
        for x in range(max(34, 41 - (y - 16) * 2 // 3), min(46, 40 + (y - 14) * 2 // 3)):
            hip[(x, y)] = SHORTS
        hip[(max(34, 41 - (y - 16) * 2 // 3), y)] = DARK_SHORTS
    for y in range(15, 23):
        for x in range(41 + max(0, y - 17), 47):
            hip[(x, y)] = SHADED_SKIN if y > 20 or x == 41 + max(0, y - 17) else SKIN
        hip[(40 + max(0, y - 17), y)] = OUTLINE
    return stack(painted(empty(), hip), man, held(32, 20), held(16, 20), part(man, (13, 17, 20, 23), is_skin), part(man, (29, 17, 35, 23), is_skin))


def decline_smith():
    return stack(smith(), moved(art("DeclineBenchPress"), 0, 6))


def on_chest(name, at, hand):
    """A plate hugged to the chest, the fingers round its edge."""
    return centred(stack(art(name), outlined(moved(plate(), *at)), painted(empty(), fist(*hand))))


def floor_dumbbell():
    man = without(art("FloorPress"), (0, 10, 64, 29), only=is_metal)
    return centred(stack(man, held(42, 19), held(21, 19), part(man, (18, 16, 25, 22), is_skin), part(man, (38, 16, 45, 22), is_skin)))


def thrust_barbell():
    """The bar lies across the hips, away from us: its near plate stands before him, its far one behind."""
    return centred(stack(moved(plate(), 47, 8), art("HipThrust"), bar((37, 52), y=22), outlined(moved(plate(), 27, 13))))


def thrust_smith():
    man = moved(art("HipThrust"), 0, 6)
    near, far = beam(33, 3, 37, 60), beam(53, 1, 56, 56)
    top, feet = beam(33, 1, 56, 4), stack(beam(28, 59, 44, 62), beam(49, 55, 62, 58))
    return stack(far, moved(plate(), 48, 14), man, top, bar((36, 53), y=28), near, feet, outlined(moved(plate(), 27, 19)))


def reaching(start):
    """The straight arm of the arm circles, from here to its fist."""
    return part(art("ArmCircles"), (start, 13, 57, 20), lambda pixel: is_skin(pixel) and not is_red(pixel))


def thrust_dumbbell():
    return centred(stack(art("HipThrust"), moved(reaching(42), -21, 7), held(40, 22), painted(empty(), fist(38, 19))))


def thrust_single_dumbbell():
    return centred(stack(moved(reaching(44), -24, 7), art("SingleLegHipThrust"), held(33, 21), painted(empty(), fist(31, 18))))


def rear_delt_machine():
    seat = without(art("SeatedRow"), (18, 0, 58, 32), (7, 17, 24, 31))
    seat = without(seat, (43, 30, 49, 34), only=is_metal)
    small = drawn_again(RECORDS + "rear-delt-reverse-fly.png", 78)
    man = empty()
    man.paste(small.crop((7, 9, 71, 40)), (0, 0))
    man = part(man, (3, 0, 60, 31), lambda pixel: is_skin(pixel) or pixel[0] > pixel[2] + 8)
    grips = [beam(4, 17, 6, 26), beam(59, 17, 61, 26)]
    return centred(stack(seat, *grips, moved(man, 2, 4)))


def recumbent():
    """The man and seat of the horizontal leg press, his feet at the wheel of the gym bike."""
    seat = without(art("LegPressHorizontal"), (49, 0, 64, 64), (43, 0, 49, 19), (43, 29, 49, 40))
    foot = part(seat, (42, 18, 49, 30))
    wheel = moved(part(art("GymBike"), (38, 39, 57, 58), is_metal), 7, -20)
    return stack(seat, beam(53, 6, 56, 20), beam(47, 4, 57, 9), beam(40, 47, 58, 51), beam(53, 36, 57, 52), wheel, line((48, 25), (54, 28), HANDLE, HANDLE), foot)


def seal_dumbbell():
    man = without(art("SealRow"), (0, 32, 10, 48), (10, 38, 55, 41), (42, 32, 54, 47), only=is_metal)
    man = stack(beam(46, 33, 50, 48), beam(10, 33, 14, 48), man)
    return centred(stack(man, held(37, 39), held(20, 39), part(man, (17, 36, 24, 42), is_skin), part(man, (34, 36, 40, 42), is_skin)))


def side_bend_dumbbell():
    man = art("SideBend")
    return centred(stack(man, held(27, 41), part(man, (24, 36, 30, 43), is_skin)))


def single_leg_deadlift_dumbbell():
    man = without(art("SingleLegRomanianDeadlift"), (15, 33, 31, 49), (36, 33, 64, 49), only=is_metal)
    for x in range(30, 38):  # the bar ran across his shin
        for y in range(38, 42):
            man.putpixel((x, y), man.getpixel((x, 37)))
    return centred(stack(held(50, 42), man, held(43, 42), part(man, (40, 37, 46, 42), is_skin)))


def sprint():
    man = art("Treadmill")
    man = stack(part(man, (0, 0, 43, 64), is_skin), part(man, (0, 0, 36, 45)), part(man, (28, 45, 40, 51)))
    man = without(man, (0, 49, 28, 64), (40, 22, 64, 64))
    return centred(man)


def sumo_barbell():
    legs = on_canvas(drawn_again(RECORDS + "sumo-squat.png", 51), (0, 27, 51, 51))
    top = without(part(art("SquatBarbell"), (0, 0, 64, 33)), (0, 30, 24, 33), (36, 32, 64, 33))
    return centred(stack(moved(legs, 5, 5), top))


def sumo_kettlebell():
    """The sumo squat, with the bell of the goblet squat held at the chest."""
    return stack(art("SumoSquat"), moved(part(art("KettlebellGobletSquat"), (35, 11, 46, 32), is_metal), -4, 1))


def sumo_dumbbell():
    """The sumo squat, with the dumbbell of the goblet squat upright at the chest, the fingers round its handle."""
    weight = moved(part(art("GobletSquat"), (35, 14, 43, 32), is_metal), -4, 1)
    fingers = {**{(x, y): SKIN if x in (32, 37) else SHADED_SKIN for x in (31, 32, 37, 38) for y in (21, 22, 23)},
               **{(x, 24): OUTLINE for x in (31, 32, 37, 38)}}
    return stack(art("SumoSquat"), weight, painted(empty(), fingers))


def dip_weighted():
    chain = {(28, y): HANDLE if y % 2 else SHADE for y in range(31, 46)}
    return stack(art("TricepsDip"), painted(empty(), chain), moved(belt_plate(), 24, 45))


def extension_dumbbell():
    man = without(art("TricepsExtension"), (0, 0, 28, 20))
    weight = part(art("SeatedTricepsPress"), (18, 0, 28, 16), is_metal)
    return centred(stack(man, moved(weight, 5, 8), part(man, (27, 5, 31, 12), is_skin)))


def extension_suspension():
    small = empty()
    small.paste(drawn_again(RECORDS + "overhead-triceps-extension.png", 58, 14), (0, 0))
    man = stack(part(small, (30, 8, 62, 35), lambda pixel: not is_metal(pixel)), part(small, (38, 33, 51, 47)),
                part(small, (26, 42, 52, 64), lambda pixel: not is_metal(pixel)), part(small, (23, 53, 33, 62)), part(small, (40, 58, 51, 64)))
    return moved(stack(straps(((44, 12), (12, 0)), ((47, 11), (20, 0))), man), -4, 0)


def kickback_dumbbell():
    man = without(art("TricepsKickback"), (34, 30, 64, 64), (49, 0, 64, 64))
    man = without(man, (0, 26, 12, 34), only=is_metal)
    man = filled(man, (12, 26, 25, 38), SHORTS, only=lambda pixel: is_metal(pixel) and pixel[0] > 74)
    man = filled(man, (24, 34, 33, 45), SKIN, only=lambda pixel: pixel[3] and pixel[0] > 74 and pixel[0] - pixel[2] < 60)
    man = moved(without(man, (28, 40, 42, 46), only=is_metal), 5)
    return centred(stack(man, held(9, 27), part(man, (5, 20, 12, 29), is_skin)))


def upright(kind):
    man = without(art("UprightRow"), (0, 10, 21, 28), (42, 10, 64, 28), only=is_metal)
    man = filled(man, (20, 17, 43, 20), SKIN)
    hands = stack(part(man, (20, 14, 26, 21), is_skin), part(man, (39, 14, 43, 21), is_skin))
    if kind == "dumbbell":
        return centred(stack(man, held(39, 20), held(23, 20), hands))
    man = stack(moved(man, -10), moved(bar((17, 48), y=18), -10), moved(hands, -10))
    stand = part(art("SingleArmCurl"), (42, 0, 60, 64))
    chain = {(21 + round(step * 23 / 30), 20 + step): HANDLE if step % 2 else SHADE for step in range(31)}
    return centred(stack(stand, man, painted(empty(), chain)))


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
    "crunch": crunch,
    "standing-calf-raise": lambda: calf_raise(False),
    "standing-calf-raise-dumbbell": lambda: calf_raise(True),
    "russian-twist-bodyweight": russian_twist,
    "jumping-jack": jumping_jack,
    "high-knees": high_knees,
    "jump-rope": jump_rope,
    "battle-ropes": battle_ropes,
    "wall-ball": wall_ball,
    "kettlebell-turkish-get-up": get_up,
    "hip-abduction-machine": hip_abduction_machine,
    "hip-adduction-machine": hip_adduction_machine,
    "standing-calf-raise-machine": calf_raise_machine,
    "preacher-curl-machine": preacher_machine,
    "bench-press-smith-machine": bench_smith,
    "deadlift-trap-bar": trap_bar,
    "lateral-raise-machine": lateral_raise_machine,
    "bulgarian-split-squat-barbell": split_squat_barbell,
    "muscle-up": muscle_up,
    "stair-machine": stair_machine,
    "elliptical-trainer": elliptical,
    "sled-push": sled_push,
    "sled-pull": sled_pull,
    "ski-erg": ski_erg,
    "boxing": boxing,
    "shrug-cable": shrug_cable,
    "front-raise-cable": front_raise_cable,
    "front-raise-barbell": front_raise_barbell,
    "hip-abduction-cable": hip_abduction_cable,
    "hip-adduction-cable": hip_adduction_cable,
    "front-raise-band": front_raise_band,
    "lateral-raise-band": lateral_raise_band,
    "hammer-curl-band": hammer_curl_band,
    "deadlift-band": deadlift_band,
    "lat-pulldown-band": pulldown_band,
    "bent-over-row-band": row_band,
    "squat-band": squat_band,
    "chest-press-band": chest_press_band,
    "chest-fly-band": chest_fly_band,
    "thruster-kettlebell": thruster_kettlebell,
    "kettlebell-high-pull": kettlebell_high_pull,
    "landmine-squat-and-press": landmine_press,
    "squat-row": squat_row,
    "squat-suspension": squat_suspension,
    "bicep-curl-suspension": curl_suspension,
    "front-raise-suspension": front_raise_suspension,
    "chest-fly-suspension": fly_suspension,
    "spider-curl-barbell": spider_barbell,
    "shrug-machine": shrug_machine,
    "single-leg-standing-calf-raise-machine": single_calf_machine,
    "single-leg-standing-calf-raise-barbell": single_calf_barbell,
    "chin-up-weighted": chin_weighted,
    "decline-bench-press-dumbbell": decline_dumbbell,
    "decline-bench-press-smith-machine": decline_smith,
    "decline-crunch-weighted": lambda: on_chest("DeclineCrunch", (12, 12), (23, 19)),
    "sit-up-weighted": lambda: on_chest("SitUp", (18, 15), (29, 22)),
    "floor-press-dumbbell": floor_dumbbell,
    "hip-thrust-barbell": thrust_barbell,
    "hip-thrust-smith-machine": thrust_smith,
    "hip-thrust-dumbbell": thrust_dumbbell,
    "single-leg-hip-thrust-dumbbell": thrust_single_dumbbell,
    "rear-delt-reverse-fly-machine": rear_delt_machine,
    "recumbent-bike": recumbent,
    "seal-row-dumbbell": seal_dumbbell,
    "side-bend-dumbbell": side_bend_dumbbell,
    "single-leg-romanian-deadlift-dumbbell": single_leg_deadlift_dumbbell,
    "sprints": sprint,
    "sumo-squat-barbell": sumo_barbell,
    "sumo-squat-dumbbell": sumo_dumbbell,
    "sumo-squat-kettlebell": sumo_kettlebell,
    "triceps-dip-weighted": dip_weighted,
    "triceps-extension-dumbbell": extension_dumbbell,
    "triceps-extension-suspension": extension_suspension,
    "triceps-kickback-dumbbell": kickback_dumbbell,
    "upright-row-dumbbell": lambda: upright("dumbbell"),
    "upright-row-cable": lambda: upright("cable"),
}

if __name__ == "__main__":
    folder = Path(sys.argv[1])
    folder.mkdir(parents=True, exist_ok=True)
    for name, draw in PICTURES.items():
        draw().save(folder / f"{name}-64.png")
