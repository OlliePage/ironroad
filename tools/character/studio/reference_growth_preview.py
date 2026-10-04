"""Render selected growth states from an existing Blender source without saving it."""
import argparse
import hashlib
import json
from pathlib import Path
import sys

import bpy

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from materials import material
from reference_controls import set_levels


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', required=True, type=Path)
    parser.add_argument('--size', type=int, default=1000)
    parser.add_argument('--cases', default='level50,level99')
    parser.add_argument('--views', default='front,three-quarter')
    parser.add_argument('--clay', action='store_true')
    args = parser.parse_args(sys.argv[sys.argv.index('--')+1:])
    args.out.mkdir(parents=True, exist_ok=True)
    source = Path(bpy.data.filepath)
    controller = bpy.data.objects['TRAVELLER | muscle levels']
    skills = controller['skill_names'].split(',')
    cases = {f'level{level:02d}': {s: level for s in skills} for level in (1, 50, 99)}
    cases.update({f'{s}99': {s: 99} for s in skills})
    cases['mixed'] = {'chest': 50, 'shoulders': 35, 'biceps': 65, 'quads': 25, 'calves': 50}
    cameras = {'front': '01 | Front orthographic', 'side': '02 | Left profile',
               'rear': '03 | Rear orthographic', 'three-quarter': '04 | Three quarter'}
    scene = bpy.context.scene
    scene.render.resolution_y = args.size
    scene.render.resolution_x = int(args.size*2/3)
    scene.render.resolution_percentage = 100
    scene.cycles.samples = 24
    scene.render.film_transparent = False
    bpy.data.objects['Studio ground'].hide_render = False
    if args.clay:
        bpy.context.view_layer.material_override = material('Growth review | neutral clay', (.52, .52, .52), .7)
        for obj in bpy.data.objects:
            if obj.name.startswith(('Beard |', 'Body hair |')):
                obj.hide_render = True
    manifest = {'source': str(source), 'sha256': hashlib.sha256(source.read_bytes()).hexdigest(),
                'size': args.size, 'clay': args.clay, 'renders': []}
    for name in args.cases.split(','):
        set_levels(controller, cases[name])
        for view in args.views.split(','):
            scene.camera = bpy.data.objects[cameras[view]]
            path = args.out/f'{name}-{view}.png'
            scene.render.filepath = str(path)
            print('RENDER', path, flush=True)
            bpy.ops.render.render(write_still=True)
            manifest['renders'].append({'file': path.name, 'levels': cases[name], 'view': view})
    (args.out/'preview-receipt.json').write_text(json.dumps(manifest, indent=2)+'\n')


if __name__ == '__main__':
    main()
