"""Draws the walk of the run scene: twelve drawings, 72 by 56 each, of one stride (two steps).

    python3 tools/art/train_walk_strip.py

Head, chest and shorts are cut from the app's own walking picture. Arms and legs hang on joints and take the running
strip's colours. A foot on the ground goes back by the same amount in every drawing, so it stays where it was put down.
Needs Pillow. Run train_run_assets.py afterwards.
"""
from math import acos, atan2, cos, hypot, pi, radians, sin
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "app/sources/Shared/ExercisePictures.xcassets/ExerciseWalking.imageset/ExerciseWalking.png"
OUT = ROOT / "design/concepts/train/art/walker.png"
WIDTH, HEIGHT, DRAWINGS, FINE = 72, 56, 12, 8
# One stride in art pixels. The road goes by at 29 to the metre: JourneyKit.walking.metresPerCycle is this over 29.
STRIDE = 40.6
GROUND = 55.0
THIGH, SHIN, ANKLE = 12.6, 11.8, 3.0
UPPER_ARM, FOREARM = 8.6, 7.6
LINE, SHADOW = (52, 24, 10), (170, 102, 48)
NEAR, FAR = ((243, 174, 92), (222, 148, 75)), ((229, 158, 80), (200, 129, 63))
CLOTH, SHOE, SOLE, SOCK = ((60, 60, 64), (46, 46, 49)), ((58, 58, 62), (42, 42, 45)), (150, 150, 155), (176, 176, 180)


def between(points: list[tuple[float, float]], at: float) -> float:
    """A smooth way through `points`, (share of the stride, value), that ends as it starts."""
    at %= 1
    points = points + [(points[0][0] + 1, points[0][1])]
    for (a, one), (b, two) in zip(points, points[1:]):
        if a <= at <= b:
            share = (1 - cos(pi * (at - a) / (b - a))) / 2
            return one + (two - one) * share
    return points[0][1]


def foot(at: float) -> tuple[float, float, float]:
    """Of an ankle: how far before the hip, how far over the ground, and the foot's tilt, toes up being more than nothing."""
    at %= 1
    stance, front = 7.2 / 12, 11.6
    tilt = between([(0, 20), (0.1, 0), (0.36, 0), (0.5, -22), (0.6, -52), (0.74, -28), (0.86, 6), (0.95, 20)], at)
    # The heel, or the ball of the foot once the heel has left the ground, is what stays put.
    lift = ANKLE + max(0.0, sin(radians(-tilt))) * 6.2 + max(0.0, sin(radians(tilt))) * 1.2
    if at < stance:
        return front - STRIDE * at + max(0.0, 1 - cos(radians(tilt))) * (5 if tilt < 0 else 0), lift, tilt
    share = (at - stance) / (1 - stance)
    start = front - STRIDE * stance + (1 - cos(radians(-52))) * 5
    swing = start + (front - start) * (1 - cos(pi * share)) / 2
    return swing, lift + 1.6 * sin(pi * share), tilt


def leg(hip: tuple[float, float], at: float):
    ahead, over, tilt = foot(at)
    ankle = (hip[0] + ahead, GROUND - over)
    reach = min(hypot(ankle[0] - hip[0], ankle[1] - hip[1]), THIGH + SHIN - 0.05)
    way = atan2(ankle[1] - hip[1], ankle[0] - hip[0])
    bend = acos((THIGH**2 + reach**2 - SHIN**2) / (2 * THIGH * reach))
    knee = (hip[0] + THIGH * cos(way - bend), hip[1] + THIGH * sin(way - bend))
    return knee, ankle, tilt


class Layer:
    """One part, drawn eight times as fine and then kept where it fills half a pixel."""

    def __init__(self):
        self.fine = Image.new("L", (WIDTH * FINE, HEIGHT * FINE), 0)
        self.draw = ImageDraw.Draw(self.fine)

    def limb(self, a, b, widths):
        steps = 40
        for step in range(steps + 1):
            share = step / steps
            place = share * (len(widths) - 1)
            low = min(int(place), len(widths) - 2)
            half = (widths[low] + (widths[low + 1] - widths[low]) * (place - low)) / 2 * FINE
            x, y = (a[0] + (b[0] - a[0]) * share) * FINE, (a[1] + (b[1] - a[1]) * share) * FINE
            self.draw.ellipse((x - half, y - half, x + half, y + half), fill=255)
        return self

    def shape(self, points):
        self.draw.polygon([(x * FINE, y * FINE) for x, y in points], fill=255)
        return self

    def pixels(self) -> set[tuple[int, int]]:
        small = self.fine.resize((WIDTH, HEIGHT), Image.Resampling.BOX).load()
        return {(x, y) for x in range(WIDTH) for y in range(HEIGHT) if small[x, y] >= 128}


def lay(on: dict, part: set, colours, edge=SHADOW):
    """A part over what is there: lit from the front and above, with a thin dark edge where it crosses something."""
    under = set(on)
    for x, y in part:
        behind = (x - 1, y) not in part or (x, y + 1) not in part
        on[x, y] = colours[1] if behind else colours[0]
    for x, y in part:
        for beside in ((x - 1, y), (x + 1, y)):
            if beside in under and beside not in part and on[beside] not in (CLOTH[0], CLOTH[1]):
                on[beside] = edge


def turned(points, at, tilt):
    turn = radians(-tilt)
    return [(at[0] + x * cos(turn) - y * sin(turn), at[1] + x * sin(turn) + y * cos(turn)) for x, y in points]


def lay_leg(on, hip, at, skin):
    knee, ankle, tilt = leg(hip, at)
    lay(on, Layer().limb(knee, ankle, [4.6, 5.5, 4.4, 2.9]).pixels(), skin)
    lay(on, Layer().limb(ankle, ankle, [3.1, 3.1]).pixels(), (SOCK, SOLE))
    lay(on, Layer().limb(hip, knee, [7.4, 6.8, 5.0]).pixels(), skin)
    shoe = Layer().shape(turned([(-3.2, -0.9), (1.6, -1.1), (6.4, 1.2), (6.9, 3.0), (-3.4, 3.0)], ankle, tilt)).pixels()
    lay(on, shoe, SHOE)
    for x, y in shoe:
        if (x, y + 1) not in shoe and tilt > -40:
            on[x, y] = SOLE
    middle = (hip[0] + (knee[0] - hip[0]) * 0.36, hip[1] + (knee[1] - hip[1]) * 0.36)
    lay(on, Layer().limb(hip, middle, [8.4, 8.6]).pixels(), CLOTH)


def lay_arm(on, shoulder, swing, skin):
    """`swing` is forwards. The elbow bends more in front than behind."""
    upper, lower = radians(swing), radians(swing + 22 + max(0.0, swing) * 0.9)
    elbow = (shoulder[0] + UPPER_ARM * sin(upper), shoulder[1] + UPPER_ARM * cos(upper))
    hand = (elbow[0] + FOREARM * sin(lower), elbow[1] + FOREARM * cos(lower))
    lay(on, Layer().limb(shoulder, elbow, [5.6, 5.2, 4.1]).limb(elbow, hand, [4.1, 4.1, 2.8]).limb(hand, hand, [4.0, 4.0]).pixels(), skin)


def body() -> dict:
    """Head, chest and shorts of the walking picture, at the runner's size, with both arms cut away."""
    picture = Image.open(SOURCE).convert("RGBA")
    keep = Image.new("L", picture.size, 0)
    ImageDraw.Draw(keep).polygon([(26, 0), (39, 0), (39, 10), (38, 13), (38, 19), (36, 22), (36, 33), (25, 33), (25, 27), (26, 22), (24, 16),
                                  (24, 12), (27, 10)], fill=255)
    cut = Image.new("RGBA", picture.size)
    cut.paste(picture, (0, 0), Image.composite(picture.getchannel("A"), Image.new("L", picture.size), keep))
    size = round(64 * SCALE)
    small = cut.resize((size, size), Image.Resampling.LANCZOS).load()
    kept = {(x, y): small[x, y][:3] for x in range(size) for y in range(size) if small[x, y][3] >= 140}
    # The picture marks the muscles that work in red, and a dark speck is left where the far arm met the neck.
    for (x, y), (red, green, blue) in kept.items():
        if red > 190 and green < 100:
            kept[x, y] = CLOTH[0]
        elif 9 <= y <= 14 and red < 90 and x > size * 0.5:
            kept[x, y] = SHADOW
    return kept


SCALE = 0.84


def drawing(number: int, torso: dict) -> Image.Image:
    at = number / DRAWINGS
    # Lowest with both feet down, highest over one of them.
    hip = (34.5, 28.9 + 0.7 * cos(4 * pi * (at - 0.04)))
    on: dict = {}
    swing = 25 * cos(2 * pi * at)
    down = round(hip[1] - 28.9 + 0.5)
    left = round(hip[0] - 31 * SCALE)
    # The chest turns a little against the hips: a shoulder goes with its arm.
    lay_arm(on, (hip[0] + 4.4 + 0.8 * sin(radians(swing)), 12.6 + down), swing, FAR)
    lay_leg(on, (hip[0] + 0.9, hip[1]), at + 0.5, FAR)
    lay_leg(on, (hip[0] - 0.9, hip[1]), at, NEAR)
    for (x, y), colour in torso.items():
        on[x + left, y + 1 + down] = colour
    lay_arm(on, (hip[0] - 4.6 - 1.6 * sin(radians(swing)), 12.8 + down), -swing, NEAR)
    out = Image.new("RGBA", (WIDTH, HEIGHT))
    for (x, y) in on:
        for beside in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
            if beside not in on and 0 <= beside[0] < WIDTH and 0 <= beside[1] < HEIGHT:
                out.putpixel(beside, (*LINE, 255))
    for (x, y), colour in on.items():
        if 0 <= x < WIDTH and 0 <= y < HEIGHT:
            out.putpixel((x, y), (*colour, 255))
    return out


def main():
    torso, strip = body(), Image.new("RGBA", (WIDTH * DRAWINGS, HEIGHT))
    for number in range(DRAWINGS):
        strip.paste(drawing(number, torso), (number * WIDTH, 0))
    strip.save(OUT, optimize=True)


if __name__ == "__main__":
    main()
