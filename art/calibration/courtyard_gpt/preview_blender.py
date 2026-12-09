# SPDX-License-Identifier: GPL-3.0-or-later
"""Stage exported glTF meshes against the project kit and render the eight fixed views."""
import bpy, math, random, json, sys
from mathutils import Vector
from pathlib import Path
from collections import Counter

OUT=Path(__file__).resolve().parent
CAL=OUT.parent
renders=OUT/'renders';renders.mkdir(exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene=bpy.context.scene
def xyz(p):return (p[0],-p[2],p[1])
def load(path):
    bpy.ops.import_scene.gltf(filepath=str(path))
    result={}
    for o in list(bpy.context.selected_objects):
        if o.type=='MESH' and 'colonly' not in o.name:
            result[o.name]=o.data
            o.data.use_fake_user=True
        bpy.data.objects.remove(o,do_unlink=True)
    return result
meshes={}
for species in ('grass','dock','moss','ivy','litter'):
    meshes.update(load(OUT/species/(species+'.glb')))
def instance(key,pos,yaw=0,scale=1):
    o=bpy.data.objects.new(key,meshes[key]);scene.collection.objects.link(o)
    o.location=xyz(pos);o.rotation_euler.z=yaw;o.scale=(scale,)*3
    return o
def finish_material(mat,key):
    mat.use_nodes=True;nodes=mat.node_tree.nodes;link=mat.node_tree.links.new
    bs=next(n for n in nodes if n.type=='BSDF_PRINCIPLED')
    for role,socket in [('base_color','Base Color'),('roughness','Roughness'),('normal','Normal')]:
        im=nodes.new('ShaderNodeTexImage')
        im.image=bpy.data.images.load(str(CAL/'materials'/key/'maps/weathered'/(role+'.png')),check_existing=True)
        if role!='base_color': im.image.colorspace_settings.name='Non-Color'
        if role=='normal':
            norm=nodes.new('ShaderNodeNormalMap');link(im.outputs[0],norm.inputs['Color']);link(norm.outputs[0],bs.inputs[socket])
        else:link(im.outputs[0],bs.inputs[socket])
for key in ['floor_2m','wall_2m','crate_0_6m','gate_4m']:
    meshes.update(load(CAL/('kit_gate' if key=='gate_4m' else 'kit')/key/(key+'.glb')))
    for mat in meshes[key].materials:
        name=mat.name.split('.')[0]
        if name in ('limestone','oak','brushed_steel') and not mat.get('bound'):
            finish_material(mat,name);mat['bound']=1
for x in range(-10,10,2):
    for z in range(-10,10,2):instance('floor_2m',(x,0,z))
for a in [-10,-8,-6,-4,-2,2,4,6,8]:
    wide=a==-2;key='gate_4m' if wide else 'wall_2m';w=4 if wide else 2
    for pos,yaw in [((a,0,-10),0),((a+w,0,10),180),((10,0,a),-90),((-10,0,a+w),90)]:
        instance(key,pos,math.radians(yaw))
crates=[(-5.6,-5.4,8,2),(-4.9,-5.9,-14,1),(5.3,5.6,21,2),(6,4.9,-5,1),(-6.2,4.6,35,1),(5.8,-4.8,-30,1),(-2.6,2.9,12,1),(-10.4,-6,5,2),(10.6,6.5,-18,1),(4.5,-10.6,40,1)]
for x,z,a,n in crates:
    for i in range(n):instance('crate_0_6m',(x+i*.03,i*.60,z-i*.02),math.radians(a+i*17))
bpy.ops.mesh.primitive_plane_add(size=80,location=(0,0,-.012))
soil=bpy.data.materials.new('Dry soil');finish_material(soil,'dry_soil')
plane=bpy.context.object;plane.data.materials.append(soil)
for uv in plane.data.uv_layers.active.data:uv.uv*=80
# Reject with a conservative footprint around each plant, including overhangs.
r=random.Random(39271);placements=[];yard=[]
def clear(x,z,margin):
    return (math.hypot(x,z)>5+margin and
            not (abs(x)<2+margin and abs(z)>6-margin or abs(z)<2+margin and abs(x)>6-margin)
            and all(math.hypot(x-cx,z-cz)>.52+margin for cx,cz,_,_ in crates))
def plant(name,v,x,z,a,s):
    placements.append(dict(asset=name,variant=v,position=[x,0,z],rotation_y=a,scale=s))
    yard.append(instance(name+'_v'+str(v),(x,0,z),a,s))
for name,count,radius in [('grass',1000,.33),('dock',65,.32),('moss',100,.27),('litter',86,.42)]:
    accepted=0
    while accepted<count:
        x=r.uniform(-9.42,9.42);z=r.uniform(-9.42,9.42)
        if name in ('grass','moss'):
            if r.random()<.5:x=round(x/2)*2+r.uniform(-.022,.022)
            else:z=round(z/2)*2+r.uniform(-.022,.022)
        else:
            if r.random()<.5:x=math.copysign(r.uniform(8.9,9.38),x)
            else:z=math.copysign(r.uniform(8.9,9.38),z)
        # Denser in sheltered corners; preserve gaps between colonies.
        if r.random()>(.48+.32*math.sin(.9*x+.4*z)+.20*math.cos(1.4*z)):continue
        if clear(x,z,radius):
            plant(name,r.randrange(3),x,z,r.random()*math.tau,r.uniform(.70,1.0));accepted+=1
for side in range(4):
    for along in (-8.9,-8.22,-7.72,-5.48,-4.93,3.3,4.04,6.6,7.25,8.02):
        x,z,a=[(along,-9.865,0),(9.865,along,-math.pi/2),(along,9.865,math.pi),(-9.865,along,math.pi/2)][side]
        if clear(x,z,.65):plant('ivy',r.randrange(3),x,z,a,r.uniform(.88,1))
(OUT/'placement.json').write_text(json.dumps(placements,separators=(',',':'))+'\n')
world=bpy.data.worlds.new('Procedural sky');scene.world=world;world.use_nodes=True
nodes=world.node_tree.nodes;link=world.node_tree.links.new
coord=nodes.new('ShaderNodeTexCoord');sep=nodes.new('ShaderNodeSeparateXYZ');link(coord.outputs['Normal'],sep.inputs[0])
ramp=nodes.new('ShaderNodeValToRGB');ramp.color_ramp.elements[0].color=(.66,.66,.64,1);ramp.color_ramp.elements[1].color=(.36,.45,.58,1)
link(sep.outputs['Z'],ramp.inputs[0]);link(ramp.outputs[0],nodes['Background'].inputs[0])
bpy.ops.object.light_add(type='SUN');sun=bpy.context.object;sun.data.energy=2.2
bb=nodes.new('ShaderNodeBlackbody');bb.inputs[0].default_value=4800
sun.data.use_nodes=True;ln=sun.data.node_tree.nodes;temp=ln.new('ShaderNodeBlackbody');temp.inputs[0].default_value=4800
sun.data.node_tree.links.new(temp.outputs[0],ln.get('Emission').inputs[0]);sun.data.angle=math.radians(.53)
az=math.radians(-140);e=math.radians(25)
sun.rotation_euler=Vector(xyz((-math.sin(az)*math.cos(e),-math.sin(e),-math.cos(az)*math.cos(e)))).to_track_quat('-Z','Y').to_euler()
scene.render.engine='CYCLES';scene.cycles.device='CPU';scene.cycles.samples=16;scene.cycles.use_denoising=False
scene.view_settings.view_transform='AgX';scene.view_settings.exposure=0
scene.render.resolution_x=1600;scene.render.resolution_y=900;scene.render.resolution_percentage=100
scene.render.image_settings.file_format='JPEG';scene.render.image_settings.quality=89
bpy.ops.object.camera_add();cam=bpy.context.object;scene.camera=cam
cam.data.sensor_fit='HORIZONTAL';cam.data.angle=2*math.atan(math.tan(math.radians(35))*16/9)
def shot(name,pos,target):
    if '--' in sys.argv and name not in sys.argv[sys.argv.index('--')+1:]:
        return
    cam.location=xyz(pos);cam.rotation_euler=(Vector(xyz(target))-cam.location).to_track_quat('-Z','Y').to_euler()
    scene.render.filepath=str(renders/(name+'.jpg'));bpy.ops.render.render(write_still=True)
for name,pos,target in [('yard_gameplay',(0,3.2,6.5),(0,.8,-2)),('yard_corner',(-4,2,-5),(-9.5,.3,-9.5)),('yard_wall',(3,1.6,4),(9.5,.6,7))]:shot(name,pos,target)
for o in yard:o.hide_render=True
for name in ('grass','dock','moss','litter','ivy'):
    ivy=name=='ivy';pos=(-2.5,.55,6.3);target=(-3,.08,7.6)
    # Camera-right axis of the close-up projected onto the ground.
    items=[]
    for v in range(3):
        off=(v-1)*.45
        loc=(-6+(v-1)*2.1,0,-9.865) if ivy else (-3-.934*off,0,7.6-.359*off)
        items.append(instance(name+'_v'+str(v),loc))
    if ivy:
        # This is an isolated specimen station. A crate stack intersects the
        # specified five-metre camera sightline at this stretch of plain wall.
        for o in scene.objects:
            if o.type=='MESH' and o.data==meshes['crate_0_6m']:o.hide_render=True
    shot(name+'_close',(-6,1.3,-4.865) if ivy else pos,(-6,1.24,-9.865) if ivy else target)
    for o in items:o.hide_render=True
