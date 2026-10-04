# out: design/reviews/2026-10-04-pixel-traveller-proof/comparison.png
"""Render the proof traveller in the pixel style (AD-040).

Orthographic front view with a slight downward tilt, hard light bands, a
dark warm-brown ink outline and interior contour lines, at the figure's
native pixel height, transparent background.

This is a numpy z-buffer, not Blender EEVEE, for the same reasons the
repository's still bake (`ironroad_bake.raster`) is one: byte-identical
output by construction, no GPU, and pixel-exact control of bands and
one-pixel lines at native resolution. Each native pixel is the majority
label of a 4 x 4 supersample, which keeps silhouettes clean without
anti-aliased fringes; the outline is drawn afterwards at native resolution.

    PYTHONPATH=tools/character python3 tools/character/pixel/render_pixel.py \
        --levels '{"biceps": 99}' --height 150 --out SCRATCH/biceps99.png

Writes an RGBA PNG in the renderer's own colours; quantise.py maps it to the
approved ladder's palette and enlarges it.
"""

from __future__ import annotations

import argparse
import json
import sys
from functools import lru_cache
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import build_proof_body as proof  # noqa: E402
from ironroad_character import skinning  # noqa: E402

# Pixel-art convention: the head drawn larger than life so the face reads at
# widget size (the anchor's widget head is ~15 % of height; life is ~12 %).
HEAD_SCALE = 1.2
FIGURE_M = 1.80 + 0.22 * (HEAD_SCALE - 1)
SUPERSAMPLE = 4
# Camera slightly above, as in the approved ladder (plate tops and feet show).
TILT_DEG = 7.0
LIGHT = np.array([-0.50, 0.55, 0.67])  # from the viewer's upper left, in front
LIGHT = LIGHT / np.linalg.norm(LIGHT)

# Label ids. Bands run dark to light within a material.
INK, LINE = 1, 2
MATERIALS = {
    #             band colours, dark -> light            thresholds on n.L (len = bands - 1)
    "skin": (
        [(122, 70, 40), (164, 99, 58), (188, 116, 68), (204, 132, 80)],
        (0.05, 0.35, 0.72),
    ),
    "skin_line": ([(150, 90, 52)], ()),
    # The face keeps to the lit bands: the source's deep eye sockets otherwise
    # read as a skull at widget size, where the anchor shows an open face.
    "face": ([(122, 70, 40), (164, 99, 58), (188, 116, 68), (204, 132, 80)], (-3.0, -2.0, 0.60)),
    "beard": ([(30, 20, 13), (52, 34, 22), (74, 49, 31)], (0.25, 0.65)),
    "eye": ([(22, 15, 10)], ()),
    "brow": ([(80, 48, 28)], ()),
    "lip": ([(150, 84, 54)], ()),
    "cloth": ([(150, 121, 92), (185, 154, 119), (209, 178, 140)], (0.20, 0.60)),
    "cloth_knot": ([(150, 121, 92), (185, 154, 119), (209, 178, 140)], (0.25, 0.65)),
    "grip": ([(70, 36, 14), (120, 66, 32), (165, 100, 55)], (0.25, 0.65)),
    "bar": ([(30, 62, 98), (60, 105, 150), (150, 190, 225)], (0.25, 0.80)),
    "plate": (
        [(26, 24, 23), (52, 49, 46), (88, 85, 81), (150, 147, 142)],
        (0.15, 0.50, 0.85),
    ),
    "loop": ([(90, 48, 20), (150, 88, 44)], (0.45,)),
}
COLOURS = {0: (0, 0, 0), INK: (24, 14, 8), LINE: (112, 64, 36)}
LABEL = {}
_next = 3
for _name, (_bands, _) in MATERIALS.items():
    for _b, _c in enumerate(_bands):
        LABEL[(_name, _b)] = _next
        COLOURS[_next] = _c
        _next += 1
PART_NAMES = {v: k for k, v in proof.PART.items()}
# Objects whose meeting edges get a contour line.
GROUP = {
    "skin": 0,
    "beard": 0,
    "face": 0,
    "skin_line": 0,
    "eye": 0,
    "brow": 0,
    "lip": 0,
    "cloth": 1,
    "cloth_knot": 1,
    "grip": 2,
    "bar": 2,
    "plate": 2,
    "loop": 2,
}
FEATURE_LABELS = [LABEL[(n, b)] for (n, b) in LABEL if n in ("eye", "lip", "grip", "loop", "bar", "skin_line")]
LABEL_GROUP = np.full(max(COLOURS) + 1, -1)
LABEL_DARKER = np.arange(max(COLOURS) + 1)
for (_name, _b), _label in LABEL.items():
    LABEL_GROUP[_label] = GROUP[_name]
    if _b > 0:
        LABEL_DARKER[_label] = LABEL[(_name, _b - 1)]


@lru_cache(maxsize=1)
def body_doc():
    return proof.build()


@lru_cache(maxsize=1)
def body_corrective():
    doc = body_doc()
    return proof.shoulder_corrective(doc.primitives[0], doc.skeleton)


def posed_scene(levels: dict[str, int]):
    """World-space triangles of the posed, morphed figure with per-vertex attributes."""
    doc = body_doc()
    weights = proof.controls(levels)
    skel = doc.skeleton
    world_rot, world_pos = proof.joint_world(skel)
    inv_bind = skinning.inverse_bind(skel)
    pts, faces, part, rest, piece = [], [], [], [], []
    offset = 0
    next_piece = 1
    for prim in doc.primitives:
        morphed = proof.evaluate(prim, weights)
        posed = skinning.linear_blend(
            morphed, prim.joints, prim.weights, world_rot, world_pos, inv_bind
        )
        if prim.name == "body":
            posed = posed + body_corrective()
            posed = enlarge_head(posed, prim.positions, world_pos[skel.names.index("head")])
        elif prim.name.startswith("hand_") or prim.name.startswith("loincloth") or prim.name == "barbell":
            pass
        pts.append(posed)
        faces.append(prim.indices + offset)
        if prim.name == "body":
            part.append(np.full(len(posed), proof.PART["skin"]))
        else:
            part.append(np.asarray(prim.region, dtype=int))
        # Skin is one piece (limb overlaps are found by depth); every kit piece is its own.
        if prim.name == "body" or prim.name.startswith("hand_"):
            piece.append(np.zeros(len(posed), dtype=np.int64))
        else:
            # One piece per kit primitive and part, so the plate stack reads as one
            # object rather than hatching, while the flap still lines over the wrap.
            labels = np.asarray(prim.region, dtype=np.int64)
            piece.append(next_piece + labels)
            next_piece += len(proof.PART)
        rest.append(prim.positions)
        offset += len(posed)
    return (
        np.vstack(pts),
        np.vstack(faces),
        np.concatenate(part),
        np.vstack(rest),
        np.concatenate(piece),
    )


def enlarge_head(posed, rest, pivot):
    """Scale the head about the head joint, feathered across the top of the neck."""
    w = proof.smooth5(1.545, 1.595, rest[:, 1])
    scale = 1.0 + (HEAD_SCALE - 1.0) * w
    return pivot + (posed - pivot) * scale[:, None]


def components(count, faces):
    """Connected-component id per vertex (min-label propagation)."""
    label = np.arange(count)
    edges = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])
    while True:
        low = np.minimum(label[edges[:, 0]], label[edges[:, 1]])
        new = label.copy()
        np.minimum.at(new, edges[:, 0], low)
        np.minimum.at(new, edges[:, 1], low)
        if np.array_equal(new, label):
            break
        label = new
    return np.unique(label, return_inverse=True)[1]


def vertex_normals(points, faces):
    return proof.vertex_normals(points, faces)


def rasterize(xy, depth, faces, width, height):
    """Nearest-surface triangle and barycentrics per pixel centre (x right, y down, larger depth nearer)."""
    tri = xy[faces]
    x0, y0 = tri[:, 0, 0], tri[:, 0, 1]
    x1, y1 = tri[:, 1, 0], tri[:, 1, 1]
    x2, y2 = tri[:, 2, 0], tri[:, 2, 1]
    area = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
    lo_x = np.ceil(tri[:, :, 0].min(1) - 0.5).astype(np.int64)
    hi_x = np.floor(tri[:, :, 0].max(1) - 0.5).astype(np.int64)
    lo_y = np.ceil(tri[:, :, 1].min(1) - 0.5).astype(np.int64)
    hi_y = np.floor(tri[:, :, 1].max(1) - 0.5).astype(np.int64)
    lo_x, lo_y = np.maximum(lo_x, 0), np.maximum(lo_y, 0)
    hi_x, hi_y = np.minimum(hi_x, width - 1), np.minimum(hi_y, height - 1)
    span = np.maximum(hi_x - lo_x, hi_y - lo_y) + 1
    usable = (np.abs(area) > 1e-12) & (hi_x >= lo_x) & (hi_y >= lo_y)
    frags = []
    previous = 0
    size = 1
    while previous < span[usable].max(initial=0):
        sel = np.flatnonzero(usable & (span > previous) & (span <= size))
        if len(sel):
            g = np.arange(size)
            gx = lo_x[sel, None, None] + g[None, None, :]
            gy = lo_y[sel, None, None] + g[None, :, None]
            valid = (gx <= hi_x[sel, None, None]) & (gy <= hi_y[sel, None, None])
            cx, cy = gx + 0.5, gy + 0.5
            a = area[sel, None, None]
            w0 = (
                (x1[sel, None, None] - cx) * (y2[sel, None, None] - cy)
                - (x2[sel, None, None] - cx) * (y1[sel, None, None] - cy)
            ) / a
            w1 = (
                (x2[sel, None, None] - cx) * (y0[sel, None, None] - cy)
                - (x0[sel, None, None] - cx) * (y2[sel, None, None] - cy)
            ) / a
            w2 = 1.0 - w0 - w1
            inside = valid & (w0 >= 0) & (w1 >= 0) & (w2 >= 0)
            t_idx, gy_i, gx_i = np.nonzero(inside)
            tris = sel[t_idx]
            bw = np.stack([w0[inside], w1[inside], w2[inside]], axis=1)
            d = (bw * depth[faces[tris]]).sum(1)
            pix = gy[t_idx, gy_i, 0] * width + gx[t_idx, 0, gx_i]
            frags.append((pix, d, tris, bw))
        previous = size
        size *= 2
    pix = np.concatenate([f[0] for f in frags])
    d = np.concatenate([f[1] for f in frags])
    tris = np.concatenate([f[2] for f in frags])
    bw = np.concatenate([f[3] for f in frags])
    order = np.lexsort((tris, -d, pix))
    pix, d, tris, bw = pix[order], d[order], tris[order], bw[order]
    first = np.ones(len(pix), dtype=bool)
    first[1:] = pix[1:] != pix[:-1]
    tri_buf = -np.ones(width * height, dtype=np.int64)
    depth_buf = np.full(width * height, -np.inf)
    bary = np.zeros((width * height, 3))
    tri_buf[pix[first]] = tris[first]
    depth_buf[pix[first]] = d[first]
    bary[pix[first]] = bw[first]
    return (
        tri_buf.reshape(height, width),
        depth_buf.reshape(height, width),
        bary.reshape(height, width, 3),
    )


def face_part(rest, part):
    """Beard, eyes, brows and lips painted on the head from rest-space position (the source face is bare)."""
    x, y, z = rest[:, 0], rest[:, 1], rest[:, 2]
    ax = np.abs(x)
    out = np.array([PART_NAMES[p] for p in part], dtype=object)
    # Rest-space landmarks of the source head: chin 1.59 m, mouth 1.62,
    # nose tip 1.66 (z 0.123), eye sockets 1.685, brow ridge 1.705.
    head = (y > 1.565) & (part == proof.PART["skin"])
    cheek_line = 1.640 + 0.042 * np.clip((ax - 0.028) / 0.045, 0, 1)
    beard = head & (y < cheek_line) & (z > -0.030)
    beard &= ~((ax < 0.016) & (y > 1.632))  # skin under the nose
    mouth = head & (ax < 0.017) & (np.abs(y - 1.621) < 0.0035) & (z > 0.06)
    out[head & (z > 0.02) & (y < 1.74)] = "face"
    out[beard] = "beard"
    out[mouth] = "lip"
    eye = head & (np.abs(ax - 0.034) < 0.010) & (np.abs(y - 1.687) < 0.006) & (z > 0.05)
    brow = head & (np.abs(ax - 0.036) < 0.020) & (np.abs(y - 1.702) < 0.004) & (z > 0.05)
    out[brow] = "brow"
    out[eye] = "eye"
    return out


# Anatomy lines painted in rest space, as a pixel artist draws them: (polyline
# in rest x/y metres, mirrored to both sides, and the control that shows it;
# None means always, because the skills that own it are level 1 throughout
# the proof). Ribs, collarbones and sternum belong to chest, back and core,
# which have no control yet; quad sweeps follow the quads control.
ANATOMY = (
    ([(0.025, 1.478), (0.09, 1.472), (0.15, 1.462)], None),
    ([(0.0, 1.43), (0.0, 1.31)], None),
    ([(0.035, 1.37), (0.09, 1.355), (0.135, 1.33)], None),
    ([(0.035, 1.325), (0.09, 1.305), (0.14, 1.28)], None),
    ([(0.04, 1.28), (0.09, 1.258), (0.135, 1.232)], None),
    ([(0.05, 1.235), (0.095, 1.212), (0.125, 1.19)], None),
    ([(0.0, 1.075), (0.0, 1.068)], None),
    ([(0.075, 0.535), (0.1, 0.52), (0.125, 0.535)], None),
    ([(0.075, 0.47), (0.1, 0.455), (0.125, 0.47)], None),
    ([(0.155, 0.84), (0.16, 0.72), (0.14, 0.60)], "artist_leg_quads"),
    ([(0.06, 0.66), (0.055, 0.60), (0.075, 0.555)], "artist_leg_quads"),
    ([(0.10, 0.80), (0.10, 0.62)], "artist_leg_quads"),
)
ANATOMY_HALF_WIDTH_M = 0.0055


def paint_anatomy(names, rest, facing, covered, weights):
    """Shadow lines on the front of the body where the anatomy above says so."""
    skin = covered & (names == "skin") & (facing > 0.35)
    q = rest[skin][:, :2]
    hit = np.zeros(len(q), dtype=bool)
    for line, control in ANATOMY:
        if control is not None and weights.get(control, 0.0) < 0.35:
            continue
        pts = np.array(line, dtype=float)
        for mirror in (1.0, -1.0):
            seg = pts * [mirror, 1.0]
            for a, b in zip(seg[:-1], seg[1:]):
                ab = b - a
                t = np.clip(((q - a) @ ab) / max(ab @ ab, 1e-12), 0, 1)
                hit |= np.linalg.norm(q - (a + t[:, None] * ab), axis=1) < ANATOMY_HALF_WIDTH_M
    sub = names[skin]
    sub[hit] = "skin_line"
    names[skin] = sub


def render_labels(levels: dict[str, int], height_px: int, width_px: int | None = None):
    """Native-resolution label image and depth (np.nan where empty)."""
    pts, faces, part, rest, piece = posed_scene(levels)
    ss = SUPERSAMPLE
    scale = height_px / FIGURE_M
    width_px = width_px or int(round(height_px * 0.86))
    margin = max(2, round(height_px * 0.02))
    t = np.radians(TILT_DEG)
    up = np.array([0.0, np.cos(t), -np.sin(t)])
    toward = np.array([0.0, np.sin(t), np.cos(t)])
    sx = (pts[:, 0] * scale + width_px / 2) * ss
    sy = ((FIGURE_M - pts @ up) * scale + margin) * ss
    depth = pts @ toward
    H, W = (height_px + 2 * margin) * ss, width_px * ss
    tri, dbuf, bary = rasterize(np.stack([sx, sy], 1), depth, faces, W, H)
    covered = tri >= 0
    normals = vertex_normals(pts, faces)
    ft = faces[np.maximum(tri, 0)]
    n = (bary[..., :, None] * normals[ft]).sum(-2)
    n /= np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-9)
    n = np.where((n @ toward)[..., None] < 0, -n, n)  # the back of an open panel faces us
    lam = n @ LIGHT
    r = (bary[..., :, None] * rest[ft]).sum(-2)
    # A vertex's part is constant over a primitive; take the first corner's, then paint the face.
    names = face_part(r.reshape(-1, 3), part[ft[..., 0]].reshape(-1)).reshape(H, W)
    paint_anatomy(names, r, n @ toward, covered, proof.controls(levels))
    labels = np.zeros((H, W), dtype=np.int64)
    for name, (bands, thresholds) in MATERIALS.items():
        m = covered & (names == name)
        band = (
            np.searchsorted(np.asarray(thresholds), lam[m])
            if thresholds
            else np.zeros(m.sum(), dtype=int)
        )
        labels[m] = [LABEL[(name, int(b))] for b in band]
    # Majority vote per native pixel.
    h, w = H // ss, W // ss
    blocks = labels.reshape(h, ss, w, ss).transpose(0, 2, 1, 3).reshape(h, w, ss * ss)
    cov = (blocks > 0).sum(-1)
    counts = np.zeros((h, w, max(COLOURS) + 1), dtype=np.int64)
    for k in range(ss * ss):
        np.add.at(
            counts, (np.arange(h)[:, None], np.arange(w)[None, :], blocks[..., k]), 1
        )
    counts[..., 0] = 0
    # Pixel artists exaggerate small features; let them win a pixel at a quarter coverage.
    boosted = counts.copy()
    boosted[..., FEATURE_LABELS] *= 3
    native = np.where(cov * 2 >= ss * ss, boosted.argmax(-1), 0)
    dsub = np.where(covered, dbuf, -np.inf).reshape(h, ss, w, ss).transpose(0, 2, 1, 3).reshape(h, w, -1)
    psub = np.where(covered, piece[ft[..., 0]], -1).reshape(h, ss, w, ss).transpose(0, 2, 1, 3).reshape(h, w, -1)
    nearest = dsub.argmax(-1)
    dnative = np.take_along_axis(dsub, nearest[..., None], -1)[..., 0]
    pnative = np.take_along_axis(psub, nearest[..., None], -1)[..., 0]
    return native, np.where(native > 0, dnative, np.nan), np.where(native > 0, pnative, -1)


def outline(labels, depth, piece, contour_m=0.045):
    """Ink one pixel outside the silhouette and shade its inside edge a band darker;
    contour lines where a nearer piece, or a nearer limb of the body, overlaps a farther one."""
    out = labels.copy()
    filled = labels > 0
    h, w = labels.shape
    pad = np.pad(filled, 1)
    near_empty = pad[:-2, 1:-1] & pad[2:, 1:-1] & pad[1:-1, :-2] & pad[1:-1, 2:]
    ring = ~filled & (pad[:-2, 1:-1] | pad[2:, 1:-1] | pad[1:-1, :-2] | pad[1:-1, 2:])
    rim = filled & ~near_empty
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
    out[line] = np.where(LABEL_GROUP[labels[line]] == 0, LINE, INK)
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
    levels: dict[str, int], height_px: int, width_px: int | None = None
) -> np.ndarray:
    labels, depth, piece = render_labels(levels, height_px, width_px)
    return to_rgba(outline(labels, depth, piece))


def main(argv=None):
    from PIL import Image

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--levels",
        default="{}",
        help='JSON skill levels, e.g. {"biceps": 99}; missing skills are level 1',
    )
    parser.add_argument(
        "--height", type=int, default=150, help="figure height in native pixels"
    )
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args(argv)
    rgba = render(json.loads(args.levels), args.height)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(rgba, "RGBA").save(args.out, optimize=False, compress_level=9)
    print(f"wrote {args.out} {rgba.shape[1]}x{rgba.shape[0]}")


if __name__ == "__main__":
    main()
