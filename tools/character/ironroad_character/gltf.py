"""A minimal glTF 2.0 binary (`.glb`) reader and writer (contract §1.5, §4.2).

This module knows nothing about the character contract's registries (§2); it
is a small, general-purpose glTF-binary codec built around the `Document`
model the rest of the pipeline shares. `write_glb` produces spec-conformant
files (one 4-byte-aligned buffer, `float32` attributes, `LINEAR` samplers,
`asset.extras.ironroad`, a skin with `inverseBindMatrices` when a skeleton is
present). `read_glb` is deliberately more permissive: it must also read
static meshes exported by third-party tools (Blender in particular) that
carry none of this package's own markers -- a node hierarchy with ordinary
TRS transforms, several materials on one node (one glTF mesh with several
primitives), `uint16` or `uint32` indices, and meshes with no normals.

**`extras` round-trip.** `Document.extras` is written verbatim to
`asset.extras.ironroad` (nothing is added on the way out). Reading back adds
information a writer cannot know in advance, so `read_glb` returns
`extras = {"ironroad": <whatever was under asset.extras.ironroad, or {} if
absent>, "gltf_report": {...}}`. `gltf_report` is this module's compliance
report -- exactly what T-GAR-01 and T-GAR-14 need to check a garment/prop
*source* file without any contract-level parsing:

    has_skins          bool  -- the file defines at least one glTF skin
    has_animations     bool  -- the file defines at least one glTF animation
    has_armature       bool  -- has_skins, OR the node tree contains a
                                 connected run of 3+ nodes whose entire
                                 subtrees carry no mesh anywhere (the shape a
                                 Blender Armature's bones export as even when,
                                 unusually, nothing is skinned to them). A
                                 mesh-less *grouping* node over real meshes
                                 (§4.2, T-GAR-02) does not count: its subtree
                                 bottoms out in a mesh, so it is not mistaken
                                 for a bone chain
    byte_size          int   -- size in bytes of the file read from disk
    material_count     int   -- len(gltf["materials"]) as written in the file,
                                 i.e. before same-named materials collapse
                                 into one `Document.materials` key
    extensions_used     list -- sorted union of top-level `extensionsUsed`,
                                 `extensionsRequired`, and every material's
                                 own `extensions` keys (§4.2 forbids all of
                                 them; empty when the file uses none)
    extra_texture_slots dict -- {material_name: [texture_slot, ...]} for
                                 texture-bearing keys outside the three §4.2
                                 permits (baseColorTexture,
                                 metallicRoughnessTexture, normalTexture) --
                                 e.g. emissiveTexture, occlusionTexture, or
                                 anything from an extension; omitted for a
                                 material with none
    texture_dimensions dict  -- {material_name: {texture_slot: (w, h) | None}}
                                 for every texture slot found on a material
                                 (the three permitted ones and any extra
                                 slot above), decoded from the PNG's own
                                 IHDR chunk; `None` means the slot has an
                                 image that is not a PNG (distinct from the
                                 slot being absent, which omits the key
                                 entirely)

A round trip through this module's own writer never sets `has_armature`,
`has_skins` or `has_animations` incorrectly for a *static* document (no
skeleton, no clips): those flags come out `False`.

Primitive.extras round-trips through the glTF mesh-primitive's own `extras`
member, under the same `"ironroad"` key, `{}` when absent.

`TEXCOORD_0` is carried as `Primitive.texcoords`: `(N, 2)` float, glTF's own
orientation (u right, v down from the image's top-left), read as `FLOAT` or
normalised `UNSIGNED_BYTE`/`UNSIGNED_SHORT` and written back as `FLOAT`. Like
`normals`, mixed presence across one node's glTF primitives drops it (`None`)
for that node's merged `Primitive`.
"""

from __future__ import annotations

import json
import struct
from dataclasses import dataclass, field
from pathlib import Path
from typing import Mapping

import numpy as np

from . import mathutil

__all__ = [
    "Primitive",
    "Skeleton",
    "SocketNode",
    "AnimationClip",
    "Document",
    "write_glb",
    "read_glb",
]

# --------------------------------------------------------------------------
# glTF constants
# --------------------------------------------------------------------------

_GLB_MAGIC = 0x46546C67  # b"glTF"
_GLTF_VERSION = 2
_CHUNK_TYPE_JSON = 0x4E4F534A  # b"JSON"
_CHUNK_TYPE_BIN = 0x004E4942  # b"BIN\0"

_COMPONENT_TYPE_UBYTE = 5121
_COMPONENT_TYPE_SHORT = 5122
_COMPONENT_TYPE_USHORT = 5123
_COMPONENT_TYPE_UINT = 5125
_COMPONENT_TYPE_FLOAT = 5126

_NUMPY_FOR_COMPONENT = {
    5120: np.int8,
    5121: np.uint8,
    5122: np.int16,
    5123: np.uint16,
    5125: np.uint32,
    5126: np.float32,
}

_COMPONENTS_FOR_TYPE = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}

_MODE_TRIANGLES = 4

_PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"


# --------------------------------------------------------------------------
# Document model
# --------------------------------------------------------------------------


@dataclass
class Primitive:
    """One mesh, one material: `positions`/`indices` always in world space."""

    name: str
    positions: np.ndarray  # (N, 3) float64, world space
    indices: np.ndarray  # (M, 3) int64, triangle list
    normals: np.ndarray | None = None  # (N, 3) float64, world space, unit length
    texcoords: np.ndarray | None = None  # (N, 2) float64, glTF convention: u right, v down from the image's top-left; carried verbatim, never flipped
    joints: np.ndarray | None = None  # (N, 4) int, indices into Skeleton.names
    weights: np.ndarray | None = None  # (N, 4) float64, rows sum to 1
    targets: dict[str, np.ndarray] = field(default_factory=dict)  # name -> (N, 3) float64 delta, insertion order
    region: np.ndarray | None = None  # (N,) uint8
    material: str | None = None  # key into Document.materials
    extras: dict = field(default_factory=dict)


@dataclass
class Skeleton:
    """The joint hierarchy, rest pose given in world space."""

    names: list[str]
    parents: list[int]  # -1 for a root
    rest_positions: np.ndarray  # (J, 3) float64, world space
    rest_rotations: np.ndarray  # (J, 4) float64, world space, xyzw


@dataclass
class SocketNode:
    """A named attachment point, rest pose given in world space."""

    name: str
    parent: str  # a Skeleton joint name
    position: np.ndarray  # (3,) float64, world space
    rotation: np.ndarray  # (4,) float64, world space, xyzw


@dataclass
class AnimationClip:
    name: str
    rotations: dict[str, np.ndarray]  # joint name -> (F, 4) float64
    root_translation: np.ndarray | None  # (F, 3) float64 or None
    times: np.ndarray  # (F,) float64, seconds
    # (F, 3) float64 or None: the `hips` joint's additional local translation
    # per frame (contract §2.10: camp clips lower the pelvis through `hips`,
    # never `root`). Stored in the file as the hips node's absolute local
    # translation channel (rest offset + this).
    hips_translation: np.ndarray | None = None


@dataclass
class Document:
    primitives: list[Primitive]
    skeleton: Skeleton | None
    sockets: list[SocketNode]
    clips: list[AnimationClip]
    extras: dict
    materials: dict[str, dict]  # name -> {baseColorFactor, metallicFactor, roughnessFactor,
    #                                       baseColorTexture, metallicRoughnessTexture, normalTexture}
    #                            texture values are raw PNG bytes or None.


# --------------------------------------------------------------------------
# Writer
# --------------------------------------------------------------------------


def write_glb(doc: Document, path) -> None:
    """Write `doc` as a glTF 2.0 binary file at `path` (contract §1.5, §4.2)."""

    buf = bytearray()
    accessors: list[dict] = []
    buffer_views: list[dict] = []

    def _pad4() -> None:
        while len(buf) % 4 != 0:
            buf.append(0)

    def add_buffer_view(data: bytes, target: int | None = None) -> int:
        _pad4()
        offset = len(buf)
        buf.extend(data)
        bv: dict = {"buffer": 0, "byteOffset": offset, "byteLength": len(data)}
        if target is not None:
            bv["target"] = target
        buffer_views.append(bv)
        return len(buffer_views) - 1

    def add_accessor(array: np.ndarray, component_type: int, type_: str, *, target: int | None = None, minmax: bool = False) -> int:
        dtype = _NUMPY_FOR_COMPONENT[component_type]
        arr = np.ascontiguousarray(array, dtype=dtype)
        count = arr.shape[0] if arr.ndim > 0 else 1
        bv = add_buffer_view(arr.tobytes(), target)
        acc: dict = {"bufferView": bv, "componentType": component_type, "count": int(count), "type": type_}
        if minmax:
            flat = arr.reshape(count, -1).astype(np.float64)
            acc["min"] = flat.min(axis=0).tolist()
            acc["max"] = flat.max(axis=0).tolist()
        accessors.append(acc)
        return len(accessors) - 1

    nodes: list[dict] = []
    node_index_by_joint: dict[str, int] = {}
    joint_node_indices: list[int] = []
    roots: list[int] = []

    if doc.skeleton is not None:
        skel = doc.skeleton
        j_count = len(skel.names)
        children_lists: list[list[int]] = [[] for _ in range(j_count)]
        for i, p in enumerate(skel.parents):
            if p >= 0:
                children_lists[p].append(i)
        for i in range(j_count):
            p = skel.parents[i]
            if p < 0:
                local_t = skel.rest_positions[i]
                local_r = skel.rest_rotations[i]
                roots.append(i)
            else:
                pr = skel.rest_rotations[p]
                pt = skel.rest_positions[p]
                pr_conj = mathutil.q_conj(pr)
                local_r = mathutil.q_mul(pr_conj, skel.rest_rotations[i])
                local_t = mathutil.rotate(pr_conj, skel.rest_positions[i] - pt)
            node: dict = {
                "name": skel.names[i],
                "translation": [float(v) for v in local_t],
                "rotation": [float(v) for v in local_r],
                "extras": {"ironroad": {"role": "joint"}},
            }
            if children_lists[i]:
                node["children"] = list(children_lists[i])
            nodes.append(node)
            node_index_by_joint[skel.names[i]] = i
        joint_node_indices = list(range(j_count))

    orphan_socket_roots: list[int] = []
    for sock in doc.sockets:
        parent_idx = node_index_by_joint.get(sock.parent)
        if parent_idx is not None and doc.skeleton is not None:
            pr = doc.skeleton.rest_rotations[parent_idx]
            pt = doc.skeleton.rest_positions[parent_idx]
            pr_conj = mathutil.q_conj(pr)
            local_r = mathutil.q_mul(pr_conj, np.asarray(sock.rotation, dtype=np.float64))
            local_t = mathutil.rotate(pr_conj, np.asarray(sock.position, dtype=np.float64) - pt)
        else:
            local_r = np.asarray(sock.rotation, dtype=np.float64)
            local_t = np.asarray(sock.position, dtype=np.float64)
        node = {
            "name": sock.name,
            "translation": [float(v) for v in local_t],
            "rotation": [float(v) for v in local_r],
            "extras": {"ironroad": {"role": "socket", "parent": sock.parent}},
        }
        idx = len(nodes)
        nodes.append(node)
        if parent_idx is not None:
            nodes[parent_idx].setdefault("children", []).append(idx)
        else:
            orphan_socket_roots.append(idx)

    # Materials (built before mesh primitives so primitives can reference their index).
    materials_json: list[dict] = []
    images_json: list[dict] = []
    textures_json: list[dict] = []
    material_index: dict[str, int] = {}

    def add_texture(png_bytes: bytes) -> int:
        bv = add_buffer_view(png_bytes)
        img_idx = len(images_json)
        images_json.append({"bufferView": bv, "mimeType": "image/png"})
        tex_idx = len(textures_json)
        textures_json.append({"source": img_idx})
        return tex_idx

    for name, mat in doc.materials.items():
        material_index[name] = len(materials_json)
        pbr: dict = {
            "baseColorFactor": [float(v) for v in mat.get("baseColorFactor", (1.0, 1.0, 1.0, 1.0))],
            "metallicFactor": float(mat.get("metallicFactor", 1.0)),
            "roughnessFactor": float(mat.get("roughnessFactor", 1.0)),
        }
        entry: dict = {"name": name, "pbrMetallicRoughness": pbr}
        if mat.get("baseColorTexture") is not None:
            pbr["baseColorTexture"] = {"index": add_texture(mat["baseColorTexture"])}
        if mat.get("metallicRoughnessTexture") is not None:
            pbr["metallicRoughnessTexture"] = {"index": add_texture(mat["metallicRoughnessTexture"])}
        if mat.get("normalTexture") is not None:
            entry["normalTexture"] = {"index": add_texture(mat["normalTexture"])}
        if mat.get("extras"):
            # Contract §3.7: material inputs live in the material's own extras.
            entry["extras"] = dict(mat["extras"])
        materials_json.append(entry)

    # Mesh nodes: one node (+ mesh) per distinct Primitive.name, one glTF
    # mesh-primitive per Primitive within that group (§4.3's "one Primitive
    # per material, same node name" written back out the same shape it is
    # read).
    groups: dict[str, list[Primitive]] = {}
    order: list[str] = []
    for prim in doc.primitives:
        if prim.name not in groups:
            groups[prim.name] = []
            order.append(prim.name)
        groups[prim.name].append(prim)

    meshes_json: list[dict] = []
    mesh_node_indices: list[int] = []
    skin_index: int | None = None
    if doc.skeleton is not None and any(p.joints is not None for p in doc.primitives):
        skel = doc.skeleton
        ibm_rows = []
        for i in range(len(skel.names)):
            r = skel.rest_rotations[i]
            t = skel.rest_positions[i]
            rot = mathutil.q_to_matrix(r)
            rot_t = rot.T
            inv_t = -(rot_t @ t)
            m = np.eye(4, dtype=np.float64)
            m[:3, :3] = rot_t
            m[:3, 3] = inv_t
            ibm_rows.append(m.T.reshape(16))  # column-major flatten (glTF matrix convention)
        ibm_acc = add_accessor(np.stack(ibm_rows, axis=0), _COMPONENT_TYPE_FLOAT, "MAT4")
        skin_index = 0
        skin_json = {"joints": list(joint_node_indices), "inverseBindMatrices": ibm_acc}

    for name in order:
        group = groups[name]
        gltf_prims = []
        mesh_extras: dict = {}
        for prim in group:
            attributes: dict[str, int] = {}
            attributes["POSITION"] = add_accessor(prim.positions, _COMPONENT_TYPE_FLOAT, "VEC3", target=34962, minmax=True)
            if prim.normals is not None:
                attributes["NORMAL"] = add_accessor(prim.normals, _COMPONENT_TYPE_FLOAT, "VEC3", target=34962)
            if prim.texcoords is not None:
                attributes["TEXCOORD_0"] = add_accessor(prim.texcoords, _COMPONENT_TYPE_FLOAT, "VEC2", target=34962)
            if prim.joints is not None:
                attributes["JOINTS_0"] = add_accessor(prim.joints, _COMPONENT_TYPE_USHORT, "VEC4", target=34962)
            if prim.weights is not None:
                attributes["WEIGHTS_0"] = add_accessor(prim.weights, _COMPONENT_TYPE_FLOAT, "VEC4", target=34962)
            if prim.region is not None:
                attributes["_IR_REGION"] = add_accessor(prim.region, _COMPONENT_TYPE_UBYTE, "SCALAR", target=34962)
            idx_acc = add_accessor(np.asarray(prim.indices, dtype=np.int64).reshape(-1), _COMPONENT_TYPE_UINT, "SCALAR", target=34963)
            gltf_prim: dict = {"attributes": attributes, "indices": idx_acc, "mode": _MODE_TRIANGLES}
            if prim.material is not None:
                gltf_prim["material"] = material_index[prim.material]
            if prim.targets:
                target_list = []
                target_names = list(prim.targets.keys())
                for target_name in target_names:
                    delta_acc = add_accessor(prim.targets[target_name], _COMPONENT_TYPE_FLOAT, "VEC3", target=34962, minmax=True)
                    target_list.append({"POSITION": delta_acc})
                gltf_prim["targets"] = target_list
                mesh_extras.setdefault("targetNames", target_names)
            if prim.extras:
                gltf_prim["extras"] = {"ironroad": prim.extras}
            gltf_prims.append(gltf_prim)
        mesh_json: dict = {"primitives": gltf_prims}
        if mesh_extras:
            mesh_json["extras"] = mesh_extras
        meshes_json.append(mesh_json)
        mesh_idx = len(meshes_json) - 1
        node = {"name": name, "mesh": mesh_idx, "extras": {"ironroad": {"role": "mesh"}}}
        if skin_index is not None and any(p.joints is not None for p in group):
            node["skin"] = skin_index
        node_idx = len(nodes)
        nodes.append(node)
        mesh_node_indices.append(node_idx)

    # Animations.
    animations_json: list[dict] = []
    for clip in doc.clips:
        time_acc = add_accessor(clip.times, _COMPONENT_TYPE_FLOAT, "SCALAR", minmax=True)
        samplers: list[dict] = []
        channels: list[dict] = []
        for joint_name, rots in clip.rotations.items():
            target_node = node_index_by_joint.get(joint_name)
            if target_node is None:
                raise ValueError(f"write_glb: clip {clip.name!r} targets unknown joint {joint_name!r}")
            rot_acc = add_accessor(rots, _COMPONENT_TYPE_FLOAT, "VEC4")
            sampler_idx = len(samplers)
            samplers.append({"input": time_acc, "interpolation": "LINEAR", "output": rot_acc})
            channels.append({"sampler": sampler_idx, "target": {"node": target_node, "path": "rotation"}})
        if clip.root_translation is not None:
            root_idx = node_index_by_joint.get("root")
            if root_idx is None and roots:
                root_idx = roots[0]
            if root_idx is None:
                raise ValueError(f"write_glb: clip {clip.name!r} has root_translation but no root joint")
            trans_acc = add_accessor(clip.root_translation, _COMPONENT_TYPE_FLOAT, "VEC3")
            sampler_idx = len(samplers)
            samplers.append({"input": time_acc, "interpolation": "LINEAR", "output": trans_acc})
            channels.append({"sampler": sampler_idx, "target": {"node": root_idx, "path": "translation"}})
        hips_translation = getattr(clip, "hips_translation", None)
        if hips_translation is not None:
            # §2.10: camp clips lower the pelvis through `hips`. glTF stores
            # a node's absolute local translation, so the channel carries the
            # hips rest offset plus the clip's per-frame drop.
            hips_idx = node_index_by_joint.get("hips")
            if hips_idx is None:
                raise ValueError(f"write_glb: clip {clip.name!r} has hips_translation but no hips joint")
            hips_rest = np.asarray(nodes[hips_idx]["translation"], dtype=np.float64)
            absolute = np.asarray(hips_translation, dtype=np.float64) + hips_rest[None, :]
            hips_acc = add_accessor(absolute, _COMPONENT_TYPE_FLOAT, "VEC3")
            sampler_idx = len(samplers)
            samplers.append({"input": time_acc, "interpolation": "LINEAR", "output": hips_acc})
            channels.append({"sampler": sampler_idx, "target": {"node": hips_idx, "path": "translation"}})
        animations_json.append({"name": clip.name, "samplers": samplers, "channels": channels})

    scene_nodes = list(roots) + list(orphan_socket_roots) + mesh_node_indices

    gltf: dict = {
        "asset": {"version": "2.0", "extras": {"ironroad": doc.extras}},
        "scene": 0,
        "scenes": [{"nodes": scene_nodes}],
        "nodes": nodes,
        "meshes": meshes_json,
    }
    if accessors:
        gltf["accessors"] = accessors
    if buffer_views:
        gltf["bufferViews"] = buffer_views
    if materials_json:
        gltf["materials"] = materials_json
    if images_json:
        gltf["images"] = images_json
    if textures_json:
        gltf["textures"] = textures_json
    if skin_index is not None:
        gltf["skins"] = [skin_json]
    if animations_json:
        gltf["animations"] = animations_json
    gltf["buffers"] = [{"byteLength": len(buf)}]

    json_bytes = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
    json_bytes += b" " * ((4 - len(json_bytes) % 4) % 4)
    bin_bytes = bytes(buf)
    bin_bytes += b"\x00" * ((4 - len(bin_bytes) % 4) % 4)

    total_length = 12 + 8 + len(json_bytes)
    if bin_bytes:
        total_length += 8 + len(bin_bytes)

    out = bytearray()
    out += struct.pack("<III", _GLB_MAGIC, _GLTF_VERSION, total_length)
    out += struct.pack("<II", len(json_bytes), _CHUNK_TYPE_JSON)
    out += json_bytes
    if bin_bytes:
        out += struct.pack("<II", len(bin_bytes), _CHUNK_TYPE_BIN)
        out += bin_bytes

    Path(path).write_bytes(bytes(out))


# --------------------------------------------------------------------------
# Reader
# --------------------------------------------------------------------------


def _node_local_matrix(node: dict) -> np.ndarray:
    """The node's local 4x4 transform (row-major numpy convention: `M @ column_vector`)."""
    if "matrix" in node:
        # glTF stores 4x4 matrices column-major as 16 floats.
        return np.array(node["matrix"], dtype=np.float64).reshape(4, 4, order="F")
    t = np.array(node.get("translation", (0.0, 0.0, 0.0)), dtype=np.float64)
    r = np.array(node.get("rotation", (0.0, 0.0, 0.0, 1.0)), dtype=np.float64)
    s = np.array(node.get("scale", (1.0, 1.0, 1.0)), dtype=np.float64)
    rot = mathutil.q_to_matrix(r)
    m = np.eye(4, dtype=np.float64)
    m[:3, :3] = rot * s[np.newaxis, :]
    m[:3, 3] = t
    return m


def _png_dimensions(png_bytes: bytes) -> tuple[int, int] | None:
    """`(width, height)` decoded from a PNG's IHDR chunk, or `None` if not a PNG."""
    if png_bytes[:8] != _PNG_SIGNATURE:
        return None
    width = struct.unpack(">I", png_bytes[16:20])[0]
    height = struct.unpack(">I", png_bytes[20:24])[0]
    return (int(width), int(height))


def _merge_optional(entries: list[np.ndarray | None]) -> np.ndarray | None:
    """Concatenate a list of per-glTF-primitive arrays along axis 0, or `None`
    if any entry is missing (an attribute present on only some of the
    primitives being merged into one Primitive is dropped for the whole
    group rather than producing a ragged result)."""
    if entries and all(e is not None for e in entries):
        return np.concatenate(entries, axis=0)
    return None


def _detect_armature_like(nodes_json: list[dict], parent_of: list[int]) -> bool:
    """True if the node tree contains a connected run of 3+ nodes whose
    entire subtree -- down to every leaf -- carries no mesh anywhere (the
    shape a real bone chain exports as). A grouping empty over mesh nodes
    (§4.2, T-GAR-02: "nodes without a mesh are ignored after their
    transforms are applied to their children") does NOT qualify, even
    though the empty itself has no mesh, because mesh nodes sit below it.
    """
    n = len(nodes_json)
    meshless = ["mesh" not in nd for nd in nodes_json]
    children: list[list[int]] = [[] for _ in range(n)]
    for i, p in enumerate(parent_of):
        if p != -1:
            children[p].append(i)
    mesh_below_memo: dict[int, bool] = {}

    def has_mesh_in_subtree(i: int) -> bool:
        """True if node i itself, or any descendant at any depth, has a mesh."""
        if i in mesh_below_memo:
            return mesh_below_memo[i]
        result = (not meshless[i]) or any(has_mesh_in_subtree(c) for c in children[i])
        mesh_below_memo[i] = result
        return result

    pure_meshless = [meshless[i] and not has_mesh_in_subtree(i) for i in range(n)]
    memo: dict[int, int] = {}

    def subtree_pure_meshless_count(i: int) -> int:
        if i in memo:
            return memo[i]
        if not pure_meshless[i]:
            memo[i] = 0
            return 0
        total = 1
        for c in children[i]:
            total += subtree_pure_meshless_count(c)
        memo[i] = total
        return total

    return any(pure_meshless[i] and subtree_pure_meshless_count(i) >= 3 for i in range(n))


def read_glb(path) -> Document:
    """Read a glTF 2.0 binary file, resolving every node transform to world space."""

    data = Path(path).read_bytes()
    byte_size = len(data)

    magic, version, _length = struct.unpack_from("<III", data, 0)
    if magic != _GLB_MAGIC:
        raise ValueError(f"read_glb: not a glTF binary file: {path!r}")
    if version != _GLTF_VERSION:
        raise ValueError(f"read_glb: unsupported glTF version {version}: {path!r}")

    offset = 12
    json_length, json_type = struct.unpack_from("<II", data, offset)
    offset += 8
    if json_type != _CHUNK_TYPE_JSON:
        raise ValueError(f"read_glb: expected JSON chunk first: {path!r}")
    json_bytes = data[offset : offset + json_length]
    offset += json_length
    gltf = json.loads(json_bytes.decode("utf-8"))

    bin_bytes = b""
    if offset < len(data):
        bin_length, bin_type = struct.unpack_from("<II", data, offset)
        offset += 8
        if bin_type == _CHUNK_TYPE_BIN:
            bin_bytes = data[offset : offset + bin_length]

    accessors = gltf.get("accessors", [])
    buffer_views = gltf.get("bufferViews", [])

    def read_accessor(idx: int) -> np.ndarray:
        acc = accessors[idx]
        bv = buffer_views[acc["bufferView"]]
        component_type = acc["componentType"]
        type_ = acc["type"]
        n_comp = _COMPONENTS_FOR_TYPE[type_]
        dtype = _NUMPY_FOR_COMPONENT[component_type]
        item_size = np.dtype(dtype).itemsize
        elem_size = item_size * n_comp
        stride = bv.get("byteStride", elem_size)
        base = bv.get("byteOffset", 0) + acc.get("byteOffset", 0)
        count = acc["count"]
        if stride == elem_size:
            raw = bin_bytes[base : base + count * elem_size]
            arr = np.frombuffer(raw, dtype=dtype).reshape(count, n_comp).copy()
        else:
            arr = np.empty((count, n_comp), dtype=dtype)
            for i in range(count):
                start = base + i * stride
                arr[i] = np.frombuffer(bin_bytes[start : start + elem_size], dtype=dtype)
        return arr.reshape(count) if n_comp == 1 else arr

    nodes_json: list[dict] = gltf.get("nodes", [])
    n_nodes = len(nodes_json)
    parent_of = [-1] * n_nodes
    for i, nd in enumerate(nodes_json):
        for c in nd.get("children", []):
            parent_of[c] = i

    world_matrix: list[np.ndarray | None] = [None] * n_nodes

    def world_of(i: int) -> np.ndarray:
        if world_matrix[i] is None:
            local = _node_local_matrix(nodes_json[i])
            p = parent_of[i]
            world_matrix[i] = local if p == -1 else world_of(p) @ local
        return world_matrix[i]

    for i in range(n_nodes):
        world_of(i)

    # Skin -> Skeleton.
    skins = gltf.get("skins", [])
    skeleton: Skeleton | None = None
    node_to_joint_idx: dict[int, int] = {}
    joint_names: list[str] = []
    root_node_idx: int | None = None
    if skins:
        skin = skins[0]
        joint_nodes = skin["joints"]
        node_to_joint_idx = {ni: k for k, ni in enumerate(joint_nodes)}
        parents: list[int] = []
        rest_pos: list[np.ndarray] = []
        rest_rot: list[np.ndarray] = []
        for k, ni in enumerate(joint_nodes):
            name = nodes_json[ni].get("name", f"joint_{k}")
            joint_names.append(name)
            parents.append(node_to_joint_idx.get(parent_of[ni], -1))
            w = world_of(ni)
            pos = w[:3, 3]
            rot_mat = w[:3, :3]
            col_norms = np.linalg.norm(rot_mat, axis=0)
            col_norms = np.where(col_norms == 0, 1.0, col_norms)
            rot_mat = rot_mat / col_norms[np.newaxis, :]
            quat = mathutil.q_from_matrix(rot_mat)
            rest_pos.append(pos)
            rest_rot.append(quat)
        skeleton = Skeleton(
            names=joint_names,
            parents=parents,
            rest_positions=np.array(rest_pos, dtype=np.float64),
            rest_rotations=np.array(rest_rot, dtype=np.float64),
        )
        if -1 in parents:
            root_node_idx = joint_nodes[parents.index(-1)]
    else:
        # No glTF skin (no skinned primitive), but this may still be a
        # skeleton-only document such as clips.glb (§8.1): our own writer
        # stamps every joint node's extras.ironroad.role == "joint" whether
        # or not anything is skinned to it, so fall back to that marker.
        joint_node_indices = [
            i for i, nd in enumerate(nodes_json) if nd.get("extras", {}).get("ironroad", {}).get("role") == "joint"
        ]
        if joint_node_indices:
            joint_idx_of_node = {ni: k for k, ni in enumerate(joint_node_indices)}
            parents = []
            rest_pos = []
            rest_rot = []
            for k, ni in enumerate(joint_node_indices):
                name = nodes_json[ni].get("name", f"joint_{k}")
                joint_names.append(name)
                p = parent_of[ni]
                while p != -1 and p not in joint_idx_of_node:
                    p = parent_of[p]
                parents.append(joint_idx_of_node.get(p, -1))
                w = world_of(ni)
                pos = w[:3, 3]
                rot_mat = w[:3, :3]
                col_norms = np.linalg.norm(rot_mat, axis=0)
                col_norms = np.where(col_norms == 0, 1.0, col_norms)
                rot_mat = rot_mat / col_norms[np.newaxis, :]
                quat = mathutil.q_from_matrix(rot_mat)
                rest_pos.append(pos)
                rest_rot.append(quat)
            skeleton = Skeleton(
                names=joint_names,
                parents=parents,
                rest_positions=np.array(rest_pos, dtype=np.float64),
                rest_rotations=np.array(rest_rot, dtype=np.float64),
            )
            if -1 in parents:
                root_node_idx = joint_node_indices[parents.index(-1)]

    if root_node_idx is None:
        # No skeleton to anchor "root" to (e.g. a static garment/prop source):
        # fall back to a node literally named "root", if the file has one.
        for i, nd in enumerate(nodes_json):
            if nd.get("name") == "root":
                root_node_idx = i
                break

    # Sockets: our own writer marks them via node.extras.ironroad.role.
    sockets: list[SocketNode] = []
    for i, nd in enumerate(nodes_json):
        role = nd.get("extras", {}).get("ironroad", {}).get("role")
        if role != "socket":
            continue
        w = world_of(i)
        pos = w[:3, 3]
        rot_mat = w[:3, :3]
        col_norms = np.linalg.norm(rot_mat, axis=0)
        col_norms = np.where(col_norms == 0, 1.0, col_norms)
        rot_mat = rot_mat / col_norms[np.newaxis, :]
        quat = mathutil.q_from_matrix(rot_mat)
        parent_name = nd.get("extras", {}).get("ironroad", {}).get("parent", "")
        sockets.append(SocketNode(name=nd.get("name", f"socket_{i}"), parent=parent_name, position=pos, rotation=quat))

    # Materials.
    materials_json = gltf.get("materials", [])
    images_json = gltf.get("images", [])
    textures_json = gltf.get("textures", [])
    material_names_by_index: list[str] = []
    materials: dict[str, dict] = {}
    texture_dimensions: dict[str, dict] = {}

    def read_image(image_idx: int) -> bytes:
        img = images_json[image_idx]
        if "bufferView" not in img:
            raise ValueError(f"read_glb: image {image_idx} is not embedded (has 'uri'): {path!r}")
        bv = buffer_views[img["bufferView"]]
        off = bv.get("byteOffset", 0)
        length = bv["byteLength"]
        return bin_bytes[off : off + length]

    _PERMITTED_TEXTURE_SLOTS = {"baseColorTexture", "metallicRoughnessTexture", "normalTexture"}

    def texture_slots(m: dict) -> dict[str, dict]:
        """Every texture-bearing key on a material, from both the material
        itself and its `pbrMetallicRoughness` block: any dict value carrying
        an `index` (§4.2 permits only 3 of these; this finds all of them so
        the extras are reportable rather than silently dropped)."""
        slots: dict[str, dict] = {}
        pbr = m.get("pbrMetallicRoughness", {})
        for container in (pbr, m):
            for key, val in container.items():
                if isinstance(val, dict) and "index" in val:
                    slots.setdefault(key, val)
        return slots

    extra_texture_slots: dict[str, list[str]] = {}

    for m_idx, m in enumerate(materials_json):
        name = m.get("name") or f"material_{m_idx}"
        material_names_by_index.append(name)
        pbr = m.get("pbrMetallicRoughness", {})
        entry: dict = {
            "baseColorFactor": list(pbr.get("baseColorFactor", [1.0, 1.0, 1.0, 1.0])),
            "metallicFactor": pbr.get("metallicFactor", 1.0),
            "roughnessFactor": pbr.get("roughnessFactor", 1.0),
            "baseColorTexture": None,
            "metallicRoughnessTexture": None,
            "normalTexture": None,
            "extras": dict(m.get("extras", {})),
        }
        slots = texture_slots(m)
        extra = sorted(k for k in slots if k not in _PERMITTED_TEXTURE_SLOTS)
        if extra:
            extra_texture_slots[name] = extra
        dims: dict[str, tuple[int, int] | None] = {}
        for slot_name, tex_ref in slots.items():
            img_idx = textures_json[tex_ref["index"]]["source"]
            png = read_image(img_idx)
            dims[slot_name] = _png_dimensions(png)
            if slot_name in _PERMITTED_TEXTURE_SLOTS:
                entry[slot_name] = png
        if dims:
            texture_dimensions[name] = dims
        materials[name] = entry

    extensions_used: set[str] = set(gltf.get("extensionsUsed", [])) | set(gltf.get("extensionsRequired", []))
    for m in materials_json:
        ext = m.get("extensions")
        if ext:
            extensions_used.update(ext.keys())

    # Meshes -> Primitives, merging every glTF mesh-primitive on one node
    # into one Primitive per material (name = node name).
    meshes_json = gltf.get("meshes", [])
    primitives: list[Primitive] = []
    for i, nd in enumerate(nodes_json):
        if "mesh" not in nd:
            continue
        mesh = meshes_json[nd["mesh"]]
        mesh_extras = mesh.get("extras", {})
        target_names = mesh_extras.get("targetNames", [])
        node_name = nd.get("name", f"node_{i}")
        has_skin = "skin" in nd
        w = world_of(i)
        rot3 = w[:3, :3]
        trans3 = w[:3, 3]
        # Normals need the inverse transpose of the linear part, not the
        # linear part itself, so a non-uniform node scale (permitted by
        # §4.2) doesn't leave them non-perpendicular to the surface.
        if has_skin:
            normal_matrix = None
        else:
            try:
                normal_matrix = np.linalg.inv(rot3).T
            except np.linalg.LinAlgError:
                normal_matrix = rot3

        # Accumulate every glTF mesh-primitive of this node keyed by material,
        # in first-seen order, so N primitives sharing one material merge
        # into a single Primitive (§4.3) instead of one-per-glTF-primitive.
        groups: dict[str | None, dict] = {}
        group_order: list[str | None] = []

        for gp in mesh.get("primitives", []):
            attrs = gp.get("attributes", {})
            pos_raw = read_accessor(attrs["POSITION"]).astype(np.float64)
            positions = pos_raw if has_skin else (rot3 @ pos_raw.T).T + trans3

            normals = None
            if "NORMAL" in attrs:
                n_raw = read_accessor(attrs["NORMAL"]).astype(np.float64)
                n = n_raw if has_skin else (normal_matrix @ n_raw.T).T
                norm = np.linalg.norm(n, axis=1, keepdims=True)
                norm = np.where(norm == 0, 1.0, norm)
                normals = n / norm

            texcoords = None
            if "TEXCOORD_0" in attrs:
                tc_acc_idx = attrs["TEXCOORD_0"]
                tc_raw = read_accessor(tc_acc_idx).astype(np.float64)
                tc_component_type = accessors[tc_acc_idx]["componentType"]
                if accessors[tc_acc_idx].get("normalized"):
                    if tc_component_type == _COMPONENT_TYPE_UBYTE:
                        tc_raw = tc_raw / 255.0
                    elif tc_component_type == _COMPONENT_TYPE_USHORT:
                        tc_raw = tc_raw / 65535.0
                # UVs are invariant to the node transform: carried verbatim.
                texcoords = tc_raw

            joints_attr = read_accessor(attrs["JOINTS_0"]).astype(np.int64) if "JOINTS_0" in attrs else None
            weights_attr = read_accessor(attrs["WEIGHTS_0"]).astype(np.float64) if "WEIGHTS_0" in attrs else None
            region_attr = read_accessor(attrs["_IR_REGION"]).astype(np.uint8) if "_IR_REGION" in attrs else None

            indices_raw = read_accessor(gp["indices"]).astype(np.int64)
            indices = indices_raw.reshape(-1, 3)

            targets: dict[str, np.ndarray] = {}
            for k, t in enumerate(gp.get("targets", [])):
                t_name = target_names[k] if k < len(target_names) else f"target_{k}"
                delta_raw = read_accessor(t["POSITION"]).astype(np.float64)
                targets[t_name] = delta_raw if has_skin else (rot3 @ delta_raw.T).T

            material_name = material_names_by_index[gp["material"]] if "material" in gp else None
            prim_extras = gp.get("extras", {}).get("ironroad", {})

            g = groups.get(material_name)
            if g is None:
                g = {
                    "positions": [],
                    "indices": [],
                    "vertex_offset": 0,
                    "normals": [],
                    "texcoords": [],
                    "joints": [],
                    "weights": [],
                    "region": [],
                    "targets": {},
                    "target_order": [],
                    "extras": dict(prim_extras),
                }
                groups[material_name] = g
                group_order.append(material_name)
            g["positions"].append(positions)
            g["indices"].append(indices + g["vertex_offset"])
            g["vertex_offset"] += positions.shape[0]
            g["normals"].append(normals)
            g["texcoords"].append(texcoords)
            g["joints"].append(joints_attr)
            g["weights"].append(weights_attr)
            g["region"].append(region_attr)
            for t_name, delta in targets.items():
                if t_name not in g["targets"]:
                    g["targets"][t_name] = []
                    g["target_order"].append(t_name)
                g["targets"][t_name].append(delta)

        for material_name in group_order:
            g = groups[material_name]
            merged_targets = {
                t_name: np.concatenate(g["targets"][t_name], axis=0)
                for t_name in g["target_order"]
                if len(g["targets"][t_name]) == len(g["positions"])
            }
            primitives.append(
                Primitive(
                    name=node_name,
                    positions=np.concatenate(g["positions"], axis=0),
                    indices=np.concatenate(g["indices"], axis=0),
                    normals=_merge_optional(g["normals"]),
                    texcoords=_merge_optional(g["texcoords"]),
                    joints=_merge_optional(g["joints"]),
                    weights=_merge_optional(g["weights"]),
                    targets=merged_targets,
                    region=_merge_optional(g["region"]),
                    material=material_name,
                    extras=g["extras"],
                )
            )

    # Animations.
    animations_json = gltf.get("animations", [])
    clips: list[AnimationClip] = []
    for anim in animations_json:
        name = anim.get("name", f"clip_{len(clips)}")
        rotations: dict[str, np.ndarray] = {}
        root_translation = None
        hips_translation = None
        times = None
        samplers = anim.get("samplers", [])
        for ch in anim.get("channels", []):
            sampler = samplers[ch["sampler"]]
            target = ch["target"]
            node_idx = target["node"]
            path = target["path"]
            input_times = read_accessor(sampler["input"]).astype(np.float64)
            output = read_accessor(sampler["output"]).astype(np.float64)
            if times is None:
                times = input_times
            node_name = nodes_json[node_idx].get("name", f"node_{node_idx}")
            if path == "rotation":
                rotations[node_name] = output
            elif path == "translation" and node_idx == root_node_idx:
                # Only the skeleton's root joint (or, absent a skeleton, a
                # node literally named "root") carries meaningful root
                # motion (§2.10, §8.1, T-ANM-01); a baked DCC export that
                # also keys location on other bones must not clobber it.
                root_translation = output
            elif path == "translation" and node_name == "hips":
                # §2.10: the pelvis drop of a camp clip, stored as the hips
                # node's absolute local translation; keep it rest-relative.
                hips_rest = np.array(nodes_json[node_idx].get("translation", (0.0, 0.0, 0.0)), dtype=np.float64)
                hips_translation = output - hips_rest[None, :]
        clips.append(
            AnimationClip(
                name=name,
                rotations=rotations,
                root_translation=root_translation,
                times=times if times is not None else np.zeros(0, dtype=np.float64),
                hips_translation=hips_translation,
            )
        )

    has_skins = len(skins) > 0
    has_animations = len(animations_json) > 0
    has_armature = has_skins or _detect_armature_like(nodes_json, parent_of)

    ironroad_payload = gltf.get("asset", {}).get("extras", {}).get("ironroad", {})
    extras = {
        "ironroad": ironroad_payload,
        "gltf_report": {
            "has_skins": has_skins,
            "has_armature": has_armature,
            "has_animations": has_animations,
            "byte_size": byte_size,
            "material_count": len(materials_json),
            "extensions_used": sorted(extensions_used),
            "extra_texture_slots": extra_texture_slots,
            "texture_dimensions": texture_dimensions,
        },
    }

    return Document(
        primitives=primitives,
        skeleton=skeleton,
        sockets=sockets,
        clips=clips,
        extras=extras,
        materials=materials,
    )
