"""Small, editable facial crease displacement on the subdivided mesh.

This is geometry, not a projected shadow or a change to the reference images.
The driver cage stays unchanged. Detail is limited to the fixed head region.
"""
import numpy as np


def crease_field(x, y, z, eye_z, op):
    def add(a,b): return op('ADD',a,b)
    def sub(a,b): return op('SUBTRACT',a,b)
    def mul(a,b): return op('MULTIPLY',a,b)
    def sq(a): return mul(a,a)
    def gaussian(a,width):
        return op('EXPONENT',mul(-1,sq(mul(a,1/width))))
    def gate(a,low,high):
        return op('MINIMUM',1,op('MAXIMUM',0,mul(sub(a,low),1/(high-low))))
    ax=op('ABSOLUTE',x)
    front=gate(mul(y,-1),.065,.11)
    region=mul(gate(z,eye_z-.108,eye_z-.096),sub(1,gate(z,1.775,1.790)))
    value=0.
    # Three soft forehead folds; the lateral taper prevents rings on the scalp.
    forehead=gaussian(x,.069)
    for offset,depth in ((.039,.00046),(.057,.00038),(.073,.00024)):
        line=add(eye_z+offset,mul(1.3,sq(x)))
        distance=sub(z,line)
        trough=mul(-depth,gaussian(distance,.00125))
        raised=mul(depth*.20,gaussian(sub(distance,.0018),.0018))
        value=add(value,mul(add(trough,raised),forehead))
    # Paired, short glabellar folds, without carving the bridge or eyelids.
    frown=mul(gaussian(sub(ax,.0075),.00135),gaussian(sub(z,eye_z+.024),.015))
    value=add(value,mul(-.00045,frown))
    # Nasolabial folds start beside the alae and end outside the mouth corners.
    t=gate(z,eye_z-.106,eye_z-.062)
    fold_x=sub(.037,mul(.017,t))
    fold=mul(gaussian(sub(ax,fold_x),.0019),gaussian(sub(z,eye_z-.082),.024))
    value=add(value,mul(-.00036,fold))
    return mul(value,mul(front,region))


def displacement(points, eye_z):
    funcs={'ADD':np.add,'SUBTRACT':np.subtract,'MULTIPLY':np.multiply,
           'EXPONENT':np.exp,'ABSOLUTE':np.abs,'MINIMUM':np.minimum,'MAXIMUM':np.maximum}
    def op(name,*args):return funcs[name](*args)
    return crease_field(*np.asarray(points).T,eye_z,op)


def attach_face_surface(obj, eye_z, head_support):
    import bpy
    support=obj.data.attributes.new('Facial crease support','FLOAT','POINT')
    support.data.foreach_set('value',np.asarray(head_support,dtype=float))
    graph=bpy.data.node_groups.new('Traveller | sculpted facial creases','GeometryNodeTree')
    graph.interface.new_socket(name='Geometry',in_out='INPUT',socket_type='NodeSocketGeometry')
    graph.interface.new_socket(name='Geometry',in_out='OUTPUT',socket_type='NodeSocketGeometry')
    nodes,links=graph.nodes,graph.links
    incoming=nodes.new('NodeGroupInput');outgoing=nodes.new('NodeGroupOutput')
    position=nodes.new('GeometryNodeInputPosition');separate=nodes.new('ShaderNodeSeparateXYZ')
    links.new(position.outputs['Position'],separate.inputs[0])
    def connect(value,socket):
        if isinstance(value,(float,int,np.floating)):socket.default_value=float(value)
        else:links.new(value,socket)
    def op(name,*args):
        node=nodes.new('ShaderNodeMath');node.operation=name
        for i,arg in enumerate(args):connect(arg,node.inputs[i])
        return node.outputs[0]
    amount=crease_field(*[separate.outputs[c] for c in 'XYZ'],eye_z,op)
    mask=nodes.new('GeometryNodeInputNamedAttribute');mask.data_type='FLOAT'
    mask.inputs['Name'].default_value='Facial crease support'
    amount=op('MULTIPLY',amount,mask.outputs['Attribute'])
    normal=nodes.new('GeometryNodeInputNormal');vector=nodes.new('ShaderNodeVectorMath');vector.operation='SCALE'
    links.new(normal.outputs['Normal'],vector.inputs[0]);links.new(amount,vector.inputs['Scale'])
    deform=nodes.new('GeometryNodeSetPosition')
    links.new(incoming.outputs['Geometry'],deform.inputs['Geometry'])
    links.new(vector.outputs['Vector'],deform.inputs['Offset'])
    links.new(deform.outputs['Geometry'],outgoing.inputs['Geometry'])
    modifier=obj.modifiers.new('Facial creases | sculpted surface','NODES');modifier.node_group=graph
    obj['facial_surface_eye_z']=float(eye_z)
    graph['qualification']='Analytic submillimetre crease geometry; fixed head only. Not a scan or production displacement bake.'
    return modifier
