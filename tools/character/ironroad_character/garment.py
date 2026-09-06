"""Garment and prop builds (§4): derive a garment's morph targets, skin
weights, coverage, hidden set, clearance tracking and transmission from the
built body, using `wrap.py`'s binding/rigid-fit/hang primitives.
"""

from __future__ import annotations

import json
import re
from types import SimpleNamespace

import numpy as np

from . import contract, geometry, gltf, mathutil, morph, wrap

__all__ = [
    "load_spec",
    "build_garment",
    "build_prop",
    "measure_coverage",
    "hidden_vertex_set",
    "clearance_hits",
    "clearance_at",
    "transmission",
]

_PIECE_NAME_RE = re.compile(r"^(soft|rigid|hang)_[a-z][a-z0-9_]*(_L|_R)?$")

# §3.4.6: the two corrective keys, derived by the residual rule against the
# wrap of the body at their corner, rather than as a plain weight-1 delta.
_CORRECTIVE_CORNERS = {
    "ir_mass_upper_x_lean": (1.0, 0.0, 1.0),
    "ir_mass_lower_x_lean": (0.0, 1.0, 1.0),
}

_CONTRACT_KEY_NAMES = tuple(key.name for key in contract.SHAPE_KEYS)

# §4.7: the slot's loop(s) and the (mu, ml, le) of its "relevant mass channel
# at 1000" (c_max); c_0 is channel zero (0, 0, 0) in every case.
_TRANSMISSION_LOOPS = {
    "body": (("chest",), (1.0, 0.0, 0.0)),
    "legs": (("thigh_L", "thigh_R"), (0.0, 1.0, 0.0)),
}

_CAPE_CHAIN_TOP = ("cape_01", "cape_02", "cape_03")


def load_spec(path) -> dict:
    """Load a garment/prop spec JSON file (Appendix C)."""
    with open(path, "r", encoding="utf-8") as fh:
        return json.load(fh)


def _load_document(value):
    """`value` is a path to a `.glb`, or already a `gltf.Document` (tests build one in memory)."""
    if hasattr(value, "primitives"):
        return value
    return gltf.read_glb(value)


def _piece_mode(name: str) -> str:
    match = _PIECE_NAME_RE.match(name)
    if not match:
        raise ValueError(
            f"garment.py: piece name {name!r} does not match "
            "(soft|rigid|hang)_[a-z][a-z0-9_]*(_L|_R)? (§4.3, T-GAR-02)"
        )
    return match.group(1)


def _triangle_regions(F: np.ndarray, vertex_region: np.ndarray) -> np.ndarray:
    """Vectorised §2.7 majority rule: the region 2+ of a triangle's 3 vertices share, else the lowest ordinal."""
    r = np.asarray(vertex_region, dtype=np.int64)[np.asarray(F, dtype=np.int64)]
    a, b, c = r[:, 0], r[:, 1], r[:, 2]
    lowest = np.minimum(np.minimum(a, b), c)
    return np.where(a == b, a, np.where(a == c, a, np.where(b == c, b, lowest)))


def _concat_primitives(prims, position_fn):
    """Concatenate primitives' `(position_fn(prim), indices)` into one `(V, F)`."""
    vs, fs = [], []
    offset = 0
    for prim in prims:
        v = np.asarray(position_fn(prim), dtype=np.float64)
        f = np.asarray(prim.indices, dtype=np.int64) + offset
        vs.append(v)
        fs.append(f)
        offset += v.shape[0]
    v_all = np.concatenate(vs, axis=0) if vs else np.zeros((0, 3), dtype=np.float64)
    f_all = np.concatenate(fs, axis=0) if fs else np.zeros((0, 3), dtype=np.int64)
    return v_all, f_all


def _piece_key_targets(wrap_at, V0: np.ndarray, body_prim, key_names: list[str]):
    """Per-key delta targets for one bound piece (§4.4.1's derivation rule).

    `wrap_at(V)` maps the body's positions at some channel vector to this
    piece's positions there (a soft wrap, a rigid affine, or a hang blend);
    `wrap_at(V0)` is the piece's rest position. Non-corrective keys are a
    plain weight-1 delta; the two correctives (§3.4.6) are the residual
    against the piece's own linear composition at their corner.
    """
    p0 = wrap_at(V0)
    non_correctives = [k for k in key_names if k not in _CORRECTIVE_CORNERS]
    targets: dict[str, np.ndarray] = {}
    for key in non_correctives:
        v_k = V0 + np.asarray(body_prim.targets[key], dtype=np.float64)
        targets[key] = wrap_at(v_k) - p0

    partial = SimpleNamespace(positions=p0, targets=dict(targets))
    for key, (mu, ml, le) in _CORRECTIVE_CORNERS.items():
        if key not in key_names:
            continue
        v_corner = morph.evaluate(body_prim, mu, ml, le)
        g_corner = wrap_at(v_corner)
        g_linear = morph.evaluate(partial, mu, ml, le)
        targets[key] = g_corner - g_linear

    return p0, targets


def _closest_point_on_segment(p: np.ndarray, a: np.ndarray, b: np.ndarray) -> np.ndarray:
    ab = b - a
    denom = float(np.dot(ab, ab))
    if denom < 1e-12:
        return a
    t = float(np.clip(np.dot(p - a, ab) / denom, 0.0, 1.0))
    return a + t * ab


def _chain_joint_indices(rest_positions: np.ndarray, skeleton) -> np.ndarray:
    """Per-vertex §4.4.3 chain joint: the top joint of the nearest of the three drape segments."""
    names = list(skeleton.names)
    pos = {name: np.asarray(skeleton.rest_positions[names.index(name)], dtype=np.float64) for name in _CAPE_CHAIN_TOP}
    p1, p2, p3 = pos["cape_01"], pos["cape_02"], pos["cape_03"]
    p4 = p3 - np.array([0.0, 0.32, 0.0])
    segments = ((p1, p2, names.index("cape_01")), (p2, p3, names.index("cape_02")), (p3, p4, names.index("cape_03")))

    out = np.empty(rest_positions.shape[0], dtype=np.int64)
    for i in range(rest_positions.shape[0]):
        v = rest_positions[i]
        best_d = np.inf
        best_j = segments[0][2]
        for a, b, j in segments:
            cp = _closest_point_on_segment(v, a, b)
            d = float(np.linalg.norm(v - cp))
            if d < best_d:
                best_d = d
                best_j = j
        out[i] = best_j
    return out


def _joint_position(skeleton, name: str) -> np.ndarray:
    return np.asarray(skeleton.rest_positions[list(skeleton.names).index(name)], dtype=np.float64)


def _infer_anchor(joints4: np.ndarray, weights4: np.ndarray, contact_mask: np.ndarray) -> int:
    """The joint ordinal with the greatest total transferred skin weight over the contact set (§4.4.2)."""
    n_joints = len(contract.JOINTS)
    totals = np.zeros(n_joints, dtype=np.float64)
    j = joints4[contact_mask].reshape(-1)
    w = weights4[contact_mask].reshape(-1)
    np.add.at(totals, j, w)
    return int(np.argmax(totals))  # ties: np.argmax keeps the lowest ordinal


def _build_piece(
    name: str,
    prim,
    piece_cfg: dict,
    V0: np.ndarray,
    F: np.ndarray,
    N0: np.ndarray,
    body_tri_region: np.ndarray,
    body_joints: np.ndarray | None,
    body_weights: np.ndarray | None,
    body_prim,
    skeleton,
    key_names: list[str],
):
    """Bind one source piece and derive its per-key targets and skin weights. Returns a record dict."""
    mode = _piece_mode(name)
    P = np.asarray(prim.positions, dtype=np.float64)
    Fp = np.asarray(prim.indices, dtype=np.int64)

    bind_regions = piece_cfg.get("bind_regions")
    tri_mask = None
    if bind_regions:
        region_ids = {contract.region_index(r) for r in bind_regions}
        tri_mask = np.isin(body_tri_region, list(region_ids))

    binding = wrap.bind(P, V0, F, N0, tri_mask=tri_mask)
    region_u8 = body_tri_region[binding.tri].astype(np.uint8)

    record: dict = {"mode": mode}

    corner_joints = None
    corner_weights = None
    if body_joints is not None and body_weights is not None:
        corner_joints = body_joints[F[binding.tri]]
        corner_weights = body_weights[F[binding.tri]]

    if mode == "soft":
        if np.any(np.abs(binding.d) > contract.SOFT_MAX_OFFSET):
            record["max_offset_exceeded"] = True
        wrap_at = lambda v: wrap.evaluate(binding, v, F)  # noqa: E731
        joints_out = weights_out = None
        if corner_joints is not None:
            joints_out, weights_out = wrap.transfer_weights(binding, corner_joints, corner_weights)

    elif mode == "rigid":
        contact_mask = np.abs(binding.d) <= contract.CONTACT_RADIUS
        if int(contact_mask.sum()) < contract.MIN_CONTACT:
            contact_mask = np.ones(binding.d.shape[0], dtype=bool)
            record["contact_fallback_whole_piece"] = True

        anchor_name = piece_cfg.get("anchor")
        if anchor_name is None:
            joints4, weights4 = wrap.transfer_weights(binding, corner_joints, corner_weights)
            anchor_ordinal = _infer_anchor(joints4, weights4, contact_mask)
            anchor_name = contract.JOINTS[anchor_ordinal].name
        anchor_pos = _joint_position(skeleton, anchor_name)
        policy = piece_cfg.get("fit", "scale_xz")
        record["anchor"] = anchor_name
        record["fit"] = policy

        contact_rest = P[contact_mask]
        fit_log: list[dict] = []

        def wrap_at(v, _contact_mask=contact_mask, _contact_rest=contact_rest, _anchor=anchor_pos, _policy=policy):
            contact_target = wrap.evaluate(binding, v, F)[_contact_mask]
            scale, translation, held = wrap.rigid_fit(_contact_rest, contact_target, _anchor, _policy)
            fit_log.append({"scale": scale.tolist(), "translation": translation.tolist(), "held_axes": held.tolist()})
            return wrap.apply_fit(P, _anchor, scale, translation)

        joints_out = np.full((P.shape[0], 4), contract.joint_index(anchor_name), dtype=np.int64)
        weights_out = np.zeros((P.shape[0], 4), dtype=np.float64)
        weights_out[:, 0] = 1.0
        record["fits"] = fit_log

    elif mode == "hang":
        lam = wrap.hang_lambda(binding.d)
        lambda0 = lam <= 0.0
        if not np.any(lambda0):
            lambda0 = np.ones(binding.d.shape[0], dtype=bool)
        contact_rest = P[lambda0]

        collar_joints = None
        if corner_joints is not None:
            joints4, weights4 = wrap.transfer_weights(binding, corner_joints, corner_weights)
            collar_ordinal = _infer_anchor(joints4, weights4, lambda0)
            collar_joints = contract.JOINTS[collar_ordinal].name
        collar_name = piece_cfg.get("anchor") or collar_joints
        anchor_pos = _joint_position(skeleton, collar_name)
        record["anchor"] = collar_name
        record["fit"] = "scale_x"

        def wrap_at(v, _lambda0=lambda0, _contact_rest=contact_rest, _anchor=anchor_pos, _lam=lam):
            v_soft = wrap.evaluate(binding, v, F)
            contact_target = v_soft[_lambda0]
            scale, translation, _held = wrap.rigid_fit(_contact_rest, contact_target, _anchor, "scale_x")
            v_affine = wrap.apply_fit(P, _anchor, scale, translation)
            return (1.0 - _lam)[:, None] * v_soft + _lam[:, None] * v_affine

        joints_out = weights_out = None
        if corner_joints is not None:
            chain_idx = _chain_joint_indices(P, skeleton)
            soft_j, soft_w = wrap.transfer_weights(binding, corner_joints, corner_weights)
            k = soft_j.shape[0]
            soft_w = soft_w * (1.0 - lam)[:, None]
            # The chain joint is a 5th candidate -- merge it into the soft
            # entry when that joint is already one of the four soft-weight
            # influences, rather than appending it unconditionally and
            # letting the same joint occupy two of the five candidate slots
            # (§4.4.4's merge rule applies here exactly as in transfer_weights).
            already = soft_j == chain_idx[:, None]
            has_already = np.any(already, axis=1)
            # `soft_j`'s own padded columns (fewer than 4 distinct soft
            # influences) can repeat one joint across several zero-weight
            # slots; merge the chain contribution into only the first such
            # column so it is not added once per repeat.
            first_match = np.argmax(already, axis=1)
            merge_mask = np.zeros_like(already)
            merge_mask[np.arange(k)[has_already], first_match[has_already]] = True
            merged_w = np.where(merge_mask, soft_w + lam[:, None], soft_w)
            combined_j = np.concatenate([soft_j, chain_idx[:, None]], axis=1)
            combined_w = np.concatenate(
                [merged_w, np.where(has_already, 0.0, lam)[:, None]], axis=1
            )
            order = np.argsort(-combined_w, axis=1, kind="stable")
            top = order[:, :4]
            rows = np.arange(k)[:, None]
            joints_out = combined_j[rows, top]
            weights_out = combined_w[rows, top]
            sums = weights_out.sum(axis=1, keepdims=True)
            sums = np.where(sums < 1e-12, 1.0, sums)
            weights_out = weights_out / sums
    else:  # pragma: no cover - _piece_mode already rejects anything else
        raise ValueError(f"unreachable piece mode {mode!r}")

    p0, targets = _piece_key_targets(wrap_at, V0, body_prim, key_names)

    out_prim = gltf.Primitive(
        name=name,
        positions=P,
        indices=Fp,
        normals=None,
        texcoords=None if prim.texcoords is None else np.array(prim.texcoords, dtype=np.float64),
        joints=joints_out,
        weights=weights_out,
        targets=targets,
        region=region_u8,
        material=prim.material,
        extras=dict(prim.extras),
    )
    return out_prim, record, p0


def build_garment(spec: dict):
    """Build a garment (§4.4/§4.5/§4.6/§4.7) from its spec (Appendix C)."""
    body_doc = _load_document(spec["body"])
    body_prim = body_doc.primitives[0]
    V0 = np.asarray(body_prim.positions, dtype=np.float64)
    F = np.asarray(body_prim.indices, dtype=np.int64)
    N0 = geometry.vertex_normals(V0, F)
    body_region = np.asarray(body_prim.region, dtype=np.int64)
    body_joints = np.asarray(body_prim.joints, dtype=np.int64) if body_prim.joints is not None else None
    body_weights = np.asarray(body_prim.weights, dtype=np.float64) if body_prim.weights is not None else None
    body_tri_region = _triangle_regions(F, body_region)

    key_names = [k for k in body_prim.targets.keys() if k in _CONTRACT_KEY_NAMES]

    source_doc = _load_document(spec["source"])
    piece_specs = spec.get("pieces", {}) or {}
    skeleton = body_doc.skeleton

    out_primitives = []
    piece_records: dict[str, dict] = {}
    for prim in source_doc.primitives:
        piece_cfg = piece_specs.get(prim.name, {}) or {}
        out_prim, record, _p0 = _build_piece(
            prim.name, prim, piece_cfg, V0, F, N0, body_tri_region,
            body_joints, body_weights, body_prim, skeleton, key_names,
        )
        out_primitives.append(out_prim)
        piece_records[prim.name] = record

    gV, gF = _concat_primitives(out_primitives, lambda p: p.positions)

    coverage = measure_coverage(body_doc, gV, gF)
    hides_body = list(spec.get("hides_body", ()))
    hidden = hidden_vertex_set(body_doc, gV, gF, hides_body)

    covered_regions = [
        r.id for r in contract.REGIONS
        if coverage.get(r.id, 0.0) >= 0.25 and r.id not in hides_body
    ]
    hits = clearance_hits(body_doc, gV, gF, covered_regions) if covered_regions else {
        "body_vertex": np.zeros(0, dtype=np.int64),
        "garment_tri": np.zeros(0, dtype=np.int64),
        "garment_bary": np.zeros((0, 3), dtype=np.float64),
    }

    slot = spec.get("slot")
    trans = transmission(body_doc, SimpleNamespace(primitives=out_primitives, extras={"ironroad": {"hidden_vertices": hidden.tolist()}}), slot) if slot else 1.0

    materials = dict(getattr(source_doc, "materials", {}) or {})

    extras = {
        "ironroad": {
            "contract": contract.CONTRACT_VERSION,
            "id": spec.get("id"),
            "slot": slot,
            "pieces": piece_records,
            "coverage": coverage,
            "hidden_vertices": sorted(int(i) for i in hidden.tolist()),
            "clearance_hit_count": int(hits["body_vertex"].shape[0]),
            "transmission": trans,
            "occludes": list(spec.get("occludes", ())),
            # The §8.4 T-ANM-07 matrix (corners x sampled frames, self-
            # intersection against the posed configuration) is run by
            # `validate_garment` (Task 9's validate.py), which owns the
            # manifest's `conformance` block per the plan and overwrites this
            # with "pass"/"fail" before an asset is committed (§11.3: "build
            # always ends by running validate ... an asset that fails
            # validation is never committed"). This sentinel is a neutral,
            # machine-readable placeholder -- never a claim that the check
            # ran or that animation.py doesn't exist -- so a build that is
            # inspected before validation runs cannot be misread as passing
            # (or as unbuildable).
            "conformance": {"T-ANM-07": None},
        }
    }

    return gltf.Document(
        primitives=out_primitives,
        skeleton=skeleton,
        sockets=[],
        clips=[],
        extras=extras,
        materials=materials,
    )


def _prop_socket_name(spec: dict) -> str:
    """The socket a prop spec attaches to (§4.8): `slot`'s first (only) socket
    for equipment, or `camp_prop`'s socket for a camp prop (§2.14 -- `camp_prop`
    stands in place of `slot`, never alongside it)."""
    camp_prop_id = spec.get("camp_prop")
    if camp_prop_id is not None:
        return contract.camp_prop_by_id(camp_prop_id).socket
    slot_id = spec.get("slot")
    if slot_id is not None:
        return contract.slot_by_id(slot_id).sockets[0]
    raise ValueError("build_prop: spec must declare 'slot' or 'camp_prop' (§4.8, Appendix C)")


def build_prop(spec: dict):
    """Build a prop (§4.8): the static source, attached to its socket.

    §4.8/§2.6: "A prop is authored in its socket's local frame ... The build
    attaches it to the socket and copies it through with its metadata." The
    source's positions/normals are given in that local frame (the socket at
    the origin, its table axes as +Y/+Z, local +X = +Y x +Z). The attachment
    is made real, not nominal: this build applies the socket's rest rotation
    and translation to every vertex so `gltf.Primitive`'s "always in world
    space" invariant holds for the written prop exactly as it does for a
    garment (§4.4.5), and `write_glb`/`render.py` need no special case for a
    prop mesh. `extras.ironroad.socket_local_bounds` keeps the original
    socket-local axis-aligned bounds (min, max per axis) so a socket-space
    envelope check (§2.8, §2.14, T-PRP-01) can still be run without having to
    invert the socket transform.
    """
    source_doc = _load_document(spec["source"])
    socket_name = _prop_socket_name(spec)
    socket = next(s for s in contract.SOCKETS if s.name == socket_name)
    socket_position = np.array(socket.position, dtype=np.float64)
    socket_rotation = contract.socket_rotation(socket_name)
    socket_node = gltf.SocketNode(
        name=socket_name,
        parent=socket.parent,
        position=socket_position,
        rotation=socket_rotation,
    )

    primitives = []
    local_bounds_min = None
    local_bounds_max = None
    for prim in source_doc.primitives:
        if prim.targets:
            raise ValueError(f"prop piece {prim.name!r} carries morph targets (§4.8, T-PRP-01)")
        if prim.joints is not None or prim.weights is not None:
            raise ValueError(f"prop piece {prim.name!r} carries a skin (§4.8, T-PRP-01)")
        local_positions = np.asarray(prim.positions, dtype=np.float64)
        world_positions = socket_position + mathutil.rotate(socket_rotation, local_positions)
        world_normals = None
        if prim.normals is not None:
            world_normals = mathutil.rotate(socket_rotation, np.asarray(prim.normals, dtype=np.float64))

        piece_min = local_positions.min(axis=0)
        piece_max = local_positions.max(axis=0)
        local_bounds_min = piece_min if local_bounds_min is None else np.minimum(local_bounds_min, piece_min)
        local_bounds_max = piece_max if local_bounds_max is None else np.maximum(local_bounds_max, piece_max)

        primitives.append(
            gltf.Primitive(
                name=prim.name,
                positions=world_positions,
                indices=np.asarray(prim.indices, dtype=np.int64),
                normals=world_normals,
                texcoords=None if prim.texcoords is None else np.array(prim.texcoords, dtype=np.float64),
                material=prim.material,
                extras=dict(prim.extras),
            )
        )

    socket_local_bounds = None
    if local_bounds_min is not None:
        socket_local_bounds = [
            [float(local_bounds_min[axis]), float(local_bounds_max[axis])] for axis in range(3)
        ]

    extras = {
        "ironroad": {
            "contract": contract.CONTRACT_VERSION,
            "id": spec.get("id"),
            "slot": spec.get("slot"),
            "camp_prop": spec.get("camp_prop"),
            "socket": socket_name,
            "socket_local_bounds": socket_local_bounds,
            "occludes": list(spec.get("occludes", ())),
        }
    }
    return gltf.Document(
        primitives=primitives,
        skeleton=None,
        sockets=[socket_node],
        clips=[],
        extras=extras,
        materials=dict(getattr(source_doc, "materials", {}) or {}),
    )


def measure_coverage(body, gV: np.ndarray, gF: np.ndarray) -> dict[str, float]:
    """Fraction of each §2.7 region's body vertices whose normal ray hits the garment within COVERAGE_RAY_MAX (§4.5)."""
    body_prim = body.primitives[0] if hasattr(body, "primitives") else body
    V0 = np.asarray(body_prim.positions, dtype=np.float64)
    F0 = np.asarray(body_prim.indices, dtype=np.int64)
    N0 = geometry.vertex_normals(V0, F0)
    region = np.asarray(body_prim.region, dtype=np.int64)

    result = {r.id: 0.0 for r in contract.REGIONS}
    gF = np.asarray(gF, dtype=np.int64)
    if gF.shape[0] == 0:
        return result

    hit, _t, _tri, _bary = geometry.ray_hits(V0, N0, np.asarray(gV, dtype=np.float64), gF, contract.COVERAGE_RAY_MAX)
    for r in contract.REGIONS:
        idx = contract.region_index(r.id)
        mask = region == idx
        total = int(mask.sum())
        if total:
            result[r.id] = float(np.count_nonzero(hit & mask)) / total
    return result


def hidden_vertex_set(body, gV: np.ndarray, gF: np.ndarray, hides_body) -> np.ndarray:
    """Body vertex indices hidden by the garment (§4.6): the union over `hides_body` regions."""
    body_prim = body.primitives[0] if hasattr(body, "primitives") else body
    V0 = np.asarray(body_prim.positions, dtype=np.float64)
    F0 = np.asarray(body_prim.indices, dtype=np.int64)
    region = np.asarray(body_prim.region, dtype=np.int64)

    gF = np.asarray(gF, dtype=np.int64)
    if gF.shape[0] == 0 or not hides_body:
        return np.zeros(0, dtype=np.int64)

    N0 = geometry.vertex_normals(V0, F0)
    hit, _t, _tri, _bary = geometry.ray_hits(V0, N0, np.asarray(gV, dtype=np.float64), gF, contract.COVERAGE_RAY_MAX)
    region_ids = {contract.region_index(r) for r in hides_body}
    mask = hit & np.isin(region, list(region_ids))
    return np.nonzero(mask)[0].astype(np.int64)


def clearance_hits(body, gV: np.ndarray, gF: np.ndarray, regions) -> dict[str, np.ndarray]:
    """Record, at channel zero, the garment hit for every covered body vertex in `regions` (§4.6)."""
    body_prim = body.primitives[0] if hasattr(body, "primitives") else body
    V0 = np.asarray(body_prim.positions, dtype=np.float64)
    F0 = np.asarray(body_prim.indices, dtype=np.int64)
    region = np.asarray(body_prim.region, dtype=np.int64)

    gF = np.asarray(gF, dtype=np.int64)
    empty = {
        "body_vertex": np.zeros(0, dtype=np.int64),
        "garment_tri": np.zeros(0, dtype=np.int64),
        "garment_bary": np.zeros((0, 3), dtype=np.float64),
    }
    if gF.shape[0] == 0 or not regions:
        return empty

    N0 = geometry.vertex_normals(V0, F0)
    hit, _t, tri, bary = geometry.ray_hits(V0, N0, np.asarray(gV, dtype=np.float64), gF, contract.COVERAGE_RAY_MAX)
    region_ids = {contract.region_index(r) for r in regions}
    mask = hit & np.isin(region, list(region_ids))
    idx = np.nonzero(mask)[0]
    return {
        "body_vertex": idx.astype(np.int64),
        "garment_tri": tri[idx].astype(np.int64),
        "garment_bary": bary[idx],
    }


def clearance_at(body_doc, garment_doc, hits: dict[str, np.ndarray], mu: float, ml: float, le: float) -> dict[str, float]:
    """Minimum `(g(c) - p(c)) . n_body(c)` per region, at the tracked §4.6 hits, for channel vector `(mu, ml, le)`."""
    body_prim = body_doc.primitives[0]
    F0 = np.asarray(body_prim.indices, dtype=np.int64)
    region = np.asarray(body_prim.region, dtype=np.int64)

    idx = hits["body_vertex"]
    if idx.shape[0] == 0:
        return {}

    p = morph.evaluate(body_prim, mu, ml, le)
    n_body = geometry.vertex_normals(p, F0)

    gV, gF = _concat_primitives(garment_doc.primitives, lambda prim: morph.evaluate(prim, mu, ml, le))
    tri = hits["garment_tri"]
    bary = hits["garment_bary"]
    corners = gF[tri]
    g_points = (
        bary[:, 0:1] * gV[corners[:, 0]]
        + bary[:, 1:2] * gV[corners[:, 1]]
        + bary[:, 2:3] * gV[corners[:, 2]]
    )

    clearance = np.einsum("ij,ij->i", g_points - p[idx], n_body[idx])
    body_region_idx = region[idx]

    result: dict[str, float] = {}
    for r in contract.REGIONS:
        ridx = contract.region_index(r.id)
        sel = body_region_idx == ridx
        if np.any(sel):
            result[r.id] = float(clearance[sel].min())
    return result


def _loop_by_id(loop_id: str) -> contract.Loop:
    """A §2.13 loop by id. `contract.LOOPS` only tables the left-side loops --
    "right-side loops mirror the left and are measured too" -- so a `_R` id
    absent from the table is derived from its `_L` counterpart by mirroring
    the region and joint names, rather than failing to resolve at all.
    """
    for loop in contract.LOOPS:
        if loop.id == loop_id:
            return loop
    if loop_id.endswith("_R"):
        source = _loop_by_id(loop_id[: -len("_R")] + "_L")
        return contract.Loop(
            id=loop_id,
            region=source.region[: -len("_L")] + "_R" if source.region.endswith("_L") else source.region,
            kind=source.kind,
            joint=source.joint[: -len("_L")] + "_R" if source.joint.endswith("_L") else source.joint,
            offset=source.offset,
            axes=source.axes,
        )
    raise KeyError(f"garment.py: no loop {loop_id!r} in contract.LOOPS and it is not a mirrorable _R id (§2.13)")


def _loop_frame(loop: contract.Loop, skeleton):
    """`(point, normal)` for a §2.13 loop's cutting plane. Only `kind == 'y'` is needed by `transmission` (§4.7)."""
    if loop.kind != "y":
        raise NotImplementedError(f"_loop_frame: loop kind {loop.kind!r} is not needed by transmission (§4.7)")
    joint_pos = _joint_position(skeleton, loop.joint)
    point = joint_pos + np.array([0.0, loop.offset, 0.0])
    normal = np.array([0.0, 1.0, 0.0])
    return point, normal


def _region_x_extent(V: np.ndarray, F: np.ndarray, tri_mask: np.ndarray, point: np.ndarray, normal: np.ndarray):
    if not np.any(tri_mask):
        return None
    return geometry.plane_section_extent(V, F, tri_mask, point, normal, np.array([1.0, 0.0, 0.0]))


def transmission(body_doc, garment_doc, slot: str) -> float:
    """§4.7: the worst (lowest) x-extent transmission ratio over the slot's loop(s); 1.0 if the slot has none."""
    entry = _TRANSMISSION_LOOPS.get(slot)
    if entry is None:
        return 1.0
    loop_ids, (mu_max, ml_max, le_max) = entry

    body_prim = body_doc.primitives[0]
    F0 = np.asarray(body_prim.indices, dtype=np.int64)
    region = np.asarray(body_prim.region, dtype=np.int64)
    body_tri_region = _triangle_regions(F0, region)
    skeleton = body_doc.skeleton

    garment_extras = garment_doc.extras.get("ironroad", {}) if isinstance(garment_doc.extras, dict) else {}
    hidden = np.asarray(garment_extras.get("hidden_vertices", ()), dtype=np.int64)
    hidden_set = set(int(i) for i in hidden)

    ratios = []
    for loop_id in loop_ids:
        loop = _loop_by_id(loop_id)
        point, normal = _loop_frame(loop, skeleton)
        region_idx = contract.region_index(loop.region)
        body_region_tri_mask = body_tri_region == region_idx

        garment_tri_region = None
        if garment_doc.primitives:
            gV0, gF0 = _concat_primitives(garment_doc.primitives, lambda p: p.positions)
            g_body_region_per_vertex = np.zeros(gV0.shape[0], dtype=np.int64) - 1
            # Each garment primitive already carries its own per-vertex region (assigned at build time).
            offset = 0
            for prim in garment_doc.primitives:
                n = prim.positions.shape[0]
                if prim.region is not None:
                    g_body_region_per_vertex[offset:offset + n] = np.asarray(prim.region, dtype=np.int64)
                offset += n
            garment_tri_region = _triangle_regions(gF0, np.where(g_body_region_per_vertex < 0, 0, g_body_region_per_vertex))
            garment_tri_region = np.where(
                np.any(g_body_region_per_vertex[gF0] < 0, axis=1), -1, garment_tri_region
            )

        # §4.7: "A garment with no triangle in the loop's region has W_worn =
        # W_body and T = 1." This must be checked before any width is
        # computed and before the hidden set is applied: a garment that
        # contributes no section to this region gets T = 1 outright, even if
        # the whole region also happens to be in the garment's hidden set
        # (that combination -- e.g. a `legs` garment that only hides
        # `torso_upper` -- must not fall through to a spurious 0.0 below).
        has_garment_tri_in_region = garment_tri_region is not None and bool(
            np.any(garment_tri_region == region_idx)
        )
        if not has_garment_tri_in_region:
            ratios.append(1.0)
            continue

        def _width(mu: float, ml: float, le: float) -> float:
            p = morph.evaluate(body_prim, mu, ml, le)
            all_hidden = np.isin(F0, hidden).all(axis=1) if hidden_set else np.zeros(F0.shape[0], dtype=bool)
            body_mask = body_region_tri_mask & ~all_hidden
            body_extent = _region_x_extent(p, F0, body_mask, point, normal)

            garment_extent = None
            if garment_doc.primitives and garment_tri_region is not None:
                gV, gF = _concat_primitives(garment_doc.primitives, lambda prim: morph.evaluate(prim, mu, ml, le))
                g_mask = garment_tri_region == region_idx
                garment_extent = _region_x_extent(gV, gF, g_mask, point, normal)

            los, his = [], []
            if body_extent is not None:
                los.append(body_extent[0])
                his.append(body_extent[1])
            if garment_extent is not None:
                los.append(garment_extent[0])
                his.append(garment_extent[1])
            if not los:
                return 0.0
            return max(his) - min(los)

        # W_worn: the union of the (hidden-excluded) body section and the
        # garment's own section of this region, at c_0 and c_max.
        w_worn_0 = _width(0.0, 0.0, 0.0)
        w_worn_max = _width(mu_max, ml_max, le_max)

        # W_body: the plain body section, ignoring the garment entirely.
        p0 = morph.evaluate(body_prim, 0.0, 0.0, 0.0)
        pmax = morph.evaluate(body_prim, mu_max, ml_max, le_max)
        wb0 = _region_x_extent(p0, F0, body_region_tri_mask, point, normal)
        wbmax = _region_x_extent(pmax, F0, body_region_tri_mask, point, normal)
        if wb0 is None or wbmax is None:
            continue
        denom = (wbmax[1] - wbmax[0]) - (wb0[1] - wb0[0])
        if abs(denom) < 1e-9:
            ratios.append(1.0)
            continue
        ratio = (w_worn_max - w_worn_0) / denom
        ratios.append(ratio)

    return float(min(ratios)) if ratios else 1.0
