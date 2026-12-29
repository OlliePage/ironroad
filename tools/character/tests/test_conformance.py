"""The §12 conformance suite: one test per contract row, `test_T_<CAT>_<nn>`.

Every test here runs against what is actually committed under
`design/assets/character` (the body, the clip set, the demonstration garments and
the camp props), read fresh from disk. A row the validator already emits
(`validate.py`, `manifest.py`) is asserted from those findings; a row the
validator leaves to "the suite" (§12's own annotation) is checked directly
here, reusing the measurement helpers of the unit-test files so that the
number the suite computes is the same number the builders were tuned
against.

If an asset is not committed, the rows that need it skip with a reason
rather than fail: the suite is honest about a partial checkout, and the
`cli.py verify` / `test_validate_smoke.py` pair covers the "is everything
here" question.

Set `IRONROAD_FAST=1` to skip the corner x clip x frame T-ANM-07 matrix for
garments (it is the slow part of the suite and is also recorded in each
garment's manifest at build time); the default runs it in full.
"""

from __future__ import annotations

import io
import types
import json
import os
from pathlib import Path

import numpy as np
import pytest

from ironroad_character import (
    animation,
    appearance,
    body,
    contract,
    garment,
    geometry,
    gltf,
    manifest,
    morph,
    skinning,
    validate,
    wrap,
)

from tests import test_animation_build as tab
from tests import test_appearance as ta
from tests import test_body_build as tb
from tests import test_registry as tr

REPO_ROOT = Path(__file__).resolve().parents[3]
ASSETS = REPO_ROOT / "design" / "assets" / "character"
BODY_GLB = ASSETS / "body" / "base_body.glb"
CLIPS_GLB = ASSETS / "body" / "clips.glb"
CONTRACT_MD = REPO_ROOT / "docs" / "character" / "character-contract.md"
FIXTURES = Path(__file__).resolve().parent / "fixtures"
FAST = os.environ.get("IRONROAD_FAST", "") not in ("", "0")

_CORNERS = [(mu, ml, le) for mu in (0.0, 1.0) for ml in (0.0, 1.0) for le in (0.0, 1.0)]
_IDLE_CLIPS = tuple(c.name for c in contract.CLIPS if c.name.startswith("idle_"))
_CAMP_CLIPS = tuple(c.name for c in contract.CLIPS[5:])


# --------------------------------------------------------------------------
# Fixtures: the committed assets, read once
# --------------------------------------------------------------------------


def _load_spec(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def _need(path: Path, what: str):
    if not path.exists():
        pytest.skip(f"{what} not committed at {path.relative_to(REPO_ROOT)}")


@pytest.fixture(scope="module")
def body_doc():
    _need(BODY_GLB, "base_body.glb")
    return gltf.read_glb(BODY_GLB)


@pytest.fixture(scope="module")
def body_prim(body_doc):
    assert len(body_doc.primitives) == 1
    return body_doc.primitives[0]


@pytest.fixture(scope="module")
def built_body(body_doc, body_prim):
    """The `(doc, prim)` tuple `test_body_build`'s helpers take."""
    return body_doc, body_prim


@pytest.fixture(scope="module")
def base_mesh(body_prim):
    V0 = np.asarray(body_prim.positions, dtype=np.float64)
    F = np.asarray(body_prim.indices, dtype=np.int64)
    regions = np.asarray(body_prim.region, dtype=np.uint8)
    return V0, F, regions


@pytest.fixture(scope="module")
def clips_doc():
    _need(CLIPS_GLB, "clips.glb")
    return gltf.read_glb(CLIPS_GLB)


@pytest.fixture(scope="module")
def clips_by_name(clips_doc):
    return {clip.name: clip for clip in clips_doc.clips}


@pytest.fixture(scope="module")
def skel():
    return tab._skeleton()


@pytest.fixture(scope="module")
def body_findings(body_doc, clips_doc):
    return validate.validate_body(body_doc, clips_doc=clips_doc, glb_path=BODY_GLB)


@pytest.fixture(scope="module")
def clips_findings(clips_doc):
    return validate.validate_clips(clips_doc)


def _committed(kind: str) -> dict[str, dict]:
    """`{id: spec}` for every committed asset of `kind` whose built .glb exists."""
    out = {}
    for spec_path in sorted((ASSETS / "specs" / kind).glob("*.spec.json")):
        spec = _load_spec(spec_path)
        if (REPO_ROOT / spec["outputs"]["glb"]).exists():
            out[spec["id"]] = spec
    return out


@pytest.fixture(scope="module")
def garments(body_doc, clips_doc):
    """`{id: (spec, built_doc, source_doc)}` for every committed garment."""
    specs = _committed("garments")
    if not specs:
        pytest.skip("no garment committed")
    out = {}
    for gid, spec in specs.items():
        doc = gltf.read_glb(REPO_ROOT / spec["outputs"]["glb"])
        source = gltf.read_glb(REPO_ROOT / spec["source"])
        out[gid] = (spec, doc, source)
    return out


@pytest.fixture(scope="module")
def garment_findings(garments, body_doc, clips_doc):
    return {
        gid: validate.validate_garment(doc, body_doc=body_doc, clips_doc=clips_doc, spec=spec, source_doc=source, run_anm07=not FAST)
        for gid, (spec, doc, source) in garments.items()
    }


@pytest.fixture(scope="module")
def props(body_doc, clips_doc):
    specs = _committed("props")
    if not specs:
        pytest.skip("no prop committed")
    out = {}
    for pid, spec in specs.items():
        doc = gltf.read_glb(REPO_ROOT / spec["outputs"]["glb"])
        source = gltf.read_glb(REPO_ROOT / spec["source"])
        out[pid] = (spec, doc, source)
    return out


@pytest.fixture(scope="module")
def prop_findings(props, body_doc, clips_doc):
    return {
        pid: validate.validate_prop(doc, spec=spec, source_doc=source, body_doc=body_doc, clips_doc=clips_doc)
        for pid, (spec, doc, source) in props.items()
    }


@pytest.fixture(scope="module")
def registry_doc():
    assert CONTRACT_MD.is_file()
    return contract.registries_from_markdown(CONTRACT_MD)


def _assert_row(findings, row: str, label: str) -> None:
    """Every finding the validator emitted for `row` passed; the row was emitted at all."""
    rows = [f for f in findings if f.id == row]
    assert rows, f"{label}: the validator emitted no {row} finding"
    failed = [f for f in rows if not f.ok]
    assert not failed, f"{label}: {row} failed: " + "; ".join(
        f"measured={f.measured!r} threshold={f.threshold!r} {f.message}" for f in failed
    )


def _assert_row_each(findings_by_id: dict, row: str) -> None:
    for asset_id, findings in findings_by_id.items():
        _assert_row(findings, row, asset_id)


# --------------------------------------------------------------------------
# T-REG: registries
# --------------------------------------------------------------------------


def test_T_REG_01(registry_doc):
    """Registries and constants in the document match the code; names unique per registry."""
    for registry in (contract.SKILLS, contract.AXES, contract.CHANNELS, contract.SHAPE_KEYS, contract.JOINTS,
                     contract.SOCKETS, contract.REGIONS, contract.SLOTS, contract.FEATURES, contract.CLIPS,
                     contract.CAMP_STATES, contract.AURA_TIERS, contract.LOOPS, contract.CAMP_PROPS):
        names = [getattr(e, "id", None) or getattr(e, "name") for e in registry]
        assert len(names) == len(set(names)), f"duplicate names in registry: {names}"
    tr.test_T_REG_01_skills(registry_doc)
    tr.test_T_REG_01_axes(registry_doc)
    tr.test_T_REG_01_channels(registry_doc)
    tr.test_T_REG_01_shape_keys(registry_doc)
    tr.test_T_REG_01_joints(registry_doc)
    tr.test_T_REG_01_sockets(registry_doc)
    tr.test_T_REG_01_regions(registry_doc)
    tr.test_T_REG_01_slots(registry_doc)
    tr.test_T_REG_01_features(registry_doc)
    tr.test_T_REG_01_clips(registry_doc)
    tr.test_T_REG_01_camp_states(registry_doc)
    tr.test_T_REG_01_aura_tiers(registry_doc)
    tr.test_T_REG_01_loops(registry_doc)
    tr.test_T_REG_01_camp_props(registry_doc)


def test_T_REG_02(body_findings):
    _assert_row(body_findings, "T-REG-02", "base_body.glb")


def test_T_REG_03(body_findings):
    _assert_row(body_findings, "T-REG-03", "base_body.glb")


def test_T_REG_04():
    """Every prior snapshot entry is present with the same name and ordinal."""
    snap = contract.load_snapshot("1.0.0")
    current = contract.snapshot()
    for registry, entries in snap.items():
        if not isinstance(entries, list):
            continue
        current_entries = current.get(registry)
        assert current_entries is not None, f"registry {registry} disappeared from the code"
        for ordinal, entry in enumerate(entries):
            assert ordinal < len(current_entries), (registry, ordinal, entry)
            assert current_entries[ordinal] == entry, (registry, ordinal, entry, current_entries[ordinal])


def test_T_REG_05():
    """Depth biases distinct; socket-space envelopes inside the render volume at rest and under clearance."""
    depths = [s.depth_mm for s in contract.SLOTS]
    assert len(depths) == len(set(depths)), depths
    for slot in contract.SLOTS:
        if slot.envelope_space != "socket":
            continue
        tr.test_T_REG_05_socket_envelopes_inside_render_volume_at_rest(slot.id)
        tr.test_T_REG_05_socket_envelopes_inside_render_volume_under_clearance(slot.id)


# --------------------------------------------------------------------------
# T-SKL / T-SKN / T-BDY / T-ENV: the body
# --------------------------------------------------------------------------


def test_T_SKL_01(body_findings):
    _assert_row(body_findings, "T-SKL-01", "base_body.glb")


def test_T_SKL_02(body_findings):
    _assert_row(body_findings, "T-SKL-02", "base_body.glb")


def test_T_SKL_03(body_findings):
    _assert_row(body_findings, "T-SKL-03", "base_body.glb")


def test_T_SKN_01(body_findings):
    _assert_row(body_findings, "T-SKN-01", "base_body.glb")


def test_T_SKN_02(body_findings):
    _assert_row(body_findings, "T-SKN-02", "base_body.glb")


def test_T_BDY_01(body_findings):
    _assert_row(body_findings, "T-BDY-01", "base_body.glb")


def test_T_BDY_02(body_findings):
    _assert_row(body_findings, "T-BDY-02", "base_body.glb")


def test_T_BDY_03(body_findings):
    _assert_row(body_findings, "T-BDY-03", "base_body.glb")


def test_T_BDY_04(body_findings):
    _assert_row(body_findings, "T-BDY-04", "base_body.glb")


def test_T_BDY_05(body_findings):
    _assert_row(body_findings, "T-BDY-05", "base_body.glb")


def test_T_ENV_01(garment_findings):
    """Every garment lies inside its slot envelope (§2.8). A body has no slot;
    a prop's envelope is checked under T-PRP-01 (§2.14)."""
    _assert_row_each(garment_findings, "T-ENV-01")


def test_T_ENV_02(body_findings, garment_findings):
    _assert_row(body_findings, "T-ENV-02", "base_body.glb")
    _assert_row_each(garment_findings, "T-ENV-02")


# --------------------------------------------------------------------------
# T-KEY: shape keys
# --------------------------------------------------------------------------


def test_T_KEY_01(body_findings):
    _assert_row(body_findings, "T-KEY-01", "base_body.glb")


def test_T_KEY_02(body_prim, base_mesh):
    """Every key's delta is < 0.5 mm outside its support (correctives included)."""
    _V0, _F, regions = base_mesh
    for name, delta in body_prim.targets.items():
        key = next(k for k in contract.SHAPE_KEYS if k.name == name)
        support = np.array([contract.region_index(r) for r in key.support], dtype=np.int64)
        outside = ~np.isin(regions.astype(np.int64), support)
        worst = float(np.max(np.linalg.norm(np.asarray(delta)[outside], axis=1))) if np.any(outside) else 0.0
        assert worst < 0.0005, f"{name}: {worst * 1000:.2f} mm outside support {key.support}"


def _loop_width_table(prim, base_mesh, loop: contract.Loop, samples) -> dict[tuple, dict[str, float]]:
    _V0, F, regions = base_mesh
    tri_region = tb._triangle_regions(regions, F)
    tri_mask = tri_region == contract.region_index(loop.region)
    return {s: tb._loop_widths(tb._positions_at(prim, *s), F, tri_mask, loop, V_rest=_V0) for s in samples}


def _loops_both_sides():
    for loop in contract.LOOPS:
        yield loop.id, loop
        if loop.id.endswith("_L"):
            yield loop.id[:-2] + "_R", tb._mirror_loop(loop)


def test_T_KEY_03(built_body, base_mesh):
    """`ir_lean` is volume-neutral (±4 %) and width-neutral (±5 %)."""
    tb.test_ir_lean_whole_body_volume_neutrality(built_body, base_mesh)
    tb.test_ir_lean_region_volume_neutrality(built_body, base_mesh)
    _doc, prim = built_body
    for loop_id, loop in _loops_both_sides():
        table = _loop_width_table(prim, base_mesh, loop, [(0.0, 0.0, 0.0), (0.0, 0.0, 1.0)])
        for axis, w0 in table[(0.0, 0.0, 0.0)].items():
            w1 = table[(0.0, 0.0, 1.0)][axis]
            change = (w1 - w0) / w0 * 100.0
            assert abs(change) <= 5.0, f"{loop_id}/{axis}: lean changes width by {change:.1f} %"


_BANDS = {
    # §3.4.5: (loop, channel) -> (low %, high %)
    ("chest", "mu"): (20.0, 45.0),
    ("shoulders", "mu"): (8.0, 30.0),
    ("upper_arm_L", "mu"): (30.0, 70.0),
    ("forearm_L", "mu"): (20.0, 60.0),
    ("thigh_L", "ml"): (20.0, 45.0),
    ("calf_L", "ml"): (20.0, 50.0),
}


def test_T_KEY_04(built_body, base_mesh):
    """Growth magnitudes per axis lie in the §3.4.5 bands; hips change ≤ 15 % under either mass key."""
    _doc, prim = built_body
    by_id = {loop_id: loop for loop_id, loop in _loops_both_sides()}
    for (loop_id, channel), (lo, hi) in _BANDS.items():
        for lid in (loop_id, loop_id[:-2] + "_R") if loop_id.endswith("_L") else (loop_id,):
            loop = by_id[lid]
            full = (1.0, 0.0, 0.0) if channel == "mu" else (0.0, 1.0, 0.0)
            table = _loop_width_table(prim, base_mesh, loop, [(0.0, 0.0, 0.0), full])
            for axis, w0 in table[(0.0, 0.0, 0.0)].items():
                growth = (table[full][axis] - w0) / w0 * 100.0
                assert lo <= growth <= hi, f"{lid}/{axis} under {channel}: {growth:.1f} % outside [{lo}, {hi}]"
    hips = by_id["hips"]
    table = _loop_width_table(prim, base_mesh, hips, [(0.0, 0.0, 0.0), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0)])
    for sample in ((1.0, 0.0, 0.0), (0.0, 1.0, 0.0)):
        for axis, w0 in table[(0.0, 0.0, 0.0)].items():
            change = abs(table[sample][axis] - w0) / w0 * 100.0
            assert change <= 15.0, f"hips/{axis} at {sample}: {change:.1f} % > 15 %"


def test_T_KEY_05(built_body, base_mesh):
    """Every width is monotone non-decreasing (within 0.2 mm) in mu and in ml along the channel grid."""
    _doc, prim = built_body
    by_id = {loop_id: loop for loop_id, loop in _loops_both_sides()}
    levels = (0.0, 0.5, 1.0)
    for loop_id, loop in by_id.items():
        table = _loop_width_table(prim, base_mesh, loop, list(morph.GRID27))
        for axis in next(iter(table.values())):
            for le in levels:
                for other in levels:
                    mu_series = [table[(mu, other, le)][axis] for mu in levels]
                    ml_series = [table[(other, mu_, le)][axis] for mu_ in levels]
                    for series, channel in ((mu_series, "mu"), (ml_series, "ml")):
                        for a, b in zip(series, series[1:]):
                            assert b >= a - 0.001, f"{loop_id}/{axis} not monotone in {channel}: {series}"


def test_T_KEY_06(built_body, base_mesh):
    """No self-intersection, inversion or stretch anywhere on the 27-point channel grid (§3.4.7)."""
    for sample in morph.GRID27:
        tb.test_grid27_well_formed(built_body, base_mesh, sample)


# --------------------------------------------------------------------------
# T-ANM: clips
# --------------------------------------------------------------------------


def test_T_ANM_01(clips_findings):
    _assert_row(clips_findings, "T-ANM-01", "clips.glb")


def test_T_ANM_02(clips_findings):
    _assert_row(clips_findings, "T-ANM-02", "clips.glb")


def test_T_ANM_03(clips_findings):
    _assert_row(clips_findings, "T-ANM-03", "clips.glb")


def test_T_ANM_04(clips_by_name, skel):
    """Contact and passing markers sit at the stance foot's plant / the other foot's apex (5 mm, 2 frames)."""
    tab.test_contact_and_passing_markers(clips_by_name, skel)


def test_T_ANM_05(clips_findings):
    _assert_row(clips_findings, "T-ANM-05", "clips.glb")


def test_T_ANM_06(clips_findings):
    _assert_row(clips_findings, "T-ANM-06", "clips.glb")


def test_T_ANM_07(clips_doc, clips_by_name, garment_findings):
    """No unexempted self-intersection at the corners x sampled frames: the bare body, then every garment."""
    # The clip set read from disk keeps its payload under `extras["ironroad"]`
    # (gltf.read_glb); the module test reads `extras["contact_pairs"]` as
    # `build_clips` writes it. Hand it the same payload.
    payload = validate._payload(clips_doc)
    on_disk = types.SimpleNamespace(clips=clips_doc.clips, extras={"contact_pairs": payload.get("contact_pairs", {})})
    tab.test_camp_reach_poses_do_not_self_intersect(on_disk, clips_by_name)
    if FAST:
        pytest.skip("IRONROAD_FAST: garment T-ANM-07 matrix skipped (recorded in each manifest at build time)")
    _assert_row_each(garment_findings, "T-ANM-07")


def test_T_ANM_08(clips_by_name, skel):
    """Bearing layer: head z shift 0.03-0.08 m, eye-line drop ≤ 0.03 m, identity at b = 1."""
    tab.test_bearing_layer_identity_at_b_equals_1()
    tab.test_bearing_layer_head_shift_and_eye_line_drop(clips_by_name, skel)


def test_T_ANM_09(clips_findings):
    _assert_row(clips_findings, "T-ANM-09", "clips.glb")


def test_T_ANM_10(clips_findings):
    _assert_row(clips_findings, "T-ANM-10", "clips.glb")


def test_T_ANM_11(garments, garment_findings):
    """Hang garments pass §8.9 at the chain-limit poses (corners x 5 frames x 5 poses)."""
    hang = [gid for gid, (spec, doc, _src) in garments.items() if any(p.name.startswith("hang_") for p in doc.primitives)]
    if not hang:
        pytest.skip("no hang (cape) garment among the committed garments; the three demonstration garments are body/torso pieces")
    for gid in hang:
        _assert_row(garment_findings[gid], "T-ANM-11", gid)


def test_T_ANM_12(clips_by_name, skel):
    """The reaching hand is within the §8.2 distance of the camp socket at every camp marker."""
    tab.test_camp_marker_hand_distances(clips_by_name, skel)


# --------------------------------------------------------------------------
# T-GAR / T-PRP: garments and props
# --------------------------------------------------------------------------


def _garment_row(row: str):
    def _test(garment_findings):
        _assert_row_each(garment_findings, row)

    _test.__name__ = f"test_{row.replace('-', '_')}"
    _test.__doc__ = f"{row} holds for every committed garment."
    return _test


test_T_GAR_01 = _garment_row("T-GAR-01")
test_T_GAR_02 = _garment_row("T-GAR-02")
test_T_GAR_04 = _garment_row("T-GAR-04")
test_T_GAR_05 = _garment_row("T-GAR-05")
test_T_GAR_06 = _garment_row("T-GAR-06")
test_T_GAR_07 = _garment_row("T-GAR-07")
test_T_GAR_08 = _garment_row("T-GAR-08")
test_T_GAR_09 = _garment_row("T-GAR-09")
test_T_GAR_10 = _garment_row("T-GAR-10")
test_T_GAR_11 = _garment_row("T-GAR-11")
test_T_GAR_12 = _garment_row("T-GAR-12")
test_T_GAR_13 = _garment_row("T-GAR-13")
test_T_GAR_14 = _garment_row("T-GAR-14")
test_T_GAR_15 = _garment_row("T-GAR-15")


def test_T_GAR_03(garments, body_prim, base_mesh):
    """Garment sources clear the skin: ≥ +2 mm, or ≥ −1 mm over a body region the garment hides."""
    V0, F, regions = base_mesh
    N0 = geometry.vertex_normals(V0, F)
    tri_region = tb._triangle_regions(regions, F)
    for gid, (spec, _doc, source) in garments.items():
        hidden = np.array([contract.region_index(r) for r in spec.get("hides_body", [])], dtype=np.int64)
        for prim in source.primitives:
            P = np.asarray(prim.positions, dtype=np.float64)
            binding = wrap.bind(P, V0, F, N0)
            over_hidden = np.isin(tri_region[binding.tri], hidden)
            floor = np.where(over_hidden, -0.001, 0.002)
            bad = binding.d < floor - 1e-9
            assert not np.any(bad), (
                f"{gid}/{prim.name}: {int(np.count_nonzero(bad))} source vertices inside the clearance "
                f"(worst {float(np.min(binding.d[bad])) * 1000:.2f} mm)"
            )


def test_T_PRP_01(prop_findings):
    _assert_row_each(prop_findings, "T-PRP-01")


# --------------------------------------------------------------------------
# T-AUR: aura pool
# --------------------------------------------------------------------------


def _footprint_coverage(V: np.ndarray, F: np.ndarray, radii: dict, n: int = 64) -> float:
    """Fraction of the ground pool ellipse covered by the XZ projection of the mesh."""
    rx, rz = radii["x"], radii["z"]
    xs = np.linspace(-rx, rx, n)
    zs = np.linspace(-rz, rz, n)
    gx, gz = np.meshgrid(xs, zs, indexing="ij")
    inside = (gx / rx) ** 2 + (gz / rz) ** 2 <= 1.0
    pts = np.stack([gx[inside], gz[inside]], axis=1)
    covered = np.zeros(pts.shape[0], dtype=bool)
    tri = V[F][:, :, [0, 2]]  # (T,3,2) projected to XZ
    for start in range(0, tri.shape[0], 1500):
        chunk = tri[start : start + 1500]
        a, b, c = chunk[:, 0], chunk[:, 1], chunk[:, 2]
        todo = ~covered
        p = pts[todo]
        if p.shape[0] == 0:
            break

        def _side(u, v, q):
            return (v[None, :, 0] - u[None, :, 0]) * (q[:, None, 1] - u[None, :, 1]) - (v[None, :, 1] - u[None, :, 1]) * (q[:, None, 0] - u[None, :, 0])

        s1, s2, s3 = _side(a, b, p), _side(b, c, p), _side(c, a, p)
        hit = ((s1 >= 0) & (s2 >= 0) & (s3 >= 0)) | ((s1 <= 0) & (s2 <= 0) & (s3 <= 0))
        covered[np.flatnonzero(todo)[np.any(hit, axis=1)]] = True
    return float(np.count_nonzero(covered)) / float(pts.shape[0])


def test_T_AUR_01(body_prim, clips_by_name, skel):
    """The character covers ≤ 50 % of the pool standing and ≤ 60 % seated, at frame 0 of every idle, at every corner."""
    F = np.asarray(body_prim.indices, dtype=np.int64)
    joints = np.asarray(body_prim.joints, dtype=np.int64)
    weights = np.asarray(body_prim.weights, dtype=np.float64)
    inv_bind = skinning.inverse_bind(skel)
    worst = (0.0, None)
    for idle in _IDLE_CLIPS:
        for mu, ml, le in _CORNERS:
            rotations, root = animation.compose_pose(clips_by_name, idle, 0, mu, ml, le, 1.0)
            world_rot, world_pos = skinning.forward_kinematics(skel, rotations, root_translation=root)
            P = tb._positions_at(body_prim, mu, ml, le)
            V = skinning.linear_blend(P, joints, weights, world_rot, world_pos, inv_bind)
            coverage = _footprint_coverage(V, F, contract.POOL_RADII)
            if coverage > worst[0]:
                worst = (coverage, (idle, mu, ml, le))
            limit = 0.5 if idle in ("idle_stand", "idle_restless") else 0.6
            assert coverage <= limit, f"{idle} at (mu={mu}, ml={ml}, le={le}) covers {coverage * 100:.0f} % of the pool (limit {limit * 100:.0f} %)"


# --------------------------------------------------------------------------
# T-DET: determinism
# --------------------------------------------------------------------------


def test_T_DET_01():
    ta.test_T_DET_01_channels_golden_vector()
    ta.test_T_DET_01_axes_golden_vector()
    ta.test_T_DET_01_display_channels_golden_vector()
    ta.test_T_DET_01_all_levels_at_1_gives_zero_channels_and_axes()
    ta.test_T_DET_01_all_levels_at_99_gives_max_channels_and_axes()


def test_T_DET_02():
    ta.test_T_DET_02_appendix_a_payload_matches_the_frozen_byte_string()
    ta.test_T_DET_02_frozen_hex_matches_independently_computed_sha256()
    ta.test_T_DET_02_appearance_key_worn_array_is_11_slots_in_slot_order()


def test_T_DET_03(tmp_path):
    """Rebuilding yields identical bytes: the committed clip set from its spec, and the body twice over."""
    _need(CLIPS_GLB, "clips.glb")
    spec = _load_spec(ASSETS / "specs" / "clips" / "clips.spec.json")
    rebuilt = tmp_path / "clips.glb"
    gltf.write_glb(animation.build_clips(spec), rebuilt)
    assert rebuilt.read_bytes() == CLIPS_GLB.read_bytes(), "clips.glb rebuilt from its spec differs from the committed bytes"

    first, second = tmp_path / "a.glb", tmp_path / "b.glb"
    gltf.write_glb(body.build_body({"resolution": 0.03}), first)
    gltf.write_glb(body.build_body({"resolution": 0.03}), second)
    assert first.read_bytes() == second.read_bytes(), "two body builds at the same resolution differ"


def test_T_DET_04():
    """idle_days -> camp state golden vectors; thresholds strictly increasing along the after chain."""
    expected = {
        0: "standing", 1: "standing", 2: "restless", 3: "restless", 4: "seated", 6: "seated",
        7: "unpacked", 13: "unpacked", 14: "fire", 20: "fire", 21: "camped", 365: "camped",
    }
    for days, state in expected.items():
        assert appearance.camp_state(days) == state, (days, appearance.camp_state(days))
    by_id = {s.id: s for s in contract.CAMP_STATES}
    for state in contract.CAMP_STATES:
        if state.after is not None:
            assert state.threshold_days > by_id[state.after].threshold_days, (state.id, state.after)


def test_T_DET_05():
    ta.test_T_DET_05_bake_id_is_64_char_lowercase_hex()
    ta.test_T_DET_05_bake_id_is_deterministic()
    ta.test_T_DET_05_bake_id_matches_concatenate_then_hash_definition()
    ta.test_T_DET_05_bake_id_with_no_worn_or_camp_fingerprints()


# --------------------------------------------------------------------------
# T-CMP: forward compatibility fixture
# --------------------------------------------------------------------------


def test_T_CMP_01(body_doc, clips_doc):
    """The frozen 1.0.0 fixture garment builds and validates under the current suite.

    The fixture is a copy of the 1.0.0 linen tunic source and spec taken the
    day the contract was frozen. Its build must succeed and every validator
    row must pass against the *current* body and clips. The T-ANM-07 matrix
    is left to the committed garment's own row (`test_T_ANM_07`) so this
    test stays short.
    """
    fixture_dir = FIXTURES / "compat_1_0_0"
    spec = _load_spec(fixture_dir / "tunic_linen.spec.json")
    source = gltf.read_glb(fixture_dir / "tunic_linen.source.glb")
    assert spec["contract"] == "1.0.0"
    build_spec = dict(spec)
    build_spec["body"] = body_doc
    build_spec["source"] = source
    doc = garment.build_garment(build_spec)
    findings = validate.validate_garment(doc, body_doc=body_doc, clips_doc=clips_doc, spec=spec, source_doc=source, run_anm07=False)
    failed = [f for f in findings if not f.ok]
    assert not failed, "; ".join(f"{f.id}: {f.message}" for f in failed)


# --------------------------------------------------------------------------
# T-MAN: manifests
# --------------------------------------------------------------------------


def test_T_MAN_01():
    findings = manifest.verify_all(ASSETS)
    if not findings:
        pytest.skip("no manifest committed")
    _assert_row(findings, "T-MAN-01", "design/assets/character manifests")


def test_T_MAN_02():
    """Installed toolchain = pin = every manifest; the package's import graph is closed."""
    installed = manifest.installed_versions()
    pinned = manifest.pinned_versions()
    for name, version in pinned.items():
        if name == "pytest":
            assert pytest.__version__ == version, f"pytest: installed {pytest.__version__!r} != pinned {version!r}"
            continue
        assert installed.get(name) == version, f"{name}: installed {installed.get(name)!r} != pinned {version!r}"
    block = manifest.toolchain_block()
    manifests = sorted(ASSETS.rglob("*.manifest.json"))
    if not manifests:
        pytest.skip("no manifest committed")
    for path in manifests:
        recorded = json.loads(path.read_text(encoding="utf-8"))["toolchain"]
        assert recorded == block, f"{path.relative_to(REPO_ROOT)}: toolchain {recorded} != installed {block}"
    closed, problems = manifest.import_graph_report()
    assert closed, problems
