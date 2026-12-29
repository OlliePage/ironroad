"""Tests for ironroad_bake.compose against the committed assets: garment
occlusion, weapon dropping by camp state, the props_for_frame table, seated
vs. standing hip height, the halo socket sitting above the head, and the
compose-local logic (camp state walk, depth bias, skin speckle) this module
adds beyond the design's literal single-marker wording.
"""

from __future__ import annotations

from pathlib import Path
from types import SimpleNamespace

import numpy as np
import pytest

from ironroad_character import contract, geometry, gltf
from ironroad_bake import compose

REPO_ROOT = Path(__file__).resolve().parents[3]
ASSETS_ROOT = REPO_ROOT / "design" / "assets" / "character"
BODY_PATH = ASSETS_ROOT / "body" / "base_body.glb"
TUNIC_PATH = ASSETS_ROOT / "garments" / "tunic_linen" / "tunic_linen.glb"
SPEAR_PATH = ASSETS_ROOT / "props" / "spear_ash" / "spear_ash.glb"

pytestmark = pytest.mark.skipif(not BODY_PATH.exists(), reason="committed character assets not present")

_LEVELS = {
    "chest": 62, "back": 64, "shoulders": 58, "biceps": 55, "triceps": 57, "forearms": 44,
    "quads": 61, "hamstrings": 52, "glutes": 54, "calves": 38, "core": 47,
    "endurance": 66, "conditioning": 49, "flexibility": 33, "prayer": 45,
}
_PROFILE = SimpleNamespace(elevation_deg=20.0, pixels_per_metre=64.0)


def _assets(worn):
    return compose.load_assets(REPO_ROOT, worn)


def _synthetic_cape_doc():
    """A minimal cape-slot document, matching the real double-nested
    `extras.ironroad.ironroad` shape (`compose.ironroad_fields`), with no
    geometry -- enough to register as worn for occlusion purposes without
    needing a real committed cape asset (none exists yet)."""
    return gltf.Document(
        primitives=[],
        skeleton=None,
        sockets=[],
        clips=[],
        extras={"ironroad": {"ironroad": {"id": "test_cape", "slot": "cape", "hidden_vertices": [], "occludes": [], "coverage": {}}}},
        materials={},
    )


# --------------------------------------------------------------------------
# Garment occlusion: the tunic hides torso triangles
# --------------------------------------------------------------------------


@pytest.mark.skipif(not TUNIC_PATH.exists(), reason="committed tunic_linen.glb not present")
def test_tunic_hides_torso_triangles_matching_its_own_hidden_vertices():
    bare = _assets({})
    tunic = _assets({"body": "tunic_linen"})
    rig = compose.build_rig(bare.body)
    state_bare = compose.appearance_state(_LEVELS, {})
    state_tunic = compose.appearance_state(_LEVELS, {"body": "tunic_linen"})

    result_bare = compose.frame_geometry(bare, rig, state_bare, "idle_stand", 0, 180.0, _PROFILE)
    result_tunic = compose.frame_geometry(tunic, rig, state_tunic, "idle_stand", 0, 180.0, _PROFILE)

    def body_triangle_count(result):
        return sum(b.F.shape[0] for b in result["character"].batches if b.material_index in (0, 1))

    n_bare = body_triangle_count(result_bare)
    n_tunic = body_triangle_count(result_tunic)
    assert n_tunic < n_bare

    occl = compose.apply_occlusion(tunic, state_tunic.aura_tier, "standing")
    tunic_doc = tunic.worn["body"]
    expected_hidden = set(compose.ironroad_fields(tunic_doc)["hidden_vertices"])
    assert set(occl["hidden_vertices"]) == expected_hidden
    assert len(expected_hidden) > 0


# --------------------------------------------------------------------------
# Weapon occlusion by camp state
# --------------------------------------------------------------------------


@pytest.mark.skipif(not SPEAR_PATH.exists(), reason="committed spear_ash.glb not present")
def test_weapon_dropped_seated_kept_standing():
    assets = _assets({"weapon": "spear_ash"})
    rig = compose.build_rig(assets.body)
    state = compose.appearance_state(_LEVELS, {"weapon": "spear_ash"})

    stand = compose.frame_geometry(assets, rig, state, "idle_stand", 0, 180.0, _PROFILE)
    seated = compose.frame_geometry(assets, rig, state, "idle_seated", 0, 180.0, _PROFILE)

    # Both states legitimately show pack_worn (only a cape or an unpacked+
    # camp state changes that), so a bare "any non-skin material" count
    # would conflate pack_worn with the weapon. Key on the spear's own
    # "ash_wood" material colour (demo_garments.spear_ash_source) instead.
    def has_weapon_material(result):
        layer = result["character"]
        return any(
            abs(layer.materials[b.material_index].base_color[0] - 0.62) < 0.01
            and abs(layer.materials[b.material_index].base_color[1] - 0.47) < 0.01
            for b in layer.batches
        )

    assert has_weapon_material(stand)
    assert not has_weapon_material(seated)


def test_pack_worn_hidden_when_a_cape_is_equipped():
    # §5 step 3, §13.14: a worn pack would draw under/through a cape, so
    # occlusion.resolve hides pack_worn whenever the cape slot is occupied --
    # the camp-prop loop must actually honour that, not just compute it.
    def has_pack_worn_material(result):
        layer = result["character"]
        return any(
            abs(layer.materials[b.material_index].base_color[0] - 0.5) < 0.01
            and abs(layer.materials[b.material_index].base_color[1] - 0.45) < 0.01
            and abs(layer.materials[b.material_index].base_color[2] - 0.35) < 0.01
            for b in layer.batches
        )

    bare_assets = _assets({})
    bare_rig = compose.build_rig(bare_assets.body)
    bare_state = compose.appearance_state(_LEVELS, {})
    bare_result = compose.frame_geometry(bare_assets, bare_rig, bare_state, "idle_stand", 0, 180.0, _PROFILE)
    assert has_pack_worn_material(bare_result)  # sanity: pack_worn shows with nothing worn

    caped_assets = _assets({})
    caped_assets.worn["cape"] = _synthetic_cape_doc()
    caped_rig = compose.build_rig(caped_assets.body)
    caped_state = compose.appearance_state(_LEVELS, {"cape": "test_cape"})
    caped_result = compose.frame_geometry(caped_assets, caped_rig, caped_state, "idle_stand", 0, 180.0, _PROFILE)
    assert not has_pack_worn_material(caped_result)


# --------------------------------------------------------------------------
# props_for_frame table
# --------------------------------------------------------------------------


@pytest.mark.parametrize(
    "clip_name,frame,expected",
    [
        ("idle_stand", 0, (True, [])),
        ("walk", 10, (True, [])),
        ("idle_seated", 0, (True, [])),
        ("sit_down", 0, (True, [])),
        ("sit_down", 44, (True, [])),
        ("unpack", 0, (True, [])),
        ("unpack", 39, (True, [])),
        ("unpack", 40, (False, ["pack_ground"])),
        ("unpack", 59, (False, ["pack_ground"])),
        ("idle_unpacked", 0, (False, ["pack_ground"])),
        ("light_fire", 0, (False, ["pack_ground"])),
        ("light_fire", 54, (False, ["pack_ground"])),
        ("light_fire", 55, (False, ["pack_ground", "fire"])),
        ("idle_fire", 0, (False, ["pack_ground", "fire"])),
        ("make_camp", 0, (False, ["pack_ground", "fire"])),
        ("make_camp", 69, (False, ["pack_ground", "fire"])),
        ("make_camp", 70, (False, ["pack_ground", "fire", "bedroll"])),
        ("idle_camped", 0, (False, ["pack_ground", "fire", "bedroll"])),
        ("rise_seated", 0, (True, [])),
        ("rise_seated", 39, (True, [])),
        ("rise_unpacked", 0, (False, ["pack_ground"])),
        ("rise_unpacked", 34, (False, ["pack_ground"])),
        ("rise_unpacked", 35, (True, [])),
        ("rise_fire", 0, (False, ["pack_ground", "fire"])),
        ("rise_fire", 24, (False, ["pack_ground", "fire"])),
        ("rise_fire", 25, (False, ["pack_ground"])),
        ("rise_fire", 55, (True, [])),
        ("rise_camped", 0, (False, ["pack_ground", "fire", "bedroll"])),
        ("rise_camped", 24, (False, ["pack_ground", "fire", "bedroll"])),
        ("rise_camped", 25, (False, ["pack_ground", "fire"])),
        ("rise_camped", 49, (False, ["pack_ground", "fire"])),
        ("rise_camped", 50, (False, ["pack_ground"])),
        ("rise_camped", 79, (False, ["pack_ground"])),
        ("rise_camped", 80, (True, [])),
        ("rise_camped", 99, (True, [])),
    ],
)
def test_props_for_frame_table(clip_name, frame, expected):
    assert compose.props_for_frame(clip_name, frame) == expected


# --------------------------------------------------------------------------
# camp_state_for_clip: same walk that drives props_for_frame
# --------------------------------------------------------------------------


@pytest.mark.parametrize(
    "clip_name,frame,expected_state",
    [
        ("idle_stand", 0, "standing"),
        ("idle_camped", 0, "camped"),
        ("walk", 5, "standing"),
        ("unpack", 0, "seated"),
        ("unpack", 39, "seated"),
        ("unpack", 40, "unpacked"),
        ("rise_camped", 0, "camped"),
        ("rise_camped", 79, "camped"),
        ("rise_camped", 80, "standing"),
        ("rise_camped", 99, "standing"),
    ],
)
def test_camp_state_for_clip(clip_name, frame, expected_state):
    assert compose.camp_state_for_clip(clip_name, frame) == expected_state


def test_weapon_and_shield_hidden_from_seated_onward_via_camp_state_walk():
    # The occlusion threshold ("from seated onward") composed with the walk:
    # rise_camped's state only drops back below "seated" once the walk
    # reaches "seated" itself at frame 80.
    order = [s.id for s in contract.CAMP_STATES]
    seated_ordinal = order.index("seated")
    for frame, expect_hidden in ((0, True), (50, True), (79, True), (80, False), (99, False)):
        state = compose.camp_state_for_clip("rise_camped", frame)
        is_hidden = order.index(state) >= seated_ordinal
        assert is_hidden == expect_hidden, (frame, state)


# --------------------------------------------------------------------------
# Seated hips lower than standing; halo above the head
# --------------------------------------------------------------------------


def test_seated_hips_are_lower_than_standing():
    assets = _assets({})
    rig = compose.build_rig(assets.body)
    state = compose.appearance_state(_LEVELS, {})
    wr_stand, wp_stand = compose.pose_body(assets.clips, "idle_stand", 0, state.mu, state.ml, state.le, state.b, rig.skel)
    wr_seat, wp_seat = compose.pose_body(assets.clips, "idle_seated", 0, state.mu, state.ml, state.le, state.b, rig.skel)
    hips_y_stand = wp_stand[rig.joint_index["hips"]][1]
    hips_y_seat = wp_seat[rig.joint_index["hips"]][1]
    assert hips_y_seat < hips_y_stand


def test_halo_socket_sits_above_the_posed_head_joint():
    # The design's own wording ("y greater than every head-region vertex")
    # does not hold against the committed reference body: measured directly,
    # the head region's own topmost mesh vertex (the scalp) sits at y ~= 1.80
    # while socket_halo -- as §2.6's SOCKETS table places it, 0.12 m above
    # the `head` joint -- only reaches y ~= 1.70. This is a genuine mismatch
    # between the design and the committed asset (reported in the final
    # report), not a bug in the posing math below, which is what this test
    # actually checks: the halo socket sits above its own parent joint by
    # exactly the contract's authored offset, posed.
    assets = _assets({})
    rig = compose.build_rig(assets.body)
    state = compose.appearance_state(_LEVELS, {})
    result = compose.frame_geometry(assets, rig, state, "idle_stand", 0, 180.0, _PROFILE)
    halo_y = result["sockets"]["halo"][1]

    wr, wp = compose.pose_body(assets.clips, "idle_stand", 0, state.mu, state.ml, state.le, state.b, rig.skel)
    head_joint_y = wp[rig.joint_index["head"]][1]
    assert halo_y > head_joint_y

    body_prim = assets.body.primitives[0]
    body_V = compose.skin_primitive(body_prim, state.mu, state.ml, state.le, wr, wp, rig.inv_bind)
    head_ordinal = contract.region_index("head")
    region = np.asarray(body_prim.region)
    head_vertices_y = body_V[region == head_ordinal, 1]
    assert head_vertices_y.size > 0
    # Documents the actual, measured relationship (see the docstring above):
    # the socket sits below the mesh's own topmost point, not above it.
    assert halo_y < head_vertices_y.max()


# --------------------------------------------------------------------------
# depth_bias
# --------------------------------------------------------------------------


def test_depth_bias_moves_toward_the_camera_by_exactly_depth_mm():
    from ironroad_character import render

    camera = render.Camera(yaw_deg=0.0, elevation_deg=0.0, pixels_per_metre=100.0)
    _, _, forward = render.camera_axes(camera.yaw_deg, camera.elevation_deg)
    V = np.array([[0.0, 0.0, 0.0], [1.0, 2.0, 3.0]], dtype=np.float64)
    biased = compose.depth_bias(V, 9.0, camera)
    expected_delta = np.broadcast_to(-0.009 * forward[None, :], V.shape)
    np.testing.assert_allclose(biased - V, expected_delta)


def test_depth_bias_zero_is_a_no_op():
    from ironroad_character import render

    camera = render.Camera(yaw_deg=30.0, elevation_deg=15.0, pixels_per_metre=64.0)
    V = np.array([[1.0, 2.0, 3.0]], dtype=np.float64)
    np.testing.assert_array_equal(compose.depth_bias(V, 0.0, camera), V)


# --------------------------------------------------------------------------
# Skin speckle: deterministic, scales with weathering
# --------------------------------------------------------------------------


def _degenerate_triangles(centroids: np.ndarray):
    """`(V, F)` of degenerate (all-three-vertices-equal) triangles, one per row of `centroids`:
    valid input for `_speckle_mask`, which only ever reads each triangle's centroid."""
    V = np.repeat(centroids, 3, axis=0)
    F = np.arange(V.shape[0]).reshape(-1, 3)
    return V, F


def test_speckle_mask_fraction_scales_with_weathering_and_is_deterministic():
    # 1200 centroids spread over roughly the body's own coordinate range
    # (RENDER_VOLUME is +/-1.2 m), landing in many distinct 4 cm cells.
    t = np.linspace(-1.0, 1.0, 1200)
    centroids = np.stack([t, 0.6 * np.sin(7.0 * t), 0.9 * np.cos(5.0 * t)], axis=1)
    V, F = _degenerate_triangles(centroids)

    frac_0 = compose._speckle_mask(V, F, 0.0).mean()
    frac_half = compose._speckle_mask(V, F, 0.5).mean()
    frac_1 = compose._speckle_mask(V, F, 1.0).mean()
    assert frac_0 == 0.0
    assert frac_1 == 1.0
    assert 0.30 < frac_half < 0.70

    again = compose._speckle_mask(V, F, 0.5)
    np.testing.assert_array_equal(again, compose._speckle_mask(V, F, 0.5))


def test_speckle_mask_agrees_for_two_triangles_in_the_same_cell():
    # Both centroids floor to cell (0, 0, 0) at the 4 cm grid (0.01 and 0.02
    # are both in [0, 0.04)): a coherent, position-based hash must give them
    # the same decision. A per-triangle-index hash (the earlier, wrong
    # implementation) would not: these are triangles 0 and 1, adjacent
    # indices, but that must not be why they agree here.
    centroids = np.array([[0.01, 0.01, 0.01], [0.02, 0.02, 0.02]])
    V, F = _degenerate_triangles(centroids)
    mask = compose._speckle_mask(V, F, 0.5)
    assert mask[0] == mask[1]

    # The decision is derived from position, not from a triangle's index in
    # F: reversing the order of two far-apart triangles must swap which
    # index holds which decision, not change either triangle's own outcome.
    far_centroids = np.array([[0.01, 0.01, 0.01], [5.0, -3.0, 2.0]])
    V2, F2 = _degenerate_triangles(far_centroids)
    mask2 = compose._speckle_mask(V2, F2, 0.5)
    V3, F3 = _degenerate_triangles(far_centroids[::-1])
    mask3 = compose._speckle_mask(V3, F3, 0.5)
    assert mask2[0] == mask3[1]
    assert mask2[1] == mask3[0]


# --------------------------------------------------------------------------
# Skin material definition = le (§3.7)
# --------------------------------------------------------------------------


def test_body_skin_material_definition_equals_le():
    for le in (0.0, 0.37, 1.0):
        skin, speckle = compose._body_skin_materials(0.5, le)
        assert skin.definition == le
        assert speckle.definition == le


# --------------------------------------------------------------------------
# Speed: the bake's own normals are the package's, bit for bit
# --------------------------------------------------------------------------


def test_normals_are_the_character_packages_own():
    prim = gltf.read_glb(BODY_PATH).primitives[0]
    V, F = np.asarray(prim.positions, dtype=np.float64), np.asarray(prim.indices, dtype=np.int64)
    np.testing.assert_array_equal(compose._normals(V, F), geometry.vertex_normals(V, F))
