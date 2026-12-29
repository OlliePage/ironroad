"""Make the llama's scarf and the withy's wreath as bag pictures, from the paintings that show them being worn.

    <python with numpy and Pillow> tools/art/visitor_keepsakes.py

The scarf is cut out of the llama's painting along its own dark outline. The llama's neck hid the far side of its top
loop, so that side is the near side turned over and put in shade. The wreath is too small in the withy's painting to cut
out, so it is drawn here: withies twisted round a ring, with willow leaves, in the colours of the painting. No image model
and no app is used. The two pictures go beside the paintings; tools/art/visitor_art.py then puts them into the app.
"""
from collections import deque
import math
from pathlib import Path
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

import picture_label

SOURCE = Path(__file__).resolve().parents[2] / "design/concepts/random-events/2026-12-28-visitor-choices"
SIZE = 980

INK = (46, 24, 14)                   # the dark brown line round every reward

# ---- the scarf

K = 4                               # the painting is worked on at four times its size
BOX = (470, 230, 710, 640)          # the part of the painting that holds the scarf
DARK = 92                           # darker than this is the painting's own outline
# Round the scarf, a little outside its outline. The neck and the pale end are followed exactly instead.
NECK = [(655, 317), (652, 322), (651, 329), (647, 337), (640, 343.5), (630, 349), (620, 352.5), (610, 354), (600, 354.5),
        (590, 353), (580, 351), (570, 348), (560, 344), (550, 339.5), (540, 334), (530, 327), (520, 318.5), (512, 310), (508, 302)]
AROUND = [(505, 291), (500, 291), (492, 304), (493, 315), (487, 326), (489, 338), (482, 348), (477, 358), (476, 372),
          (474, 382), (480, 396), (492, 410), (510, 424), (530, 435), (550, 442), (572, 447), (574, 470), (574, 500),
          (574.5, 540), (571, 560), (570, 581), (600, 582.5), (631, 580), (634, 590), (630.5, 623), (640, 632), (662, 629),
          (680, 618), (690, 608), (694, 602), (691, 592), (684, 574), (679.5, 561), (675, 538), (669.5, 510), (662, 470),
          (654.5, 430), (664, 424), (672, 408), (675, 392), (671, 376), (664, 366), (668, 352), (663, 336), (662, 326)] + NECK
EXACT = [(506, 285, 657, 357), (652, 431, 700, 572)]
# The top loop on its own: its lower line, right to left, under the neck's edge.
TOP_LOOP = [(505, 293), (497, 294), (495, 303), (500, 312), (508, 325), (520, 340), (540, 357), (560, 367), (580, 373),
            (600, 375.5), (620, 373), (640, 364), (652, 352), (659, 340), (663, 328), (660, 318)]
ENDS = ((501, 305), (657, 327))     # where the top loop goes behind the neck
FLATTER = .60                       # how high the far side stands, against how low the near side hangs


def at(points):
    return [((x - BOX[0]) * K, (y - BOX[1]) * K) for x, y in points]


def filled(size, points):
    mask = Image.new("L", size, 0)
    ImageDraw.Draw(mask).polygon(points, fill=255)
    return mask


def cut_scarf(picture):
    """How solid each pixel is: inside the line round the scarf, and inside the painting's outline."""
    wide, high = picture.size
    rough = filled(picture.size, at(AROUND))
    out = np.asarray(rough) == 0
    light = np.asarray(picture.convert("L")).astype(int)
    reach = np.asarray(Image.fromarray((out * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(33))) > 0
    for left, top, right, bottom in EXACT:
        (x0, y0), (x1, y1) = at([(left, top), (right, bottom)])
        reach[y0:y1, x0:x1] = False
    queue = deque(zip(*np.nonzero(out & reach)))
    while queue:
        y, x = queue.popleft()
        for ny, nx in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
            if 0 <= ny < high and 0 <= nx < wide and not out[ny, nx] and reach[ny, nx] and light[ny, nx] > DARK:
                out[ny, nx] = True
                queue.append((ny, nx))
    solid = Image.fromarray((~out * 255).astype(np.uint8))
    return solid.filter(ImageFilter.MinFilter(9)).filter(ImageFilter.MaxFilter(9)).filter(ImageFilter.MedianFilter(9))


def outlined(picture, solid, width):
    """The picture inside an even dark line, half in and half out of its edge."""
    soft = solid.filter(ImageFilter.GaussianBlur(3)).point(lambda v: 255 if v > 127 else 0)
    outer = soft.filter(ImageFilter.MaxFilter(width | 1)).filter(ImageFilter.GaussianBlur(1.6))
    inner = soft.filter(ImageFilter.MinFilter((width // 2) | 1)).filter(ImageFilter.GaussianBlur(1.6))
    whole = Image.composite(picture.convert("RGB"), Image.new("RGB", picture.size, INK), inner).convert("RGBA")
    whole.putalpha(outer)
    return whole


def scarf():
    picture = Image.open(SOURCE / "floating-llama.png").convert("RGB").crop(BOX)
    picture = picture.resize((picture.width * K, picture.height * K), Image.Resampling.LANCZOS)
    solid = cut_scarf(picture)
    # Where sky still shows between the strands of the pale fringe, put it in shade.
    px = np.asarray(picture).astype(float).copy()
    (x0, y0), (x1, y1) = at([(630, 578), (700, 634)])
    fringe = px[y0:y1, x0:x1]
    sky = Image.fromarray(((fringe[..., 2] > fringe[..., 0] * .72) * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(7))
    share = np.asarray(sky.filter(ImageFilter.GaussianBlur(1.5)))[..., None] / 255
    fringe += (np.array(INK) - fringe) * share
    picture = Image.fromarray(px.astype(np.uint8))
    near = outlined(picture, solid, 7)

    # The far side: the near side of the top loop, turned over the line between its ends, flatter, in shade.
    (ax, ay), (bx, by) = at(ENDS)
    along = np.array([bx - ax, by - ay]) / math.hypot(bx - ax, by - ay)
    up = np.array([-along[1], along[0]])
    turn = np.outer(along, along) - np.outer(up, up) / FLATTER     # from the far side back to the painting
    shift = np.array([ax, ay]) - turn @ np.array([ax, ay])
    affine = (turn[0, 0], turn[0, 1], shift[0], turn[1, 0], turn[1, 1], shift[1])
    loop = filled(picture.size, at(NECK + TOP_LOOP))
    shade = np.asarray(picture).astype(float) * (.50, .42, .44)
    far = Image.fromarray(shade.astype(np.uint8)).transform(picture.size, Image.Transform.AFFINE, affine, Image.Resampling.BICUBIC)
    far = outlined(far, loop.transform(picture.size, Image.Transform.AFFINE, affine, Image.Resampling.BICUBIC), 7)
    return Image.alpha_composite(far, near)


def framed(item):
    """In the middle of a clear square, as large as the other rewards were painted."""
    item = item.crop(item.getchannel("A").point(lambda a: 255 if a > 16 else 0).getbbox())
    scale = SIZE * .86 / max(item.size)
    item = item.convert("RGBa").resize([round(side * scale) for side in item.size], Image.Resampling.LANCZOS).convert("RGBA")
    square = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    square.paste(item, ((SIZE - item.width) // 2, (SIZE - item.height) // 2))
    return square


# ---- the wreath

FINE = 3                            # it is drawn at three times its size
MIDDLE, ACROSS, TALL = (490, 500), 262, 196     # a ring seen a little from above, as it sits on a head
SEEN, RISE = TALL / ACROSS, math.sqrt(1 - (TALL / ACROSS) ** 2)    # how much of the ground, and of a height, shows
NEARER = ACROSS * RISE / 27         # how much nearer one side of the ring is, in thicknesses of the twist
WITHIES, TWISTS = 5, 6
BARK = [(74, 42, 22), (112, 68, 36), (156, 101, 55), (203, 148, 88)]
LEAF = [(50, 64, 26), (88, 106, 38), (134, 150, 58), (186, 194, 98)]
OLD_LEAF = [(44, 54, 28), (72, 88, 38), (106, 122, 52), (150, 162, 80)]
TOWARDS_LIGHT = (-.55, -.83)        # light comes from the upper left


def on_ring(turn, off=0.0, lift=0.0):
    """A point round the ring: `off` further out, `lift` higher. A turn of a quarter is the near side."""
    return (MIDDLE[0] + (ACROSS + off) * math.cos(turn), MIDDLE[1] + (TALL + off * SEEN) * math.sin(turn) - lift * RISE)


def ribbon(points, widths):
    """The outline of a stroke whose width changes along it."""
    left, right = [], []
    for i, (x, y) in enumerate(points):
        (x0, y0), (x1, y1) = points[max(0, i - 1)], points[min(len(points) - 1, i + 1)]
        long = math.hypot(x1 - x0, y1 - y0) or 1
        nx, ny = -(y1 - y0) / long * widths[i], (x1 - x0) / long * widths[i]
        left.append(((x + nx) * FINE, (y + ny) * FINE))
        right.append(((x - nx) * FINE, (y - ny) * FINE))
    return left + right[::-1]


def moved(points, by):
    """Shifted across itself, to the side the light is on, and never along itself."""
    out = []
    for i, (x, y) in enumerate(points):
        (x0, y0), (x1, y1) = points[max(0, i - 1)], points[min(len(points) - 1, i + 1)]
        long = math.hypot(x1 - x0, y1 - y0) or 1
        nx, ny = -(y1 - y0) / long, (x1 - x0) / long
        lit = nx * TOWARDS_LIGHT[0] + ny * TOWARDS_LIGHT[1]
        out.append((x + nx * lit * by, y + ny * lit * by))
    return out


def withy_piece(pen, points, half, near):
    """A short length of one withy: its dark edges, its bark, then the light along its upper side."""
    count = len(points)
    pen.polygon(ribbon(points[1:-1], [half + 4.4] * (count - 2)), fill=INK)
    dim = .72 + .28 * near
    for shift, width, tone in ((0, half, 0), (half * .16, half * .78, 1), (half * .34, half * .46, 2), (half * .5, half * .16, 3)):
        colour = tuple(round(c * dim) for c in BARK[tone])
        pen.polygon(ribbon(moved(points, shift), [width] * count), fill=colour)


def leaf(pen, root, heading, long, wide, bend, tones, near):
    """A slim willow leaf: dark edge, a shaded half, a lit half, and its rib."""
    steps = 26
    spine = []
    x, y = root
    for i in range(steps + 1):
        spine.append((x, y))
        angle = heading + bend * i / steps
        x, y = x + math.cos(angle) * long / steps, y + math.sin(angle) * long / steps
    # Widest a third of the way along, drawn out to a point.
    widths = [wide * (math.sin(math.pi * min(1, (i / steps) ** .72)) ** .9 + .04) for i in range(steps + 1)]
    pen.polygon(ribbon(spine, [w + 4.0 for w in widths]), fill=INK)
    dim = .74 + .26 * near
    dark, mid, lit, bright = (tuple(round(c * dim) for c in tone) for tone in tones)
    pen.polygon(ribbon(spine, widths), fill=dark)
    nx, ny = -math.sin(heading + bend / 2), math.cos(heading + bend / 2)
    side = 1 if nx * TOWARDS_LIGHT[0] + ny * TOWARDS_LIGHT[1] > 0 else -1

    def half(share):
        edge = []
        for i, (px, py) in enumerate(spine):
            (x0, y0), (x1, y1) = spine[max(0, i - 1)], spine[min(steps, i + 1)]
            size = math.hypot(x1 - x0, y1 - y0) or 1
            edge.append(((px - (y1 - y0) / size * widths[i] * share * side) * FINE, (py + (x1 - x0) / size * widths[i] * share * side) * FINE))
        return edge

    middle = [(px * FINE, py * FINE) for px, py in spine]
    pen.polygon(half(-.45) + middle[::-1], fill=mid)
    pen.polygon(half(1) + middle[::-1], fill=lit)
    pen.polygon(half(.86)[3:18] + half(.42)[3:18][::-1], fill=bright)
    # Fine veins, slanting on towards the point.
    for i in range(4, 19, 3):
        for share in (-.8, .8):
            (px, py), w = spine[i + 2], widths[i + 2] * share
            pen.line([middle[i], ((px + nx * w) * FINE, (py + ny * w) * FINE)], fill=mid if share * side > 0 else dark, width=FINE)
    pen.line(middle[:-3], fill=dark, width=round(1.7 * FINE), joint="curve")


def wreath():
    chance = random.Random(28)
    canvas = Image.new("RGBA", (SIZE * FINE, SIZE * FINE), (0, 0, 0, 0))
    pen = ImageDraw.Draw(canvas)
    jobs = []
    pieces = 84
    for strand in range(WITHIES):
        start = strand * 2 * math.pi / WITHIES

        def place(turn, start=start):
            lean = start + TWISTS * turn
            near = (math.sin(turn) + 1) / 2
            size = .82 + .24 * near
            return on_ring(turn, 27 * math.cos(lean) * size, 25 * math.sin(lean) * size), math.cos(lean) * math.sin(turn) * RISE + math.sin(lean) * SEEN

        for i in range(pieces):
            turn = 2 * math.pi * i / pieces
            near = (math.sin(turn) + 1) / 2
            points = [place(turn + 2 * math.pi / pieces * (k / 6 - .5) * 1.7)[0] for k in range(7)]
            jobs.append((math.sin(turn) * NEARER + place(turn)[1], "withy", (points, 14 * (.84 + .22 * near), near)))
    # A few cut ends stick out of the twist.
    for turn, away, long in ((.35, .5, 62), (1.25, -.35, 70), (2.5, .45, 66), (3.6, .3, 58), (4.5, .5, 50), (5.6, .4, 56)):
        near = (math.sin(turn) + 1) / 2
        heading = math.atan2(math.sin(turn) * .8, math.cos(turn)) + math.pi / 2 - away - .35
        x, y = on_ring(turn, 14, 8)
        points = [(x + math.cos(heading - .5 * k / 9) * long * k / 9, y + math.sin(heading - .5 * k / 9) * long * k / 9) for k in range(10)]
        jobs.append((math.sin(turn) * NEARER - .4, "withy", (points, 7 * (.84 + .2 * near), near)))
    leaves = 30
    for i in range(leaves):
        turn = 2 * math.pi * (i + chance.uniform(-.25, .25)) / leaves
        near = (math.sin(turn) + 1) / 2
        outwards = math.atan2(math.sin(turn) * .8, math.cos(turn))
        for side, lean, long, over in ((1, .95, 176, -1.7), (1, .42, 150, 1.5), (-1, 2.05, 104, 1.3 if i % 2 else -1.5)):
            # They lie along the ring, in the way it turns, and spread out from it.
            heading = outwards + math.pi / 2 - lean + chance.uniform(-.2, .2)
            root = on_ring(turn + chance.uniform(-.06, .06), 12 * side, 6)
            tones = LEAF if chance.random() < .65 else OLD_LEAF
            size = .80 + .26 * near
            jobs.append((math.sin(turn) * NEARER + over, "leaf", (root, heading, long * size * chance.uniform(.82, 1.1),
                         19 * size * chance.uniform(.86, 1.08), chance.uniform(-.1, .5) * side, tones, near)))
    for _, kind, how in sorted(jobs, key=lambda job: job[0]):
        (withy_piece if kind == "withy" else leaf)(pen, *how)
    canvas = canvas.filter(ImageFilter.GaussianBlur(1.1)).resize((SIZE, SIZE), Image.Resampling.LANCZOS)
    # Broad, uneven light as from a brush, and a little less of it towards the lower right.
    rough = np.random.default_rng(28).random((49, 49)) * 255
    brush = np.asarray(Image.fromarray(rough.astype(np.uint8)).resize((SIZE, SIZE), Image.Resampling.BICUBIC)).astype(float) / 255
    down, across = np.mgrid[0:SIZE, 0:SIZE] / SIZE
    light = 1.12 - .22 * (across * .55 + down * .45) + (brush - .5) * .20
    px = np.asarray(canvas).astype(float).copy()
    px[..., :3] = np.clip(px[..., :3] * light[..., None], 0, 255)
    return Image.fromarray(px.astype(np.uint8), "RGBA")


def main():
    framed(scarf()).save(SOURCE / "reward-scarf.png", optimize=True)
    # Pieces of a picture that an image model made, put together here, so it goes on saying so. The wreath is all ours.
    picture_label.label(SOURCE / "reward-scarf.png", picture_label.KINDS["part"],
                        picture_label.read(SOURCE / "floating-llama.png")["credit"])
    framed(wreath()).save(SOURCE / "reward-wreath.png", optimize=True)


if __name__ == "__main__":
    main()
