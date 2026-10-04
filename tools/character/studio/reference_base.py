"""Export a fresh, neutral MakeHuman base for the reference-led level-one study.

Run inside the existing isolated Blender/MPFB installation. The older growth
proof is preserved; this base does not inherit its pixel head or fist pose.
"""
from pathlib import Path
import sys
import json
import bpy
import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / 'pixel'))
import mpfb_build as source


def main():
    out = Path(sys.argv[sys.argv.index('--') + 1])
    out.parent.mkdir(parents=True, exist_ok=True)
    bpy.context.preferences.filepaths.temporary_directory = str(out.parent / 'tmp')
    source.IDENTITY.update(age=.58, proportions=.65)
    source.IDENTITY_TARGETS = {
        'head/head-square': .20,
        'head/head-round': .08,
        'chin/chin-width-incr': .18,
        'chin/chin-prominent-incr': .20,
        'nose/nose-scale-depth-incr': .22,
        'nose/nose-scale-vert-incr': .12,
        'nose/nose-curve-convex': .12,
        'eyebrows/eyebrows-angle-down': .32,
        'eyebrows/eyebrows-trans-forward': .20,
        'eyes/l-eye-eyefold-up': .25,
        'eyes/r-eye-eyefold-up': .25,
        'eyes/l-eye-bag-incr': .13,
        'eyes/r-eye-bag-incr': .13,
        'torso/measure-shoulder-dist-decr': .55,
        'torso/torso-scale-horiz-decr': .10,
        'hip/hip-scale-horiz-decr': .40,
    }
    human = source.human({'muscle': .10, 'weight': .27})
    groups = source.group_masks(human)
    rig = source.HumanService.add_builtin_rig(human, 'default')
    steps = [('upperarm01.L', 'Y', 25), ('upperarm01.R', 'Y', -25),
             ('lowerarm01.L', 'X', 50), ('lowerarm01.R', 'X', 50),
             ('upperleg01.L', 'Y', 1), ('upperleg01.R', 'Y', -1),
             ('foot.L', 'Z', 5), ('foot.R', 'Z', -5)]
    for side in ('L', 'R'):
        steps += [(f'finger{finger}-{joint}.{side}', 'LX', angle)
                  for finger, angle in [(2, 7), (3, 10), (4, 12), (5, 15)]
                  for joint in (1, 2, 3)]
    source.pose_rig(rig, steps)
    coords = source.evaluated_coords(human)
    visible = groups['body']
    low, high = coords[visible, 2].min(), coords[visible, 2].max()
    scale = 1.8 / (high-low)
    coords[:, 2] -= low
    coords *= scale
    data = {'coords': coords, 'faces': source.triangles(human.data)}
    for key, mask in groups.items():
        data['group:'+key] = mask
    # Preserve the source UV layout along with the explicit quad topology.
    lengths = np.array([len(p.vertices) for p in human.data.polygons])
    data['poly_lengths'] = lengths
    data['poly_vertices'] = np.concatenate([np.array(p.vertices) for p in human.data.polygons])
    uv = human.data.uv_layers.active
    if uv:
        data['loop_uv'] = np.array([list(loop.uv) for loop in uv.data])
    np.savez_compressed(out, **data)
    (out.parent/'base-provenance.json').write_text(json.dumps({
        'source':'MakeHuman MPFB installed CC0 base; new neutral level-one study',
        'identity_macros':source.IDENTITY, 'targets':source.IDENTITY_TARGETS,
        'body_macros':{'muscle':.10,'weight':.27}, 'stature_m':1.8,
        'posed_neutral':True, 'runtime_rig_qualified':False,
        'vertices':len(coords), 'quads':int((lengths==4).sum())},indent=2)+'\n')
    print('REFERENCE BASE SAVED', out, flush=True)


if __name__ == '__main__':
    main()
