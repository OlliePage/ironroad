"""Blender drivers and garment attachment for the improved reference body."""
import bpy


def set_levels(controller, values):
    for name in controller['skill_names'].split(','):
        controller[name] = int(values.get(name, 1))
    controller.update_tag()
    bpy.context.view_layer.update()


def attach_growth(body, model):
    controller = bpy.data.objects.new('TRAVELLER | muscle levels', None)
    bpy.context.collection.objects.link(controller)
    controller['skill_names'] = ','.join(model.skills)
    controller['READ ME'] = 'Ten independent levels; twenty stages each. Face and stature stay fixed. Linen follows the body. Standing pose only.'
    for skill in model.skills:
        controller[skill] = 1
        controller.id_properties_ui(skill).update(min=1,max=99,description='Muscle skill level; 20 discrete stages.')
    body.shape_key_add(name='Basis')
    for skill in model.skills:
        for stage in range(2, 21):
            delta = model.delta(skill, stage)
            key = body.shape_key_add(name=f'{skill} | {stage:02d}')
            # One absolute stage per skill avoids accumulating the float32
            # quantisation of nineteen separate near-basis increments.
            key.data.foreach_set('co',(model.base+delta).ravel())
            driver = key.driver_add('value').driver
            var = driver.variables.new();var.name='level';var.targets[0].id=controller
            var.targets[0].data_path=f'["{skill}"]'
            driver.expression=f'1.0 if min(20,max(1,1+floor((level-1)*20/99))) == {stage} else 0.0'
        print('GROWTH KEYS',skill,flush=True)
    set_levels(controller,{})
    return controller


def bind_linen(body, cloth, model, controller):
    """Drive each cloth mesh radially without bending its free hem into a leg."""
    from reference_garment_growth import attach_garment_shapes
    attach_garment_shapes(model,cloth,controller)
    bpy.ops.object.select_all(action='DESELECT')
    body.select_set(True);bpy.context.view_layer.objects.active=body
    return cloth
