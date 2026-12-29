"""One model as one `.usdz`: a mesh, its skin, and nothing to download.

`VistaMeshLoader` wants a single part with one to three materials. A model with
fire or lamplight in it has two, the second one glowing; the rest have one.
macOS's own `usdcat` and `sips` pack the mesh and the skin.
"""
from __future__ import annotations

import struct
import subprocess
import tempfile
import zlib
from pathlib import Path

import numpy as np

from . import png
from .bake import Model


def welded(model: Model) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Points, normals and places on the skin, each written once, and the corners' numbers."""
    corners = np.concatenate(
        [np.round(model.points.reshape(-1, 3), 5), np.round(model.normals.reshape(-1, 3), 4), np.round(model.uv.reshape(-1, 2), 5)], axis=1)
    once, first, which = np.unique(corners + 0.0, axis=0, return_index=True, return_inverse=True)
    # In the order the faces meet them, so that near corners are near in memory.
    order = np.argsort(first)
    place = np.empty(len(order), int)
    place[order] = np.arange(len(order))
    once = once[order]
    return once[:, :3], once[:, 3:6], once[:, 6:], place[which.reshape(-1)]


def text(model: Model, skin: str, mask: str | None = None) -> str:
    points, normals, uv, corners = welded(model)
    name = model.name

    def row(values, places) -> str:
        return ", ".join("(" + ", ".join(f"{v + 0.0:.{places}f}".rstrip("0").rstrip(".") for v in p) + ")" for p in values)

    st = np.column_stack([uv[:, 0], 1 - uv[:, 1]])       # A USD's picture runs up from the bottom.
    low, high = points.min(axis=0), points.max(axis=0)
    glows = np.flatnonzero(model.glow)

    def material(prim: str, glowing: bool) -> str:
        shine = f"\n                color3f inputs:emissiveColor.connect = </{name}/{prim}/painted.outputs:rgb>" if glowing else ""
        # A picture of its own, so that the phone need not guess which part of the skin says so.
        cut = "" if mask is None else f'''
            float inputs:opacity.connect = </{name}/{prim}/holes.outputs:r>
            float inputs:opacityThreshold = 0.5'''
        holes = "" if mask is None else f'''
        def Shader "holes"
        {{
            uniform token info:id = "UsdUVTexture"
            asset inputs:file = @{mask}@
            token inputs:sourceColorSpace = "raw"
            float2 inputs:st.connect = </{name}/{prim}/place.outputs:result>
            token inputs:wrapS = "clamp"
            token inputs:wrapT = "clamp"
            float outputs:r
        }}
'''
        return f'''
    def Material "{prim}"
    {{
        token outputs:surface.connect = </{name}/{prim}/surface.outputs:surface>

        def Shader "surface"
        {{
            uniform token info:id = "UsdPreviewSurface"
            color3f inputs:diffuseColor.connect = </{name}/{prim}/painted.outputs:rgb>{shine}
            float inputs:metallic = 0
            float inputs:roughness = 0.92{cut}
            token outputs:surface
        }}

        def Shader "painted"
        {{
            uniform token info:id = "UsdUVTexture"
            asset inputs:file = @{skin}@
            token inputs:sourceColorSpace = "sRGB"
            float2 inputs:st.connect = </{name}/{prim}/place.outputs:result>
            token inputs:wrapS = "clamp"
            token inputs:wrapT = "clamp"
            float3 outputs:rgb
        }}

        def Shader "place"
        {{
            uniform token info:id = "UsdPrimvarReader_float2"
            string inputs:varname = "st"
            float2 outputs:result
        }}
{holes}    }}
'''

    def part(prim: str, faces: np.ndarray, skin_: str) -> str:
        return f'''
        def GeomSubset "{prim}" (
            prepend apiSchemas = ["MaterialBindingAPI"]
        )
        {{
            uniform token elementType = "face"
            uniform token familyName = "materialBind"
            int[] indices = [{", ".join(map(str, faces))}]
            rel material:binding = </{name}/{skin_}>
        }}
'''

    parts = family = ""
    if len(glows):
        # Every face has one of the two, and none has both.
        family = '        uniform token subsetFamily:materialBind:familyType = "partition"\n'
        parts = part("plain", np.flatnonzero(~model.glow), "skin") + part("lit", glows, "glow")
    return f'''#usda 1.0
(
    defaultPrim = "{name}"
    metersPerUnit = 1
    upAxis = "Y"
)

def Xform "{name}" (
    kind = "component"
)
{{
    def Mesh "mesh" (
        prepend apiSchemas = ["MaterialBindingAPI"]
    )
    {{
        uniform bool doubleSided = {int(mask is not None)}
        float3[] extent = [{row([low, high], 5)}]
        int[] faceVertexCounts = [{", ".join(["3"] * model.triangles)}]
        int[] faceVertexIndices = [{", ".join(map(str, corners))}]
        rel material:binding = </{name}/skin>
        normal3f[] normals = [{row(normals, 4)}] (
            interpolation = "vertex"
        )
        point3f[] points = [{row(points, 5)}]
        texCoord2f[] primvars:st = [{row(st, 5)}] (
            interpolation = "vertex"
        )
        uniform token subdivisionScheme = "none"
{family}{parts}    }}
{material("skin", False)}{material("glow", True) if len(glows) else ""}}}
'''


def package(files: list[tuple[str, bytes]]) -> bytes:
    """A `.usdz`: a plain zip, nothing squeezed, each file starting on a 64-byte line."""
    out, listing = b"", b""
    for name, data in files:
        label = name.encode()
        start = len(out) + 30 + len(label)
        pad = (-(start + 4)) % 64
        extra = struct.pack("<HH", 0x1986, pad) + bytes(pad)
        check = zlib.crc32(data) & 0xFFFFFFFF
        # 1 January 1980, so that two runs give the same file.
        shared = struct.pack("<HHHHHIIIHH", 20, 0, 0, 0, 0x21, check, len(data), len(data), len(label), len(extra))
        listing += b"PK\x01\x02" + struct.pack("<H", 20) + shared + struct.pack("<HHHII", 0, 0, 0, 0, len(out)) + label + extra
        out += b"PK\x03\x04" + shared + label + extra + data
    return out + listing + b"PK\x05\x06" + struct.pack("<HHHHIIH", 0, 0, len(files), len(files), len(listing), len(out), 0)


def write(model: Model, folder: Path, quality: int = 84) -> Path:
    folder.mkdir(parents=True, exist_ok=True)
    skins = {f"{model.name}.jpg": model.skin}
    if model.mask is not None:
        skins[f"{model.name}_mask.jpg"] = np.repeat(model.mask[..., None], 3, axis=2)
    with tempfile.TemporaryDirectory(dir=folder) as scratch:
        work = Path(scratch)
        quiet = dict(check=True, stdout=subprocess.DEVNULL)
        for name, picture in skins.items():
            (work / "skin.png").write_bytes(png.encode(picture))
            subprocess.run(["/usr/bin/sips", "-s", "format", "jpeg", "-s", "formatOptions", str(quality),
                            str(work / "skin.png"), "--out", str(work / name)], **quiet)
        (work / f"{model.name}.usda").write_text(text(model, *skins))
        subprocess.run(["/usr/bin/usdcat", str(work / f"{model.name}.usda"), "-o", str(work / f"{model.name}.usdc")], **quiet)
        whole = package([(name, (work / name).read_bytes()) for name in (f"{model.name}.usdc", *skins)])
    path = folder / f"{model.name}.usdz"
    path.write_bytes(whole)
    return path
