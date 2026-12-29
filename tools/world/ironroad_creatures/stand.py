"""A four-legged creature in a posture: where every bone is, and the coat over it.

The skeleton is the pets' (`ironroad_pets`, `docs/character/pet-rig.md`), with a
jaw. A pet's coat is laid once and bent; a creature is only ever drawn standing
still, so its flesh is laid anew over the bones of each posture, and no join can
be pinched. Metres; the front is +Z, up is +Y and the creature's left is +X.
"""
from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np

from ironroad_pets import body
from ironroad_pets.look import between, turn

ACROSS, UP, ONWARD = np.eye(3)


@dataclass(frozen=True)
class Meat(body.Flesh):
    """Flesh with hair on it: how long, which way it lies at rest, and how far it
    stands off the skin."""
    hair: float = 0.04
    lie: tuple[float, float, float] = (0, 0, -1)
    rise: float = 0.36


@dataclass(frozen=True)
class Pose:
    #: How far the whole creature is from its mark, and how it is turned there.
    place: tuple = (0, 0, 0)
    whole: tuple = (0, 0, 0)
    #: By joint: degrees about across, up and onward, over how it stands at rest.
    turns: dict = field(default_factory=dict)
    #: By corner: how far the paw is from its place, how far its heel is up, and
    #: how far its toes hang. A corner that is not here hangs by `turns`.
    paws: dict = field(default_factory=dict)
    #: Whether it looks at anybody.
    sees: bool = True


def turned(three) -> np.ndarray:
    return turn(UP, three[1]) @ turn(ACROSS, three[0]) @ turn(ONWARD, three[2])


class Stood:
    """The bones in a posture."""

    def __init__(self, joints: list, soles: dict, pose: Pose):
        self.names = [name for name, _, _ in joints]
        self.rest = {name: np.array(p, float) for name, _, p in joints}
        self.above = {name: parent for name, parent, _ in joints}
        self.own = {name: turned(pose.turns.get(name, (0, 0, 0))) for name in self.names}
        self.own[self.names[0]] = turned(pose.whole)
        self.first = np.array(pose.place, float)
        self._stand()
        for corner, (moved, heel, hang) in pose.paws.items():
            self._plant(corner, soles[corner], np.array(moved, float), heel, hang)
        self._stand()

    def _stand(self):
        self.turns, self.places = {}, {}
        for name in self.names:
            parent = self.above[name]
            if parent:
                self.turns[name] = self.turns[parent] @ self.own[name]
                self.places[name] = self.places[parent] + self.turns[parent] @ (self.rest[name] - self.rest[parent])
            else:
                self.turns[name], self.places[name] = self.own[name], self.first + self.rest[name]

    def _plant(self, corner, sole, moved, heel, hang):
        """As `ironroad_pets.look` puts a paw down: the knee bends as it does at rest."""
        one, two, three, toe = (f"pet_{part}_{corner}" for part in ("upper", "lower", "paw", "toe"))
        a, b, d, t = (self.rest[name] for name in (one, two, three, toe))
        hanging, flat = turn(ACROSS, hang), turn(ACROSS, hang + heel)
        base = self.turns[self.above[one]]
        way = base.T @ (sole + moved - hanging @ (sole - t) - flat @ (t - d) - self.places[one])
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
        self.own[one], self.own[two] = thigh, thigh.T @ shin
        self.own[three], self.own[toe] = shin.T @ base.T @ flat, flat.T @ hanging

    def out(self, joint: str, p: np.ndarray) -> np.ndarray:
        """From where it is at rest to where it is now."""
        return (p - self.rest[joint]) @ self.turns[joint].T + self.places[joint]

    def back(self, joint: str, p: np.ndarray) -> np.ndarray:
        return (p - self.places[joint]) @ self.turns[joint] + self.rest[joint]


class Coat:
    """The whole creature as one flesh, for `body.mesh` to lay a surface on."""
    joint, soft, limb = "all", 0.01, "body"

    def __init__(self, flesh: list[Meat], stood: Stood, joins: dict[str, float]):
        self.flesh, self.stood, self.joins = flesh, stood, joins
        ends = np.concatenate([stood.out(f.joint, np.array([f.start, f.end], float)) for f in flesh])
        thick = np.repeat([max(f.thick) * max(f.wide, f.deep, 1) for f in flesh], 2)[:, None]
        low, high = (ends - thick).min(axis=0), (ends + thick).max(axis=0)
        # `body.mesh` lays its cells evenly either side of the middle.
        self.shift = np.array([(low[0] + high[0]) / 2, 0, 0])
        self.start, self.end, self.thick = tuple(low - self.shift), tuple(high - self.shift), (0.01, 0.01)

    def each(self, p: np.ndarray) -> np.ndarray:
        """How far from each flesh, `(points, fleshes)`."""
        local = {j: self.stood.back(j, p) for j in {f.joint for f in self.flesh}}
        return np.stack([f.far(local[f.joint]) for f in self.flesh], axis=1)

    def exact(self, p: np.ndarray) -> np.ndarray:
        far = self.each(p)
        trunk, limbs = None, {}
        for i, one in enumerate(self.flesh):
            d = far[:, i]
            if one.limb in ("body", "head"):
                trunk = d if trunk is None else body._runs_into(trunk, d, one.soft)
            else:
                limbs[one.limb] = d if one.limb not in limbs else body._runs_into(limbs[one.limb], d, one.soft)
        whole = trunk
        for limb, d in limbs.items():
            whole = np.minimum(whole, body._runs_into(trunk, d, self.joins.get(limb, 0.035)))
        return whole

    def far(self, p: np.ndarray) -> np.ndarray:
        """Worked out in full only near the coat."""
        p = p + self.shift
        if len(p) < 300_000:
            return self.exact(p)
        size = 0.05
        cell = np.floor(p / size).astype(np.int64)
        cell -= cell.min(axis=0)
        span = cell.max(axis=0) + 1
        key = (cell[:, 0] * span[1] + cell[:, 1]) * span[2] + cell[:, 2]
        first = np.full(span.prod(), -1)
        first[key] = np.arange(len(key))
        some = np.flatnonzero(first >= 0)
        middle = (np.floor(p[first[some]] / size) + 0.5) * size
        rough = np.zeros(len(first))
        rough[some] = self.exact(middle)
        out = rough[key]
        near = np.flatnonzero(np.abs(out) < size * 1.1)
        for part in np.array_split(near, max(1, len(near) // 200_000)):
            out[part] = self.exact(p[part])
        return out

    def mesh(self, cell: float) -> tuple[np.ndarray, np.ndarray]:
        points, faces = body.mesh([self], cell)
        return points + self.shift, faces

    def held(self, p: np.ndarray, blend: float = 0.022) -> np.ndarray:
        """How much each flesh has of a point, `(points, fleshes)`."""
        near = self.each(p)
        share = np.exp(-np.clip(near - near.min(axis=1, keepdims=True), 0, 1) / blend * 2)
        share[share < 0.03] = 0
        return share / share.sum(axis=1, keepdims=True)

    def rested(self, p: np.ndarray, held: np.ndarray) -> np.ndarray:
        """Where a point of the coat is when the creature stands at rest."""
        out = np.zeros_like(p)
        for joint in {f.joint for f in self.flesh}:
            share = held[:, [i for i, f in enumerate(self.flesh) if f.joint == joint]].sum(axis=1)
            some = share > 0
            out[some] += share[some, None] * self.stood.back(joint, p[some])
        return out

    def lies(self, held: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        """Which way the hair lies at each point, how long it is and how far it stands up."""
        way = np.stack([self.stood.turns[f.joint] @ np.asarray(f.lie, float) / np.linalg.norm(f.lie) for f in self.flesh])
        return held @ way, held @ np.array([f.hair for f in self.flesh]), held @ np.array([f.rise for f in self.flesh])
