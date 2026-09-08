"""Exact self-intersection diagnostics with bounded narrow-phase batches.

The source studies can put millions of candidates into the existing global
bounding-sphere query. Keep that query, its complete candidate set, the exact
triangle kernel, epsilon, output ordering and length threshold. Only split
the narrow-phase rows into batches so their temporary arrays do not page.

This helper lives outside the manifest-hashed package. It changes no production
validator, exemption, region, body or clip. A source test may substitute it for
geometry.self_intersections within that test only; the equivalence suite checks
the returned arrays against the original implementation.
"""
from __future__ import annotations

import numpy as np

from ironroad_character import geometry

__all__ = ["self_intersections"]


def self_intersections(vertices, faces, chunk_size=16384):
    """geometry.self_intersections, with only narrow-phase batching changed."""
    if not isinstance(chunk_size, int) or chunk_size < 1:
        raise ValueError("chunk_size must be a positive integer")
    vertices = np.asarray(vertices, dtype=np.float64)
    faces = np.asarray(faces, dtype=np.int64)
    if len(faces) == 0:
        return np.zeros((0, 2), dtype=np.int64), np.zeros((0, 3)), np.zeros(0)
    first, second, third = (vertices[faces[:, index]] for index in range(3))
    centres = (first + second + third) / 3.
    radii = np.maximum.reduce([np.linalg.norm(first - centres, axis=1),
                               np.linalg.norm(second - centres, axis=1),
                               np.linalg.norm(third - centres, axis=1)])
    pairs = geometry.cKDTree(centres).query_pairs(r=2. * float(radii.max()), output_type="ndarray")
    hits, midpoints, lengths = [], [], []
    for start in range(0, len(pairs), chunk_size):
        candidates = pairs[start:start + chunk_size]
        a, b = candidates[:, 0], candidates[:, 1]
        valid, low, high, length = geometry._tri_tri_segments(
            first[a], second[a], third[a], first[b], second[b], third[b])
        keep = valid & (length > 1e-9)
        if keep.any():
            hits.append(candidates[keep])
            midpoints.append((low[keep] + high[keep]) / 2.)
            lengths.append(length[keep])
    if not hits:
        return np.zeros((0, 2), dtype=np.int64), np.zeros((0, 3)), np.zeros(0)
    hits = np.concatenate(hits)
    midpoints = np.concatenate(midpoints)
    lengths = np.concatenate(lengths)
    order = np.lexsort((hits[:, 1], hits[:, 0]))
    return hits[order], midpoints[order], lengths[order]
