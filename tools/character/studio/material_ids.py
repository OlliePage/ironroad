"""Render exact material classes so pixel skin never quantises as grey linen."""
import bpy

CLASSES = {
    'Skin': (1, 0, 0), 'Lips': (1, 0, 0),
    'Beard': (1, 0, 1), 'Brows': (1, 0, 1), 'Body hair': (1, 0, 1),
    'Linen': (0, 1, 0),
    'Iron': (0, 0, 1), 'Steel': (0, 0, 1),
    'Leather': (1, 1, 0), 'Eyes': (0, 1, 1),
}


def render(path):
    scene=bpy.context.scene
    previous=(scene.view_settings.view_transform,scene.render.filepath)
    connections=[]
    try:
        for mat in bpy.data.materials:
            if not mat.use_nodes: continue
            output=next((n for n in mat.node_tree.nodes if n.type=='OUTPUT_MATERIAL' and n.is_active_output),None)
            if output is None or not output.inputs['Surface'].is_linked: continue
            source=output.inputs['Surface'].links[0].from_socket
            node=mat.node_tree.nodes.new('ShaderNodeEmission')
            node.inputs['Color'].default_value=(*CLASSES.get(mat.name.split(' |')[0],(0,1,1)),1)
            mat.node_tree.links.new(node.outputs[0],output.inputs['Surface'])
            connections.append((mat,output,source,node))
        scene.view_settings.view_transform='Standard'
        scene.render.filepath=str(path)
        bpy.ops.render.render(write_still=True)
    finally:
        for mat,output,source,node in connections:
            mat.node_tree.links.new(source,output.inputs['Surface'])
            mat.node_tree.nodes.remove(node)
        scene.view_settings.view_transform,scene.render.filepath=previous
