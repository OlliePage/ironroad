"""Quaternion algebra, quantisation, canonical JSON and hashing.

Quaternions are `(x, y, z, w)` (glTF order), unit length. Every function that
takes a quaternion or a vector is vectorised over any leading batch dimensions:
an input shaped `(4,)` returns a scalar-shaped result, `(..., 4)` returns
`(..., ...)`, etc.
"""

from __future__ import annotations

import hashlib
import json
import math
from pathlib import Path

import numpy as np

# Kept in sync with contract.QUANTUM_M (0.1 mm, §1.5); mathutil has no
# dependency on contract.py so this module can be imported by it.
_DEFAULT_QUANTUM_M = 1e-4


def quantize(x: np.ndarray, quantum: float = _DEFAULT_QUANTUM_M) -> np.ndarray:
    """Round `x` (metres) to the nearest multiple of `quantum`, half away from zero; returns float64."""
    x = np.asarray(x, dtype=np.float64)
    inv = 1.0 / quantum
    return np.sign(x) * np.floor(np.abs(x) * inv + 0.5) / inv


def q_identity() -> np.ndarray:
    """The identity rotation `(0, 0, 0, 1)`, float64 shape (4,)."""
    return np.array([0.0, 0.0, 0.0, 1.0], dtype=np.float64)


def q_mul(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """Hamilton product `a * b`, applying `b` first then `a`; vectorised over leading dims, shape (..., 4)."""
    a = np.asarray(a, dtype=np.float64)
    b = np.asarray(b, dtype=np.float64)
    ax, ay, az, aw = a[..., 0], a[..., 1], a[..., 2], a[..., 3]
    bx, by, bz, bw = b[..., 0], b[..., 1], b[..., 2], b[..., 3]
    x = aw * bx + ax * bw + ay * bz - az * by
    y = aw * by - ax * bz + ay * bw + az * bx
    z = aw * bz + ax * by - ay * bx + az * bw
    w = aw * bw - ax * bx - ay * by - az * bz
    return np.stack([x, y, z, w], axis=-1)


def q_conj(q: np.ndarray) -> np.ndarray:
    """Conjugate (= inverse for a unit quaternion), shape (..., 4)."""
    q = np.asarray(q, dtype=np.float64)
    return np.concatenate([-q[..., :3], q[..., 3:4]], axis=-1)


def q_normalize(q: np.ndarray) -> np.ndarray:
    """Unit-length quaternion with scalar part `w >= 0`, shape (..., 4)."""
    q = np.asarray(q, dtype=np.float64)
    norm = np.linalg.norm(q, axis=-1, keepdims=True)
    q = q / norm
    return np.where(q[..., 3:4] < 0.0, -q, q)


def q_from_axis_angle(axis: np.ndarray, degrees: float) -> np.ndarray:
    """Unit quaternion for a right-hand rotation of `degrees` about `axis` (need not be unit), shape (4,)."""
    axis = np.asarray(axis, dtype=np.float64)
    axis = axis / np.linalg.norm(axis)
    half = math.radians(degrees) / 2.0
    s = math.sin(half)
    return np.array([axis[0] * s, axis[1] * s, axis[2] * s, math.cos(half)], dtype=np.float64)


def q_to_matrix(q: np.ndarray) -> np.ndarray:
    """Rotation matrix from a unit quaternion, shape (..., 3, 3)."""
    q = q_normalize(np.asarray(q, dtype=np.float64))
    x, y, z, w = q[..., 0], q[..., 1], q[..., 2], q[..., 3]
    xx, yy, zz = x * x, y * y, z * z
    xy, xz, yz = x * y, x * z, y * z
    wx, wy, wz = w * x, w * y, w * z
    row0 = np.stack([1 - 2 * (yy + zz), 2 * (xy - wz), 2 * (xz + wy)], axis=-1)
    row1 = np.stack([2 * (xy + wz), 1 - 2 * (xx + zz), 2 * (yz - wx)], axis=-1)
    row2 = np.stack([2 * (xz - wy), 2 * (yz + wx), 1 - 2 * (xx + yy)], axis=-1)
    return np.stack([row0, row1, row2], axis=-2)


def q_from_matrix(m: np.ndarray) -> np.ndarray:
    """Unit quaternion from a single (3, 3) rotation matrix, shape (4,). Shepperd's method."""
    m = np.asarray(m, dtype=np.float64)
    trace = m[0, 0] + m[1, 1] + m[2, 2]
    if trace > 0:
        s = math.sqrt(trace + 1.0) * 2.0
        w = 0.25 * s
        x = (m[2, 1] - m[1, 2]) / s
        y = (m[0, 2] - m[2, 0]) / s
        z = (m[1, 0] - m[0, 1]) / s
    elif m[0, 0] > m[1, 1] and m[0, 0] > m[2, 2]:
        s = math.sqrt(1.0 + m[0, 0] - m[1, 1] - m[2, 2]) * 2.0
        w = (m[2, 1] - m[1, 2]) / s
        x = 0.25 * s
        y = (m[0, 1] + m[1, 0]) / s
        z = (m[0, 2] + m[2, 0]) / s
    elif m[1, 1] > m[2, 2]:
        s = math.sqrt(1.0 + m[1, 1] - m[0, 0] - m[2, 2]) * 2.0
        w = (m[0, 2] - m[2, 0]) / s
        x = (m[0, 1] + m[1, 0]) / s
        y = 0.25 * s
        z = (m[1, 2] + m[2, 1]) / s
    else:
        s = math.sqrt(1.0 + m[2, 2] - m[0, 0] - m[1, 1]) * 2.0
        w = (m[1, 0] - m[0, 1]) / s
        x = (m[0, 2] + m[2, 0]) / s
        y = (m[1, 2] + m[2, 1]) / s
        z = 0.25 * s
    return q_normalize(np.array([x, y, z, w], dtype=np.float64))


def q_angle_deg(a: np.ndarray, b: np.ndarray) -> float:
    """Angle in degrees between two rotations, in [0, 180]."""
    a = q_normalize(np.asarray(a, dtype=np.float64))
    b = q_normalize(np.asarray(b, dtype=np.float64))
    dot = np.clip(np.abs(np.sum(a * b, axis=-1)), -1.0, 1.0)
    return np.degrees(2.0 * np.arccos(dot))


def q_slerp(a: np.ndarray, b: np.ndarray, t) -> np.ndarray:
    """Spherical linear interpolation from `a` to `b` at `t` in [0, 1]; vectorised over leading dims."""
    a = q_normalize(np.asarray(a, dtype=np.float64))
    b = q_normalize(np.asarray(b, dtype=np.float64))
    t = np.asarray(t, dtype=np.float64)

    dot = np.sum(a * b, axis=-1, keepdims=True)
    b = np.where(dot < 0, -b, b)
    dot = np.abs(dot)
    dot = np.clip(dot, -1.0, 1.0)

    theta = np.arccos(dot)
    sin_theta = np.sin(theta)

    t_col = t[..., np.newaxis] if np.ndim(t) > 0 else t
    with np.errstate(invalid="ignore", divide="ignore"):
        w_a = np.where(sin_theta > 1e-8, np.sin((1.0 - t_col) * theta) / sin_theta, 1.0 - t_col)
        w_b = np.where(sin_theta > 1e-8, np.sin(t_col * theta) / sin_theta, t_col)
    result = w_a * a + w_b * b
    return q_normalize(result)


def rotate(q: np.ndarray, v: np.ndarray) -> np.ndarray:
    """Rotate vector(s) `v` by unit quaternion(s) `q`; vectorised over leading dims, shape (..., 3)."""
    q = q_normalize(np.asarray(q, dtype=np.float64))
    v = np.asarray(v, dtype=np.float64)
    qxyz = q[..., :3]
    qw = q[..., 3:4]
    t = 2.0 * np.cross(qxyz, v)
    return v + qw * t + np.cross(qxyz, t)


def canonical_json(obj) -> bytes:
    """UTF-8 canonical JSON (§9.3): sorted keys, `(',', ':')` separators, ensure_ascii,
    no trailing newline. `str`, `bool`, `None`, `list`/`tuple` and `dict` (string
    keys only) pass through; a plain Python `int` or a numpy integer is accepted
    and normalised to `int`. Any other type -- a `float` included, since §9.3's
    key is built from integers only -- raises `ValueError` naming the offending
    value.
    """

    def _normalize(o):
        if o is None:
            return None
        if isinstance(o, bool):
            return o
        if isinstance(o, (int, np.integer)):
            return int(o)
        if isinstance(o, str):
            return o
        if isinstance(o, dict):
            normalized = {}
            for k, v in o.items():
                if not isinstance(k, str):
                    raise ValueError(f"canonical_json: non-string key: {k!r}")
                normalized[k] = _normalize(v)
            return normalized
        if isinstance(o, (list, tuple)):
            return [_normalize(item) for item in o]
        raise ValueError(f"canonical_json: unsupported type {type(o).__name__}: {o!r}")

    normalized = _normalize(obj)
    text = json.dumps(normalized, sort_keys=True, separators=(",", ":"), ensure_ascii=True)
    return text.encode("utf-8")


def sha256_hex(data: bytes) -> str:
    """Hex-encoded SHA-256 digest of `data`."""
    return hashlib.sha256(data).hexdigest()


def sha256_file(path) -> str:
    """Hex-encoded SHA-256 digest of the file at `path`, read whole."""
    return sha256_hex(Path(path).read_bytes())


def blender_to_canonical(p: np.ndarray) -> np.ndarray:
    """Blender `(bx, by, bz)` to canonical `(bx, bz, -by)`; vectorised over the last axis (§1.5)."""
    p = np.asarray(p, dtype=np.float64)
    return np.stack([p[..., 0], p[..., 2], -p[..., 1]], axis=-1)


def canonical_to_blender(p: np.ndarray) -> np.ndarray:
    """Canonical `(x, y, z)` to Blender `(x, -z, y)`; vectorised over the last axis (§1.5)."""
    p = np.asarray(p, dtype=np.float64)
    return np.stack([p[..., 0], -p[..., 2], p[..., 1]], axis=-1)
