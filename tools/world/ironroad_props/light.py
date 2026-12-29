"""The light of a clear day in the Lowlands, as the app tells RealityKit: the
sun, the sky wrapped round the world, and the curve the picture is put through.

Every number is read out of the app's own source, so that a picture made here is
lit by what a phone is told and by nothing else. How strongly RealityKit answers
to a number of lux is the one thing this cannot know (`LUX`, `PROBE`): only a
picture from a phone or a simulator can tell.
"""
from __future__ import annotations

import re
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from . import paint

ROOT = Path(__file__).resolve().parents[3]
LOOK = ROOT / "game/sources/IronroadCore/World/Scene/WorldSceneLook.swift"
SKY = ROOT / "app/sources/Shared/Orchestration/Vista/VistaLook.swift"
FILM = ROOT / "app/sources/iOS/Vista/VistaSky.swift"
#: What a white surface facing the sun gives back at `middayLux`, and what it
#: gives back under a white sky at an exponent of nought. Taken, not measured.
LUX, PROBE = 1.10, 0.52


def _found(pattern: str, path: Path) -> tuple[str, ...]:
    found = re.search(pattern, path.read_text(), re.S)
    if found is None:
        raise ValueError(f"{path.name} no longer says {pattern!r}")
    return found.groups()


def _number(name: str, path: Path) -> float:
    return float(_found(rf"\b{name}: (?:Float = )?(-?[\d_.]+)", path)[0].replace("_", ""))


def _mixed(a, b, per_mille: int):
    """`WorldTint.mixed`."""
    return tuple(x + (y - x) * per_mille // 1000 for x, y in zip(a, b))


@dataclass
class Light:
    to_sun: np.ndarray
    sun: np.ndarray            # what a white surface facing it gives back
    edge: float
    zenith: tuple
    horizon: tuple
    bounce: tuple
    warm: tuple
    sky_strength: float
    curve: "Film"

    def sky(self, ways: np.ndarray) -> np.ndarray:
        """`VistaLook.sky(toward:)`, in linear light."""
        out = []
        level = self.to_sun[[0, 2]] / np.linalg.norm(self.to_sun[[0, 2]])
        for way in ways:
            high = int(round(min(1, abs(way[1])) * 1000))
            side = way[0] * level[0] + way[2] * level[1]
            glow = int(round(max(0, side) ** 2 * WARM_SIDE * 1000))
            tint = _mixed(_mixed(self.horizon, self.warm, glow), self.zenith if way[1] >= 0 else self.bounce, high)
            out.append(tint)
        return paint.linear(np.array(out) / 255.0)

    def __post_init__(self):
        # The light a surface gathers from a whole sky is smooth enough to be
        # kept as nine numbers for each colour, which is what a renderer does.
        k = np.arange(1500) + 0.5
        y = 1 - 2 * k / 1500
        turn = np.pi * (1 + 5 ** 0.5) * k
        ways = np.stack([np.cos(turn) * np.sqrt(1 - y * y), y, np.sin(turn) * np.sqrt(1 - y * y)], axis=1)
        self._nine = (_harmonics(ways).T @ self.sky(ways)) * (4 * np.pi / 1500) * SPREAD[:, None] / np.pi * self.sky_strength

    def fill(self, out: np.ndarray) -> np.ndarray:
        """What a white surface facing `out` gives back of the sky."""
        return np.clip(_harmonics(out) @ self._nine, 0, None)


SPREAD = np.pi * np.array([1, 2 / 3, 2 / 3, 2 / 3, 1 / 4, 1 / 4, 1 / 4, 1 / 4, 1 / 4])


def _harmonics(n: np.ndarray) -> np.ndarray:
    x, y, z = n[:, 0], n[:, 1], n[:, 2]
    return np.stack([np.full(len(n), 0.282095), 0.488603 * y, 0.488603 * z, 0.488603 * x, 1.092548 * x * y, 1.092548 * y * z,
                     0.315392 * (3 * z * z - 1), 1.092548 * x * z, 0.546274 * (x * x - y * y)], axis=1)


class Film:
    """The curve `ToneMappingComponent` describes, taken to be the one its five
    numbers come from: J. Hable, "Filmic Tonemapping with Piecewise Power Curves"."""

    def __init__(self, exposure, toe, toe_length, shoulder, shoulder_length, angle):
        self.gain = 2.0 ** exposure
        toe_length, shoulder_length = np.clip(toe_length, 0, 1) ** 2.2, max(1e-5, min(shoulder_length, 1))
        x0 = toe_length * 0.5
        y0 = (1 - toe) * x0
        rest = 1 - y0
        x1, y1 = x0 + (1 - shoulder_length) * rest, y0 + (1 - shoulder_length) * rest
        self.white = x0 + rest + 2 ** shoulder - 1
        over_x, over_y = self.white * 2 * angle * shoulder / self.white, 0.5 * angle * shoulder
        x0, x1 = x0 / self.white, x1 / self.white
        slope = (y1 - y0) / (x1 - x0) if x1 > x0 else 1.0
        base = y0 - x0 * slope
        self.x0, self.x1, self.slope, self.base = x0, x1, slope, base
        solve = lambda x, y, m: (np.log(y) - m * x / y * np.log(x), m * x / y)
        y0, y1 = max(1e-5, y0), max(1e-5, y1)
        self.toe = solve(x0, y0, slope) if x0 > 0 else (0.0, 1.0)
        self.over = 1 + over_x, 1 + over_y
        self.shoulder = solve(self.over[0] - x1, self.over[1] - y1, slope)
        self.scale = 1 / self._bright(np.array([1.0]))[0]

    def _bright(self, x):
        return self.over[1] - np.exp(self.shoulder[0] + self.shoulder[1] * np.log(np.maximum(self.over[0] - x, 1e-9)))

    def __call__(self, light: np.ndarray) -> np.ndarray:
        x = np.minimum(light * self.gain / self.white, 1)
        dark = np.exp(self.toe[0] + self.toe[1] * np.log(np.maximum(x, 1e-9)))
        return np.where(x < self.x0, dark, np.where(x < self.x1, self.slope * x + self.base, self._bright(x))) * self.scale


WARM_SIDE = _number("warmSide", SKY)


def far() -> float:
    """As far ahead as a scene has ground, in metres."""
    return float(_found(r"\bfarMM = ([\d_.]+)", ROOT / "game/sources/IronroadCore/World/Scene/WorldSceneComposer.swift")[0].replace("_", "")) / 1000


def growth() -> tuple[dict[str, int], dict[str, tuple[float, float]]]:
    """How much may root on a tile of the Lowlands, and how tall each stands, in metres."""
    kinds = ("grass", "flower", "shrub", "pebble")
    many = [int(n) for n in _found(r'"lowland_moor": \[([\d_, ]+)\]', LOOK)[0].replace("_", "").split(",")]
    tall = {kind: tuple(int(n) / 1000 for n in _found(rf"\.{kind}: (\d+)\.\.\.(\d+)", LOOK)) for kind in kinds}
    return dict(zip(kinds, many)), tall


def day() -> Light:
    lamp = _found(r'"day": Lamp\((.*?)shadow:', LOOK)[0]
    number = lambda name: int(re.search(rf"\b{name}: (\d+)", lamp)[1])
    tint = lambda name: tuple(int(v) for v in re.search(rf"\b{name}: WorldTint\((\d+), (\d+), (\d+)\)", lamp).groups())
    high, turn = np.radians(number("elevation")), np.radians(int(_found(r"WorldFacing\(degrees: (\d+)\)\s*\n\s*let level", LOOK)[0]))
    # Light travels towards -X and `turn`; the sun is the other way.
    to_sun = np.array([np.sin(turn) * np.cos(high), np.sin(high), -np.cos(turn) * np.cos(high)])
    key, sky = tint("key"), tint("sky")
    land = int(_found(r'"lowland_moor": \.init\(0x([0-9A-F]{6})', LOOK)[0], 16)
    haze = _mixed((land >> 16, land >> 8 & 255, land & 255), sky, 250)
    earth = tuple(int(v) for v in _found(r"earth = WorldTint\((\d+), (\d+), (\d+)\)", SKY))
    curve = Film(*(_number(name, FILM) for name in
                   ("exposure", "toeStrength", "toeLength", "shoulderStrength", "shoulderLength", "shoulderAngle")))
    return Light(
        to_sun=to_sun, sun=paint.linear(np.array(key) / 255.0) * LUX * number("keyPerMille") / 1000, edge=_number("edgeLight", SKY),
        zenith=sky, horizon=haze, bounce=_mixed(haze, earth, 700), warm=key, sky_strength=PROBE * number("skyPerMille") / 500, curve=curve)
