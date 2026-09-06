"""T-REG-01: the registries in `ironroad_character.contract` match
`docs/character/character-contract.md` §2, table by table, field by field.
Also T-REG-04 (snapshot forward compatibility) and T-REG-05 (depth biases and
render-volume containment).

This is the proof that every number in contract.py was copied from the
contract, not from memory: each check below re-derives the expected value
from `registries_from_markdown`'s raw cell text and compares it with the
dataclass constant. Every hand-typed scalar constant is pinned by an exact
value assertion (never a substring probe of the document's prose), because a
substring check can pass even when the constant itself has drifted.
"""

from __future__ import annotations

import math
import re
from pathlib import Path

import numpy as np
import pytest

from ironroad_character import contract, mathutil

CONTRACT_PATH = Path(__file__).resolve().parents[3] / "docs" / "character" / "character-contract.md"


@pytest.fixture(scope="module")
def doc():
    assert CONTRACT_PATH.is_file(), f"contract document not found at {CONTRACT_PATH}"
    return contract.registries_from_markdown(CONTRACT_PATH)


# --------------------------------------------------------------------------
# small text-parsing helpers, kept local to the test on purpose: they encode
# how a human reads the contract's shorthand, so they are the check, not
# scaffolding around it.
# --------------------------------------------------------------------------


def _is_dash(text: str) -> bool:
    return text.strip() in ("-", "–", "—", "−")  # hyphen, en/em dash, minus


def _num(text: str) -> float:
    return float(text.strip())


def _tuple3(text: str) -> tuple[float, float, float]:
    nums = re.findall(r"-?\d+\.?\d*", text)
    assert len(nums) == 3, f"expected 3 numbers in {text!r}, found {nums}"
    return (float(nums[0]), float(nums[1]), float(nums[2]))


def _axis(text: str) -> tuple[float, float, float]:
    text = text.strip()
    if text == "+X":
        return (1.0, 0.0, 0.0)
    if text == "+Y":
        return (0.0, 1.0, 0.0)
    if text == "+Z":
        return (0.0, 0.0, 1.0)
    return _tuple3(text)


def _csv_tokens(text: str) -> list[str]:
    return [t.strip() for t in text.split(",") if t.strip()]


def _expand_lr(token: str) -> list[str]:
    """"upper_arm_L/R" -> ["upper_arm_L", "upper_arm_R"]; anything else -> [token]."""
    if token.endswith("_L/R"):
        base = token[: -len("_L/R")]
        return [f"{base}_L", f"{base}_R"]
    return [token]


def _expand_region_set(text: str, computed: dict[str, frozenset[str]]) -> frozenset[str]:
    text = text.strip()
    if text.startswith("as "):
        return computed[text[len("as "):].strip()]
    if text.startswith("all except"):
        excluded_text = text.split("except", 1)[1]
        excluded: set[str] = set()
        for tok in _csv_tokens(excluded_text):
            excluded.update(_expand_lr(tok))
        universe = {r.id for r in contract.REGIONS}
        return frozenset(universe - excluded)
    tokens: set[str] = set()
    for tok in _csv_tokens(text):
        tokens.update(_expand_lr(tok))
    return frozenset(tokens)


def _parse_markers(text: str, computed: dict[str, dict[str, int]]) -> dict[str, int]:
    text = text.strip()
    if _is_dash(text):
        return {}
    if text.startswith("as "):
        return dict(computed[text[len("as "):].strip()])
    markers: dict[str, int] = {}
    for pair in _csv_tokens(text):
        name, value = pair.rsplit(" ", 1)
        markers[name.strip()] = int(value)
    return markers


def _parse_axis_ranges(text: str) -> dict[str, tuple[float, float]]:
    """"x, z ∈ [-0.25, 0.25], y ∈ [0, 0.45]" -> {"x": (-0.25, 0.25), ...}."""
    axes: dict[str, tuple[float, float]] = {}
    for m in re.finditer(
        r"([xyz](?:\s*,\s*[xyz])*)\s*∈\s*\[\s*(-?[\d.]+)\s*,\s*(-?[\d.]+)\s*\]", text
    ):
        lo, hi = float(m.group(2)), float(m.group(3))
        for axis_name in (a.strip() for a in m.group(1).split(",")):
            axes[axis_name] = (lo, hi)
    return axes


def _parse_envelope_cell(text: str):
    """A §2.8-style "canonical: ..." / "socket: ..." cell -> (space, (x, y, z) ranges)."""
    text = text.strip()
    for prefix, space in (("canonical:", "canonical"), ("socket:", "socket")):
        if text.startswith(prefix):
            body = text[len(prefix):].strip()
            if "cube of side" in body:
                m = re.search(r"cube of side ([\d.]+)", body)
                half = float(m.group(1)) / 2.0
                rng = (-half, half)
                return space, (rng, rng, rng)
            axes = _parse_axis_ranges(body)
            assert set(axes) == {"x", "y", "z"}, f"incomplete envelope in {text!r}: {axes}"
            return space, (axes["x"], axes["y"], axes["z"])
    raise AssertionError(f"envelope cell has no canonical:/socket: prefix: {text!r}")


def _assert_ranges_close(actual, expected):
    for (a_lo, a_hi), (e_lo, e_hi) in zip(actual, expected):
        assert math.isclose(a_lo, e_lo, abs_tol=1e-9)
        assert math.isclose(a_hi, e_hi, abs_tol=1e-9)


# --------------------------------------------------------------------------
# 2.1 Skills
# --------------------------------------------------------------------------


def test_T_REG_01_skills(doc):
    rows = doc["2.1"]
    assert len(rows) == len(contract.SKILLS)
    for i, (row, skill) in enumerate(zip(rows, contract.SKILLS)):
        assert int(row["#"]) == i
        assert row["id"] == skill.id
        assert row["group"] == skill.group


# --------------------------------------------------------------------------
# 2.2 Axes
# --------------------------------------------------------------------------


def test_T_REG_01_axes(doc):
    rows = doc["2.2"]
    assert len(rows) == len(contract.AXES)
    for row, axis in zip(rows, contract.AXES):
        assert row["id"] == axis.id
        assert row["driven by"].replace("–", "-").replace("−", "-") == axis.driven_by


# --------------------------------------------------------------------------
# 2.3 Channels
# --------------------------------------------------------------------------


def test_T_REG_01_channels(doc):
    rows = doc["2.3"]
    assert len(rows) == len(contract.CHANNELS)
    for i, (row, channel) in enumerate(zip(rows, contract.CHANNELS)):
        assert int(row["#"]) == i
        assert row["id"] == channel.id
        assert row["type"] == channel.type


# --------------------------------------------------------------------------
# 2.4 Shape keys
# --------------------------------------------------------------------------


def test_T_REG_01_shape_keys(doc):
    rows = doc["2.4"]
    assert len(rows) == len(contract.SHAPE_KEYS)
    computed: dict[str, frozenset[str]] = {}
    for i, (row, key) in enumerate(zip(rows, contract.SHAPE_KEYS)):
        assert int(row["#"]) == i
        assert row["name"] == key.name
        expected_support = _expand_region_set(row["support regions (§2.7)"], computed)
        computed[key.name] = frozenset(key.support)
        assert frozenset(key.support) == expected_support, key.name
        expected_required = row["required"].strip().lower() == "yes"
        assert key.required == expected_required, key.name


# --------------------------------------------------------------------------
# 2.5 Joints
# --------------------------------------------------------------------------


def test_T_REG_01_joints(doc):
    rows = doc["2.5"]
    assert len(rows) == len(contract.JOINTS)
    for i, (row, joint) in enumerate(zip(rows, contract.JOINTS)):
        assert int(row["#"]) == i
        assert row["name"] == joint.name
        expected_parent = None if _is_dash(row["parent"]) else row["parent"]
        assert joint.parent == expected_parent
        expected_position = (_num(row["x"]), _num(row["y"]), _num(row["z"]))
        for got, want in zip(joint.position, expected_position):
            assert math.isclose(got, want, abs_tol=1e-9)


def test_T_REG_01_deforming_joints_are_the_22_non_root_non_cape_joints():
    expected = tuple(
        j.name for j in contract.JOINTS if j.name != "root" and not j.name.startswith("cape_")
    )
    assert contract.deforming_joints() == expected
    assert len(contract.deforming_joints()) == 22


# --------------------------------------------------------------------------
# 2.6 Sockets
# --------------------------------------------------------------------------


def test_T_REG_01_sockets(doc):
    rows = doc["2.6"]
    assert len(rows) == len(contract.SOCKETS)
    for i, (row, socket) in enumerate(zip(rows, contract.SOCKETS)):
        assert int(row["#"]) == i
        assert row["name"] == socket.name
        assert row["parent"] == socket.parent
        expected_position = _tuple3(row["position (x, y, z)"])
        for got, want in zip(socket.position, expected_position):
            assert math.isclose(got, want, abs_tol=1e-9)
        expected_y = _axis(row["local +Y"])
        expected_z = _axis(row["local +Z"])
        for got, want in zip(socket.y_axis, expected_y):
            assert math.isclose(got, want, abs_tol=1e-6)
        for got, want in zip(socket.z_axis, expected_z):
            assert math.isclose(got, want, abs_tol=1e-6)


def test_T_REG_01_socket_weapon_is_upright_identity_orientation():
    # §2.6 / §13.16: a weapon authored with its grip at the origin and its
    # tip along +Y stands upright -- the socket's own axes are canonical.
    socket = contract.joint_by_name  # not used; just documents intent below
    weapon = next(s for s in contract.SOCKETS if s.name == "socket_weapon")
    assert weapon.y_axis == (0.0, 1.0, 0.0)
    assert weapon.z_axis == (0.0, 0.0, 1.0)
    np.testing.assert_allclose(contract.socket_rotation("socket_weapon"), mathutil.q_identity(), atol=1e-9)


# --------------------------------------------------------------------------
# 2.7 Body regions
# --------------------------------------------------------------------------


def test_T_REG_01_regions(doc):
    rows = doc["2.7"]
    assert len(rows) == len(contract.REGIONS)
    for i, (row, region) in enumerate(zip(rows, contract.REGIONS)):
        assert int(row["#"]) == i
        assert row["id"] == region.id
        expected_joints = frozenset(_csv_tokens(row["derived from dominant joint"]))
        assert frozenset(region.joints) == expected_joints, region.id
        expected_adjacent = frozenset(_csv_tokens(row["adjacent to"]))
        assert frozenset(region.adjacent) == expected_adjacent, region.id


# --------------------------------------------------------------------------
# 2.8 Equipment slots
# --------------------------------------------------------------------------


def test_T_REG_01_slots(doc):
    rows = doc["2.8"]
    assert len(rows) == len(contract.SLOTS)
    for i, (row, slot) in enumerate(zip(rows, contract.SLOTS)):
        assert int(row["#"]) == i
        assert row["id"] == slot.id
        assert row["kind"] == slot.kind
        expected_sockets = tuple(_csv_tokens(row["sockets"]))
        assert slot.sockets == expected_sockets, slot.id
        expected_silhouette = row["silhouette"].strip().lower() == "yes"
        assert slot.silhouette == expected_silhouette
        assert slot.depth_mm == int(row["depth"])
        assert slot.budget == int(row["budget"].replace(" ", "").replace(",", ""))
        expected_space, expected_envelope = _parse_envelope_cell(row["envelope"])
        assert slot.envelope_space == expected_space, slot.id
        _assert_ranges_close(slot.envelope, expected_envelope)


def test_T_REG_05_slot_depth_biases_are_pairwise_distinct(doc):
    # §2.8: "no two slots share a bias" (T-REG-05).
    depths = [s.depth_mm for s in contract.SLOTS]
    assert len(depths) == len(set(depths)), depths


def _socket_world_rest(name: str) -> tuple[np.ndarray, np.ndarray]:
    """(position, rotation matrix) of socket `name` at rest, world space."""
    socket = next(s for s in contract.SOCKETS if s.name == name)
    q = contract.socket_rotation(name)
    return np.asarray(socket.position, dtype=np.float64), mathutil.q_to_matrix(q)


def _envelope_corners(envelope) -> np.ndarray:
    (xlo, xhi), (ylo, yhi), (zlo, zhi) = envelope
    corners = [
        (x, y, z)
        for x in (xlo, xhi)
        for y in (ylo, yhi)
        for z in (zlo, zhi)
    ]
    return np.array(corners, dtype=np.float64)


def _in_render_volume(world_points: np.ndarray) -> bool:
    (xlo, xhi), (ylo, yhi), (zlo, zhi) = contract.RENDER_VOLUME
    x, y, z = world_points[:, 0], world_points[:, 1], world_points[:, 2]
    return bool(
        np.all(x >= xlo) and np.all(x <= xhi)
        and np.all(y >= ylo) and np.all(y <= yhi)
        and np.all(z >= zlo) and np.all(z <= zhi)
    )


# Joints the §8.6 clearance layer rotates, and their full-weight (channel
# 1000) rotation quaternion about the joint's own rest position.
_CLEARANCE_ROTATIONS = {
    joint: mathutil.q_from_axis_angle(_axis(axis), degrees)
    for joint, axis, degrees, _weight in contract.CLEARANCE_LAYER
}


def _clearance_transform(socket_name: str):
    """The (pivot, extra rotation matrix) the §8.6 clearance layer at channel
    1000 applies to `socket_name`'s rest frame, or None if unaffected.

    Every joint's rest orientation is the identity (§1.3) and clearance only
    rotates upper_arm_*/upper_leg_* (§8.6), so a socket anywhere in that
    joint's subtree moves rigidly about the joint's rest position by exactly
    that one rotation.
    """
    socket = next(s for s in contract.SOCKETS if s.name == socket_name)
    joint_name = socket.parent
    while joint_name is not None:
        if joint_name in _CLEARANCE_ROTATIONS:
            pivot = np.asarray(contract.joint_by_name(joint_name).position, dtype=np.float64)
            r = mathutil.q_to_matrix(_CLEARANCE_ROTATIONS[joint_name])
            return pivot, r
        joint_name = contract.joint_by_name(joint_name).parent
    return None


@pytest.mark.parametrize("slot_id", [s.id for s in contract.SLOTS if s.envelope_space == "socket"])
def test_T_REG_05_socket_envelopes_inside_render_volume_at_rest(slot_id):
    slot = contract.slot_by_id(slot_id)
    for socket_name in slot.sockets:
        position, rotation = _socket_world_rest(socket_name)
        corners = _envelope_corners(slot.envelope)
        world = position + corners @ rotation.T
        assert _in_render_volume(world), (slot_id, socket_name, world)


@pytest.mark.parametrize("slot_id", [s.id for s in contract.SLOTS if s.envelope_space == "socket"])
def test_T_REG_05_socket_envelopes_inside_render_volume_under_clearance(slot_id):
    # §2.8 (T-REG-05): "every socket-space envelope, transformed by its socket
    # at rest and under the §8.6 clearance layer at channel 1000, lies inside
    # the §1.6 render volume."
    slot = contract.slot_by_id(slot_id)
    for socket_name in slot.sockets:
        position, rotation = _socket_world_rest(socket_name)
        transform = _clearance_transform(socket_name)
        if transform is not None:
            pivot, extra_r = transform
            position = pivot + extra_r @ (position - pivot)
            rotation = extra_r @ rotation
        corners = _envelope_corners(slot.envelope)
        world = position + corners @ rotation.T
        assert _in_render_volume(world), (slot_id, socket_name, world)


# --------------------------------------------------------------------------
# 2.9 Occludable features
# --------------------------------------------------------------------------


def test_T_REG_01_features(doc):
    rows = doc["2.9"]
    assert len(rows) == len(contract.FEATURES)
    for i, (row, feat) in enumerate(zip(rows, contract.FEATURES)):
        assert int(row["#"]) == i
        assert row["id"] == feat.id
        assert row["anchor"] == feat.anchor


def test_T_REG_01_halo_hidden_by_and_unconditional_slots():
    # §2.9 row 0's prose: "any item in the head slot, whether or not it
    # declares halo" (unconditional); "any item in the cape slot that
    # declares halo" (conditional -- only listed in hidden_by).
    halo = next(f for f in contract.FEATURES if f.id == "halo")
    assert halo.hidden_by_slots == ("head", "cape")
    assert halo.unconditional_slots == ("head",)
    text = CONTRACT_PATH.read_text(encoding="utf-8")
    assert "any item in the **head** slot, whether or not it declares" in text
    assert "any item in the **cape** slot that declares" in text


# --------------------------------------------------------------------------
# 2.10 Animation clips
# --------------------------------------------------------------------------


def test_T_REG_01_clips(doc):
    rows = doc["2.10"]
    assert len(rows) == len(contract.CLIPS)
    computed_markers: dict[str, dict[str, int]] = {}
    for i, (row, clip) in enumerate(zip(rows, contract.CLIPS)):
        assert int(row["#"]) == i
        assert row["name"] == clip.name
        assert row["kind"] == clip.kind
        assert int(row["frames"]) == clip.frames
        expected_markers = _parse_markers(row["markers"], computed_markers)
        computed_markers[clip.name] = dict(clip.markers)
        assert dict(clip.markers) == expected_markers, clip.name
        expected_root_motion = _num(row["root motion Z (m per cycle)"])
        assert math.isclose(clip.root_motion_z, expected_root_motion, abs_tol=1e-9)


def test_T_REG_01_clip_markers_are_immutable():
    from types import MappingProxyType

    walk = contract.clip_by_name("walk")
    assert isinstance(walk.markers, MappingProxyType)
    with pytest.raises(TypeError):
        walk.markers["contact_L"] = 999


# --------------------------------------------------------------------------
# 2.11 Camp states
# --------------------------------------------------------------------------


def test_T_REG_01_camp_states(doc):
    rows = doc["2.11"]
    assert len(rows) == len(contract.CAMP_STATES)
    for i, (row, state) in enumerate(zip(rows, contract.CAMP_STATES)):
        assert int(row["#"]) == i
        assert row["state"] == state.id
        expected_after = None if _is_dash(row["after"]) else row["after"]
        assert state.after == expected_after
        assert int(row["threshold (days)"]) == state.threshold_days
        assert row["idle clip"] == state.idle_clip
        expected_enter = None if _is_dash(row["enter clip"]) else row["enter clip"]
        assert state.enter_clip == expected_enter
        expected_rise = None if _is_dash(row["rise clip"]) else row["rise clip"]
        assert state.rise_clip == expected_rise
        expected_props = tuple(_csv_tokens(row["props shown (§2.14)"]))
        assert state.props == expected_props, state.id


def test_T_REG_01_camp_state_thresholds_strictly_increasing_along_after_chain():
    # T-DET-04.
    by_id = {s.id: s for s in contract.CAMP_STATES}
    for state in contract.CAMP_STATES:
        if state.after is not None:
            assert by_id[state.after].threshold_days < state.threshold_days, state.id


# --------------------------------------------------------------------------
# 2.12 Aura tiers
# --------------------------------------------------------------------------


def test_T_REG_01_aura_tiers(doc):
    rows = doc["2.12"]
    assert len(rows) == len(contract.AURA_TIERS)
    computed_layers: dict[str, tuple[str, ...]] = {}
    for i, (row, tier) in enumerate(zip(rows, contract.AURA_TIERS)):
        assert int(row["#"]) == i
        assert row["tier"] == tier.id
        level_text = row["default prayer level"].strip()
        if "–" in level_text or "-" in level_text:
            lo_text, hi_text = re.split(r"[–-]", level_text)
            expected_min, expected_max = int(lo_text), int(hi_text)
        else:
            expected_min = expected_max = int(level_text)
        assert tier.level_min == expected_min
        assert tier.level_max == expected_max

        layers_text = row["layers present"].strip()
        if layers_text.startswith("all"):
            previous = computed_layers[contract.AURA_TIERS[i - 1].id]
            new_tokens = [t.replace("plus ", "").strip() for t in layers_text.split(",")[1:]]
            expected_layers = tuple(previous) + tuple(new_tokens)
        else:
            expected_layers = tuple(_csv_tokens(layers_text))
        assert tier.layers == expected_layers, tier.id
        computed_layers[tier.id] = tier.layers


def test_T_REG_01_aura_tiers_anchor_column_present_in_document(doc):
    rows = doc["2.12"]
    expected_anchor = {
        "pool": "socket_ground",
        "rim": "character silhouette",
        "motes": "body volume",
        "cast": "socket_ground",
        "halo": "socket_halo",
    }
    for row in rows:
        assert row["anchor"] == expected_anchor[row["tier"]]


# --------------------------------------------------------------------------
# 2.13 Measurement loops
# --------------------------------------------------------------------------


def _parse_loop_plane(text: str) -> tuple[str, str, float]:
    """-> (kind, joint, offset)."""
    text = text.strip()
    if text.startswith("y ="):
        rhs = text.split("=", 1)[1].split("(")[0].strip()
        m = re.match(r"([A-Za-z0-9_]+)\.y\s*([+-]\s*[\d.]+)?", rhs)
        assert m, f"unrecognised y-plane {text!r}"
        joint = m.group(1)
        offset_text = m.group(2)
        offset = 0.0 if offset_text is None else float(offset_text.replace(" ", ""))
        return "y", joint, offset
    # bone kind: "... at `upper_arm_L + 0.45.(lower_arm_L . upper_arm_L)`" or "... at 50 %"
    m = re.search(r"`([A-Za-z0-9_]+)\s*\+\s*([\d.]+)", text)
    if m:
        return "bone", m.group(1), float(m.group(2))
    m = re.search(r"(\d+)\s*%", text)
    assert m, f"unrecognised bone-plane {text!r}"
    return "bone", None, int(m.group(1)) / 100.0


_LOOP_BONE_JOINT_OVERRIDE = {
    # §2.13 row 6: "perpendicular to the forearm at 50%" gives no explicit
    # joint name in the cell; the forearm segment runs lower_arm_L -> hand_L.
    "forearm_L": "lower_arm_L",
}


def test_T_REG_01_loops(doc):
    rows = doc["2.13"]
    assert len(rows) == len(contract.LOOPS)
    for i, (row, loop) in enumerate(zip(rows, contract.LOOPS)):
        assert int(row["#"]) == i
        assert row["id"] == loop.id
        assert row["region"] == loop.region
        kind, joint, offset = _parse_loop_plane(row["plane"])
        if joint is None:
            joint = _LOOP_BONE_JOINT_OVERRIDE[loop.id]
        assert loop.kind == kind, loop.id
        assert loop.joint == joint, loop.id
        assert math.isclose(loop.offset, offset, abs_tol=1e-9), loop.id

        axis_text = row["width axes"].strip()
        if kind == "bone":
            expected_axes = ("z", "uxz")
        else:
            expected_axes = tuple(_csv_tokens(axis_text))
        assert loop.axes == expected_axes, loop.id


def test_T_REG_01_loops_right_side_mirrors_are_not_separate_registry_entries():
    # §2.13: "Right-side loops mirror the left and are measured too; the
    # tests report both." -- so the registry itself carries only the left
    # (or unsided) loops.
    assert all(not loop.id.endswith("_R") for loop in contract.LOOPS)


# --------------------------------------------------------------------------
# 2.14 Camp props
# --------------------------------------------------------------------------


def test_T_REG_01_camp_props(doc):
    rows = doc["2.14"]
    assert len(rows) == len(contract.CAMP_PROPS)
    for i, (row, prop) in enumerate(zip(rows, contract.CAMP_PROPS)):
        assert int(row["#"]) == i
        assert row["id"] == prop.id
        assert row["socket"] == prop.socket
        assert int(row["depth"]) == prop.depth_mm
        assert int(row["budget"].replace(" ", "").replace(",", "")) == prop.budget
        axes = _parse_axis_ranges(row["envelope (socket space)"])
        assert set(axes) == {"x", "y", "z"}
        _assert_ranges_close(prop.envelope, (axes["x"], axes["y"], axes["z"]))


def test_T_REG_01_camp_props_absent_from_worn_array():
    # §2.14: camp props are "absent from the worn array (§9.3)" -- they must
    # not collide with any equipment slot id.
    slot_ids = {s.id for s in contract.SLOTS}
    for prop in contract.CAMP_PROPS:
        assert prop.id not in slot_ids


# --------------------------------------------------------------------------
# constants: each pinned by an exact value assertion, transcribed from the
# document by hand and checked here, never inferred from a substring probe
# of the prose (a substring check can pass even when the constant drifts).
# --------------------------------------------------------------------------


def test_constants_scalar_values():
    assert contract.KEY_SCHEMA == 1
    assert contract.BODY_SHA256 is None
    assert contract.FPS == 30
    assert contract.DISPLAY_STEP == 25
    assert contract.QUANTUM_M == 1e-4
    assert contract.SOFT_MAX_OFFSET == 0.060
    assert contract.CONTACT_RADIUS == 0.060
    assert contract.MIN_CONTACT == 8
    assert contract.RIGID_HELD_AXIS_EXTENT == 0.040
    assert contract.RIGID_SCALE_RANGE == (0.8, 1.9)
    assert contract.RIGID_ANISOTROPY_MAX == 1.50
    assert contract.RIGID_AFFINE_RESIDUAL == 0.0005
    assert contract.HANG_BLEND == (0.060, 0.160)
    assert contract.COMPOSED_VS_WRAP_MAX == 0.005
    assert contract.TRANSMISSION_MIN == 0.35
    assert contract.COVERAGE_RAY_MAX == 0.15
    assert contract.CLEARANCE_MIN == 0.002
    assert contract.SOURCE_CLEARANCE == (-0.001, 0.002)
    assert contract.GRAZE_MAX == 0.05
    assert contract.BODY_TRIANGLE_BUDGET == 30000
    assert contract.MAX_MATERIALS == {"garment": 4, "prop": 2}
    assert contract.MAX_TEXTURE == 1024
    assert contract.MAX_GLB_BYTES == 4_000_000
    assert contract.HALO_RADIUS == 0.26
    assert contract.POOL_RADII == {"x": 0.48, "z": 0.36}


def test_constants_render_volume():
    assert contract.RENDER_VOLUME == ((-1.20, 1.20), (-0.05, 2.20), (-1.20, 1.20))


def test_constants_camp_thresholds_default():
    assert contract.CAMP_THRESHOLDS_DEFAULT == {
        "standing": 0,
        "restless": 2,
        "seated": 4,
        "unpacked": 7,
        "fire": 14,
        "camped": 21,
    }


def test_constants_bearing_layer():
    assert contract.BEARING_LAYER == (
        ("spine_01", "+X", 4.0),
        ("spine_02", "+X", 3.0),
        ("spine_03", "+X", 2.0),
        ("neck", "+X", -3.0),
        ("head", "+X", -4.0),
        ("shoulder_L", "+Y", -6.0),
        ("shoulder_R", "+Y", 6.0),
    )


def test_constants_clearance_layer():
    assert contract.CLEARANCE_LAYER == (
        ("upper_arm_L", "+Z", 10.0, "mu"),
        ("upper_arm_R", "+Z", -10.0, "mu"),
        ("upper_leg_L", "+Z", 4.0, "ml"),
        ("upper_leg_R", "+Z", -4.0, "ml"),
    )


def test_constants_chain_limits():
    assert contract.CHAIN_LIMITS == {"swing_deg": (-3.0, 45.0), "sway_deg": (-20.0, 20.0)}


def test_constants_camp_marker_distances():
    assert contract.CAMP_MARKER_DISTANCES == {
        "pack_down": ("socket_pack_ground", 0.45),
        "pack_up": ("socket_pack_ground", 0.45),
        "fire_on": ("socket_fire", 0.45),
        "fire_out": ("socket_fire", 0.45),
        "bedroll_out": ("socket_bedroll", 0.55),
        "bedroll_in": ("socket_bedroll", 0.55),
    }


def test_constants_stance_pairs():
    assert contract.STANCE_PAIRS == (
        (frozenset({"thigh_L", "thigh_R"}), ("hips",), 0.30),
        (frozenset({"shin_L", "shin_R"}), ("lower_leg_L", "lower_leg_R"), 0.20),
    )


def test_constants_default_contact_pairs():
    assert set(contract.DEFAULT_CONTACT_PAIRS) == {
        frozenset({"shin_L", "shin_R"}),
        frozenset({"foot_L", "foot_R"}),
        frozenset({"thigh_L", "shin_L"}),
        frozenset({"thigh_R", "shin_R"}),
        frozenset({"foot_L", "thigh_R"}),
        frozenset({"foot_R", "thigh_L"}),
        frozenset({"foot_L", "shin_R"}),
        frozenset({"foot_R", "shin_L"}),
        frozenset({"hand_L", "thigh_L"}),
        frozenset({"hand_R", "thigh_R"}),
        frozenset({"torso_lower", "thigh_L"}),
        frozenset({"torso_lower", "thigh_R"}),
        frozenset({"torso_upper", "thigh_L"}),
        frozenset({"torso_upper", "thigh_R"}),
        frozenset({"forearm_L", "thigh_L"}),
        frozenset({"forearm_R", "thigh_R"}),
        frozenset({"hand_L", "shin_L"}),
        frozenset({"hand_R", "shin_R"}),
        frozenset({"pelvis", "shin_L"}),
        frozenset({"pelvis", "shin_R"}),
        frozenset({"pelvis", "torso_lower"}),
    }
    assert len(contract.DEFAULT_CONTACT_PAIRS) == 21


def test_constants_prose_spot_checks_present_in_document():
    """A light cross-check that the hand-typed constants above still name
    numbers that appear in the document's prose -- not a substitute for the
    exact-value assertions above, which are what actually pins the constant.
    """
    text = CONTRACT_PATH.read_text(encoding="utf-8")
    assert "x ∈ [−1.20, 1.20]" in text
    assert "y ∈ [−0.05, 2.20]" in text
    assert "radius **0.26 m**" in text
    assert "[0.8, 1.9]" in text
    assert "≤ **1.50**" in text
    assert "residual ≤ 0.5 mm" in text


# --------------------------------------------------------------------------
# shared_joints (§8.9 rules 1-2)
# --------------------------------------------------------------------------


def test_shared_joints_is_exposed_publicly():
    assert "SHARED_JOINTS" in contract.__all__
    assert isinstance(contract.SHARED_JOINTS, dict)


def test_constants_shared_joints():
    assert contract.SHARED_JOINTS == {
        frozenset({"head", "neck"}): (("head", 0.08),),
        frozenset({"neck", "torso_upper"}): (("neck", 0.08),),
        frozenset({"torso_upper", "torso_lower"}): (("spine_02", 0.08),),
        frozenset({"torso_lower", "pelvis"}): (("spine_01", 0.08),),
        frozenset({"torso_upper", "upper_arm_L"}): (("upper_arm_L", 0.25),),
        frozenset({"torso_upper", "upper_arm_R"}): (("upper_arm_R", 0.25),),
        frozenset({"upper_arm_L", "forearm_L"}): (("lower_arm_L", 0.08),),
        frozenset({"forearm_L", "hand_L"}): (("hand_L", 0.08),),
        frozenset({"upper_arm_R", "forearm_R"}): (("lower_arm_R", 0.08),),
        frozenset({"forearm_R", "hand_R"}): (("hand_R", 0.08),),
        frozenset({"pelvis", "thigh_L"}): (("upper_leg_L", 0.08),),
        frozenset({"thigh_L", "shin_L"}): (("lower_leg_L", 0.08),),
        frozenset({"shin_L", "foot_L"}): (("foot_L", 0.08),),
        frozenset({"pelvis", "thigh_R"}): (("upper_leg_R", 0.08),),
        frozenset({"thigh_R", "shin_R"}): (("lower_leg_R", 0.08),),
        frozenset({"shin_R", "foot_R"}): (("foot_R", 0.08),),
    }


def test_shared_joints_covers_every_adjacent_region_pair_exactly_once():
    # Every unordered pair of adjacent regions derived from contract.REGIONS
    # (§2.7) must have exactly one §8.9 rule-1 entry -- a dropped or
    # mis-jointed row would silently make the exemption vanish for that pair.
    adjacent_pairs = {
        frozenset({region.id, other}) for region in contract.REGIONS for other in region.adjacent
    }
    assert adjacent_pairs == set(contract.SHARED_JOINTS.keys())
    assert len(adjacent_pairs) == 16


def test_shared_joints_adjacent_pairs():
    assert contract.shared_joints("torso_upper", "torso_lower") == (("spine_02", 0.08),)
    assert contract.shared_joints("torso_lower", "pelvis") == (("spine_01", 0.08),)
    assert contract.shared_joints("head", "neck") == (("head", 0.08),)
    assert contract.shared_joints("neck", "torso_upper") == (("neck", 0.08),)


def test_shared_joints_torso_upper_arm_pairs_use_the_wider_radius():
    assert contract.shared_joints("torso_upper", "upper_arm_L") == (("upper_arm_L", 0.25),)
    assert contract.shared_joints("torso_upper", "upper_arm_R") == (("upper_arm_R", 0.25),)


def test_shared_joints_none_when_not_adjacent():
    assert contract.shared_joints("head", "pelvis") == ()
    assert contract.shared_joints("hand_L", "hand_R") == ()


def test_shared_joints_equal_region_returns_all_derived_joints_at_narrow_radius():
    # §8.9 rule 1: "for equal regions any joint that derives the region."
    got = contract.shared_joints("torso_upper", "torso_upper")
    expected_joints = {"spine_02", "spine_03", "shoulder_L", "shoulder_R"}
    assert {j for j, _r in got} == expected_joints
    assert all(r == 0.08 for _j, r in got)

    got_foot = contract.shared_joints("foot_L", "foot_L")
    assert {j for j, _r in got_foot} == {"foot_L", "toes_L"}


# --------------------------------------------------------------------------
# other lookups
# --------------------------------------------------------------------------


def test_key_weights_returns_only_requested_keys():
    present = {"ir_mass_upper", "ir_lean"}
    got = contract.key_weights(0.4, 0.6, 0.2, present)
    assert set(got) == present


def test_key_weights_plain_mass_equals_channel_weight():
    got = contract.key_weights(0.4, 0.6, 0.2, {"ir_mass_upper", "ir_mass_lower"})
    assert math.isclose(got["ir_mass_upper"], 0.4)
    assert math.isclose(got["ir_mass_lower"], 0.6)


def test_key_weights_in_between_pair_at_midpoint():
    # §3.4.3: at mu = 0.5, w_h peaks at 1 and w_full is 0.
    got = contract.key_weights(0.5, 0.0, 0.0, {"ir_mass_upper", "ir_mass_upper_h"})
    assert math.isclose(got["ir_mass_upper_h"], 1.0)
    assert math.isclose(got["ir_mass_upper"], 0.0)


def test_key_weights_in_between_pair_at_full():
    got = contract.key_weights(1.0, 0.0, 0.0, {"ir_mass_upper", "ir_mass_upper_h"})
    assert math.isclose(got["ir_mass_upper_h"], 0.0)
    assert math.isclose(got["ir_mass_upper"], 1.0)


def test_key_weights_in_between_pair_below_midpoint_clamps_full_to_zero():
    # §3.4.3: w_full = max(0, 2*mu - 1), which must clamp to 0 below mu = 0.5,
    # not go negative.
    got = contract.key_weights(0.25, 0.0, 0.0, {"ir_mass_upper", "ir_mass_upper_h"})
    assert got["ir_mass_upper"] == 0.0
    assert math.isclose(got["ir_mass_upper_h"], 0.5)

    got = contract.key_weights(0.0, 0.25, 0.0, {"ir_mass_lower", "ir_mass_lower_h"})
    assert got["ir_mass_lower"] == 0.0
    assert math.isclose(got["ir_mass_lower_h"], 0.5)


def test_key_weights_correctives_are_products():
    got = contract.key_weights(0.5, 0.25, 0.8, {"ir_mass_upper_x_lean", "ir_mass_lower_x_lean"})
    assert math.isclose(got["ir_mass_upper_x_lean"], 0.5 * 0.8)
    assert math.isclose(got["ir_mass_lower_x_lean"], 0.25 * 0.8)


def test_joint_index_and_parent_index_root():
    assert contract.joint_index("root") == 0
    assert contract.parent_index(0) == -1


def test_joint_index_and_parent_index_chain():
    i = contract.joint_index("spine_02")
    assert contract.JOINTS[i].name == "spine_02"
    parent_i = contract.parent_index(i)
    assert contract.JOINTS[parent_i].name == "spine_01"


def test_region_of_joint_dominant_joint():
    assert contract.region_of_joint("head") == "head"
    assert contract.region_of_joint("spine_01") == "torso_lower"
    assert contract.region_of_joint("toes_L") == "foot_L"


def test_region_index_matches_order():
    assert contract.region_index("head") == 0
    assert contract.region_index("foot_R") == 16


def test_triangle_region_majority_rule():
    a, b, c = contract.region_index("head"), contract.region_index("neck"), contract.region_index("neck")
    assert contract.triangle_region((a, b, c)) == b


def test_triangle_region_all_distinct_goes_to_lowest_ordinal():
    a = contract.region_index("pelvis")
    b = contract.region_index("head")
    c = contract.region_index("neck")
    assert contract.triangle_region((a, b, c)) == min(a, b, c) == b


def test_triangle_region_all_same():
    r = contract.region_index("torso_upper")
    assert contract.triangle_region((r, r, r)) == r


def test_triangle_region_majority_rule_on_higher_ordinal():
    # §2.7: the majority wins regardless of whether it sits at the higher or
    # lower ordinal -- a `min(a, b, c)` regression would give the odd-one's
    # ordinal here instead of the majority's.
    majority = contract.region_index("pelvis")
    odd = contract.region_index("head")
    assert majority > odd
    assert contract.triangle_region((majority, odd, majority)) == majority
    assert contract.triangle_region((16, 2, 16)) == 16


def test_socket_rotation_is_unit_quaternion():
    for socket in contract.SOCKETS:
        q = contract.socket_rotation(socket.name)
        assert q.shape == (4,)
        assert math.isclose(float(np.linalg.norm(q)), 1.0, abs_tol=1e-9)


def test_socket_rotation_identity_for_axis_aligned_socket():
    q = contract.socket_rotation("socket_ground")
    np.testing.assert_allclose(q, mathutil.q_identity(), atol=1e-9)


def test_slot_by_id_and_clip_by_name_and_camp_prop_by_id():
    assert contract.slot_by_id("body").kind == "garment"
    assert contract.clip_by_name("walk").frames == 32
    assert contract.camp_prop_by_id("fire").socket == "socket_fire"


# --------------------------------------------------------------------------
# T-REG-04: snapshots
# --------------------------------------------------------------------------


def test_T_REG_04_snapshot_file_matches_current_registries():
    snap = contract.load_snapshot("1.0.0")
    current = contract.snapshot()
    for registry_name, prior_names in snap.items():
        if registry_name == "contract":
            continue
        current_names = current[registry_name]
        assert len(current_names) >= len(prior_names), registry_name
        for i, name in enumerate(prior_names):
            assert current_names[i] == name, (registry_name, i)


def test_T_REG_04_snapshot_equals_freshly_computed_snapshot_at_1_0_0():
    # 1.0.0 is the first snapshot, so it must equal the registries exactly
    # (append-only growth only shows up from the next MINOR onward).
    assert contract.load_snapshot("1.0.0") == contract.snapshot()
