"""Executable seam proof and adversarial cases, outside the hashed package."""
from __future__ import annotations

from copy import deepcopy
import json
from pathlib import Path
import subprocess
import sys

import numpy as np
import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools/character"))
sys.path.insert(0, str(ROOT / "tools/character/scripts"))

from ironroad_character import body, contract, geometry, gltf, mathutil, morph, skinning
from source_uv_topology import (
    SeamEquivalenceError, area_weighted_render_normals, prove_uv_split, split_uv_corners,
)


def _physical() -> gltf.Primitive:
    # Unequal face areas make an unweighted average observably incorrect.
    points = np.array([[0., 0., 0.], [1., 0., 0.], [0., 2., 0.], [0., 0., 3.]])
    faces = np.array([[0, 2, 1], [0, 1, 3], [0, 3, 2], [1, 2, 3]], dtype=np.int64)
    return gltf.Primitive(
        name="physical", positions=points, indices=faces,
        # Analytic area-weighted normals, independent of the implementation.
        normals=np.array([[-6 / 7, -3 / 7, -2 / 7], [1., 0., 0.], [0., 1., 0.], [0., 0., 1.]]),
        joints=np.tile([1, 2, 0, 0], (4, 1)),
        weights=np.array([[.75, .25, 0, 0], [1., 0, 0, 0], [.5, .5, 0, 0], [.25, .75, 0, 0]]),
        region=np.full(4, contract.region_index("pelvis"), dtype=np.uint8),
        targets={
            "ir_mass_upper": points * [.1, 0, .2],
            "ir_mass_lower": points * [.2, 0, .1],
            "ir_lean": points * [.01, 0, -.01],
            "ir_mass_upper_x_lean": points * [.02, 0, .01],
            "ir_mass_lower_x_lean": points * [.01, 0, .02],
            "ir_mass_upper_h": points * [.04, 0, .07],
            "ir_mass_lower_h": points * [.07, 0, .04],
            "src_corner_upper_lean": points * [.13, 0, .2],
            "src_corner_lower_lean": points * [.22, 0, .11],
            "artist_expression": points * [.001, 0, .001],
        },
        material="skin", extras={"authoring_note": {"stage": 2}},
    )


def _split(physical: gltf.Primitive | None = None):
    """Hand-written split of one tetrahedron face; does not use the builder."""
    physical = _physical() if physical is None else physical
    ids = np.r_[np.arange(4), physical.indices[-1]].astype(np.int64)
    render = deepcopy(physical)
    for name in ("positions", "normals", "joints", "weights", "region"):
        values = getattr(physical, name)
        setattr(render, name, None if values is None else values[ids].copy())
    render.targets = {name: delta[ids].copy() for name, delta in physical.targets.items()}
    render.indices[-1] = [4, 5, 6]
    render.texcoords = np.array([
        [.125, .125], [.375, .125], [.125, .375], [.375, .375],
        [.875, .625], [.625, .875], [.875, .875],
    ])
    return physical, render, ids


def _identity(physical: gltf.Primitive):
    render = deepcopy(physical)
    render.texcoords = np.zeros((len(physical.positions), 2))
    return physical, render, np.arange(len(physical.positions))


def test_minimal_split_preserves_every_triangle_but_raw_indices_remain_open():
    physical, render, ids = _split()
    assert geometry.is_closed_manifold(physical.positions, physical.indices) == (True, "ok")
    ok, reason = geometry.is_closed_manifold(render.positions, render.indices)
    assert not ok and "shared by 1 triangle(s)" in reason
    np.testing.assert_array_equal(render.positions[render.indices], physical.positions[physical.indices])
    assert geometry.signed_volume(physical.positions, physical.indices) == geometry.signed_volume(render.positions, render.indices)
    proof = prove_uv_split(physical, render, ids)
    assert (proof.physical_vertices, proof.render_vertices, proof.triangles) == (4, 7, 4)
    assert (proof.seam_groups, proof.duplicate_vertices, proof.raw_index_manifold) == (3, 3, False)
    for physical_id in (1, 2, 3):
        mates = np.flatnonzero(ids == physical_id)
        assert len(np.unique(render.texcoords[mates], axis=0)) == 2


def test_corner_split_is_deterministic_and_does_not_average_or_mutate():
    physical, manual, ids = _split()
    before = deepcopy(physical)
    corner_uv = manual.texcoords[manual.indices]
    render, mapping = split_uv_corners(physical, corner_uv)
    repeated, repeated_mapping = split_uv_corners(physical, corner_uv)
    np.testing.assert_array_equal(render.texcoords[render.indices], corner_uv)
    np.testing.assert_array_equal(mapping[render.indices], physical.indices)
    np.testing.assert_array_equal(mapping, repeated_mapping)
    np.testing.assert_array_equal(render.indices, repeated.indices)
    np.testing.assert_array_equal(render.texcoords, repeated.texcoords)
    assert prove_uv_split(physical, render, mapping).duplicate_vertices == 3
    render.positions[0] += 1
    render.targets["ir_mass_upper"][0] += 1
    render.extras["authoring_note"]["stage"] = 99
    np.testing.assert_array_equal(physical.positions, before.positions)
    np.testing.assert_array_equal(physical.targets["ir_mass_upper"], before.targets["ir_mass_upper"])
    assert physical.extras == before.extras


def test_continuous_uvs_need_no_render_vertex_duplicates():
    physical = _physical()
    vertex_uv = np.array([[.1, .1], [.3, .1], [.1, .3], [.3, .3]])
    render, ids = split_uv_corners(physical, vertex_uv[physical.indices])
    proof = prove_uv_split(physical, render, ids)
    assert proof.duplicate_vertices == 0 and proof.raw_index_manifold


@pytest.mark.parametrize("distance", [1e-9, 4e-5, .001])
def test_real_crack_is_rejected_even_if_build_quantisation_would_hide_it(distance):
    physical, render, ids = _split()
    render.positions[4, 0] += distance
    if distance < contract.QUANTUM_M / 2:
        np.testing.assert_array_equal(
            mathutil.quantize(render.positions[4], contract.QUANTUM_M),
            mathutil.quantize(physical.positions[ids[4]], contract.QUANTUM_M),
        )
    with pytest.raises(SeamEquivalenceError, match="real crack or moved surface"):
        prove_uv_split(physical, render, ids)


def test_moving_all_mates_together_still_cannot_change_the_reference_surface():
    physical, render, ids = _split()
    render.positions[ids == 1, 0] += .01
    with pytest.raises(SeamEquivalenceError, match="positions differ"):
        prove_uv_split(physical, render, ids)


@pytest.mark.parametrize("mapping", [
    None, [0, 1, 2, 3, 1, 2], [[0, 1, 2, 3, 1, 2, 3]],
    [0., 1., 2., 3., 1., 2., 3.], [False] * 7,
    [0, 1, 2, 3, -1, 2, 3], [0, 1, 2, 3, 4, 2, 3],
    [0, 1, 2, 0, 1, 2, 0], [0, 1, 2, 3, 2, 1, 3],
])
def test_malformed_or_forged_map_is_rejected(mapping):
    physical, render, _ = _split()
    with pytest.raises(SeamEquivalenceError, match="render_to_physical|mapped render faces"):
        prove_uv_split(physical, render, mapping)


@pytest.mark.parametrize("change", ["missing", "duplicate", "reverse", "reorder", "corner_rotation"])
def test_triangle_correspondence_cannot_drop_add_flip_or_rebind_faces(change):
    physical, render, ids = _split()
    if change == "missing":
        render.indices = render.indices[1:]
    elif change == "duplicate":
        render.indices = np.vstack([render.indices, render.indices[0]])
    elif change == "reverse":
        render.indices[0] = render.indices[0, ::-1]
    elif change == "reorder":
        render.indices = render.indices[::-1]
    else:
        render.indices[0] = np.roll(render.indices[0], 1)
    with pytest.raises(SeamEquivalenceError, match="mapped render faces"):
        prove_uv_split(physical, render, ids)


@pytest.mark.parametrize("attribute", ["normals", "joints", "weights", "region"])
def test_seam_mates_must_copy_attributes_exactly(attribute):
    physical, render, ids = _split()
    if attribute == "normals":
        render.normals[4, 1] += 1e-10  # Even inside the normal encoding tolerance.
    elif attribute == "joints":
        render.joints[4, 0] = 3
    elif attribute == "weights":
        render.weights[5, :2] += [1e-7, -1e-7]
    else:
        render.region[4] = contract.region_index("torso_lower")
    with pytest.raises(SeamEquivalenceError, match=f"render {attribute} differs"):
        prove_uv_split(physical, render, ids)


@pytest.mark.parametrize("target", list(_physical().targets))
def test_every_growth_corner_optional_and_artist_target_is_checked(target):
    physical, render, ids = _split()
    render.targets[target][4, 0] += 1e-9
    with pytest.raises(SeamEquivalenceError, match=f"target:{target} differs"):
        prove_uv_split(physical, render, ids)


@pytest.mark.parametrize("change", ["missing_target", "extra_target", "missing_region", "missing_normal"])
def test_missing_or_extra_attribute_data_is_rejected(change):
    physical, render, ids = _split()
    if change == "missing_target":
        del render.targets["src_corner_upper_lean"]
    elif change == "extra_target":
        render.targets["unknown"] = np.zeros_like(render.positions)
    elif change == "missing_region":
        render.region = None
    else:
        render.normals = None
    with pytest.raises(SeamEquivalenceError, match="attribute/target names|normals"):
        prove_uv_split(physical, render, ids)


def test_derived_regions_are_allowed_when_both_primitives_omit_the_attribute():
    physical, render, ids = _split()
    physical.region = render.region = None
    assert prove_uv_split(physical, render, ids).seam_groups == 3


@pytest.mark.parametrize("attribute", ["positions", "normals", "weights", "texcoords", "target"])
@pytest.mark.parametrize("value", [np.nan, np.inf])
def test_nonfinite_attributes_cannot_bypass_comparisons(attribute, value):
    physical, render, ids = _split()
    if attribute == "target":
        render.targets["ir_lean"][4, 0] = value
    else:
        getattr(render, attribute)[4, 0] = value
    with pytest.raises(SeamEquivalenceError):
        prove_uv_split(physical, render, ids)


@pytest.mark.parametrize("uv", [None, np.zeros((7, 3)), np.full((7, 2), -.01), np.full((7, 2), 1.01)])
def test_uvs_must_be_present_finite_and_in_the_body_tile(uv):
    physical, render, ids = _split()
    render.texcoords = uv
    with pytest.raises(SeamEquivalenceError, match="texcoords"):
        prove_uv_split(physical, render, ids)


def test_redundant_duplicates_cannot_be_presented_as_uv_seams():
    physical, render, ids = _split()
    render.texcoords[4] = render.texcoords[1]
    with pytest.raises(SeamEquivalenceError, match="same physical ID and UV"):
        prove_uv_split(physical, render, ids)


def test_coincident_duplicate_render_shell_cannot_be_welded_onto_one_reference():
    physical, render, ids = _split()
    count = len(render.positions)
    for name in ("positions", "normals", "joints", "weights", "region", "texcoords"):
        values = getattr(render, name)
        setattr(render, name, np.concatenate([values, values]))
    render.targets = {name: np.concatenate([delta, delta]) for name, delta in render.targets.items()}
    render.indices = np.vstack([render.indices, render.indices + count])
    with pytest.raises(SeamEquivalenceError, match="mapped render faces"):
        prove_uv_split(physical, render, np.r_[ids, ids])


@pytest.mark.parametrize("offset", [0., 1e-5, 1.])
def test_disconnected_physical_surfaces_are_rejected_at_any_separation(offset):
    physical = _physical()
    physical.positions = np.vstack([physical.positions, physical.positions + offset])
    physical.indices = np.vstack([physical.indices, physical.indices + 4])
    with pytest.raises(SeamEquivalenceError, match="2 connected components"):
        prove_uv_split(*_identity(physical))


def test_vertex_pinched_between_disjoint_face_fans_is_not_a_manifold():
    # Identify opposite, non-neighbouring vertices of an icosahedron. All raw
    # edges still have two opposite incident faces, but the vertex link splits.
    phi = (1 + np.sqrt(5)) / 2
    positions = np.array([
        [-1, phi, 0], [1, phi, 0], [-1, -phi, 0], [1, -phi, 0],
        [0, -1, phi], [0, 1, phi], [0, -1, -phi], [0, 1, -phi],
        [phi, 0, -1], [phi, 0, 1], [-phi, 0, -1], [-phi, 0, 1],
    ])
    faces = np.array([
        [0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11],
        [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
        [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
        [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1],
    ])
    faces[faces == 3] = 0
    faces[faces > 3] -= 1
    positions = np.delete(positions, 3, axis=0)
    physical = gltf.Primitive(name="pinched", positions=positions, indices=faces)
    assert geometry.is_closed_manifold(positions, faces) == (True, "ok")
    with pytest.raises(SeamEquivalenceError, match="disconnected face fans"):
        prove_uv_split(*_identity(physical))


@pytest.mark.parametrize("change", ["hole", "inward", "quantised_degenerate", "unused_vertex"])
def test_reference_itself_must_pass_physical_topology_checks(change):
    physical = _physical()
    if change == "hole":
        physical.indices = physical.indices[:-1]
    elif change == "inward":
        physical.indices = physical.indices[:, ::-1]
    elif change == "quantised_degenerate":
        physical.positions[1] = [.00004, 0, 0]
    else:
        physical.positions = np.vstack([physical.positions, [5, 5, 5]])
    with pytest.raises(SeamEquivalenceError, match="physical"):
        prove_uv_split(*_identity(physical))


def test_area_weighted_physical_normals_are_not_per_chart_or_unweighted_normals():
    physical, render, ids = _split()
    normals = area_weighted_render_normals(physical.positions, physical.indices, ids)
    np.testing.assert_allclose(normals, physical.normals[ids], rtol=0, atol=1e-15)
    assert not np.allclose(normals, geometry.vertex_normals(render.positions, render.indices))
    unit_faces = geometry.face_normals(physical.positions, physical.indices)
    unweighted_at_zero = unit_faces[:3].sum(axis=0)
    unweighted_at_zero /= np.linalg.norm(unweighted_at_zero)
    assert not np.allclose(normals[0], unweighted_at_zero)


@pytest.mark.parametrize("normal_style", ["arbitrary_shared", "raw_render_fans"])
def test_identical_but_arbitrary_normals_and_separate_chart_normals_are_rejected(normal_style):
    physical, render, ids = _split()
    if normal_style == "arbitrary_shared":
        physical.normals[:] = [0, 0, 1]
        render.normals[:] = [0, 0, 1]
    else:
        render.normals = geometry.vertex_normals(render.positions, render.indices)
    with pytest.raises(SeamEquivalenceError, match="normals"):
        prove_uv_split(physical, render, ids)


def test_normal_faces_are_measured_after_contract_quantisation():
    physical, _, ids = _split()
    physical.positions[1, 1] += .00004
    expected = physical.normals[ids]
    result = area_weighted_render_normals(physical.positions, physical.indices, ids)
    np.testing.assert_allclose(result, expected, rtol=0, atol=1e-15)
    assert not np.allclose(geometry.vertex_normals(physical.positions, physical.indices)[ids], result, rtol=0, atol=1e-7)


@pytest.mark.parametrize("decode_unit_length", [False, True])
def test_contract_quantised_normal_encoding_remains_area_weighted(decode_unit_length):
    physical, render, ids = _split()
    encoded = mathutil.quantize(physical.normals, contract.QUANTUM_M).astype(np.float32).astype(np.float64)
    if decode_unit_length:
        encoded /= np.linalg.norm(encoded, axis=1, keepdims=True)
    physical.normals = encoded
    render.normals = encoded[ids]
    assert prove_uv_split(physical, render, ids).seam_groups == 3


def test_all_27_growth_states_and_nontrivial_skinning_keep_every_mate_identical():
    physical, render, ids = _split()
    prove_uv_split(physical, render, ids)
    skeleton = body._skeleton()
    rotations = np.tile(mathutil.q_identity(), (len(contract.JOINTS), 1))
    rotations[1] = [np.sin(.15), 0, 0, np.cos(.15)]
    rotations[2] = [0, np.sin(-.22), 0, np.cos(-.22)]
    world_rotations, world_positions = skinning.forward_kinematics(skeleton, rotations)
    inverse_bind = skinning.inverse_bind(skeleton)
    for channels in morph.GRID27:
        grown = morph.evaluate(physical, *channels)
        render_grown = morph.evaluate(render, *channels)
        np.testing.assert_array_equal(render_grown, grown[ids])
        posed = skinning.linear_blend(grown, physical.joints, physical.weights, world_rotations, world_positions, inverse_bind)
        render_posed = skinning.linear_blend(render_grown, render.joints, render.weights, world_rotations, world_positions, inverse_bind)
        np.testing.assert_array_equal(render_posed, posed[ids])
        for state in (grown, posed):
            normals = area_weighted_render_normals(state, physical.indices, ids)
            for physical_id in (1, 2, 3):
                mates = np.flatnonzero(ids == physical_id)
                np.testing.assert_array_equal(normals[mates[0]], normals[mates[1]])


def _document(primitive):
    return gltf.Document(
        primitives=[primitive], skeleton=body._skeleton(), sockets=[], clips=[], extras={},
        materials={"skin": {"baseColorFactor": [1, 1, 1, 1]}},
    )


def test_existing_codec_preserves_split_attributes_uvs_and_explicit_experimental_metadata(tmp_path):
    physical, render, ids = _split()
    render.extras["uv_topology_proof"] = {"schema": 1, "render_to_physical": ids.tolist()}
    paths = [tmp_path / "physical.glb", tmp_path / "render.glb"]
    for primitive, path in zip((physical, render), paths, strict=True):
        gltf.write_glb(_document(primitive), path)
    physical_back, render_back = [gltf.read_glb(path).primitives[0] for path in paths]
    map_back = render_back.extras["uv_topology_proof"]["render_to_physical"]
    np.testing.assert_array_equal(render_back.texcoords, render.texcoords)
    assert prove_uv_split(physical_back, render_back, map_back).duplicate_vertices == 3


def test_current_sculpted_loader_still_loses_physical_normals_and_mapping():
    physical = _physical()
    physical.targets = {name: np.zeros_like(physical.positions) for name in body._SCULPTED_REQUIRED_TARGETS}
    physical, render, ids = _split(physical)
    render.extras["uv_topology_proof"] = {"schema": 1, "render_to_physical": ids.tolist()}
    prove_uv_split(physical, render, ids)
    source = _document(render)
    assert body._load_sculpted_source(source)[0] is render
    built_physical = body.sculpted_body({"source": _document(physical)}).primitives[0]
    built_render = body.sculpted_body({"source": source}).primitives[0]
    np.testing.assert_array_equal(built_render.texcoords, render.texcoords)
    np.testing.assert_array_equal(built_render.indices, render.indices)
    assert "uv_topology_proof" not in built_render.extras
    assert not geometry.is_closed_manifold(built_render.positions, built_render.indices)[0]
    with pytest.raises(SeamEquivalenceError, match="render normals differs"):
        prove_uv_split(built_physical, built_render, ids)


def test_command_runs_an_explicitly_isolated_proof():
    result = subprocess.run(
        [sys.executable, str(ROOT / "tools/character/scripts/source_uv_topology.py"), "--self-test"],
        cwd=ROOT, capture_output=True, text=True, check=True, timeout=30,
    )
    report = json.loads(result.stdout)
    assert report["physical_manifold"] and report["triangle_positions_unchanged"]
    assert report["raw_index_manifold"] is False
    assert report["duplicate_vertices"] == 3
    assert "crack" in report["sub_quantum_crack_rejected"]
    assert "production integration and atlas remain open" in report["scope"]
