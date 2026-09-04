"""Tests for ironroad_character.gltf: a synthetic Document round-trips through
`write_glb`/`read_glb` exactly (up to the float32 quantisation the format
itself performs, and the sign ambiguity inherent to quaternions), and a
hand-built "Blender-style" static export -- node hierarchy with TRS, two
materials on one node, mixed uint16/uint32 indices, no normals, embedded PNG
textures -- reads back with correct world-space positions and an accurate
compliance report (§1.5, §4.2, T-GAR-01, T-GAR-14).
"""

from __future__ import annotations

import json
import struct
import zlib
from pathlib import Path

import numpy as np
import pytest

from ironroad_character import gltf, mathutil

_GLB_MAGIC = 0x46546C67
_CHUNK_JSON = 0x4E4F534A
_CHUNK_BIN = 0x004E4942


# --------------------------------------------------------------------------
# Shared helpers
# --------------------------------------------------------------------------


def _make_png(width: int, height: int, rgba=(180, 90, 40, 255)) -> bytes:
    """A minimal valid, uncompressed-content 8-bit RGBA PNG of `width` x `height`."""

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    signature = b"\x89PNG\r\n\x1a\n"
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)  # 8-bit, color type 6 = truecolor + alpha
    row = bytes(rgba) * width
    raw = bytearray()
    for _ in range(height):
        raw += b"\x00" + row  # filter type 0 (None) per scanline
    idat = zlib.compress(bytes(raw), 9)
    return signature + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")


def _rot_close(a: np.ndarray, b: np.ndarray, atol_deg: float = 0.05) -> bool:
    """True if quaternions `a` and `b` represent the same rotation (sign-invariant)."""
    return bool(np.all(mathutil.q_angle_deg(a, b) <= atol_deg))


# --------------------------------------------------------------------------
# A synthetic Document, round-tripped through this module's own writer/reader
# --------------------------------------------------------------------------


def _build_synthetic_document() -> tuple[gltf.Document, dict]:
    root_rot = mathutil.q_identity()
    spine_rot = mathutil.q_from_axis_angle(np.array([1.0, 0.0, 0.0]), 12.0)
    skeleton = gltf.Skeleton(
        names=["root", "spine"],
        parents=[-1, 0],
        rest_positions=np.array([[0.0, 0.0, 0.0], [0.0, 1.0, 0.0]], dtype=np.float64),
        rest_rotations=np.array([root_rot, spine_rot], dtype=np.float64),
    )

    socket_rot = mathutil.q_from_axis_angle(np.array([0.0, 1.0, 0.0]), 30.0)
    sockets = [
        gltf.SocketNode(
            name="socket_test",
            parent="spine",
            position=np.array([0.1, 1.2, 0.05], dtype=np.float64),
            rotation=socket_rot,
        )
    ]

    positions = np.array(
        [[0.0, 0.9, 0.0], [0.1, 1.1, 0.0], [-0.1, 1.1, 0.0], [0.0, 1.3, 0.05]],
        dtype=np.float64,
    )
    indices = np.array([[0, 1, 2], [1, 3, 2]], dtype=np.int64)
    normals = np.zeros_like(positions)
    normals[:, 2] = 1.0
    joints = np.array([[0, 1, 0, 0], [1, 0, 0, 0], [1, 0, 0, 0], [1, 0, 0, 0]], dtype=np.int64)
    weights = np.array(
        [[0.6, 0.4, 0.0, 0.0], [0.9, 0.1, 0.0, 0.0], [0.8, 0.2, 0.0, 0.0], [0.7, 0.3, 0.0, 0.0]],
        dtype=np.float64,
    )
    region = np.array([1, 1, 1, 2], dtype=np.uint8)
    targets = {"ir_test_key": (positions * 0.05)}
    texcoords = np.array([[0.0, 0.0], [1.0, 0.0], [0.0, 1.0], [0.3, 0.3]], dtype=np.float64)

    prim = gltf.Primitive(
        name="body_mesh",
        positions=positions,
        indices=indices,
        normals=normals,
        joints=joints,
        weights=weights,
        targets=targets,
        region=region,
        material="skin",
        extras={"piece": "body"},
        texcoords=texcoords,
    )

    texture_png = _make_png(4, 4)
    materials = {
        "skin": {
            "baseColorFactor": [1.0, 0.8, 0.7, 1.0],
            "metallicFactor": 0.0,
            "roughnessFactor": 0.9,
            "baseColorTexture": texture_png,
            "metallicRoughnessTexture": None,
            "normalTexture": None,
        }
    }

    frames = 3
    times = np.array([0.0, 1.0 / 30.0, 2.0 / 30.0], dtype=np.float64)
    spine_rots = np.stack([spine_rot, spine_rot, mathutil.q_from_axis_angle(np.array([1.0, 0.0, 0.0]), 20.0)])
    root_translation = np.array([[0.0, 0.0, 0.0], [0.0, 0.0, 0.01], [0.0, 0.0, 0.02]], dtype=np.float64)
    clip = gltf.AnimationClip(name="test_clip", rotations={"spine": spine_rots}, root_translation=root_translation, times=times)

    extras = {"contract": "1.0.0", "kind": "body"}

    doc = gltf.Document(
        primitives=[prim],
        skeleton=skeleton,
        sockets=sockets,
        clips=[clip],
        extras=extras,
        materials=materials,
    )
    return doc, {"texture_png": texture_png, "spine_rots": spine_rots, "root_translation": root_translation, "times": times}


def test_synthetic_document_round_trips(tmp_path: Path):
    doc, aux = _build_synthetic_document()
    out_path = tmp_path / "synthetic.glb"
    gltf.write_glb(doc, out_path)
    doc2 = gltf.read_glb(out_path)

    # Skeleton.
    assert doc2.skeleton is not None
    assert doc2.skeleton.names == doc.skeleton.names
    assert doc2.skeleton.parents == doc.skeleton.parents
    np.testing.assert_allclose(doc2.skeleton.rest_positions, doc.skeleton.rest_positions, atol=2e-4)
    for a, b in zip(doc2.skeleton.rest_rotations, doc.skeleton.rest_rotations):
        assert _rot_close(a, b)

    # Sockets.
    assert len(doc2.sockets) == 1
    sock2 = doc2.sockets[0]
    assert sock2.name == "socket_test"
    assert sock2.parent == "spine"
    np.testing.assert_allclose(sock2.position, doc.sockets[0].position, atol=2e-4)
    assert _rot_close(sock2.rotation, doc.sockets[0].rotation)

    # Primitive.
    assert len(doc2.primitives) == 1
    prim2 = doc2.primitives[0]
    assert prim2.name == "body_mesh"
    assert prim2.material == "skin"
    np.testing.assert_array_equal(prim2.indices, doc.primitives[0].indices)
    np.testing.assert_allclose(prim2.positions, doc.primitives[0].positions, atol=2e-4)
    assert prim2.normals is not None
    np.testing.assert_allclose(prim2.normals, doc.primitives[0].normals, atol=1e-3)
    np.testing.assert_array_equal(prim2.joints, doc.primitives[0].joints)
    np.testing.assert_allclose(prim2.weights, doc.primitives[0].weights, atol=1e-5)
    np.testing.assert_array_equal(prim2.region, doc.primitives[0].region)
    assert list(prim2.targets.keys()) == ["ir_test_key"]
    np.testing.assert_allclose(prim2.targets["ir_test_key"], doc.primitives[0].targets["ir_test_key"], atol=2e-4)
    assert prim2.extras == {"piece": "body"}
    assert prim2.texcoords is not None
    np.testing.assert_allclose(prim2.texcoords, doc.primitives[0].texcoords, atol=1e-6)

    # The emitted JSON's primitive carries a TEXCOORD_0 accessor, float32 VEC2.
    json_length, json_type = struct.unpack_from("<II", out_path.read_bytes(), 12)
    assert json_type == _CHUNK_JSON
    json_bytes = out_path.read_bytes()[20 : 20 + json_length]
    gltf_json = json.loads(json_bytes.decode("utf-8"))
    gp = gltf_json["meshes"][0]["primitives"][0]
    texcoord_acc = gltf_json["accessors"][gp["attributes"]["TEXCOORD_0"]]
    assert texcoord_acc["componentType"] == 5126
    assert texcoord_acc["type"] == "VEC2"

    # Materials.
    mat2 = doc2.materials["skin"]
    np.testing.assert_allclose(mat2["baseColorFactor"], [1.0, 0.8, 0.7, 1.0], atol=1e-6)
    assert mat2["baseColorTexture"] == aux["texture_png"]
    assert mat2["metallicRoughnessTexture"] is None
    assert mat2["normalTexture"] is None

    # Clips.
    assert len(doc2.clips) == 1
    clip2 = doc2.clips[0]
    assert clip2.name == "test_clip"
    np.testing.assert_allclose(clip2.times, aux["times"], atol=1e-6)
    assert set(clip2.rotations.keys()) == {"spine"}
    for a, b in zip(clip2.rotations["spine"], aux["spine_rots"]):
        assert _rot_close(a, b)
    assert clip2.root_translation is not None
    np.testing.assert_allclose(clip2.root_translation, aux["root_translation"], atol=2e-4)

    # extras: the caller-supplied payload comes back verbatim under "ironroad";
    # the reader's own compliance report sits alongside it.
    assert doc2.extras["ironroad"] == {"contract": "1.0.0", "kind": "body"}
    report = doc2.extras["gltf_report"]
    assert report["has_skins"] is True
    assert report["has_animations"] is True
    assert report["has_armature"] is True
    assert report["byte_size"] == out_path.stat().st_size
    assert report["texture_dimensions"]["skin"]["baseColorTexture"] == (4, 4)


def test_write_then_read_two_materials_one_node(tmp_path: Path):
    """The writer's own grouping path: two Document.Primitives sharing a name
    (one per material) come back merged the same way (§4.3).
    """
    positions = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [1.0, 1.0, 0.0]], dtype=np.float64)
    prim_a = gltf.Primitive(name="cloak", positions=positions, indices=np.array([[0, 1, 2]], dtype=np.int64), material="outer")
    prim_b = gltf.Primitive(name="cloak", positions=positions, indices=np.array([[1, 3, 2]], dtype=np.int64), material="lining")
    doc = gltf.Document(
        primitives=[prim_a, prim_b],
        skeleton=None,
        sockets=[],
        clips=[],
        extras={"contract": "1.0.0", "kind": "garment"},
        materials={
            "outer": {"baseColorFactor": [0.5, 0.5, 0.5, 1.0]},
            "lining": {"baseColorFactor": [0.2, 0.2, 0.2, 1.0]},
        },
    )
    out_path = tmp_path / "cloak.glb"
    gltf.write_glb(doc, out_path)
    doc2 = gltf.read_glb(out_path)

    assert len(doc2.primitives) == 2
    assert {p.name for p in doc2.primitives} == {"cloak"}
    assert {p.material for p in doc2.primitives} == {"outer", "lining"}
    for p in doc2.primitives:
        np.testing.assert_allclose(p.positions, positions, atol=2e-4)

    report = doc2.extras["gltf_report"]
    assert report["has_skins"] is False
    assert report["has_animations"] is False
    assert report["has_armature"] is False


# --------------------------------------------------------------------------
# A hand-built "Blender-style" static export, not touching write_glb at all
# --------------------------------------------------------------------------


def _write_blender_style_glb(path: Path, root_rotation, root_translation, child_translation) -> dict:
    """Build a static-mesh .glb by hand: a mesh-less parent node with a TRS
    transform, a child mesh node with its own translation, two materials on
    that one node (two glTF mesh-primitives sharing one POSITION accessor,
    one uint16-indexed and one uint32-indexed), no normals, two embedded PNG
    textures of different sizes. Returns the raw ingredients for comparison.
    """
    buf = bytearray()
    accessors: list[dict] = []
    buffer_views: list[dict] = []

    def pad4():
        while len(buf) % 4:
            buf.append(0)

    def add_bv(data: bytes, target=None) -> int:
        pad4()
        offset = len(buf)
        buf.extend(data)
        bv = {"buffer": 0, "byteOffset": offset, "byteLength": len(data)}
        if target is not None:
            bv["target"] = target
        buffer_views.append(bv)
        return len(buffer_views) - 1

    def add_accessor(arr: np.ndarray, component_type: int, type_: str, target=None, minmax=False) -> int:
        bv = add_bv(arr.tobytes(), target)
        acc = {"bufferView": bv, "componentType": component_type, "count": int(arr.shape[0]), "type": type_}
        if minmax:
            flat = arr.reshape(arr.shape[0], -1).astype(np.float64)
            acc["min"] = flat.min(axis=0).tolist()
            acc["max"] = flat.max(axis=0).tolist()
        accessors.append(acc)
        return len(accessors) - 1

    local_positions = np.array(
        [[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]],
        dtype=np.float32,
    )
    pos_acc = add_accessor(local_positions, 5126, "VEC3", target=34962, minmax=True)  # FLOAT

    local_texcoords = np.array(
        [[0.0, 0.0], [1.0, 0.0], [0.0, 1.0], [0.5, 0.5]],
        dtype=np.float32,
    )
    texcoord_acc = add_accessor(local_texcoords, 5126, "VEC2", target=34962)  # FLOAT

    idx_a = np.array([0, 1, 2], dtype=np.uint16)
    idx_a_acc = add_accessor(idx_a, 5123, "SCALAR", target=34963)  # UNSIGNED_SHORT

    idx_b = np.array([1, 3, 2], dtype=np.uint32)
    idx_b_acc = add_accessor(idx_b, 5125, "SCALAR", target=34963)  # UNSIGNED_INT

    png_a = _make_png(2, 2)
    png_b = _make_png(4, 3)
    img_a_bv = add_bv(png_a)
    img_b_bv = add_bv(png_b)

    gltf_json = {
        "asset": {"version": "2.0"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [
            {
                "name": "root_empty",
                "translation": list(root_translation),
                "rotation": list(root_rotation),
                "children": [1],
            },
            {
                "name": "character_torso",
                "translation": list(child_translation),
                "mesh": 0,
            },
        ],
        "meshes": [
            {
                "primitives": [
                    {"attributes": {"POSITION": pos_acc, "TEXCOORD_0": texcoord_acc}, "indices": idx_a_acc, "material": 0, "mode": 4},
                    {"attributes": {"POSITION": pos_acc, "TEXCOORD_0": texcoord_acc}, "indices": idx_b_acc, "material": 1, "mode": 4},
                ]
            }
        ],
        "materials": [
            {"name": "cloth_a", "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}}},
            {"name": "cloth_b", "pbrMetallicRoughness": {"baseColorTexture": {"index": 1}}},
        ],
        "textures": [{"source": 0}, {"source": 1}],
        "images": [
            {"bufferView": img_a_bv, "mimeType": "image/png"},
            {"bufferView": img_b_bv, "mimeType": "image/png"},
        ],
        "accessors": accessors,
        "bufferViews": buffer_views,
        "buffers": [{"byteLength": len(buf)}],
    }

    json_bytes = json.dumps(gltf_json).encode("utf-8")
    json_bytes += b" " * ((4 - len(json_bytes) % 4) % 4)
    bin_bytes = bytes(buf)
    bin_bytes += b"\x00" * ((4 - len(bin_bytes) % 4) % 4)
    total_length = 12 + 8 + len(json_bytes) + 8 + len(bin_bytes)

    out = bytearray()
    out += struct.pack("<III", _GLB_MAGIC, 2, total_length)
    out += struct.pack("<II", len(json_bytes), _CHUNK_JSON)
    out += json_bytes
    out += struct.pack("<II", len(bin_bytes), _CHUNK_BIN)
    out += bin_bytes
    path.write_bytes(bytes(out))

    return {
        "local_positions": local_positions.astype(np.float64),
        "local_texcoords": local_texcoords.astype(np.float64),
        "png_a": png_a,
        "png_b": png_b,
    }


def test_blender_style_static_export_reads_in_world_space(tmp_path: Path):
    root_rotation = mathutil.q_from_axis_angle(np.array([0.0, 1.0, 0.0]), 90.0)
    root_translation = np.array([0.5, 0.2, -0.3])
    child_translation = np.array([1.0, 0.0, 0.0])

    out_path = tmp_path / "blender_export.glb"
    aux = _write_blender_style_glb(out_path, root_rotation, root_translation, child_translation)

    doc = gltf.read_glb(out_path)

    # Two materials on one node -> one Primitive per material, same node name.
    assert len(doc.primitives) == 2
    assert {p.name for p in doc.primitives} == {"character_torso"}
    assert {p.material for p in doc.primitives} == {"cloth_a", "cloth_b"}

    # No skin at all in this file: positions come back transformed by the
    # full node hierarchy (root's TRS composed with the mesh node's own).
    expected = root_translation + mathutil.rotate(root_rotation, aux["local_positions"] + child_translation)
    for prim in doc.primitives:
        assert prim.normals is None  # "missing normals"
        np.testing.assert_allclose(prim.positions, expected, atol=1e-4)
        # TEXCOORD_0 is carried untouched by the node hierarchy's TRS (UVs
        # are invariant to it), unlike POSITION above.
        assert prim.texcoords is not None
        np.testing.assert_allclose(prim.texcoords, aux["local_texcoords"], atol=1e-6)

    by_material = {p.material: p for p in doc.primitives}
    np.testing.assert_array_equal(by_material["cloth_a"].indices, np.array([[0, 1, 2]]))
    np.testing.assert_array_equal(by_material["cloth_b"].indices, np.array([[1, 3, 2]]))

    # Materials carry their embedded PNGs back out verbatim.
    assert doc.materials["cloth_a"]["baseColorTexture"] == aux["png_a"]
    assert doc.materials["cloth_b"]["baseColorTexture"] == aux["png_b"]

    # No skin, no armature-like node run (only one mesh-less node), no clips.
    report = doc.extras["gltf_report"]
    assert report["has_skins"] is False
    assert report["has_animations"] is False
    assert report["has_armature"] is False
    assert report["byte_size"] == out_path.stat().st_size
    assert report["texture_dimensions"]["cloth_a"]["baseColorTexture"] == (2, 2)
    assert report["texture_dimensions"]["cloth_b"]["baseColorTexture"] == (4, 3)

    # No skeleton, no sockets, no clips reported either.
    assert doc.skeleton is None
    assert doc.sockets == []
    assert doc.clips == []


def test_armature_like_node_run_is_flagged_without_a_skin(tmp_path: Path):
    """A chain of mesh-less nodes (an included-but-unskinned Armature) is
    flagged even though the file defines no glTF skin at all.
    """
    buf = bytearray()
    positions = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0]], dtype=np.float32)
    indices = np.array([0, 1, 2], dtype=np.uint16)

    def pad4():
        while len(buf) % 4:
            buf.append(0)

    def add_bv(data: bytes, target=None) -> int:
        pad4()
        offset = len(buf)
        buf.extend(data)
        bv = {"buffer": 0, "byteOffset": offset, "byteLength": len(data)}
        if target is not None:
            bv["target"] = target
        return bv

    pos_bv = add_bv(positions.tobytes(), 34962)
    idx_bv = add_bv(indices.tobytes(), 34963)
    accessors = [
        {"bufferView": 0, "componentType": 5126, "count": 3, "type": "VEC3", "min": [0.0, 0.0, 0.0], "max": [1.0, 1.0, 0.0]},
        {"bufferView": 1, "componentType": 5123, "count": 3, "type": "SCALAR"},
    ]
    gltf_json = {
        "asset": {"version": "2.0"},
        "scene": 0,
        # The mesh sits alongside the bone chain (as Blender exports an
        # Armature object and a mesh object as scene-root siblings), not
        # nested inside it -- the bone chain's own subtree carries no mesh
        # anywhere, which is what makes it armature-*like* (§4.2, T-GAR-02).
        "scenes": [{"nodes": [0, 3]}],
        "nodes": [
            {"name": "bone_root", "children": [1]},
            {"name": "bone_mid", "children": [2]},
            {"name": "bone_tip"},
            {"name": "mesh_node", "mesh": 0},
        ],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0}, "indices": 1, "mode": 4}]}],
        "accessors": accessors,
        "bufferViews": [pos_bv, idx_bv],
        "buffers": [{"byteLength": len(buf)}],
    }
    json_bytes = json.dumps(gltf_json).encode("utf-8")
    json_bytes += b" " * ((4 - len(json_bytes) % 4) % 4)
    bin_bytes = bytes(buf)
    bin_bytes += b"\x00" * ((4 - len(bin_bytes) % 4) % 4)
    total_length = 12 + 8 + len(json_bytes) + 8 + len(bin_bytes)
    out = bytearray()
    out += struct.pack("<III", _GLB_MAGIC, 2, total_length)
    out += struct.pack("<II", len(json_bytes), _CHUNK_JSON)
    out += json_bytes
    out += struct.pack("<II", len(bin_bytes), _CHUNK_BIN)
    out += bin_bytes
    out_path = tmp_path / "unskinned_armature.glb"
    out_path.write_bytes(bytes(out))

    doc = gltf.read_glb(out_path)
    report = doc.extras["gltf_report"]
    assert report["has_skins"] is False
    assert report["has_armature"] is True


# --------------------------------------------------------------------------
# Regression coverage for the review findings
# --------------------------------------------------------------------------


def _pack_glb(gltf_json: dict, buf: bytearray) -> bytes:
    json_bytes = json.dumps(gltf_json).encode("utf-8")
    json_bytes += b" " * ((4 - len(json_bytes) % 4) % 4)
    bin_bytes = bytes(buf)
    bin_bytes += b"\x00" * ((4 - len(bin_bytes) % 4) % 4)
    total_length = 12 + 8 + len(json_bytes) + 8 + len(bin_bytes)
    out = bytearray()
    out += struct.pack("<III", _GLB_MAGIC, 2, total_length)
    out += struct.pack("<II", len(json_bytes), _CHUNK_JSON)
    out += json_bytes
    out += struct.pack("<II", len(bin_bytes), _CHUNK_BIN)
    out += bin_bytes
    return bytes(out)


def test_two_primitives_same_material_merge_into_one(tmp_path: Path):
    """Two glTF mesh-primitives on one node sharing ONE material must merge
    into a single Primitive (§4.3's "one Primitive per material"), with
    indices addressing the concatenated vertex list rather than coming back
    as two same-named, same-material Primitives.
    """
    buf = bytearray()
    accessors: list[dict] = []
    buffer_views: list[dict] = []

    def pad4():
        while len(buf) % 4:
            buf.append(0)

    def add_bv(data: bytes, target=None) -> int:
        pad4()
        offset = len(buf)
        buf.extend(data)
        bv = {"buffer": 0, "byteOffset": offset, "byteLength": len(data)}
        if target is not None:
            bv["target"] = target
        buffer_views.append(bv)
        return len(buffer_views) - 1

    def add_accessor(arr: np.ndarray, component_type: int, type_: str, target=None) -> int:
        bv = add_bv(arr.tobytes(), target)
        accessors.append({"bufferView": bv, "componentType": component_type, "count": int(arr.shape[0]), "type": type_})
        return len(accessors) - 1

    pos_a = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0]], dtype=np.float32)
    pos_b = np.array([[2.0, 0.0, 0.0], [3.0, 0.0, 0.0], [2.0, 1.0, 0.0]], dtype=np.float32)
    pos_a_acc = add_accessor(pos_a, 5126, "VEC3", target=34962)
    pos_b_acc = add_accessor(pos_b, 5126, "VEC3", target=34962)
    idx_a_acc = add_accessor(np.array([0, 1, 2], dtype=np.uint16), 5123, "SCALAR", target=34963)
    idx_b_acc = add_accessor(np.array([0, 1, 2], dtype=np.uint16), 5123, "SCALAR", target=34963)

    gltf_json = {
        "asset": {"version": "2.0"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"name": "torso", "mesh": 0}],
        "meshes": [
            {
                "primitives": [
                    {"attributes": {"POSITION": pos_a_acc}, "indices": idx_a_acc, "material": 0, "mode": 4},
                    {"attributes": {"POSITION": pos_b_acc}, "indices": idx_b_acc, "material": 0, "mode": 4},
                ]
            }
        ],
        "materials": [{"name": "cloth", "pbrMetallicRoughness": {}}],
        "accessors": accessors,
        "bufferViews": buffer_views,
        "buffers": [{"byteLength": len(buf)}],
    }
    out_path = tmp_path / "merge.glb"
    out_path.write_bytes(_pack_glb(gltf_json, buf))

    doc = gltf.read_glb(out_path)

    assert len(doc.primitives) == 1
    prim = doc.primitives[0]
    assert prim.name == "torso"
    assert prim.material == "cloth"
    np.testing.assert_allclose(prim.positions, np.concatenate([pos_a, pos_b], axis=0).astype(np.float64))
    np.testing.assert_array_equal(prim.indices, np.array([[0, 1, 2], [3, 4, 5]]))


def test_normal_transform_uses_inverse_transpose_under_nonuniform_scale(tmp_path: Path):
    """A node with non-uniform scale (permitted per §4.2) must transform
    normals by the inverse transpose of the linear part, not the linear part
    itself, so the read-back normal stays perpendicular to the transformed
    surface.
    """
    buf = bytearray()
    accessors: list[dict] = []
    buffer_views: list[dict] = []

    def pad4():
        while len(buf) % 4:
            buf.append(0)

    def add_bv(data: bytes, target=None) -> int:
        pad4()
        offset = len(buf)
        buf.extend(data)
        bv = {"buffer": 0, "byteOffset": offset, "byteLength": len(data)}
        if target is not None:
            bv["target"] = target
        buffer_views.append(bv)
        return len(buffer_views) - 1

    def add_accessor(arr: np.ndarray, component_type: int, type_: str, target=None) -> int:
        bv = add_bv(arr.tobytes(), target)
        accessors.append({"bufferView": bv, "componentType": component_type, "count": int(arr.shape[0]), "type": type_})
        return len(accessors) - 1

    # A triangle lying in the plane x + y = 0, so its true normal really is
    # (1, 1, 0)/sqrt2 -- unlike a triangle in the z=0 plane, which that
    # normal would not be perpendicular to even before any transform.
    positions = np.array([[0.0, 0.0, 0.0], [1.0, -1.0, 0.0], [0.0, 0.0, 1.0]], dtype=np.float32)
    n = float(1.0 / np.sqrt(2.0))
    normals = np.array([[n, n, 0.0]] * 3, dtype=np.float32)
    pos_acc = add_accessor(positions, 5126, "VEC3", target=34962)
    norm_acc = add_accessor(normals, 5126, "VEC3", target=34962)
    idx_acc = add_accessor(np.array([0, 1, 2], dtype=np.uint16), 5123, "SCALAR", target=34963)

    gltf_json = {
        "asset": {"version": "2.0"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"name": "plate", "scale": [2.0, 1.0, 1.0], "mesh": 0}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": pos_acc, "NORMAL": norm_acc}, "indices": idx_acc, "mode": 4}]}],
        "accessors": accessors,
        "bufferViews": buffer_views,
        "buffers": [{"byteLength": len(buf)}],
    }
    out_path = tmp_path / "scaled_normal.glb"
    out_path.write_bytes(_pack_glb(gltf_json, buf))

    doc = gltf.read_glb(out_path)
    prim = doc.primitives[0]

    world_positions = positions.astype(np.float64) * np.array([2.0, 1.0, 1.0])
    edge1 = world_positions[1] - world_positions[0]
    edge2 = world_positions[2] - world_positions[0]
    assert prim.normals is not None
    for read_normal in prim.normals:
        assert abs(np.dot(read_normal, edge1)) < 1e-6
        assert abs(np.dot(read_normal, edge2)) < 1e-6


def test_skeleton_only_document_round_trips_without_a_skin(tmp_path: Path):
    """A Document with a skeleton and clips but no primitives at all -- the
    shape of `clips.glb` (§8.1) -- must still come back with its skeleton:
    the writer marks every joint node's `extras.ironroad.role == "joint"`
    whether or not anything is skinned to it, and the reader must use that
    marker when there is no glTF skin to derive the skeleton from.
    """
    root_rot = mathutil.q_from_axis_angle(np.array([0.0, 1.0, 0.0]), 15.0)
    spine_rot = mathutil.q_from_axis_angle(np.array([1.0, 0.0, 0.0]), 12.0)
    head_rot = mathutil.q_identity()
    skeleton = gltf.Skeleton(
        names=["root", "spine", "head"],
        parents=[-1, 0, 1],
        rest_positions=np.array([[0.1, 0.0, 0.2], [0.1, 1.0, 0.2], [0.1, 1.5, 0.2]], dtype=np.float64),
        rest_rotations=np.array([root_rot, spine_rot, head_rot], dtype=np.float64),
    )
    times = np.array([0.0, 1.0 / 30.0], dtype=np.float64)
    spine_rots = np.stack([spine_rot, spine_rot])
    clip = gltf.AnimationClip(name="idle", rotations={"spine": spine_rots}, root_translation=None, times=times)

    doc = gltf.Document(
        primitives=[],
        skeleton=skeleton,
        sockets=[],
        clips=[clip],
        extras={"contract": "1.0.0", "kind": "clips"},
        materials={},
    )
    out_path = tmp_path / "clips.glb"
    gltf.write_glb(doc, out_path)
    doc2 = gltf.read_glb(out_path)

    assert doc2.skeleton is not None
    assert doc2.skeleton.names == skeleton.names
    assert doc2.skeleton.parents == skeleton.parents
    np.testing.assert_allclose(doc2.skeleton.rest_positions, skeleton.rest_positions, atol=2e-4)
    for a, b in zip(doc2.skeleton.rest_rotations, skeleton.rest_rotations):
        assert _rot_close(a, b)

    assert len(doc2.clips) == 1
    assert doc2.clips[0].name == "idle"

    report = doc2.extras["gltf_report"]
    assert report["has_skins"] is False
    assert report["has_animations"] is True


def test_encoding_matches_contract_pinned_fields(tmp_path: Path):
    """§1.5's pinned encoding, parsed directly out of the emitted GLB rather
    than through `read_glb` (which tolerates far more than the writer is
    allowed to produce): LINEAR samplers, `_IR_REGION` as UNSIGNED_BYTE,
    FLOAT positions/normals/morph-target deltas, a `uint32` index buffer when
    an index exceeds `uint16` range, and an inverse bind matrix that actually
    inverts the joint's rest world transform (T-GAR-14, §8.1). The skeleton
    root carries a non-identity rotation and a non-zero position so the
    parent-relative TRS conversion is actually exercised.
    """
    root_rot = mathutil.q_from_axis_angle(np.array([0.3, 0.7, -0.2]), 40.0)
    child_rot = mathutil.q_from_axis_angle(np.array([1.0, 0.0, 0.0]), 25.0)
    skeleton = gltf.Skeleton(
        names=["root", "child"],
        parents=[-1, 0],
        rest_positions=np.array([[0.3, 0.4, -0.1], [0.3, 1.0, -0.1]], dtype=np.float64),
        rest_rotations=np.array([root_rot, child_rot], dtype=np.float64),
    )

    n_verts = 32769  # forces at least one index > uint16 range
    positions = np.zeros((n_verts, 3), dtype=np.float64)
    positions[:, 1] = np.linspace(0.0, 1.0, n_verts)
    normals = np.zeros((n_verts, 3), dtype=np.float64)
    normals[:, 2] = 1.0
    joints = np.zeros((n_verts, 4), dtype=np.int64)
    weights = np.zeros((n_verts, 4), dtype=np.float64)
    weights[:, 0] = 1.0
    region = np.ones((n_verts,), dtype=np.uint8)
    big_index = n_verts - 1
    indices = np.array([[0, 1, big_index]], dtype=np.int64)
    targets = {"ir_shape": positions * 0.01}

    prim = gltf.Primitive(
        name="body_mesh",
        positions=positions,
        indices=indices,
        normals=normals,
        joints=joints,
        weights=weights,
        targets=targets,
        region=region,
        material=None,
        extras={},
    )

    times = np.array([0.0, 1.0 / 30.0], dtype=np.float64)
    root_translation = np.array([[0.0, 0.0, 0.0], [0.0, 0.0, 0.01]], dtype=np.float64)
    clip = gltf.AnimationClip(
        name="clip",
        rotations={"child": np.stack([child_rot, child_rot])},
        root_translation=root_translation,
        times=times,
    )

    doc = gltf.Document(primitives=[prim], skeleton=skeleton, sockets=[], clips=[clip], extras={}, materials={})
    out_path = tmp_path / "encoding.glb"
    gltf.write_glb(doc, out_path)

    data = out_path.read_bytes()
    json_length, json_type = struct.unpack_from("<II", data, 12)
    assert json_type == _CHUNK_JSON
    json_bytes = data[20 : 20 + json_length]
    gltf_json = json.loads(json_bytes.decode("utf-8"))
    bin_offset = 20 + json_length
    bin_length, bin_type = struct.unpack_from("<II", data, bin_offset)
    assert bin_type == _CHUNK_BIN
    bin_bytes = data[bin_offset + 8 : bin_offset + 8 + bin_length]

    accessors = gltf_json["accessors"]
    buffer_views = gltf_json["bufferViews"]
    _comp_dtype = {5121: np.uint8, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
    _comp_count = {"SCALAR": 1, "VEC3": 3, "VEC4": 4, "MAT4": 16}

    def read_acc(idx: int) -> np.ndarray:
        acc = accessors[idx]
        bv = buffer_views[acc["bufferView"]]
        dtype = _comp_dtype[acc["componentType"]]
        n_comp = _comp_count[acc["type"]]
        off = bv.get("byteOffset", 0)
        count = acc["count"]
        raw = bin_bytes[off : off + count * n_comp * np.dtype(dtype).itemsize]
        return np.frombuffer(raw, dtype=dtype).reshape(count, n_comp)

    # All animation samplers use LINEAR interpolation.
    for anim in gltf_json["animations"]:
        for sampler in anim["samplers"]:
            assert sampler["interpolation"] == "LINEAR"

    mesh = gltf_json["meshes"][0]
    gp = mesh["primitives"][0]

    # _IR_REGION is UNSIGNED_BYTE SCALAR.
    region_acc = accessors[gp["attributes"]["_IR_REGION"]]
    assert region_acc["componentType"] == 5121
    assert region_acc["type"] == "SCALAR"

    # POSITION / NORMAL / morph target deltas are FLOAT.
    for acc_idx in (gp["attributes"]["POSITION"], gp["attributes"]["NORMAL"], gp["targets"][0]["POSITION"]):
        assert accessors[acc_idx]["componentType"] == 5126

    # The index buffer holds a value beyond uint16 range and is UNSIGNED_INT.
    idx_acc_idx = gp["indices"]
    idx_arr = read_acc(idx_acc_idx).reshape(-1)
    assert int(idx_arr.max()) == big_index
    assert accessors[idx_acc_idx]["componentType"] == 5125

    # inverseBindMatrices really invert each joint's rest world matrix.
    skin = gltf_json["skins"][0]
    ibm_flat = read_acc(skin["inverseBindMatrices"])  # (J, 16), column-major per glTF
    joint_node_indices = skin["joints"]
    nodes_json = gltf_json["nodes"]

    def world_matrix(node_idx: int) -> np.ndarray:
        node = nodes_json[node_idx]
        t = np.array(node.get("translation", (0.0, 0.0, 0.0)))
        r = np.array(node.get("rotation", (0.0, 0.0, 0.0, 1.0)))
        m = np.eye(4)
        m[:3, :3] = mathutil.q_to_matrix(r)
        m[:3, 3] = t
        parent_idx = next((pi for pi, pnode in enumerate(nodes_json) if node_idx in pnode.get("children", [])), None)
        return m if parent_idx is None else world_matrix(parent_idx) @ m

    for k, node_idx in enumerate(joint_node_indices):
        ibm = ibm_flat[k].astype(np.float64).reshape(4, 4, order="F")
        product = ibm @ world_matrix(node_idx)
        np.testing.assert_allclose(product, np.eye(4), atol=1e-4)


def test_gltf_report_surfaces_extensions_and_forbidden_texture_slots(tmp_path: Path):
    """§4.2 forbids glTF extensions and any texture slot outside baseColor,
    normal and metallicRoughness (T-GAR-14). A non-conforming source must not
    read back looking clean: `gltf_report` has to surface a required
    extension, a per-material `extensions` block, the raw material count, and
    any extra texture slot (with its dimensions, even though it is not one of
    the three slots `Document.materials` carries)."""
    png = _make_png(2048, 8)
    buf = bytearray(png)
    buf += b"\x00" * ((4 - len(buf) % 4) % 4)

    gltf_json = {
        "asset": {"version": "2.0"},
        "extensionsUsed": ["KHR_materials_sheen"],
        "extensionsRequired": ["KHR_materials_sheen"],
        "scene": 0,
        "scenes": [{"nodes": []}],
        "nodes": [],
        "meshes": [],
        "materials": [
            {
                "name": "cloth",
                "pbrMetallicRoughness": {"baseColorFactor": [1, 1, 1, 1]},
                "extensions": {"KHR_materials_sheen": {}},
                "emissiveTexture": {"index": 0},
                "occlusionTexture": {"index": 0},
            }
        ],
        "textures": [{"source": 0}],
        "images": [{"bufferView": 0, "mimeType": "image/png"}],
        "bufferViews": [{"buffer": 0, "byteOffset": 0, "byteLength": len(png)}],
        "buffers": [{"byteLength": len(buf)}],
    }
    out_path = tmp_path / "noncompliant.glb"
    out_path.write_bytes(_pack_glb(gltf_json, buf))

    doc = gltf.read_glb(out_path)
    report = doc.extras["gltf_report"]

    assert report["extensions_used"] == ["KHR_materials_sheen"]
    assert report["material_count"] == 1
    assert report["extra_texture_slots"] == {"cloth": ["emissiveTexture", "occlusionTexture"]}
    assert report["texture_dimensions"]["cloth"]["emissiveTexture"] == (2048, 8)
    assert report["texture_dimensions"]["cloth"]["occlusionTexture"] == (2048, 8)
    # Not one of the three slots Document.materials carries -- unaffected.
    assert doc.materials["cloth"]["baseColorTexture"] is None


def test_gltf_report_texture_dimensions_distinguish_absent_from_unmeasurable(tmp_path: Path):
    """A texture slot with an image that isn't a PNG must record `None` in
    `texture_dimensions`, not be silently omitted -- "unmeasurable" and
    "absent" are different findings for T-GAR-14."""
    not_a_png = b"not a png at all, just bytes"
    buf = bytearray(not_a_png)
    buf += b"\x00" * ((4 - len(buf) % 4) % 4)

    gltf_json = {
        "asset": {"version": "2.0"},
        "scene": 0,
        "scenes": [{"nodes": []}],
        "nodes": [],
        "meshes": [],
        "materials": [{"name": "cloth", "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}}}],
        "textures": [{"source": 0}],
        "images": [{"bufferView": 0, "mimeType": "image/png"}],
        "bufferViews": [{"buffer": 0, "byteOffset": 0, "byteLength": len(not_a_png)}],
        "buffers": [{"byteLength": len(buf)}],
    }
    out_path = tmp_path / "not_png.glb"
    out_path.write_bytes(_pack_glb(gltf_json, buf))

    doc = gltf.read_glb(out_path)
    report = doc.extras["gltf_report"]
    assert "baseColorTexture" in report["texture_dimensions"]["cloth"]
    assert report["texture_dimensions"]["cloth"]["baseColorTexture"] is None
    # The raw bytes still round-trip even though they aren't a decodable PNG.
    assert doc.materials["cloth"]["baseColorTexture"] == not_a_png


def test_read_glb_rejects_non_embedded_image(tmp_path: Path):
    """§4.2 requires embedded PNG textures. An image given by `uri` instead of
    `bufferView` is not embedded and must raise a clear `ValueError`, not a
    bare `KeyError` from inside `read_image`."""
    gltf_json = {
        "asset": {"version": "2.0"},
        "scene": 0,
        "scenes": [{"nodes": []}],
        "nodes": [],
        "meshes": [],
        "materials": [{"name": "cloth", "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}}}],
        "textures": [{"source": 0}],
        "images": [{"uri": "external.png", "mimeType": "image/png"}],
        "buffers": [{"byteLength": 0}],
    }
    out_path = tmp_path / "external_uri.glb"
    out_path.write_bytes(_pack_glb(gltf_json, bytearray()))

    with pytest.raises(ValueError, match="not embedded"):
        gltf.read_glb(out_path)


def test_grouping_empties_over_static_meshes_do_not_flag_as_armature(tmp_path: Path):
    """§4.2 explicitly permits mesh-less grouping nodes on a static source
    ("nodes without a mesh are ignored after their transforms are applied to
    their children", T-GAR-02). A garment source built as
    `garment_group -> {front_group -> mesh, back_group -> mesh}` has three
    mesh-less nodes forming a connected run, but each one's subtree bottoms
    out in a real mesh -- it is grouping, not a bone chain -- so it must not
    trip `has_armature` (which exists so T-GAR-01 can reject an actual rig).
    """
    buf = bytearray()
    accessors: list[dict] = []
    buffer_views: list[dict] = []

    def pad4():
        while len(buf) % 4:
            buf.append(0)

    def add_bv(data: bytes, target=None) -> int:
        pad4()
        offset = len(buf)
        buf.extend(data)
        bv = {"buffer": 0, "byteOffset": offset, "byteLength": len(data)}
        if target is not None:
            bv["target"] = target
        buffer_views.append(bv)
        return len(buffer_views) - 1

    def add_accessor(arr: np.ndarray, component_type: int, type_: str, target=None) -> int:
        bv = add_bv(arr.tobytes(), target)
        accessors.append({"bufferView": bv, "componentType": component_type, "count": int(arr.shape[0]), "type": type_})
        return len(accessors) - 1

    positions = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0]], dtype=np.float32)
    front_pos_acc = add_accessor(positions, 5126, "VEC3", target=34962)
    back_pos_acc = add_accessor(positions, 5126, "VEC3", target=34962)
    front_idx_acc = add_accessor(np.array([0, 1, 2], dtype=np.uint16), 5123, "SCALAR", target=34963)
    back_idx_acc = add_accessor(np.array([0, 1, 2], dtype=np.uint16), 5123, "SCALAR", target=34963)

    gltf_json = {
        "asset": {"version": "2.0"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [
            {"name": "garment_group", "children": [1, 2]},
            {"name": "front_group", "children": [3]},
            {"name": "back_group", "children": [4]},
            {"name": "soft_tunic_front", "mesh": 0},
            {"name": "soft_tunic_back", "mesh": 1},
        ],
        "meshes": [
            {"primitives": [{"attributes": {"POSITION": front_pos_acc}, "indices": front_idx_acc, "mode": 4}]},
            {"primitives": [{"attributes": {"POSITION": back_pos_acc}, "indices": back_idx_acc, "mode": 4}]},
        ],
        "accessors": accessors,
        "bufferViews": buffer_views,
        "buffers": [{"byteLength": len(buf)}],
    }
    out_path = tmp_path / "grouping_empties.glb"
    out_path.write_bytes(_pack_glb(gltf_json, buf))

    doc = gltf.read_glb(out_path)
    report = doc.extras["gltf_report"]
    assert report["has_skins"] is False
    assert report["has_armature"] is False


def test_root_translation_channel_selects_root_node_not_last_channel(tmp_path: Path):
    """A baked DCC export keys location on every bone (the shape `import_clip`
    feeds on, plan Task 6). Only the channel targeting the actual root node
    is root motion (§2.10, §8.1, T-ANM-01); a later translation channel on
    some other bone must not overwrite it, no matter the channel order.
    """
    buf = bytearray()
    accessors: list[dict] = []
    buffer_views: list[dict] = []

    def pad4():
        while len(buf) % 4:
            buf.append(0)

    def add_bv(data: bytes, target=None) -> int:
        pad4()
        offset = len(buf)
        buf.extend(data)
        bv = {"buffer": 0, "byteOffset": offset, "byteLength": len(data)}
        if target is not None:
            bv["target"] = target
        buffer_views.append(bv)
        return len(buffer_views) - 1

    def add_accessor(arr: np.ndarray, component_type: int, type_: str, target=None) -> int:
        bv = add_bv(arr.tobytes(), target)
        accessors.append({"bufferView": bv, "componentType": component_type, "count": int(arr.shape[0]), "type": type_})
        return len(accessors) - 1

    times = np.array([0.0, 1.0 / 30.0], dtype=np.float32)
    root_output = np.array([[0.0, 0.0, 0.0], [0.0, 0.0, 0.5]], dtype=np.float32)
    hand_output = np.array([[0.0, 0.0, 0.0], [0.01, 0.0, 0.0]], dtype=np.float32)

    time_acc = add_accessor(times, 5126, "SCALAR")
    accessors[time_acc]["min"] = [0.0]
    accessors[time_acc]["max"] = [1.0 / 30.0]
    root_out_acc = add_accessor(root_output, 5126, "VEC3")
    hand_out_acc = add_accessor(hand_output, 5126, "VEC3")

    gltf_json = {
        "asset": {"version": "2.0"},
        "scene": 0,
        "scenes": [{"nodes": [0, 1]}],
        # The non-root node's channel is declared (and appears in the
        # animation's channel list) AFTER the root's, so a naive
        # "last write wins" reader picks the wrong one.
        "nodes": [{"name": "root"}, {"name": "hand_L"}],
        "animations": [
            {
                "name": "baked_walk",
                "samplers": [
                    {"input": time_acc, "output": root_out_acc, "interpolation": "LINEAR"},
                    {"input": time_acc, "output": hand_out_acc, "interpolation": "LINEAR"},
                ],
                "channels": [
                    {"sampler": 0, "target": {"node": 0, "path": "translation"}},
                    {"sampler": 1, "target": {"node": 1, "path": "translation"}},
                ],
            }
        ],
        "meshes": [],
        "accessors": accessors,
        "bufferViews": buffer_views,
        "buffers": [{"byteLength": len(buf)}],
    }
    out_path = tmp_path / "baked_translation.glb"
    out_path.write_bytes(_pack_glb(gltf_json, buf))

    doc = gltf.read_glb(out_path)
    assert len(doc.clips) == 1
    clip = doc.clips[0]
    assert clip.root_translation is not None
    np.testing.assert_allclose(clip.root_translation, root_output.astype(np.float64), atol=1e-6)


# --------------------------------------------------------------------------
# TEXCOORD_0 (Task 1)
# --------------------------------------------------------------------------


def test_texcoord0_normalized_unsigned_short_divides_by_full_scale(tmp_path):
    """glTF permits TEXCOORD_0 as normalised UNSIGNED_SHORT, not just FLOAT:
    the reader must honour `accessor["normalized"]` and divide by 65535, not
    read the raw integers as if they were already [0, 1] floats."""
    buf = bytearray()
    accessors: list[dict] = []
    buffer_views: list[dict] = []

    def pad4():
        while len(buf) % 4:
            buf.append(0)

    def add_bv(data: bytes, target=None) -> int:
        pad4()
        offset = len(buf)
        buf.extend(data)
        bv = {"buffer": 0, "byteOffset": offset, "byteLength": len(data)}
        if target is not None:
            bv["target"] = target
        buffer_views.append(bv)
        return len(buffer_views) - 1

    def add_accessor(arr: np.ndarray, component_type: int, type_: str, target=None, normalized=False) -> int:
        bv = add_bv(arr.tobytes(), target)
        acc = {"bufferView": bv, "componentType": component_type, "count": int(arr.shape[0]), "type": type_}
        if normalized:
            acc["normalized"] = True
        accessors.append(acc)
        return len(accessors) - 1

    positions = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0]], dtype=np.float32)
    raw_texcoords = np.array([[0, 0], [65535, 0], [0, 65535]], dtype=np.uint16)
    pos_acc = add_accessor(positions, 5126, "VEC3", target=34962)
    texcoord_acc = add_accessor(raw_texcoords, 5123, "VEC2", target=34962, normalized=True)  # UNSIGNED_SHORT
    idx_acc = add_accessor(np.array([0, 1, 2], dtype=np.uint16), 5123, "SCALAR", target=34963)

    gltf_json = {
        "asset": {"version": "2.0"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"name": "quad", "mesh": 0}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": pos_acc, "TEXCOORD_0": texcoord_acc}, "indices": idx_acc, "mode": 4}]}],
        "accessors": accessors,
        "bufferViews": buffer_views,
        "buffers": [{"byteLength": len(buf)}],
    }
    out_path = tmp_path / "normalized_ushort_uv.glb"
    out_path.write_bytes(_pack_glb(gltf_json, buf))

    doc = gltf.read_glb(out_path)
    prim = doc.primitives[0]
    assert prim.texcoords is not None
    expected = raw_texcoords.astype(np.float64) / 65535.0
    np.testing.assert_allclose(prim.texcoords, expected, atol=1e-6)


def test_texcoord0_normalized_unsigned_byte_divides_by_255(tmp_path):
    """The other normalised form glTF permits for TEXCOORD_0: UNSIGNED_BYTE
    divides by 255. A reader that only handled UNSIGNED_SHORT would hand
    back raw 0..255 integers here."""
    buf = bytearray()
    accessors: list[dict] = []
    buffer_views: list[dict] = []

    def add_bv(data: bytes, target=None) -> int:
        while len(buf) % 4:
            buf.append(0)
        offset = len(buf)
        buf.extend(data)
        bv = {"buffer": 0, "byteOffset": offset, "byteLength": len(data)}
        if target is not None:
            bv["target"] = target
        buffer_views.append(bv)
        return len(buffer_views) - 1

    def add_accessor(arr: np.ndarray, component_type: int, type_: str, target=None, normalized=False) -> int:
        bv = add_bv(arr.tobytes(), target)
        acc = {"bufferView": bv, "componentType": component_type, "count": int(arr.shape[0]), "type": type_}
        if normalized:
            acc["normalized"] = True
        accessors.append(acc)
        return len(accessors) - 1

    positions = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0]], dtype=np.float32)
    raw_texcoords = np.array([[0, 51], [255, 0], [102, 255]], dtype=np.uint8)
    pos_acc = add_accessor(positions, 5126, "VEC3", target=34962)
    texcoord_acc = add_accessor(raw_texcoords, 5121, "VEC2", target=34962, normalized=True)  # UNSIGNED_BYTE
    idx_acc = add_accessor(np.array([0, 1, 2], dtype=np.uint16), 5123, "SCALAR", target=34963)

    gltf_json = {
        "asset": {"version": "2.0"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"name": "quad", "mesh": 0}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": pos_acc, "TEXCOORD_0": texcoord_acc}, "indices": idx_acc, "mode": 4}]}],
        "accessors": accessors,
        "bufferViews": buffer_views,
        "buffers": [{"byteLength": len(buf)}],
    }
    out_path = tmp_path / "normalized_ubyte_uv.glb"
    out_path.write_bytes(_pack_glb(gltf_json, buf))

    prim = gltf.read_glb(out_path).primitives[0]
    assert prim.texcoords is not None
    np.testing.assert_allclose(prim.texcoords, raw_texcoords.astype(np.float64) / 255.0, atol=1e-6)


def test_texcoord0_present_on_only_one_of_two_glTF_primitives_drops_for_merged_group(tmp_path):
    """Two glTF mesh-primitives on one node sharing one material (so they
    merge into a single `Primitive`, §4.3): only one of them carries
    TEXCOORD_0. The merged Primitive must come back with `texcoords is None`,
    exactly as normals do today when only some of a node's glTF primitives
    carry an optional attribute (`_merge_optional`)."""
    buf = bytearray()
    accessors: list[dict] = []
    buffer_views: list[dict] = []

    def pad4():
        while len(buf) % 4:
            buf.append(0)

    def add_bv(data: bytes, target=None) -> int:
        pad4()
        offset = len(buf)
        buf.extend(data)
        bv = {"buffer": 0, "byteOffset": offset, "byteLength": len(data)}
        if target is not None:
            bv["target"] = target
        buffer_views.append(bv)
        return len(buffer_views) - 1

    def add_accessor(arr: np.ndarray, component_type: int, type_: str, target=None) -> int:
        bv = add_bv(arr.tobytes(), target)
        accessors.append({"bufferView": bv, "componentType": component_type, "count": int(arr.shape[0]), "type": type_})
        return len(accessors) - 1

    pos_a = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0]], dtype=np.float32)
    pos_b = np.array([[2.0, 0.0, 0.0], [3.0, 0.0, 0.0], [2.0, 1.0, 0.0]], dtype=np.float32)
    texcoords_a = np.array([[0.0, 0.0], [1.0, 0.0], [0.0, 1.0]], dtype=np.float32)
    pos_a_acc = add_accessor(pos_a, 5126, "VEC3", target=34962)
    pos_b_acc = add_accessor(pos_b, 5126, "VEC3", target=34962)
    texcoord_a_acc = add_accessor(texcoords_a, 5126, "VEC2", target=34962)
    idx_a_acc = add_accessor(np.array([0, 1, 2], dtype=np.uint16), 5123, "SCALAR", target=34963)
    idx_b_acc = add_accessor(np.array([0, 1, 2], dtype=np.uint16), 5123, "SCALAR", target=34963)

    gltf_json = {
        "asset": {"version": "2.0"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"name": "torso", "mesh": 0}],
        "meshes": [
            {
                "primitives": [
                    {"attributes": {"POSITION": pos_a_acc, "TEXCOORD_0": texcoord_a_acc}, "indices": idx_a_acc, "material": 0, "mode": 4},
                    {"attributes": {"POSITION": pos_b_acc}, "indices": idx_b_acc, "material": 0, "mode": 4},
                ]
            }
        ],
        "materials": [{"name": "cloth", "pbrMetallicRoughness": {}}],
        "accessors": accessors,
        "bufferViews": buffer_views,
        "buffers": [{"byteLength": len(buf)}],
    }
    out_path = tmp_path / "mixed_texcoord_presence.glb"
    out_path.write_bytes(_pack_glb(gltf_json, buf))

    doc = gltf.read_glb(out_path)
    assert len(doc.primitives) == 1
    assert doc.primitives[0].texcoords is None


def test_write_glb_without_texcoords_emits_no_texcoord0_accessor(tmp_path):
    """A Primitive with `texcoords=None` must not gain a TEXCOORD_0 attribute
    (and empty accessor) in the emitted glTF -- the writer only emits the key
    when there is actually an array to back it."""
    positions = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0]], dtype=np.float64)
    indices = np.array([[0, 1, 2]], dtype=np.int64)
    prim = gltf.Primitive(name="plain", positions=positions, indices=indices, material=None)
    doc = gltf.Document(primitives=[prim], skeleton=None, sockets=[], clips=[], extras={}, materials={})
    out_path = tmp_path / "no_texcoords.glb"
    gltf.write_glb(doc, out_path)

    data = out_path.read_bytes()
    json_length, json_type = struct.unpack_from("<II", data, 12)
    assert json_type == _CHUNK_JSON
    gltf_json = json.loads(data[20 : 20 + json_length].decode("utf-8"))
    gp = gltf_json["meshes"][0]["primitives"][0]
    assert "TEXCOORD_0" not in gp["attributes"]
