"""A Blender shading pass for the pixel traveller's skin (AD-040), experimental.

Two halves in one file:

1. Under system Python, `export(cases, out_dir)` writes each case's posed,
   once-subdivided body (exactly what `mpfb_render.py` rasterises) and an
   orthographic camera that maps onto the renderer's supersampled pixel grid.
2. Under Blender (`--python` this file `-- --dir DIR --engine WORKBENCH|EEVEE`),
   it renders every exported case: subdivision one more level, smooth shading,
   Workbench (studio light, cavity ridge and valley, specular) or EEVEE
   (Principled skin, key and warm rim lights, ambient occlusion), and writes a
   16-bit luminance-and-alpha PNG per case.

`load_light(dir, name)` reads one back for `mpfb_render.render(...,
skin_light=...)`, which keeps every other part of the pixel finish.

    BLENDER_USER_RESOURCES=/Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/blender-ironroad-mpfb \\
      /Applications/Blender.app/Contents/MacOS/Blender -b \\
      --python tools/character/pixel/mpfb_blender_light.py -- --dir SCRATCH/light --engine WORKBENCH
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent


def export(cases, out_dir, height_px, width_px=None, pose_name="standing"):
    sys.path.insert(0, str(HERE))
    import mpfb_body as mb
    import mpfb_render as R

    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    scale, margin, W, H = R.raster_frame(height_px, width_px, pose_name)
    ss = R.SUPERSAMPLE
    lo, hi = R.FRAMES[pose_name]
    toward, up = R.camera()
    centre_v = hi - (H / (2 * ss) - margin) / scale
    cam = {
        "location": list(up * centre_v + toward * 5.0),
        "x": [1.0, 0.0, 0.0],
        "y": list(up),
        "z": list(toward),
        "width_m": W / (ss * scale),
        "height_m": H / (ss * scale),
        "res": [int(W), int(H)],
    }
    for name, levels in cases.items():
        pts, faces, mat, piece, cav, ref, zone, bias, region, _, _ = R.build_scene(
            levels, pose_name
        )
        body = (zone != R.ZONE_KIT) & (zone != R.ZONE_EYE)
        f = faces[body[faces].all(1)]
        used = np.unique(f)
        remap = -np.ones(len(pts), dtype=np.int64)
        remap[used] = np.arange(len(used))
        # Figures carrying grown muscle heads (above level 60) take the
        # unclipped exposure; levels 1-60 keep the light they were approved in.
        weights = mb.skill_weights(levels)
        info = dict(cam, carved=bool(max(weights.values()) > mb.MH_KNEE))
        np.savez(out_dir / f"{name}.npz", pts=pts[used], faces=remap[f], camera=json.dumps(info))


# Exposure: the key light was bright enough to clip about a tenth of the
# body to white, where the rank match then had no order to follow; at these
# energies nothing clips. 64 samples keep the shadows free of speckle.
KEY_ENERGY, RIM_ENERGY, LIGHT_SAMPLES = 2.4, 1.8, 64
# The light levels 1-60 were approved in (about a tenth of the body clips).
APPROVED_KEY, APPROVED_RIM, APPROVED_SAMPLES = 4.0, 3.0, 16

BLENDER = "/Applications/Blender.app/Contents/MacOS/Blender"
PROFILE = "/Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/blender-ironroad-mpfb"


def run_blender(out_dir, engine="EEVEE"):
    """Render every exported case not yet rendered (isolated MPFB profile only)."""
    import os
    import subprocess

    env = dict(os.environ, BLENDER_USER_RESOURCES=PROFILE)
    cmd = [BLENDER, "-b", "--python", str(Path(__file__).resolve()), "--", "--dir", str(out_dir), "--engine", engine]
    print("running", " ".join(cmd), flush=True)
    subprocess.run(cmd, env=env, check=True, stdout=subprocess.DEVNULL)


def load_light(out_dir, name, engine):
    from PIL import Image

    im = np.asarray(Image.open(Path(out_dir) / f"{name}.{engine}.png")).astype(
        np.float64
    )
    if im.ndim == 2:
        raise ValueError("expected luminance and alpha")
    peak = 65535.0 if im.max() > 255 else 255.0
    lum = im[..., :3].mean(-1) / peak
    return np.stack([lum, (im[..., 3] > 0.5 * peak).astype(float)], -1)


# ---------------------------------------------------------------- Blender side


def _blender_main():
    import bpy
    from mathutils import Matrix, Vector

    argv = sys.argv[sys.argv.index("--") + 1 :]
    d = Path(argv[argv.index("--dir") + 1])
    engine = argv[argv.index("--engine") + 1]

    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "16"
    scene.view_settings.view_transform = "Standard"
    scene.render.dither_intensity = 0.0
    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam

    def set_camera(cam_info):
        scene.render.resolution_x, scene.render.resolution_y = cam_info["res"]
        w, h = cam_info["width_m"], cam_info["height_m"]
        cam_data.sensor_fit = "HORIZONTAL" if w >= h else "VERTICAL"
        cam_data.ortho_scale = max(w, h)
        rot = Matrix((cam_info["x"], cam_info["y"], cam_info["z"])).transposed()
        cam.matrix_world = Matrix.Translation(Vector(cam_info["location"])) @ rot.to_4x4()

    lights = {}
    if engine == "WORKBENCH":
        scene.render.engine = "BLENDER_WORKBENCH"
        sh = scene.display.shading
        sh.light = "STUDIO"
        sh.studio_light = argv[argv.index("--studio") + 1] if "--studio" in argv else "studio.sl"
        sh.color_type = "SINGLE"
        sh.single_color = (0.8, 0.8, 0.8)
        sh.show_cavity = True
        sh.cavity_type = "BOTH"
        sh.cavity_ridge_factor = 1.0
        sh.cavity_valley_factor = 1.5
        sh.curvature_ridge_factor = 1.0
        sh.curvature_valley_factor = 1.5
        sh.show_specular_highlight = True
        sh.studiolight_rotate_z = 0.0
        scene.display.render_aa = "8"
    else:
        scene.render.engine = (
            "BLENDER_EEVEE_NEXT"
            if "BLENDER_EEVEE_NEXT"
            in {
                e.identifier
                for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items
            }
            else "BLENDER_EEVEE"
        )
        ee = scene.eevee
        ee.taa_render_samples = APPROVED_SAMPLES
        if hasattr(ee, "use_gtao"):
            ee.use_gtao = True
        world = bpy.data.worlds.new("w")
        world.color = (0.05, 0.05, 0.05)
        scene.world = world
        for name, direction, energy, colour in (
            ("key", (-0.55, -0.55, 0.62), APPROVED_KEY, (1.0, 0.96, 0.9)),
            ("rim", (-0.85, 0.35, 0.40), APPROVED_RIM, (1.0, 0.75, 0.5)),
        ):
            ld = bpy.data.lights.new(name, "SUN")
            lights[name] = ld
            ld.energy = energy
            ld.color = colour
            lo = bpy.data.objects.new(name, ld)
            lo.rotation_euler = Vector(direction).to_track_quat("Z", "Y").to_euler()
            scene.collection.objects.link(lo)
    skin = bpy.data.materials.new("skin")
    skin.use_nodes = True
    bsdf = skin.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (0.8, 0.8, 0.8, 1)
        bsdf.inputs["Roughness"].default_value = 0.55

    for npz in sorted(d.glob("*.npz")):
        tag = engine + (
            "-" + argv[argv.index("--studio") + 1].split(".")[0] if "--studio" in argv else ""
        )
        scene.render.filepath = str(d / f"{npz.stem}.{tag}.png")
        if Path(scene.render.filepath).exists():
            continue
        data = np.load(npz)
        info = json.loads(str(data["camera"]))
        set_camera(info)
        if engine != "WORKBENCH":
            carved = info.get("carved", False)
            lights["key"].energy = KEY_ENERGY if carved else APPROVED_KEY
            lights["rim"].energy = RIM_ENERGY if carved else APPROVED_RIM
            scene.eevee.taa_render_samples = LIGHT_SAMPLES if carved else APPROVED_SAMPLES
        mesh = bpy.data.meshes.new(npz.stem)
        mesh.from_pydata(data["pts"].tolist(), [], data["faces"].tolist())
        mesh.shade_smooth()
        obj = bpy.data.objects.new(npz.stem, mesh)
        obj.data.materials.append(skin)
        mod = obj.modifiers.new("sub", "SUBSURF")
        mod.levels = mod.render_levels = 1
        scene.collection.objects.link(obj)
        bpy.ops.render.render(write_still=True)
        scene.collection.objects.unlink(obj)
        print("rendered", npz.stem, engine)


if __name__ == "__main__" and "bpy" in sys.modules:
    _blender_main()
