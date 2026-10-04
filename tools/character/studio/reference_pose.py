"""Two-bone standing clearance for the editable reference study.

This is an authoring pose support, not a runtime animation rig. Shape keys
remain independent and are evaluated before this armature modifier.
"""
import numpy as np


UPPER_SKILLS = ('chest', 'back', 'shoulders', 'biceps', 'triceps', 'forearms')
LEG_SKILLS = ('quads', 'hamstrings', 'glutes')
ALL_SKILLS = UPPER_SKILLS + LEG_SKILLS + ('calves',)
ARM_PREFIXES = ('shoulder01', 'upperarm', 'lowerarm', 'wrist', 'finger', 'metacarpal')
HAND_PREFIXES = ('wrist', 'finger', 'metacarpal')
SIDES = ('L', 'R')
PIVOTS = np.array([[.205, 0., 1.455], [-.205, 0., 1.455]])
MODIFIER_NAME = 'Standing arm clearance'
INFLUENCE_GROUP = 'Standing arm clearance | influence'


def _opening(values):
    unknown = set(values) - set(ALL_SKILLS)
    if unknown:
        raise ValueError(f'Unknown muscle levels: {sorted(unknown)}')
    levels = {name: float(values.get(name, 1)) for name in ALL_SKILLS}
    if not all(np.isfinite(level) for level in levels.values()):
        raise ValueError('Muscle levels must be finite')
    upper = np.clip((max(levels[s] for s in UPPER_SKILLS)-1)/98, 0, 1)
    legs = np.clip((max(levels[s] for s in LEG_SKILLS)-1)/98, 0, 1)
    return float(.12*upper**1.4 + .06*legs**1.4)


def _arm_weights(data):
    """Source arm membership with a fixed neck and fully rigid hand interiors."""
    names = [str(name) for name in data['bone_names']]
    source = np.asarray(data['skin_weights'], dtype=float)
    weights = np.zeros((len(source), 2))
    hands = np.zeros_like(weights)
    for column, side in enumerate(SIDES):
        arm_ids = [i for i, name in enumerate(names)
                   if name.endswith('.'+side) and name.startswith(ARM_PREFIXES)]
        hand_ids = [i for i, name in enumerate(names)
                    if name.endswith('.'+side) and name.startswith(HAND_PREFIXES)]
        weights[:, column] = source[:, arm_ids].sum(axis=1)
        hands[:, column] = source[:, hand_ids].sum(axis=1)
    # MPFB's shoulder groups reach up the neck. The reference model explicitly
    # freezes identity above 1.515 m; taper the collar into that fixed boundary.
    z = np.asarray(data['coords'])[:, 2]
    neck = np.clip((z-1.48)/(.035), 0, 1)
    weights *= (1-neck*neck*(3-2*neck))[:, None]
    weights = np.clip(weights, 0, 1)
    totals = weights.sum(axis=1)
    weights /= np.maximum(totals, 1)[:, None]
    for column in range(2):
        rigid = hands[:, column] > .999
        weights[rigid] = 0
        weights[rigid, column] = 1
    return weights


def expected_pose(coords, data, values):
    """Return the exact linear-skinning counterpart in body-local coordinates."""
    coords = np.asarray(coords, dtype=float)
    weights = _arm_weights(data)
    if coords.shape != (len(weights), 3) or not np.isfinite(coords).all():
        raise ValueError('Coordinates must match the source vertex topology')
    opening = _opening(values)
    out = coords.copy()
    if opening == 0:
        return out
    for column, sign in enumerate((-1., 1.)):
        angle = sign*opening
        c, s = np.cos(angle), np.sin(angle)
        relative = coords-PIVOTS[column]
        rotated = relative.copy()
        rotated[:, 0] = c*relative[:, 0] + s*relative[:, 2]
        rotated[:, 2] = -s*relative[:, 0] + c*relative[:, 2]
        moved = rotated+PIVOTS[column]
        out += weights[:, column, None]*(moved-coords)
    return out


def attach_arm_clearance(body, model, controller):
    """Attach two driven bones; return ``(rig_object, armature_modifier)``.

    The shared controller must already hold the ten muscle-level properties.
    A separate influence mask preserves partial shoulder weights: Blender
    otherwise normalizes a sole deform-bone weight to full influence.
    """
    import bpy

    if body.type != 'MESH' or len(body.data.vertices) != len(model.data['coords']):
        raise ValueError('Clearance requires the unchanged reference mesh topology')
    if body.modifiers.get(MODIFIER_NAME) is not None:
        raise ValueError('Standing arm clearance is already attached')
    missing = [name for name in ALL_SKILLS if name not in controller]
    if missing:
        raise ValueError(f'Muscle controller is missing: {missing}')
    if bpy.context.object is not None and bpy.context.object.mode != 'OBJECT':
        raise ValueError('Attach the standing clearance rig in Object mode')

    weights = _arm_weights(model.data)
    previous_active = bpy.context.view_layer.objects.active
    previous_selected = tuple(bpy.context.selected_objects)
    armature = bpy.data.armatures.new('Standing clearance | two shoulder bones')
    rig = bpy.data.objects.new('TRAVELLER | standing arm clearance', armature)
    (body.users_collection[0] if body.users_collection else bpy.context.collection).objects.link(rig)
    rig.matrix_world = body.matrix_world.copy()
    rig.show_in_front = True
    rig.display_type = 'WIRE'
    rig['purpose'] = 'Standing authoring clearance; not a runtime animation rig.'
    try:
        bpy.ops.object.select_all(action='DESELECT')
        rig.select_set(True)
        bpy.context.view_layer.objects.active = rig
        bpy.ops.object.mode_set(mode='EDIT')
        for column, side in enumerate(SIDES):
            bone = armature.edit_bones.new('Clearance.'+side)
            bone.head = tuple(PIVOTS[column])
            bone.tail = tuple(PIVOTS[column]+np.array([0., .1, 0.]))
            bone.roll = 0
            bone.use_deform = True
        bpy.ops.object.mode_set(mode='OBJECT')
    finally:
        if rig.mode != 'OBJECT':
            bpy.ops.object.mode_set(mode='OBJECT')
        bpy.ops.object.select_all(action='DESELECT')
        for selected in previous_selected:
            selected.select_set(True)
        bpy.context.view_layer.objects.active = previous_active

    upper = 'min(1,max(0,(max('+','.join(UPPER_SKILLS)+')-1)/98))'
    legs = 'min(1,max(0,(max('+','.join(LEG_SKILLS)+')-1)/98))'
    opening = f'(.12*({upper})**1.4+.06*({legs})**1.4)'
    for side, sign in zip(SIDES, (-1, 1)):
        pose_bone = rig.pose.bones['Clearance.'+side]
        pose_bone.rotation_mode = 'XYZ'
        driver = pose_bone.driver_add('rotation_euler', 1).driver
        driver.type = 'SCRIPTED'
        for name in ALL_SKILLS:
            variable = driver.variables.new()
            variable.name = name
            variable.type = 'SINGLE_PROP'
            variable.targets[0].id = controller
            variable.targets[0].data_path = f'["{name}"]'
        driver.expression = f'{sign}*{opening}'

    for column, side in enumerate(SIDES):
        group = body.vertex_groups.new(name='Clearance.'+side)
        for index in np.flatnonzero(weights[:, column] > 0):
            group.add([int(index)], float(weights[index, column]), 'REPLACE')
    influence = body.vertex_groups.new(name=INFLUENCE_GROUP)
    for index in np.flatnonzero(weights.sum(axis=1) > 0):
        influence.add([int(index)], float(weights[index].sum()), 'REPLACE')
    modifier = body.modifiers.new(MODIFIER_NAME, 'ARMATURE')
    modifier.object = rig
    modifier.use_vertex_groups = True
    modifier.use_bone_envelopes = False
    modifier.use_deform_preserve_volume = False
    modifier.vertex_group = influence.name
    first_subdivision = next((i for i, mod in enumerate(body.modifiers)
                              if mod.type == 'SUBSURF'), None)
    if first_subdivision is not None:
        with bpy.context.temp_override(object=body, active_object=body):
            bpy.ops.object.modifier_move_to_index(
                modifier=modifier.name, index=first_subdivision)
    controller.update_tag()
    bpy.context.view_layer.update()
    return rig, modifier
