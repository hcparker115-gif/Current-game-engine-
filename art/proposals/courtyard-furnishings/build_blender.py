# SPDX-License-Identifier: GPL-3.0-or-later
"""Run with blender -b -P build_blender.py. Outputs a packed source scene and metre-scale GLBs."""
import bpy
import math
import random
from pathlib import Path
from mathutils import Vector
import numpy as np

OUT=Path(__file__).resolve().parent
TAU=math.tau
rng=random.Random(93)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene=bpy.context.scene

def material(name,color,rough,metal=0,grain="stone"):
    m=bpy.data.materials.new(name)
    m.use_nodes=True
    bs=m.node_tree.nodes.get("Principled BSDF")
    bs.inputs["Metallic"].default_value=metal
    bs.inputs["Roughness"].default_value=rough
    n=128
    y,x=np.mgrid[:n,:n]/n
    noise=np.random.default_rng(51).normal(0,1,(n,n))
    if grain=="wood":
        v=.17*np.sin(TAU*(x*9+.36*np.sin(TAU*y)))+.065*np.cos(TAU*(x*31+y))+.025*noise
    elif grain=="weave":
        v=.10*np.cos(TAU*(x*62+np.sin(TAU*y*8)*.25))+.085*np.sin(TAU*y*60)+.025*noise
    else:
        v=.034*np.cos(TAU*2*x+.8*np.sin(TAU*y))+.025*np.sin(TAU*5*y+.7*np.cos(TAU*3*x))+.045*noise
    pixels=np.ones((n,n,4),dtype=np.float32)
    pixels[:,:,:3]=np.clip((1+v[:,:,None])*np.array(color),0,1)
    im=bpy.data.images.new(name,width=n,height=n)
    im.pixels.foreach_set(pixels.ravel())
    im.pack()
    node=m.node_tree.nodes.new("ShaderNodeTexImage");node.image=im
    m.node_tree.links.new(node.outputs[0],bs.inputs['Base Color'])
    return m
stone=[material('Hewn limestone '+str(i),np.array([.56,.53,.46])*k,.89) for i,k in enumerate([.87,.96,1,1.06])]
oak=material('Smoked oak',(.36,.236,.139),.77,grain='wood')
iron=material('Blackened iron',(.245,.237,.226),.54,.84)
brass=material('Old brass',(.54,.415,.235),.48,.75)
rope=material('Hemp',(.52,.423,.295),.91,grain='weave')
cloth=material('Madder wool',(.421,.130,.108),.94,grain='weave')
silk=material('Flax embroidery',(.74,.61,.39),.84,grain='weave')
ash=material('Cold cinders',(.15,.145,.135),.98)
assets={}
def start(name):
    global col
    col=bpy.data.collections.new(name);scene.collection.children.link(col);assets[name]=col
def finish(o,name,mat):
    o.name=name
    for c in list(o.users_collection):c.objects.unlink(o)
    col.objects.link(o);o.data.materials.append(mat)
    return o
def mesh(name,vs,fs,mat):
    data=bpy.data.meshes.new(name);data.from_pydata(vs,[],fs);data.update()
    o=bpy.data.objects.new(name,data);finish(o,name,mat)
    uv=data.uv_layers.new()
    for poly in data.polygons:
        axis=max(range(3),key=lambda i:abs(poly.normal[i]))
        u,v=((1,2),(0,2),(0,1))[axis]
        for l in poly.loop_indices:
            p=data.vertices[data.loops[l].vertex_index].co
            uv.data[l].uv=(p[u]*2,p[v]*2)
    return o
def bevel(o,w):
    mod=o.modifiers.new('Rounded edges','BEVEL');mod.width=w;mod.segments=1
    mod=o.modifiers.new('Face normals','WEIGHTED_NORMAL')
    return o
def tube(name,pts,r,mat,sides=8):
    pts=list(map(Vector,pts));vs=[];faces=[]
    for i,p in enumerate(pts):
        t=(pts[min(i+1,len(pts)-1)]-pts[max(0,i-1)]).normalized()
        ref=Vector((0,0,1)) if abs(t.z)<.85 else Vector((0,1,0))
        u=t.cross(ref).normalized();v=t.cross(u)
        for j in range(sides):vs.append(p+r*(u*math.cos(j*TAU/sides)+v*math.sin(j*TAU/sides)))
        if i:
            for j in range(sides):
                a=(i-1)*sides+j;b=(i-1)*sides+(j+1)%sides
                faces.append((a,b,b+sides,a+sides))
    faces.extend([tuple(reversed(range(sides))),tuple(range(len(vs)-sides,len(vs)))])
    return mesh(name,vs,faces,mat)
def ring(name,r,z,th,mat,n=36,x=0,y=0):
    return tube(name,[(x+r*math.cos(a),y+r*math.sin(a),z) for a in np.linspace(0,TAU,n+1)],th,mat,6)
def box(name,pos,dims,mat,edge):
    bpy.ops.mesh.primitive_cube_add(size=1,location=pos);o=bpy.context.object
    for p in o.data.vertices:
        for i in range(3):p.co[i]*=dims[i]
    return bevel(finish(o,name,mat),edge)
def wedge(name,rin,rout,a,b,z,h,mat):
    vs=[]
    for dz in (0,h):
        for r in (rin,rout):
            for t in np.linspace(a,b,3):
                vs.append((r*math.cos(t),r*math.sin(t),z+dz))
    faces=[(0,3,9,6),(2,8,11,5)]
    for i in range(2):
        faces.extend([(i,i+1,i+4,i+3),(6+i,9+i,10+i,7+i),(i+3,i+4,i+10,i+9),(i,i+6,i+7,i+1)])
    return bevel(mesh(name,vs,faces,mat),.011)
start('well')
for row in range(4):
    count=[11,12,11,12][row]
    for i in range(count):
        t=(i+row*.47)*TAU/count
        wedge('Coping' if row==3 else 'Ashlar',.52 if row==3 else .55,
              (.839 if row==3 else .79)+rng.uniform(-.011,.012),t+.009,t+TAU/count-.009,
              row*.205,.201,rng.choice(stone))
for x in (-.700,.700):
    box('Oak standard',(x,.05,1.27),(.133,.155,1.08),oak,.012)
    box('Bearing collar',(x,.05,1.65),(.15,.17,.074),iron,.006)
tube('Windlass axle',[(-.82,.05,1.65),(.85,.05,1.65)],.073,oak,20)
tube('Crank',[(.84,.05,1.65),(.88,.05,1.65),(.88,.05,1.435),(1.03,.05,1.435)],.023,iron)
tube('Hemp winding',[(u,.05+.083*math.cos(a),1.65+.083*math.sin(a)) for u,a in zip(np.linspace(-.16,.15,64),np.linspace(0,TAU*9,64))],.012,rope,5)
tube('Drop rope',[(.15,.133,1.65),(.14,.13,.71)],.012,rope)
for i in range(8):
    t=i*TAU/8
    o=wedge('Bucket stave',.092,.113,t+.012,t+TAU/8-.012,.37,.235,oak);o.location=(.14,.13,0)
for z in (.41,.565):ring('Bucket hoop',.114,z,.009,iron,18,.14,.13)
tube('Bail',[(.14+.101*math.cos(t),.13,.591+.118*math.sin(t)) for t in np.linspace(0,math.pi,17)],.007,iron)
start('brazier')
for i in range(3):
    a=i*TAU/3
    tube('Splayed foot',[(r*math.cos(a),r*math.sin(a),z) for r,z in [( .36,.023),(.31,.043),(.22,.092),(.135,.34),(.17,.47)]],.028,iron)
for z,r in [(.385,.152),(.56,.235),(.846,.339)]:ring('Basket hoop',r,z,.022,iron)
for i in range(12):
    a=i*TAU/12
    tube('Twisted basket stave',[(r*math.cos(a+t),r*math.sin(a+t),z) for r,t,z in
        [(.135,0,.37),(.19,.035,.48),(.25,.09,.59),(.303,.11,.71),(.339,.10,.845)]],.018,iron,6)
    if i%3==0:
        tube('Rolled lip',[(r*math.cos(a),r*math.sin(a),z) for r,z in [(.325,.78),(.34,.85),(.36,.885),(.377,.87),(.375,.854)]],.012,brass)
bpy.ops.mesh.primitive_cone_add(vertices=32,radius1=.136,radius2=.23,depth=.10,location=(0,0,.50))
finish(bpy.context.object,'Ash pan',iron)
for i in range(14):
    a=i*2.4;r=.17*math.sqrt(i/14)
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1,radius=.071,location=(r*math.cos(a),r*math.sin(a),.56+rng.random()*.035))
    o=bpy.context.object;o.scale=(1,.78,.56);finish(o,'Cold charcoal',ash)
start('banner')
tube('Staff',[(0,0,0),(0,0,2.45)],.041,oak,14)
tube('Crossbar',[(-.51,-.01,2.35),(.51,-.01,2.35)],.026,iron,12)
for z,r in [(.05,.048),(2.14,.048),(2.43,.052)]:ring('Ferrule',r,z,.009,brass,16)
for i in range(3):
    a=i*TAU/3;tube('Tripod shoe',[(0,0,.26),(.16*math.cos(a),.16*math.sin(a),.045),(.27*math.cos(a),.27*math.sin(a),.018)],.022,iron)
def surface(u,v):
    x=.417*u*(1-.05*v)+.035*v*v
    y=-.052-.043*math.cos(2.6*math.pi*u+.85*v)*(.45+v*.55)-.095*v*v
    z=2.31-v*(1.38+.22*(1-abs(u)))
    return x,y,z
vs=[];fs=[]
for j in range(11):
    for i in range(23):
        vs.append(surface(i/11-1,j/10))
        if i and j:
            k=len(vs)-1;fs.append((k,k-23,k-24,k-1))
o=mesh('Split ochre-edged pennon',vs,fs,cloth)
mod=o.modifiers.new('Hem thickness','SOLIDIFY');mod.thickness=.004
def seam(path,r):
    pts=[]
    for u,v in path:
        x,y,z=surface(u,v);pts.append((x,y-.008,z))
    tube('Raised stitched braid',pts,r,silk,5)
for u in [-.94,.94]:seam([(u,v) for v in np.linspace(.018,.98,18)],.005)
seam([(u,.979) for u in np.linspace(-.94,.94,43)],.006)
for i in range(8):
    a=i*TAU/8
    xy=[(r*math.sin(a)+d*math.cos(a),r*math.cos(a)-d*math.sin(a)) for r,d in [(.08,0),(.34,-.105),(.53,0),(.34,.105),(.08,0)]]
    path=[]
    for p,q in zip(xy,xy[1:]):
        for t in np.linspace(0,1,5,endpoint=False):
            x,y=np.array(p)*(1-t)+np.array(q)*t;path.append((x,.37+y*.27))
    seam(path+[path[0]],.006)
for x in (-.32,0,.32):
    tube('Hanging loop',[(x,-.065,2.295),(x,-.047,2.368),(x,.01,2.38),(x,.026,2.31)],.013,rope)
# Work at the origin for interchange. Space collections apart only in the native studio file.
for name,col in assets.items():
    bpy.ops.object.select_all(action='DESELECT')
    # Join evaluated copies for interchange; keep every authored component in the blend.
    deps=bpy.context.evaluated_depsgraph_get()
    copies=[]
    for source in list(col.objects):
        data=bpy.data.meshes.new_from_object(source.evaluated_get(deps),depsgraph=deps)
        part=bpy.data.objects.new('Export part',data)
        scene.collection.objects.link(part)
        part.matrix_world=source.matrix_world.copy()
        copies.append(part)
        part.select_set(True)
    bpy.context.view_layer.objects.active=copies[0]
    bpy.ops.object.join()
    merged=bpy.context.object
    merged.name=name+' mesh'
    bpy.context.scene.cursor.location=(0,0,0)
    bpy.ops.object.origin_set(type='ORIGIN_CURSOR')
    bpy.ops.export_scene.gltf(filepath=str(OUT/(name+'.glb')),export_format='GLB',use_selection=True,export_apply=True)
    bpy.data.objects.remove(merged,do_unlink=True)
for name,offset in [('well',-1.65),('brazier',.20),('banner',1.62)]:
    for o in assets[name].objects:o.location.x+=offset
bpy.ops.mesh.primitive_plane_add(size=200)
floor=bpy.context.object;floor.name='Studio floor';floor.data.materials.append(material('Studio slate',(.23,.25,.26),1))
def aim(o,pt):o.rotation_euler=(Vector(pt)-o.location).to_track_quat('-Z','Y').to_euler()
scene.world=bpy.data.worlds.new('Sky');scene.world.color=(.26,.29,.33)
for pos,power,size,color in [((-3,-4,5),550,4,(1,.84,.66)),((4,-2,3),360,3,(.77,.87,1)),((1,3,4),600,2,(1,.89,.75))]:
    bpy.ops.object.light_add(type='AREA',location=pos);o=bpy.context.object;o.data.energy=power;o.data.size=size;o.data.color=color;aim(o,(0,0,1))
bpy.ops.object.camera_add(location=(3,-9,4.1));cam=bpy.context.object;aim(cam,(-.26,0,1.03));cam.data.type='ORTHO';cam.data.ortho_scale=5.65;scene.camera=cam
scene.render.engine='CYCLES';scene.cycles.samples=24;scene.cycles.use_denoising=False
scene.render.resolution_x=1350;scene.render.resolution_y=760;scene.render.resolution_percentage=100
scene.render.image_settings.file_format='JPEG';scene.render.image_settings.quality=90
scene.render.filepath='//studio.jpg'
bpy.context.preferences.filepaths.save_version=0
bpy.ops.wm.save_as_mainfile(filepath=str(OUT/'courtyard-furnishings.blend'),compress=True)
bpy.ops.render.render(write_still=True)
