"""One-off generator for the `SIN_E9` / `COS_E9` integer tables of
`contract.py` (world contract §4.4 step 16).

Run once with `python gen_trig_tables.py` and paste its stdout (two tuple
literals) into `contract.py`. This script is the only place in the package
that calls `math.sin`/`math.cos`; `contract.py` itself never does, per the
contract's rule that no trigonometric library function is ever called at
generation time (§8.2) -- the values are precomputed here instead.

Each table holds `round(sin(theta_degrees) * 1e9)` (respectively `cos`) for
`theta` in `-60 ... 60` inclusive (121 entries), indexed as `TABLE[theta + 60]`.
`round` is the contract's `rnd`: half away from zero.
"""

from __future__ import annotations

import math


def rnd(x: float) -> int:
    """Half away from zero, per §8.2."""
    if x >= 0:
        return math.floor(x + 0.5)
    return -math.floor(-x + 0.5)


def build() -> tuple[tuple[int, ...], tuple[int, ...]]:
    sin_e9 = []
    cos_e9 = []
    for theta in range(-60, 61):
        radians = math.radians(theta)
        sin_e9.append(rnd(math.sin(radians) * 1_000_000_000))
        cos_e9.append(rnd(math.cos(radians) * 1_000_000_000))
    return tuple(sin_e9), tuple(cos_e9)


def _format(name: str, values: tuple[int, ...]) -> str:
    lines = [f"{name}: tuple[int, ...] = ("]
    per_line = 8
    for i in range(0, len(values), per_line):
        chunk = values[i : i + per_line]
        lines.append("    " + ", ".join(str(v) for v in chunk) + ",")
    lines.append(")")
    return "\n".join(lines)


def main() -> None:
    sin_e9, cos_e9 = build()
    assert len(sin_e9) == 121
    assert len(cos_e9) == 121
    print(_format("SIN_E9", sin_e9))
    print()
    print(_format("COS_E9", cos_e9))


if __name__ == "__main__":
    main()
