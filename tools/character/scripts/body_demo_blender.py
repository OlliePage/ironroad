"""Blender-only drawer of data sampled by body_demo.py. Not an asset exporter."""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import sys

import numpy as np


def point_at(obj, target):
    from mathutils import Vector
    obj.rotation_euler = (Vector(target) - obj.location).to_track_quat('-Z', 'Y').to_euler()


def flat_material(name, color):
    import bpy
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    nodes = material.node_tree.nodes
    nodes.clear()
    emission = nodes.new('ShaderNodeEmission')
    emission.inputs['Color'].default_value = (*color, 1)
    output = nodes.new('ShaderNodeOutputMaterial')
    material.node_tree.links.new(emission.outputs[0], output.inputs['Surface'])
    return material


def motion_detail(sample, motion_source):
    """Do not label the legacy shipped gait as newly authored source motion."""
    if sample['clip_frame'] is None:
        return 'Exported rest mesh / full 360-degree view'
    if motion_source not in {'four-clip authoring source', 'existing shipped clips'}:
        raise ValueError('Unknown motion source for diagnostic label')
    prefix = 'Source' if motion_source == 'four-clip authoring source' else 'Shipped'
    if sample.get('clip_name') == 'idle_stand':
        return f'{prefix} breathing idle / full 360-degree view'
    return f'{prefix} walk blend / in-place root / no kit'


def main():
    import bpy
    parser = argparse.ArgumentParser()
    parser.add_argument('--cache', type=Path, required=True)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--width', type=int, required=True)
    parser.add_argument('--preview-only', action='store_true')
    args = parser.parse_args(sys.argv[sys.argv.index('--') + 1:])
    study = json.loads((args.cache / 'study.json').read_text())
    with np.load(args.cache / 'frames.npz', allow_pickle=False) as data:
        # Canonical +Y-up/+Z-forward -> Blender +Z-up/-Y-forward, preserving winding.
        positions = data['vertices'][..., [0, 2, 1]].copy()
        positions[..., 1] *= -1
        faces, uv = data['faces'].copy(), data['uv'].copy()
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    scene = bpy.context.scene
    scene.render.engine = 'BLENDER_EEVEE'
    scene.eevee.taa_render_samples = 24
    scene.render.resolution_x = args.width
    scene.render.resolution_y = args.width * 874 // 402
    scene.render.resolution_percentage = 100
    scene.render.fps = study['fps']
    scene.render.use_motion_blur = False
    scene.render.film_transparent = False
    scene.view_settings.view_transform = 'AgX'
    scene.world.color = (.12, .12, .12)
    scene.world.use_nodes = True
    scene.world.node_tree.nodes['Background'].inputs['Color'].default_value = (.13, .16, .18, 1)
    scene.world.node_tree.nodes['Background'].inputs['Strength'].default_value = .35

    mesh = bpy.data.meshes.new('Exported source positions — no sculpt edits')
    mesh.from_pydata(positions[0].tolist(), [], faces.tolist())
    mesh.update()
    layer = mesh.uv_layers.new(name='Source UV')
    loop_vertices = np.empty(len(mesh.loops), dtype=np.int32)
    mesh.loops.foreach_get('vertex_index', loop_vertices)
    # glTF UV has its origin at the top; Blender image UV at the bottom.
    loop_uv = uv[loop_vertices].copy()
    loop_uv[:, 1] = 1 - loop_uv[:, 1]
    layer.data.foreach_set('uv', loop_uv.ravel())
    for polygon in mesh.polygons:
        polygon.use_smooth = True
    hero = bpy.data.objects.new('Unapproved anatomical source', mesh)
    scene.collection.objects.link(hero)
    material = bpy.data.materials.new('Unchanged embedded skin study')
    material.use_nodes = True
    nodes, links = material.node_tree.nodes, material.node_tree.links
    shader = nodes.get('Principled BSDF')
    shader.inputs['Metallic'].default_value = study['material']['metallicFactor']
    shader.inputs['Roughness'].default_value = study['material']['roughnessFactor']
    texture = nodes.new('ShaderNodeTexImage')
    texture.image = bpy.data.images.load(str(args.cache / 'skin.png'))
    multiply = nodes.new('ShaderNodeMixRGB')
    multiply.blend_type = 'MULTIPLY'
    multiply.inputs[0].default_value = 1
    multiply.inputs[2].default_value = study['material']['baseColorFactor']
    links.new(texture.outputs['Color'], multiply.inputs[1])
    links.new(multiply.outputs[0], shader.inputs['Base Color'])
    mesh.materials.append(material)

    bpy.ops.mesh.primitive_plane_add(size=200, location=(0, 0, -.003))
    floor = bpy.context.object
    floor.name = 'Diagnostic ground plane'
    ground = bpy.data.materials.new('Neutral studio floor')
    ground.use_nodes = True
    ground.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (.045, .060, .067, 1)
    ground.node_tree.nodes['Principled BSDF'].inputs['Roughness'].default_value = .9
    floor.data.materials.append(ground)

    for name, location, energy, size, color in (
        ('Key', (2, -3, 4), 350, 3.0, (1, .89, .77)),
        ('Fill', (-3, -1, 2.8), 220, 3.5, (.75, .85, 1)),
        ('Rim', (1, 2, 3.0), 400, 2.0, (1, .94, .84)),
    ):
        light = bpy.data.lights.new(name, 'AREA')
        light.energy, light.shape, light.size, light.color = energy, 'DISK', size, color
        obj = bpy.data.objects.new(name, light)
        scene.collection.objects.link(obj)
        obj.location = location
        point_at(obj, (0, 0, .9))

    camera_data = bpy.data.cameras.new('Fixed-scale authoring camera')
    camera = bpy.data.objects.new('Fixed-scale authoring camera', camera_data)
    scene.collection.objects.link(camera)
    scene.camera = camera
    camera_data.type = 'ORTHO'
    camera_data.ortho_scale = study['camera']['orthographic_height_metres']
    camera_data.lens = 50
    camera_data.clip_start = .01
    paper = flat_material('Label ivory', (.82, .84, .80))
    muted = flat_material('Label muted', (.38, .47, .47))
    accent = flat_material('Label ochre', (.88, .56, .22))
    # A camera-space footer keeps diagnostics legible against the lit floor.
    # It starts below the feet; it is UI, not a skin/lighting correction.
    footer_mesh = bpy.data.meshes.new('Diagnostic footer')
    footer_mesh.from_pydata([(-1, -2.04, 0), (1, -2.04, 0),
                            (1, -1.005, 0), (-1, -1.005, 0)], [], [(0, 1, 2, 3)])
    footer = bpy.data.objects.new('Diagnostic footer', footer_mesh)
    scene.collection.objects.link(footer)
    footer.parent = camera
    footer.location = (0, 0, -1.02)
    footer_mesh.materials.append(flat_material('Footer charcoal', (.012, .019, .021)))

    def label(name, value, x, y, size, mat):
        data = bpy.data.curves.new(name, 'FONT')
        data.body, data.size = value, size
        data.space_character = 1.1
        obj = bpy.data.objects.new(name, data)
        scene.collection.objects.link(obj)
        obj.parent = camera
        obj.location = (x, y, -1)
        obj.data.materials.append(mat)
        return data

    label('Brand', 'I R O N R O A D   /   BODY STUDY', -.79, 1.74, .056, paper)
    label('Warning', 'AUTHORING PREVIEW - NOT IN GAME', -.79, 1.59, .049, accent)
    chapter = label('Chapter', '', -.79, 1.36, .094, paper)
    detail = label('Detail', '', -.79, 1.20, .046, muted)
    upper = label('Upper', '', -.79, -1.08, .062, paper)
    lower = label('Lower', '', -.79, -1.20, .062, paper)
    lean = label('Definition', '', -.79, -1.32, .062, paper)
    label('Scale', 'Fixed camera scale / rest stature 1.80 m', -.79, -1.53, .048, muted)
    label('Caveat', 'Unapproved source / motion + materials in progress', -.79, -1.66, .042, muted)
    clock = label('Clock', '', -.79, -1.84, .048, accent)

    def update(frame):
        s = study['samples'][frame]
        mesh.vertices.foreach_set('co', positions[frame].ravel())
        mesh.update()
        yaw = math.radians(s['yaw_degrees'])
        camera.location = (5 * math.sin(yaw), -5 * math.cos(yaw), 2.15)
        point_at(camera, (0, 0, .94))
        chapter.body = s['chapter']
        detail.body = motion_detail(s, study['motion_source'])
        upper.body = f"UPPER BODY      {s['upper'] * 100:5.1f}%"
        lower.body = f"LOWER BODY      {s['lower'] * 100:5.1f}%"
        lean.body = f"DEFINITION      {s['definition'] * 100:5.1f}%"
        clock.body = f"{frame / study['fps']:04.1f} / 21.0 s     01 TURN  /  02 WALK  /  03 GROW"
        bpy.context.view_layer.update()

    scene.frame_start, scene.frame_end = 1, study['frames']
    rendered = set()
    if args.preview_only:
        for frame in (0, 180, 420, 629):
            update(frame)
            scene.render.image_settings.file_format = 'PNG'
            scene.render.filepath = str(args.out / f'preview-{frame:03}.png')
            bpy.ops.render.render(write_still=True)
            rendered.add(frame)
    else:
        def before_frame(scene, *unused):
            update(scene.frame_current - 1)

        def after_frame(scene, *unused):
            rendered.add(scene.frame_current - 1)

        bpy.app.handlers.frame_change_post.append(before_frame)
        bpy.app.handlers.render_post.append(after_frame)
        # Blender 5.2 separates the media kind from the container format.
        scene.render.image_settings.media_type = 'VIDEO'
        scene.render.image_settings.file_format = 'FFMPEG'
        scene.render.ffmpeg.format = 'MPEG4'
        scene.render.ffmpeg.codec = 'H264'
        scene.render.ffmpeg.constant_rate_factor = 'HIGH'
        scene.render.ffmpeg.ffmpeg_preset = 'GOOD'
        scene.render.ffmpeg.audio_codec = 'NONE'
        scene.render.filepath = str(args.out / 'body-demo.mp4')
        update(0)
        bpy.ops.render.render(animation=True)
        bpy.app.handlers.frame_change_post.remove(before_frame)
        bpy.app.handlers.render_post.remove(after_frame)
    (args.out / 'render.json').write_text(json.dumps({
        'blender': bpy.app.version_string, 'engine': scene.render.engine,
        'samples': scene.eevee.taa_render_samples,
        'width': scene.render.resolution_x, 'height': scene.render.resolution_y,
        'rendered_frames': sorted(rendered),
        'source_texture_used': True, 'uv_origin_conversion': 'gltf top -> Blender bottom',
        'mesh_modifiers': [], 'camera_scale_fixed': True,
    }, indent=2) + '\n')


if __name__ == '__main__':
    main()
