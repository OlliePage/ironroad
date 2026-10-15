"""Loop subdivision as a fixed linear map, for smooth pixel shading (AD-040).

The traveller's mesh is subdivided after it is morphed and posed, so light
bands follow the body's forms rather than its polygons. The map depends only
on the topology, so it is built once and applied to any per-vertex array
(posed positions, rest positions) as a weighted sum.
"""

from __future__ import annotations

import hashlib as _source_hashlib
from pathlib import Path as _SourcePath
_LOADED_SOURCE_SHA256 = _source_hashlib.sha256(_SourcePath(__file__).read_bytes()).hexdigest()

from dataclasses import dataclass

import numpy as np


@dataclass(frozen=True)
class LoopMap:
    rows: np.ndarray
    cols: np.ndarray
    weights: np.ndarray
    count: int  # vertices after subdivision (old vertices keep their indices)
    faces: np.ndarray  # subdivided triangles
    parent: np.ndarray  # for each new vertex, one old vertex it came from

    def apply(self, values: np.ndarray) -> np.ndarray:
        values = np.asarray(values, float)
        flat = values.reshape(len(values), -1)
        out = np.stack(
            [
                np.bincount(
                    self.rows,
                    weights=self.weights * flat[self.cols, k],
                    minlength=self.count,
                )
                for k in range(flat.shape[1])
            ],
            axis=1,
        )
        return out.reshape((self.count,) + values.shape[1:])


def loop_map(faces: np.ndarray, vertex_count: int) -> LoopMap:
    faces = np.asarray(faces, dtype=np.int64)
    a, b, c = faces[:, 0], faces[:, 1], faces[:, 2]
    # Each face contributes three (edge, opposite vertex) pairs.
    e0 = np.concatenate([np.stack([a, b], 1), np.stack([b, c], 1), np.stack([c, a], 1)])
    opp = np.concatenate([c, a, b])
    key = np.sort(e0, axis=1)
    edges, inverse, uses = np.unique(
        key, axis=0, return_inverse=True, return_counts=True
    )
    inverse = inverse.reshape(-1)
    E = len(edges)
    interior = uses == 2
    boundary_edge = ~interior

    rows, cols, weights = [], [], []
    # Old vertices: Loop's rule inside, fixed on a boundary or seam.
    V = vertex_count
    nb = np.concatenate([edges, edges[:, ::-1]])
    valence = np.bincount(nb[:, 0], minlength=V)
    on_boundary = np.zeros(V, dtype=bool)
    on_boundary[edges[boundary_edge].reshape(-1)] = True
    used = valence > 0
    n = np.maximum(valence, 1).astype(float)
    beta = np.where(n > 3, 3.0 / (8.0 * n), 3.0 / 16.0)
    smooth = used & ~on_boundary
    keep = np.arange(V)
    rows.append(keep)
    cols.append(keep)
    weights.append(np.where(smooth, 1.0 - n * beta, 1.0))
    s = smooth[nb[:, 0]]
    rows.append(nb[s, 0])
    cols.append(nb[s, 1])
    weights.append(beta[nb[s, 0]])
    # Edge points.
    idx = V + np.arange(E)
    w_end = np.where(interior, 3.0 / 8.0, 0.5)
    for end in (0, 1):
        rows.append(idx)
        cols.append(edges[:, end])
        weights.append(w_end)
    pair_interior = interior[inverse]
    rows.append(V + inverse[pair_interior])
    cols.append(opp[pair_interior])
    weights.append(np.full(pair_interior.sum(), 1.0 / 8.0))

    F = len(faces)
    eab, ebc, eca = V + inverse[:F], V + inverse[F : 2 * F], V + inverse[2 * F :]
    new_faces = np.concatenate(
        [
            np.stack([a, eab, eca], 1),
            np.stack([eab, b, ebc], 1),
            np.stack([eca, ebc, c], 1),
            np.stack([eab, ebc, eca], 1),
        ]
    )
    parent = np.concatenate([np.arange(V), edges[:, 0]])
    return LoopMap(
        rows=np.concatenate(rows),
        cols=np.concatenate(cols),
        weights=np.concatenate(weights),
        count=V + E,
        faces=new_faces,
        parent=parent,
    )
