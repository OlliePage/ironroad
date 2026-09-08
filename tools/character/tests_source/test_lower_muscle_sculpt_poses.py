"""Independent static/posed checks of the distinct lower-muscle source study.

Set IRONROAD_LOWER_MUSCLE_SCULPT_SOURCE to a held v2 or v3 candidate GLB. The
default remains the versioned v2 source, so CI does not silently run the
expensive matrix twice; an absent default study skips explicitly. A selected
v3 also checks exact preservation against the pinned v2 source and runs four
cheap surface-only samples of the rendered (.75, .75, .75, 1) interaction.

The 28 complete-body samples are not production mixed-growth, garment, phone
or anatomical-art acceptance. No legacy morph is applied, no source is
installed, and all existing geometry/intersection thresholds and exemptions
are retained. The extra interaction samples do not run self-intersections.
"""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import struct
import sys

import numpy as np
import pytest

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tools/character"))
sys.path.insert(0, str(REPO / "tools/character/scripts"))

from ironroad_character import animation, contract, geometry, gltf, skinning, validate
from source_intersections import self_intersections

SKILLS = ("quads", "hamstrings", "glutes", "calves")
ARTIST_KEYS = tuple("artist_leg_" + skill for skill in SKILLS)
LEGACY_KEYS = {"ir_mass_upper", "ir_mass_lower", "ir_lean",
               "src_corner_upper_lean", "src_corner_lower_lean"}
PROFILES = {
    "zero": (0., 0., 0., 0.),
    "quads": (1., 0., 0., 0.),
    "hamstrings": (0., 1., 0., 0.),
    "glutes": (0., 0., 1., 0.),
    "calves": (0., 0., 0., 1.),
    "all": (1., 1., 1., 1.),
    "uneven": (.75, .25, .5, 1.),
}
POSES = (("rest", 0), ("idle_stand", 0), ("walk", 0), ("walk", 16))
V2_SOURCE = REPO / "design/authoring/2026-09-08-lower-muscles-v2/muscles.source.glb"
V2_SHA256 = "604af3c27971faddae96e0f7abecacfa3c0de250a33acf60aa9b8706a10c02a5"
AUTHOR_SCRIPTS = {
    2: "tools/character/blender/lower_muscle_sculpt.py",
    3: "tools/character/blender/lower_muscle_sculpt_v3.py",
}
RENDERED_V3_INTERACTION = (.75, .75, .75, 1.)


def _sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def _authoring(document):
    return document.extras.get("ironroad", document.extras)["authoring"]


def _raw_rig(path):
    """Also compare stored bind matrices, which the canonical reader rebuilds."""
    payload = path.read_bytes()
    assert struct.unpack_from("<4sII", payload) == (b"glTF", 2, len(payload))
    chunks, offset = {}, 12
    while offset < len(payload):
        length, kind = struct.unpack_from("<I4s", payload, offset)
        chunks[kind] = payload[offset + 8:offset + 8 + length]
        offset += 8 + length
    assert offset == len(payload)
    raw, binary = json.loads(chunks[b"JSON"]), chunks[b"BIN\x00"]
    assert len(raw["skins"]) == 1
    skin = raw["skins"][0]
    accessor = raw["accessors"][skin["inverseBindMatrices"]]
    assert (accessor["componentType"], accessor["type"], accessor["count"]) == (
        5126, "MAT4", len(skin["joints"]))
    assert "sparse" not in accessor and not accessor.get("normalized", False)
    view = raw["bufferViews"][accessor["bufferView"]]
    assert view["buffer"] == 0 and view.get("byteStride", 64) == 64
    start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
    matrices = binary[start:start + accessor["count"] * 64]
    assert len(matrices) == accessor["count"] * 64
    return {"nodes": raw["nodes"], "skins": raw["skins"],
            "scene": raw.get("scene"), "scenes": raw["scenes"],
            "inverse_bind_matrices": matrices}


@pytest.fixture(scope="module")
def held():
    configured = os.environ.get("IRONROAD_LOWER_MUSCLE_SCULPT_SOURCE")
    source_path = Path(configured) if configured else V2_SOURCE
    if not source_path.is_file() and not configured:
        pytest.skip("Distinct lower-muscle v2 source has not been generated; no geometry pass claimed")
    assert source_path.is_file(), source_path
    body_path = Path(os.environ.get("IRONROAD_BODY_SOURCE", str(
        REPO / "assets/character/sources/base_body.source.glb")))
    clips_path = Path(os.environ.get("IRONROAD_LOCOMOTION_SOURCE", str(
        REPO / "assets/character/sources/locomotion.source.glb")))
    paths = {"source": source_path, "body": body_path, "clips": clips_path}
    for path in paths.values():
        assert path.is_file(), path
    digests = {name: _sha256(path) for name, path in paths.items()}
    documents = {name: gltf.read_glb(path) for name, path in paths.items()}
    version = _authoring(documents["source"])["anatomical_sculpt_version"]
    assert version in AUTHOR_SCRIPTS, ("Unsupported sculpt provenance", version)
    if version == 3:
        assert V2_SOURCE.is_file(), "The v3 refinement requires its preserved v2 reference"
        paths["v2_reference"] = V2_SOURCE
        digests["v2_reference"] = _sha256(V2_SOURCE)
        assert digests["v2_reference"] == V2_SHA256, "Historical v2 reference changed"
        documents["v2_reference"] = gltf.read_glb(V2_SOURCE)
    yield {**documents, "paths": paths, "sha256": digests, "version": version}
    assert {name: _sha256(path) for name, path in paths.items()} == digests, (
        "A source changed during the selected matrix; its combined result is invalid")


def artist_positions(primitive, values):
    """Independent sum over exactly four artist deltas, never legacy ir_* keys."""
    values = np.asarray(values, dtype=float)
    if values.shape != (4,) or not np.isfinite(values).all() or np.any((values < 0) | (values > 1)):
        raise ValueError("Four finite artist controls in [0,1] required")
    positions = np.asarray(primitive.positions, dtype=float).copy()
    for key, value in zip(ARTIST_KEYS, values):
        delta = np.asarray(primitive.targets[key], dtype=float)
        if delta.shape != positions.shape or not np.isfinite(delta).all():
            raise ValueError(f"Invalid actual source target {key}")
        positions += value * delta
    return positions


def posed_positions(document, clips_document, values, clip_name, frame):
    primitive, skeleton = document.primitives[0], document.skeleton
    positions = artist_positions(primitive, values)
    if clip_name == "rest":
        return positions, dict(zip(skeleton.names, skeleton.rest_positions))
    clips = {clip.name: clip for clip in clips_document.clips}
    # Geometry is independent artist growth. No projected aggregate mass or
    # definition is fed into the gait/clearance layers in this isolated study.
    rotations, root = animation.compose_pose(clips, clip_name, frame, 0., 0., 0., 1.)
    assert np.array_equal(root, np.zeros(3))
    assert clips[clip_name].hips_translation is None, "This matrix uses only the fixed-pelvis source"
    wr, wp = skinning.forward_kinematics(skeleton, rotations, root_translation=None)
    posed = skinning.linear_blend(positions, primitive.joints, primitive.weights,
                                  wr, wp, skinning.inverse_bind(skeleton))
    return posed, dict(zip(skeleton.names, wp))


def surface_report(positions, reference, faces, regions):
    """Complete-body growth surface checks; deliberately no collision claim."""
    finite = bool(np.isfinite(positions).all())
    if not finite:
        return {"finite": False, "violations": ["nonfinite_vertices"]}
    edge_columns = ((0, 1), (1, 2), (2, 0))
    ratios = np.concatenate([
        np.linalg.norm(positions[faces[:, b]] - positions[faces[:, a]], axis=1)
        / np.linalg.norm(reference[faces[:, b]] - reference[faces[:, a]], axis=1)
        for a, b in edge_columns])
    degenerate = geometry.degenerate_faces(positions, faces)
    dots = np.einsum("ij,ij->i", geometry.face_normals(positions, faces),
                     geometry.face_normals(reference, faces))
    flipped = np.flatnonzero(dots < 0)
    volume = geometry.signed_volume(positions, faces)
    in_volume = validate._in_render_volume(positions)
    tri_regions = validate._triangle_regions(faces, regions)
    names = [region.id for region in contract.REGIONS]
    violations = []
    if degenerate.any():
        violations.append("degenerate_faces")
    if np.any((ratios < .25) | (ratios > 4.)):
        violations.append("growth_edge_stretch_outside_0.25_to_4")
    if len(flipped):
        violations.append("growth_inverted_faces")
    if volume <= 0:
        violations.append("nonpositive_volume")
    if not in_volume:
        violations.append("outside_render_volume")
    flipped_examples = [{"triangle": int(index), "vertices": faces[index].tolist(),
                         "region": names[tri_regions[index]], "normal_dot": float(dots[index]),
                         "zero_profile_same_pose_m": reference[faces[index]].tolist(),
                         "grown_same_pose_m": positions[faces[index]].tolist()}
                        for index in flipped[:12]]
    return {
        "finite": finite, "violations": violations,
        "degenerate_count": int(degenerate.sum()),
        "degenerate_triangles": np.flatnonzero(degenerate)[:24].tolist(),
        "growth_flipped_count": len(flipped), "growth_flipped_triangles": flipped[:24].tolist(),
        "growth_flipped_examples": flipped_examples,
        "growth_min_normal_dot": float(dots.min()),
        "growth_edge_ratio_range": [float(ratios.min()), float(ratios.max())],
        "signed_volume_m3": volume, "inside_render_volume": in_volume,
        "bounds_m": [positions.min(axis=0).tolist(), positions.max(axis=0).tolist()],
    }


def geometry_report(positions, reference, faces, regions, joint_positions):
    """Exact full-face diagnostics with failure locations for the sculpt author."""
    report = surface_report(positions, reference, faces, regions)
    if not report["finite"]:
        return report
    pairs, mids, lengths = self_intersections(positions, faces)
    tri_regions = validate._triangle_regions(faces, regions)
    names = [region.id for region in contract.REGIONS]
    totals, remaining = {}, []
    for pair, midpoint, length in zip(pairs, mids, lengths):
        first, second = (names[tri_regions[index]] for index in pair)
        if validate._region_pair_exempt_body(first, second, midpoint, joint_positions):
            continue
        key = "|".join(sorted(set((first, second))))
        totals[key] = totals.get(key, 0.) + float(length)
        remaining.append((float(length), pair, midpoint, key))
    crossing = {key: value for key, value in totals.items() if value > contract.GRAZE_MAX + 1e-9}
    if crossing:
        report["violations"].append("unexempted_self_intersection")
    longest = []
    for length, pair, midpoint, key in sorted(remaining, key=lambda row: row[0], reverse=True)[:12]:
        nearest = sorted(((name, float(np.linalg.norm(point - midpoint)))
                          for name, point in joint_positions.items()
                          if name not in {"root", "cape_01", "cape_02", "cape_03"}),
                         key=lambda row: row[1])[:3]
        longest.append({"region_pair": key, "triangles": pair.tolist(),
                        "vertices": faces[pair].tolist(), "midpoint_m": midpoint.tolist(),
                        "length_m": length, "nearest_joints_m": nearest})
    report.update({
        "raw_intersecting_pairs": len(pairs), "nonexempt_pairs": len(remaining),
        "nonexempt_length_m": totals, "intersection_violations_m": crossing,
        "longest_nonexempt_pairs": longest, "per_region_graze_limit_m": contract.GRAZE_MAX,
    })
    return report


def test_new_source_preserves_the_held_body_and_fixed_clip_rig(held):
    doc, reference, clips = held["source"], held["body"], held["clips"]
    assert len(doc.primitives) == len(reference.primitives) == 1
    p = doc.primitives[0]
    references = [reference]
    if held["version"] == 3:
        references.append(held["v2_reference"])
        assert _raw_rig(held["paths"]["source"]) == _raw_rig(V2_SOURCE)
    for preserved in references:
        assert len(preserved.primitives) == 1
        old = preserved.primitives[0]
        for name in ("positions", "indices", "normals", "texcoords", "joints", "weights", "region"):
            assert np.array_equal(getattr(p, name), getattr(old, name)), name
        for name in LEGACY_KEYS:
            assert np.array_equal(p.targets[name], old.targets[name]), name
        assert doc.materials == preserved.materials and p.material == old.material
    assert set(p.targets) == LEGACY_KEYS | set(ARTIST_KEYS)
    for other in [item.skeleton for item in references] + [clips.skeleton]:
        assert doc.skeleton.names == other.names
        assert doc.skeleton.parents == other.parents
        assert np.array_equal(doc.skeleton.rest_positions, other.rest_positions)
        assert np.array_equal(doc.skeleton.rest_rotations, other.rest_rotations)
    assert doc.clips == [] and doc.sockets == []
    ok, reason = geometry.is_closed_manifold(p.positions, p.indices)
    assert ok, reason
    assert len(np.unique(p.indices)) == len(p.positions)
    authoring = _authoring(doc)
    assert authoring["script"] == AUTHOR_SCRIPTS[held["version"]]
    assert authoring["stage"] == 2 and authoring["art_approved"] is False
    assert authoring["in_game"] is False and authoring["production_schema"] is False
    assert set(clip.name for clip in clips.clips) == {"idle_stand", "walk", "walk_heavy", "walk_light"}
    assert all(clip.hips_translation is None for clip in clips.clips)


@pytest.mark.parametrize("skill", SKILLS)
def test_actual_field_peak_is_in_its_named_anatomical_region(held, skill):
    p = held["source"].primitives[0]
    delta = p.targets["artist_leg_" + skill]
    magnitude = np.linalg.norm(delta, axis=1)
    index = int(np.argmax(magnitude))
    peak = p.positions[index]
    # Broad peak-localization sanity checks, not production support bounds,
    # circumference bands, artistic quality or a ban on shared feathers.
    ranges = {"quads": (.50, .96, 1), "hamstrings": (.45, .92, -1),
              "glutes": (.84, 1.10, -1), "calves": (.17, .50, -1)}
    low, high, front_sign = ranges[skill]
    assert magnitude[index] > .001, (skill, magnitude[index])
    assert low < peak[1] < high and peak[2] * front_sign > 0, (skill, index, peak)
    # Inspect the actual exported peak/core, not only synthetic landmarks:
    # other controls must not enlarge this muscle's defining belly. Shared
    # low-amplitude feathers elsewhere remain allowed.
    for other in SKILLS:
        if other != skill:
            assert np.array_equal(p.targets["artist_leg_" + other][index], np.zeros(3)), (skill, other, index)
    assert np.array_equal(delta[:, 1], np.zeros(len(delta))), skill
    protected = np.isin(p.region, [contract.region_index(name) for name in
                                   ("head", "hand_L", "hand_R", "foot_L", "foot_R")])
    assert np.array_equal(delta[protected], np.zeros_like(delta[protected])), skill
    active = magnitude > .0005
    summary = {"skill": skill, "maximum_m": float(magnitude[index]),
               "peak_vertex": index, "peak_rest_m": peak.tolist(),
               "peak_delta_m": delta[index].tolist(), "active_vertices_over_0.5mm": int(active.sum()),
               "support_bounds_m": [p.positions[active].min(axis=0).tolist(), p.positions[active].max(axis=0).tolist()],
               "magnitude_weighted_centroid_m": np.average(p.positions, weights=magnitude, axis=0).tolist(),
               "anatomical_sculpt_version": held["version"],
               "sha256": held["sha256"], "anatomical_art_approved": False}
    if held["version"] == 3:
        original = held["v2_reference"].primitives[0].targets["artist_leg_" + skill]
        original_peak = float(np.linalg.norm(original, axis=1).max())
        ratio = float(magnitude[index] / original_peak)
        summary.update({"v2_maximum_m": original_peak, "v3_to_v2_peak_ratio": ratio})
        if skill == "calves":
            assert delta.tobytes() == original.tobytes(), "The calf field must remain byte-exactly v2"
        else:
            # The request is a 1.5–2x sculpt, not a runtime gain. Allow only
            # float32 export roundoff above 2x, not an artistic overshoot.
            assert 1.5 <= ratio <= 2. + 1e-6, (skill, ratio, summary)
    print("SCULPT_LOCALIZATION " + json.dumps(summary, sort_keys=True), flush=True)


@pytest.mark.parametrize("profile", PROFILES)
@pytest.mark.parametrize("clip_name,frame", POSES)
def test_selected_complete_body_geometry(held, profile, clip_name, frame):
    doc, clips = held["source"], held["clips"]
    p = doc.primitives[0]
    positions, joints = posed_positions(doc, clips, PROFILES[profile], clip_name, frame)
    reference, _ = posed_positions(doc, clips, PROFILES["zero"], clip_name, frame)
    report = geometry_report(positions, reference, p.indices, p.region, joints)
    report.update({"profile": profile, "controls": dict(zip(SKILLS, PROFILES[profile])),
                   "clip": clip_name, "frame": frame, "bearing": 1 if clip_name != "rest" else None,
                   "legacy_geometry_weights": [0, 0, 0], "sha256": held["sha256"],
                   "mesh_domain": "raw exported source; artist deltas summed before canonical skinning",
                   "full_production_conformance": False})
    print("SCULPT_GEOMETRY " + json.dumps(report, sort_keys=True), flush=True)
    assert not report["violations"], report


@pytest.mark.parametrize("clip_name,frame", POSES)
def test_v3_rendered_interaction_surface_only(held, clip_name, frame):
    if held["version"] != 3:
        pytest.skip("The 0.75 interaction is a v3-only surface screen, not another v2 matrix")
    doc, clips = held["source"], held["clips"]
    p = doc.primitives[0]
    positions, _ = posed_positions(doc, clips, RENDERED_V3_INTERACTION, clip_name, frame)
    reference, _ = posed_positions(doc, clips, PROFILES["zero"], clip_name, frame)
    report = surface_report(positions, reference, p.indices, p.region)
    report.update({"profile": "rendered_v3_interaction",
                   "controls": dict(zip(SKILLS, RENDERED_V3_INTERACTION)),
                   "clip": clip_name, "frame": frame, "bearing": 1 if clip_name != "rest" else None,
                   "legacy_geometry_weights": [0, 0, 0], "sha256": held["sha256"],
                   "checks_not_run": ["self_intersections"],
                   "full_production_conformance": False})
    print("SCULPT_INTERACTION_SURFACE " + json.dumps(report, sort_keys=True), flush=True)
    assert not report["violations"], report
