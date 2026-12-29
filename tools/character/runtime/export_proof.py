#!/usr/bin/env python3
"""Derive the isolated RealityKit proof from committed glTF; never author a body.

Run with the pinned runtime/requirements.txt environment. All geometry, skin
weights, growth offsets and joint poses come from the existing technical assets.
The demo's walk is explicitly in-place; source root travel is retained in the
manifest, not applied to a game journey. No network or gameplay state is read.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path
import struct
import tempfile
import zipfile

from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, UsdSkel, UsdUtils, Vt

ROOT = Path(__file__).resolve().parents[3]
BODY = "design/assets/character/body/base_body.glb"
CLIPS = "design/assets/character/body/clips.glb"
ARMOUR = "design/assets/character/garments/cuirass_iron/cuirass_iron.glb"
SPEAR = "design/assets/character/props/spear_ash/spear_ash.glb"
KEYS = ["ir_mass_upper", "ir_mass_lower", "ir_lean",
        "ir_mass_upper_x_lean", "ir_mass_lower_x_lean"]
FPS = 30
SEGMENTS = {"idle_stand": (0, 120), "walk": (121, 32)}


class GLB:
    def __init__(self, path):
        self.path = Path(path)
        raw = self.path.read_bytes()
        magic, version, length = struct.unpack_from("<4sII", raw)
        if magic != b"glTF" or version != 2 or length != len(raw):
            raise ValueError(f"invalid glTF 2 container: {path}")
        self.sha256 = hashlib.sha256(raw).hexdigest()
        json_length, chunk = struct.unpack_from("<II", raw, 12)
        if chunk != 0x4E4F534A:
            raise ValueError("expected JSON chunk")
        self.doc = json.loads(raw[20:20 + json_length])
        binary_offset = 20 + json_length
        binary_length, chunk = struct.unpack_from("<II", raw, binary_offset)
        if chunk != 0x004E4942:
            raise ValueError("expected embedded binary chunk")
        self.binary = raw[binary_offset + 8:binary_offset + 8 + binary_length]

    def accessor(self, index):
        a = self.doc["accessors"][index]
        if a.get("sparse") or a.get("normalized"):
            raise ValueError("proof converter requires dense, unnormalised accessors")
        fmt = {5121: "B", 5123: "H", 5125: "I", 5126: "f"}[a["componentType"]]
        count = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}[a["type"]]
        view = self.doc["bufferViews"][a["bufferView"]]
        if view.get("buffer", 0) != 0:
            raise ValueError("external buffers are not accepted")
        size = struct.calcsize("<" + fmt * count)
        stride = view.get("byteStride", size)
        offset = view.get("byteOffset", 0) + a.get("byteOffset", 0)
        values = [struct.unpack_from("<" + fmt * count, self.binary, offset + i * stride)
                  for i in range(a["count"])]
        return [v[0] for v in values] if count == 1 else values


def local_matrix(node):
    if "matrix" in node:
        return Gf.Matrix4d(*node["matrix"])
    x, y, z, w = node.get("rotation", (0, 0, 0, 1))
    result = Gf.Matrix4d(1).SetRotate(Gf.Quatd(w, Gf.Vec3d(x, y, z)))
    result.SetTranslateOnly(Gf.Vec3d(*node.get("translation", (0, 0, 0))))
    if node.get("scale", [1, 1, 1]) != [1, 1, 1]:
        raise ValueError("unexpected scaled canonical node")
    return result


def skeleton_data(body):
    nodes = body.doc["nodes"]
    parents = {child: i for i, node in enumerate(nodes) for child in node.get("children", [])}
    indices = body.doc["skins"][0]["joints"]
    if len(indices) != 26:
        raise ValueError("the proof must use the canonical 26-joint rig")
    def joint_path(index):
        prefix = joint_path(parents[index]) + "/" if index in parents else ""
        return prefix + nodes[index]["name"]
    def world(index):
        local = local_matrix(nodes[index])
        return local * world(parents[index]) if index in parents else local
    return {
        "indices": indices,
        "joints": [joint_path(i) for i in indices],
        "names": [nodes[i]["name"] for i in indices],
        "rest": [local_matrix(nodes[i]) for i in indices],
        "bind": [Gf.Matrix4d(*m).GetInverse() for m in body.accessor(body.doc["skins"][0]["inverseBindMatrices"])],
        "weaponSocket": world(next(i for i, n in enumerate(nodes) if n["name"] == "socket_weapon")),
    }


def normals(points, triangles):
    result = [[0., 0., 0.] for _ in points]
    for a, b, c in zip(triangles[::3], triangles[1::3], triangles[2::3]):
        u = [points[b][i] - points[a][i] for i in range(3)]
        v = [points[c][i] - points[a][i] for i in range(3)]
        n = (u[1]*v[2]-u[2]*v[1], u[2]*v[0]-u[0]*v[2], u[0]*v[1]-u[1]*v[0])
        for index in (a, b, c):
            for axis in range(3):
                result[index][axis] += n[axis]
    return [tuple(x / (math.sqrt(sum(v*v for v in n)) or 1) for x in n) for n in result]


def material(stage, name, color, metal=0):
    mat = UsdShade.Material.Define(stage, f"/Avatar/Materials/{name}")
    shader = UsdShade.Shader.Define(stage, str(mat.GetPath()) + "/Surface")
    shader.CreateIdAttr("UsdPreviewSurface")
    shader.CreateInput("diffuseColor", Sdf.ValueTypeNames.Color3f).Set(Gf.Vec3f(*color))
    shader.CreateInput("roughness", Sdf.ValueTypeNames.Float).Set(0.6)
    shader.CreateInput("metallic", Sdf.ValueTypeNames.Float).Set(float(metal))
    mat.CreateSurfaceOutput().ConnectToSource(shader.ConnectableAPI(), "surface")
    return mat


def add_meshes(stage, source, rig, skeleton, kind):
    counts = []
    for node in source.doc["nodes"]:
        if "mesh" not in node:
            continue
        source_mesh = source.doc["meshes"][node["mesh"]]
        key_names = source_mesh.get("extras", {}).get("targetNames", [])
        if kind != "weapon" and key_names != KEYS:
            raise ValueError("all five growth keys must survive conversion")
        if kind != "weapon":
            skin = source.doc["skins"][node["skin"]]
            if [source.doc["nodes"][i]["name"] for i in skin["joints"]] != rig["names"]:
                raise ValueError("garment rig differs from canonical body")
        for ordinal, primitive in enumerate(source_mesh["primitives"]):
            if primitive.get("mode", 4) != 4:
                raise ValueError("only triangle meshes are accepted")
            name = f"{kind}_{node['name']}_{ordinal}"
            mesh = UsdGeom.Mesh.Define(stage, "/Avatar/" + name)
            attrs = primitive["attributes"]
            points = source.accessor(attrs["POSITION"])
            if kind == "weapon":
                # The canonical prop GLB is already in character bind space.
                # Its socket node is metadata, not a parent of the mesh. Applying
                # that transform again makes the weapon float away from the hand.
                socket = next(n for n in source.doc["nodes"] if n["name"] == "socket_weapon")
                if local_matrix(socket) != rig["weaponSocket"]:
                    raise ValueError("prop socket differs from canonical bind socket")
            indices = source.accessor(primitive["indices"])
            base_normals = source.accessor(attrs["NORMAL"]) if "NORMAL" in attrs else normals(points, indices)
            mesh.CreatePointsAttr(Vt.Vec3fArray(points))
            mesh.CreateFaceVertexCountsAttr([3] * (len(indices) // 3))
            mesh.CreateFaceVertexIndicesAttr(indices)
            mesh.CreateSubdivisionSchemeAttr("none")
            mesh.CreateNormalsAttr(Vt.Vec3fArray(base_normals))
            mesh.SetNormalsInterpolation("vertex")
            mesh.CreateExtentAttr(UsdGeom.PointBased(mesh).ComputeExtent(Vt.Vec3fArray(points)))
            if "TEXCOORD_0" in attrs:
                UsdGeom.PrimvarsAPI(mesh).CreatePrimvar("st", Sdf.ValueTypeNames.TexCoord2fArray, "vertex").Set(
                    Vt.Vec2fArray(source.accessor(attrs["TEXCOORD_0"])))
            binding = UsdSkel.BindingAPI.Apply(mesh.GetPrim())
            binding.CreateSkeletonRel().SetTargets([skeleton.GetPath()])
            binding.CreateGeomBindTransformAttr(Gf.Matrix4d(1))
            if kind == "weapon":
                joints = [rig["names"].index("hand_R")] * len(points)
                weights = [1.] * len(points)
                influences = 1
            else:
                joints = [j for row in source.accessor(attrs["JOINTS_0"]) for j in row]
                weights = [w for row in source.accessor(attrs["WEIGHTS_0"]) for w in row]
                influences = 4
            binding.CreateJointIndicesPrimvar(False, influences).Set(joints)
            binding.CreateJointWeightsPrimvar(False, influences).Set(weights)
            if key_names:
                targets = []
                for key, target in zip(key_names, primitive["targets"]):
                    shape = UsdSkel.BlendShape.Define(stage, str(mesh.GetPath()) + "/" + key)
                    offsets = source.accessor(target["POSITION"])
                    shape.CreateOffsetsAttr(Vt.Vec3fArray(offsets))
                    moved = [tuple(p[i] + d[i] for i in range(3)) for p, d in zip(points, offsets)]
                    changed_normals = normals(moved, indices)
                    shape.CreateNormalOffsetsAttr(Vt.Vec3fArray([
                        tuple(a[i] - b[i] for i in range(3)) for a, b in zip(changed_normals, base_normals)]))
                    targets.append(shape.GetPath())
                binding.CreateBlendShapesAttr(key_names)
                binding.CreateBlendShapeTargetsRel().SetTargets(targets)
            color = (0.58, 0.43, 0.32) if kind == "body" else (0.32, 0.36, 0.39)
            if "soft" in name:
                color = (0.39, 0.27, 0.15)
            if "shaft" in name:
                color = (0.28, 0.16, 0.08)
            UsdShade.MaterialBindingAPI.Apply(mesh.GetPrim()).Bind(material(stage, name, color, int("rigid" in name)))
            counts.append({"name": name, "vertices": len(points), "triangles": len(indices)//3, "growthKeys": key_names})
    return counts


def add_animation(stage, clips, rig, skeleton):
    animation = UsdSkel.Animation.Define(stage, "/Avatar/Motion")
    animation.CreateJointsAttr(rig["joints"])
    translations = animation.CreateTranslationsAttr()
    rotations = animation.CreateRotationsAttr()
    scales = animation.CreateScalesAttr()
    # No animated blend weights: the app owns their controls while bones animate.
    animation.CreateBlendShapesAttr(KEYS)
    animation.CreateBlendShapeWeightsAttr([0.] * len(KEYS))
    UsdSkel.BindingAPI.Apply(skeleton.GetPrim()).CreateAnimationSourceRel().SetTargets([animation.GetPath()])
    by_name = {a["name"]: a for a in clips.doc["animations"]}
    for name, (start, frame_count) in SEGMENTS.items():
        channels = []
        for channel in by_name[name]["channels"]:
            sampler = by_name[name]["samplers"][channel["sampler"]]
            if sampler.get("interpolation", "LINEAR") != "LINEAR":
                raise ValueError("only canonical linear clip sampling is accepted")
            channels.append((channel["target"], clips.accessor(sampler["output"])))
        for frame in range(frame_count + 1):
            t, r = [], []
            for index in rig["indices"]:
                node = clips.doc["nodes"][index]
                t.append(Gf.Vec3f(*node.get("translation", (0, 0, 0))))
                x, y, z, w = node.get("rotation", (0, 0, 0, 1))
                r.append(Gf.Quatf(w, Gf.Vec3f(x, y, z)))
            for target, values in channels:
                joint = rig["indices"].index(target["node"])
                value = values[frame % frame_count]
                if target["path"] == "rotation":
                    x, y, z, w = value
                    r[joint] = Gf.Quatf(w, Gf.Vec3f(x, y, z))
                elif target["path"] == "translation":
                    # A stationary lab preview only; never erase source root travel.
                    if rig["names"][joint] != "root":
                        t[joint] = Gf.Vec3f(*value)
                else:
                    raise ValueError("unexpected animation channel")
            time = Usd.TimeCode(start + frame)
            translations.Set(Vt.Vec3fArray(t), time)
            rotations.Set(Vt.QuatfArray(r), time)
            scales.Set(Vt.Vec3hArray([Gf.Vec3h(1)] * len(r)), time)


def freeze_package_timestamps(path):
    """Freeze ZIP metadata without disturbing USDZ's required 64-byte alignment.

    OpenUSD's packager stamps current time into ZIP headers, although the crate
    is deterministic. Repacking with an ordinary ZIP writer loses alignment.
    Only the two DOS time/date fields in each header are changed; file data,
    CRCs, sizes, names, offsets and OpenUSD alignment padding remain untouched.
    """
    raw = bytearray(path.read_bytes())
    with zipfile.ZipFile(path) as archive:
        entries = archive.infolist()
    if raw[-22:-18] != b"PK\x05\x06":
        raise ValueError("expected comment-free, non-ZIP64 USDZ package")
    central = struct.unpack_from("<I", raw, len(raw) - 6)[0]
    for entry in entries:
        if raw[entry.header_offset:entry.header_offset + 4] != b"PK\x03\x04" or raw[central:central + 4] != b"PK\x01\x02":
            raise ValueError("unexpected USDZ header")
        struct.pack_into("<HH", raw, entry.header_offset + 10, 0, 0x5021)  # 2020-01-01
        struct.pack_into("<HH", raw, central + 12, 0, 0x5021)
        name, extra, comment = struct.unpack_from("<HHH", raw, central + 28)
        central += 46 + name + extra + comment
    path.write_bytes(raw)


def export(output):
    body, clips, armour, spear = [GLB(ROOT / path) for path in (BODY, CLIPS, ARMOUR, SPEAR)]
    rig = skeleton_data(body)
    output.mkdir(parents=True, exist_ok=True)
    manifest = {
        "version": 1, "kind": "technical-runtime-proof", "contract": "1.0.0", "fps": FPS,
        "sourceHashes": {path: asset.sha256 for path, asset in zip((BODY, CLIPS, ARMOUR, SPEAR), (body, clips, armour, spear))},
        "converterHash": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
        "usdVersion": list(Usd.GetVersion()), "joints": rig["names"], "growthKeys": KEYS,
        "rootMotionPolicy": "in-place lab preview only; source walk remains 1.280 metres per cycle",
        "clips": {name: {"start": start/FPS, "duration": count/FPS} for name, (start, count) in SEGMENTS.items()},
        "weaponSocket": {"name": "socket_weapon", "parent": "hand_R", "bindTransform": list(rig["weaponSocket"])},
        "assets": [],
    }
    # Convert each item with the SAME canonical rig/clip data. Separate roots let
    # RealityKit toggle kit without removing mesh parts from the body resource.
    for kind, source in (("body", body), ("armour", armour), ("weapon", spear)):
        with tempfile.TemporaryDirectory(prefix="ironroad-usd-proof-") as temp:
            usd = Path(temp) / "Avatar.usdc"
            stage = Usd.Stage.CreateNew(str(usd))
            root = UsdSkel.Root.Define(stage, "/Avatar")
            stage.SetDefaultPrim(root.GetPrim())
            UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.y)
            UsdGeom.SetStageMetersPerUnit(stage, 1.0)
            stage.SetTimeCodesPerSecond(FPS)
            stage.SetFramesPerSecond(FPS)
            stage.SetStartTimeCode(0)
            stage.SetEndTimeCode(153)
            skeleton = UsdSkel.Skeleton.Define(stage, "/Avatar/Skeleton")
            skeleton.CreateJointsAttr(rig["joints"])
            skeleton.CreateBindTransformsAttr(Vt.Matrix4dArray(rig["bind"]))
            skeleton.CreateRestTransformsAttr(Vt.Matrix4dArray(rig["rest"]))
            parts = add_meshes(stage, source, rig, skeleton, kind)
            add_animation(stage, clips, rig, skeleton)
            stage.GetRootLayer().Save()
            filename = "AvatarProof" + kind.title() + ".usdz"
            destination = output / filename
            if not UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(str(usd)), str(destination)):
                raise RuntimeError("USDZ packaging failed")
            freeze_package_timestamps(destination)
            manifest["assets"].append({"kind": kind, "file": filename, "parts": parts,
                                       "sha256": hashlib.sha256(destination.read_bytes()).hexdigest()})
    # Matrix rows need plain floats, not Gf vector objects, for portable JSON.
    manifest["weaponSocket"]["bindTransform"] = [list(row) for row in rig["weaponSocket"]]
    (output / "AvatarProofManifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Converted canonical technical assets: 26 joints, five growth keys, {len(manifest['assets'])} USDZs -> {output}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=ROOT / "app/sources/iOS/Resources/AvatarProof")
    export(parser.parse_args().out)
