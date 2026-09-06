"""Determinism (world contract §8.1, §8.2): SplitMix64, FNV-1a 64, the named
stream abstraction §4.0/§8.1 defines, and the two rounding helpers (`rnd`,
`mm`) §8.2 defines. This module never calls a trigonometric library function
and is the only place `next()`/`fnv1a64` are implemented; every draw anywhere
in the package goes through `Streams.draw`/`draw_weighted`.

Reference values (§8.1), also asserted by the test suite:

    splitmix64_next(0)                 -> (0x9E3779B97F4A7C15, 0xE220A8397B1DCDAF)
    splitmix64_next(0x9E3779B97F4A7C15) -> (..., 0x6E789E6AA1B965F4)
    fnv1a64(b"")                        == 0xCBF29CE484222325
"""

from __future__ import annotations

import math

MASK = (1 << 64) - 1

_SM64_GAMMA = 0x9E3779B97F4A7C15
_SM64_MUL1 = 0xBF58476D1CE4E5B9
_SM64_MUL2 = 0x94D049BB133111EB

_FNV_OFFSET_BASIS = 0xCBF29CE484222325
_FNV_PRIME = 0x00000100000001B3


def splitmix64_next(state: int) -> tuple[int, int]:
    """One step of SplitMix64 (§8.1). Returns `(new_state, output)`; `new_state`
    is the advanced `x`, matching the pseudocode's "state is the new x".
    """
    x = (state + _SM64_GAMMA) & MASK
    z = x
    z = ((z ^ (z >> 30)) * _SM64_MUL1) & MASK
    z = ((z ^ (z >> 27)) * _SM64_MUL2) & MASK
    output = z ^ (z >> 31)
    return x, output


def fnv1a64(data: bytes) -> int:
    """FNV-1a 64 (§8.1) over `data`."""
    h = _FNV_OFFSET_BASIS
    for b in data:
        h = ((h ^ b) * _FNV_PRIME) & MASK
    return h


def stream_key_bytes(seed: int, name: str, ordinals: tuple[int, ...]) -> bytes:
    """The byte string FNV-1a 64 seeds a stream from (§8.1): the region seed as
    8 big-endian bytes, then `name` as UTF-8, then each ordinal as a signed
    64-bit two's-complement big-endian integer, in order.
    """
    parts = [int(seed).to_bytes(8, "big", signed=False), name.encode("utf-8")]
    for ordinal in ordinals:
        parts.append(int(ordinal).to_bytes(8, "big", signed=True))
    return b"".join(parts)


class Streams:
    """One `Streams` per `generate`, `chart` or `compose` call (§4.0, §8.1).

    Each named stream `(name, ordinals...)` is created lazily on its first
    draw, seeded `fnv1a64(stream_key_bytes(seed, name, ordinals))`, and its
    SplitMix64 state persists on this object for every later draw of the same
    key -- seeding itself consumes no `next()`. A fresh `Streams` with the
    same seed reproduces every draw exactly; two different streams (or the
    same stream drawn twice) never share advancing state with each other.

    `noise_lattice` is reserved for `noise.py`'s per-corner memoisation
    (§8.2): a `{(i, j): float}` cache living on the `Streams` instance so a
    lattice corner is drawn at most once per call, however many times
    `noise2` samples it.
    """

    __slots__ = ("seed", "_states", "noise_lattice")

    def __init__(self, seed: int) -> None:
        self.seed = int(seed) & MASK
        self._states: dict[tuple[str, tuple[int, ...]], int] = {}
        self.noise_lattice: dict[tuple[int, int], float] = {}

    def _advance(self, name: str, ordinals: tuple[int, ...]) -> int:
        key = (name, tuple(int(o) for o in ordinals))
        state = self._states.get(key)
        if state is None:
            state = fnv1a64(stream_key_bytes(self.seed, name, key[1]))
        state, output = splitmix64_next(state)
        self._states[key] = state
        return output

    def draw(self, name: str, lo: int, hi: int, *ordinals: int) -> int:
        """`lo + (next() mod (hi - lo + 1))` (§8.1). `lo > hi` is an error."""
        if lo > hi:
            raise ValueError(f"draw({name!r}, {lo}, {hi}, {ordinals!r}): lo > hi")
        output = self._advance(name, ordinals)
        return lo + (output % (hi - lo + 1))

    def draw_weighted(self, name: str, weights, *ordinals: int) -> int:
        """The index `i` with `sum(weights[:i]) <= next() mod sum(weights) <
        sum(weights[:i+1])` (§8.1). `sum(weights) == 0` is an error.
        """
        weights = list(weights)
        total = sum(weights)
        if total == 0:
            raise ValueError(f"draw_weighted({name!r}, {ordinals!r}): sum(weights) == 0")
        output = self._advance(name, ordinals)
        r = output % total
        cumulative = 0
        for i, w in enumerate(weights):
            cumulative += w
            if r < cumulative:
                return i
        raise AssertionError("unreachable: r < total by construction")


def rnd(x: float) -> int:
    """Half away from zero (§8.2): `floor(x + 0.5)` for `x >= 0`,
    `-floor(-x + 0.5)` for `x < 0`.
    """
    if x >= 0:
        return math.floor(x + 0.5)
    return -math.floor(-x + 0.5)


def mm(v: float) -> int:
    """`rnd` of a value already expressed in millimetres (§8.2)."""
    return rnd(v)
