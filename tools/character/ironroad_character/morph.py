"""Shape-key evaluation and the channel-space sampling grids (§3.4, §3.4.7).

`evaluate` takes any "primitive"-shaped object exposing `positions: (N,3)
float64` and `targets: dict[str, (N,3)]` (a delta per morph target name) --
this is `gltf.Primitive`'s shape, matched by duck typing so this module has
no dependency on `gltf.py`.
"""

from __future__ import annotations

import numpy as np

from . import contract

__all__ = ["evaluate", "GRID27", "CORNERS9", "CORNERS17"]

_CONTRACT_KEY_NAMES = frozenset(key.name for key in contract.SHAPE_KEYS)


def evaluate(prim, mu: float, ml: float, le: float) -> np.ndarray:
    """Composed rest-space positions (N,3) metres at channel weights (mu, ml, le) (§3.4.2, §3.4.3).

    `P(c) = P0 + sum_k w_k(c) . delta_k` over the contract shape keys present
    in `prim.targets`; linear, unordered, unclamped, exactly per §3.4.2. A
    target name in `prim.targets` that is not a contract shape key (§2.4) is
    permitted on the mesh but ignored here, per §2.4.
    """
    positions = np.asarray(prim.positions, dtype=np.float64)
    present = set(prim.targets.keys()) & _CONTRACT_KEY_NAMES
    weights = contract.key_weights(mu, ml, le, present)

    out = positions.copy()
    for name, weight in weights.items():
        if weight == 0.0:
            continue
        out = out + weight * np.asarray(prim.targets[name], dtype=np.float64)
    return out


def _ternary_grid(dims: int) -> tuple[tuple[float, ...], ...]:
    values = (0.0, 0.5, 1.0)
    grid = [()]
    for _ in range(dims):
        grid = [point + (v,) for point in grid for v in values]
    return tuple(grid)


def _binary_corners_plus_centre(dims: int) -> tuple[tuple[float, ...], ...]:
    corners = [()]
    for _ in range(dims):
        corners = [point + (v,) for point in corners for v in (0.0, 1.0)]
    centre = tuple(0.5 for _ in range(dims))
    return tuple(corners) + (centre,)


# The channel grid (§3.4.7): {0, 0.5, 1}^G over every geometry channel
# (G = 3 in 1.0: mu, ml, le), 27 samples, as (mu, ml, le) tuples.
GRID27: tuple[tuple[float, float, float], ...] = _ternary_grid(3)

# The geometry-only corners: {0, 1}^G plus the centre (9 samples in 1.0), as
# (mu, ml, le) tuples.
CORNERS9: tuple[tuple[float, float, float], ...] = _binary_corners_plus_centre(3)

# The corners (§3.4.7): {0, 1}^(G+P) over every geometry and pose channel
# plus the centre (G = 3, P = 1 in 1.0: mu, ml, le, b), 17 samples, as
# (mu, ml, le, b) tuples.
CORNERS17: tuple[tuple[float, float, float, float], ...] = _binary_corners_plus_centre(4)
