"""Render the MakeHuman traveller in the approved pixel style (AD-040).

The body comes from `mpfb_body.py` (MakeHuman base and targets exported once
from Blender by `mpfb_build.py`); the kit (linen loincloth, Ironbound
Barbell) is built here around the posed body; the finish is the approved
ladder's: hard light bands per material, a dark warm-brown ink outline,
contour lines where a limb crosses the body, the face simplified the way a
pixel artist draws it (a solid beard block, dark eye pixels, a brow line).

Orthographic front view with a slight downward tilt, rendered at 4x and
reduced by majority vote per native pixel, so silhouettes stay clean with no
anti-aliased fringe. Deterministic numpy throughout.

    python3 tools/character/pixel/mpfb_render.py --levels '{"biceps": 99}' --height 150 --out X.png
"""

from __future__ import annotations

import argparse
from functools import lru_cache
import json
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import mpfb_body as mb  # noqa: E402
from raster import rasterize, vertex_normals  # noqa: E402
from relief import relief  # noqa: E402
import anatomy  # noqa: E402
from subdiv import loop_map  # noqa: E402

SUPERSAMPLE = 4
TILT_DEG = 7.0
# Toward the light: the viewer's upper left, in front.
LIGHT = np.array([-0.68, -0.45, 0.58])
LIGHT = LIGHT / np.linalg.norm(LIGHT)
# Figure frame (metres, rest height of the standing figure, head scale included).
FRAMES = {"standing": (-0.80, 1.03), "seated": (-0.20, 1.03)}

# Valleys between muscles darken by this much n.L per millimetre of depth.
CAVITY_GAIN = 0.45 * 1000 / 2  # 2 mm of valley: about one band darker
CAVITY_PASSES = 6
LINE_DARKEN = 0.45
SKIN_LIGHT_RELIEF = False  # with an external shading render, skip the drawn heads
RIM = 0.9
RIM_DIR = np.array([-0.85, 0.35, 0.40]) / np.linalg.norm([-0.85, 0.35, 0.40])
# Kit drawn over the body where the approved art draws it so (metres nearer).
FRONT_BIAS = 0.08
INK, LINE = 1, 2
MATERIALS = {
    #             band colours, dark -> light            thresholds on n.L
    "skin": (
        [(83, 48, 27), (127, 76, 43), (160, 96, 55), (182, 111, 67), (202, 128, 75)],
        (-0.15, 0.20, 0.50, 0.72),
    ),
    # Drawn anatomy lines: the skin's own bands, shaded LINE_DARKEN lower.
    "skin_line": ([(83, 48, 27), (127, 76, 43), (160, 96, 55), (182, 111, 67), (202, 128, 75)], (-0.15, 0.20, 0.50, 0.72)),
    "beard": ([(36, 23, 17), (83, 48, 27)], (0.88,)),
    "eye": ([(22, 15, 10)], ()),
    "eye_white": ([(205, 168, 130)], ()),
    "brow": ([(56, 36, 22)], ()),
    "lip": ([(122, 70, 44)], ()),
    "mouth": ([(160, 96, 55)], ()),
    "cloth": ([(131, 112, 95), (174, 142, 110), (205, 168, 130), (227, 192, 157)], (-0.30, 0.15, 0.62)),
    "knot": ([(131, 112, 95), (174, 142, 110), (205, 168, 130), (227, 192, 157)], (-0.30, 0.20, 0.65)),
    "grip": ([(70, 36, 14), (120, 66, 32), (165, 100, 55)], (0.15, 0.60)),
    "grip_dark": ([(52, 28, 12), (88, 48, 24)], (0.40,)),
    "collar": ([(85, 76, 70), (172, 184, 195), (220, 226, 229)], (0.10, 0.60)),
    "bar": ([(30, 62, 98), (60, 105, 150), (150, 190, 225)], (0.10, 0.75)),
    "plate": (
        [(32, 21, 17), (85, 76, 70), (172, 184, 195)],
        (0.20, 0.85),
    ),
    "loop": ([(110, 60, 28), (182, 111, 67)], (0.30,)),
}
CLOTH_LINE = 3
COLOURS = {0: (0, 0, 0), INK: (24, 14, 8), LINE: (112, 64, 36), CLOTH_LINE: (98, 82, 66)}
LABEL = {}
_next = 4
for _name, (_bands, _) in MATERIALS.items():
    for _b, _c in enumerate(_bands):
        LABEL[(_name, _b)] = _next
        COLOURS[_next] = _c
        _next += 1
MAT_ID = {name: i for i, name in enumerate(MATERIALS)}
SKIN_GROUP = {"skin", "skin_line", "beard", "eye", "eye_white", "brow", "lip", "mouth"}
FEATURES = ("eye", "eye_white", "brow", "lip", "mouth", "grip", "bar", "loop", "skin_line")
FEATURE_LABELS = [LABEL[(n, b)] for (n, b) in LABEL if n in FEATURES]
LABEL_SKIN = np.zeros(max(COLOURS) + 1, dtype=bool)
LABEL_DARKER = np.arange(max(COLOURS) + 1)
LABEL_DARKEST = np.arange(max(COLOURS) + 1)
for (_name, _b), _label in LABEL.items():
    LABEL_SKIN[_label] = _name in SKIN_GROUP
    if _b > 0:
        LABEL_DARKER[_label] = LABEL[(_name, _b - 1)]
    LABEL_DARKEST[_label] = LABEL[(_name, 0)] if _name != "skin_line" else LABEL[("skin", 0)]
    if _name in ("cloth", "knot"):
        LABEL_DARKEST[_label] = CLOTH_LINE


# ---------------------------------------------------------------- primitives


def frame_for(axis):
    a = np.asarray(axis, float)
    a = a / np.linalg.norm(a)
    helper = np.array([1.0, 0, 0]) if abs(a[0]) < 0.9 else np.array([0, 1.0, 0])
    u = np.cross(a, helper)
    u /= np.linalg.norm(u)
    return a, u, np.cross(a, u)


def tube(path, radius, sides=10, caps=True):
    """A tube along a polyline; radius may be a scalar or one per path point."""
    path = np.asarray(path, float)
    r = np.broadcast_to(np.asarray(radius, float), (len(path),))
    pts = []
    for i, p in enumerate(path):
        d = path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]
        _, u, v = frame_for(d)
        ang = np.linspace(0, 2 * np.pi, sides, endpoint=False)
        pts.append(p + r[i] * (np.cos(ang)[:, None] * u + np.sin(ang)[:, None] * v))
    pts = np.vstack(pts)
    faces = []
    for i in range(len(path) - 1):
        for k in range(sides):
            a, b = i * sides + k, i * sides + (k + 1) % sides
            c, d = a + sides, b + sides
            faces += [(a, b, d), (a, d, c)]
    if caps:
        n = len(pts)
        pts = np.vstack([pts, path[0], path[-1]])
        last = (len(path) - 1) * sides
        for k in range(sides):
            faces.append((n, (k + 1) % sides, k))
            faces.append((n + 1, last + k, last + (k + 1) % sides))
    return pts, np.asarray(faces)


def ellipsoid(centre, radii, axes=np.eye(3), sides=14, rings=9):
    th = np.linspace(0, np.pi, rings)
    ph = np.linspace(0, 2 * np.pi, sides, endpoint=False)
    unit = np.stack(
        [
            np.sin(th)[:, None] * np.cos(ph),
            np.sin(th)[:, None] * np.sin(ph),
            np.cos(th)[:, None] + 0 * ph,
        ],
        -1,
    ).reshape(-1, 3)
    pts = centre + (unit * radii) @ np.asarray(axes)
    faces = []
    for i in range(rings - 1):
        for k in range(sides):
            a, b = i * sides + k, i * sides + (k + 1) % sides
            faces += [(a, b, b + sides), (a, b + sides, a + sides)]
    return pts, np.asarray(faces)


CRISP_FULL_M = 0.012  # a head this high (metres) is fully crisp
UNSHARP, UNSHARP_SIGMA = 0.8, 3.0  # local-contrast gain and radius (native pixels)
# Cumulative share of skin in each band (dark to light) on a carved body,
# measured from the approved level-99 figure, and the n.L each maps to.
TONE_SHARES = (0.0, 0.05, 0.17, 0.35, 0.60, 1.0)
TONE_LAM = (-0.45, -0.15, 0.20, 0.50, 0.72, 1.0)
CREASE_MAX = 0.55
HEAD_CAVITY_CUT = 0.85
HEAD_DIRECT = 0.7  # share of direct light on fully grown heads (the rest is the Blender render)  # a crease darkens by about one band, never more


def masked_blur(values, mask, sigma):
    """Gaussian blur of values over mask only (normalised), separable."""
    r = int(3 * sigma)
    k = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma) ** 2)
    k /= k.sum()

    def blur(a):
        a = np.apply_along_axis(lambda row: np.convolve(row, k, "same"), 1, a)
        return np.apply_along_axis(lambda col: np.convolve(col, k, "same"), 0, a)

    m = mask.astype(float)
    num = blur(np.where(mask, values, 0.0))
    den = blur(m)
    return np.where(den > 1e-6, num / np.maximum(den, 1e-6), values)


HEAD_CREASE_GAIN = 0.45 * 1000 / 2  # n.L per metre of crease depth: 2 mm about one band


def smooth_scalar(values, faces, passes):
    edges = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])
    edges = np.concatenate([edges, edges[:, ::-1]])
    count = np.bincount(edges[:, 0], minlength=len(values)).astype(float)
    out = values.astype(float).copy()
    for _ in range(passes):
        acc = np.bincount(edges[:, 0], weights=out[edges[:, 1]], minlength=len(values))
        out = np.where(count > 0, 0.5 * out + 0.5 * acc / np.maximum(count, 1), out)
    return out


def concavity(points, faces, passes=CAVITY_PASSES):
    """Per-vertex valley depth in metres: how far the surface sits below its
    smoothed self along the normal. Broad (several rings), so the grooves
    between grown muscles read, not just fine creases."""
    edges = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])
    edges = np.unique(np.sort(edges, axis=1), axis=0)
    edges = np.concatenate([edges, edges[:, ::-1]])
    count = np.bincount(edges[:, 0], minlength=len(points)).astype(float)
    used = count > 0
    smooth = points.copy()
    for _ in range(passes):
        acc = np.zeros_like(points)
        np.add.at(acc, edges[:, 0], smooth[edges[:, 1]])
        smooth = np.where(used[:, None], 0.5 * smooth + 0.5 * acc / np.maximum(count, 1)[:, None], smooth)
    n = vertex_normals(points, faces)
    c = ((smooth - points) * n).sum(1)
    c[~used] = 0.0
    # Valleys darken; ridges only catch a little light.
    return np.clip(c, -0.0015, 0.006)


# Light the body with softened normals: the bands then follow the big forms
# (a pixel artist's shapes) instead of every small facet of the mesh.
NORMAL_SMOOTH_PASSES = 3
# Where the muscle heads have grown the normals are smoothed less, so their
# creases stay sharp (levels 1-60, with no heads, are unchanged).
CRISP_SMOOTH_PASSES = 1


def smooth_normals(points, faces, smooth_mask, passes=None):
    n = vertex_normals(points, faces)
    edges = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])
    edges = np.concatenate([edges, edges[:, ::-1]])
    count = np.bincount(edges[:, 0], minlength=len(points)).astype(float)
    for _ in range(NORMAL_SMOOTH_PASSES if passes is None else passes):
        acc = np.zeros_like(n)
        np.add.at(acc, edges[:, 0], n[edges[:, 1]])
        avg = acc / np.maximum(count, 1)[:, None]
        n = np.where(smooth_mask[:, None] & (count[:, None] > 0), 0.5 * n + 0.5 * avg, n)
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    return n


class Scene:
    def __init__(self):
        self.pts, self.faces, self.mat, self.piece, self.cav = [], [], [], [], []
        self.ref, self.zone, self.bias, self.region, self.accent, self.crisp = [], [], [], [], [], []
        self.n = 0

    def add(self, pts, faces, material, piece, cav=None, ref=None, zone=None, bias=0.0, region=None, accent=None, crisp=None):
        pts = np.asarray(pts, float)
        self.accent.append(np.zeros(len(pts)) if accent is None else accent)
        self.crisp.append(np.zeros(len(pts)) if crisp is None else crisp)
        self.region.append(np.full(len(pts), -1) if region is None else region)
        self.bias.append(np.full(len(pts), bias))
        self.ref.append(np.zeros_like(pts) if ref is None else ref)
        self.zone.append(np.full(len(pts), ZONE_KIT) if zone is None else zone)
        self.cav.append(np.zeros(len(pts)) if cav is None else cav)
        self.pts.append(pts)
        self.faces.append(np.asarray(faces) + self.n)
        m = np.asarray(material)
        self.mat.append(np.broadcast_to(m, (len(pts),)) if m.ndim == 0 else m)
        self.piece.append(np.full(len(pts), piece))
        self.n += len(pts)

    def arrays(self):
        return (
            np.vstack(self.pts),
            np.vstack(self.faces),
            np.concatenate(self.mat).astype(int),
            np.concatenate(self.piece),
            np.concatenate(self.cav),
            np.vstack(self.ref),
            np.concatenate(self.zone),
            np.concatenate(self.bias),
            np.concatenate(self.region),
            np.concatenate(self.accent),
            np.concatenate(self.crisp),
        )


# ---------------------------------------------------------------- the face


# Body zones, per vertex, so face and anatomy paint can run per sample.
ZONE_KIT, ZONE_SKIN, ZONE_HEAD, ZONE_TORSO, ZONE_EYE, ZONE_EAR, ZONE_NIPPLE = range(7)


def body_zones(body: mb.Body) -> np.ndarray:
    B = body.base
    zone = np.full(len(B), ZONE_SKIN)
    torso = body.membership[:, [mb.SKILLS.index("chest"), mb.SKILLS.index("back")]].sum(1) > 0.5
    zone[torso] = ZONE_TORSO
    zone[(body.membership[:, mb.STATIC] > 0.5) & (B[:, 2] > 0.70)] = ZONE_HEAD
    zone[body.groups["ears"]] = ZONE_EAR
    zone[body.groups["nipple"]] = ZONE_NIPPLE
    zone[body.groups["helper-l-eye"] | body.groups["helper-r-eye"]] = ZONE_EYE
    return zone


def face_landmarks(body: mb.Body) -> dict:
    """Eye and mouth positions of the rest head, so the paint follows the face."""
    B = body.base
    eye = B[body.groups["helper-l-eye"]]
    return {
        "eye_x": float(np.abs(eye[:, 0]).mean()),
        "eye_z": float(eye[:, 2].mean()),
        "mouth_z": float(B[body.groups["lips"], 2].mean()),
    }


def paint_face(P: np.ndarray, zone: np.ndarray, lm: dict) -> np.ndarray:
    """Material per sample on the head, from its rest position, as a pixel artist draws it.

    The character sheet's face at widget size: a short dark beard following
    the jaw from the sideburns (half way down the ear) round the chin, a
    moustache, a skin-toned mouth inside it, two dark eyes with a light fleck
    under heavy, slightly frowning brows, and the nose's shadowed side.
    """
    x, y, z = P[:, 0], P[:, 1], P[:, 2]
    ax = np.abs(x)
    mz, ez, ex = lm["mouth_z"], lm["eye_z"], lm["eye_x"]
    mat = np.full(len(P), MAT_ID["skin"])
    head = zone == ZONE_HEAD
    cheek = mz + 0.024 + 0.026 * mb.smoothstep(0.022, 0.068, ax)
    under = mz - 0.030 + 0.045 * mb.smoothstep(-0.135, -0.07, y)
    beard = head & (z < cheek) & (z > under) & (y < -0.050 + 0.025 * mb.smoothstep(mz + 0.015, mz + 0.06, z))
    beard &= ~((ax < 0.010) & (z > mz + 0.019))  # skin between moustache and nose
    mat[beard] = MAT_ID["beard"]
    mouth = head & (ax < 0.015) & (np.abs(z - mz) < 0.0030) & (y < -0.13)
    mat[mouth] = MAT_ID["mouth"]
    brow_z = ez + 0.018 + 0.20 * (np.clip(ax, 0.012, 0.046) - 0.012)
    brow = head & (ax > 0.008) & (ax < 0.052) & (np.abs(z - brow_z) < 0.0052) & (y < -0.10)
    mat[brow] = MAT_ID["brow"]
    mat[zone == ZONE_EYE] = MAT_ID["eye"]
    mat[zone == ZONE_NIPPLE] = MAT_ID["lip"]
    nose_side = head & (x > 0.004) & (x < 0.017) & (z > mz + 0.021) & (z < ez - 0.010) & (y < -0.150)
    mat[nose_side] = MAT_ID["skin_line"]
    nostril = head & (np.abs(ax - 0.010) < 0.005) & (np.abs(z - mz - 0.023) < 0.0035) & (y < -0.15)
    mat[nostril] = MAT_ID["lip"]
    eye_x = np.abs(ax - ex)
    socket = ((zone == ZONE_HEAD) | (zone == ZONE_EYE)) & (y < -0.10)
    socket &= (eye_x / 0.0145) ** 2 + ((z - ez) / 0.0060) ** 2 < 1
    mat[socket] = MAT_ID["eye_white"]
    mat[socket & (eye_x < 0.0068)] = MAT_ID["eye"]
    return mat


# Lines a pixel artist draws, in rest x/z metres on the front of the torso
# (mirrored): the starved man's collarbones, sternum and ribs, gone as their
# skill grows, and the trained man's pec line, abs and serratus, appearing as
# theirs grows. (line, skill, shown from weight, gone at weight).
ANATOMY = (
    ([(0.020, 0.652), (0.080, 0.664), (0.150, 0.652)], "shoulders", -1, 0.45),  # collarbone
    ([(0.000, 0.625), (0.000, 0.500)], "chest", -1, 0.30),  # sternum
    ([(0.025, 0.590), (0.090, 0.578), (0.150, 0.556)], "chest", -1, 0.20),
    ([(0.030, 0.548), (0.095, 0.534), (0.155, 0.508)], "chest", -1, 0.30),
    ([(0.035, 0.510), (0.095, 0.494), (0.152, 0.466)], "chest", -1, 0.30),
    ([(0.040, 0.474), (0.095, 0.455), (0.148, 0.426)], "chest", -1, 0.30),
    ([(0.045, 0.440), (0.095, 0.418), (0.140, 0.390)], "chest", -1, 0.30),
    ([(0.000, 0.490), (0.055, 0.440), (0.105, 0.385)], "chest", -1, 0.25),  # costal arch
    ([(0.012, 0.472), (0.080, 0.455), (0.140, 0.468), (0.175, 0.505)], "chest", 0.30, 2),  # pecs
    ([(0.000, 0.462), (0.000, 0.250)], "chest", 0.35, 2),  # linea alba
    ([(0.012, 0.412), (0.062, 0.404)], "chest", 0.45, 2),  # abs
    ([(0.012, 0.357), (0.064, 0.350)], "chest", 0.45, 2),
    ([(0.012, 0.302), (0.060, 0.298)], "chest", 0.55, 2),
    ([(0.012, 0.250), (0.055, 0.250)], "chest", 0.70, 2),
    ([(0.064, 0.420), (0.070, 0.350), (0.064, 0.270)], "chest", 0.60, 2),  # abs' outer edge
    ([(0.142, -0.010), (0.158, -0.120), (0.150, -0.230)], "quads", 0.45, 2),  # outer sweep
    ([(0.110, 0.000), (0.118, -0.200)], "quads", 0.55, 2),  # rectus femoris
    ([(0.078, -0.150), (0.090, -0.235), (0.118, -0.268)], "quads", 0.45, 2),  # teardrop
    ([(0.128, 0.445), (0.150, 0.425)], "back", 0.55, 2),  # serratus
    ([(0.126, 0.415), (0.148, 0.395)], "back", 0.55, 2),
)
ANATOMY_HALF_WIDTH = 0.0042


ABS_ROWS = (0.462, 0.412, 0.357, 0.302, 0.250)
ABS_HALF_WIDTH = 0.066


def abs_relief(P: np.ndarray, zone: np.ndarray, weight: float) -> np.ndarray:
    """n.L offset that draws each abdominal block lit on top and shaded below,
    the way the approved ladder paints a trained stomach."""
    strength = 0.45 * np.clip((weight - 0.35) / 0.40, 0.0, 1.0)
    out = np.zeros(len(P))
    if strength == 0:
        return out
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    on = (zone == ZONE_TORSO) & (y < -0.06) & (x < ABS_HALF_WIDTH) & (z < ABS_ROWS[0]) & (z > ABS_ROWS[-1])
    rows = np.array(ABS_ROWS)
    k = np.clip(np.searchsorted(-rows, -z) - 1, 0, len(rows) - 2)
    v = (rows[k] - z) / (rows[k] - rows[k + 1])  # 0 at a block's top, 1 at its bottom
    out[on] = strength * (0.8 - 1.6 * v[on]) * (1.0 - 0.4 * x[on] / ABS_HALF_WIDTH)
    return out


def paint_anatomy(P: np.ndarray, zone: np.ndarray, mat: np.ndarray, weights: dict) -> np.ndarray:
    front = ((zone == ZONE_TORSO) | (zone == ZONE_SKIN)) & (P[:, 1] < -0.06) & (mat == MAT_ID["skin"])
    q = P[front][:, [0, 2]]
    hit = np.zeros(len(q), dtype=bool)
    for line, skill, shown, gone in ANATOMY:
        if not shown <= weights[skill] < gone:
            continue
        pts = np.array(line, float)
        for mirror in (1.0, -1.0):
            seg = pts * [mirror, 1.0]
            for a, b in zip(seg[:-1], seg[1:]):
                ab = b - a
                t = np.clip(((q - a) @ ab) / (ab @ ab), 0, 1)
                hit |= np.linalg.norm(q - (a + t[:, None] * ab), axis=1) < ANATOMY_HALF_WIDTH
    out = mat.copy()
    sub = out[front]
    sub[hit] = MAT_ID["skin_line"]
    out[front] = sub
    return out


# ---------------------------------------------------------------- the kit


def posed_heads(body, mats):
    h = np.c_[body.bone_head, np.ones(len(body.bone_head))]
    return np.einsum("bij,bj->bi", mats, h)[:, :3]


def curtain(body_pts, X, Z, gap):
    """Depth (y) of cloth hanging in front of the body over the grid X, Z."""
    nv, nu = X.shape
    front = np.full(X.shape, np.nan)
    for i in range(nv):
        near_z = body_pts[np.abs(body_pts[:, 2] - Z[i].mean()) < 0.03]
        for j in range(nu):
            col = near_z[np.abs(near_z[:, 0] - X[i, j]) < 0.03]
            if len(col):
                front[i, j] = col[:, 1].min()
    # The cloth hangs: it bridges gaps (between the legs) at the depth of the
    # row's nearest point, never tucks back sharply, and stays smooth.
    for i in range(nv):
        row = front[i]
        fill = np.nanmin(row) if np.isfinite(row).any() else front[i - 1].min()
        front[i] = np.where(np.isfinite(row), row, fill)
    for i in range(1, nv):
        front[i] = np.minimum(front[i], front[i - 1] + 0.004)
    k = np.array([1, 2, 3, 2, 1], float) / 9
    for _ in range(2):
        front = np.apply_along_axis(lambda r: np.convolve(np.pad(r, 2, mode="edge"), k, "valid"), 1, front)
    return front - gap


def grid_faces(nv, nu):
    faces = []
    for i in range(nv - 1):
        for j in range(nu - 1):
            a = i * nu + j
            faces += [(a, a + 1, a + nu + 1), (a, a + nu + 1, a + nu)]
    return faces


def loincloth(scene, body, rest, posed, normals, pose_name):
    """A linen wrap low on the hips, a front panel and a knot on the left hip."""
    B = body.base
    x, y, z = B[:, 0], B[:, 1], B[:, 2]
    limb = body.membership[:, [mb.SKILLS.index(s) for s in ("biceps", "triceps", "forearms")]].sum(1) > 0.01
    top = 0.165
    band = (z < top) & (z > 0.060) & ~limb
    groin = (np.abs(x) < 0.075) & (z > -0.06) & (z <= top) & (y < 0.0) & ~limb
    seat = (y > 0.0) & (np.abs(x) < 0.15) & (z > 0.0) & (z <= top) & ~limb
    sel = (band | groin | seat) & body.groups["body"]
    f = body.faces[sel[body.faces].all(1)]
    used = np.unique(f)
    remap = -np.ones(len(B), dtype=int)
    remap[used] = np.arange(len(used))
    shell = posed[used] + normals[used] * 0.008
    scene.add(shell, remap[f], MAT_ID["cloth"], 1)

    # Front panel: hangs from just under the waistband, wider at the hem, the
    # hem slanting down to the figure's left (the viewer's right).
    ring = posed[used][np.abs(B[used, 2] - (top - 0.006)) < 0.010]
    front_ring = ring[ring[:, 1] < np.median(ring[:, 1])]
    ztop = float(np.median(front_ring[:, 2])) - 0.012
    half = 0.80 * float(np.ptp(ring[:, 0])) / 2
    cx = float(np.mean(ring[:, 0])) + 0.008
    nu, nv = 26, 30
    u = np.linspace(0, 1, nu)
    v = np.linspace(0, 1, nv)
    hem = (0.09 + 0.04 * u) if pose_name == "seated" else (0.21 + 0.17 * u**1.4)
    flare = 1.0 + 0.30 * v
    X = cx + (u[None, :] * 2 - 1) * half * flare[:, None]
    Z = ztop - v[:, None] * hem[None, :]
    Y = curtain(posed[body.groups["body"]], X, Z, 0.014)
    Y -= 0.007 * np.sin(u * np.pi * 4.5 + v[:, None] * 2.0) * (0.25 + v[:, None])  # folds
    if pose_name != "seated":  # seated, the wrap alone covers him; a panel would bunch on the lap
        scene.add(np.stack([X, Y, Z], -1).reshape(-1, 3), grid_faces(nv, nu), MAT_ID["cloth"], 1)

    # The rolled top edge of the wrap.
    order = np.argsort(np.arctan2(ring[:, 0] - ring[:, 0].mean(), ring[:, 1] - ring[:, 1].mean()))
    roll = ring[order]
    roll = roll + (roll - roll.mean(0)) * [0.10, 0.10, 0.0] + [0, 0, 0.004]
    p, fc = tube(np.vstack([roll, roll[:1]]), 0.010, sides=6, caps=False)
    scene.add(p, fc, MAT_ID["cloth"], 1)

    # Knot on the figure's left hip, two tails hanging from it.
    # At the panel's top corner on the figure's left, in front of the cloth.
    knot_c = np.array([cx + half * 0.92, Y[0, -1] - 0.012, ztop + 0.006])
    for dx in (-0.020, 0.020):  # the two loops of the bow
        p, fc = ellipsoid(knot_c + [dx, 0, 0.004], (0.020, 0.013, 0.016))
        scene.add(p, fc, MAT_ID["knot"], 3, bias=0.02)
    p, fc = ellipsoid(knot_c, (0.013, 0.016, 0.014))
    scene.add(p, fc, MAT_ID["knot"], 3, bias=0.02)
    for dx, length, width in ((-0.010, 0.17, 0.020), (0.016, 0.13, 0.018)):
        start = knot_c + np.array([dx, -0.004, -0.012])
        tail_x = np.linspace(0, 1, 7)
        path = [start + np.array([0.010 * t, -0.006 * t, -length * t]) for t in tail_x]
        p, fc = tube(path, np.linspace(width * 0.7, width, 7), sides=6)
        p = (p - start) * [1.0, 0.35, 1.0] + start  # a flat ribbon of linen
        scene.add(p, fc, MAT_ID["knot"], 3, bias=0.02)


def barbell(scene, body, posed, mats, pose_name):
    """The Ironbound Barbell as the approved art holds it: the fist round the
    leather-wrapped grip near the top of the bar (a blue end cap just above
    the fist), the grip running on below the fist to a silver collar, the
    leather loop hanging from the bottom of the grip, then the blue bar and
    the round plate stack down by the foot."""
    hand_bones = [
        i for i, b in enumerate(body.bones)
        if b.endswith(".R") and b.startswith(("finger2", "finger3", "finger4", "finger5"))
    ]
    # The curled fingers: the fist proper, not the whole hand.
    fist = posed[body.weights[:, hand_bones].sum(1) > 0.5].mean(0)
    if pose_name == "seated":
        # Across his thighs, angled toward us so the plates read as a round
        # stack beyond his left knee; the loop hangs over his right shin.
        down = np.array([0.85, -0.45, -0.12])
        hang, side, reach, lap = np.array([0.0, -0.3, -1.0]), np.array([0.0, -1.0, 0.0]), 0.62, 0.06
    else:
        down = np.array([-0.16, 0.06, -1.0])  # hanging, plates down by the foot
        hang, side, reach, lap = None, np.array([1.0, -0.4, 0.0]), 0.60, 0.0
    down /= np.linalg.norm(down)
    hang = down if hang is None else hang / np.linalg.norm(hang)
    side /= np.linalg.norm(side)
    top = fist + np.array([0.0, -0.010, 0.0]) - down * 0.045
    grip_end = top + down * 0.26
    collar = grip_end + down * 0.022
    plates_top = top + down * reach
    bar_end = top + down * (reach + 0.17)
    # The end cap above the fist, drawn over the hand as the approved art does.
    p, f = tube([top - down * 0.022, top], 0.020, sides=10)
    scene.add(p, f, MAT_ID["bar"], 5, bias=FRONT_BIAS + lap)
    # The wrapped grip: inside the fist it keeps its true depth (the fingers
    # wrap it); alternating light and dark turns of leather all the way down.
    turns = np.linspace(0.0, 0.26, 11)
    for k, (a, b) in enumerate(zip(turns[:-1], turns[1:])):
        p, f = tube([top + down * a, top + down * b], 0.025 if k % 2 else 0.022, sides=10)
        scene.add(p, f, MAT_ID["grip"] if k % 2 else MAT_ID["grip_dark"], 4, bias=lap)
    p, f = tube([grip_end, collar], 0.024, sides=10)
    scene.add(p, f, MAT_ID["collar"], 5, bias=lap)
    p, f = tube([collar, bar_end], 0.018, sides=10)
    scene.add(p, f, MAT_ID["bar"], 5, bias=lap)
    p, f = tube([plates_top - down * 0.020, plates_top], 0.026, sides=12)
    scene.add(p, f, MAT_ID["collar"], 5, bias=lap)
    for k in range(4):
        a = plates_top + down * (0.002 + k * 0.032)
        p, f = tube([a, a + down * 0.028], 0.10 if k in (1, 2) else 0.094, sides=28)
        scene.add(p, f, MAT_ID["plate"], 6, bias=lap)
    # The leather loop: a teardrop hanging from the bottom of the grip,
    # beside the bar on the side away from his leg.
    drop = ((0.00, 0.000), (0.04, 0.030), (0.09, 0.052), (0.15, 0.058), (0.19, 0.045),
            (0.205, 0.025), (0.19, 0.010), (0.12, 0.004), (0.05, 0.001), (0.00, 0.000))
    anchor = grip_end - down * 0.01
    loop = [anchor + hang * d + side * sd for d, sd in drop]
    p, f = tube(loop, 0.009, sides=6)
    scene.add(p, f, MAT_ID["loop"], 10, bias=0.03 + lap)


# ---------------------------------------------------------------- scene


@lru_cache(maxsize=1)
def body_subdivision():
    """Loop subdivision of the body (eyes kept as they are), built once."""
    body = mb.load()
    body_faces = body.faces[body.groups["body"][body.faces].all(1)]
    return loop_map(body_faces, len(body.base))


def build_scene(levels: dict, pose_name: str = "standing"):
    body = mb.load()
    rest = mb.morph(body, levels)
    mats = mb.pose_matrices(body, pose_name, levels)
    h = np.c_[rest, np.ones(len(rest))]
    posed = np.einsum("vb,bij,vj->vi", body.weights, mats, h)[:, :3]
    body_faces = body.faces[body.groups["body"][body.faces].all(1)]
    normals = vertex_normals(posed, body_faces)
    eyes = body.groups["helper-l-eye"] | body.groups["helper-r-eye"]
    eye_faces = body.faces[eyes[body.faces].all(1)]
    # Render a once-subdivided body so the bands follow forms, not polygons.
    sub = body_subdivision()
    fine = sub.apply(posed)
    # The muscle heads' fine detail (anatomy.py): morph() placed them on the
    # base mesh, which subdivision softens; restore their full crispness here.
    heads = anatomy.fine_heights(levels)
    detail = heads - sub.apply(anatomy.base_heights(levels))
    fine = fine + detail[:, None] * vertex_normals(fine, sub.faces)
    # Shade each crease between heads, as the approved art draws it: the
    # valleys of the head field itself (not of the whole body, whose broad
    # forms the light already shows).
    carved = anatomy.fine_heights(levels, carved_only=True)
    accent = -np.minimum(HEAD_CREASE_GAIN * np.clip(smooth_scalar(carved, sub.faces, 2) - carved, 0.0, None), CREASE_MAX)
    fine[: len(posed)][eyes] = posed[eyes]  # the eyes are not part of the subdivided surface
    faces = np.concatenate([sub.faces, eye_faces])
    ref = sub.apply(body.base)
    ref[: len(posed)][eyes] = body.base[eyes]
    zones = body_zones(body)[sub.parent]
    regions = mb.display_regions(body)[sub.parent]
    scene = Scene()
    cav = concavity(fine, sub.faces)
    cav[zones == ZONE_HEAD] *= 0.3  # keep the face clean; its features are drawn
    # How much of each vertex is carved by grown heads (0 at level 60 and below).
    crisp = np.clip(carved / CRISP_FULL_M, 0.0, 1.0)
    crisp = np.clip(smooth_scalar(crisp, sub.faces, 6) * 2.0, 0.0, 1.0)
    # The broad valley shading would ink every gap between grown heads; there
    # the heads' own crease accent does that job, one band deep.
    cav = cav * (1.0 - HEAD_CAVITY_CUT * crisp)
    scene.add(fine, faces, MAT_ID["skin"], 0, cav, ref, zones, region=regions, accent=accent, crisp=crisp)
    loincloth(scene, body, rest, posed, normals, pose_name)
    barbell(scene, body, posed, mats, pose_name)
    return scene.arrays()


def camera(tilt=TILT_DEG):
    t = np.radians(tilt)
    toward = np.array([0.0, -np.cos(t), np.sin(t)])
    up = np.array([0.0, np.sin(t), np.cos(t)])
    return toward, up


def raster_frame(height_px, width_px, pose_name):
    """The supersampled pixel grid: scale (px per metre at 1x), margin, W, H."""
    lo, hi = FRAMES[pose_name]
    scale = height_px / (FRAMES["standing"][1] - FRAMES["standing"][0])
    height_px = int(round((hi - lo) * scale))
    width_px = width_px or int(round(height_px * 0.86))
    margin = max(2, round(height_px * 0.02))
    return scale, margin, width_px * SUPERSAMPLE, (height_px + 2 * margin) * SUPERSAMPLE


def render_labels(levels, height_px, width_px=None, pose_name="standing", yaw_deg=0.0, skin_light=None):
    """skin_light: optional (H, W, 2) luminance and coverage from an external
    shading render aligned to this grid (`mpfb_blender_light.py`); where it
    covers the body it replaces the skin's n.L, rank-matched so the band
    proportions stay the same and only the pattern of light changes."""
    pts, faces, mat, piece, cav, ref, zone, bias, region, accent, crisp = build_scene(levels, pose_name)
    if yaw_deg:  # turn the figure about the vertical, for checking from the side
        c, s_ = np.cos(np.radians(yaw_deg)), np.sin(np.radians(yaw_deg))
        pts = pts @ np.array([[c, s_, 0], [-s_, c, 0], [0, 0, 1]])
    ss = SUPERSAMPLE
    lo, hi = FRAMES[pose_name]
    toward, up = camera()
    # height_px is always the standing figure's height, so poses share a scale.
    scale = height_px / (FRAMES["standing"][1] - FRAMES["standing"][0])
    height_px = int(round((hi - lo) * scale))
    width_px = width_px or int(round(height_px * 0.86))
    margin = max(2, round(height_px * 0.02))
    sx = (pts[:, 0] * scale + width_px / 2) * ss
    sy = ((hi - pts @ up) * scale + margin) * ss
    depth = pts @ toward + bias
    H, W = (height_px + 2 * margin) * ss, width_px * ss
    tri, dbuf, bary = rasterize(np.stack([sx, sy], 1), depth, faces, W, H)
    covered = tri >= 0
    normals = smooth_normals(pts, faces, zone != ZONE_KIT)
    if crisp.any():
        sharp = smooth_normals(pts, faces, zone != ZONE_KIT, CRISP_SMOOTH_PASSES)
        normals = normals + crisp[:, None] * (sharp - normals)
        normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-12)
    ft = faces[np.maximum(tri, 0)]
    n = (bary[..., :, None] * normals[ft]).sum(-2)
    n /= np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-9)
    n = np.where((n @ toward)[..., None] < 0, -n, n)
    lam = n @ LIGHT - CAVITY_GAIN * (bary * cav[ft]).sum(-1)
    corner = np.take_along_axis(ft, bary.argmax(-1)[..., None], -1)[..., 0]
    names = mat[corner]
    zones = zone[corner]
    painted = covered & (zones != ZONE_KIT)
    external = np.zeros_like(covered)
    if skin_light is not None:
        lum, alpha = skin_light[..., 0], skin_light[..., 1]
        external = painted & (alpha > 0.5) & (zones != ZONE_HEAD)  # the face keeps its own light
        own = np.sort(lam[external])
        rank = np.argsort(np.argsort(lum[external], kind="stable"), kind="stable")
        direct = lam[external]
        lam[external] = own[rank]
        if crisp.any():
            # On grown heads the direct light on the sharp normals draws each
            # head more clearly than the soft render; blend toward it there.
            c = HEAD_DIRECT * (bary * crisp[ft]).sum(-1)[external]
            lam[external] += c * (direct - lam[external])
    if crisp.any():
        # Local contrast where heads have grown: each head is lit as a form of
        # its own, as a pixel artist shades it, not only as part of the limb.
        cs = np.where(painted, (bary * crisp[ft]).sum(-1), 0.0)
        skin = painted & (zones != ZONE_HEAD)
        lam = np.where(skin, lam + UNSHARP * cs * (lam - masked_blur(lam, skin, UNSHARP_SIGMA * SUPERSAMPLE)), lam)
        # The approved art lights a carved body in its lighter tones, keeping
        # the darkest for the deepest creases: where heads have grown, the
        # skin's light is re-ranked onto those band shares (pattern unchanged).
        v = lam[skin]
        q = (np.argsort(np.argsort(v, kind="stable"), kind="stable") + 0.5) / max(len(v), 1)
        target = np.interp(q, TONE_SHARES, TONE_LAM)
        lam[skin] = v + cs[skin] * (target - v)
    r = (bary[painted][:, :, None] * ref[ft[painted]]).sum(1)
    sub = paint_face(r, zones[painted], face_landmarks(mb.load()))
    names[painted] = paint_anatomy(r, zones[painted], sub, mb.skill_weights(levels))
    lam = np.where(names == MAT_ID["skin_line"], lam - LINE_DARKEN, lam)
    weights = mb.skill_weights(levels)
    lam[painted] += abs_relief(r, zones[painted], weights["chest"])
    drawn = ~external[painted] | SKIN_LIGHT_RELIEF
    extra = relief(mb.load(), r, region[corner][painted], weights)
    # A warm rim light from behind on the viewer's left: each muscle's left
    # edge catches it, so masses separate from what lies behind them.
    facing = np.clip(n @ toward, 0.0, 1.0)
    extra += RIM * ((1.0 - facing) ** 3 * np.clip(n @ RIM_DIR, 0.0, 1.0))[painted]
    lam[painted] += np.where(drawn, extra, 0.0)
    lam[painted] += (bary * accent[ft]).sum(-1)[painted]
    labels = np.zeros((H, W), dtype=np.int64)
    for name, (bands, thresholds) in MATERIALS.items():
        m = covered & (names == MAT_ID[name])
        band = (
            np.searchsorted(np.asarray(thresholds), lam[m])
            if thresholds
            else np.zeros(m.sum(), dtype=int)
        )
        labels[m] = [LABEL[(name, int(b))] for b in band]
    h, w = H // ss, W // ss
    blocks = labels.reshape(h, ss, w, ss).transpose(0, 2, 1, 3).reshape(h, w, ss * ss)
    cov = (blocks > 0).sum(-1)
    counts = np.zeros((h, w, max(COLOURS) + 1), dtype=np.int64)
    for k in range(ss * ss):
        np.add.at(
            counts, (np.arange(h)[:, None], np.arange(w)[None, :], blocks[..., k]), 1
        )
    counts[..., 0] = 0
    boosted = counts.copy()
    boosted[..., FEATURE_LABELS] *= 3
    native = np.where(cov * 2 >= ss * ss, boosted.argmax(-1), 0)
    dsub = (
        np.where(covered, dbuf, -np.inf)
        .reshape(h, ss, w, ss)
        .transpose(0, 2, 1, 3)
        .reshape(h, w, -1)
    )
    psub = (
        np.where(covered, piece[ft[..., 0]], -1)
        .reshape(h, ss, w, ss)
        .transpose(0, 2, 1, 3)
        .reshape(h, w, -1)
    )
    rsub = (
        np.where(covered, region[corner], -1)
        .reshape(h, ss, w, ss)
        .transpose(0, 2, 1, 3)
        .reshape(h, w, -1)
    )
    csub = (
        np.where(covered, (bary * crisp[ft]).sum(-1), 0.0)
        .reshape(h, ss, w, ss)
        .transpose(0, 2, 1, 3)
        .reshape(h, w, -1)
    )
    nearest = dsub.argmax(-1)
    dnative = np.take_along_axis(dsub, nearest[..., None], -1)[..., 0]
    pnative = np.take_along_axis(psub, nearest[..., None], -1)[..., 0]
    rnative = np.take_along_axis(rsub, nearest[..., None], -1)[..., 0]
    return (
        native,
        np.where(native > 0, dnative, np.nan),
        np.where(native > 0, pnative, -1),
        np.where(native > 0, rnative, -1),
        csub.mean(-1),
    )


# Grooves between grown muscles: drawn where two display regions meet, once
# either side has reached this stage weight (a second band darker from GROOVE_DEEP).
GROOVE_FROM = 0.40
# Region meetings that are not grooves: the torso's front/back split, and the
# straight cuts across the leg at the knee and the top of the thigh.
NO_GROOVE = [
    min(mb.SKILLS.index(a), mb.SKILLS.index(b)) * 100 + max(mb.SKILLS.index(a), mb.SKILLS.index(b))
    for a, b in (("chest", "back"), ("quads", "calves"), ("hamstrings", "calves"), ("quads", "glutes"), ("hamstrings", "glutes"))
]
GROOVE_DEEP = 9.0  # (off: one band reads cleaner)


def outline(labels, depth, piece, region=None, region_w=None, contour_m=0.045, crisp=None):
    out = labels.copy()
    if region is not None:
        h, w = labels.shape
        rpad = np.pad(region, 1, constant_values=-1)
        groove = np.zeros(labels.shape)
        for dy, dx in ((1, 0), (0, 1)):
            nr = rpad[1 + dy : h + 1 + dy, 1 + dx : w + 1 + dx]
            meet = (region >= 0) & (nr >= 0) & (nr != region)
            meet &= (region != mb.STATIC) & (nr != mb.STATIC)
            # Chest and back meet at the torso's front/back split, not at a groove.
            pair = np.minimum(region, nr) * 100 + np.maximum(region, nr)
            meet &= ~np.isin(pair, NO_GROOVE)
            strength = np.maximum(region_w[np.maximum(region, 0)], region_w[np.maximum(nr, 0)])
            groove = np.maximum(groove, np.where(meet, strength, 0.0))
        if crisp is not None:
            # Grown heads carry their own creases in geometry; the straight
            # region-boundary grooves hand over to them.
            groove = groove * (crisp < 0.5)
        g = (groove >= GROOVE_FROM) & LABEL_SKIN[labels]
        out[g] = LABEL_DARKER[labels[g]]
        g2 = (groove >= GROOVE_DEEP) & LABEL_SKIN[labels]
        out[g2] = LABEL_DARKER[out[g2]]
        labels = out.copy()
    filled = labels > 0
    h, w = labels.shape
    pad = np.pad(filled, 1)
    inner = pad[:-2, 1:-1] & pad[2:, 1:-1] & pad[1:-1, :-2] & pad[1:-1, 2:]
    ring = ~filled & (pad[:-2, 1:-1] | pad[2:, 1:-1] | pad[1:-1, :-2] | pad[1:-1, 2:])
    rim = filled & ~inner
    out[rim] = LABEL_DARKER[labels[rim]]
    out[ring] = INK
    dpad = np.pad(np.nan_to_num(depth, nan=-np.inf), 1, constant_values=-np.inf)
    ppad = np.pad(piece, 1, constant_values=-1)
    line = np.zeros_like(filled)
    for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
        nd = dpad[1 + dy : h + 1 + dy, 1 + dx : w + 1 + dx]
        npiece = ppad[1 + dy : h + 1 + dy, 1 + dx : w + 1 + dx]
        nearer_limb = nd > depth + contour_m
        nearer_piece = (npiece >= 0) & (npiece != piece) & (nd > depth)
        line |= filled & (nearer_limb | nearer_piece)
    if crisp is not None:
        # Over grown heads a form turning behind its neighbour is drawn one
        # band darker, as the approved art draws it, not as an ink line.
        soft = line & (crisp >= 0.5) & LABEL_SKIN[labels]
        out[line & ~soft] = LABEL_DARKEST[labels[line & ~soft]]
        out[soft] = LABEL_DARKER[labels[soft]]
        return out
    out[line] = LABEL_DARKEST[labels[line]]
    return out


def to_rgba(labels):
    rgba = np.zeros(labels.shape + (4,), dtype=np.uint8)
    for k, c in COLOURS.items():
        if k == 0:
            continue
        m = labels == k
        rgba[m, :3] = c
        rgba[m, 3] = 255
    return rgba


def render(
    levels: dict,
    height_px: int,
    width_px: int | None = None,
    pose_name: str = "standing",
    yaw_deg: float = 0.0,
    skin_light=None,
) -> np.ndarray:
    labels, depth, piece, region, crisp = render_labels(levels, height_px, width_px, pose_name, yaw_deg, skin_light)
    return to_rgba(outline(labels, depth, piece, region, mb.region_weights(levels), crisp=crisp))


def main(argv=None):
    from PIL import Image

    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument(
        "--levels",
        default="{}",
        help='JSON skill levels, e.g. {"biceps": 99}; missing skills are level 1',
    )
    p.add_argument("--height", type=int, default=150)
    p.add_argument("--pose", default="standing", choices=sorted(FRAMES))
    p.add_argument("--out", type=Path, required=True)
    a = p.parse_args(argv)
    rgba = render(json.loads(a.levels), a.height, pose_name=a.pose)
    a.out.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(rgba, "RGBA").save(a.out, optimize=False, compress_level=9)
    print(f"wrote {a.out} {rgba.shape[1]}x{rgba.shape[0]}")


if __name__ == "__main__":
    main()
