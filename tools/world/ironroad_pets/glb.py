"""Writes a pet as the binary glTF the app reads (`TravellerModel`): one skin,
one picture, joints that rest square to the world, and named points."""
from __future__ import annotations

import json
import struct
from dataclasses import dataclass

import numpy as np

from ironroad_props import png


@dataclass
class Pet:
    name: str
    joints: list          # (name, parent, place)
    sockets: list         # (name, joint, place)
    points: np.ndarray    # (V, 3)
    uv: np.ndarray        # (V, 2), from the picture's top left
    held: np.ndarray      # (V, 4) which joints
    share: np.ndarray     # (V, 4) how much with each
    faces: np.ndarray     # (F, 3)
    normals: np.ndarray   # (V, 3), for the pictures drawn here: the app works out its own
    skin: np.ndarray      # (H, W, 3) uint8
    stuff: str = "coat"   # what the app's light takes it for: hair, unless it is one of `TravellerStuff`


def encode(pet: Pet) -> bytes:
    binary, views, lists = bytearray(), [], []

    def view(data: bytes) -> int:
        while len(binary) % 4:
            binary.append(0)
        views.append({"buffer": 0, "byteOffset": len(binary), "byteLength": len(data)})
        binary.extend(data)
        return len(views) - 1

    def numbers(values: np.ndarray, kind: str, code: int, dtype: str, **more) -> int:
        lists.append({"bufferView": view(values.astype(dtype).tobytes()), "componentType": code, "count": len(values), "type": kind, **more})
        return len(lists) - 1

    points = pet.points.astype("<f4")
    low, high = points.min(axis=0).tolist(), points.max(axis=0).tolist()
    attributes = {
        "POSITION": numbers(points, "VEC3", 5126, "<f4", min=low, max=high),
        "NORMAL": numbers(pet.normals, "VEC3", 5126, "<f4"), "TEXCOORD_0": numbers(pet.uv, "VEC2", 5126, "<f4"),
        "JOINTS_0": numbers(pet.held, "VEC4", 5123, "<u2"), "WEIGHTS_0": numbers(pet.share, "VEC4", 5126, "<f4"),
    }
    corners = numbers(pet.faces.reshape(-1), "SCALAR", 5125, "<u4")
    place = {name: np.array(at, float) for name, _, at in pet.joints}
    back = np.tile(np.eye(4), (len(pet.joints), 1, 1))
    back[:, 3, :3] = [-place[name] for name, _, _ in pet.joints]
    bind = numbers(back.reshape(-1, 16), "MAT4", 5126, "<f4")

    order = [name for name, _, _ in pet.joints]
    nodes = []
    for name, parent, at in pet.joints + pet.sockets:
        step = np.array(at, float) - (place[parent] if parent else 0)
        role = "joint" if name in place else "socket"
        node = {"name": name, "translation": [round(float(v), 6) for v in step],
                "extras": {"ironroad": {"role": role, **({"parent": parent} if parent else {})}}}
        below = [i for i, (_, p, _) in enumerate(pet.joints + pet.sockets) if p == name]
        if below:
            node["children"] = below
        nodes.append(node)
    nodes.append({"name": pet.name, "mesh": 0, "skin": 0})
    gltf = {
        "asset": {"version": "2.0", "generator": "tools/world/ironroad_pets"},
        "scene": 0, "scenes": [{"nodes": [0, len(nodes) - 1]}], "nodes": nodes,
        "meshes": [{"name": pet.name, "primitives": [{"attributes": attributes, "indices": corners, "material": 0}]}],
        "skins": [{"joints": list(range(len(order))), "skeleton": 0, "inverseBindMatrices": bind}],
        "materials": [{"name": pet.stuff, "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicFactor": 0, "roughnessFactor": 0.92}}],
        "textures": [{"source": 0}], "images": [{"bufferView": view(png.encode(pet.skin)), "mimeType": "image/png"}],
        "accessors": lists, "bufferViews": views, "buffers": [{"byteLength": 0}],
    }
    while len(binary) % 4:
        binary.append(0)
    gltf["buffers"][0]["byteLength"] = len(binary)
    text = json.dumps(gltf, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    whole = 12 + 8 + len(text) + 8 + len(binary)
    return (struct.pack("<III", 0x46546C67, 2, whole) + struct.pack("<II", len(text), 0x4E4F534A) + text
            + struct.pack("<II", len(binary), 0x004E4942) + bytes(binary))
