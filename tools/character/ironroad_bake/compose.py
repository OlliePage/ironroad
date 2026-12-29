"""One frame of the dressed, posed character with occlusion and camp props
(design "The bake, frame by frame" steps 1-3, plan Task 4).

`Assets` bundles the body/clips/worn/camp-prop documents (each read once with
`gltf.read_glb`); `AppearanceState` bundles the channels, `(mu, ml, le, b)`
pose weights, aura tier and worn map for one appearance. `frame_geometry`
composes one `(clip, frame, yaw)` sample into two `Layer`s (`character`,
`props`) of `(V, F, normals, uvs, material_index)` batches plus a shared
material table, and the world-space sockets a caller needs to place the
sprite and its aura/props.
"""

from __future__ import annotations

from dataclasses import dataclass, field, replace
from functools import lru_cache
from pathlib import Path
from typing import Mapping, Optional

import numpy as np

from ironroad_character import animation, appearance, contract, geometry, gltf, mathutil, morph, occlusion, render, skinning
from . import png, raster

__all__ = [
    "Assets",
    "AppearanceState",
    "Rig",
    "Layer",
    "Batch",
    "load_assets",
    "build_rig",
    "appearance_state",
    "pose_body",
    "skin_primitive",
    "rigid_attach",
    "ironroad_fields",
    "worn_items_for_occlusion",
    "apply_occlusion",
    "camp_state_for_clip",
    "props_for_frame",
    "depth_bias",
    "Posed",
    "pose_frame",
    "facing",
    "frame_geometry",
]

# §13.15/§3.7 skin tone endpoints (design D4): weathering 0 -> lighter, 1 ->
# darker; speckled triangles get a further, deterministic darkening so the
# endpoints differ in texture as well as luminance.
SKIN_WEATHERED_0 = (0.82, 0.65, 0.55)
SKIN_WEATHERED_1 = (0.62, 0.45, 0.35)
_SKIN_SPECKLE_DARKEN = 0.94
_SKIN_ROUGHNESS = 0.85
_SKIN_SPECKLE_ROUGHNESS_LIFT = 0.05

_CAMP_PROP_IDS: tuple[str, ...] = tuple(p.id for p in contract.CAMP_PROPS)
_SOCKET_BY_NAME = {s.name: s for s in contract.SOCKETS}


# --------------------------------------------------------------------------
# Assets and appearance state
# --------------------------------------------------------------------------


@dataclass
class Assets:
    """Every built document a bake needs, read once (design "Inputs")."""

    body: gltf.Document
    clips: dict[str, gltf.AnimationClip]
    worn: dict[str, Optional[gltf.Document]]  # §2.8 slot id -> Document | None
    camp_props: dict[str, gltf.Document]  # §2.14 camp prop id -> Document


def _garment_or_prop_path(repo_root: Path, item_id: str) -> Path:
    garment_path = repo_root / "design" / "assets" / "character" / "garments" / item_id / f"{item_id}.glb"
    if garment_path.exists():
        return garment_path
    return repo_root / "design" / "assets" / "character" / "props" / item_id / f"{item_id}.glb"


def load_assets(repo_root: Path, worn: Mapping[str, Optional[str]]) -> Assets:
    """Read the body, clips, every non-empty worn item and every §2.14 camp prop
    (always loaded: the bake renders every camp clip regardless of appearance)."""
    repo_root = Path(repo_root)
    body = gltf.read_glb(repo_root / "design" / "assets" / "character" / "body" / "base_body.glb")
    clips_doc = gltf.read_glb(repo_root / "design" / "assets" / "character" / "body" / "clips.glb")
    clips = {c.name: c for c in clips_doc.clips}
    worn_docs: dict[str, Optional[gltf.Document]] = {}
    for slot in contract.SLOTS:
        item_id = worn.get(slot.id)
        worn_docs[slot.id] = gltf.read_glb(_garment_or_prop_path(repo_root, item_id)) if item_id else None
    camp_props = {
        pid: gltf.read_glb(repo_root / "design" / "assets" / "character" / "props" / pid / f"{pid}.glb") for pid in _CAMP_PROP_IDS
    }
    return Assets(body=body, clips=clips, worn=worn_docs, camp_props=camp_props)


@dataclass
class AppearanceState:
    """One appearance's derived pose/material/occlusion inputs (design
    "Inputs"): `mu, ml, le, b` are the geometry/pose channels divided by
    1000, exactly as `preview_dressed.py` derives them."""

    levels: dict[str, int]
    channels: dict[str, int]
    mu: float
    ml: float
    le: float
    b: float
    aura_tier: int
    worn: dict[str, Optional[str]]
    # Each primitive and its unposed shape at this appearance's own size, by `id(prim)`: the same in
    # every frame.
    rest_shapes: dict[int, tuple] = field(default_factory=dict, repr=False)


def appearance_state(levels: Mapping[str, int], worn: Mapping[str, Optional[str]]) -> AppearanceState:
    channels = appearance.channels_from_levels(levels)
    return AppearanceState(
        levels=dict(levels),
        channels=channels,
        mu=channels["mass_upper"] / 1000.0,
        ml=channels["mass_lower"] / 1000.0,
        le=channels["lean"] / 1000.0,
        b=channels["bearing"] / 1000.0,
        aura_tier=appearance.aura_tier(int(levels["prayer"])),
        worn=dict(worn),
    )


# --------------------------------------------------------------------------
# Rig (skeleton + inverse bind, cached once per body)
# --------------------------------------------------------------------------


@dataclass
class Rig:
    skel: gltf.Skeleton
    inv_bind: np.ndarray
    joint_index: dict[str, int]


def build_rig(body_doc: gltf.Document) -> Rig:
    skel = body_doc.skeleton
    inv_bind = skinning.inverse_bind(skel)
    joint_index = {name: i for i, name in enumerate(skel.names)}
    return Rig(skel=skel, inv_bind=inv_bind, joint_index=joint_index)


# --------------------------------------------------------------------------
# Step 1: pose
# --------------------------------------------------------------------------


def pose_body(
    clips: dict[str, gltf.AnimationClip], clip_name: str, frame: int, mu: float, ml: float, le: float, b: float, skel: gltf.Skeleton
) -> tuple[np.ndarray, np.ndarray]:
    """`(world_rot (J,4), world_pos (J,3))` for `clip_name` at `frame` (design step 1):
    `animation.compose_pose` -> `forward_kinematics` with the clip's `hips` offset, exactly as
    `preview_dressed.py` composes a pose. Root motion is zero in the bake (§1.6; `compose_pose`
    already returns a zero root translation)."""
    rot, root = animation.compose_pose(clips, clip_name, frame, mu, ml, le, b)
    clip = clips[clip_name]
    offsets = None
    if clip.hips_translation is not None:
        offsets = np.zeros((len(skel.names), 3), dtype=np.float64)
        offsets[skel.names.index("hips")] = clip.hips_translation[frame]
    return skinning.forward_kinematics(skel, rot, root_translation=root, joint_offsets=offsets)


def skin_primitive(prim, mu: float, ml: float, le: float, world_rot: np.ndarray, world_pos: np.ndarray, inv_bind: np.ndarray) -> np.ndarray:
    """Posed world-space positions of a skinned primitive (body or worn garment piece):
    `morph.evaluate` then `linear_blend`, matching `preview_dressed.py`."""
    P = morph.evaluate(prim, mu, ml, le)
    return skinning.linear_blend(P, prim.joints, prim.weights, world_rot, world_pos, inv_bind)


def _skin_worn(state: AppearanceState, prim, world_rot: np.ndarray, world_pos: np.ndarray, inv_bind: np.ndarray) -> np.ndarray:
    """`skin_primitive` at `state`'s own size, which is worked out once."""
    if id(prim) not in state.rest_shapes:
        state.rest_shapes[id(prim)] = (prim, morph.evaluate(prim, state.mu, state.ml, state.le))
    return skinning.linear_blend(state.rest_shapes[id(prim)][1], prim.joints, prim.weights, world_rot, world_pos, inv_bind)


def rigid_attach(positions: np.ndarray, parent_joint: str, world_rot: np.ndarray, world_pos: np.ndarray, joint_index: dict[str, int]) -> np.ndarray:
    """Posed world-space positions of a static (no-skin) prop primitive, rigidly carried by its
    socket's parent joint (design step 1): the prop's own build (`garment.build_prop`) already
    wrote its vertices in *rest* world space (the socket's rest position/rotation applied once).
    Every joint's rest orientation is the identity (§1.3), so the socket's rest-relative local
    transform onto the joint is translation-only (`positions - joint_rest_position`); posing it is
    that same offset rotated and translated by the joint's own posed transform:
    `posed = world_pos[j] + rotate(world_rot[j], positions - joint_rest_position)`."""
    j = joint_index[parent_joint]
    rest_pos = np.array(contract.joint_by_name(parent_joint).position, dtype=np.float64)
    return world_pos[j][None, :] + mathutil.rotate(world_rot[j], positions - rest_pos[None, :])


def _posed_socket_position(socket_name: str, world_rot: np.ndarray, world_pos: np.ndarray, joint_index: dict[str, int]) -> np.ndarray:
    socket = _SOCKET_BY_NAME[socket_name]
    return rigid_attach(np.array([socket.position], dtype=np.float64), socket.parent, world_rot, world_pos, joint_index)[0]


# --------------------------------------------------------------------------
# Step 2: occlusion
# --------------------------------------------------------------------------


def ironroad_fields(doc: gltf.Document) -> dict:
    """The built asset's own `extras.ironroad` fields (`id`, `slot`, `hidden_vertices`,
    `occludes`, `coverage`, ...): `gltf.write_glb` writes `asset.extras.ironroad` as
    `{"ironroad": doc.extras}`, and every builder in `garment.py` already sets
    `doc.extras = {"ironroad": {...fields...}}` before handing it to `write_glb` -- so a document
    read back from a built `.glb` carries its fields one level deeper than written
    (`doc.extras["ironroad"]["ironroad"]`), confirmed directly against the committed
    `tunic_linen.glb`'s raw JSON. This unwraps that extra level; falls back to the single-wrapped
    shape if a document is ever written without it, so this keeps working either way."""
    ir = doc.extras.get("ironroad", {})
    inner = ir.get("ironroad") if isinstance(ir, dict) else None
    return inner if isinstance(inner, dict) else ir


def worn_items_for_occlusion(assets: Assets) -> dict[str, Optional[occlusion.WornItem]]:
    out: dict[str, Optional[occlusion.WornItem]] = {}
    for slot, doc in assets.worn.items():
        if doc is None:
            out[slot] = None
            continue
        ir = ironroad_fields(doc)
        out[slot] = occlusion.WornItem(
            id=str(ir.get("id", slot)),
            slot=slot,
            hidden_vertices=tuple(int(v) for v in ir.get("hidden_vertices", ())),
            occludes=tuple(ir.get("occludes", ())),
            coverage=dict(ir.get("coverage", {})),
        )
    return out


def apply_occlusion(assets: Assets, aura_tier: int, camp_state: str) -> dict:
    """`occlusion.resolve` (§5) over `assets`'s worn set (design step 2)."""
    return occlusion.resolve(worn_items_for_occlusion(assets), aura_tier, camp_state)


def _drop_hidden_triangles(F: np.ndarray, hidden_vertices) -> np.ndarray:
    """Drop every triangle whose three vertices are all in `hidden_vertices` (design step 2)."""
    if not hidden_vertices:
        return F
    n_verts = int(F.max()) + 1 if F.size else 0
    hidden_mask = np.zeros(n_verts, dtype=bool)
    hidden_mask[np.array(sorted(hidden_vertices), dtype=np.int64)] = True
    all_hidden = hidden_mask[F[:, 0]] & hidden_mask[F[:, 1]] & hidden_mask[F[:, 2]]
    return F[~all_hidden]


# --------------------------------------------------------------------------
# Camp state ordinals for step 2 (occlusion's camp_state) and step 3
# (props_for_frame). Both walk the §2.11 `after` chain from a `once` clip's
# FROM state toward its TO state as markers are reached, but at two
# different grains, because they answer two different questions:
#
# - props_for_frame needs to know exactly which props are on screen, and
#   each of a clip's markers steps exactly one CAMP_STATES position (verified
#   by hand against every clip's markers and every state's own `props` set:
#   e.g. rise_camped's bedroll_in/fire_out/pack_up markers step
#   camped -> fire -> unpacked -> seated). Most markers change one prop's
#   visibility that way (fire_on/fire_out: fire; bedroll_out/bedroll_in:
#   bedroll); pack_down/pack_up are the exception -- each changes which of
#   *two* props is shown (pack_ground <-> pack_worn), since unpacked's and
#   seated/restless/standing's `props` sets differ in both. So `_props_ordinal`
#   steps once per marker reached; how many prop ids that step actually
#   toggles is just whatever the two adjacent states' `props` sets differ by.
#
# - camp_state_for_clip only feeds occlusion.resolve's single boolean
#   threshold ("camp_state >= seated" hides weapon/shield/pack_worn), so it
#   only needs ONE transition point, matching the design's literal wording
#   ("the state being left before the marker... and the state being entered
#   after", singular "the marker"): before the LAST marker (or the clip's
#   midpoint, for the one rise clip with none, rise_seated) it is the FROM
#   state; from there on, the TO state -- "standing" for every rise clip,
#   since a rise clip always ends at idle_stand (animation.py's own
#   endpoint rule), not wherever `_props_ordinal`'s per-marker walk would
#   otherwise land short of it.
#
# The design does not spell out either rule for a clip with more than one
# marker; this is this implementation's own resolution, reported as such.
# --------------------------------------------------------------------------

_CAMP_STATE_ORDER = {state.id: i for i, state in enumerate(contract.CAMP_STATES)}
_STATE_BY_IDLE_CLIP = {state.idle_clip: state for state in contract.CAMP_STATES}
_STATE_BY_ENTER_CLIP = {state.enter_clip: state for state in contract.CAMP_STATES if state.enter_clip and state.enter_clip != "crossfade"}
_STATE_BY_RISE_CLIP = {state.rise_clip: state for state in contract.CAMP_STATES if state.rise_clip and state.rise_clip != "crossfade"}


def _props_ordinal(clip_name: str, frame: int) -> int:
    idle_state = _STATE_BY_IDLE_CLIP.get(clip_name)
    if idle_state is not None:
        return _CAMP_STATE_ORDER[idle_state.id]

    enter_state = _STATE_BY_ENTER_CLIP.get(clip_name)
    if enter_state is not None:
        clip_meta = contract.clip_by_name(clip_name)
        from_ord = _CAMP_STATE_ORDER[enter_state.after]
        passed = sum(1 for m in clip_meta.markers.values() if m <= frame)
        return from_ord + passed

    rise_state = _STATE_BY_RISE_CLIP.get(clip_name)
    if rise_state is not None:
        clip_meta = contract.clip_by_name(clip_name)
        from_ord = _CAMP_STATE_ORDER[rise_state.id]
        passed = sum(1 for m in clip_meta.markers.values() if m <= frame)
        return from_ord - passed

    # Locomotion (walk, walk_heavy, walk_light) and anything else not tied to
    # a camp state: only ever happens while standing.
    return _CAMP_STATE_ORDER["standing"]


def _occlusion_ordinal(clip_name: str, frame: int) -> int:
    idle_state = _STATE_BY_IDLE_CLIP.get(clip_name)
    if idle_state is not None:
        return _CAMP_STATE_ORDER[idle_state.id]

    clip_meta = contract.clip_by_name(clip_name)
    markers = sorted(clip_meta.markers.values())
    cut = markers[-1] if markers else clip_meta.frames // 2

    enter_state = _STATE_BY_ENTER_CLIP.get(clip_name)
    if enter_state is not None:
        from_ord = _CAMP_STATE_ORDER[enter_state.after]
        to_ord = _CAMP_STATE_ORDER[enter_state.id]
        return to_ord if frame >= cut else from_ord

    rise_state = _STATE_BY_RISE_CLIP.get(clip_name)
    if rise_state is not None:
        from_ord = _CAMP_STATE_ORDER[rise_state.id]
        to_ord = _CAMP_STATE_ORDER["standing"]
        return to_ord if frame >= cut else from_ord

    return _CAMP_STATE_ORDER["standing"]


def camp_state_for_clip(clip_name: str, frame: int) -> str:
    """The §2.11 camp state id for `clip_name` at `frame` (design step 2), for
    `occlusion.resolve`'s threshold only -- see the module note above."""
    return contract.CAMP_STATES[_occlusion_ordinal(clip_name, frame)].id


# --------------------------------------------------------------------------
# Step 3: camp props
# --------------------------------------------------------------------------


def props_for_frame(clip_name: str, frame: int) -> tuple[bool, list[str]]:
    """`(worn_pack, ground_props)` for `clip_name` at `frame` (design step 3, §8.6):
    `worn_pack` is whether `pack_worn` shows at `socket_pack`; `ground_props` are the other
    §2.14 prop ids (in registry order) shown on the ground."""
    state = contract.CAMP_STATES[_props_ordinal(clip_name, frame)]
    worn_pack = "pack_worn" in state.props
    ground = [p for p in state.props if p != "pack_worn"]
    ground_ordered = [p.id for p in contract.CAMP_PROPS if p.id in ground]
    return worn_pack, ground_ordered


# --------------------------------------------------------------------------
# Step 4: depth bias
# --------------------------------------------------------------------------


def depth_bias(positions: np.ndarray, depth_mm: float, camera: render.Camera) -> np.ndarray:
    """`positions` nudged `depth_mm` millimetres toward the camera along its forward axis
    (design step 4): `forward` points away from the camera into the scene (`render.project`'s
    depth convention), so moving toward the camera subtracts along it."""
    if depth_mm == 0:
        return positions
    _, _, forward = render.camera_axes(camera.yaw_deg, camera.elevation_deg)
    return positions - (depth_mm / 1000.0) * forward[None, :]


# --------------------------------------------------------------------------
# Skin material (weathering lerp + deterministic speckle)
# --------------------------------------------------------------------------


def _lerp3(a: tuple[float, float, float], b: tuple[float, float, float], t: float) -> tuple[float, float, float]:
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


_SPECKLE_CELL_SIZE_M = 0.04


def _speckle_mask(V: np.ndarray, F: np.ndarray, weathering: float) -> np.ndarray:
    """Deterministic, spatially coherent speckle selection: triangle `t`'s decision is a FNV-1a
    hash of its own centroid, quantised to `_SPECKLE_CELL_SIZE_M` (4 cm) grid cells, so every
    triangle whose centroid lands in the same cell -- typically several, since the body's
    triangles are smaller than 4 cm -- agrees, reading as a few-centimetres-across blotch rather
    than per-triangle noise (found wrong against §3.7 in review: an earlier per-triangle-index hash
    was uncorrelated with position and read as static). The speckled fraction still scales with
    `weathering` (0..1); no randomness, no dependency on triangle order.

    Casting a negative `int64` cell coordinate to `uint64` reinterprets its two's-complement bit
    pattern (NumPy's documented behaviour for same-width integer casts) -- deterministic and
    portable, not reliant on any float rounding."""
    centroids = (V[F[:, 0]] + V[F[:, 1]] + V[F[:, 2]]) / 3.0
    cells = np.floor(centroids / _SPECKLE_CELL_SIZE_M).astype(np.int64)  # (M, 3)
    h = np.full(F.shape[0], np.uint64(0xCBF29CE484222325), dtype=np.uint64)
    for axis in range(3):
        lane = cells[:, axis].astype(np.uint64)
        for shift in range(0, 64, 8):
            byte = (lane >> np.uint64(shift)) & np.uint64(0xFF)
            h = (h ^ byte) * np.uint64(0x100000001B3)
    threshold = np.uint64(round(max(0.0, min(1.0, weathering)) * 1000))
    return (h % np.uint64(1000)) < threshold


def _body_skin_materials(weathering: float, le: float) -> tuple[raster.Material, raster.Material]:
    """§3.7: "stored as extras on the body's material: ironroad.weathering ... and
    ironroad.definition ... (equal to le)" -- `definition` is `le` directly, for both the
    unspeckled and speckled bands, not a stylistic per-band constant."""
    base = _lerp3(SKIN_WEATHERED_0, SKIN_WEATHERED_1, weathering)
    speckle = tuple(c * _SKIN_SPECKLE_DARKEN for c in base)
    return (
        raster.Material(base_color=(*base, 1.0), metallic=0.0, roughness=_SKIN_ROUGHNESS, texture_index=None, definition=le),
        raster.Material(base_color=(*speckle, 1.0), metallic=0.0, roughness=_SKIN_ROUGHNESS + _SKIN_SPECKLE_ROUGHNESS_LIFT, texture_index=None, definition=le),
    )


# --------------------------------------------------------------------------
# Material table (gltf material dict entries -> raster.Material)
# --------------------------------------------------------------------------


@dataclass
class Batch:
    V: np.ndarray
    F: np.ndarray
    normals: Optional[np.ndarray]
    uvs: Optional[np.ndarray]
    material_index: int
    depth_mm: float = 0.0  # still to be nudged toward the camera (step 4), by `facing`


@dataclass
class Layer:
    batches: list[Batch] = field(default_factory=list)
    materials: list[raster.Material] = field(default_factory=list)
    textures: list[np.ndarray] = field(default_factory=list)

    def add_material(self, mat: raster.Material) -> int:
        self.materials.append(mat)
        return len(self.materials) - 1

    def add_texture(self, decoded: np.ndarray) -> int:
        self.textures.append(decoded)
        return len(self.textures) - 1


@lru_cache(maxsize=64)
def _decoded(texture: bytes) -> np.ndarray:
    """A garment's texture, decoded once and not once a frame. Nobody writes to it."""
    return png.decode(texture)


def _material_index_for(layer: Layer, doc: gltf.Document, material_name: Optional[str], cache: dict) -> int:
    key = (id(doc), material_name)
    if key in cache:
        return cache[key]

    mat = doc.materials.get(material_name, {}) if material_name is not None else {}
    base_color = tuple(float(c) for c in mat.get("baseColorFactor", (1.0, 1.0, 1.0, 1.0)))
    metallic = float(mat.get("metallicFactor", 1.0))
    roughness = float(mat.get("roughnessFactor", 1.0))
    texture_bytes = mat.get("baseColorTexture")
    texture_index = None
    if texture_bytes is not None:
        texture_index = layer.add_texture(_decoded(texture_bytes))
    idx = layer.add_material(raster.Material(base_color=base_color, metallic=metallic, roughness=roughness, texture_index=texture_index, definition=1.0))
    cache[key] = idx
    return idx


# --------------------------------------------------------------------------
# Step 5: frame geometry
# --------------------------------------------------------------------------


@dataclass
class Posed:
    """One frame of one appearance before anyone looks at it: the same from every yaw."""

    character: Layer
    props: Layer
    sockets: dict[str, np.ndarray]
    halo_visible: bool
    coverage: dict


def _normals(V: np.ndarray, F: np.ndarray) -> Optional[np.ndarray]:
    """`geometry.vertex_normals`, bit for bit (`np.bincount` adds in the order `np.add.at` does), in a
    tenth of the time."""
    if not F.shape[0]:
        return None
    v0, v1, v2 = V[F[:, 0]], V[F[:, 1]], V[F[:, 2]]
    faces = np.tile(np.cross(v1 - v0, v2 - v0), (3, 1))
    corners = F.T.reshape(-1)
    summed = np.stack([np.bincount(corners, weights=faces[:, axis], minlength=V.shape[0]) for axis in range(3)], axis=1)
    length = np.linalg.norm(summed, axis=1, keepdims=True)
    return summed / np.where(length < geometry._EPS, 1.0, length)


def pose_frame(assets: Assets, rig: Rig, state: AppearanceState, clip_name: str, frame: int) -> Posed:
    """Everything about one frame that does not depend on where it is seen from."""
    world_rot, world_pos = pose_body(assets.clips, clip_name, frame, state.mu, state.ml, state.le, state.b, rig.skel)

    camp_state = camp_state_for_clip(clip_name, frame)
    occl = apply_occlusion(assets, state.aura_tier, camp_state)
    hidden_vertices = occl["hidden_vertices"]
    hidden_props = occl["hidden_props"]

    character = Layer()
    props_layer = Layer()
    material_cache: dict = {}

    # Body: two batches (unspeckled / speckled), same posed vertex array,
    # disjoint triangle subsets (design step 5's "material_index" is one
    # value per batch; the per-triangle speckle is expressed as two batches
    # sharing one V, matching that shape rather than a per-triangle array).
    body_prim = assets.body.primitives[0]
    body_V = _skin_worn(state, body_prim, world_rot, world_pos, rig.inv_bind)
    body_F_all = _drop_hidden_triangles(np.asarray(body_prim.indices, dtype=np.int64), hidden_vertices)
    body_normals = _normals(body_V, body_F_all)
    skin_mat, speckle_mat = _body_skin_materials(state.channels["weathering"] / 1000.0, state.le)
    skin_idx = character.add_material(skin_mat)
    speckle_idx = character.add_material(speckle_mat)
    if body_F_all.shape[0]:
        mask = _speckle_mask(body_V, body_F_all, state.channels["weathering"] / 1000.0)
        F_base, F_speckle = body_F_all[~mask], body_F_all[mask]
        if F_base.shape[0]:
            character.batches.append(Batch(V=body_V, F=F_base, normals=body_normals, uvs=None, material_index=skin_idx))
        if F_speckle.shape[0]:
            character.batches.append(Batch(V=body_V, F=F_speckle, normals=body_normals, uvs=None, material_index=speckle_idx))

    # Worn equipment: garments (skinned) and props (rigid), minus any prop
    # hidden by occlusion (weapon/shield from "seated" on).
    for slot_id, doc in assets.worn.items():
        if doc is None:
            continue
        if slot_id in hidden_props:
            continue
        slot_depth_mm = contract.slot_by_id(slot_id).depth_mm
        for prim in doc.primitives:
            if prim.joints is not None:
                V = _skin_worn(state, prim, world_rot, world_pos, rig.inv_bind)
            else:
                socket_name = doc.sockets[0].name if doc.sockets else contract.slot_by_id(slot_id).sockets[0]
                V = rigid_attach(np.asarray(prim.positions, dtype=np.float64), _SOCKET_BY_NAME[socket_name].parent, world_rot, world_pos, rig.joint_index)
            F = np.asarray(prim.indices, dtype=np.int64)
            mat_idx = _material_index_for(character, doc, prim.material, material_cache)
            character.batches.append(Batch(V=V, F=F, normals=_normals(V, F), uvs=prim.texcoords, material_index=mat_idx, depth_mm=slot_depth_mm))

    # Camp props: pack_worn in the character layer at socket_pack; ground
    # props in the props layer at their own root-child socket. A cape hides
    # pack_worn (occlusion.resolve already says so via hidden_props, §5 step
    # 3, §13.14: a worn pack would draw under/through a cape).
    worn_pack, ground_props = props_for_frame(clip_name, frame)
    if "pack_worn" in hidden_props:
        worn_pack = False
    camp_prop_ids = ["pack_worn"] + list(ground_props) if worn_pack else list(ground_props)
    for prop_id in camp_prop_ids:
        doc = assets.camp_props[prop_id]
        prop_meta = contract.camp_prop_by_id(prop_id)
        target_layer = character if prop_id == "pack_worn" else props_layer
        target_cache: dict = material_cache if prop_id == "pack_worn" else {}
        for prim in doc.primitives:
            socket_name = doc.sockets[0].name if doc.sockets else prop_meta.socket
            V = rigid_attach(np.asarray(prim.positions, dtype=np.float64), _SOCKET_BY_NAME[socket_name].parent, world_rot, world_pos, rig.joint_index)
            F = np.asarray(prim.indices, dtype=np.int64)
            mat_idx = _material_index_for(target_layer, doc, prim.material, target_cache)
            target_layer.batches.append(Batch(V=V, F=F, normals=_normals(V, F), uvs=prim.texcoords, material_index=mat_idx, depth_mm=prop_meta.depth_mm))

    sockets = {
        "ground": _posed_socket_position("socket_ground", world_rot, world_pos, rig.joint_index),
        "halo": _posed_socket_position("socket_halo", world_rot, world_pos, rig.joint_index),
        "pet": _posed_socket_position("socket_pet", world_rot, world_pos, rig.joint_index),
        "fire": _posed_socket_position("socket_fire", world_rot, world_pos, rig.joint_index),
        "bedroll": _posed_socket_position("socket_bedroll", world_rot, world_pos, rig.joint_index),
        "pack_ground": _posed_socket_position("socket_pack_ground", world_rot, world_pos, rig.joint_index),
    }

    return Posed(character=character, props=props_layer, sockets=sockets, halo_visible=occl["halo_visible"], coverage=occl["coverage"])


def facing(posed: Posed, camera: render.Camera) -> dict:
    """`posed` as `camera` sees it (design step 4: each slot nudged toward the camera). A slot is moved
    whole, so its normals stay as they are."""

    def seen(layer: Layer) -> Layer:
        batches = [replace(b, V=depth_bias(b.V, b.depth_mm, camera), depth_mm=0.0) for b in layer.batches]
        return Layer(batches=batches, materials=layer.materials, textures=layer.textures)

    return {
        "character": seen(posed.character),
        "props": seen(posed.props) if posed.props.batches else None,
        "sockets": posed.sockets,
        "halo_visible": posed.halo_visible,
        "coverage": posed.coverage,
    }


def frame_geometry(assets: Assets, rig: Rig, state: AppearanceState, clip_name: str, frame: int, yaw_deg: float, profile) -> dict:
    """One frame's full geometry (design step 5): `{"character": Layer, "props": Layer | None,
    "sockets": {"ground"|"halo"|"pet"|"fire"|"bedroll"|"pack_ground": (3,) world position},
    "halo_visible": bool, "coverage": dict}`. The bake poses once for all yaws with `pose_frame`."""
    camera = render.Camera(yaw_deg=yaw_deg, elevation_deg=profile.elevation_deg, pixels_per_metre=profile.pixels_per_metre)
    return facing(pose_frame(assets, rig, state, clip_name, frame), camera)
