"""Render a bounded v5 material study; never rebuild or replace the source.

Invoke only inside factory-startup Blender with --disable-autoexec, an empty
isolated profile and a run-owned external TMPDIR. No historical modules load.
The saved level-1 study is not the live account or an adopted production asset.
"""
from __future__ import annotations

import argparse
from array import array
import hashlib
import json
from pathlib import Path
import shutil
import sys

SOURCE_SHA256 = 'c2de3739b6924a07c1dcbc1068ac094a2fa309df6ddb0f095c9d761ca34e5589'
BODY = 'Traveller | level 1 reference study'
CONTROLLER = 'TRAVELLER | muscle levels'
SKILLS = ('chest', 'back', 'shoulders', 'biceps', 'triceps', 'forearms',
          'quads', 'hamstrings', 'glutes', 'calves')
RUN_ROOT = Path('/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/ch-traveller-neutral-material')
BUDGET = 256 * 1024**2
IMAGES = {
    'R01.png': '9e6d6f882d7c13d274d7f33945b4d4ea47bc6c577ba0f6bdd812b2eeddf1b184',
    'R02.png': 'e05a29ab81c93c08c17c8d704a4ee0583f4e5a98d88beb90d880fa856b0b5951',
    'R03.png': '5843a4f2fa719f09be5c4d49e9c267481abb2a31482705be95f16cc52ef1d134',
    'R04.png': '1b8f6e6aa7460776046d6bef624ddb1b770bc45c9fbd6c261aa75a9115ccd695',
    'middleage_lightskinned_male_diffuse.png': '3f94f3f6a5cab92dedf5cce392a87332312fc435f1cb44c6e7b897daef9a5fbb',
}
CAMERAS = {'front': '01 | Front orthographic', 'profile': '02 | Left profile',
           'portrait': '05 | Face three quarter'}


def sha_file(path):
    digest = hashlib.sha256()
    with Path(path).open('rb') as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b''):
            digest.update(chunk)
    return digest.hexdigest()


def prepare(source, expected, output, allowed_root):
    source, output, allowed_root = map(Path, (source, output, allowed_root))
    if not all(p.is_absolute() for p in (source, output, allowed_root)):
        raise ValueError('Absolute source/output/root required')
    if output.resolve() != output or allowed_root.resolve() != allowed_root:
        raise ValueError('Output/root may not traverse symlinks')
    if not output.is_relative_to(allowed_root) or output == allowed_root:
        raise ValueError('Output must be a new child of the declared run root')
    if source.resolve().is_relative_to(output):
        raise ValueError('Output may not contain source')
    if sha_file(source) != expected:
        raise ValueError('Source SHA256 mismatch')
    # Atomic exclusive leaf creation: no reuse of earlier evidence or .blend1.
    output.mkdir()
    return output


def require_parity(before, after):
    if before != after:
        raise ValueError('Source geometry/keys/rig parity changed')


def require_images(actual, expected=IMAGES):
    if actual != expected:
        raise ValueError('Unexpected, missing, unpacked or changed packed image')


def require_handlers(actual, expected):
    if actual != expected:
        raise ValueError('Unexpected Blender handler; refusing file transition/render')


def handlers(bpy):
    return {name: [f'{fn.__module__}.{fn.__qualname__}' for fn in value]
            for name in dir(bpy.app.handlers)
            if isinstance((value := getattr(bpy.app.handlers, name)), list)}


def check_budget(output, budget=BUDGET):
    total = sum(p.stat().st_size for p in output.rglob('*') if p.is_file())
    if total > budget:
        raise ValueError(f'Output budget exceeded: {total} > {budget}; retained for review')
    return total


def digest_value(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True, allow_nan=False,
                                     separators=(',', ':')).encode()).hexdigest()


def packed(collection, attribute, width, kind='f'):
    values = array(kind, [0]) * (len(collection) * width)
    collection.foreach_get(attribute, values)
    return hashlib.sha256(values.tobytes()).hexdigest()


def attribute_digest(data, data_type):
    spec = {'FLOAT': ('value', 1, 'f'), 'INT': ('value', 1, 'i'),
            'FLOAT_VECTOR': ('vector', 3, 'f'), 'FLOAT2': ('vector', 2, 'f'),
            'FLOAT_COLOR': ('color', 4, 'f'), 'BYTE_COLOR': ('color', 4, 'f'),
            'BOOLEAN': ('value', 1, 'b'), 'INT32_2D': ('value', 2, 'i')}.get(data_type)
    if spec is None:
        raise ValueError(f'Unqualified mesh attribute type: {data_type}')
    return packed(data, *spec)


def simple(value):
    """Stable values only; RNA pointers are represented by type/name."""
    if value is None or isinstance(value, (str, bool, int, float)):
        return value
    if hasattr(value, 'name') and hasattr(value, 'bl_rna'):
        return {'id': value.name, 'type': value.bl_rna.identifier}
    try:
        return [simple(v) for v in value]
    except TypeError:
        raise ValueError(f'Unsupported RNA value: {type(value).__name__}')


def properties(item):
    result = {}
    for prop in item.bl_rna.properties:
        if prop.identifier == 'rna_type' or prop.type == 'COLLECTION' or prop.is_readonly:
            continue
        if prop.type == 'POINTER' and prop.identifier not in (
                'object', 'node_group', 'parent', 'target', 'camera', 'image', 'id'):
            continue
        result[prop.identifier] = simple(getattr(item, prop.identifier))
    return result


def drivers(bpy):
    result = []
    for category in ('objects', 'shape_keys', 'materials', 'node_groups', 'scenes', 'worlds'):
        for item in getattr(bpy.data, category):
            animation = item.animation_data
            if animation:
                for curve in animation.drivers:
                    result.append((category, item, curve))
    return result


def driver_record(item, curve):
    driver = curve.driver
    return {'owner': item.name_full, 'path': curve.data_path,
            'index': curve.array_index, 'mute': curve.mute,
            'type': driver.type, 'expression': driver.expression,
            'use_self': driver.use_self,
            'variables': [{'name': v.name, 'type': v.type,
                           'targets': [properties(t) for t in v.targets]}
                          for v in driver.variables]}


def node_graph(tree):
    if tree is None:
        return None
    return {'nodes': [{**properties(n), 'inputs': [
        {'name': s.name, 'default': simple(s.default_value)} for s in n.inputs
        if hasattr(s, 'default_value')]} for n in tree.nodes],
        'links': sorted((l.from_node.name, l.from_socket.identifier,
                         l.to_node.name, l.to_socket.identifier) for l in tree.links)}


def inventory(bpy, mute_states=None):
    meshes = {}
    for mesh in bpy.data.meshes:
        keys = mesh.shape_keys
        attrs = {}
        for attr in mesh.attributes:
            attrs[attr.name] = [attr.domain, attr.data_type, attribute_digest(attr.data, attr.data_type)]
        meshes[mesh.name_full] = {
            'vertices': len(mesh.vertices), 'co': packed(mesh.vertices, 'co', 3),
            'edges': packed(mesh.edges, 'vertices', 2, 'i'),
            'loops': packed(mesh.loops, 'vertex_index', 1, 'i'),
            'polygons': {name: packed(mesh.polygons, name, 1, kind)
                         for name, kind in (('loop_start', 'i'), ('loop_total', 'i'),
                                            ('material_index', 'i'), ('use_smooth', 'b'))},
            'attributes': attrs,
            'uv': {u.name: packed(u.data, 'uv', 2) for u in mesh.uv_layers},
            'weights': digest_value([[(g.group, g.weight) for g in v.groups]
                                      for v in mesh.vertices]),
            'keys': [] if not keys else [
                {'name': k.name, 'relative': k.relative_key.name,
                 'value': k.value, 'mute': k.mute, 'min': k.slider_min,
                 'max': k.slider_max, 'interpolation': k.interpolation,
                 'group': k.vertex_group, 'co': packed(k.data, 'co', 3)}
                for k in keys.key_blocks],
        }
    objects = {o.name_full: {'type': o.type, 'data': simple(o.data),
               'matrix': simple(o.matrix_basis), 'parent': simple(o.parent),
               'hide_render': o.hide_render, 'groups': [g.name for g in o.vertex_groups],
               'modifiers': [properties(m) for m in o.modifiers],
               'constraints': [properties(c) for c in o.constraints]}
               for o in bpy.data.objects}
    rigs = {r.name_full: [{'name': b.name, 'matrix': simple(b.matrix_local),
                           'parent': simple(b.parent), 'deform': b.use_deform}
                          for b in r.bones] for r in bpy.data.armatures}
    poses = {o.name_full: [{'name': b.name, 'basis': simple(b.matrix_basis),
                            'constraints': [properties(c) for c in b.constraints]}
                           for b in o.pose.bones]
             for o in bpy.data.objects if o.type == 'ARMATURE'}
    records = []
    for category, item, curve in drivers(bpy):
        record = driver_record(item, curve)
        if mute_states is not None:
            record['mute'] = mute_states[(category, item.name_full, curve.data_path, curve.array_index)]
        records.append(record)
    return {'meshes': meshes, 'objects': objects, 'rigs': rigs, 'poses': poses,
            'node_groups': {n.name_full: node_graph(n) for n in bpy.data.node_groups},
            'drivers': records,
            'levels': {s: bpy.data.objects[CONTROLLER][s] for s in SKILLS}}


def material_slots(bpy):
    return {o.name_full: [None if s.material is None else s.material.name_full
                         for s in o.material_slots] for o in bpy.data.objects}


def expected_assignments(original, skin_name, cornea_name=None):
    result = {name: list(slots) for name, slots in original.items()}
    replacements = {BODY: skin_name}
    if cornea_name is not None:
        replacements.update({'Cornea | l': cornea_name, 'Cornea | r': cornea_name})
    for name, material in replacements.items():
        if name not in result or len(result[name]) != 1:
            raise ValueError(f'Expected single material slot for {name}')
        result[name] = [material]
    return result


def resource_check(bpy):
    if len(bpy.data.libraries) or any(o.library for o in bpy.data.objects):
        raise ValueError('Linked external libraries are not permitted')
    actual = {}
    for image in bpy.data.images:
        if image.source in ('GENERATED', 'VIEWER'):
            continue
        name = Path(image.filepath).name
        if image.source != 'FILE' or not image.packed_file or name in actual:
            raise ValueError('Unexpected or unpacked image resource')
        actual[name] = hashlib.sha256(image.packed_file.data).hexdigest()
    require_images(actual)
    if any(len(getattr(bpy.data, category)) for category in ('cache_files', 'movieclips', 'sounds', 'volumes')):
        raise ValueError('Unqualified external cache/audio/movie/volume datablock')
    if any(t.use_module for t in bpy.data.texts):
        raise ValueError('Executable registered source text is not permitted')
    trees = list(bpy.data.node_groups) + [m.node_tree for m in bpy.data.materials if m.node_tree]
    trees += [w.node_tree for w in bpy.data.worlds if w.node_tree]
    if any(n.bl_idname == 'ShaderNodeScript' for tree in trees for n in tree.nodes):
        raise ValueError('OSL script nodes are not permitted')
    return actual


def create_material(bpy, name, colour):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    material.node_tree.nodes.clear()
    shader = material.node_tree.nodes.new('ShaderNodeBsdfPrincipled')
    shader.inputs['Base Color'].default_value = colour
    shader.inputs['Roughness'].default_value = .62
    shader.inputs['Metallic'].default_value = 0
    shader.inputs['IOR'].default_value = 1.4
    output = material.node_tree.nodes.new('ShaderNodeOutputMaterial')
    material.node_tree.links.new(shader.outputs['BSDF'], output.inputs['Surface'])
    return material


def create_nonrefractive_cornea(bpy):
    """Diagnostic thin clearcoat: see the existing iris without refraction.

    An opaque cap would cover the real iris/pupil. This bounded comparison
    instead keeps 92% straight-through transmission and 8% glossy reflection,
    without an image, camera-dependent emission or eye geometry change.
    """
    material = bpy.data.materials.new('CANDIDATE | nonrefractive cornea diagnostic')
    material.use_nodes = True
    nodes, links = material.node_tree.nodes, material.node_tree.links
    nodes.clear()
    transparent = nodes.new('ShaderNodeBsdfTransparent')
    transparent.inputs['Color'].default_value = (1, 1, 1, 1)
    glossy = nodes.new('ShaderNodeBsdfAnisotropic')
    glossy.inputs['Color'].default_value = (1, 1, 1, 1)
    glossy.inputs['Roughness'].default_value = .035
    blend = nodes.new('ShaderNodeMixShader')
    blend.inputs[0].default_value = .08
    links.new(transparent.outputs['BSDF'], blend.inputs[1])
    links.new(glossy.outputs['BSDF'], blend.inputs[2])
    output = nodes.new('ShaderNodeOutputMaterial')
    links.new(blend.outputs['Shader'], output.inputs['Surface'])
    return material


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', required=True, type=Path)
    parser.add_argument('--out', required=True, type=Path)
    parser.add_argument('--eye-study', action='store_true',
                        help='Two portrait renders isolating original versus nonrefractive cornea')
    args = parser.parse_args(sys.argv[sys.argv.index('--') + 1:])
    if '--disable-autoexec' not in sys.argv or '--factory-startup' not in sys.argv:
        raise ValueError('Factory startup and disabled autoexec are mandatory')
    if shutil.disk_usage(RUN_ROOT).free < 2 * 1024**3:
        raise ValueError('Need at least 2 GiB external reserve')
    out = prepare(args.source, SOURCE_SHA256, args.out, RUN_ROOT)
    import bpy
    bpy.context.preferences.filepaths.use_scripts_auto_execute = False
    bpy.context.preferences.filepaths.save_version = 0
    bpy.context.preferences.filepaths.temporary_directory = str(out)
    factory_handlers = handlers(bpy)
    bpy.ops.wm.open_mainfile(filepath=str(args.source), load_ui=False, use_scripts=False)
    require_handlers(handlers(bpy), factory_handlers)
    # No driver namespace registration, text execution or historical imports.
    source_drivers = [(c, c.mute) for _, _, c in drivers(bpy)]
    mute_states = {(category, i.name_full, c.data_path, c.array_index): c.mute
                   for category, i, c in drivers(bpy)}
    # Only raw datablock access precedes mute: no depsgraph/update/render calls.
    for curve, _ in source_drivers:
        curve.mute = True
    before = inventory(bpy, mute_states)
    original_slots = material_slots(bpy)
    original_materials = {m.name_full: node_graph(m.node_tree) for m in bpy.data.materials}
    packed_images = resource_check(bpy)
    body = bpy.data.objects[BODY]
    if len(body.data.shape_keys.key_blocks) != 191 or len(body.material_slots) != 1:
        raise ValueError('Expected v5 body with 191 keys and one material slot')
    if set(before['levels']) != set(SKILLS) or any(v != 1 for v in before['levels'].values()):
        raise ValueError('Only the saved level-1 source state is qualified for this study')
    if any(k.value != 0 for k in body.data.shape_keys.key_blocks[1:]):
        raise ValueError('Expected saved level-1 static growth keys')
    # Muting is temporary during renders; original mute states are saved/restored.
    scene, layer = bpy.context.scene, bpy.context.view_layer
    settings = [(scene, 'camera', scene.camera),
                (scene.render, 'resolution_x', scene.render.resolution_x),
                (scene.render, 'resolution_y', scene.render.resolution_y),
                (scene.render, 'resolution_percentage', scene.render.resolution_percentage),
                (scene.render, 'filepath', scene.render.filepath),
                (scene.render, 'threads_mode', scene.render.threads_mode),
                (scene.render, 'threads', scene.render.threads),
                (scene.cycles, 'samples', scene.cycles.samples),
                (scene.cycles, 'device', scene.cycles.device),
                (scene.render.image_settings, 'file_format', scene.render.image_settings.file_format),
                (layer, 'material_override', layer.material_override)]
    original = body.data.materials[0]
    original_name = original.name_full
    original_fake_user = original.use_fake_user
    candidate = create_material(bpy, 'CANDIDATE | neutral skin, no projected lighting', (.48, .30, .22, 1))
    candidate_name = candidate.name_full
    clay = None if args.eye_study else create_material(bpy, 'REVIEW ONLY | neutral clay', (.52, .52, .52, 1))
    eye_objects = [bpy.data.objects['Cornea | '+side] for side in ('l', 'r')] if args.eye_study else []
    original_eye_materials = [o.data.materials[0] for o in eye_objects]
    eye_retention = {mat.name_full: {'before': mat.use_fake_user, 'candidate': True}
                     for mat in original_eye_materials}
    eye_shader_facts = {}
    for obj, mat in zip(eye_objects, original_eye_materials):
        shader = next(n for n in mat.node_tree.nodes if n.bl_idname == 'ShaderNodeBsdfPrincipled')
        eye_shader_facts[obj.name] = {'material': mat.name,
            'transmission': shader.inputs['Transmission Weight'].default_value,
            'ior': shader.inputs['IOR'].default_value,
            'roughness': shader.inputs['Roughness'].default_value}
    eye_candidate = create_nonrefractive_cornea(bpy) if args.eye_study else None
    eye_name = eye_candidate.name_full if eye_candidate else None
    treatments = [('eye-original-transmission', candidate, None, None),
                  ('eye-nonrefractive-coat', candidate, None, eye_candidate)] if args.eye_study else [
                  ('original', original, None, None), ('neutral-skin', candidate, None, None),
                  ('clay', original, clay, None)]
    views = {'portrait': CAMERAS['portrait']} if args.eye_study else CAMERAS
    renders = []
    scene.render.resolution_x, scene.render.resolution_y = 384, 576
    scene.render.resolution_percentage = 100
    scene.render.threads_mode, scene.render.threads = 'FIXED', 2
    scene.cycles.samples, scene.cycles.device = 8, 'CPU'
    scene.render.image_settings.file_format = 'PNG'
    try:
        for treatment, skin, override, eye in treatments:
            body.data.materials[0] = skin
            layer.material_override = override
            for obj, original_eye in zip(eye_objects, original_eye_materials):
                obj.data.materials[0] = eye if eye is not None else original_eye
            for view, camera in views.items():
                scene.camera = bpy.data.objects[camera]
                filename = f'{treatment}-{view}.png'
                scene.render.filepath = str(out / filename)
                require_handlers(handlers(bpy), factory_handlers)
                print('RENDER', filename, flush=True)
                bpy.ops.render.render(write_still=True)
                renders.append({'file': filename, 'sha256': sha_file(out / filename),
                                'treatment': treatment, 'camera': camera})
                check_budget(out)
    finally:
        for item, name, value in reversed(settings):
            setattr(item, name, value)
        for curve, muted in source_drivers:
            curve.mute = muted
        body.data.materials[0] = original
        for obj, mat in zip(eye_objects, original_eye_materials):
            obj.data.materials[0] = mat
    require_parity(before, inventory(bpy))
    if {m.name_full: node_graph(m.node_tree) for m in bpy.data.materials
            if m.name_full in original_materials} != original_materials:
        raise ValueError('An original material graph changed')
    body.data.materials[0] = candidate
    for obj in eye_objects:
        obj.data.materials[0] = eye_candidate
    expected_slots = expected_assignments(original_slots, candidate_name, eye_name)
    if material_slots(bpy) != expected_slots:
        raise ValueError('Material assignment outside the one-slot whitelist')
    if clay is not None:
        bpy.data.materials.remove(clay)
    # Retain the original shader in the candidate for reversible comparison.
    # No original graph changes; only the new file records this retention bit.
    original.use_fake_user = True
    for mat in original_eye_materials:
        mat.use_fake_user = True
    candidate_path = out / ('traveller-v5-eye-coat-CANDIDATE.blend' if args.eye_study
                            else 'traveller-v5-neutral-skin-CANDIDATE.blend')
    if candidate_path.exists():
        raise FileExistsError(candidate_path)
    bpy.ops.wm.save_as_mainfile(filepath=str(candidate_path), check_existing=True, copy=True)
    if sha_file(args.source) != SOURCE_SHA256:
        raise ValueError('Original source changed')
    require_handlers(handlers(bpy), factory_handlers)
    bpy.ops.wm.open_mainfile(filepath=str(candidate_path), load_ui=False, use_scripts=False)
    require_handlers(handlers(bpy), factory_handlers)
    require_parity(before, inventory(bpy))
    if material_slots(bpy) != expected_slots:
        raise ValueError('Saved candidate assignment mismatch')
    resource_check(bpy)
    if {m.name_full: node_graph(m.node_tree) for m in bpy.data.materials
            if m.name_full in original_materials} != original_materials:
        raise ValueError('Original shader graphs differ after candidate reopen')
    if sha_file(args.source) != SOURCE_SHA256:
        raise ValueError('Original source changed after candidate reopen')
    receipt = {'source': str(args.source), 'source_sha256': SOURCE_SHA256,
               'candidate': candidate_path.name, 'candidate_sha256': sha_file(candidate_path),
               'blender': bpy.app.version_string, 'levels': before['levels'],
               'scope': 'Saved level-1 source material candidate; no live account or runtime adoption',
               'parity_sha256': digest_value(before), 'body_shape_keys': 191,
               'mesh_count': len(before['meshes']), 'packed_images': packed_images,
               'material_whitelist': {name: [original_slots[name], expected_slots[name]]
                                      for name in expected_slots if expected_slots[name] != original_slots[name]},
               'eye_source_shader_facts': eye_shader_facts,
               'eye_diagnostic': args.eye_study,
               'original_material_retention_fake_user': {'before': original_fake_user, 'candidate': True},
               'original_cornea_retention_fake_user': eye_retention,
               'factory_handlers_preserved': factory_handlers,
               'temporary_driver_mutes': len(source_drivers),
               'source_texts_never_executed': [t.name for t in bpy.data.texts],
               'renders': renders, 'output_bytes': check_budget(out),
               'holds': ['Reference likeness and material adoption need owner visual review',
                         'Full rig, schema/export, animation, six poses, kit fit, native/device gates remain open']}
    (out / 'candidate-receipt.json').write_text(json.dumps(receipt, indent=2) + '\n')
    # Geometry digests, not vertex copies; enough to audit parity per component.
    (out / 'source-parity.json').write_text(json.dumps(before, sort_keys=True) + '\n')
    labels = [t[0] for t in treatments]
    rows = ''.join('<tr><th>'+view+'</th>'+''.join(
        '<td><img src="'+t+'-'+view+'.png" alt="'+t+' '+view+'"></td>'
        for t in labels)+'</tr>' for view in views)
    (out / 'index.html').write_text('<!doctype html><meta charset="utf-8"><title>Traveller v5 material study</title>'
        '<style>body{background:#222;color:#eee;font:16px system-ui}img{width:300px}td,th{padding:12px}</style>'
        '<h1>Traveller v5: source level 1 material study</h1>'
        '<p>Original geometry, 191 shape keys, rig and linen retained. Candidate only; visual adoption awaits review.</p>'
        '<table><tr><th>View</th>'+''.join('<th>'+t+'</th>' for t in labels)+'</tr>'
        + rows + '</table>\n')
    check_budget(out)
    print('CANDIDATE READY', out, flush=True)


if __name__ == '__main__':
    main()
