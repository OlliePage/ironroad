"""The sheet a person judges a pet by: standing, trotting, sitting and lying, at
the size the phone's camera shows it, beside the picture it answers to. The app
poses it (`PetRig.swift`); this follows the same lines, for the drawing alone."""
from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

from ironroad_props import png, view
from ironroad_props.bake import Model
from ironroad_props.sheet import _beside as beside, _under as under

from .glb import Pet

CORNERS = ("FL", "FR", "HL", "HR")


def turn(axis, degrees: float) -> np.ndarray:
    """A rotation for column vectors, about an axis of length one."""
    x, y, z = axis
    a = np.radians(degrees)
    k = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]])
    return np.eye(3) + np.sin(a) * k + (1 - np.cos(a)) * k @ k


def between(a, b) -> np.ndarray:
    axis = np.cross(a, b)
    sine = np.linalg.norm(axis)
    return np.eye(3) if sine < 1e-12 else turn(axis / sine, np.degrees(np.arctan2(sine, a @ b)))


@dataclass
class Shape:
    hips: tuple = (0, 0, 0)
    trunk: tuple = (0, 0, 0)
    neck: float = 0
    head: tuple = (0, 0, 0)
    tail: tuple = (0, 0)
    #: How far the neck is drawn into the shell.
    drawn_in: float = 0
    #: By corner: how far the paw is from its place, how far its heel is up, and how far its toes hang.
    paws: dict = field(default_factory=dict)


def shapes(pet: Pet, page) -> dict[str, Shape]:
    """The postures of `PetPosture.shape`, and one picture out of the trot and the stretch."""
    at = {name: np.array(p, float) for name, _, p in pet.joints + pet.sockets}
    high = at["pet_hips"][1]
    trunk = at["pet_upper_FL"][2] - at["pet_upper_HL"][2]
    withers = at["pet_upper_FL"][1] - high
    belly, brisket = high - at["pet_belly"][1], at["pet_upper_FL"][1] - at["pet_brisket"][1]

    drop = min(high - 1.05 * belly, 0.62 * high)
    lean = np.degrees(np.arcsin(min(0.9, drop / trunk)))
    back = trunk * (1 - np.cos(np.radians(lean)))
    sits = Shape((0, -drop, back), (-lean * 0.8, -lean * 0.2, 0), lean * 0.75, (-6, -34, 0), (lean * 0.6, 14))
    down = np.degrees(np.arcsin(np.clip((brisket - belly - withers) / trunk, -0.5, 0.5)))
    kind = getattr(page, "KIND", "pawed")
    lies = Shape((0, -(high - 0.94 * belly), -0.10 * high), (-down, 0, 0), 16, (6, -10, 0), (7, 26))
    if kind == "shelled":
        lies = Shape((0, -(high - belly), -0.10 * high), (-down, 0, 0), 0, (8, -10, 0), (0, 10), 0.40 * high)
    trots = Shape((0, -0.035 * high, 0), (0, 0, 0), 0, (0, -8, 0), (9, 14))
    def ankle(c, moved, heel=0.0, hang=0.0):
        d, toe, sole = at[f"pet_paw_{c}"], at[f"pet_toe_{c}"], at[f"pet_tip_{c}"]
        return sole + moved - turn((1, 0, 0), hang) @ (sole - toe) - turn((1, 0, 0), hang + heel) @ (toe - d)

    def furthest(c, way):
        """How far a paw goes ahead of its place, or behind it, with a little bend left in the leg."""
        a, b, d = (at[f"pet_{part}_{c}"] for part in ("upper", "lower", "paw"))
        long = 0.985 * (np.linalg.norm(b - a) + np.linalg.norm(d - b))
        for count in range(1, 121):
            ahead = 0.005 * high * way * count
            if np.linalg.norm(ankle(c, (0, 0, ahead), -65 * ahead / high) - a + (0, 0.04 * high, 0)) > long:
                break
        return 0.005 * high * way * (count - 1)

    def under(c, ahead, **turned):
        return at[f"pet_upper_{c}"][2] + ahead - ankle(c, (0, 0, 0), **turned)[2]

    ends = {c: (furthest(c, -1), furthest(c, 1)) for c in CORNERS}
    half = min(0.5 * high, 0.95 * min((front - back) / 2 for back, front in ends.values()))
    # One pair of paws two thirds through its step.
    step = 0.66
    stretches = Shape((0, -0.03 * high, 0.08 * high), (5, -4, -7), -12, (-14, -10, 0), (9, 12))
    for c in CORNERS:
        out = 1 if c[1] == "L" else -1
        front = c[0] == "F"
        sits.paws[c] = ((0, 0, 0), 0, 0) if front else ((out * 0.10 * high, 0, back + 0.30 * high), -68, 0)
        if kind == "shelled":
            lies.paws[c] = ((out * 0.12 * high, 0, under(c, (-0.25 if front else 0.10) * high)), 0, 0)
        elif kind == "hoofed":
            lies.paws[c] = ((0, 0, under(c, 0.05 * high, hang=90)), 0, 90) if front else (
                (0, 0, under(c, -0.15 * high, heel=-15, hang=-60)), -15, -60)
        else:
            lies.paws[c] = ((out * 0.02 * high, 0, 0.17 * high), -40, 0) if front else (
                (out * 0.05 * high, 0, under(c, -0.10 * high, heel=-70)), -70, 0)
        if c == "HL":
            stretches.paws[c] = ((0, 0, -0.40 * high), 65 * 0.40, 0)
        middle = max(ends[c][0] + half, min(ends[c][1] - half, at[f"pet_upper_{c}"][2] - at[f"pet_paw_{c}"][2]))
        if c in ("FL", "HR"):
            ahead = middle + half * (2 * step * step * (3 - 2 * step) - 1)
            trots.paws[c] = ((0, 0.2 * high * np.sin(np.pi * step), ahead), -65 * ahead / high, 42 * np.sin(np.pi * (1 - (1 - step) ** 2)))
        else:
            ahead = middle - 0.35 * half
            trots.paws[c] = ((0, 0, ahead), -65 * ahead / high, 0)
    all_ = {"stands": Shape(head=(-6, -34, 0), tail=(9, 12)), "trots": trots, "sits": sits, "lies": lies, "stretches": stretches}
    if kind != "pawed":
        del all_["sits"]
    if not getattr(page, "STRETCHES", False):
        del all_["stretches"]
    return all_


def posed(pet: Pet, shape: Shape) -> tuple[np.ndarray, np.ndarray]:
    """The coat's corners and their normals in a shape."""
    names = [name for name, _, _ in pet.joints]
    rest = {name: np.array(p, float) for name, _, p in pet.joints + pet.sockets}
    above = {name: parent for name, parent, _ in pet.joints}
    across, up, onward = np.eye(3)
    own = {name: np.eye(3) for name in names}
    own["pet_hips"] = turn(across, shape.trunk[0])
    own["pet_spine"], own["pet_chest"] = turn(across, shape.trunk[1]), turn(across, shape.trunk[2])
    own["pet_neck"] = turn(across, shape.neck)
    own["pet_head"] = turn(up, shape.head[1]) @ turn(across, shape.head[0]) @ turn(onward, shape.head[2])
    for i in (1, 2, 3):
        own[f"pet_tail_{i}"] = turn(up, shape.tail[1]) @ turn(across, shape.tail[0])

    def stand():
        turns, places = {}, {}
        for name in names:
            parent = above[name]
            step = rest[name] - (rest[parent] if parent else 0) + (np.array(shape.hips) if name == "pet_hips" else 0)
            step = step - ((0, 0, shape.drawn_in) if name == "pet_neck" else 0)
            turns[name] = turns[parent] @ own[name] if parent else own[name]
            places[name] = places[parent] + turns[parent] @ step if parent else step
        return turns, places

    turns, places = stand()
    for c in CORNERS:
        one, two, three = (f"pet_{part}_{c}" for part in ("upper", "lower", "paw"))
        a, b, d = rest[one], rest[two], rest[three]
        moved, heel, hang = shape.paws.get(c, ((0, 0, 0), 0, 0))
        # The heel turns about the toes, which lie flat or hang.
        hanging, flat = turn(across, hang), turn(across, hang + heel)
        toe, sole = rest[f"pet_toe_{c}"], rest[f"pet_tip_{c}"]
        way = sole + moved - hanging @ (sole - toe) - flat @ (toe - d) - places[one]
        upper, lower = np.linalg.norm(b - a), np.linalg.norm(d - b)
        long = np.clip(np.linalg.norm(way), abs(upper - lower) + 0.02 * upper, 0.999 * (upper + lower))
        swing = between(d - a, way)
        rested = (d - a) / np.linalg.norm(d - a)
        onto = swing @ rested
        aside = (b - a) - rested * ((b - a) @ rested)
        out = swing @ (aside / np.linalg.norm(aside))
        along = (upper ** 2 + long ** 2 - lower ** 2) / (2 * long)
        knee = onto * along + out * np.sqrt(max(0, upper ** 2 - along ** 2))
        thigh = between(swing @ (b - a), knee) @ swing
        shin = between(swing @ (d - b), onto * long - knee) @ swing
        own[one] = turns[above[one]].T @ thigh
        own[two], own[three] = thigh.T @ shin, shin.T @ flat
        own[f"pet_toe_{c}"] = flat.T @ hanging
    turns, places = stand()
    points, normals = np.zeros_like(pet.points), np.zeros_like(pet.normals)
    for i, name in enumerate(names):
        share = (pet.share * (pet.held == i)).sum(axis=1)[:, None]
        points += share * ((pet.points - rest[name]) @ turns[name].T + places[name])
        normals += share * (pet.normals @ turns[name].T)
    return points, normals


def drawn(pet: Pet, shape: Shape) -> Model:
    points, normals = posed(pet, shape)
    return Model(pet.name, points[pet.faces], normals[pet.faces], pet.uv[pet.faces], pet.skin, np.zeros(len(pet.faces), bool))


def picture(pet: Pet, shape: Shape, facing: float, scale: float, fine: int = 2) -> np.ndarray:
    tall = 78 + 75 * max(0, pet.points[:, 1].max() - 0.8)
    return view.picture([view.Placed(drawn(pet, shape), (0, 0), facing)], window=(183.5 - 44, 390 - tall, 88, tall), scale=scale, fine=fine)


ROOT = Path(__file__).resolve().parents[3]
APPROVED = ROOT / "design" / "style" / "map-framing.png"
CONCEPT = ROOT / "design" / "research" / "Pets concept.png"
#: Between the traveller's feet in the approved picture, in its own pixels.
FEET = (502, 1066)


#: A pet's mark, 0.90 m behind and 0.35 m to the left (character contract, 8.8), and the way the road
#: runs there. Behind the traveller the painted road bends to the right, so the mark is measured from
#: the middle of the painted road: straight behind them it would be among the stones by the water.
MARK, ROAD = (-0.19, -1.04), 23


def in_place(pet: Pet, shape: Shape, facing: float = ROAD) -> np.ndarray:
    """The approved picture around the traveller, with the pet drawn at its mark."""
    left, top, wide, high = 88, 230, 200, 210
    window = (left, top, wide, high)
    model = drawn(pet, shape)
    placed = view.Placed(model, MARK, facing)
    with_pet = view.picture([placed], window, fine=3).astype(float)
    without = view.picture([], window, fine=3).astype(float)
    # The pet alone, to know what is it and what is only its shadow.
    lone = Model(model.name, model.points, model.normals, model.uv, np.full_like(model.skin, 255), np.ones(model.triangles, bool))
    cover = view.picture([view.Placed(lone, MARK, facing)], window, fine=3, land=(0, 0, 0), bends=False).astype(float).min(axis=2, keepdims=True) / 255
    feet = _spot(np.zeros(3))
    x = round(FEET[0] + (left - feet[0]) * view.PICTURE)
    y = round(FEET[1] + (top - feet[1]) * view.PICTURE)
    approved = png.read(APPROVED).astype(float)
    tall, across = with_pet.shape[:2]
    road = approved[y:y + tall, x:x + across]
    shaded = road * np.clip(with_pet / np.maximum(without, 1), 0, 1)
    return np.round(np.clip(shaded * (1 - cover) + with_pet * cover, 0, 255)).astype(np.uint8)


def _spot(p: np.ndarray) -> np.ndarray:
    """Where a point is in the opening, in points from its top left."""
    into = view.unit(view.AIM - view.EYE)
    right = view.unit(np.cross(into, (0, 1, 0)))
    up = np.cross(right, into)
    lens = view.OPENING[1] / 2 / np.tan(np.radians(20))
    rel = p - view.EYE
    return np.array([rel @ right, -(rel @ up)]) / (rel @ into) * lens + np.array(view.OPENING) / 2


def sheet(pet: Pet, page) -> bytes:
    """`page.LIKE` is what in the concept picture the pet answers to: left, top, right, bottom."""
    all_ = shapes(pet, page)
    concept = png.read(CONCEPT)
    other = next(name for name in ("stretches", "sits", "lies") if name in all_)
    first = [in_place(pet, all_["trots"]), in_place(pet, all_[other], ROAD + 25)]
    first += [np.repeat(np.repeat(concept[t:b, l:r], 2, axis=0), 2, axis=1) for l, t, r, b in page.LIKE]
    rows = [beside(first)] + [beside([picture(pet, shape, facing, 4.4) for facing in (0, 60, 125, 180)]) for shape in all_.values()]
    return png.encode(under(rows))
