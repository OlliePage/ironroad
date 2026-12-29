"""The demonstration sources (Task 9): three garments (`tunic_linen`,
`cuirass_iron`, `brigandine_leather`), the `spear_ash` weapon prop and the
four §2.14 camp props, standing in for an artist's Blender export.

Garment pieces are derived directly from the built reference body's own
mesh -- a region's vertices and faces, offset outward along the body's own
vertex normals -- rather than freehand parametric shapes, so their coverage,
clearance and transmission are correct by construction against whatever the
body actually measures, not by hand-tuned guesswork. Props (the spear, the
camp boxes) have no body to derive from and are simple parametric solids in
their socket's local frame (§4.8).

Every source built here is already static (no skin, no morph targets, no
animation) and canonical-space at channel zero, satisfying §4.2/T-GAR-01 by
construction.

Every piece primitive also carries a deterministic planar `TEXCOORD_0`
(`_planar_uv`), and the linen tunic's material carries a 64x64 procedural
weave PNG (`_weave_png`) as its `baseColorTexture`. This is not art -- the
proof renderer (`render.py`) does not sample textures yet, so nothing looks
different -- it exists so the committed assets, their manifests and the
conformance suite exercise the whole TEXCOORD_0/texture path (T-GAR-14),
not just carry it in the abstract.
"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np

from . import contract, geometry, gltf, render

__all__ = [
    "tunic_linen_source",
    "cuirass_iron_source",
    "brigandine_leather_source",
    "spear_ash_source",
    "camp_prop_source",
    "write_all",
]


def _material(color: tuple[float, float, float], metallic: float, roughness: float) -> dict:
    return {
        "baseColorFactor": (color[0], color[1], color[2], 1.0),
        "metallicFactor": metallic,
        "roughnessFactor": roughness,
        "baseColorTexture": None,
        "metallicRoughnessTexture": None,
        "normalTexture": None,
    }


def _planar_uv(V: np.ndarray) -> np.ndarray:
    """A deterministic `(N, 2)` float64 planar UV projection of `V` over its
    own bounds: `u = (x - x_min) / (x_max - x_min)`, `v = 1 - (y - y_min) /
    (y_max - y_min)`. An axis whose extent is below 1e-9 maps every vertex to
    0.5 on that axis (nothing to project along). All values land in [0, 1]
    by construction."""
    V = np.asarray(V, dtype=np.float64)
    x, y = V[:, 0], V[:, 1]
    x_min, x_max = float(x.min()), float(x.max())
    y_min, y_max = float(y.min()), float(y.max())
    x_extent = x_max - x_min
    y_extent = y_max - y_min
    u = np.full(V.shape[0], 0.5) if x_extent < 1e-9 else (x - x_min) / x_extent
    v = np.full(V.shape[0], 0.5) if y_extent < 1e-9 else 1.0 - (y - y_min) / y_extent
    return np.stack([u, v], axis=1)


def _uv_or_none(V: np.ndarray) -> np.ndarray | None:
    """`_planar_uv(V)`, or `None` for a piece with zero vertices (`_planar_uv`
    can't take a min/max of nothing, and an empty piece has nothing to
    project)."""
    return None if V.shape[0] == 0 else _planar_uv(V)


def _weave_png() -> bytes:
    """A 64x64 RGBA procedural weave PNG: pixel (r, c) is white when
    `(r // 4 + c // 4) % 2 == 0`, else an off-white D4-linen tint -- near
    white so `baseColorFactor` (the linen colour) still sets the tone once a
    renderer multiplies them. Not art: see the module docstring."""
    size = 64
    rows = np.arange(size)[:, None]
    cols = np.arange(size)[None, :]
    light = (rows // 4 + cols // 4) % 2 == 0
    rgba = np.empty((size, size, 4), dtype=np.uint8)
    rgba[..., 0] = np.where(light, 255, 236)
    rgba[..., 1] = np.where(light, 255, 232)
    rgba[..., 2] = np.where(light, 255, 220)
    rgba[..., 3] = 255
    return render.encode_png(rgba)


# --------------------------------------------------------------------------
# Garment pieces derived from the built body's own mesh.
# --------------------------------------------------------------------------


def _region_submesh(
    V: np.ndarray,
    F: np.ndarray,
    N: np.ndarray,
    region: np.ndarray,
    region_ids: tuple[str, ...],
    offset_m: float,
    *,
    z_min: float | None = None,
    z_max: float | None = None,
    x_min: float | None = None,
    x_max: float | None = None,
    y_min: float | None = None,
    y_max: float | None = None,
) -> tuple[np.ndarray, np.ndarray]:
    """A piece's `(positions, indices)`: the sub-mesh of `(V, F)` whose
    vertices lie in `region_ids` (and, optionally, within an axis-aligned
    box further restricting it), each vertex pushed outward along its body
    normal `N` by `offset_m` metres. A triangle survives only if all three
    of its vertices survive the mask, so the piece shares the body's own
    triangulation exactly (no re-triangulation, no seams introduced)."""
    ridx = {contract.region_index(r) for r in region_ids}
    mask = np.isin(region, list(ridx))
    if z_min is not None:
        mask &= V[:, 2] >= z_min
    if z_max is not None:
        mask &= V[:, 2] < z_max
    if x_min is not None:
        mask &= V[:, 0] >= x_min
    if x_max is not None:
        mask &= V[:, 0] < x_max
    if y_min is not None:
        mask &= V[:, 1] >= y_min
    if y_max is not None:
        mask &= V[:, 1] < y_max

    face_mask = mask[F[:, 0]] & mask[F[:, 1]] & mask[F[:, 2]]
    Fsub = F[face_mask]
    used = np.unique(Fsub.reshape(-1)) if Fsub.size else np.zeros(0, dtype=np.int64)
    if used.size == 0:
        return np.zeros((0, 3), dtype=np.float64), np.zeros((0, 3), dtype=np.int64)
    remap = np.full(V.shape[0], -1, dtype=np.int64)
    remap[used] = np.arange(used.shape[0])
    Vsub = V[used] + offset_m * N[used]
    Fsub2 = remap[Fsub]
    return Vsub, Fsub2


def _body_arrays(body_doc: gltf.Document):
    prim = body_doc.primitives[0]
    V = np.asarray(prim.positions, dtype=np.float64)
    F = np.asarray(prim.indices, dtype=np.int64)
    region = np.asarray(prim.region, dtype=np.int64)
    N = geometry.vertex_normals(V, F)
    return V, F, region, N


def tunic_linen_source(body_doc: gltf.Document) -> gltf.Document:
    """A plain linen tunic (`slot: body`): one soft piece over the torso."""
    V, F, region, N = _body_arrays(body_doc)
    Vp, Fp = _region_submesh(V, F, N, region, ("torso_upper", "torso_lower"), 0.006)
    prim = gltf.Primitive(name="soft_tunic", positions=Vp, indices=Fp, normals=None, material="linen", texcoords=_uv_or_none(Vp))
    linen = _material((0.75, 0.72, 0.55), 0.0, 0.9)
    linen["baseColorTexture"] = _weave_png()
    return gltf.Document(
        primitives=[prim], skeleton=None, sockets=[], clips=[],
        extras={"contract": contract.CONTRACT_VERSION, "kind": "garment_source", "id": "tunic_linen"},
        materials={"linen": linen},
    )


def cuirass_iron_source(body_doc: gltf.Document) -> gltf.Document:
    """An iron cuirass (`slot: body`): a soft gambeson over `torso_upper`
    (a cuirass is worn over padding, and the padding is what hides the
    skin), a front and back rigid plate over it -- the breastplate hung from
    `spine_02` and ending below the collarbone (§4.4.3) -- plus a soft strap
    over each shoulder."""
    V, F, region, N = _body_arrays(body_doc)
    Vg, Fg = _region_submesh(V, F, N, region, ("torso_upper",), 0.006)
    Vf, Ff = _region_submesh(V, F, N, region, ("torso_upper",), 0.014, z_min=0.0, y_max=1.40)
    Vb, Fb = _region_submesh(V, F, N, region, ("torso_upper",), 0.014, z_max=0.0)
    Vsl, Fsl = _region_submesh(V, F, N, region, ("torso_upper",), 0.005, y_min=1.42, x_min=0.0, x_max=0.09)
    Vsr, Fsr = _region_submesh(V, F, N, region, ("torso_upper",), 0.005, y_min=1.42, x_min=-0.09, x_max=0.0)
    prims = [
        gltf.Primitive(name="soft_gambeson", positions=Vg, indices=Fg, normals=None, material="gambeson", texcoords=_uv_or_none(Vg)),
        gltf.Primitive(name="rigid_breastplate", positions=Vf, indices=Ff, normals=None, material="iron", texcoords=_uv_or_none(Vf)),
        gltf.Primitive(name="rigid_backplate", positions=Vb, indices=Fb, normals=None, material="iron", texcoords=_uv_or_none(Vb)),
        gltf.Primitive(name="soft_strap_L", positions=Vsl, indices=Fsl, normals=None, material="leather_strap", texcoords=_uv_or_none(Vsl)),
        gltf.Primitive(name="soft_strap_R", positions=Vsr, indices=Fsr, normals=None, material="leather_strap", texcoords=_uv_or_none(Vsr)),
    ]
    return gltf.Document(
        primitives=prims, skeleton=None, sockets=[], clips=[],
        extras={"contract": contract.CONTRACT_VERSION, "kind": "garment_source", "id": "cuirass_iron"},
        materials={
            "gambeson": _material((0.62, 0.58, 0.46), 0.0, 0.95),
            "iron": _material((0.55, 0.56, 0.58), 1.0, 0.35),
            "leather_strap": _material((0.35, 0.22, 0.14), 0.0, 0.8),
        },
    )


def brigandine_leather_source(body_doc: gltf.Document) -> gltf.Document:
    """A leather brigandine (`slot: body`): a soft leather body over the
    torso, riveted with a front and back rigid plate."""
    V, F, region, N = _body_arrays(body_doc)
    Vs, Fs = _region_submesh(V, F, N, region, ("torso_upper", "torso_lower"), 0.006)
    Vf, Ff = _region_submesh(V, F, N, region, ("torso_upper",), 0.012, z_min=0.0, y_max=1.40)
    Vb, Fb = _region_submesh(V, F, N, region, ("torso_upper",), 0.012, z_max=0.0)
    prims = [
        gltf.Primitive(name="soft_body", positions=Vs, indices=Fs, normals=None, material="leather", texcoords=_uv_or_none(Vs)),
        gltf.Primitive(name="rigid_plate_chest", positions=Vf, indices=Ff, normals=None, material="iron", texcoords=_uv_or_none(Vf)),
        gltf.Primitive(name="rigid_plate_back", positions=Vb, indices=Fb, normals=None, material="iron", texcoords=_uv_or_none(Vb)),
    ]
    return gltf.Document(
        primitives=prims, skeleton=None, sockets=[], clips=[],
        extras={"contract": contract.CONTRACT_VERSION, "kind": "garment_source", "id": "brigandine_leather"},
        materials={"leather": _material((0.40, 0.26, 0.16), 0.0, 0.85), "iron": _material((0.50, 0.50, 0.52), 1.0, 0.4)},
    )


# --------------------------------------------------------------------------
# Props: simple parametric solids in socket-local space (§4.8).
# --------------------------------------------------------------------------


def _cylinder(radius: float, y0: float, y1: float, sides: int = 12) -> tuple[np.ndarray, np.ndarray]:
    """A capped cylinder along +Y, in local space, `(V, F)`."""
    angles = np.linspace(0.0, 2.0 * np.pi, sides, endpoint=False)
    ring = np.stack([radius * np.cos(angles), np.zeros(sides), radius * np.sin(angles)], axis=1)
    bottom = ring + np.array([0.0, y0, 0.0])
    top = ring + np.array([0.0, y1, 0.0])
    bottom_c = np.array([[0.0, y0, 0.0]])
    top_c = np.array([[0.0, y1, 0.0]])
    V = np.concatenate([bottom, top, bottom_c, top_c], axis=0)
    bottom_center_i = 2 * sides
    top_center_i = 2 * sides + 1
    faces = []
    for i in range(sides):
        j = (i + 1) % sides
        faces.append([i, top_i(j, sides), top_i(i, sides)])
        faces.append([i, j, top_i(j, sides)])
        faces.append([bottom_center_i, j, i])
        faces.append([top_center_i, top_i(i, sides), top_i(j, sides)])
    F = np.array(faces, dtype=np.int64)
    return V, F


def top_i(i: int, sides: int) -> int:
    return sides + i


def _cone(radius: float, y0: float, y1: float, sides: int = 12) -> tuple[np.ndarray, np.ndarray]:
    angles = np.linspace(0.0, 2.0 * np.pi, sides, endpoint=False)
    ring = np.stack([radius * np.cos(angles), np.full(sides, y0), radius * np.sin(angles)], axis=1)
    apex = np.array([[0.0, y1, 0.0]])
    base_c = np.array([[0.0, y0, 0.0]])
    V = np.concatenate([ring, apex, base_c], axis=0)
    apex_i = sides
    base_c_i = sides + 1
    faces = []
    for i in range(sides):
        j = (i + 1) % sides
        faces.append([i, j, apex_i])
        faces.append([base_c_i, j, i])
    return V, np.array(faces, dtype=np.int64)


def _box(lo: tuple[float, float, float], hi: tuple[float, float, float]) -> tuple[np.ndarray, np.ndarray]:
    x0, y0, z0 = lo
    x1, y1, z1 = hi
    V = np.array(
        [
            [x0, y0, z0], [x1, y0, z0], [x1, y1, z0], [x0, y1, z0],
            [x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1],
        ],
        dtype=np.float64,
    )
    F = np.array(
        [
            [0, 3, 2], [0, 2, 1],  # z0 (outward -z)
            [4, 5, 6], [4, 6, 7],  # z1 (outward +z)
            [0, 1, 5], [0, 5, 4],  # y0 (outward -y)
            [3, 7, 6], [3, 6, 2],  # y1 (outward +y)
            [0, 4, 7], [0, 7, 3],  # x0 (outward -x)
            [1, 2, 6], [1, 6, 5],  # x1 (outward +x)
        ],
        dtype=np.int64,
    )
    return V, F


def spear_ash_source() -> gltf.Document:
    """The spear prop (`slot: weapon`): grip at the socket origin, tip along
    +Y, 0.95 m overall (§13.16)."""
    shaft_v, shaft_f = _cylinder(0.012, 0.0, 0.85, sides=10)
    head_v, head_f = _cone(0.020, 0.85, 0.95, sides=10)
    prims = [
        gltf.Primitive(name="shaft", positions=shaft_v, indices=shaft_f, normals=None, material="ash_wood", texcoords=_uv_or_none(shaft_v)),
        gltf.Primitive(name="head", positions=head_v, indices=head_f, normals=None, material="iron_head", texcoords=_uv_or_none(head_v)),
    ]
    return gltf.Document(
        primitives=prims, skeleton=None, sockets=[], clips=[],
        extras={"contract": contract.CONTRACT_VERSION, "kind": "prop_source", "id": "spear_ash"},
        materials={"ash_wood": _material((0.62, 0.47, 0.30), 0.0, 0.7), "iron_head": _material((0.5, 0.5, 0.52), 1.0, 0.3)},
    )


def _shrink(lo: float, hi: float, factor: float = 0.6) -> tuple[float, float]:
    return lo * factor, hi * factor


def camp_prop_source(prop_id: str) -> gltf.Document:
    """A camp prop (§2.14) as a simple box, sized to sit well inside its own envelope."""
    prop = contract.camp_prop_by_id(prop_id)
    (xlo, xhi), (ylo, yhi), (zlo, zhi) = prop.envelope
    x0, x1 = _shrink(xlo, xhi)
    y0, y1 = _shrink(ylo, yhi, 0.7)
    z0, z1 = _shrink(zlo, zhi)
    v, f = _box((x0, max(y0, 0.0), z0), (x1, y1, z1))
    prim = gltf.Primitive(name="body", positions=v, indices=f, normals=None, material="canvas", texcoords=_uv_or_none(v))
    return gltf.Document(
        primitives=[prim], skeleton=None, sockets=[], clips=[],
        extras={"contract": contract.CONTRACT_VERSION, "kind": "prop_source", "id": prop_id},
        materials={"canvas": _material((0.5, 0.45, 0.35), 0.0, 0.9)},
    )


# --------------------------------------------------------------------------
# Writing sources and specs to the asset tree.
# --------------------------------------------------------------------------

_GARMENT_SPECS = {
    "tunic_linen": {
        "slot": "body",
        "coverage": {"torso_upper": "full", "torso_lower": "full"},
        "hides_body": ["torso_upper", "torso_lower"],
        "occludes": [],
    },
    "cuirass_iron": {
        "slot": "body",
        "pieces": {
            "rigid_breastplate": {"anchor": "spine_02", "fit": "scale_xz"},
            "rigid_backplate": {"anchor": "spine_02", "fit": "scale_xz"},
            "soft_strap_L": {"bind_regions": ["torso_upper"]},
            "soft_strap_R": {"bind_regions": ["torso_upper"]},
        },
        "coverage": {"torso_upper": "full"},
        "hides_body": ["torso_upper"],
        "occludes": [],
    },
    "brigandine_leather": {
        "slot": "body",
        "pieces": {
            "rigid_plate_chest": {"anchor": "spine_02", "fit": "scale_xz"},
            "rigid_plate_back": {"anchor": "spine_02", "fit": "scale_xz"},
        },
        "coverage": {"torso_upper": "full", "torso_lower": "full"},
        "hides_body": ["torso_upper", "torso_lower"],
        "occludes": [],
    },
}

_GARMENT_BUILDERS = {
    "tunic_linen": tunic_linen_source,
    "cuirass_iron": cuirass_iron_source,
    "brigandine_leather": brigandine_leather_source,
}

_CAMP_PROP_IDS = ("pack_worn", "pack_ground", "fire", "bedroll")


def write_all(body_doc: gltf.Document, assets_root) -> dict:
    """Write every demonstration source `.glb` and its spec `.json` under
    `assets_root` (normally `design/assets/character`). Returns a dict of the paths
    written, keyed by asset id."""
    assets_root = Path(assets_root)
    written: dict[str, dict[str, str]] = {}

    for gid, builder in _GARMENT_BUILDERS.items():
        doc = builder(body_doc)
        gdir = assets_root / "garments" / gid
        gdir.mkdir(parents=True, exist_ok=True)
        source_path = gdir / f"{gid}.source.glb"
        gltf.write_glb(doc, source_path)

        spec = {
            "contract": contract.CONTRACT_VERSION,
            "kind": "garment",
            "id": gid,
            "source": f"design/assets/character/garments/{gid}/{gid}.source.glb",
            "body": "design/assets/character/body/base_body.glb",
            "clips": "design/assets/character/body/clips.glb",
            "outputs": {
                "glb": f"design/assets/character/garments/{gid}/{gid}.glb",
                "manifest": f"design/assets/character/garments/{gid}/{gid}.manifest.json",
                "previews": f"design/assets/character/previews/{gid}",
            },
        }
        spec.update(_GARMENT_SPECS[gid])
        spec_path = assets_root / "specs" / "garments" / f"{gid}.spec.json"
        spec_path.parent.mkdir(parents=True, exist_ok=True)
        spec_path.write_text(json.dumps(spec, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        written[gid] = {"source": str(source_path), "spec": str(spec_path)}

    weapon_doc = spear_ash_source()
    pdir = assets_root / "props" / "spear_ash"
    pdir.mkdir(parents=True, exist_ok=True)
    weapon_source = pdir / "spear_ash.source.glb"
    gltf.write_glb(weapon_doc, weapon_source)
    weapon_spec = {
        "contract": contract.CONTRACT_VERSION,
        "kind": "prop",
        "id": "spear_ash",
        "slot": "weapon",
        "source": "design/assets/character/props/spear_ash/spear_ash.source.glb",
        "occludes": [],
        "outputs": {
            "glb": "design/assets/character/props/spear_ash/spear_ash.glb",
            "manifest": "design/assets/character/props/spear_ash/spear_ash.manifest.json",
            "previews": "design/assets/character/previews/spear_ash",
        },
    }
    weapon_spec_path = assets_root / "specs" / "props" / "spear_ash.spec.json"
    weapon_spec_path.parent.mkdir(parents=True, exist_ok=True)
    weapon_spec_path.write_text(json.dumps(weapon_spec, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    written["spear_ash"] = {"source": str(weapon_source), "spec": str(weapon_spec_path)}

    for cid in _CAMP_PROP_IDS:
        doc = camp_prop_source(cid)
        cdir = assets_root / "props" / cid
        cdir.mkdir(parents=True, exist_ok=True)
        source_path = cdir / f"{cid}.source.glb"
        gltf.write_glb(doc, source_path)
        spec = {
            "contract": contract.CONTRACT_VERSION,
            "kind": "prop",
            "id": cid,
            "camp_prop": cid,
            "source": f"design/assets/character/props/{cid}/{cid}.source.glb",
            "occludes": [],
            "outputs": {
                "glb": f"design/assets/character/props/{cid}/{cid}.glb",
                "manifest": f"design/assets/character/props/{cid}/{cid}.manifest.json",
                "previews": f"design/assets/character/previews/{cid}",
            },
        }
        spec_path = assets_root / "specs" / "props" / f"{cid}.spec.json"
        spec_path.parent.mkdir(parents=True, exist_ok=True)
        spec_path.write_text(json.dumps(spec, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        written[cid] = {"source": str(source_path), "spec": str(spec_path)}

    return written
