"""Apply an authored neutral-body correction with pinned vertex correspondence."""
from functools import lru_cache
import hashlib
from pathlib import Path
import numpy as np

SCULPT = Path(__file__).resolve().parents[3]/'design/authoring/2026-10-04-traveller-reference-study/body-frame-sculpt.npz'


@lru_cache(maxsize=1)
def _load():
    with np.load(SCULPT, allow_pickle=False) as source:
        delta = np.asarray(source['delta'], dtype=np.float64)
        coordinate_hash = str(source['source_coordinates_sha256'])
    if delta.ndim != 2 or delta.shape[1] != 3 or not np.isfinite(delta).all():
        raise ValueError('Authored body sculpt is malformed')
    delta.flags.writeable = False
    return delta, coordinate_hash


def apply_body_sculpt(points, data):
    """Add the same neutral correction before every muscle-state evaluation.

    Compare the retained canonical source, not the possibly trained points.
    An unrelated/reordered vertex set must never silently receive this sculpt.
    """
    delta, expected_hash = _load()
    source = np.asarray(data['coords'])
    points = np.asarray(points, dtype=float)
    if (source.shape != delta.shape or points.shape != delta.shape or
            hashlib.sha256(source.tobytes()).hexdigest() != expected_hash):
        raise ValueError('Authored body sculpt does not match this source mesh')
    if not np.isfinite(points).all():
        raise ValueError('Body sculpt input must be finite')
    return points+delta
