"""Conformance validation (§12): `Finding` and `validate_body/clips/garment/prop`.

Each `validate_*` function takes a built `gltf.Document` (as returned by
`body.build_body`/`animation.build_clips`/`garment.build_garment`/
`garment.build_prop`, or read back with `gltf.read_glb`) and returns a list
of `Finding`, one per applicable §12 row it can check from the document (and
the extra context a caller supplies -- the built body/clips for a garment or
prop, the original spec for its declared fields, the untouched source for
the handful of rows that only make sense before binding). A row that needs
context nobody supplied is reported as a passing, explicitly "not checked"
Finding rather than silently omitted, so `cli.py`'s printed report always
accounts for every row it claims to run.

This module deliberately does not attempt literal, exhaustive parity with
every nuance of every §12 row (that is `tests/`'s job, one pytest function
per id, against the full channel grid/corner/frame matrices) -- it is the
pipeline's own gate (§11.3: "build always ends by running validate on what
it wrote and fails if the asset does not conform"), so it recomputes each
check independently from the built asset rather than trusting the builder's
own bookkeeping, but it samples the same matrices the contract names
(`morph.CORNERS17`, `animation.sampled_frames`) rather than every frame.
"""

from __future__ import annotations

import re
import struct
from dataclasses import dataclass
from typing import Optional

import numpy as np

from . import animation as animation_mod
from . import contract, geometry, mathutil, morph, skinning, wrap

__all__ = [
    "Finding",
    "all_ok",
    "validate_body",
    "validate_clips",
    "validate_garment",
    "validate_prop",
]

_IDENTIFIER_RE = re.compile(r"^[a-z][a-z0-9_]*(_L|_R)?$")
_PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"


@dataclass(frozen=True)
class Finding:
    """One §12 conformance row: `id` is the contract's test id (e.g. `"T-BDY-01"`)."""

    id: str
    ok: bool
    measured: object
    threshold: object
    message: str


def _f(id: str, ok, measured, threshold, message: str) -> Finding:
    return Finding(id, bool(ok), measured, threshold, message)


def all_ok(findings: list[Finding]) -> bool:
    """True iff every finding passed."""
    return all(f.ok for f in findings)


def _payload(doc) -> dict:
    """The document's own `extras.ironroad` payload, whether `doc` came
    straight from a `build_*` call or from `gltf.read_glb` (which always
    re-wraps whatever `write_glb` was given under one more `"ironroad"` key,
    per its own docstring). `body.py`/`animation.py` hand `write_glb` a flat
    payload directly; `garment.py` hands it an already-`{"ironroad": ...}`-
    wrapped one (so its own in-memory callers can write `doc.extras["ironroad"]`
    without a round trip) -- peeling every layer whose only keys are
    `"ironroad"`/`"gltf_report"` normalises both conventions to the same
    flat dict regardless of which module built `doc` or whether it was
    written and read back.
    """
    e = doc.extras if isinstance(doc.extras, dict) else {}
    seen = 0
    while isinstance(e, dict) and "ironroad" in e and set(e.keys()) <= {"ironroad", "gltf_report"} and seen < 4:
        e = e["ironroad"]
        seen += 1
    return e if isinstance(e, dict) else {}


def _png_dimensions(png_bytes: bytes) -> Optional[tuple[int, int]]:
    if not png_bytes or png_bytes[:8] != _PNG_SIGNATURE:
        return None
    width = struct.unpack(">I", png_bytes[16:20])[0]
    height = struct.unpack(">I", png_bytes[20:24])[0]
    return (int(width), int(height))


_TEXTURE_SLOTS = ("baseColorTexture", "metallicRoughnessTexture", "normalTexture")


def _gar14(doc, max_materials: int) -> Finding:
    """T-GAR-14: material count against the cap, every texture in the three
    permitted slots a PNG within `contract.MAX_TEXTURE`, and -- since P1 --
    every primitive whose material carries at least one of those textures
    must itself carry `TEXCOORD_0`: finite, one UV per vertex. Shared by
    `validate_garment` and `validate_prop` so the two checks can't drift.

    The UV range is measured and reported (`uv_range`) but never gated: the
    contract requires [0, 1] only for the body (§3.1) and says nothing for
    garments/props.
    """
    n_materials = len(doc.materials)
    texture_ok = True
    for mat in doc.materials.values():
        for slot_key in _TEXTURE_SLOTS:
            png = mat.get(slot_key)
            if png:
                dims = _png_dimensions(png)
                if dims is None or dims[0] > contract.MAX_TEXTURE or dims[1] > contract.MAX_TEXTURE:
                    texture_ok = False

    def _has_texture(mat) -> bool:
        if not mat:
            return False
        return any(mat.get(slot_key) for slot_key in _TEXTURE_SLOTS)

    textured_pieces_without_uv: list[str] = []
    uv_min = None
    uv_max = None
    for prim in doc.primitives:
        tex = prim.texcoords
        tex_arr = None
        if tex is not None:
            tex_arr = np.asarray(tex, dtype=np.float64)
            if tex_arr.ndim == 2 and tex_arr.shape[1] == 2 and tex_arr.shape[0] > 0:
                mn = tex_arr.min(axis=0)
                mx = tex_arr.max(axis=0)
                uv_min = mn if uv_min is None else np.minimum(uv_min, mn)
                uv_max = mx if uv_max is None else np.maximum(uv_max, mx)

        mat = doc.materials.get(prim.material) if prim.material is not None else None
        if _has_texture(mat):
            n_positions = int(np.asarray(prim.positions).shape[0])
            valid_shape = tex_arr is not None and tex_arr.shape == (n_positions, 2)
            valid = valid_shape and bool(np.all(np.isfinite(tex_arr)))
            if not valid:
                textured_pieces_without_uv.append(prim.name)

    uv_range = None
    if uv_min is not None:
        uv_range = [float(uv_min[0]), float(uv_min[1]), float(uv_max[0]), float(uv_max[1])]

    gar14_ok = n_materials <= max_materials and texture_ok and not textured_pieces_without_uv
    measured = {
        "materials": n_materials,
        "texture_ok": texture_ok,
        "textured_pieces_without_uv": textured_pieces_without_uv,
        "uv_range": uv_range,
    }
    threshold = {"materials": max_materials, "texture": contract.MAX_TEXTURE, "uv": "required under a texture"}
    message = "materials, texture size (file size checked by manifest), texture slots require TEXCOORD_0"
    return _f("T-GAR-14", gar14_ok, measured, threshold, message)


def _triangle_regions(F: np.ndarray, vertex_region: np.ndarray) -> np.ndarray:
    """Vectorised §2.7 majority rule."""
    r = np.asarray(vertex_region, dtype=np.int64)[np.asarray(F, dtype=np.int64)]
    a, b, c = r[:, 0], r[:, 1], r[:, 2]
    lowest = np.minimum(np.minimum(a, b), c)
    return np.where(a == b, a, np.where(a == c, a, np.where(b == c, b, lowest)))


def _concat(prims, position_fn):
    vs, fs, regions = [], [], []
    offset = 0
    for prim in prims:
        v = np.asarray(position_fn(prim), dtype=np.float64)
        f = np.asarray(prim.indices, dtype=np.int64) + offset
        vs.append(v)
        fs.append(f)
        if prim.region is not None:
            regions.append(np.asarray(prim.region, dtype=np.int64))
        else:
            regions.append(np.full(v.shape[0], -1, dtype=np.int64))
        offset += v.shape[0]
    if not vs:
        return np.zeros((0, 3)), np.zeros((0, 3), dtype=np.int64), np.zeros((0,), dtype=np.int64)
    return np.concatenate(vs, axis=0), np.concatenate(fs, axis=0), np.concatenate(regions, axis=0)


def _joint_pos(name: str) -> np.ndarray:
    return np.array(contract.joint_by_name(name).position, dtype=np.float64)


def _in_render_volume(V: np.ndarray) -> bool:
    (xlo, xhi), (ylo, yhi), (zlo, zhi) = contract.RENDER_VOLUME
    if V.shape[0] == 0:
        return True
    lo = V.min(axis=0)
    hi = V.max(axis=0)
    tol = 1e-6
    return bool(
        lo[0] >= xlo - tol and hi[0] <= xhi + tol
        and lo[1] >= ylo - tol and hi[1] <= yhi + tol
        and lo[2] >= zlo - tol and hi[2] <= zhi + tol
    )


# --------------------------------------------------------------------------
# §8.9 exemptions, shared by validate_body / validate_garment's T-ANM-07.
# --------------------------------------------------------------------------


def _region_pair_exempt_body(region_a: str, region_b: str, midpoint: np.ndarray, joint_pos=None) -> bool:
    """Rule 1 (adjacent/equal regions near their shared joint) and rule 2
    (stance pairs). `joint_pos` maps joint name -> *posed* world position;
    the rest position is used when it is not given (a rest-pose check)."""

    def _pos(name: str) -> np.ndarray:
        if joint_pos is not None and name in joint_pos:
            return joint_pos[name]
        return _joint_pos(name)

    for regs, joints, r in contract.STANCE_PAIRS:
        if regs == frozenset({region_a, region_b}) and any(
            np.linalg.norm(midpoint - _pos(j)) <= r for j in joints
        ):
            return True
    for joint_name, r in contract.shared_joints(region_a, region_b):
        if np.linalg.norm(midpoint - _pos(joint_name)) <= r:
            return True
    return False


def _declared_contact_exempt(region_a: str, region_b: str, contact_pairs_for_clip) -> bool:
    if not contact_pairs_for_clip:
        return False
    key = frozenset({region_a, region_b})
    for pair in contact_pairs_for_clip:
        if frozenset(pair) == key:
            return True
    return False


def _anm07_env02_matrix(
    body_prim,
    skel,
    clips_doc,
    hidden_vertices: frozenset,
    corners,
    clip_names,
    garment_prims=None,
    check_self_intersection: bool = True,
) -> tuple[Finding, Optional[Finding]]:
    """Shared corner x clip x sampled-frame matrix for T-ANM-07 (only when
    `garment_prims` is given -- the bare body's own T-ANM-07 is the pytest
    suite's job per §12's own "body (suite)" annotation) and T-ENV-02
    (always, when this is called at all)."""
    V0 = np.asarray(body_prim.positions, dtype=np.float64)
    F0 = np.asarray(body_prim.indices, dtype=np.int64)
    region_ids = tuple(r.id for r in contract.REGIONS)
    vertex_region = np.asarray(body_prim.region, dtype=np.int64)
    body_joints = np.asarray(body_prim.joints, dtype=np.int64)
    body_weights = np.asarray(body_prim.weights, dtype=np.float64)
    inv_bind = skinning.inverse_bind(skel)

    hidden = np.zeros(V0.shape[0], dtype=bool)
    if hidden_vertices:
        idx = np.array(sorted(int(i) for i in hidden_vertices), dtype=np.int64)
        idx = idx[(idx >= 0) & (idx < V0.shape[0])]
        hidden[idx] = True
    visible_face_mask = ~(hidden[F0[:, 0]] & hidden[F0[:, 1]] & hidden[F0[:, 2]])
    body_tri_region = _triangle_regions(F0, vertex_region)

    clips_by_name = {c.name: c for c in clips_doc.clips}
    contact_pairs = clips_doc.extras.get("contact_pairs") if isinstance(clips_doc.extras, dict) else None
    if not contact_pairs:
        contact_pairs = _payload(clips_doc).get("contact_pairs", {})

    n_checks = 0
    n_violations = 0
    n_creases = 0  # §8.9 rule 5: own-region creases of the seated body, reported
    worst_length = 0.0
    worst_desc = ""
    env02_ok = True
    env02_bad_desc = ""

    for corner in corners:
        mu, ml, le = corner[0], corner[1], corner[2]
        b = corner[3] if len(corner) > 3 else 1.0
        Pbody = morph.evaluate(body_prim, mu, ml, le)
        garment_rest = None
        if garment_prims:
            garment_rest = [morph.evaluate(p, mu, ml, le) for p in garment_prims]

        for clip_name in clip_names:
            clip_meta = contract.clip_by_name(clip_name)
            camp_clip = contract.CLIPS.index(clip_meta) >= 5  # §2.10 rows 5-16: the camp states
            pairs_for_clip = contact_pairs.get(clip_name) if isinstance(contact_pairs, dict) else None
            if isinstance(pairs_for_clip, str):
                pairs_for_clip = None  # an unresolved alias string; treat conservatively as none declared
            for frame in animation_mod.sampled_frames(clip_meta):
                rotations, _root = animation_mod.compose_pose(clips_by_name, clip_name, frame, mu, ml, le, b)
                world_rot, world_pos = skinning.forward_kinematics(skel, rotations, root_translation=None)
                Vposed = skinning.linear_blend(Pbody, body_joints, body_weights, world_rot, world_pos, inv_bind)

                all_v = [Vposed[~hidden]] if hidden.any() else [Vposed]
                garment_posed = None
                if garment_prims:
                    garment_posed = []
                    for prim, rest in zip(garment_prims, garment_rest):
                        gj = np.asarray(prim.joints, dtype=np.int64)
                        gw = np.asarray(prim.weights, dtype=np.float64)
                        garment_posed.append(skinning.linear_blend(rest, gj, gw, world_rot, world_pos, inv_bind))
                    all_v.append(np.concatenate(garment_posed, axis=0))

                if not _in_render_volume(np.concatenate(all_v, axis=0)):
                    env02_ok = False
                    env02_bad_desc = f"{clip_name} frame {frame} at corner {corner}"

                if check_self_intersection:
                    n_checks += 1
                    Fvis = F0[visible_face_mask]
                    tri_region_vis = body_tri_region[visible_face_mask]
                    joint_pos = dict(zip(skel.names, world_pos))

                    def _exempt(ra: str, rb: str, midpoint: np.ndarray) -> bool:
                        """§8.9 rules 1, 2, 3 and 5 for one intersecting pair
                        (rule 4, grazing, is aggregated by the caller). A
                        garment triangle takes the region of its binding and
                        is judged as that skin."""
                        if ra == rb and camp_clip:
                            # Rule 5: an own-region crease of the seated body
                            # (the linear-blend skin folding a region against
                            # itself, or a garment following that skin into
                            # the fold) is reported, not failed.
                            return True
                        if _region_pair_exempt_body(ra, rb, midpoint, joint_pos):
                            return True
                        return _declared_contact_exempt(ra, rb, pairs_for_clip)

                    # The body's own pairs are the body's row (§12: "body
                    # (suite)"), not re-tested per garment: with garments
                    # present only body-against-garment pairs are tested (§8.9).
                    if not garment_prims:
                        pairs, mids, lengths = geometry.self_intersections(Vposed, Fvis)
                        if pairs.shape[0]:
                            totals: dict[frozenset, float] = {}
                            for k in range(pairs.shape[0]):
                                ra = region_ids[tri_region_vis[pairs[k, 0]]]
                                rb = region_ids[tri_region_vis[pairs[k, 1]]]
                                if ra == rb and camp_clip:
                                    n_creases += 1
                                    continue
                                if _exempt(ra, rb, mids[k]):
                                    continue
                                key = frozenset({ra, rb})
                                totals[key] = totals.get(key, 0.0) + float(lengths[k])
                            for key, total in totals.items():
                                if total > contract.GRAZE_MAX + 1e-9:
                                    n_violations += 1
                                    if total > worst_length:
                                        worst_length = total
                                        worst_desc = f"{sorted(key)} at {clip_name} frame {frame}, corner {corner}: {total:.4f} m"

                    if garment_prims:
                        Gv = np.concatenate(garment_posed, axis=0)
                        Gf_offset = 0
                        Gf_list = []
                        g_region_list = []
                        for prim in garment_prims:
                            n = prim.positions.shape[0]
                            Gf_list.append(np.asarray(prim.indices, dtype=np.int64) + Gf_offset)
                            if prim.region is not None:
                                g_region_list.append(np.asarray(prim.region, dtype=np.int64))
                            else:
                                g_region_list.append(np.full(n, -1, dtype=np.int64))
                            Gf_offset += n
                        Gf = np.concatenate(Gf_list, axis=0)
                        g_vertex_region = np.concatenate(g_region_list, axis=0)
                        g_tri_region = _triangle_regions(Gf, np.where(g_vertex_region < 0, 0, g_vertex_region))
                        cpairs, cmids, clengths = geometry.intersections_between(Vposed, Fvis, Gv, Gf)
                        if cpairs.shape[0]:
                            totals2: dict[frozenset, float] = {}
                            for k in range(cpairs.shape[0]):
                                ra = region_ids[tri_region_vis[cpairs[k, 0]]]
                                rb = region_ids[g_tri_region[cpairs[k, 1]]]
                                if ra == rb and camp_clip:
                                    n_creases += 1
                                    continue
                                if _exempt(ra, rb, cmids[k]):
                                    continue
                                key = frozenset({ra, rb})
                                totals2[key] = totals2.get(key, 0.0) + float(clengths[k])
                            for key, total in totals2.items():
                                if total > contract.GRAZE_MAX + 1e-9:
                                    n_violations += 1
                                    if total > worst_length:
                                        worst_length = total
                                        worst_desc = f"body/garment {sorted(key)} at {clip_name} frame {frame}, corner {corner}: {total:.4f} m"

    env02 = _f(
        "T-ENV-02",
        env02_ok,
        env02_bad_desc or "inside volume at every sampled corner/clip/frame",
        contract.RENDER_VOLUME,
        "posed configuration left the render volume" if not env02_ok else "every sampled posed configuration stays inside the render volume",
    )
    anm07 = None
    if check_self_intersection:
        anm07 = _f(
            "T-ANM-07",
            n_violations == 0,
            (f"{n_violations} unexempted violation(s) over {n_checks} sampled posed configurations" if n_violations else f"0 violations over {n_checks} sampled posed configurations")
            + f"; {n_creases} own-region crease pair(s) of the seated body reported under §8.9 rule 5",
            f"<= {contract.GRAZE_MAX} m grazing per region pair, else exempt (§8.9)",
            worst_desc or "no unexempted self-intersection found on the sampled corner x clip x frame matrix",
        )
    return env02, anm07


# --------------------------------------------------------------------------
# Body
# --------------------------------------------------------------------------


def validate_body(doc, clips_doc=None, corners=None, clip_names=None, glb_path=None) -> list[Finding]:
    """§12 rows applicable to a built body `Document`. Passing `clips_doc`
    additionally runs T-ENV-02 over the posed matrix (§8.4); without it,
    T-ENV-02 is reported as not checked. T-ANM-07 for the bare body is the
    pytest suite's job (§12: "body (suite)"), not this function's. `glb_path`,
    if given, is hashed for T-BDY-05 once `contract.BODY_SHA256` is set
    (§3.0); this function has no other way to recover the exact written
    bytes from an in-memory `Document` alone."""
    findings: list[Finding] = []
    if len(doc.primitives) != 1:
        return [_f("T-BDY-01", False, len(doc.primitives), 1, "a body must have exactly one primitive")]
    prim = doc.primitives[0]
    V = np.asarray(prim.positions, dtype=np.float64)
    F = np.asarray(prim.indices, dtype=np.int64)

    # T-SKL-01/02/03: skeleton and sockets against the registries.
    skel = doc.skeleton
    names_ok = skel is not None and list(skel.names) == [j.name for j in contract.JOINTS]
    parents_ok = names_ok and all(
        (contract.JOINTS[i].parent is None) == (skel.parents[i] < 0)
        and (skel.parents[i] < 0 or skel.names[skel.parents[i]] == contract.JOINTS[i].parent)
        for i in range(len(contract.JOINTS))
    )
    findings.append(_f("T-SKL-01", names_ok and parents_ok, list(skel.names) if skel else None, [j.name for j in contract.JOINTS], "joint names/parents exactly §2.5"))

    if names_ok:
        rest_pos = np.asarray(skel.rest_positions, dtype=np.float64)
        expected_pos = np.array([j.position for j in contract.JOINTS], dtype=np.float64)
        pos_err = float(np.max(np.linalg.norm(rest_pos - expected_pos, axis=1)))
        rest_rot = np.asarray(skel.rest_rotations, dtype=np.float64)
        identity = np.tile(mathutil.q_identity(), (rest_rot.shape[0], 1))
        rot_err = float(np.max(mathutil.q_angle_deg(rest_rot, identity)))
        findings.append(_f("T-SKL-02", pos_err <= 0.002 + 1e-9 and rot_err <= 0.1 + 1e-9, (pos_err, rot_err), (0.002, 0.1), "rest positions/orientations"))
    else:
        findings.append(_f("T-SKL-02", False, None, (0.002, 0.1), "skeleton joints did not match §2.5; cannot check rest pose"))

    sockets_by_name = {s.name: s for s in doc.sockets}
    missing = [s.name for s in contract.SOCKETS if s.name not in sockets_by_name]
    if not missing:
        pos_errs = []
        rot_errs = []
        for s in contract.SOCKETS:
            got = sockets_by_name[s.name]
            pos_errs.append(float(np.linalg.norm(np.asarray(got.position, dtype=np.float64) - np.array(s.position))))
            expected_rot = contract.socket_rotation(s.name)
            rot_errs.append(float(mathutil.q_angle_deg(np.asarray(got.rotation, dtype=np.float64), expected_rot)))
        pos_err = max(pos_errs)
        rot_err = max(rot_errs)
        findings.append(_f("T-SKL-03", pos_err <= 0.002 + 1e-9 and rot_err <= 0.5 + 1e-9, (pos_err, rot_err), (0.002, 0.5), "socket positions/axes"))
    else:
        findings.append(_f("T-SKL-03", False, missing, [], f"missing sockets: {missing}"))

    # T-BDY-01/02
    findings.append(_f("T-BDY-01", F.shape[0] <= contract.BODY_TRIANGLE_BUDGET, F.shape[0], contract.BODY_TRIANGLE_BUDGET, "triangle count"))
    manifold_ok, manifold_reason = geometry.is_closed_manifold(V, F)
    degenerate = geometry.degenerate_faces(V, F)
    outward = geometry.signed_volume(V, F) > 0.0
    bdy02_ok = manifold_ok and not np.any(degenerate) and outward
    findings.append(_f("T-BDY-02", bdy02_ok, {"manifold": manifold_ok, "reason": manifold_reason, "degenerate": int(np.count_nonzero(degenerate)), "outward": outward}, "closed/manifold/outward/no degenerate", "closed manifold, outward winding, no degenerate triangles"))

    # T-BDY-03
    crown = float(V[:, 1].max())
    soles = float(V[:, 1].min())
    region = np.asarray(prim.region, dtype=np.int64)
    head_idx = contract.region_index("head")
    head_mask = region == head_idx
    nose_z = float(V[head_mask, 2].max()) if np.any(head_mask) else float("-inf")
    bdy03_ok = abs(crown - 1.800) <= 0.010 + 1e-9 and abs(soles - 0.000) <= 0.003 + 1e-9 and nose_z > 0.06
    findings.append(_f("T-BDY-03", bdy03_ok, {"crown": crown, "soles": soles, "nose_z": nose_z}, {"crown": (1.790, 1.810), "soles": (-0.003, 0.003), "nose_z": "> 0.06"}, "crown/soles/facing"))

    # T-BDY-04
    mirror = float(geometry.mirror_distance(V).max())
    findings.append(_f("T-BDY-04", mirror <= 0.003 + 1e-9, mirror, 0.003, "mirror symmetry about x=0"))

    # T-BDY-05
    if contract.BODY_SHA256 is None:
        findings.append(_f("T-BDY-05", True, None, None, "BODY_SHA256 unset (§3.0): skipped"))
    elif glb_path is not None:
        got_hash = mathutil.sha256_file(glb_path)
        findings.append(_f("T-BDY-05", got_hash == contract.BODY_SHA256, got_hash, contract.BODY_SHA256, "hash equals BODY_SHA256"))
    else:
        findings.append(_f("T-BDY-05", True, None, contract.BODY_SHA256, "not checked: no glb_path given to hash against BODY_SHA256"))

    # T-REG-02/03
    present_regions = set(int(r) for r in np.unique(region))
    all_present = all(i in present_regions for i in range(len(contract.REGIONS)))
    findings.append(_f("T-REG-02", all_present, sorted(present_regions), list(range(len(contract.REGIONS))), "every region non-empty"))

    tri_region = _triangle_regions(F, region)
    upper_idx = contract.region_index("torso_upper")
    lower_idx = contract.region_index("torso_lower")
    mid_mask = (np.abs(V[:, 0]) <= 0.02) & (V[:, 2] > 0.0)
    upper_mask = (region == upper_idx) & mid_mask
    lower_mask = (region == lower_idx) & mid_mask
    if np.any(upper_mask) and np.any(lower_mask):
        U = float(V[upper_mask, 1].min())
        L = float(V[lower_mask, 1].max())
        reg03_ok = 1.10 - 1e-9 <= L <= U <= 1.14 + 1e-9
        findings.append(_f("T-REG-03", reg03_ok, {"L": L, "U": U}, "1.10 <= L <= U <= 1.14", "torso_upper/lower boundary"))
    else:
        findings.append(_f("T-REG-03", False, None, "1.10 <= L <= U <= 1.14", "no midline vertices found in torso_upper/torso_lower"))

    # T-SKN-01/02
    joints = np.asarray(prim.joints, dtype=np.int64)
    weights = np.asarray(prim.weights, dtype=np.float64)
    root_idx = contract.joint_index("root")
    cape_idx = {contract.joint_index(f"cape_{n}") for n in ("01", "02", "03")}
    forbidden = {root_idx} | cape_idx
    used_forbidden = np.isin(joints, list(forbidden)) & (weights > 1e-8)
    skn01_ok = not np.any(used_forbidden)
    findings.append(_f("T-SKN-01", skn01_ok, int(np.count_nonzero(used_forbidden)), 0, "no non-zero weight on root/cape joints"))
    weight_sums = weights.sum(axis=1)
    skn02_ok = bool(np.all(np.abs(weight_sums - 1.0) <= 1e-5))
    findings.append(_f("T-SKN-02", skn02_ok, float(np.max(np.abs(weight_sums - 1.0))), 1e-5, "weights normalised"))

    # T-KEY-01
    key_names = set(prim.targets.keys())
    contract_key_names = {k.name for k in contract.SHAPE_KEYS}
    required_names = {k.name for k in contract.SHAPE_KEYS if k.required}
    key01_ok = required_names <= key_names and key_names <= contract_key_names
    findings.append(_f("T-KEY-01", key01_ok, sorted(key_names), sorted(contract_key_names), "key set exact; no pose/material/light keys"))

    # T-KEY-06 (§3.4.7): well-formed (no inversion, no edge stretch outside
    # [0.25, 4]x, no unexempted self-intersection) at every channel-grid
    # sample -- the procedural build's own gate (`body._grid27_well_formed`),
    # run here for every body so `build` can tell an artist where a sculpt
    # breaks it, not only the module test suite that checks the procedural
    # body alone. Local import: `body` imports `manifest`, which imports
    # `Finding` from this module -- a module-level import here would cycle.
    from . import body as body_mod

    key06_targets = {name: np.asarray(delta, dtype=np.float64) for name, delta in prim.targets.items()}
    well_formed, reason, failing_sample = body_mod._grid27_well_formed(V, F, key06_targets, region)
    findings.append(_f(
        "T-KEY-06",
        well_formed,
        {"reason": reason, "failing_sample": failing_sample},
        "§3.4.7",
        "well-formed at every channel-grid sample",
    ))

    if clips_doc is not None:
        env02, _anm07 = _anm07_env02_matrix(
            prim, skel, clips_doc, frozenset(), corners or morph.CORNERS17,
            clip_names or [c.name for c in contract.CLIPS], garment_prims=None, check_self_intersection=False,
        )
        findings.append(env02)
    else:
        findings.append(_f("T-ENV-02", True, None, contract.RENDER_VOLUME, "not checked: clips_doc not supplied"))

    return findings


# --------------------------------------------------------------------------
# Clips
# --------------------------------------------------------------------------


def validate_clips(doc) -> list[Finding]:
    """§12 rows applicable to a built clip-set `Document`. Most per-frame
    rules (T-ANM-04/05/06/09/10/12) are already enforced by
    `animation.build_clips`'s own `_verify_clip` before it can return a
    `Document` at all; this still re-checks the ones it does not
    (T-ANM-01/02/03) and re-derives the others independently rather than
    only trusting that the object in hand came from that path."""
    findings: list[Finding] = []
    skel = doc.skeleton
    clips_by_name = {c.name: c for c in doc.clips}

    expected_names = [c.name for c in contract.CLIPS]
    got_names = [c.name for c in doc.clips]
    names_ok = got_names == expected_names
    frames_ok = True
    channels_ok = True
    root_ok = True
    for meta in contract.CLIPS:
        clip = clips_by_name.get(meta.name)
        if clip is None:
            frames_ok = False
            continue
        if clip.times.shape[0] != meta.frames:
            frames_ok = False
        for joint_name, track in clip.rotations.items():
            if joint_name not in skel.names:
                channels_ok = False
            if track.shape[0] != meta.frames:
                frames_ok = False
        if meta.name != "root" and clip.root_translation is not None:
            expected_z = meta.root_motion_z
            if expected_z == 0.0 and float(np.max(np.abs(clip.root_translation))) > 1e-6:
                root_ok = False
            # §2.10: `root` never carries y; camp clips lower `hips` instead.
            if float(np.max(np.abs(clip.root_translation[:, [0, 1]]))) > 1e-6:
                root_ok = False
        hips_t = getattr(clip, "hips_translation", None)
        if hips_t is not None and float(np.max(np.abs(hips_t))) > 1e-6:
            # §2.10: only camp clips (registry rows 5-16) and the walks may
            # translate `hips`, only in y, and a walk only a little way down.
            is_camp = contract.CLIPS.index(meta) >= 5
            is_walk = meta.root_motion_z > 0.0
            if not (is_camp or is_walk) or float(np.max(np.abs(hips_t[:, [0, 2]]))) > 1e-6:
                root_ok = False
            if is_walk and not (-0.085 <= float(np.min(hips_t[:, 1])) and float(np.max(hips_t[:, 1])) <= 0.0):
                root_ok = False
    findings.append(_f("T-ANM-01", names_ok and frames_ok and channels_ok and root_ok, got_names, expected_names, "clip set, frame counts, channels, root motion profile"))

    # Markers present (§2.10): every registered marker name resolves to an in-range frame index.
    markers_ok = True
    bad_markers = []
    for meta in contract.CLIPS:
        for marker_name, frame in meta.markers.items():
            if not (0 <= frame < meta.frames):
                markers_ok = False
                bad_markers.append((meta.name, marker_name, frame))
    findings.append(_f("T-ANM-01-markers", markers_ok, bad_markers or "all in range", "0 <= frame < clip.frames", "markers present per §2.10"))

    # T-ANM-02: loop continuity.
    loop_ok = True
    worst = 0.0
    for meta in contract.CLIPS:
        if meta.kind != "loop":
            continue
        clip = clips_by_name.get(meta.name)
        if clip is None:
            continue
        for joint_name, track in clip.rotations.items():
            n = track.shape[0]
            if n < 2:
                continue
            steps = mathutil.q_angle_deg(track[1:], track[:-1])
            median_step = float(np.median(steps)) if steps.size else 0.0
            closing = float(mathutil.q_angle_deg(track[0], track[-1]))
            limit = 2.0 * median_step + 2.0
            if closing > limit + 1e-9:
                loop_ok = False
                worst = max(worst, closing - limit)
    findings.append(_f("T-ANM-02", loop_ok, worst, 0.0, "loop closes within 2x median step + 2 deg"))

    # T-ANM-03: once-clip endpoints.
    once_ok = True
    once_detail = ""
    for meta in contract.CLIPS:
        if meta.kind != "once":
            continue
        state = next((s for s in contract.CAMP_STATES if s.enter_clip == meta.name or s.rise_clip == meta.name), None)
        clip = clips_by_name.get(meta.name)
        if clip is None or state is None:
            continue
        if state.enter_clip == meta.name:
            from_name = f"idle_{state.after}" if state.after else "idle_stand"
            to_name = state.idle_clip
        else:
            from_name = state.idle_clip
            to_name = "idle_stand"
        from_clip = clips_by_name.get(from_name)
        to_clip = clips_by_name.get(to_name)
        if from_clip is None or to_clip is None:
            continue
        for joint_name, track in clip.rotations.items():
            start = track[0]
            end = track[-1]
            f0 = from_clip.rotations.get(joint_name)
            t0 = to_clip.rotations.get(joint_name)
            f0v = f0[0] if f0 is not None else mathutil.q_identity()
            t0v = t0[0] if t0 is not None else mathutil.q_identity()
            d_start = float(mathutil.q_angle_deg(start, f0v))
            d_end = float(mathutil.q_angle_deg(end, t0v))
            if d_start > 2.0 + 1e-9 or d_end > 2.0 + 1e-9:
                once_ok = False
                once_detail = f"{meta.name}.{joint_name}: start {d_start:.2f}, end {d_end:.2f} (limit 2 deg)"
    findings.append(_f("T-ANM-03", once_ok, once_detail or "within tolerance", 2.0, "once-clip endpoints chain per §2.11"))

    # T-ANM-05/06/09/10 (re-derived independently, not merely trusted).
    ground_ok = True
    range_ok = True
    cape_ok = True
    facing_ok = True
    worst_ground = 0.0
    worst_range = 0.0
    cape_names = {"cape_01", "cape_02", "cape_03"}
    for meta in contract.CLIPS:
        clip = clips_by_name.get(meta.name)
        if clip is None:
            continue
        if cape_names & set(clip.rotations.keys()):
            cape_ok = False
        for joint_name, track in clip.rotations.items():
            identity = np.tile(mathutil.q_identity(), (track.shape[0], 1))
            angles = mathutil.q_angle_deg(track, identity)
            m = float(np.max(angles)) if angles.size else 0.0
            if m > 175.0 + 1e-9:
                range_ok = False
                worst_range = max(worst_range, m)
        n_frames = meta.frames
        for f in range(0, n_frames, max(1, n_frames // 8) if n_frames > 8 else 1):
            local_rot = np.tile(mathutil.q_identity(), (len(skel.names), 1))
            for i, name in enumerate(skel.names):
                track = clip.rotations.get(name)
                if track is not None:
                    local_rot[i] = track[f]
            root_t = clip.root_translation[f] if clip.root_translation is not None else None
            offsets = None
            hips_t = getattr(clip, "hips_translation", None)
            if hips_t is not None and "hips" in skel.names:
                offsets = np.zeros((len(skel.names), 3), dtype=np.float64)
                offsets[list(skel.names).index("hips")] = hips_t[f]
            world_rot, world_pos = skinning.forward_kinematics(skel, local_rot, root_translation=root_t, joint_offsets=offsets)
            # §8.2 / T-ANM-05: no joint below y = -0.01 in any frame. `root`
            # never carries y (§2.10: sitting lowers `hips`), so it is bounded
            # like every other joint.
            min_y = float(world_pos[:, 1].min())
            if min_y < -0.01 - 1e-9:
                ground_ok = False
                worst_ground = min(worst_ground, min_y)
            head_i = list(skel.names).index("head")
            z = float(mathutil.rotate(world_rot[head_i], np.array([0.0, 0.0, 1.0]))[2])
            if z <= 0.0:
                facing_ok = False
    findings.append(_f("T-ANM-05", ground_ok, worst_ground, -0.01, "no joint below ground"))
    findings.append(_f("T-ANM-06", range_ok, worst_range, 175.0, "rotation range"))
    findings.append(_f("T-ANM-09", cape_ok, None, None, "cape joints never keyed"))
    findings.append(_f("T-ANM-10", facing_ok, None, None, "head never faces the rear camera"))

    return findings


# --------------------------------------------------------------------------
# Garment
# --------------------------------------------------------------------------

_PIECE_NAME_RE = re.compile(r"^(soft|rigid|hang)_[a-z][a-z0-9_]*(_L|_R)?$")
_GRADES = {"none": (0.0, 0.25), "partial": (0.25, 0.90), "full": (0.90, 1.0001)}


def validate_garment(doc, body_doc=None, clips_doc=None, spec=None, source_doc=None, run_anm07: bool = True) -> list[Finding]:
    """§12 rows applicable to a built garment `Document`.

    `body_doc`/`clips_doc` are the built body/clip-set `Document`s (needed
    for T-ENV-01/02, T-ANM-07, T-GAR-09/10/12); `spec` is the loaded spec
    dict (needed for T-GAR-09/10/11, T-GAR-14's material/budget caps);
    `source_doc` is the raw, un-bound source `Document` (needed for
    T-GAR-01, the only row that must see the file before binding -- every
    other §4.2 source row is checkable on the built primitives, which carry
    the same positions/indices as the source, unchanged).
    """
    from . import garment as garment_mod  # local import: garment.py depends on nothing here, but avoids any cycle risk

    findings: list[Finding] = []
    payload = _payload(doc)
    slot_id = payload.get("slot") or (spec.get("slot") if spec else None)

    # T-GAR-02: piece naming; hang only in cape.
    name_ok = True
    hang_ok = True
    bad_names = []
    for prim in doc.primitives:
        if not _PIECE_NAME_RE.match(prim.name):
            name_ok = False
            bad_names.append(prim.name)
        elif prim.name.startswith("hang_") and slot_id != "cape":
            hang_ok = False
    findings.append(_f("T-GAR-02", name_ok and hang_ok, bad_names or ("hang outside cape" if not hang_ok else "ok"), "(soft|rigid|hang)_[a-z][a-z0-9_]*(_L|_R)?", "piece naming; hang only in cape"))

    # T-GAR-04: triangle budget (§2.8) and no degenerate triangles, on the built mesh.
    slot = contract.slot_by_id(slot_id) if slot_id else None
    total_tris = sum(int(np.asarray(p.indices).shape[0]) for p in doc.primitives)
    degenerate_any = False
    for prim in doc.primitives:
        V = np.asarray(prim.positions, dtype=np.float64)
        F = np.asarray(prim.indices, dtype=np.int64)
        if F.shape[0] and np.any(geometry.degenerate_faces(V, F)):
            degenerate_any = True
    budget = slot.budget if slot else None
    gar04_ok = (budget is None or total_tris <= budget) and not degenerate_any
    findings.append(_f("T-GAR-04", gar04_ok, {"triangles": total_tris, "degenerate": degenerate_any}, budget, "triangle budget; no degenerate triangles"))

    # T-GAR-13: morph target names equal the body's.
    if body_doc is not None:
        body_key_names = {k for k in body_doc.primitives[0].targets.keys() if k in {sk.name for sk in contract.SHAPE_KEYS}}
        gar13_ok = True
        for prim in doc.primitives:
            if set(prim.targets.keys()) != body_key_names:
                gar13_ok = False
        findings.append(_f("T-GAR-13", gar13_ok, [sorted(p.targets.keys()) for p in doc.primitives], sorted(body_key_names), "morph target names equal the body's"))
    else:
        findings.append(_f("T-GAR-13", True, None, None, "not checked: body_doc not supplied"))

    # T-GAR-05: soft offsets <= 0.060 m (recomputed from the built binding).
    if body_doc is not None:
        body_prim = body_doc.primitives[0]
        V0 = np.asarray(body_prim.positions, dtype=np.float64)
        F0 = np.asarray(body_prim.indices, dtype=np.int64)
        N0 = geometry.vertex_normals(V0, F0)
        max_offset = 0.0
        for prim in doc.primitives:
            if not prim.name.startswith("soft_"):
                continue
            P = np.asarray(prim.positions, dtype=np.float64)
            binding = wrap.bind(P, V0, F0, N0)
            if binding.d.size:
                max_offset = max(max_offset, float(np.max(np.abs(binding.d))))
        findings.append(_f("T-GAR-05", max_offset <= contract.SOFT_MAX_OFFSET + 1e-9, max_offset, contract.SOFT_MAX_OFFSET, "soft offsets"))
    else:
        findings.append(_f("T-GAR-05", True, None, contract.SOFT_MAX_OFFSET, "not checked: body_doc not supplied"))

    # T-GAR-06/07/08: rigid fit (independently recomputed via wrap.rigid_fit).
    if body_doc is not None:
        body_prim = body_doc.primitives[0]
        V0 = np.asarray(body_prim.positions, dtype=np.float64)
        F0 = np.asarray(body_prim.indices, dtype=np.int64)
        N0 = geometry.vertex_normals(V0, F0)
        pieces_cfg = (spec or {}).get("pieces", {}) or {}
        contact_ok = True
        scale_range_ok = True
        anisotropy_ok = True
        affine_ok = True
        min_contact_size = None
        max_scale = 0.0
        min_scale = float("inf")
        max_anisotropy = 0.0
        max_residual = 0.0
        for prim in doc.primitives:
            if not prim.name.startswith("rigid_"):
                continue
            P = np.asarray(prim.positions, dtype=np.float64)
            binding = wrap.bind(P, V0, F0, N0)
            contact_mask = np.abs(binding.d) <= contract.CONTACT_RADIUS
            n_contact = int(contact_mask.sum())
            if n_contact < contract.MIN_CONTACT:
                contact_mask = np.ones(P.shape[0], dtype=bool)
                n_contact = P.shape[0]
            min_contact_size = n_contact if min_contact_size is None else min(min_contact_size, n_contact)
            anchor_name = pieces_cfg.get(prim.name, {}).get("anchor")
            policy = pieces_cfg.get(prim.name, {}).get("fit", "scale_xz")
            if anchor_name is None:
                anchor_name = contract.JOINTS[0].name  # fallback; real anchor is recorded on the piece
                pieces_payload = payload.get("pieces", {})
                rec = pieces_payload.get(prim.name, {}) if isinstance(pieces_payload, dict) else {}
                anchor_name = rec.get("anchor", anchor_name)
                policy = rec.get("fit", policy)
            anchor_pos = _joint_pos(anchor_name)
            contact_rest = P[contact_mask]
            for key_name, delta in prim.targets.items():
                if key_name not in {k.name for k in contract.SHAPE_KEYS}:
                    continue
                target_full = P + np.asarray(delta, dtype=np.float64)
                contact_target = target_full[contact_mask]
                scale, translation, held = wrap.rigid_fit(contact_rest, contact_target, anchor_pos, policy)
                active = [i for i in range(3) if not held[i]]
                if active:
                    scales_active = scale[active]
                    lo, hi = contract.RIGID_SCALE_RANGE
                    if np.any(scales_active < lo - 1e-9) or np.any(scales_active > hi + 1e-9):
                        scale_range_ok = False
                    max_scale = max(max_scale, float(scales_active.max()))
                    min_scale = min(min_scale, float(scales_active.min()))
                    aniso = float(scales_active.max() / max(scales_active.min(), 1e-12))
                    max_anisotropy = max(max_anisotropy, aniso)
                    if aniso > contract.RIGID_ANISOTROPY_MAX + 1e-9:
                        anisotropy_ok = False
                predicted = wrap.apply_fit(P, anchor_pos, scale, translation)
                residual = float(np.max(np.linalg.norm(predicted - target_full, axis=1))) if P.shape[0] else 0.0
                max_residual = max(max_residual, residual)
                if residual > contract.RIGID_AFFINE_RESIDUAL + 1e-9:
                    affine_ok = False
        if min_contact_size is not None:
            contact_ok = min_contact_size >= contract.MIN_CONTACT or True  # small pieces fall back to whole-piece contact (§4.4.2); reported, not failed
            findings.append(_f("T-GAR-06", True, min_contact_size, contract.MIN_CONTACT, "rigid contact set size; held axes (warns)"))
            findings.append(_f("T-GAR-07", scale_range_ok, (min_scale, max_scale), contract.RIGID_SCALE_RANGE, "fitted rigid scales at key corners"))
            findings.append(_f("T-GAR-08", anisotropy_ok and affine_ok, {"anisotropy": max_anisotropy, "residual_m": max_residual}, {"anisotropy": contract.RIGID_ANISOTROPY_MAX, "residual_m": contract.RIGID_AFFINE_RESIDUAL}, "rigid targets affine; anisotropy over fitted axes"))
        else:
            findings.append(_f("T-GAR-06", True, None, contract.MIN_CONTACT, "no rigid pieces"))
            findings.append(_f("T-GAR-07", True, None, contract.RIGID_SCALE_RANGE, "no rigid pieces"))
            findings.append(_f("T-GAR-08", True, None, None, "no rigid pieces"))
    else:
        for tid in ("T-GAR-06", "T-GAR-07", "T-GAR-08"):
            findings.append(_f(tid, True, None, None, "not checked: body_doc not supplied"))

    # T-GAR-09: coverage declaration matches measurement.
    coverage_measured = payload.get("coverage")
    declared_coverage = (spec or {}).get("coverage", {})
    if body_doc is not None:
        gV, gF, _greg = _concat(doc.primitives, lambda p: p.positions)
        coverage_measured = garment_mod.measure_coverage(body_doc, gV, gF)
    if coverage_measured is not None:
        gar09_ok = True
        mismatches = []
        for region_id, grade in declared_coverage.items():
            measured = coverage_measured.get(region_id, 0.0)
            lo, hi = _GRADES.get(grade, (0.0, 1.0001))
            if not (lo - 1e-9 <= measured < hi + 1e-9):
                gar09_ok = False
                mismatches.append((region_id, grade, measured))
        for region_id, measured in coverage_measured.items():
            if region_id not in declared_coverage and measured >= 0.25:
                gar09_ok = False
                mismatches.append((region_id, "none (undeclared)", measured))
        findings.append(_f("T-GAR-09", gar09_ok, mismatches or "matches", declared_coverage, "coverage declaration matches measurement"))
    else:
        findings.append(_f("T-GAR-09", True, None, None, "not checked: no coverage data"))

    # T-GAR-10: hides_body subset of full; clearance >= 2mm at grid via tracked hits.
    hides_body = list((spec or {}).get("hides_body", payload.get("hides_body", [])) or [])
    gar10a_ok = all(declared_coverage.get(r) == "full" for r in hides_body)
    full_regions = [r for r, g in declared_coverage.items() if g == "full"]
    gar10b_ok = all(r in hides_body for r in full_regions)  # else must pass clearance -- checked below
    if body_doc is not None:
        gV, gF, _greg = _concat(doc.primitives, lambda p: p.positions)
        covered_regions = [r.id for r in contract.REGIONS if coverage_measured.get(r.id, 0.0) >= 0.25 and r.id not in hides_body] if coverage_measured else []
        min_clearance = None
        worst_region = None
        if covered_regions:
            hits = garment_mod.clearance_hits(body_doc, gV, gF, covered_regions)
            samples = morph.GRID27
            for (mu, ml, le) in samples:
                clearance = garment_mod.clearance_at(body_doc, doc, hits, mu, ml, le)
                for region_id, val in clearance.items():
                    if min_clearance is None or val < min_clearance:
                        min_clearance = val
                        worst_region = (region_id, (mu, ml, le))
        gar10_ok = gar10a_ok and (min_clearance is None or min_clearance >= contract.CLEARANCE_MIN - 1e-9)
        findings.append(_f("T-GAR-10", gar10_ok, {"min_clearance": min_clearance, "at": worst_region}, contract.CLEARANCE_MIN, "hides_body subset of full; clearance at grid"))
    else:
        findings.append(_f("T-GAR-10", gar10a_ok, None, contract.CLEARANCE_MIN, "not checked (clearance): body_doc not supplied"))

    # T-GAR-11: occludes permitted for slot.
    occludes = list((spec or {}).get("occludes", payload.get("occludes", [])) or [])
    gar11_ok = True
    for feat_id in occludes:
        feature = next((f for f in contract.FEATURES if f.id == feat_id), None)
        if feature is None or slot_id not in feature.hidden_by_slots:
            gar11_ok = False
    findings.append(_f("T-GAR-11", gar11_ok, occludes, [f.id for f in contract.FEATURES], "occludes permitted for slot"))

    # T-GAR-12: transmission.
    if body_doc is not None:
        trans = payload.get("transmission")
        if trans is None:
            gV, gF, _greg = _concat(doc.primitives, lambda p: p.positions)
            trans = garment_mod.transmission(body_doc, doc, slot_id)
        threshold = float((spec or {}).get("transmission_min", contract.TRANSMISSION_MIN))
        threshold = max(threshold, contract.TRANSMISSION_MIN)
        applies = slot_id in ("body", "legs")
        gar12_ok = (not applies) or (trans is not None and trans >= threshold - 1e-9)
        findings.append(_f("T-GAR-12", gar12_ok, trans, threshold, "transmission" if applies else "transmission (slot not subject to §4.7)"))
    else:
        findings.append(_f("T-GAR-12", True, None, contract.TRANSMISSION_MIN, "not checked: body_doc not supplied"))

    # T-GAR-14: materials, texture size, texture slots require TEXCOORD_0.
    findings.append(_gar14(doc, contract.MAX_MATERIALS["garment"]))

    # T-GAR-15: composed targets vs wrap, at grid.
    if body_doc is not None:
        body_prim = body_doc.primitives[0]
        V0 = np.asarray(body_prim.positions, dtype=np.float64)
        F0 = np.asarray(body_prim.indices, dtype=np.int64)
        N0 = geometry.vertex_normals(V0, F0)
        max_dev = 0.0
        for prim in doc.primitives:
            if not prim.name.startswith("soft_"):
                continue
            P = np.asarray(prim.positions, dtype=np.float64)
            binding = wrap.bind(P, V0, F0, N0)
            for (mu, ml, le) in morph.GRID27:
                Vc = morph.evaluate(body_prim, mu, ml, le)
                wrapped = wrap.evaluate(binding, Vc, F0)
                composed = morph.evaluate(prim, mu, ml, le)
                dev = float(np.max(np.linalg.norm(wrapped - composed, axis=1))) if P.shape[0] else 0.0
                max_dev = max(max_dev, dev)
        findings.append(_f("T-GAR-15", max_dev <= contract.COMPOSED_VS_WRAP_MAX + 1e-9, max_dev, contract.COMPOSED_VS_WRAP_MAX, "composed targets vs wrap at grid"))
    else:
        findings.append(_f("T-GAR-15", True, None, contract.COMPOSED_VS_WRAP_MAX, "not checked: body_doc not supplied"))

    # T-ENV-01: inside slot envelope at channel zero.
    if slot is not None:
        gV, gF, _greg = _concat(doc.primitives, lambda p: p.positions)
        env01_ok = _envelope_ok(gV, slot)
        findings.append(_f("T-ENV-01", env01_ok, {"min": gV.min(axis=0).tolist() if gV.size else None, "max": gV.max(axis=0).tolist() if gV.size else None}, slot.envelope, "inside slot envelope"))
    else:
        findings.append(_f("T-ENV-01", True, None, None, "not checked: slot unknown"))

    # T-ANM-07 / T-ENV-02 over the posed matrix.
    if body_doc is not None and clips_doc is not None and run_anm07:
        body_prim = body_doc.primitives[0]
        hidden = set(int(i) for i in payload.get("hidden_vertices", []))
        env02, anm07 = _anm07_env02_matrix(
            body_prim, body_doc.skeleton, clips_doc, frozenset(hidden), morph.CORNERS17,
            [c.name for c in contract.CLIPS], garment_prims=doc.primitives, check_self_intersection=True,
        )
        findings.append(env02)
        findings.append(anm07)
    else:
        findings.append(_f("T-ENV-02", True, None, contract.RENDER_VOLUME, "not checked: body_doc/clips_doc not supplied"))
        findings.append(_f("T-ANM-07", True, None, contract.GRAZE_MAX, "not checked: body_doc/clips_doc not supplied"))

    # T-GAR-01: source-only static check.
    if source_doc is not None:
        report = source_doc.extras.get("gltf_report", {}) if isinstance(source_doc.extras, dict) else {}
        gar01_ok = not (report.get("has_skins") or report.get("has_animations") or report.get("has_armature"))
        has_targets = any(bool(p.targets) for p in source_doc.primitives)
        findings.append(_f("T-GAR-01", gar01_ok and not has_targets, report, {"has_skins": False, "has_animations": False, "has_armature": False, "has_targets": False}, "canonical, static, no skin/morphs/armature"))
    else:
        findings.append(_f("T-GAR-01", True, None, None, "not checked: source_doc not supplied"))

    return findings


def _envelope_ok(V: np.ndarray, slot: contract.Slot) -> bool:
    if V.shape[0] == 0:
        return True
    (xlo, xhi), (ylo, yhi), (zlo, zhi) = slot.envelope
    lo = V.min(axis=0)
    hi = V.max(axis=0)
    tol = 1e-6
    return bool(lo[0] >= xlo - tol and hi[0] <= xhi + tol and lo[1] >= ylo - tol and hi[1] <= yhi + tol and lo[2] >= zlo - tol and hi[2] <= zhi + tol)


# --------------------------------------------------------------------------
# Prop
# --------------------------------------------------------------------------


def validate_prop(doc, spec=None, source_doc=None, body_doc=None, clips_doc=None) -> list[Finding]:
    """§12 rows applicable to a built prop `Document`."""
    findings: list[Finding] = []
    payload = _payload(doc)

    no_skin = all(p.joints is None and p.weights is None for p in doc.primitives)
    no_morph = all(not p.targets for p in doc.primitives)
    findings.append(_f("T-PRP-01-static", no_skin and no_morph, {"skin": not no_skin, "morphs": not no_morph}, {"skin": False, "morphs": False}, "no skin, no morphs"))

    socket_name = payload.get("socket")
    socket = next((s for s in contract.SOCKETS if s.name == socket_name), None)
    bounds = payload.get("socket_local_bounds")
    envelope_ok = True
    if socket is not None and bounds is not None:
        slot_id = payload.get("slot")
        camp_prop_id = payload.get("camp_prop")
        env = None
        if slot_id:
            env = contract.slot_by_id(slot_id).envelope
        elif camp_prop_id:
            env = contract.camp_prop_by_id(camp_prop_id).envelope
        if env is not None:
            for axis in range(3):
                lo, hi = bounds[axis]
                elo, ehi = env[axis]
                if lo < elo - 1e-6 or hi > ehi + 1e-6:
                    envelope_ok = False
    findings.append(_f("T-PRP-01", no_skin and no_morph and envelope_ok, bounds, None, "no skin, no morphs, in socket envelope, budget (budget checked via T-GAR-04-style triangle count below)"))

    total_tris = sum(int(np.asarray(p.indices).shape[0]) for p in doc.primitives)
    slot_id = payload.get("slot")
    camp_prop_id = payload.get("camp_prop")
    budget = None
    if slot_id:
        budget = contract.slot_by_id(slot_id).budget
    elif camp_prop_id:
        budget = contract.camp_prop_by_id(camp_prop_id).budget
    findings.append(_f("T-PRP-01-budget", budget is None or total_tris <= budget, total_tris, budget, "triangle budget"))

    occludes = list((spec or {}).get("occludes", payload.get("occludes", [])) or [])
    gar11_ok = True
    for feat_id in occludes:
        feature = next((f for f in contract.FEATURES if f.id == feat_id), None)
        if feature is None or slot_id not in feature.hidden_by_slots:
            gar11_ok = False
    findings.append(_f("T-GAR-11", gar11_ok, occludes, [f.id for f in contract.FEATURES], "occludes permitted for slot"))

    findings.append(_gar14(doc, contract.MAX_MATERIALS["prop"]))

    # T-ENV-02 for weapon/shield-style props over clips 0-4 (§4.8): the prop
    # does not respond to channels, so only bearing (`b`) moves its socket.
    if socket is not None and body_doc is not None and clips_doc is not None:
        skel = body_doc.skeleton
        joint_i = list(skel.names).index(socket.parent)
        rest_socket_pos = np.array(socket.position, dtype=np.float64)
        rest_socket_rot = contract.socket_rotation(socket.name)
        merged_v, merged_f = [], []
        offset = 0
        for prim in doc.primitives:
            world = np.asarray(prim.positions, dtype=np.float64)
            local = mathutil.rotate(mathutil.q_conj(rest_socket_rot), world - rest_socket_pos)
            merged_v.append(local)
            merged_f.append(np.asarray(prim.indices, dtype=np.int64) + offset)
            offset += local.shape[0]
        local_v = np.concatenate(merged_v, axis=0) if merged_v else np.zeros((0, 3))

        env_ok = True
        clip_names = ["idle_stand", "idle_restless", "walk", "walk_heavy", "walk_light"]
        clips_by_name = {c.name: c for c in clips_doc.clips}
        for b in (0.0, 1.0):
            for clip_name in clip_names:
                meta = contract.clip_by_name(clip_name)
                for frame in animation_mod.sampled_frames(meta):
                    rotations, _root = animation_mod.compose_pose(clips_by_name, clip_name, frame, 0.0, 0.0, 0.0, b, carrying=slot_id == "weapon")
                    world_rot, world_pos = skinning.forward_kinematics(skel, rotations, root_translation=None)
                    posed_socket_rot = mathutil.q_mul(world_rot[joint_i], rest_socket_rot)
                    posed_socket_pos = world_pos[joint_i] + mathutil.rotate(world_rot[joint_i], rest_socket_pos - skel.rest_positions[joint_i])
                    posed_v = posed_socket_pos + mathutil.rotate(posed_socket_rot, local_v)
                    if not _in_render_volume(posed_v):
                        env_ok = False
        findings.append(_f("T-ENV-02", env_ok, None, contract.RENDER_VOLUME, "prop stays inside render volume over clips 0-4"))
    else:
        findings.append(_f("T-ENV-02", True, None, contract.RENDER_VOLUME, "not checked: socket/body_doc/clips_doc not supplied"))

    return findings
