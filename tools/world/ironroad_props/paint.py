"""What each surface looks like, worked out point by point.

A surface is a function of a point in the piece's own frame. It gives a height,
from which the baker works out where light would catch and where it would sink,
and a colour. The colours were measured from the approved picture
(`design/style/map-framing.png`): what is written here is what its own light
shows, so a model drawn in a clear midday matches it.
"""
from __future__ import annotations

from dataclasses import dataclass

import numpy as np


# MARK: Colour

def linear(srgb) -> np.ndarray:
    c = np.asarray(srgb, float)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def screen(light) -> np.ndarray:
    c = np.clip(light, 0, None)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


def tint(hex_: int) -> np.ndarray:
    return linear(np.array([hex_ >> 16, hex_ >> 8 & 255, hex_ & 255]) / 255)


def step(low: float, high: float, x) -> np.ndarray:
    t = np.clip((x - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


def ramp(x, *colours: int) -> np.ndarray:
    """From the first colour at 0 to the last at 1."""
    table = np.array([tint(c) for c in colours])
    at = np.clip(x, 0, 1) * (len(table) - 1)
    low = np.minimum(at.astype(int), len(table) - 2)
    part = (at - low)[:, None]
    return table[low] * (1 - part) + table[low + 1] * part


def blend(under: np.ndarray, over, amount) -> np.ndarray:
    return under + (np.asarray(over) - under) * np.asarray(amount)[..., None]


# MARK: Noise

def _hash(x, y, z, seed: int) -> np.ndarray:
    h = (x.astype(np.uint32) * np.uint32(374761393) + y.astype(np.uint32) * np.uint32(668265263)
         + z.astype(np.uint32) * np.uint32(2147483647) + np.uint32((seed * 144665 + 1013) & 0xFFFFFFFF))
    h = (h ^ (h >> np.uint32(13))) * np.uint32(1274126177)
    h = (h ^ (h >> np.uint32(15))) * np.uint32(2246822519)
    return h ^ (h >> np.uint32(16))


def noise(q: np.ndarray, seed: int = 0) -> np.ndarray:
    """Smooth noise from about -1 to 1, one lump to a unit."""
    cell = np.floor(q).astype(np.int64)
    part = (q - cell).astype(np.float32)
    ease = part * part * part * (part * (part * 6 - 15) + 10)
    total = np.zeros(len(q), np.float32)
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                h = _hash(cell[:, 0] + dx, cell[:, 1] + dy, cell[:, 2] + dz, seed)
                gx = (h & 1023).astype(np.float32) / 511.5 - 1
                gy = (h >> np.uint32(10) & 1023).astype(np.float32) / 511.5 - 1
                gz = (h >> np.uint32(20) & 1023).astype(np.float32) / 511.5 - 1
                pull = gx * (part[:, 0] - dx) + gy * (part[:, 1] - dy) + gz * (part[:, 2] - dz)
                w = 1.0
                for axis, d in enumerate((dx, dy, dz)):
                    w = w * (ease[:, axis] if d else 1 - ease[:, axis])
                total += pull * w
    return total * 1.5


def clouds(q: np.ndarray, seed: int = 0, octaves: int = 4, rough: float = 0.5) -> np.ndarray:
    total, size, whole = np.zeros(len(q), np.float32), 1.0, 0.0
    for i in range(octaves):
        total += noise(q * 2 ** i + i * 17.3, seed + i) * size
        whole += size
        size *= rough
    return total / whole


def cells(q: np.ndarray, seed: int = 0) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """How far to the nearest and next scattered point, and a number for the nearest."""
    cell = np.floor(q).astype(np.int64)
    part = (q - cell).astype(np.float32)
    first, second = np.full(len(q), 9, np.float32), np.full(len(q), 9, np.float32)
    name = np.zeros(len(q), np.float32)
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            for dz in (-1, 0, 1):
                h = _hash(cell[:, 0] + dx, cell[:, 1] + dy, cell[:, 2] + dz, seed)
                away = np.sqrt(
                    (dx + (h & 1023) / np.float32(1023) - part[:, 0]) ** 2
                    + (dy + (h >> np.uint32(10) & 1023) / np.float32(1023) - part[:, 1]) ** 2
                    + (dz + (h >> np.uint32(20) & 1023) / np.float32(1023) - part[:, 2]) ** 2).astype(np.float32)
                nearer = away < first
                second = np.where(nearer, first, np.minimum(second, away))
                name = np.where(nearer, (h >> np.uint32(5) & 65535) / np.float32(65535), name)
                first = np.where(nearer, away, first)
    return first, second, name


def billows(q: np.ndarray, seed: int = 0) -> np.ndarray:
    """Rounded swellings, 0 to about 1, with a sharp crease where two meet."""
    return np.minimum(np.abs(noise(q, seed)) * 2.6, 1.15)


# MARK: Surfaces

@dataclass
class Spot:
    """The points to paint, all of one piece."""
    q: np.ndarray        # in the piece's own frame
    at: np.ndarray       # in the model
    up: np.ndarray       # 1 where it faces the sky, -1 where it faces the ground
    along: np.ndarray    # 1 on an end cut across the grain
    size: np.ndarray
    seed: int
    how: dict


def rim(spot: Spot, width: float) -> np.ndarray:
    """1 along a block's worn edges, 0 on its faces."""
    gap = np.sort(np.abs(spot.size / 2 - np.abs(spot.q)), axis=1)
    return np.exp(-(gap[:, 1] / width) ** 2)


def _moss(spot: Spot, colour: np.ndarray, height: np.ndarray, amount: float) -> np.ndarray:
    """Moss and lichen where rain lies, golden where the light takes it."""
    if np.max(amount) <= 0:
        return colour
    where = clouds(spot.at * (4.5, 3.0, 4.5), spot.seed % 7 + 40, 4, 0.6) + 0.8 * (spot.up - 0.6) + (amount - 0.5) * 1.1
    fuzz = clouds(spot.at * 55, 51, 2)
    grown = step(0.04, 0.30, where + fuzz * 0.30)
    shade = ramp(0.42 + 0.50 * fuzz + 0.55 * clouds(spot.at * 13, 52, 2), 0x2E2C17, 0x574F28, 0x83713A, 0xAF9250)
    return blend(colour, shade, grown * 0.80)


def stone(spot: Spot):
    """Weathered moor stone: warm grey, broken in planes, cracked and mossed.
    `grain` is how small its faces are: 1 on a boulder a metre across."""
    grain = spot.how.get("grain", 1.0)
    q = spot.q * grain * (1, 0.62, 1)      # Its faces stand taller than they are wide.
    away = spot.seed * 3.7
    bend = np.stack([clouds(q * 2.3 + away + k * 9, 3 + k, 2) for k in range(3)], axis=1)
    broad = billows((q + bend * 0.16) * 2.5 + away, 11)
    small = billows((q + bend * 0.10) * 6.0 + away, 21)
    tiny = billows((q + bend * 0.06) * 14 + away, 22)
    rolling = clouds(q * 1.7 + away, 25, 2)
    fades = step(-0.10, 0.30, noise(q * 1.8 + away, 33))
    crack = step(0.055, 0.005, np.abs(noise((q + bend * 0.12) * (2.6, 1.3, 2.6) + away, 31))) * fades
    grit = noise(q * 48 + away, 41)
    # A small stone has been rolled smooth: its own shape shows, not its breaks.
    calm = spot.how.get("calm", 0.0)
    broad, small, tiny = broad * (1 - 0.62 * calm), small * (1 - 0.70 * calm), tiny * (1 - 0.45 * calm)
    crack = crack * (1 - 0.65 * calm)
    height = (0.050 * broad + 0.024 * small + 0.007 * tiny + 0.03 * rolling - 0.034 * crack + 0.0010 * grit) / grain
    value = (0.06 + 0.46 * calm + 0.34 * broad + 0.27 * small + 0.10 * tiny + 0.38 * rolling + 0.06 * grit
             + spot.how.get("pale", 0.0))
    colour = ramp(value, 0x2F2820, 0x574A3D, 0x83715F, 0xAB9682, 0xD2BCA8)
    # A little rust and a little blue, as in the approved picture's boulders.
    colour = colour * (1 + 0.14 * noise(q * 1.7 + away, 43)[:, None] * np.array([1.0, 0.1, -1.0]))
    colour = blend(colour, tint(0x1F1A14), crack * 0.85)
    if spot.how.get("block"):
        worn = rim(spot, spot.how.get("rim", 0.018))
        colour = blend(colour, tint(0xD8C6B4), 0.45 * worn * (0.6 + 0.6 * np.clip(rolling, -0.5, 1)))
        height = height - 0.004 * worn
    colour = _moss(spot, colour, height, spot.how.get("moss", 0.35))
    if spot.how.get("carve"):
        away_ = hammer(spot.q)
        cut = step(0.006, 0.0, away_) * (spot.q[:, 2] > 0)
        lip = step(0.018, 0.006, away_) * (1 - cut) * (spot.q[:, 2] > 0)
        height = height - 0.010 * cut
        colour = blend(blend(colour, tint(0xDCCBB9), lip * 0.55), tint(0x2A221A), cut * 0.88)
    if spot.how.get("soot"):
        # The side towards the fire.
        near = step(0.36, 0.26, np.hypot(spot.at[:, 0], spot.at[:, 2]))
        colour = blend(colour, tint(0x1C1612), near * 0.80)
    damp = step(0.16, 0.0, spot.at[:, 1]) * spot.how.get("damp", 0.6)
    return height, blend(colour, colour * np.array([0.52, 0.50, 0.40]), damp)


def hammer(q: np.ndarray) -> np.ndarray:
    """How far a point is from the hammer cut in a waymark's face."""
    c, s = np.cos(np.radians(24)), np.sin(np.radians(24))
    x, y = q[:, 0] * c + (q[:, 1] - 0.40) * s, (q[:, 1] - 0.40) * c - q[:, 0] * s

    def block(cx, cy, half_x, half_y, corner):
        dx, dy = np.abs(x - cx) - half_x + corner, np.abs(y - cy) - half_y + corner
        return np.hypot(np.maximum(dx, 0), np.maximum(dy, 0)) + np.minimum(np.maximum(dx, dy), 0) - corner

    head = np.minimum(block(-0.028, 0.105, 0.042, 0.036, 0.006), block(0.045, 0.108, 0.040, 0.020, 0.012))
    return np.minimum(head, block(0, -0.045, 0.012, 0.130, 0.004))


def timber(spot: Spot):
    """Old outdoor wood: silvered brown, the grain standing out, split along it."""
    away = spot.seed * 5.1
    q = spot.q
    wander = noise(np.stack([q[:, 0] * 1.6, q[:, 1] * 5, q[:, 2] * 5], axis=1) + away, 61) * 0.02
    across = np.stack([q[:, 0] * 1.1, (q[:, 1] + wander) * 30, (q[:, 2] + wander) * 30], axis=1) + away
    lines = clouds(across, 62, 3, 0.6)
    fine = noise(across * (2.2, 3.1, 3.1), 65)
    split = step(0.10, 0.0, np.abs(noise(across * (0.8, 0.28, 0.28), 66))) * step(0.0, 0.35, noise(q * (1.7, 6, 6) + away, 67))
    value = 0.48 + 0.55 * lines + 0.20 * fine + 0.22 * noise(q * (1.1, 3, 3) + away, 68) + spot.how.get("pale", 0.0)
    colour = ramp(value, 0x3B2A1C, 0x5F452C, 0x7D5F40, 0x9B7C58, 0xB99B78)
    height = 0.0035 * lines + 0.0012 * fine - 0.008 * split
    if spot.how.get("block"):
        worn = rim(spot, 0.010)
        colour = blend(colour, tint(0xD0AE86), 0.55 * worn * (0.55 + 0.6 * np.clip(lines + 0.3, 0, 1)))
    colour = blend(colour, tint(0x1E150E), split * 0.85)
    # The sawn end shows its rings.
    out = np.hypot(q[:, 1] * 1.0, q[:, 2] * 1.0)
    rings = np.sin((out + wander * 0.4) * 260)
    end = blend(ramp(0.6 + 0.22 * rings + 0.2 * fine, 0x5A4129, 0x8D6C48, 0xC09A70), tint(0x2A1D12),
                step(0.75, 1.0, np.abs(noise(np.stack([np.arctan2(q[:, 1], q[:, 2]) * 2.2, out * 3, 0 * out], 1) + away, 69)) * 1.6))
    colour = blend(colour, end, step(0.6, 0.85, spot.along))
    colour = _moss(spot, colour, height, spot.how.get("moss", 0.0))
    damp = step(0.22, 0.0, spot.at[:, 1]) * spot.how.get("damp", 0.6)
    return height, blend(colour, colour * np.array([0.50, 0.47, 0.38]), damp)


def bark(spot: Spot):
    q = spot.q
    lines = clouds(np.stack([q[:, 0] * 5, q[:, 1] * 26, q[:, 2] * 26], axis=1) + spot.seed, 71, 3)
    return 0.012 * lines, ramp(0.5 + 0.6 * lines, 0x1E1610, 0x3A2A1C, 0x59432E, 0x74593E)


def charred(spot: Spot):
    """A log in the fire: burnt black at one end, whole at the other."""
    height, colour = timber(spot)
    burnt = step(0.35, 0.75, spot.q[:, 0] / spot.size[0] + 0.12 * noise(spot.q * 14 + spot.seed, 81))
    flakes = cells(spot.q * 26 + spot.seed, 82)
    ember = step(0.10, 0.0, flakes[1] - flakes[0]) * step(0.6, 0.95, spot.q[:, 0] / spot.size[0])
    colour = blend(colour, ramp(0.5 + flakes[2] * 0.5, 0x120D0A, 0x2A201A), burnt)
    colour = blend(colour, tint(0xF08A2A), ember * 0.9)
    return height - 0.004 * burnt * step(0.1, 0.0, flakes[1] - flakes[0]), colour


def flame(spot: Spot):
    """White at the heart, orange at the edge, red at the tips."""
    tall = spot.q[:, 1] / spot.size[1] + 0.5
    lick = noise(np.stack([spot.q[:, 0] * 11, spot.q[:, 1] * 4.5, spot.q[:, 2] * 11], axis=1) + spot.seed * 2.3, 91)
    heat = 1.02 - tall * 0.98 + 0.26 * lick - spot.how.get("cool", 0.0)
    return np.zeros(len(tall)), ramp(heat, 0xC8421A, 0xEB7B21, 0xF9A43A, 0xFCCB66, 0xFFF0C0)


def iron(spot: Spot):
    q = spot.q
    beaten = cells(q * 34 + spot.seed, 101)[0]
    rust = step(0.05, 0.5, clouds(q * 9 + spot.seed, 102, 3))
    worn = rim(spot, 0.006) if spot.how.get("block") else 0
    colour = ramp(0.35 + 0.45 * beaten + 0.55 * worn, 0x1C1A19, 0x34302E, 0x5B5550, 0x9A918A)
    return 0.002 * beaten, blend(colour, tint(0x5C3620), rust * 0.55)


def lamplight(spot: Spot):
    """A lit pane: brightest low in the middle, where the flame stands."""
    from_flame = np.hypot(np.hypot(spot.q[:, 0], spot.q[:, 2]) * 0.7, (spot.q[:, 1] + spot.size[1] * 0.12) * 0.9) / spot.size[1]
    colour = ramp(1.05 - 1.5 * from_flame, 0xB8621C, 0xEE9A32, 0xFFC860, 0xFFF1C4)
    # Its iron frame: an edge on every side and one bar across.
    frame = spot.how.get("frame", 0.0)
    if frame:
        half = spot.size[0] / 2 * (0.9 + 0.1 * spot.q[:, 1] / spot.size[1] * 2)
        inside = np.minimum(half - np.abs(spot.q[:, 0]), spot.size[1] / 2 - np.abs(spot.q[:, 1]))
        bar = np.minimum(inside, np.abs(spot.q[:, 0]) + 0.010)
        colour = blend(colour, tint(0x2A211B), step(frame * 1.05, frame * 0.8, bar))
    return np.zeros(len(from_flame)), colour


def ash(spot: Spot):
    """What a fire leaves under it, with live coals in it."""
    lumps = clouds(spot.at * 22, 131, 3)
    out = np.hypot(spot.at[:, 0], spot.at[:, 2])
    coals = step(0.05, 0.45, clouds(spot.at * 30, 135, 2)) * step(0.27, 0.10, out)
    colour = ramp(0.45 + 0.6 * lumps, 0x17120F, 0x342A24, 0x6A5D53)
    return 0.01 * lumps, blend(colour, ramp(0.5 + lumps, 0xB5431A, 0xF39A35), coals * 0.9)


def slate(spot: Spot):
    """One slate of a roof, or a run of them: `wide` is the width of one."""
    q = spot.q
    layers = clouds(q * (3, 3, 12) + spot.seed, 111, 3)
    chips = noise(q * 22 + spot.seed, 112)
    value = 0.45 + 0.4 * layers + 0.18 * chips + spot.how.get("pale", 0.0)
    colour = ramp(value, 0x3B3732, 0x5A534C, 0x7B7167, 0x9C9083)
    worn = rim(spot, 0.012)
    colour = blend(colour, tint(0xBFAF9E), 0.5 * worn)
    height = 0.005 * layers + 0.002 * chips
    return height, _moss(spot, colour, height, spot.how.get("moss", 0.3))


def rubble(spot: Spot):
    """A wall of field stones, no two alike, bedded in earth. `q` runs along the
    wall and up it."""
    x, y = spot.q[:, 0] + spot.seed * 3.1, spot.q[:, 1]
    wave = 0.035 * noise(np.stack([x * 2.2, y * 2.2, 0 * x], axis=1), 141)
    tall = 0.165
    row = np.floor((y + wave) / tall)
    up = (y + wave) / tall - row
    pick = _hash(row.astype(np.int64), np.zeros(len(x), np.int64), np.zeros(len(x), np.int64), spot.seed)
    wide = 0.27 + 0.10 * (pick & 255) / 255
    along = x / wide + (pick >> np.uint32(8) & 255) / 255 + 0.24 * noise(np.stack([x * 3.4, row * 5.3, 0 * x], axis=1), 142)
    column = np.floor(along)
    part = along - column
    name = _hash(column.astype(np.int64), row.astype(np.int64), np.zeros(len(x), np.int64), spot.seed + 5)
    share = (name >> np.uint32(4) & 1023) / 1023.0
    # How far inside its own stone a point is, with the corners rounded off.
    rag = 0.012 * noise(np.stack([x * 13, y * 13, 0 * x], axis=1), 143)
    dx, dy = np.minimum(part, 1 - part) * wide, np.minimum(up, 1 - up) * tall
    round_ = 0.045
    inside = np.where((dx < round_) & (dy < round_), round_ - np.hypot(round_ - dx, round_ - dy), np.minimum(dx, dy)) + rag
    face = step(0.006, 0.046, inside)
    rough = Spot(np.column_stack([x, y, share * 9]), spot.at, spot.up, spot.along, spot.size, spot.seed,
                 dict(grain=1.7, calm=0.6, moss=0.0, damp=0.0, pale=(share - 0.5) * 0.40 + 0.02 + spot.how.get("pale", 0.0)))
    height, colour = stone(rough)
    worn = step(0.006, 0.022, inside) * step(0.050, 0.024, inside)
    colour = blend(colour, tint(0xD8C6B4), 0.28 * worn)
    gap = step(0.014, 0.0, inside)
    colour = blend(colour, tint(0x1F1912), gap * 0.92)
    height = height * 0.7 + 0.030 * face
    colour = _moss(spot, colour, height, 0.36 + 0.10 * step(0.7, 0.0, y))
    damp = step(0.34, 0.0, spot.at[:, 1]) * 0.7
    return height, blend(colour, colour * np.array([0.52, 0.50, 0.40]), damp)


def clay(spot: Spot):
    grain = clouds(spot.q * 14, 151, 3)
    soot = step(0.55, 1.0, spot.q[:, 0] / spot.size[0] + 0.2 * grain)
    return 0.002 * grain, blend(ramp(0.5 + 0.6 * grain, 0x6A3F28, 0x945C3C, 0xB57E58), tint(0x1A1411), soot * 0.8)


def dark(spot: Spot):
    """The inside of something, seen through a gap."""
    return np.zeros(len(spot.q)), np.tile(tint(0x14100C), (len(spot.q), 1))


def needles(spot: Spot):
    """A spruce bough from above. `q` runs out along the bough, across it, and up;
    the twigs lean forward from the middle and the newest growth is at their ends."""
    out, side = spot.q[:, 0] / spot.size[0], np.abs(spot.q[:, 1]) / (spot.size[1] / 2)
    away = spot.seed * 7.7
    lean = spot.q[:, 0] - np.abs(spot.q[:, 1]) * 0.9
    fine = noise(np.stack([lean * 85, spot.q[:, 1] * 16, 0 * out], axis=1) + away, 121)
    coarse = noise(np.stack([lean * 24, spot.q[:, 1] * 9, 0 * out], axis=1) + away, 122)
    tip = np.maximum(step(0.45, 1.0, side), step(0.72, 1.0, out))
    value = 0.20 + 0.30 * tip + 0.26 * fine + 0.24 * coarse + 0.10 * out + spot.how.get("pale", 0.0)
    colour = ramp(value, 0x10140E, 0x1F281A, 0x34402A, 0x4F5A38, 0x747443)
    # New shoots, gold in the sun.
    shoot = step(0.50, 0.95, tip + 0.45 * coarse + 0.3 * fine - 0.25) * step(0.15, 0.6, noise(spot.at * 6 + away, 123) + 0.35)
    colour = blend(colour, ramp(0.5 + 0.5 * fine, 0x6E6A34, 0xB08F3E), shoot * 0.75)
    rib = step(0.05, 0.0, side) * step(0.9, 0.2, out)
    return 0.010 * fine + 0.012 * coarse, blend(colour, tint(0x4A3822), rib * 0.5)


SURFACES = {f.__name__: f for f in (stone, timber, bark, charred, flame, iron, lamplight, ash, slate, rubble, clay,
                                  dark, needles)}
# Drawn as bright as they are painted: nothing shades them.
GLOWS = {"flame", "lamplight"}
