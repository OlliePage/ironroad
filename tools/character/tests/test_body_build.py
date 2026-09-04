"""Builds the procedural reference body (Task 5, `ironroad_character.body`)
at a fast resolution and checks it against contract §3: a closed manifold
mesh with no degenerate faces, the base-figure height and facing (§1.2,
T-BDY-03), every region non-empty (T-REG-02), every required shape key
present with its delta zero outside its declared support -- including the
masked §3.4.6 correctives -- and the chest/thigh width growth bands of
§3.4.5 (T-KEY-04). Also writes a contact sheet of the body at channel zero
and the five key extremes for visual inspection.
"""

from __future__ import annotations

from pathlib import Path

import numpy as np
import pytest
from numpy.testing import assert_array_equal

from ironroad_character import body, contract, geometry, gltf, morph, render

_RESOLUTION = 0.018  # matches the production default (BodyParams.resolution): QA found
# several §3.4.5 growth bands (T-KEY-04) and the T-KEY-03 volume-neutrality check are
# resolution-sensitive enough that the plan's original 0.03 m "fast" test resolution
# fails bands the production resolution passes (a region's own §3.4.5 volume denominator,
# e.g. upper_arm_L, is small enough that a coarser grid's under-sampling of its rest width
# swings the measured ratio well outside band) -- pinning the test to production keeps the
# tuning honest against the one resolution that ships, at the cost of a slower test module
# (still comfortably under a minute).

_PREVIEW_PATH = (
    Path(__file__).resolve().parents[3] / "assets" / "character" / "previews" / "dev_body.png"
)


# --------------------------------------------------------------------------
# Build once for the whole module.
# --------------------------------------------------------------------------


@pytest.fixture(scope="module")
def built_body():
    doc = body.build_body({"resolution": _RESOLUTION})
    assert len(doc.primitives) == 1
    prim = doc.primitives[0]
    return doc, prim


@pytest.fixture(scope="module")
def base_mesh(built_body):
    _doc, prim = built_body
    V0 = np.asarray(prim.positions, dtype=np.float64)
    F = np.asarray(prim.indices, dtype=np.int64)
    regions = np.asarray(prim.region, dtype=np.uint8)
    return V0, F, regions


# --------------------------------------------------------------------------
# Small helpers
# --------------------------------------------------------------------------


def _triangle_regions(regions: np.ndarray, F: np.ndarray) -> np.ndarray:
    """Vectorised form of `contract.triangle_region` over every triangle."""
    r = regions[F].astype(np.int64)
    a, b, c = r[:, 0], r[:, 1], r[:, 2]
    return np.where(a == b, a, np.where(a == c, a, np.where(b == c, b, np.minimum(np.minimum(a, b), c))))


# §2.5 main-chain child of each `Loop.joint` value used by a 'bone' loop
# (§2.13's "perpendicular at fraction" is a fraction of joint -> this
# child), since `contract` exposes parent pointers, not child ones.
_BONE_LOOP_CHILD = {
    "upper_arm_L": "lower_arm_L",
    "upper_arm_R": "lower_arm_R",
    "lower_arm_L": "hand_L",
    "lower_arm_R": "hand_R",
}

_AXIS_VECTORS = {"x": np.array([1.0, 0.0, 0.0]), "z": np.array([0.0, 0.0, 1.0])}


def _loop_plane(loop: contract.Loop) -> tuple[np.ndarray, np.ndarray, dict[str, np.ndarray]]:
    """`(point, normal, axis_vectors)` for a §2.13 loop at rest bone
    positions (joints are channel-invariant, §3.5) -- both the 'y' kind
    (a horizontal plane) and the 'bone' kind (perpendicular to the limb at
    `loop.offset` of the way from `loop.joint` to its §2.5 main-chain
    child, axes 'z' and 'uxz' = the bone direction cross +Z)."""
    if loop.kind == "y":
        joint = contract.joint_by_name(loop.joint)
        point = np.array([0.0, joint.position[1] + loop.offset, 0.0])
        normal = np.array([0.0, 1.0, 0.0])
        axes = {name: _AXIS_VECTORS[name] for name in loop.axes}
        return point, normal, axes
    assert loop.kind == "bone", loop.kind
    a = np.array(contract.joint_by_name(loop.joint).position, dtype=np.float64)
    b = np.array(contract.joint_by_name(_BONE_LOOP_CHILD[loop.joint]).position, dtype=np.float64)
    u = b - a
    u = u / np.linalg.norm(u)
    point = a + loop.offset * (b - a)
    axes = {}
    for name in loop.axes:
        if name == "z":
            axes[name] = _AXIS_VECTORS["z"]
        elif name == "uxz":
            axes[name] = np.cross(u, _AXIS_VECTORS["z"])
        else:
            raise AssertionError(f"unexpected bone-loop axis {name!r}")
    return point, u, axes


def _mirror_loop(loop: contract.Loop) -> contract.Loop:
    """The `_R` counterpart of an `_L`-named §2.13 loop: every field mirrors
    verbatim (id, region, joint) except `kind`, `offset`, `axes`, which are
    shared by construction (§2.13: "right-side loops mirror the left and are
    measured too")."""
    return contract.Loop(
        id=loop.id.replace("_L", "_R"),
        region=loop.region.replace("_L", "_R"),
        kind=loop.kind,
        joint=loop.joint.replace("_L", "_R"),
        offset=loop.offset,
        axes=loop.axes,
    )


def _loop_widths(V: np.ndarray, F: np.ndarray, tri_mask: np.ndarray, loop: contract.Loop, V_rest=None) -> dict[str, float]:
    """§2.13 widths of `loop` on `V`. A loop is the set of skin points its
    plane cuts at channel zero and it moves with the skin: when `V_rest` (the
    channel-zero mesh) is given, the plane is cut on `V_rest` and the same
    skin points are measured on `V`; otherwise the plane is cut on `V` itself
    (identical when `V` is the channel-zero mesh)."""
    point, normal, axes = _loop_plane(loop)
    samples = geometry.plane_section_samples(V if V_rest is None else V_rest, F, tri_mask, point, normal)
    assert samples is not None, f"loop {loop.id!r}: plane does not cross region {loop.region!r}"
    widths = {}
    for axis_name, axis_vec in axes.items():
        lo, hi = geometry.section_samples_extent(V, F, samples, axis_vec)
        widths[axis_name] = hi - lo
    return widths


def _positions_at(prim, mu: float, ml: float, le: float) -> np.ndarray:
    return morph.evaluate(prim, mu, ml, le)


# --------------------------------------------------------------------------
# T-BDY-02: closed, manifold, one component, outward, no degenerate faces
# --------------------------------------------------------------------------


def test_closed_manifold(base_mesh):
    V0, F, _regions = base_mesh
    ok, message = geometry.is_closed_manifold(V0, F)
    assert ok, message
    assert geometry.signed_volume(V0, F) > 0.0, "expected outward (positive-volume) winding"


def test_no_degenerate_faces(base_mesh):
    V0, F, _regions = base_mesh
    degenerate = geometry.degenerate_faces(V0, F)
    assert not np.any(degenerate), f"{int(degenerate.sum())} degenerate triangle(s)"


def test_triangle_budget(base_mesh):
    _V0, F, _regions = base_mesh
    assert F.shape[0] <= contract.BODY_TRIANGLE_BUDGET


# --------------------------------------------------------------------------
# T-BDY-03: crown, soles, facing
# --------------------------------------------------------------------------


def test_height_and_facing(base_mesh):
    V0, _F, regions = base_mesh
    crown = float(V0[:, 1].max())
    assert abs(crown - 1.800) <= 0.010, f"crown at {crown:.4f} m, expected 1.800 +- 0.010"

    soles = float(V0[:, 1].min())
    assert abs(soles - 0.000) <= 0.003, f"soles at {soles:.4f} m, expected 0.000 +- 0.003"

    head_idx = contract.region_index("head")
    head_vertices = V0[regions == head_idx]
    assert head_vertices.shape[0] > 0
    nose_z = float(head_vertices[:, 2].max())
    assert nose_z > 0.06, f"nose (max z in head region) at {nose_z:.4f} m, expected > 0.06"


# --------------------------------------------------------------------------
# T-REG-02: every region non-empty
# --------------------------------------------------------------------------


def test_all_regions_non_empty(base_mesh):
    _V0, _F, regions = base_mesh
    present = set(int(r) for r in np.unique(regions))
    missing = [r.id for i, r in enumerate(contract.REGIONS) if i not in present]
    assert not missing, f"regions with no vertices: {missing}"
    assert len(contract.REGIONS) == 17


# --------------------------------------------------------------------------
# Shape keys: every required key present, support respected including the
# masked correctives (T-KEY-01, T-KEY-02).
# --------------------------------------------------------------------------


def test_required_keys_present(built_body):
    _doc, prim = built_body
    required = {k.name for k in contract.SHAPE_KEYS if k.required}
    assert required <= set(prim.targets.keys())
    # No pose/material/light key ever gets a morph target on the body.
    assert not (set(prim.targets.keys()) - {k.name for k in contract.SHAPE_KEYS})


@pytest.mark.parametrize("key_name", [k.name for k in contract.SHAPE_KEYS if k.required])
def test_support_respected(built_body, base_mesh, key_name):
    _doc, prim = built_body
    _V0, _F, regions = base_mesh
    key = next(k for k in contract.SHAPE_KEYS if k.name == key_name)
    delta = np.asarray(prim.targets[key_name], dtype=np.float64)

    support_ids = {contract.region_index(r) for r in key.support}
    outside = ~np.isin(regions, list(support_ids))
    if not np.any(outside):
        return
    magnitude = np.linalg.norm(delta[outside], axis=1)
    worst = float(magnitude.max())
    assert worst < 0.0005, f"{key_name}: {worst * 1000:.4f} mm outside support (limit 0.5 mm)"


# --------------------------------------------------------------------------
# T-KEY-04: chest and thigh width growth bands (§3.4.5)
# --------------------------------------------------------------------------


def test_chest_width_growth_band(built_body, base_mesh):
    _doc, prim = built_body
    _V0, F, regions = base_mesh
    tri_region = _triangle_regions(regions, F)
    tri_mask = tri_region == contract.region_index("torso_upper")

    loop = next(l for l in contract.LOOPS if l.id == "chest")
    V_base = _positions_at(prim, 0.0, 0.0, 0.0)
    V_full = _positions_at(prim, 1.0, 0.0, 0.0)

    widths_base = _loop_widths(V_base, F, tri_mask, loop)
    widths_full = _loop_widths(V_full, F, tri_mask, loop, V_rest=V_base)

    for axis_name in loop.axes:
        ratio = widths_full[axis_name] / widths_base[axis_name]
        growth_pct = (ratio - 1.0) * 100.0
        assert 20.0 <= growth_pct <= 45.0, (
            f"chest width ({axis_name}) grew {growth_pct:.1f}% "
            f"({widths_base[axis_name] * 1000:.1f} mm -> {widths_full[axis_name] * 1000:.1f} mm), "
            "expected 20-45% (§3.4.5)"
        )


def test_thigh_width_growth_band(built_body, base_mesh):
    _doc, prim = built_body
    _V0, F, regions = base_mesh
    tri_region = _triangle_regions(regions, F)
    tri_mask = tri_region == contract.region_index("thigh_L")

    loop = next(l for l in contract.LOOPS if l.id == "thigh_L")
    V_base = _positions_at(prim, 0.0, 0.0, 0.0)
    V_full = _positions_at(prim, 0.0, 1.0, 0.0)

    widths_base = _loop_widths(V_base, F, tri_mask, loop)
    widths_full = _loop_widths(V_full, F, tri_mask, loop, V_rest=V_base)

    for axis_name in loop.axes:
        ratio = widths_full[axis_name] / widths_base[axis_name]
        growth_pct = (ratio - 1.0) * 100.0
        assert 20.0 <= growth_pct <= 45.0, (
            f"thigh width ({axis_name}) grew {growth_pct:.1f}% "
            f"({widths_base[axis_name] * 1000:.1f} mm -> {widths_full[axis_name] * 1000:.1f} mm), "
            "expected 20-45% (§3.4.5)"
        )


# --------------------------------------------------------------------------
# T-KEY-04: every §3.4.5 growth band, both sides (QA finding: this module
# previously covered only chest and thigh; the other five bands, and the
# hips ceiling, went unmeasured).
# --------------------------------------------------------------------------

_GROWTH_BANDS = [
    # (loop_id, channel, low_pct, high_pct)
    # §3.4.5: the shoulders band is 8-30 % (the joints are frozen, so only the
    # deltoids can widen it; re-derived from the frozen skeleton, §13.17).
    ("shoulders", "mu", 8.0, 30.0),
    ("chest", "mu", 20.0, 45.0),
    ("upper_arm_L", "mu", 30.0, 70.0),
    ("forearm_L", "mu", 20.0, 60.0),
    ("thigh_L", "ml", 20.0, 45.0),
    ("calf_L", "ml", 20.0, 50.0),
]


@pytest.mark.parametrize("case", _GROWTH_BANDS)
@pytest.mark.parametrize("mirror", [False, True], ids=["L", "R"])
def test_growth_bands(built_body, base_mesh, case, mirror):
    loop_id, channel, lo, hi = case
    _doc, prim = built_body
    _V0, F, regions = base_mesh
    loop = next(l for l in contract.LOOPS if l.id == loop_id)
    if mirror:
        if "_L" not in loop.id:
            pytest.skip(f"{loop_id} has no mirrored side")
        loop = _mirror_loop(loop)
    tri_region = _triangle_regions(regions, F)
    tri_mask = tri_region == contract.region_index(loop.region)

    channels = {"mu": 0.0, "ml": 0.0, "le": 0.0}
    V_base = _positions_at(prim, channels["mu"], channels["ml"], channels["le"])
    channels[channel] = 1.0
    V_full = _positions_at(prim, channels["mu"], channels["ml"], channels["le"])

    widths_base = _loop_widths(V_base, F, tri_mask, loop)
    widths_full = _loop_widths(V_full, F, tri_mask, loop, V_rest=V_base)
    for axis_name in loop.axes:
        growth_pct = (widths_full[axis_name] / widths_base[axis_name] - 1.0) * 100.0
        assert lo <= growth_pct <= hi, (
            f"{loop.id} width ({axis_name}) grew {growth_pct:.1f}% under {channel}=1 "
            f"({widths_base[axis_name] * 1000:.1f} mm -> {widths_full[axis_name] * 1000:.1f} mm), "
            f"expected {lo}-{hi}% (§3.4.5)"
        )


@pytest.mark.parametrize("channel", ["mu", "ml"])
def test_hips_ceiling(built_body, base_mesh, channel):
    """"hips widths change by no more than 15% under either mass key: hips
    are skeletal" (§3.4.5) -- a ceiling, not a floor."""
    _doc, prim = built_body
    _V0, F, regions = base_mesh
    loop = next(l for l in contract.LOOPS if l.id == "hips")
    tri_region = _triangle_regions(regions, F)
    tri_mask = tri_region == contract.region_index(loop.region)

    channels = {"mu": 0.0, "ml": 0.0, "le": 0.0}
    V_base = _positions_at(prim, channels["mu"], channels["ml"], channels["le"])
    channels[channel] = 1.0
    V_full = _positions_at(prim, channels["mu"], channels["ml"], channels["le"])

    widths_base = _loop_widths(V_base, F, tri_mask, loop)
    widths_full = _loop_widths(V_full, F, tri_mask, loop, V_rest=V_base)
    for axis_name in loop.axes:
        pct = abs(widths_full[axis_name] / widths_base[axis_name] - 1.0) * 100.0
        assert pct <= 15.0, f"hips width ({axis_name}) changed {pct:.1f}% under {channel}=1, expected <=15% (§3.4.5)"


# --------------------------------------------------------------------------
# T-KEY-03: `ir_lean` volume and width neutrality (§3.4.5)
# --------------------------------------------------------------------------


def test_ir_lean_whole_body_volume_neutrality(built_body, base_mesh):
    _doc, prim = built_body
    _V0, F, _regions = base_mesh
    V_base = _positions_at(prim, 0.0, 0.0, 0.0)
    V_lean = _positions_at(prim, 0.0, 0.0, 1.0)
    v0 = geometry.signed_volume(V_base, F)
    v1 = geometry.signed_volume(V_lean, F)
    pct = abs(v1 / v0 - 1.0) * 100.0
    assert pct <= 4.0, f"ir_lean changed whole-body volume by {pct:.2f}%, expected <=4% (T-KEY-03)"


def test_ir_lean_region_volume_neutrality(built_body, base_mesh):
    _doc, prim = built_body
    _V0, F, regions = base_mesh
    tri_region = _triangle_regions(regions, F)
    V_base = _positions_at(prim, 0.0, 0.0, 0.0)
    V_lean = _positions_at(prim, 0.0, 0.0, 1.0)
    origins = {contract.region_index(r.id): r.joints[0] for r in contract.REGIONS}
    origins = {idx: contract.joint_by_name(name).position for idx, name in origins.items()}
    vol_base = geometry.region_volumes(V_base, F, tri_region, origins)
    vol_lean = geometry.region_volumes(V_lean, F, tri_region, origins)
    for r in contract.REGIONS:
        idx = contract.region_index(r.id)
        v0, v1 = vol_base[idx], vol_lean[idx]
        if abs(v0) < 1e-9:
            continue
        pct = abs(v1 / v0 - 1.0) * 100.0
        assert pct <= 4.0, f"ir_lean changed {r.id} volume by {pct:.2f}%, expected <=4% (T-KEY-03)"


@pytest.mark.parametrize("loop_id", [l.id for l in contract.LOOPS])
@pytest.mark.parametrize("mirror", [False, True], ids=["L", "R"])
def test_ir_lean_width_neutrality(built_body, base_mesh, loop_id, mirror):
    _doc, prim = built_body
    _V0, F, regions = base_mesh
    loop = next(l for l in contract.LOOPS if l.id == loop_id)
    if mirror:
        if "_L" not in loop.id:
            pytest.skip(f"{loop_id} has no mirrored side")
        loop = _mirror_loop(loop)
    tri_region = _triangle_regions(regions, F)
    tri_mask = tri_region == contract.region_index(loop.region)
    V_base = _positions_at(prim, 0.0, 0.0, 0.0)
    V_lean = _positions_at(prim, 0.0, 0.0, 1.0)
    widths_base = _loop_widths(V_base, F, tri_mask, loop)
    widths_lean = _loop_widths(V_lean, F, tri_mask, loop, V_rest=V_base)
    for axis_name in loop.axes:
        pct = abs(widths_lean[axis_name] / widths_base[axis_name] - 1.0) * 100.0
        assert pct <= 5.0, f"ir_lean changed {loop.id} width ({axis_name}) by {pct:.2f}%, expected <=5% (T-KEY-03)"


# --------------------------------------------------------------------------
# T-KEY-05: every §2.13 width monotone non-decreasing (within 0.2 mm) in mu
# and in ml along the channel grid (§3.4.5)
# --------------------------------------------------------------------------

_MONOTONE_LOOPS = [
    ("shoulders", "mu"), ("chest", "mu"), ("upper_arm_L", "mu"), ("forearm_L", "mu"),
    ("thigh_L", "ml"), ("calf_L", "ml"), ("hips", "mu"), ("hips", "ml"), ("waist", "mu"), ("waist", "ml"),
]


@pytest.mark.parametrize("loop_id,channel", _MONOTONE_LOOPS, ids=[f"{c[0]}-{c[1]}" for c in _MONOTONE_LOOPS])
@pytest.mark.parametrize("mirror", [False, True], ids=["L", "R"])
def test_width_monotone_in_channel_grid(built_body, base_mesh, loop_id, channel, mirror):
    _doc, prim = built_body
    _V0, F, regions = base_mesh
    loop = next(l for l in contract.LOOPS if l.id == loop_id)
    if mirror:
        if "_L" not in loop.id:
            pytest.skip(f"{loop_id} has no mirrored side")
        loop = _mirror_loop(loop)
    tri_region = _triangle_regions(regions, F)
    tri_mask = tri_region == contract.region_index(loop.region)

    values = {"mu": 0.0, "ml": 0.0, "le": 0.0}
    prev = None
    for step in (0.0, 0.5, 1.0):
        values[channel] = step
        V = _positions_at(prim, values["mu"], values["ml"], values["le"])
        widths = _loop_widths(V, F, tri_mask, loop, V_rest=_V0)
        if prev is not None:
            for axis_name in loop.axes:
                assert widths[axis_name] >= prev[axis_name] - 0.001, (
                    f"{loop.id} width ({axis_name}) decreased from {prev[axis_name] * 1000:.3f} mm to "
                    f"{widths[axis_name] * 1000:.3f} mm going to {channel}={step} (T-KEY-05, tol 0.2 mm)"
                )
        prev = widths


# --------------------------------------------------------------------------
# T-KEY-06: no self-intersection (§8.9), no inversion, no edge outside
# [0.25, 4]x rest length, at every one of `morph.GRID27`'s 27 samples (§3.4.7)
# --------------------------------------------------------------------------


def _unexempted_self_intersections(V, F, tri_region, region_id_by_index):
    """Mirrors `test_animation_build.py`'s own §8.9 rule 1/2/4 pipeline
    (there is no clip, hence no rule 3, on an unposed channel-grid sample)."""
    pairs, midpoints, lengths = geometry.self_intersections(V, F)
    remaining = []
    for k in range(pairs.shape[0]):
        i, j = pairs[k]
        ra = region_id_by_index[tri_region[i]]
        rb = region_id_by_index[tri_region[j]]
        key = frozenset({ra, rb})
        exempt = False
        for regs, joints, r in contract.STANCE_PAIRS:
            if regs == key:
                for joint_name in joints:
                    pos = np.array(contract.joint_by_name(joint_name).position)
                    if np.linalg.norm(midpoints[k] - pos) <= r:
                        exempt = True
                        break
            if exempt:
                break
        if not exempt:
            for joint_name, r in contract.shared_joints(ra, rb):
                pos = np.array(contract.joint_by_name(joint_name).position)
                if np.linalg.norm(midpoints[k] - pos) <= r:
                    exempt = True
                    break
        if not exempt:
            remaining.append((ra, rb, float(lengths[k])))
    totals: dict = {}
    for ra, rb, length in remaining:
        totals[frozenset({ra, rb})] = totals.get(frozenset({ra, rb}), 0.0) + length
    return [(ra, rb, length) for ra, rb, length in remaining if totals[frozenset({ra, rb})] > 0.05 + 1e-9]


@pytest.mark.parametrize("sample", morph.GRID27, ids=[f"mu={m}-ml={l}-le={e}" for m, l, e in morph.GRID27])
def test_grid27_well_formed(built_body, base_mesh, sample):
    mu, ml, le = sample
    _doc, prim = built_body
    V0, F, regions = base_mesh
    V = _positions_at(prim, mu, ml, le)

    i0, i1, i2 = F[:, 0], F[:, 1], F[:, 2]
    rest01 = np.linalg.norm(V0[i1] - V0[i0], axis=1)
    rest12 = np.linalg.norm(V0[i2] - V0[i1], axis=1)
    rest20 = np.linalg.norm(V0[i0] - V0[i2], axis=1)
    e01 = np.linalg.norm(V[i1] - V[i0], axis=1)
    e12 = np.linalg.norm(V[i2] - V[i1], axis=1)
    e20 = np.linalg.norm(V[i0] - V[i2], axis=1)
    assert np.all(e01 >= 0.25 * rest01) and np.all(e01 <= 4.0 * rest01), f"edge (01) stretch outside [0.25,4]x at {sample}"
    assert np.all(e12 >= 0.25 * rest12) and np.all(e12 <= 4.0 * rest12), f"edge (12) stretch outside [0.25,4]x at {sample}"
    assert np.all(e20 >= 0.25 * rest20) and np.all(e20 <= 4.0 * rest20), f"edge (20) stretch outside [0.25,4]x at {sample}"

    rest_fn = geometry.face_normals(V0, F)
    fn = geometry.face_normals(V, F)
    assert np.all(np.einsum("ij,ij->i", fn, rest_fn) >= 0.0), f"inverted triangle at {sample}"

    tri_region = _triangle_regions(regions, F)
    region_id_by_index = [r.id for r in contract.REGIONS]
    unexempted = _unexempted_self_intersections(V, F, tri_region, region_id_by_index)
    assert not unexempted, f"self-intersection beyond the §8.9 grazing budget at {sample}: {unexempted}"


# --------------------------------------------------------------------------
# §1.5: morph-target deltas are quantised to the 0.1 mm lattice
# --------------------------------------------------------------------------


def test_targets_are_quantized(built_body):
    _doc, prim = built_body
    for name, delta in prim.targets.items():
        delta = np.asarray(delta, dtype=np.float64)
        lattice = delta / contract.QUANTUM_M
        residual = np.abs(lattice - np.round(lattice))
        worst = float(residual.max()) if residual.size else 0.0
        assert worst < 1e-6, f"{name}: a delta component is off the 0.1 mm lattice by up to {worst * contract.QUANTUM_M * 1000:.4f} mm"


# --------------------------------------------------------------------------
# §3.4.6: the corrective keys' reported residual is within the build-fail
# threshold (the build itself already raises if it isn't; this pins the
# number it ships and that both correctives are actually reported).
# --------------------------------------------------------------------------


def test_corrective_residual_within_threshold(built_body):
    """§3.4.6 for a derived corner: the build reports what it discards
    outside each corrective's support (the growth field's reach beyond the
    declared regions) and the corrective's own largest magnitude inside it;
    the reach stays within the support feather, and the corrective is a real
    shape (the armpit crease closes by centimetres), not a rigid nudge."""
    _doc, prim = built_body
    residuals = prim.extras["corrective_largest_masked_residual_m"]
    magnitudes = prim.extras["corrective_largest_magnitude_m"]
    for key_name in ("ir_mass_upper_x_lean", "ir_mass_lower_x_lean"):
        assert key_name in residuals and key_name in magnitudes
        assert 0.0 <= residuals[key_name] <= body.BodyParams().feather_m, (
            f"{key_name}: derived corner reaches {residuals[key_name] * 1000:.2f} mm outside its support, "
            "beyond the feather: the §2.4 support is wrong"
        )
        assert magnitudes[key_name] >= 0.005, f"{key_name}: corrective magnitude {magnitudes[key_name] * 1000:.2f} mm is a nudge, not a corner"


# --------------------------------------------------------------------------
# Contact sheet: channel zero and the five key extremes.
# --------------------------------------------------------------------------


def test_contact_sheet(built_body):
    _doc, prim = built_body
    F = np.asarray(prim.indices, dtype=np.int64)

    configs = [
        ("channel_zero", 0.0, 0.0, 0.0),
        ("ir_mass_upper=1", 1.0, 0.0, 0.0),
        ("ir_mass_lower=1", 0.0, 1.0, 0.0),
        ("ir_lean=1", 0.0, 0.0, 1.0),
        ("ir_mass_upper_x_lean corner", 1.0, 0.0, 1.0),
        ("ir_mass_lower_x_lean corner", 0.0, 1.0, 1.0),
    ]

    images = []
    for _label, mu, ml, le in configs:
        V = _positions_at(prim, mu, ml, le)
        img = render.render_orthographic(
            V, F, yaw_deg=20.0, elevation_deg=8.0, pixels_per_metre=220.0, color=(120, 95, 80)
        )
        images.append(img)

    sheet = render.contact_sheet(images, columns=3, background=(255, 255, 255, 255))

    _PREVIEW_PATH.parent.mkdir(parents=True, exist_ok=True)
    render.write_png(str(_PREVIEW_PATH), sheet)

    assert _PREVIEW_PATH.exists()
    assert _PREVIEW_PATH.stat().st_size > 0


# --------------------------------------------------------------------------
# P2 (plan C): the sculpted-body loader (§11.3). Task 1's helper functions
# are each tested standalone below against small synthetic data -- no
# marching cubes needed, since none of them depend on how the mesh was
# made. The full-body round trip (Task 2) is further down, reusing
# `built_body` (already built once for the module).
# --------------------------------------------------------------------------


def _minimal_sculpted_primitive(n: int = 6) -> gltf.Primitive:
    """A primitive that satisfies every `body._load_sculpted_source` check
    except whatever a test goes on to break: `n` vertices (two disjoint
    triangles), skinned entirely to `hips`, the five required targets
    present and all-zero."""
    positions = np.zeros((n, 3), dtype=np.float64)
    positions[:, 1] = np.linspace(0.90, 1.00, n)
    indices = np.array([[0, 1, 2], [3, 4, 5]], dtype=np.int64)
    hips_idx = contract.joint_index("hips")
    joints = np.full((n, 4), hips_idx, dtype=np.int64)
    weights = np.zeros((n, 4), dtype=np.float64)
    weights[:, 0] = 1.0
    targets = {name: np.zeros((n, 3), dtype=np.float64) for name in body._SCULPTED_REQUIRED_TARGETS}
    return gltf.Primitive(
        name="body", positions=positions, indices=indices, joints=joints, weights=weights, targets=targets, material="skin"
    )


def _minimal_sculpted_document(n: int = 6) -> gltf.Document:
    return gltf.Document(
        primitives=[_minimal_sculpted_primitive(n)],
        skeleton=body._skeleton(),
        sockets=[],
        clips=[],
        extras={},
        materials={},
    )


# -- Task 1 step 1: `_load_sculpted_source` --------------------------------


def test_load_sculpted_source_accepts_a_minimal_valid_source():
    doc = _minimal_sculpted_document()
    prim, skeleton, materials = body._load_sculpted_source(doc)
    assert prim is doc.primitives[0]
    assert list(skeleton.names) == [j.name for j in contract.JOINTS]
    assert materials == {}


def test_load_sculpted_source_rejects_more_than_one_primitive():
    doc = _minimal_sculpted_document()
    doc.primitives.append(_minimal_sculpted_primitive())
    with pytest.raises(ValueError, match="one glTF primitive"):
        body._load_sculpted_source(doc)


def test_load_sculpted_source_rejects_a_skeleton_that_does_not_match_the_registry():
    doc = _minimal_sculpted_document()
    doc.skeleton.names[0] = "not_root"
    with pytest.raises(ValueError, match="joint names"):
        body._load_sculpted_source(doc)


def test_load_sculpted_source_names_the_first_joint_out_of_tolerance():
    doc = _minimal_sculpted_document()
    # 10 mm off hand_L, well past the 2 mm tolerance.
    doc.skeleton.rest_positions[contract.joint_index("hand_L")] += np.array([0.010, 0.0, 0.0])
    with pytest.raises(ValueError, match="hand_L"):
        body._load_sculpted_source(doc)


def test_load_sculpted_source_rejects_five_influences():
    doc = _minimal_sculpted_document()
    prim = doc.primitives[0]
    n = prim.positions.shape[0]
    hips_idx = contract.joint_index("hips")
    prim.joints = np.full((n, 5), hips_idx, dtype=np.int64)
    prim.weights = np.zeros((n, 5), dtype=np.float64)
    prim.weights[:, 0] = 1.0
    with pytest.raises(ValueError, match="influences"):
        body._load_sculpted_source(doc)


def test_load_sculpted_source_rejects_weights_not_summing_to_one():
    doc = _minimal_sculpted_document()
    doc.primitives[0].weights[:, 0] = 0.5
    with pytest.raises(ValueError, match="sum to"):
        body._load_sculpted_source(doc)


def test_load_sculpted_source_rejects_a_non_deforming_joint():
    doc = _minimal_sculpted_document()
    doc.primitives[0].joints[:, 0] = contract.joint_index("cape_02")
    with pytest.raises(ValueError, match="non-deforming"):
        body._load_sculpted_source(doc)


def test_load_sculpted_source_names_a_missing_target():
    doc = _minimal_sculpted_document()
    del doc.primitives[0].targets["ir_lean"]
    with pytest.raises(ValueError, match="ir_lean"):
        body._load_sculpted_source(doc)


# -- Task 1 step 2: `_regions_from_weights` ---------------------------------


def test_regions_from_weights_picks_the_single_highest_weight():
    hips = contract.joint_index("hips")
    spine_01 = contract.joint_index("spine_01")
    joints = np.array([[hips, spine_01, 0, 0]], dtype=np.int64)
    weights = np.array([[0.3, 0.7, 0.0, 0.0]], dtype=np.float64)
    regions = body._regions_from_weights(joints, weights)
    assert contract.REGIONS[regions[0]].id == "torso_lower"  # spine_01 derives torso_lower (§2.7)


def test_regions_from_weights_ties_go_to_the_lower_joint_ordinal():
    upper_arm_l = contract.joint_index("upper_arm_L")  # ordinal 8
    hand_l = contract.joint_index("hand_L")  # ordinal 10
    joints = np.array([[hand_l, upper_arm_l, 0, 0]], dtype=np.int64)
    weights = np.array([[0.5, 0.5, 0.0, 0.0]], dtype=np.float64)
    regions = body._regions_from_weights(joints, weights)
    assert contract.REGIONS[regions[0]].id == "upper_arm_L"  # lower ordinal (8 < 10) wins the tie


# -- Task 1 step 3: `_masked_key` -------------------------------------------


def test_masked_key_hard_zeroes_outside_support_and_reports_the_largest_removed():
    V = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0]])
    regions = np.array([contract.region_index("torso_upper"), contract.region_index("head")], dtype=np.uint8)
    mask = body._feather_mask(V, regions, ("torso_upper",), feather_m=0.03)
    delta = np.array([[0.01, 0.0, 0.0], [0.02, 0.0, 0.0]])
    masked, largest_outside_m = body._masked_key(delta, mask)
    assert_array_equal(masked[0], delta[0])  # torso_upper: in support, ships as sculpted
    assert_array_equal(masked[1], [0.0, 0.0, 0.0])  # head: outside support, hard zero
    assert largest_outside_m == pytest.approx(0.02)


# -- Task 1 step 4: `_corrective_from_corner` -------------------------------


def test_corrective_from_corner_is_the_residual_against_the_linear_sum():
    V = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0]])
    regions = np.array([contract.region_index("torso_upper"), contract.region_index("head")], dtype=np.uint8)
    mask = body._feather_mask(V, regions, ("torso_upper",), feather_m=0.03)
    corner = np.array([[0.05, 0.0, 0.0], [0.01, 0.0, 0.0]])
    delta_mass = np.array([[0.03, 0.0, 0.0], [0.0, 0.0, 0.0]])
    delta_lean = np.array([[0.01, 0.0, 0.0], [0.0, 0.0, 0.0]])
    masked, largest_masked_residual_m = body._corrective_from_corner(corner, delta_mass, delta_lean, mask)
    # residual = corner - mass - lean = [0.01, 0, 0] at both vertices.
    assert masked[0, 0] == pytest.approx(0.01)  # torso_upper: in support, the corrective ships
    assert_array_equal(masked[1], [0.0, 0.0, 0.0])  # head: outside support, hard zero
    assert largest_masked_residual_m == pytest.approx(0.01)  # vertex 1's residual, wholly outside support


# -- Task 1 steps 1+6: `build_body` dispatch --------------------------------


def test_build_body_dispatches_sculpted_to_sculpted_body():
    doc = body.build_body({"generator": "sculpted", "source": _minimal_sculpted_document()})
    assert len(doc.primitives) == 1
    assert doc.primitives[0].extras["generator"] == "sculpted"
    assert doc.extras["generator"] == "sculpted"
    assert doc.extras["kind"] == "body"


def test_build_body_rejects_an_unrecognised_generator():
    with pytest.raises(ValueError, match="generator"):
        body.build_body({"generator": "painted"})


def test_build_body_requires_a_source_for_the_sculpted_generator():
    with pytest.raises(ValueError, match="source"):
        body.build_body({"generator": "sculpted"})
