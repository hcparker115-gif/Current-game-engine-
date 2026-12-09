# SPDX-License-Identifier: GPL-3.0-or-later
"""Independent REQUEST-004 meshes. blender -b -P plants_blender.py"""
import bpy, math, random, json, struct
from mathutils import Vector
from pathlib import Path
from math import sin, cos, pi

OUT=Path(__file__).resolve().parent
TAU=2*pi
bpy.ops.wm.read_factory_settings(use_empty=True)
mat=bpy.data.materials.new("Leaf pigment and wind")
mat.use_nodes=True
vc=mat.node_tree.nodes.new("ShaderNodeVertexColor");vc.layer_name="Pigment"
bs=mat.node_tree.nodes.get("Principled BSDF")
mat.node_tree.links.new(vc.outputs["Color"],bs.inputs["Base Color"])
mat.node_tree.links.new(vc.outputs["Alpha"],bs.inputs["Alpha"])
bs.inputs["Roughness"].default_value=.86
mat.use_backface_culling=False

class Plant:
    def __init__(self,seed):
        self.r=random.Random(seed);self.vertices=[];self.colors=[];self.faces=[]
    def point(self,p,c,w=0):
        self.vertices.append(tuple(p));self.colors.append((*c,w));return len(self.vertices)-1
    def shade(self,c,f):
        return tuple(min(1,max(0,k*f)) for k in c)
    def ribbon(self,rows,c,flex):
        last=None
        for i,(left,mid,right) in enumerate(rows):
            t=i/(len(rows)-1)
            row=[self.point(p,self.shade(c,k*(.62+.38*t)),flex*t*t) for p,k in zip((left,mid,right),(.78,1.14,.96))]
            if last:
                for j in (0,1):self.faces.extend([(last[j],row[j],last[j+1]),(last[j+1],row[j],row[j+1])])
            last=row
    def stem(self,path,r,c):
        last=None
        for i,p in enumerate(path):
            t=i/(len(path)-1)
            row=[self.point(p+Vector((cos(j*TAU/4),0,sin(j*TAU/4)))*r*(1-.75*t),c,.14*t) for j in range(4)]
            if last:
                for j in range(4):self.faces.append((last[j],last[(j+1)%4],row[(j+1)%4],row[j]))
            last=row
    def object(self,name):
        m=bpy.data.meshes.new(name);m.from_pydata([(x,-z,y) for x,y,z in self.vertices],[],self.faces);m.update()
        a=m.color_attributes.new(name="Pigment",type='FLOAT_COLOR',domain='POINT')
        for v,c in zip(a.data,self.colors):v.color=c
        m.materials.append(mat);o=bpy.data.objects.new(name,m);bpy.context.collection.objects.link(o);return o

def dirs(a):
    return Vector((cos(a),0,sin(a))),Vector((-sin(a),0,cos(a)))
UP=Vector((0,1,0))
def grass(p,v):
    r=p.r
    for i in range([17,20,21][v]):
        d,s=dirs(i*2.4+r.uniform(-.3,.3));root=d*r.uniform(0,.034)
        length=r.uniform(.10,.29)*(1+.13*v);bend=r.uniform(.035,.165);width=r.uniform(.0028,.006)
        pigment=r.choice([(.19,.18,.060),(.25,.218,.087),(.13,.146,.044),(.34,.261,.116)])
        rows=[]
        for t in (0,.34,.70,1):
            center=root+d*(bend*t*t)+UP*(length*(t-.33*t*t*t))
            w=width*(1-.995*t**1.7)
            rows.append((center-s*w,center+d*w*.40,center+s*w))
        p.ribbon(rows,pigment,1)

def dock(p,v):
    r=p.r
    for i in range(8):
        d,s=dirs(i*2.40+r.uniform(-.2,.2))
        length=r.uniform(.115,.255)*(1+.12*v);height=r.uniform(.060,.146);w=length*r.uniform(.17,.24)
        rows=[]
        for t,shape in [(0,.04),(.16,.09),(.32,.78),(.54,1),(.72,.72),(.88,.39),(1,.012)]:
            mid=d*length*t+UP*(height*sin(t*pi*.8)+.006*t)
            curl=UP*w*shape*.23
            rows.append((mid-s*w*shape+curl*(1+sin(t*12)),mid,mid+s*w*shape+curl*(1+cos(t*10))))
        p.ribbon(rows,r.choice([(.094,.130,.039),(.125,.145,.047),(.156,.152,.054),(.19,.149,.045)]),.76)

def moss(p,v):
    r=p.r
    for i in range([12,14,15][v]):
        a=i*2.4;rad=.034*math.sqrt(i)
        x=rad*cos(a)*1.4;z=rad*sin(a)*.80
        w=r.uniform(.035,.069);h=r.uniform(.016,.043)
        c=r.choice([(.081,.098,.026),(.112,.123,.033),(.132,.133,.046)])
        top=p.point((x,h,z),p.shade(c,1.35))
        rings=[]
        for scale,y,f in [(1,.001,.49),(.75,h*.75,1.02)]:
            rings.append([p.point((x+w*scale*cos(t),y*r.uniform(.85,1.15),z+w*scale*.78*sin(t)),p.shade(c,f*r.uniform(.86,1.17))) for t in [k*TAU/7 for k in range(7)]])
        for j in range(7):
            k=(j+1)%7;a,b=rings
            p.faces.extend([(a[j],b[j],a[k]),(a[k],b[j],b[k]),(b[j],top,b[k])])
        # A pair of sporophytes on the damp side of the cushion.
        for k in range(2):
            dx=r.uniform(-.018,.018)
            a=p.point((x+dx-.0016,h*.7,z),c);b=p.point((x+dx+.0016,h*.7,z),c)
            tip=p.point((x+dx+.003,h+.014,z+.002),(.19,.145,.051),.18)
            p.faces.append((a,tip,b))

def ivy(p,v):
    r=p.r;h=[1.18,1.86,2.57][v]
    def main(t):return Vector(((.19*sin(t*8+v)+.10*sin(t*14))*t,h*t,.010+.003*t))
    p.stem([main(j/22) for j in range(23)],.010,(.115,.08,.042))
    for i in range(11+v*2):
        t=.105+i*(.83/(10+v*2))+r.uniform(-.022,.022);sgn=r.choice((-1,1)) if i%3==0 else (-1)**i;start=main(t)
        span=r.uniform(.16,.47)*(.75+.25*sin(4*t+v)); rise=r.uniform(-.075,.34)
        path=[start+Vector((sgn*span*k/7,rise*k/7+.090*sin(k*pi/7),.007*k/7)) for k in range(8)]
        p.stem(path,.0048,(.119,.098,.045))
        for j in range(1,8):
            root=path[j];l=r.uniform(.075,.143)*(1-.30*t);sg=(-1)**j
            tilt=.34*sgn+sg*r.uniform(.42,1.42);d=Vector((sin(tilt),-cos(tilt),0));s=Vector((cos(tilt),sin(tilt),0))
            root=root+d*.013
            c=r.choice([(.072,.106,.045),(.091,.132,.050),(.134,.146,.061),(.151,.125,.058)])
            edge=[(-.09,.03),(-.52,-.08),(-.43,.17),(-.73,.26),(-.30,.44),(-.25,.37),(0,1),(.24,.39),(.31,.47),(.72,.27),(.43,.17),(.51,-.08),(.09,.03)]
            mid=p.point(root+d*l*.30+Vector((0,0,.013)),p.shade(c,1.42),.21)
            ring=[p.point(root+(s*x+d*y)*l+Vector((0,0,.006+.006*y)),p.shade(c,.78+.20*y),.38+.48*max(0,y)) for x,y in edge]
            for k in range(len(edge)):p.faces.append((mid,ring[k],ring[(k+1)%len(edge)]))

def litter(p,v):
    r=p.r
    for i in range(9+v*2):
        d,s=dirs(r.random()*TAU);a=r.random()*TAU;dist=r.uniform(0,.22)
        root=Vector((cos(a)*dist, .0015+i*.0006,sin(a)*dist*.68))
        L=r.uniform(.069,.138);W=L*.29
        rows=[]
        for t,kw in [(0,.025),(.12,.11),(.22,.55),(.33,.34),(.45,.90),(.54,.48),(.67,1),(.74,.50),(.85,.64),(1,.01)]:
            mid=root+d*L*t+UP*(.006*sin(pi*t))
            e=UP*(.011*t*t+.004*(1+sin(i+t*8)))
            rows.append((mid-s*W*kw+e,mid,mid+s*W*kw+e*.60))
        p.ribbon(rows,r.choice([(.24,.14,.053),(.18,.102,.04),(.307,.206,.085),(.19,.165,.075)]),.06)

species=[grass,dock,moss,ivy,litter]
library={};stats={}
for index,func in enumerate(species):
    name=func.__name__;folder=OUT/name;folder.mkdir(exist_ok=True)
    bpy.ops.object.select_all(action='DESELECT')
    for v in range(3):
        p=Plant(4179+v+index*101);func(p,v);o=p.object(f"{name}_v{v}");o.select_set(True)
        library[name,v]=o; o.data.calc_loop_triangles();stats[o.name]=len(o.data.loop_triangles)
    bpy.ops.export_scene.gltf(filepath=str(folder/(name+'.glb')),use_selection=True,export_yup=True,
                             export_attributes=True,export_vertex_color='ACTIVE',export_all_vertex_colors=True)
    # Blender otherwise drops the fourth channel. Keep the weight but mark the
    # glTF surface opaque: the engine consumes vertex alpha as motion data.
    file=folder/(name+'.glb')
    data=file.read_bytes()
    n=struct.unpack_from("<I",data,12)[0]
    doc=json.loads(data[20:20+n])
    for material in doc["materials"]:
        material.pop("alphaMode",None)
        material.pop("alphaCutoff",None)
    for mesh in doc["meshes"]:
        attr=mesh["primitives"][0]["attributes"]["COLOR_0"]
        assert doc["accessors"][attr]["type"]=="VEC4"
    header=json.dumps(doc,separators=(",",":")).encode()
    header+=b" "*(-len(header)%4)
    tail=data[20+n:]
    file.write_bytes(struct.pack("<4sII",b"glTF",2,20+len(header)+len(tail))+
                     struct.pack("<I4s",len(header),b"JSON")+header+tail)
(OUT/'triangles.json').write_text(json.dumps(stats,indent=2)+'\n')
