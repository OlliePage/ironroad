"""Isolated UV-seam equivalence proof; this does not change the asset pipeline.

Run with the existing character Python environment::

    .venv-body-source/bin/python tools/character/scripts/source_uv_topology.py --self-test

``physical`` is the authored mesh BEFORE a UV split, never a proximity weld of
the render mesh. Its vertex and triangle order are the reference. The explicit
render-to-physical map must preserve every oriented triangle in that order and
every position, joint, weight, region and morph row exactly. Only UVs may differ
between seam mates. Both meshes carry the same area-weighted physical normals.

This proves equivalence to that reference, not the reference's full character
conformance, a production atlas, or compatibility with today's raw-index
T-BDY-02. The latter deliberately continues to reject the example's split mesh.
"""
from __future__ import annotations

import argparse
from copy import deepcopy
from dataclasses import asdict, dataclass
import json
from pathlib import Path
import sys

import numpy as np

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools/character"))

from ironroad_character import contract, geometry, gltf, mathutil


class SeamEquivalenceError(ValueError):
    """A purported UV split changes or cannot prove its physical surface."""


@dataclass(frozen=True)
class SeamProof:
    physical_vertices: int
    render_vertices: int
    triangles: int
    seam_groups: int
    duplicate_vertices: int
    raw_index_manifold: bool
    raw_index_reason: str


# Allows float32 normal storage followed by the codec's unit normalisation.
# This tolerance NEVER applies to equality between seam mates or to positions.
_NORMAL_ENCODING_ATOL = 2e-7


def _floats(value, shape: tuple[int, ...], label: str) -> np.ndarray:
    array = np.asarray(value)
    if array.shape != shape or array.dtype.kind not in "fiu":
        raise SeamEquivalenceError(f"{label} must be a numeric array of shape {shape}")
    result = array.astype(np.float64)
    if not np.all(np.isfinite(result)):
        raise SeamEquivalenceError(f"{label} must be finite")
    return result


def _integers(value, shape: tuple[int, ...], limit: int, label: str) -> np.ndarray:
    array = np.asarray(value)
    if array.shape != shape or array.dtype.kind not in "iu":
        raise SeamEquivalenceError(f"{label} must be an integer array of shape {shape}")
    if np.any(array < 0) or np.any(array >= limit):
        raise SeamEquivalenceError(f"{label} has an index outside [0, {limit})")
    return array.astype(np.int64)


def _mesh(positions, indices, label: str) -> tuple[np.ndarray, np.ndarray]:
    points = np.asarray(positions)
    faces = np.asarray(indices)
    if points.ndim != 2 or points.shape[1:] != (3,) or len(points) == 0:
        raise SeamEquivalenceError(f"{label}.positions must have shape (N, 3), N > 0")
    if faces.ndim != 2 or faces.shape[1:] != (3,) or len(faces) == 0:
        raise SeamEquivalenceError(f"{label}.indices must have shape (M, 3), M > 0")
    points = _floats(points, points.shape, f"{label}.positions")
    faces = _integers(faces, faces.shape, len(points), f"{label}.indices")
    if len(np.unique(faces)) != len(points):
        raise SeamEquivalenceError(f"{label} contains an unused vertex")
    return points, faces


def _closed_physical_mesh(positions, indices) -> tuple[np.ndarray, np.ndarray]:
    points, faces = _mesh(positions, indices, "physical")
    ok, reason = geometry.is_closed_manifold(points, faces)
    if not ok:
        raise SeamEquivalenceError(f"physical topology is not closed/manifold: {reason}")
    canonical_faces = np.sort(faces, axis=1)
    if len(np.unique(canonical_faces, axis=0)) != len(faces):
        raise SeamEquivalenceError("physical topology repeats a triangle")

    # Edge incidence alone cannot reject a vertex with two disjoint face fans.
    # A closed 2-manifold has exactly one circular link at each vertex.
    links: list[dict[int, set[int]]] = [{} for _ in points]
    for a, b, c in faces.tolist():
        for vertex, left, right in ((a, b, c), (b, c, a), (c, a, b)):
            links[vertex].setdefault(left, set()).add(right)
            links[vertex].setdefault(right, set()).add(left)
    for vertex, link in enumerate(links):
        if any(len(neighbours) != 2 for neighbours in link.values()):
            raise SeamEquivalenceError(f"physical vertex {vertex} has a non-manifold link")
        visited: set[int] = set()
        pending = [next(iter(link))]
        while pending:
            neighbour = pending.pop()
            if neighbour not in visited:
                visited.add(neighbour)
                pending.extend(link[neighbour] - visited)
        if len(visited) != len(link):
            raise SeamEquivalenceError(f"physical vertex {vertex} has disconnected face fans")

    # Check the actual built lattice. Quantisation may not turn a thin edge or
    # two distinct physical vertices into the same location.
    quantised = mathutil.quantize(points, contract.QUANTUM_M)
    if np.any(geometry.degenerate_faces(quantised, faces)):
        raise SeamEquivalenceError("physical mesh has a degenerate triangle after quantisation")
    if len(np.unique(quantised, axis=0)) != len(points):
        raise SeamEquivalenceError("distinct physical vertices are coincident after quantisation")
    if geometry.signed_volume(quantised, faces) <= 0:
        raise SeamEquivalenceError("physical mesh must have outward winding and positive volume")
    return points, faces


def area_weighted_render_normals(
    physical_positions: np.ndarray,
    physical_indices: np.ndarray,
    render_to_physical: np.ndarray,
) -> np.ndarray:
    """Compute §3.4.1 normals on physical faces, then copy them to render rows.

    Pass the physical positions at the requested rest/growth/posed state. The
    existing half-away-from-zero quantiser runs BEFORE face areas are computed.
    No UV chart, render face fan, distance search or supplied shading normal
    contributes. This calculation is not a deformation-conformance check.
    """
    points, faces = _mesh(physical_positions, physical_indices, "physical")
    ids = np.asarray(render_to_physical)
    if ids.ndim != 1:
        raise SeamEquivalenceError("render_to_physical must have shape (N,)")
    ids = _integers(ids, ids.shape, len(points), "render_to_physical")
    quantised = mathutil.quantize(points, contract.QUANTUM_M)
    normals = geometry.vertex_normals(quantised, faces)
    if not np.all(np.isfinite(normals)) or np.any(np.linalg.norm(normals, axis=1) < .5):
        raise SeamEquivalenceError("physical incident faces do not define a normal")
    return normals[ids]


def _attributes(primitive: gltf.Primitive, count: int, label: str) -> dict[str, np.ndarray]:
    arrays = {"normals": _floats(primitive.normals, (count, 3), f"{label}.normals")}
    joints = np.asarray(primitive.joints)
    if joints.ndim != 2 or joints.shape[0] != count or not 1 <= joints.shape[1] <= 4:
        raise SeamEquivalenceError(f"{label}.joints must have shape (N, K), 1 <= K <= 4")
    arrays["joints"] = _integers(joints, joints.shape, len(contract.JOINTS), f"{label}.joints")
    weights = _floats(primitive.weights, joints.shape, f"{label}.weights")
    if np.any(weights < 0) or np.any(np.abs(weights.sum(axis=1) - 1) > 1e-5):
        raise SeamEquivalenceError(f"{label}.weights must be non-negative and sum to 1 within 1e-5")
    forbidden = [contract.joint_index(name) for name in ("root", "cape_01", "cape_02", "cape_03")]
    if np.any(np.isin(arrays["joints"], forbidden) & (weights > 0)):
        raise SeamEquivalenceError(f"{label}.joints weights to a non-deforming joint")
    arrays["weights"] = weights
    if primitive.region is not None:
        arrays["region"] = _integers(primitive.region, (count,), len(contract.REGIONS), f"{label}.region")
    if not isinstance(primitive.targets, dict):
        raise SeamEquivalenceError(f"{label}.targets must be a dictionary")
    for name, delta in primitive.targets.items():
        if not isinstance(name, str) or not name:
            raise SeamEquivalenceError(f"{label}.targets has an invalid name")
        arrays[f"target:{name}"] = _floats(delta, (count, 3), f"{label}.target:{name}")
    return arrays


def prove_uv_split(
    physical: gltf.Primitive,
    render: gltf.Primitive,
    render_to_physical: np.ndarray,
) -> SeamProof:
    """Validate a strict UV split against its independent pre-split reference.

    Equality is exact even below the 0.1 mm build quantum: a real crack cannot
    disappear behind quantisation. Triangle and corner order stay unchanged,
    preserving face IDs and barycentric bindings for downstream consumers.
    All target names are checked, including optional and source-corner keys.
    """
    physical_points, physical_faces = _closed_physical_mesh(physical.positions, physical.indices)
    render_points, render_faces = _mesh(render.positions, render.indices, "render")
    ids = _integers(render_to_physical, (len(render_points),), len(physical_points), "render_to_physical")
    if len(np.unique(ids)) != len(physical_points):
        raise SeamEquivalenceError("render_to_physical must cover every physical vertex")
    if not np.array_equal(ids[render_faces], physical_faces):
        raise SeamEquivalenceError("mapped render faces must equal the physical faces in triangle/corner order")
    if not np.array_equal(render_points, physical_points[ids]):
        raise SeamEquivalenceError("render positions differ from their physical vertices (a real crack or moved surface)")

    physical_attributes = _attributes(physical, len(physical_points), "physical")
    render_attributes = _attributes(render, len(render_points), "render")
    if physical_attributes.keys() != render_attributes.keys():
        raise SeamEquivalenceError("render attribute/target names differ from the physical reference")
    for name, values in physical_attributes.items():
        if not np.array_equal(render_attributes[name], values[ids]):
            raise SeamEquivalenceError(f"render {name} differs from its physical vertex")
    expected = area_weighted_render_normals(physical_points, physical_faces, np.arange(len(physical_points)))
    # §1.5 additionally quantises NORMAL components in built files. Admit that
    # explicit encoding, including the codec's unit-length decode, without
    # turning the storage quantum into a general shading tolerance.
    quantised_normal = mathutil.quantize(expected, contract.QUANTUM_M)
    decoded_normal = quantised_normal / np.linalg.norm(quantised_normal, axis=1, keepdims=True)
    normal_encodings = (expected, quantised_normal, decoded_normal)
    if not any(np.allclose(physical_attributes["normals"], encoded, rtol=0, atol=_NORMAL_ENCODING_ATOL)
               for encoded in normal_encodings):
        raise SeamEquivalenceError("normals must be the area-weighted incident PHYSICAL face normals")

    uv = _floats(render.texcoords, (len(render_points), 2), "render.texcoords")
    if np.any(uv < 0) or np.any(uv > 1):
        raise SeamEquivalenceError("body render.texcoords must be in [0, 1]")
    seen: set[tuple[int, float, float]] = set()
    for vertex, (u, v) in zip(ids.tolist(), uv.tolist(), strict=True):
        key = (vertex, u, v)
        if key in seen:
            raise SeamEquivalenceError("redundant render vertices have the same physical ID and UV")
        seen.add(key)
    if render.material != physical.material:
        raise SeamEquivalenceError("render material differs from the physical reference")

    raw_ok, raw_reason = geometry.is_closed_manifold(render_points, render_faces)
    return SeamProof(
        physical_vertices=len(physical_points), render_vertices=len(render_points),
        triangles=len(physical_faces), seam_groups=int(np.count_nonzero(np.bincount(ids) > 1)),
        duplicate_vertices=len(render_points) - len(physical_points),
        raw_index_manifold=raw_ok, raw_index_reason=raw_reason,
    )


def split_uv_corners(
    physical: gltf.Primitive, corner_texcoords: np.ndarray,
) -> tuple[gltf.Primitive, np.ndarray]:
    """Split exact (physical vertex ID, face-corner UV) pairs deterministically.

    UVs must already use glTF orientation. This authors no atlas and performs
    no averaging or welding. Every other attribute is copied from the same
    physical row; the input primitive is left untouched. Call ``prove_uv_split``
    again after serialisation or any later transformation of either mesh.
    """
    points, faces = _closed_physical_mesh(physical.positions, physical.indices)
    _attributes(physical, len(points), "physical")
    uv = _floats(corner_texcoords, (len(faces), 3, 2), "corner_texcoords")
    render_faces = np.empty_like(faces)
    lookup: dict[tuple[int, float, float], int] = {}
    physical_ids: list[int] = []
    render_uvs: list[tuple[float, float]] = []
    for face, corners in enumerate(faces):
        for corner, physical_id in enumerate(corners):
            u, v = uv[face, corner]
            key = (int(physical_id), float(u), float(v))
            if key not in lookup:
                lookup[key] = len(physical_ids)
                physical_ids.append(int(physical_id))
                render_uvs.append((float(u), float(v)))
            render_faces[face, corner] = lookup[key]
    ids = np.asarray(physical_ids, dtype=np.int64)
    render = gltf.Primitive(
        name=physical.name, positions=np.asarray(physical.positions)[ids].copy(), indices=render_faces,
        normals=np.asarray(physical.normals)[ids].copy(), texcoords=np.asarray(render_uvs),
        joints=np.asarray(physical.joints)[ids].copy(), weights=np.asarray(physical.weights)[ids].copy(),
        targets={name: np.asarray(delta)[ids].copy() for name, delta in physical.targets.items()},
        region=None if physical.region is None else np.asarray(physical.region)[ids].copy(),
        material=physical.material, extras=deepcopy(physical.extras),
    )
    prove_uv_split(physical, render, ids)
    return render, ids


def _self_test() -> dict:
    points = np.array([[0., 0., 0.], [1., 0., 0.], [0., 2., 0.], [0., 0., 3.]])
    faces = np.array([[0, 2, 1], [0, 1, 3], [0, 3, 2], [1, 2, 3]], dtype=np.int64)
    physical = gltf.Primitive(
        name="uv_proof_tetrahedron", positions=points, indices=faces,
        normals=area_weighted_render_normals(points, faces, np.arange(4)),
        joints=np.tile([1, 2, 0, 0], (4, 1)), weights=np.tile([.75, .25, 0, 0], (4, 1)),
        targets={"ir_mass_upper": points * [.1, 0, .1]},
        region=np.full(4, contract.region_index("pelvis"), dtype=np.uint8),
    )
    vertex_uv = np.array([[.1, .1], [.4, .1], [.1, .4], [.4, .4]])
    corner_uv = vertex_uv[faces]
    corner_uv[-1] += .5
    render, ids = split_uv_corners(physical, corner_uv)
    proof = prove_uv_split(physical, render, ids)
    broken = deepcopy(render)
    broken.positions[-1, 0] += 1e-9
    try:
        prove_uv_split(physical, broken, ids)
    except SeamEquivalenceError as error:
        crack_rejection = str(error)
    else:
        raise AssertionError("the 1 nm crack was accepted")
    return {
        "scope": "isolated equivalence proof; production integration and atlas remain open",
        **asdict(proof), "physical_manifold": geometry.is_closed_manifold(points, faces)[0],
        "triangle_positions_unchanged": bool(np.array_equal(render.positions[render.indices], points[faces])),
        "sub_quantum_crack_rejected": crack_rejection,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--self-test", action="store_true", required=True, help="run the minimal tetrahedron proof")
    parser.parse_args()
    print(json.dumps(_self_test(), indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
