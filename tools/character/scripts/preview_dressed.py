"""Contact sheet of the body wearing each committed garment, at channel zero
and at full mass, front and three-quarter, plus the base body at two corners
and the seated camp idle. Writes assets/character/previews/demo_contact_sheet.png.

    .venv/bin/python tools/character/scripts/preview_dressed.py

This is the pipeline's own flat rasteriser: no lighting, no textures, no
anti-aliasing. It shows the geometry the conformance suite checks, nothing
more (punch card P4 is the renderer that will make it presentable).
"""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools" / "character"))

from ironroad_character import animation, gltf, morph, render, skinning  # noqa: E402

SKIN = (150, 120, 100)
PPM = 110.0
ELEV = 12.0
GARMENTS = ("tunic_linen", "cuirass_iron", "brigandine_leather")


def main() -> int:
    body_doc = gltf.read_glb(ROOT / "assets/character/body/base_body.glb")
    clips_doc = gltf.read_glb(ROOT / "assets/character/body/clips.glb")
    clips = {c.name: c for c in clips_doc.clips}
    prim = body_doc.primitives[0]
    skel = body_doc.skeleton
    inv_bind = skinning.inverse_bind(skel)
    F0 = np.asarray(prim.indices)

    def posed(clip_name, frame, mu, ml, le, b, garment=None):
        rot, root = animation.compose_pose(clips, clip_name, frame, mu, ml, le, b)
        clip = clips[clip_name]
        offsets = None
        if clip.hips_translation is not None:
            offsets = np.zeros((len(skel.names), 3))
            offsets[list(skel.names).index("hips")] = clip.hips_translation[frame]
        wr, wp = skinning.forward_kinematics(skel, rot, root_translation=root, joint_offsets=offsets)
        V = skinning.linear_blend(morph.evaluate(prim, mu, ml, le), prim.joints, prim.weights, wr, wp, inv_bind)
        meshes = [(V, F0, SKIN)]
        if garment is not None:
            for gp in garment.primitives:
                G = skinning.linear_blend(morph.evaluate(gp, mu, ml, le), gp.joints, gp.weights, wr, wp, inv_bind)
                mat = garment.materials.get(gp.material, {})
                rgb = tuple(int(255 * c) for c in mat.get("baseColorFactor", (0.7, 0.7, 0.7, 1.0))[:3])
                meshes.append((G, np.asarray(gp.indices), rgb))
        return meshes

    def render_meshes(meshes, yaw):
        Vs, Fs, colors, off = [], [], [], 0
        for V, F, rgb in meshes:
            Vs.append(V)
            Fs.append(np.asarray(F) + off)
            colors.append(np.tile(np.asarray(rgb, dtype=np.float64), (np.asarray(F).shape[0], 1)))
            off += V.shape[0]
        V, F, C = np.concatenate(Vs), np.concatenate(Fs), np.concatenate(colors)
        camera = render.Camera(yaw_deg=yaw, elevation_deg=ELEV, pixels_per_metre=PPM)
        screen, _ = render.project(V, camera)
        lo, hi = screen.min(axis=0) - 0.02, screen.max(axis=0) + 0.02
        width = max(int(np.ceil((hi[0] - lo[0]) * PPM)), 1)
        height = max(int(np.ceil((hi[1] - lo[1]) * PPM)), 1)
        return render.rasterize(V, F, camera, width, height, (lo[0], hi[1]), colors=C.astype(np.uint8))

    garments = {}
    for gid in GARMENTS:
        path = ROOT / f"assets/character/garments/{gid}/{gid}.glb"
        if path.exists():
            garments[gid] = gltf.read_glb(path)

    images = []
    for gid, gdoc in garments.items():
        for (mu, ml, le) in ((0.0, 0.0, 0.0), (1.0, 1.0, 0.0)):
            meshes = posed("idle_stand", 0, mu, ml, le, 1.0, gdoc)
            for yaw in (180, 225):
                images.append(render_meshes(meshes, yaw))
    for (mu, ml, le) in ((0.0, 0.0, 0.0), (1.0, 1.0, 1.0)):
        images.append(render_meshes(posed("idle_stand", 0, mu, ml, le, 1.0), 180))
    images.append(render_meshes(posed("idle_camped", 0, 0.0, 0.0, 0.0, 1.0), 180))
    images.append(render_meshes(posed("idle_camped", 0, 0.0, 0.0, 0.0, 1.0), 225))
    sheet = render.contact_sheet(images, columns=4, background=(235, 235, 235, 255))
    out = ROOT / "assets/character/previews/demo_contact_sheet.png"
    render.write_png(str(out), sheet)
    print("wrote", out, sheet.shape)
    return 0


if __name__ == "__main__":
    sys.exit(main())
