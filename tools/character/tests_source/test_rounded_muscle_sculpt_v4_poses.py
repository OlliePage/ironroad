"""Independent v4 rounded-source geometry, preservation and contour evidence.

The historical v3 source and pose-test file are immutable references. Select a
held v4 with IRONROAD_ROUNDED_MUSCLE_SCULPT_SOURCE; an absent default explicitly
skips. Artist samples use actual raw exported deltas before canonical skinning,
with all legacy controls zero and bearing one. The optional legacy grid uses
the unchanged production importer (including quantisation, masks and derived
correctives); enable it with IRONROAD_ROUNDED_MUSCLE_LEGACY27=1.

Neither domain is independent production mixed-growth acceptance. Dihedral,
volume and extent comparisons are measurements, not arbitrary art-pass gates.
No source, old test, contract, exemption, production gate or built asset changes.

Explicit source-design correction after rejected early 366936f8: local tissue
Y redistribution is allowed in Basis and Q/H/G within the agreed v3-reference
domain. Stature, skeleton/limb lengths, crown, sole, protected extremities and
outside-domain geometry remain fixed. Every-vertex Y identity was stronger
than that design requirement; no surface or intersection gate is relaxed.

Comparison-scope correction: T-KEY-06 / section 3.4.7 compares a morphed
channel sample with its own current rest Basis, not two authored source
versions. Old-v3-to-new-Basis normal/edge differences remain explicit asset
diagnostics. Actual new surfaces retain the same absolute edge/area,
volume, render-volume, growth, and intersection checks.
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
import os
from pathlib import Path
import sys

import numpy as np
import pytest

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tools/character"))

from ironroad_character import body, contract, geometry, gltf, morph
from tests import test_body_build as legacy_gates

V3_QA = REPO / "tools/character/tests_source/test_lower_muscle_sculpt_poses.py"
V3_QA_SHA256 = "88b410dda0cf09a5f7c766d6dda97018009223e54ec425955d459e46d06638e1"
_spec = importlib.util.spec_from_file_location("rounded_v4_frozen_geometry_checks", V3_QA)
v3qa = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(v3qa)

V3_SOURCE = REPO / "design/authoring/2026-09-09-lower-muscles-v3/muscles.source.glb"
V3_SHA256 = "a4a8287061b0ee996cee669479824870ee0204cef0e9a54ae6ca30149596e5b9"
SOURCE = REPO / "design/authoring/2026-09-09-rounded-muscles-v4/muscles.source.glb"
AUTHOR = "tools/character/blender/lower_muscle_sculpt_v4.py"
SKILLS, ARTIST_KEYS = v3qa.SKILLS, v3qa.ARTIST_KEYS
PROFILES, POSES = v3qa.PROFILES, v3qa.POSES
MID_PROFILES = {
    "quads_half": (.5, 0., 0., 0.),
    "hamstrings_half": (0., .5, 0., 0.),
    "glutes_half": (0., 0., .5, 0.),
    "ensemble_half": (.5, .5, .5, 1.),
    "ensemble_three_quarters": (.75, .75, .75, 1.),
}
RUN_LEGACY27 = os.environ.get("IRONROAD_ROUNDED_MUSCLE_LEGACY27") == "1"


def _sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


@pytest.fixture(scope="module")
def held():
    configured = os.environ.get("IRONROAD_ROUNDED_MUSCLE_SCULPT_SOURCE")
    source = Path(configured) if configured else SOURCE
    if not source.is_file() and not configured:
        pytest.skip("Rounded v4 source not generated; no v4 geometry pass claimed")
    paths = {"source": source, "v3_reference": V3_SOURCE,
             "clips": Path(os.environ.get("IRONROAD_LOCOMOTION_SOURCE", str(
                 REPO / "assets/character/sources/locomotion.source.glb"))),
             "frozen_v3_checks": V3_QA, "qa_checks": Path(__file__).resolve(),
             "author_script": REPO / AUTHOR}
    for path in paths.values():
        assert path.is_file(), path
    digests = {name: _sha256(path) for name, path in paths.items()}
    assert digests["v3_reference"] == V3_SHA256, "Historical v3 source changed"
    assert digests["frozen_v3_checks"] == V3_QA_SHA256, "Historical v3 QA changed"
    documents = {name: gltf.read_glb(paths[name]) for name in ("source", "v3_reference", "clips")}
    authoring = v3qa._authoring(documents["source"])
    assert authoring["script"] == AUTHOR
    assert authoring["anatomical_sculpt_version"] == 4
    assert authoring["stage"] == 2
    assert all(authoring[flag] is False for flag in ("art_approved", "in_game", "production_schema"))
    yield {**documents, "paths": paths, "sha256": digests}
    assert {name: _sha256(path) for name, path in paths.items()} == digests, (
        "Held source/reference/author/test changed during the matrix; combined result is invalid")


def _context(held, clip_name, frame):
    return {"sha256": held["sha256"], "clip": clip_name, "frame": frame,
            "bearing": 1 if clip_name != "rest" else None,
            "legacy_geometry_weights": [0, 0, 0],
            "full_production_conformance": False, "anatomical_art_approved": False}


def basis_edit_domain(reference):
    """Author/root-negotiated POSITION scope, evaluated on immutable v3."""
    return ((reference[:, 1] > .515) & (reference[:, 1] < 1.115)
            & (np.abs(reference[:, 0]) < .23))


def decoded_area_weighted_normals(positions, faces):
    # Match exact float32 glTF storage then the unchanged reader's unit
    # renormalisation; this equals the historical v3 normals byte-for-value.
    normals = geometry.vertex_normals(positions, faces).astype(np.float32).astype(np.float64)
    lengths = np.linalg.norm(normals, axis=1, keepdims=True)
    return normals / np.where(lengths == 0, 1., lengths)


def interior_edges(faces):
    """Stable edge/incident-face correspondence; permits open analytic fixtures."""
    faces = np.asarray(faces, dtype=np.int64)
    edges = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])
    edges.sort(axis=1)
    owners = np.tile(np.arange(len(faces)), 3)
    order = np.lexsort((edges[:, 1], edges[:, 0]))
    edges, owners = edges[order], owners[order]
    unique, starts, counts = np.unique(edges, axis=0, return_index=True, return_counts=True)
    paired = counts == 2
    starts = starts[paired]
    return unique[paired], np.column_stack([owners[starts], owners[starts + 1]])


def dihedral_angles(positions, faces, incident_faces):
    normals = geometry.face_normals(positions, faces)
    dots = np.einsum("ij,ij->i", normals[incident_faces[:, 0]], normals[incident_faces[:, 1]])
    return np.arccos(np.clip(dots, -1., 1.))


def contour_patches(reference, edges):
    """Identical reference-space edge sets for every version and growth state."""
    mids = reference[edges].mean(axis=1)
    x, y, z = mids.T
    ax = np.abs(x)
    return {
        "posterior_hip": ((ax > .035) & (ax < .23) & (y > .84) & (y < 1.115) & (z < -.015)),
        "posterior_thigh": ((ax > .03) & (ax < .21) & (y > .56) & (y < .91) & (z < -.025)),
        "lateral_hip": ((ax > .12) & (ax < .23) & (y > .87) & (y < 1.115)
                        & (z > -.075) & (z < .09)),
        # Pinch/seam locations identified during the oval1 visual review.
        # Freeze these reference-space edge sets before further iteration;
        # they add comparative evidence, not a new art-pass threshold.
        "targeted_under_glute": ((ax > .015) & (ax < .20) & (y > .76) & (y < .94) & (z < -.015)),
        "targeted_upper_outer_hip": ((ax > .10) & (ax < .24) & (y > .99) & (y < 1.12) & (z < .07)),
    }


def contour_stats(positions, faces, edges, adjacent, mask):
    indices = np.flatnonzero(mask)
    assert len(indices), "Empty fixed contour patch"
    angles = dihedral_angles(positions, faces, adjacent)[indices]
    lengths = np.linalg.norm(positions[edges[indices, 1]] - positions[edges[indices, 0]], axis=1)
    degrees = np.degrees(angles)
    order = np.argsort(-angles, kind="stable")[:8]
    return {
        "edges": len(indices), "angle_percentiles_deg": dict(zip(
            ("50", "90", "95", "99", "100"), np.percentile(degrees, (50, 90, 95, 99, 100)).tolist())),
        "edge_length_weighted_mean_angle_deg": float(np.average(degrees, weights=lengths)),
        "hinge_angle_length_sum_m_rad": float(np.dot(angles, lengths)),
        "sharpest": [{"vertices": edges[indices[j]].tolist(),
                      "triangles": adjacent[indices[j]].tolist(),
                      "midpoint_m": positions[edges[indices[j]]].mean(axis=0).tolist(),
                      "angle_deg": float(degrees[j])} for j in order],
    }


def single_case_intersection_cache(kernel):
    """Reuse identical exact results for the original gate and rich diagnostics.

This does not filter/reorder/recalculate the kernel result. A changed input
is an error, not a cache hit: one test case may only compare one exact mesh.
"""
    snapshot = None

    def cached(positions, faces):
        nonlocal snapshot
        if snapshot is None:
            result = kernel(positions, faces)
            snapshot = (positions.copy(), faces.copy(), result)
        else:
            assert np.array_equal(positions, snapshot[0]) and np.array_equal(faces, snapshot[1]), (
                "Attempted to reuse intersection results for a different mesh")
        return snapshot[2]
    return cached


def basis_health_and_version_difference(current, previous, faces, regions):
    """Keep actual surface health separate from historical asset differences.

    There is no runtime interpolation from the old v3 Basis to the new Basis.
    Using T-KEY-06's relative growth limits between versions would silently
    add an inter-vertex preservation rule not required by sections 3.4.7/3.5.
    This does not change the existing raw-artist or imported-legacy gates.
    """
    actual = v3qa.surface_report(current, current, faces, regions)
    difference = v3qa.surface_report(current, previous, faces, regions)
    difference["diagnostic_violations"] = difference.pop("violations")
    difference["is_runtime_growth_gate"] = False
    difference["reference"] = "historical v3 zero in the identical pose"
    edges, _ = interior_edges(faces)
    old_lengths = np.linalg.norm(previous[edges[:, 1]] - previous[edges[:, 0]], axis=1)
    new_lengths = np.linalg.norm(current[edges[:, 1]] - current[edges[:, 0]], axis=1)
    ratios = new_lengths / old_lengths
    flagged = np.flatnonzero((ratios < .25) | (ratios > 4.))
    tri = current[faces]
    areas = .5 * np.linalg.norm(np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]), axis=1)
    actual["minimum_absolute_edge_m"] = float(new_lengths.min())
    actual["minimum_absolute_triangle_area_m2"] = float(areas.min())
    difference["edges_outside_historical_growth_ratio"] = [
        {"vertices": edges[i].tolist(), "old_length_m": float(old_lengths[i]),
         "new_length_m": float(new_lengths[i]), "ratio": float(ratios[i]),
         "old_endpoints_m": previous[edges[i]].tolist(),
         "new_endpoints_m": current[edges[i]].tolist()}
        for i in flagged]
    return actual, difference


def test_source_version_differences_do_not_redefine_actual_geometry_gates():
    # Analytic closed tetrahedron: a different, smaller authored mesh is not
    # itself a runtime growth state. Its 8 mm edges remain geometrically valid.
    origin = np.array([0., .5, 0.])
    previous = origin + np.array([[0., 0., 0.], [.04, 0., 0.], [0., .04, 0.], [0., 0., .04]])
    faces = np.array([[0, 2, 1], [0, 1, 3], [0, 3, 2], [1, 2, 3]])
    regions = np.zeros(4, dtype=np.int64)
    current = origin + .2 * (previous - origin)
    actual, difference = basis_health_and_version_difference(current, previous, faces, regions)
    assert not actual["violations"]
    assert difference["diagnostic_violations"] == ["growth_edge_stretch_outside_0.25_to_4"]
    assert difference["is_runtime_growth_gate"] is False
    assert len(difference["edges_outside_historical_growth_ratio"]) == 6
    # The SAME scale change remains a failure when it really is a growth
    # sample relative to its current Basis. No runtime threshold is relaxed.
    grown = origin + .2 * (current - origin)
    assert "growth_edge_stretch_outside_0.25_to_4" in v3qa.surface_report(
        grown, current, faces, regions)["violations"]
    # Nor can a sub-mm new Basis escape the unchanged absolute thresholds.
    tiny = origin + .01 * (current - origin)
    actual, _ = basis_health_and_version_difference(tiny, previous, faces, regions)
    assert "degenerate_faces" in actual["violations"]


def test_single_case_cache_reuses_exact_results_and_rejects_changed_geometry():
    calls = []
    answer = (np.zeros((0, 2), dtype=np.int64), np.zeros((0, 3)), np.zeros(0))

    def kernel(positions, faces):
        calls.append((positions.copy(), faces.copy()))
        return answer

    cached = single_case_intersection_cache(kernel)
    positions, faces = np.eye(3), np.array([[0, 1, 2]])
    assert cached(positions, faces) is answer
    assert cached(positions.copy(), faces.copy()) is answer
    assert len(calls) == 1
    with pytest.raises(AssertionError, match="different mesh"):
        cached(positions + 1, faces)
    with pytest.raises(AssertionError, match="different mesh"):
        cached(positions, faces[:, ::-1])


def test_dihedral_measurement_on_flat_and_right_angle_fixtures():
    faces = np.array([[0, 1, 2], [1, 0, 3]])
    edges, adjacent = interior_edges(faces)
    assert edges.tolist() == [[0, 1]]
    flat = np.array([[0., 0., 0.], [1., 0., 0.], [0., 1., 0.], [0., -1., 0.]])
    folded = flat.copy()
    folded[3] = [0., 0., 1.]
    assert dihedral_angles(flat, faces, adjacent)[0] == 0.
    assert dihedral_angles(folded, faces, adjacent)[0] == np.pi / 2
    overlapped = flat.copy()
    overlapped[3] = flat[2]
    assert dihedral_angles(overlapped, faces, adjacent)[0] == np.pi
    rotated_scaled = 3 * folded[:, [2, 0, 1]] + [7., 11., 13.]
    assert np.array_equal(dihedral_angles(folded, faces, adjacent),
                          dihedral_angles(rotated_scaled, faces, adjacent))


def test_preserved_topology_skin_rig_material_and_legacy_deltas(held):
    doc, old, clips = held["source"], held["v3_reference"], held["clips"]
    assert len(doc.primitives) == len(old.primitives) == 1
    p, previous = doc.primitives[0], old.primitives[0]
    assert set(p.targets) == v3qa.LEGACY_KEYS | set(ARTIST_KEYS)
    actual_key_hashes = v3qa._authoring(doc)["actual_blender_key_positions_sha256"]
    assert set(actual_key_hashes) == {"Basis"} | set(p.targets)
    for name, expected in actual_key_hashes.items():
        points = p.positions if name == "Basis" else p.positions + p.targets[name]
        observed = hashlib.sha256(np.ascontiguousarray(points, dtype="<f4").tobytes()).hexdigest()
        assert observed == expected, (name, "Source does not recover its recorded actual Blender key coordinates")
    for name in ("indices", "texcoords", "joints", "weights", "region"):
        assert np.array_equal(getattr(p, name), getattr(previous, name)), name
    for name in v3qa.LEGACY_KEYS | {"artist_leg_calves"}:
        assert p.targets[name].tobytes() == previous.targets[name].tobytes(), name
    assert doc.materials == old.materials and p.material == previous.material
    for other in (old.skeleton, clips.skeleton):
        assert doc.skeleton.names == other.names and doc.skeleton.parents == other.parents
        assert np.array_equal(doc.skeleton.rest_positions, other.rest_positions)
        assert np.array_equal(doc.skeleton.rest_rotations, other.rest_rotations)
    assert v3qa._raw_rig(held["paths"]["source"]) == v3qa._raw_rig(V3_SOURCE)
    assert doc.clips == [] and doc.sockets == []
    assert set(c.name for c in clips.clips) == {"idle_stand", "walk", "walk_heavy", "walk_light"}
    assert all(c.hips_translation is None for c in clips.clips)
    ok, reason = geometry.is_closed_manifold(p.positions, p.indices)
    assert ok, reason
    assert len(np.unique(p.indices)) == len(p.positions)


def test_basis_changes_are_local_and_preserve_stature(held):
    p, previous = (held[name].primitives[0] for name in ("source", "v3_reference"))
    difference = p.positions - previous.positions
    domain = basis_edit_domain(previous.positions)
    assert np.isfinite(difference).all()
    assert p.positions[~domain].tobytes() == previous.positions[~domain].tobytes(), "Basis escaped agreed support"
    protected = np.isin(p.region, [contract.region_index(name) for name in
                                   ("head", "hand_L", "hand_R", "foot_L", "foot_R")])
    assert p.positions[protected].tobytes() == previous.positions[protected].tobytes()
    assert np.array_equal(p.positions[:, 1].min(), previous.positions[:, 1].min())
    assert np.array_equal(p.positions[:, 1].max(), previous.positions[:, 1].max())
    assert geometry.mirror_distance(p.positions).max() <= .003
    magnitude = np.linalg.norm(difference, axis=1)
    changed = magnitude > 0
    report = {"sha256": held["sha256"], "changed_vertices": int(changed.sum()),
              "maximum_basis_displacement_m": float(magnitude.max()),
              "maximum_basis_y_displacement_m": float(np.abs(difference[:, 1]).max()),
              "basis_y_displacement_range_m": [float(difference[:, 1].min()), float(difference[:, 1].max())],
              "changed_bounds_m": [previous.positions[changed].min(axis=0).tolist(),
                                     previous.positions[changed].max(axis=0).tolist()] if changed.any() else None,
              "changed_destination_bounds_m": [p.positions[changed].min(axis=0).tolist(),
                                                 p.positions[changed].max(axis=0).tolist()] if changed.any() else None,
              "v3_basis_volume_m3": geometry.signed_volume(previous.positions, previous.indices),
              "v4_basis_volume_m3": geometry.signed_volume(p.positions, p.indices),
              "position_support": {"y_open_m": [.515, 1.115], "absolute_x_below_m": .23},
              "all_vertex_heights_exact": bool(np.array_equal(p.positions[:, 1], previous.positions[:, 1])),
              "local_y_redistribution_allowed": True, "crown_and_sole_exact": True,
              "anatomical_art_approved": False}
    print("ROUNDED_BASIS " + json.dumps(report, sort_keys=True), flush=True)


def test_basis_normals_match_geometry_and_changed_face_dependency(held):
    p, previous = (held[name].primitives[0] for name in ("source", "v3_reference"))
    assert np.array_equal(p.normals, decoded_area_weighted_normals(p.positions, p.indices)), "Stale or non-geometric normals"
    moved = np.any(p.positions != previous.positions, axis=1)
    changed_faces = np.any(moved[p.indices], axis=1)
    dependency = np.zeros(len(p.positions), dtype=bool)
    dependency[p.indices[changed_faces].ravel()] = True
    assert np.array_equal(p.normals[~dependency], previous.normals[~dependency])


@pytest.mark.parametrize("skill", SKILLS)
def test_named_control_fullness_extent_and_localization(held, skill):
    p, previous = (held[name].primitives[0] for name in ("source", "v3_reference"))
    delta, old_delta = (item.targets["artist_leg_" + skill] for item in (p, previous))
    assert np.isfinite(delta).all()
    if skill == "calves":
        assert delta.tobytes() == old_delta.tobytes()
    else:
        domain = basis_edit_domain(previous.positions)
        assert np.array_equal(delta[~domain], np.zeros_like(delta[~domain])), (skill, "Artist field escaped agreed support")
    protected = np.isin(p.region, [contract.region_index(name) for name in
                                   ("head", "hand_L", "hand_R", "foot_L", "foot_R")])
    assert np.array_equal(delta[protected], np.zeros_like(delta[protected]))
    magnitude, old_magnitude = (np.linalg.norm(item, axis=1) for item in (delta, old_delta))
    peak, old_peak = int(magnitude.argmax()), int(old_magnitude.argmax())
    ranges = {"quads": (.50, .96, 1), "hamstrings": (.45, .92, -1),
              "glutes": (.84, 1.10, -1), "calves": (.17, .50, -1)}
    lo, hi, direction = ranges[skill]
    assert magnitude[peak] > .001
    assert lo < p.positions[peak, 1] < hi and p.positions[peak, 2] * direction > 0
    reference_peak_y = previous.positions[old_peak, 1]
    patch = ((previous.positions[:, 0] > .025) & (previous.positions[:, 0] < .23)
             & (np.abs(previous.positions[:, 1] - reference_peak_y) < .055)
             & (previous.positions[:, 2] * direction > .005))
    assert patch.sum() > 6
    zero_volume = geometry.signed_volume(p.positions, p.indices)
    old_zero_volume = geometry.signed_volume(previous.positions, previous.indices)
    states = []
    for weight in (0., .25, .5, .75, 1.):
        grown, old_grown = p.positions + weight * delta, previous.positions + weight * old_delta
        assert grown[:, 1].max() == previous.positions[:, 1].max(), (skill, weight, "Crown height changed")
        assert grown[:, 1].min() == previous.positions[:, 1].min(), (skill, weight, "Sole height changed")
        volume = geometry.signed_volume(grown, p.indices)
        old_volume = geometry.signed_volume(old_grown, previous.indices)
        if weight:
            assert volume > zero_volume, (skill, weight, "Named growth reduced total body volume")
        states.append({"weight": weight, "v4_volume_m3": volume, "v3_volume_m3": old_volume,
                       "v4_added_volume_m3": volume - zero_volume,
                       "v3_added_volume_m3": old_volume - old_zero_volume,
                       "v4_fixed_peak_patch_bounds_m": [grown[patch].min(axis=0).tolist(), grown[patch].max(axis=0).tolist()],
                       "v3_fixed_peak_patch_bounds_m": [old_grown[patch].min(axis=0).tolist(), old_grown[patch].max(axis=0).tolist()]})
    report = {"sha256": held["sha256"], "skill": skill, "maximum_m": float(magnitude[peak]),
              "v3_maximum_m": float(old_magnitude[old_peak]), "peak_ratio_to_v3": float(magnitude[peak] / old_magnitude[old_peak]),
              "peak_vertex": peak, "peak_rest_m": p.positions[peak].tolist(),
              "maximum_artist_y_displacement_m": float(np.abs(delta[:, 1]).max()),
              "artist_y_displacement_range_m": [float(delta[:, 1].min()), float(delta[:, 1].max())],
              "local_y_redistribution_allowed": skill != "calves",
              "displacement_sum_ratio_to_v3": float(magnitude.sum() / old_magnitude.sum()),
              "magnitude_weighted_centroid_m": np.average(p.positions, weights=magnitude, axis=0).tolist(),
              "other_control_displacements_at_peak_m": {other: float(np.linalg.norm(p.targets["artist_leg_" + other][peak]))
                                                         for other in SKILLS if other != skill},
              "same_v3_reference_peak_patch_vertices": int(patch.sum()), "states": states,
              "anatomical_art_approved": False, "artistic_retention_threshold_applied": False}
    print("ROUNDED_FULLNESS " + json.dumps(report, sort_keys=True), flush=True)


@pytest.mark.parametrize("clip_name,frame", POSES)
def test_new_zero_actual_health_with_v3_asset_difference(held, clip_name, frame):
    p = held["source"].primitives[0]
    current, _ = v3qa.posed_positions(held["source"], held["clips"], PROFILES["zero"], clip_name, frame)
    previous, _ = v3qa.posed_positions(held["v3_reference"], held["clips"], PROFILES["zero"], clip_name, frame)
    report, difference = basis_health_and_version_difference(current, previous, p.indices, p.region)
    report.update({**_context(held, clip_name, frame),
                   "reference": "actual new zero surface, not a runtime growth comparison",
                   "asset_version_difference": difference,
                   "comparison": "new Basis absolute health plus separate historical asset diagnostics",
                   "checks_not_run": ["self_intersections; covered in the four raw zero configurations"]})
    print("ROUNDED_ZERO_COMPARISON " + json.dumps(report, sort_keys=True), flush=True)
    assert not report["violations"], report


@pytest.mark.parametrize("profile", PROFILES)
@pytest.mark.parametrize("clip_name,frame", POSES)
def test_selected_raw_artist_complete_body_geometry(held, profile, clip_name, frame):
    p = held["source"].primitives[0]
    positions, joints = v3qa.posed_positions(held["source"], held["clips"], PROFILES[profile], clip_name, frame)
    reference, _ = v3qa.posed_positions(held["source"], held["clips"], PROFILES["zero"], clip_name, frame)
    report = v3qa.geometry_report(positions, reference, p.indices, p.region, joints)
    report.update({**_context(held, clip_name, frame), "profile": profile,
                   "controls": dict(zip(SKILLS, PROFILES[profile])),
                   "mesh_domain": "actual raw exported artist deltas; new v4 zero is growth reference"})
    print("ROUNDED_ARTIST_GEOMETRY " + json.dumps(report, sort_keys=True), flush=True)
    assert not report["violations"], report


@pytest.mark.parametrize("profile", MID_PROFILES)
@pytest.mark.parametrize("clip_name,frame", POSES)
def test_midgrowth_surface_only(held, profile, clip_name, frame):
    p = held["source"].primitives[0]
    positions, _ = v3qa.posed_positions(held["source"], held["clips"], MID_PROFILES[profile], clip_name, frame)
    reference, _ = v3qa.posed_positions(held["source"], held["clips"], PROFILES["zero"], clip_name, frame)
    report = v3qa.surface_report(positions, reference, p.indices, p.region)
    report.update({**_context(held, clip_name, frame), "profile": profile,
                   "controls": dict(zip(SKILLS, MID_PROFILES[profile])), "checks_not_run": ["self_intersections"]})
    print("ROUNDED_MID_SURFACE " + json.dumps(report, sort_keys=True), flush=True)
    assert not report["violations"], report


def test_fixed_patch_contour_measurements_and_independent_field_rank(held):
    p, previous = (held[name].primitives[0] for name in ("source", "v3_reference"))
    fields = np.stack([p.targets[name].ravel() for name in ARTIST_KEYS])
    assert np.linalg.matrix_rank(fields) == len(SKILLS), "Named controls collapsed into coupled fields"
    edges, adjacent = interior_edges(p.indices)
    patches = contour_patches(previous.positions, edges)
    rows, fullness = [], []
    zero_volume = geometry.signed_volume(p.positions, p.indices)
    old_zero_volume = geometry.signed_volume(previous.positions, previous.indices)
    for profile, values in PROFILES.items():
        current = v3qa.artist_positions(p, values)
        old = v3qa.artist_positions(previous, values)
        volume = geometry.signed_volume(current, p.indices)
        old_volume = geometry.signed_volume(old, p.indices)
        if any(values):
            assert volume > zero_volume, (profile, "Combined growth reduced total body volume")
        fullness.append({"profile": profile, "v4_volume_m3": volume, "v3_volume_m3": old_volume,
                         "v4_added_volume_m3": volume - zero_volume,
                         "v3_added_volume_m3": old_volume - old_zero_volume,
                         "v4_bounds_m": [current.min(axis=0).tolist(), current.max(axis=0).tolist()],
                         "v3_bounds_m": [old.min(axis=0).tolist(), old.max(axis=0).tolist()]})
        for name, mask in patches.items():
            rows.append({"profile": profile, "patch": name,
                         "v3": contour_stats(old, p.indices, edges, adjacent, mask),
                         "v4": contour_stats(current, p.indices, edges, adjacent, mask)})
    normalized = fields / np.linalg.norm(fields, axis=1)[:, None]
    print("ROUNDED_CONTOURS " + json.dumps({"sha256": held["sha256"], "rows": rows, "profile_fullness": fullness,
          "field_order": SKILLS, "field_cosines": (normalized @ normalized.T).tolist(),
          "edge_selection": "fixed v3 rest-space posterior hip/thigh, lateral hip, under-glute and upper-outer-hip patches",
          "art_pass_threshold_applied": False, "anatomical_art_approved": False}, sort_keys=True), flush=True)


@pytest.fixture(scope="module")
def imported_legacy(held):
    assert RUN_LEGACY27, "Legacy27 is an explicit separate compatibility matrix"
    # Actual unchanged production import: quantised Basis/targets, support
    # masks and residuals derived from the preserved source corner deltas.
    return body.sculpted_body({"source": held["source"]})


@pytest.fixture(scope="module")
def imported_v3_legacy(held):
    return body.sculpted_body({"source": held["v3_reference"]})


@pytest.mark.skipif(not RUN_LEGACY27, reason="Set IRONROAD_ROUNDED_MUSCLE_LEGACY27=1 for the separate imported legacy grid")
@pytest.mark.parametrize("sample", morph.GRID27)
def test_imported_quantized_legacy_rest_geometry(held, imported_legacy, imported_v3_legacy, sample, monkeypatch):
    p = imported_legacy.primitives[0]
    positions = morph.evaluate(p, *sample)
    joints = dict(zip(imported_legacy.skeleton.names, imported_legacy.skeleton.rest_positions))
    exact = single_case_intersection_cache(v3qa.self_intersections)
    # Function-scoped source-only substitutions; files and production gates
    # remain unchanged. Both consumers see the same exact candidate/kernel
    # result, avoiding an unnecessary second expensive collision query.
    monkeypatch.setattr(geometry, "self_intersections", exact)
    monkeypatch.setattr(v3qa, "self_intersections", exact)
    gate_error = None
    try:
        legacy_gates.test_grid27_well_formed(
            (imported_legacy, p), (p.positions, p.indices, p.region), sample)
    except AssertionError as error:
        gate_error = str(error)
    report = v3qa.geometry_report(positions, p.positions, p.indices, p.region, joints)
    # Absolute 1 mm edges / 1e-7 m2 areas are additional diagnostics here,
    # not part of the ORIGINAL grid27 gate's relative [.25,4] edge rule.
    # The held v3 already has 28 sub-mm upper-torso triangles when mu=1;
    # preserve those facts and compare exact positions, never exempt them or
    # quietly describe the broader diagnostic as an unconditional pass.
    old = imported_v3_legacy.primitives[0]
    old_positions = morph.evaluate(old, *sample)
    bad = np.flatnonzero(geometry.degenerate_faces(positions, p.indices))
    old_bad = np.flatnonzero(geometry.degenerate_faces(old_positions, old.indices))
    old_bad_set = set(old_bad.tolist())
    new_or_changed = [int(index) for index in bad if int(index) not in old_bad_set
                      or not np.array_equal(positions[p.indices[index]], old_positions[old.indices[index]])]
    report["diagnostic_violations"] = report.pop("violations")
    report.update({"sha256": held["sha256"], "legacy_controls": list(sample),
                   "artist_controls": [0, 0, 0, 0], "clip": "rest",
                   "mesh_domain": "unchanged body.sculpted_body importer: quantized/masked legacy fields and derived correctives",
                   "original_grid27_gate": "tests.test_body_build.test_grid27_well_formed",
                   "original_grid27_gate_passed": gate_error is None,
                   "original_grid27_gate_error": gate_error,
                   "additional_absolute_minimum_diagnostic": {
                       "minimum_edge_m": .001, "minimum_area_m2": 1e-7,
                       "v4_bad_triangles": bad.tolist(), "v3_bad_triangles": old_bad.tolist(),
                       "bad_triangle_ids_and_positions_identical_to_v3": bool(
                           np.array_equal(bad, old_bad) and not new_or_changed),
                       "new_or_changed_bad_triangles": new_or_changed,
                       "part_of_original_grid27_acceptance": False},
                   "full_production_conformance": False, "independent_mixed_growth_acceptance": False})
    print("ROUNDED_IMPORTED_LEGACY_GEOMETRY " + json.dumps(report, sort_keys=True), flush=True)
    assert gate_error is None, report
