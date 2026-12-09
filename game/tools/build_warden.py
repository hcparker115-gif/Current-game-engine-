"""Generate the portrait Warden's textured glTF in metres; origin at the soles."""
import io
import json
import math
import struct
from pathlib import Path

import numpy as np
from PIL import Image
from build_combatants import DEST, Figure, oval, plate, stroke

TAU = math.tau


def garment(f, material, profile, folds=0, sweep=(-math.pi, math.pi), hem=0):
    """Tailored shell; each cross-section is (height, half-width, half-depth, depth offset)."""
    rings = []
    angles = np.linspace(*sweep, 65)
    for row, (y,w,d,z) in enumerate(profile):
        wave = folds * (np.cos(9*angles+.65*y) + .43*np.sin(15*angles-2*y))
        radius = 1+wave
        heights = y + (hem*(np.cos(3*angles+.45)+.6*np.cos(7*angles)) if row==0 else 0)
        outer = np.stack([w*radius*np.sin(angles), np.zeros_like(angles)+heights,
                          z+d*radius*np.cos(angles)],axis=1)
        inner = outer.copy()
        inner[:,0] *= .97
        inner[:,2] = z+(inner[:,2]-z)*.97
        rings.append(np.concatenate([outer[::-1], inner]))
    f.rings(material,rings)


def band(f, mat, start, end, profile, sides=24):
    """Lathed section around a limb; dimensions follow the joint axis."""
    a,b=np.array(start),np.array(end)
    axis=b-a
    length=np.linalg.norm(axis)
    axis/=length
    u=np.cross(axis,[0,0,1])
    if np.linalg.norm(u)<.01:
        u=np.cross(axis,[1,0,0])
    u/=np.linalg.norm(u)
    v=np.cross(u,axis)
    angles=np.arange(sides)*TAU/sides
    f.rings(mat,[a+axis*(t*length)+w*np.outer(np.cos(angles),u)+d*np.outer(np.sin(angles),v)
                 for t,w,d in profile])


def harness(f):
    # The cuirass is a single forged volume: a sharp medial ridge and rolled armholes.
    rings=[]
    for y,w,d,back in [(1.003,.15,.119,.092),(1.031,.158,.126,.106),(1.115,.162,.143,.113),
                         (1.214,.197,.165,.13),(1.323,.228,.167,.139),(1.38,.225,.145,.127),
                         (1.433,.184,.117,.107),(1.459,.13,.094,.086)]:
        ring=[]
        for a in np.arange(64)*TAU/64:
            side=np.cos(a)
            front=max(0,-np.sin(a))
            # A subtle lance-rest ridge catches a continuous vertical highlight.
            z=(back if np.sin(a)>0 else d)*np.sin(a)-.020*front**11
            ring.append([w*side,y-.026*abs(side)**3*(y>1.32),z])
        rings.append(ring)
    f.rings("steel",rings)
    for i in range(4):
        y=.979+i*.041
        f.shell("steel",[(y,.184-i*.004,.136,0,0),(y+.006,.188-i*.004,.142,0,0),
                         (y+.024,.18-i*.004,.138,0,0),(y+.055,.165-i*.003,.126,0,0)],40)
    garment(f,"oxblood",[(.515,.260,.173,.020),(.72,.234,.159,.02),(.95,.192,.144,.012),
                        (1.038,.168,.12,.006)],.055,(-3.07,3.02),.034)
    # A stitched hem follows the same garment cross-section and terminates at the split.
    hem=[]
    for a in np.linspace(-3.07,3.02,150):
        radius=1+.055*(math.cos(9*a+.65*.515)+.43*math.sin(15*a-2*.515))
        hem.append([.261*radius*math.sin(a),.523+.034*(math.cos(3*a+.45)+.6*math.cos(7*a)),.020+.175*radius*math.cos(a)])
    stroke(f,"leather",hem,.0024)
    # Overlapping split front panel, dropping below the skirt and exposing the padded leggings.
    garment(f,"oxblood",[(.439,.254,.19,-.008),(.68,.245,.177,-.008),(.96,.19,.15,0)],
            .033,(2.68,3.64),.027)
    garment(f,"oxblood",[(.55,.275,.175,.085),(.91,.27,.17,.075),(1.32,.245,.15,.051),
                         (1.436,.253,.143,.031),(1.474,.132,.114,.005)],.066,(-1.56,1.32),.045)
    f.shell("leather",[(.955,.187,.147,0,0),(.965,.193,.154,0,0),(1.001,.184,.146,0,0)],48)
    stroke(f,"edge",[(-.030,.958,-.154),(-.032,.993,-.151),(.031,.996,-.151),
                     (.034,.958,-.155),(-.030,.958,-.154)],.005)
    f.link("edge",(0,.974,-.158),(.030,.977,-.155),.0025)
    f.shell("mail",[(1.426,.167,.131,0,0),(1.449,.136,.108,0,0),(1.481,.107,.098,0,0),
                    (1.534,.087,.083,0,-.006),(1.585,.084,.082,0,-.006)],48)
    f.shell("steel",[(1.424,.173,.132,0,.002),(1.437,.174,.135,0,.002),
                     (1.452,.144,.115,0,.002),(1.460,.130,.109,0,.002)],48)
    for s in (-1,1):
        oval(f,"padding",(s*.162,1.404,.006),(.086,.070,.089))
        for x,y,z in [(.166,1.415,-.081),(.201,1.365,-.087),(.161,1.043,-.079)]:
            oval(f,"edge",(s*x,y,z),(.005,.005,.004),10)
        stroke(f,"edge",[(s*.091,1.455,-.081),(s*.169,1.426,-.083),
                         (s*.203,1.391,-.097),(s*.215,1.349,-.101)],.0045)


def helm(f):
    # Visor and skull cap are separate: the eye opening is a continuous recessed band.
    f.shell("dark",[(1.549,.083,.082,0,-.012),(1.594,.101,.096,0,-.015),
                     (1.669,.108,.110,0,-.018),(1.716,.104,.107,0,-.012)],48)
    sections=[(1.537,.068,.073),(1.555,.087,.096),(1.595,.105,.119),(1.625,.112,.124),
              (1.64,.112,.124)]
    rings=[]
    for j,(y,w,d) in enumerate(sections):
        ring=[]
        for a in np.arange(56)*TAU/56:
            front=max(0,-np.sin(a))
            ring.append((w*np.cos(a),y+(.040 if j>=3 else .021)*(1-front),
                         -.011+d*np.sin(a)-.014*front**8))
        rings.append(ring)
    f.rings("steel",rings)
    rings=[]
    for y,w,d in [(1.673,.116,.139),(1.681,.121,.142),(1.697,.117,.135),
                  (1.726,.110,.122),(1.753,.09,.103),(1.778,.061,.081),(1.792,.021,.040),(1.794,.002,.004)]:
        rings.append([(w*math.cos(a),y+.020*(1-max(0,-math.sin(a)))*(1 if y<1.73 else .25),
                       -.009+d*math.sin(a)) for a in np.arange(56)*TAU/56])
    f.rings("steel",rings)
    plate(f,"edge",[(-.012,1.677),(.012,1.677),(.017,1.633),(.012,1.607),
                    (0,1.595),(-.013,1.607)],-.147,.017,.006)
    for s in (-1,1):
        for i in range(3):
            x=s*(.023+i*.018)
            z=-.147+i*.009
            stroke(f,"dark",[(x,1.596+i*.002,z),(x*.95,1.574+i*.002,z+.007)],.0032)
        oval(f,"edge",(s*.108,1.669,-.016),(.008,.010,.010),12)


def shield(f,hand):
    x,y,z=hand
    f.pivot("Shield",hand)
    radius=.320
    def surface(r):
        return z-.059-.073*(1-(r/radius)**2)
    def radial(r,a,offset=0):
        return [x+r*math.sin(a),y+r*math.cos(a),surface(r)-offset]
    # Full convex wooden core and edge band, visible from behind during a parry.
    rings=[]
    for r,off in [(.006,-.022),(.16,-.022),(.307,-.022),(.320,-.019),(.320,0),(.304,.002),
                  (.245,.002),(.17,.002),(.085,.002),(.004,.002)]:
        rings.append([radial(r,i*TAU/72,off) for i in range(72)][::-1])
    f.rings("oak",rings)
    for rr in (.312,.302):
        pts=[radial(rr,a,.005) for a in np.linspace(0,TAU,97)]
        stroke(f,"edge",pts,.009 if rr>.31 else .003)
    for i in range(8):
        a=i*TAU/8
        pts=[radial(r,a+da,.008) for r,da in [(.082,-.105),(.189,-.180),(.269,0),
                                              (.189,.180),(.082,.105),(.082,-.105)]]
        stroke(f,"steel",pts,.007)
    # Flush board joints follow the curvature behind the forged crest.
    for xx in (-.221,-.142,-.069,.011,.091,.171,.251):
        half=math.sqrt(.299**2-xx**2)
        pts=[[x+xx,y+t,surface(math.hypot(xx,t))-.0025] for t in np.linspace(-half,half,22)]
        stroke(f,"dark",pts,.0014)
    for i in range(24):
        oval(f,"edge",radial(.310,i*TAU/24,.009),(.006,.006,.005),8)
    oval(f,"steel",(x,y,surface(0)-.012),(.084,.084,.049),32)
    for rr in (.081,.093):
        stroke(f,"edge",[radial(rr,a,.011) for a in np.linspace(0,TAU,57)],.004)
    f.link("leather",(x,y-.092,z-.035),(x,y+.092,z-.035),.019)


def arm(f,s):
    top=np.array([s*.209,1.399,.001])
    elbow=np.array([s*.282,1.145,.016])
    hand=np.array([s*.286,1.013,-.143])
    f.pivot("Weapon",top) if s==1 else setattr(f,"part","Body")
    band(f,"padding",top,elbow,[(0,.067,.073),(.22,.087,.082),(.57,.069,.075),(1,.052,.054)])
    band(f,"mail",top,elbow,[(.59,.072,.074),(.66,.073,.075),(.91,.060,.063),(.99,.055,.054)])
    oval(f,"steel",top+[s*.003,.005,0],(.083,.071,.092),28)
    for j in range(3):
        q=.39-j*.093
        band(f,"steel",top,elbow,[(q-.30,.077,.079),(q-.23,.098,.103),(q-.05,.102,.108),
                                  (q,.106,.112),(q+.017,.099,.106)],32)
    oval(f,"steel",elbow,(.065,.060,.061))
    band(f,"leather",elbow,hand,[(.05,.054,.056),(.24,.059,.064),(.65,.048,.050),(1,.035,.037)])
    band(f,"steel",elbow,hand,[(.21,.060,.064),(.24,.062,.064),(.55,.052,.057),(.89,.038,.043)])
    for t in (.24,.67):
        band(f,"leather",elbow,hand,[(t,.063-.027*t,.066-.027*t),
                                     (t+.055,.063-.027*t,.066-.027*t)])
    band(f,"steel",elbow,hand,[(.82,.038,.044),(.87,.041,.046),(1.015,.046,.046)])
    oval(f,"leather",hand+[0,-.014,-.013],(.041,.051,.037))
    oval(f,"steel",hand+[s*.016,-.011,.004],(.035,.047,.032))
    for i in range(4):
        x=s*(i-1.5)*.016
        a=hand+[x,-.027,-.025]
        b=a+[0,-.039,-.012]
        c=b+[-s*.014,-.002,-.024]
        stroke(f,"padding",[a,b,c],.010)
        for start,end in [(a,b),(b,c)]:
            band(f,"steel",start,end,[(.05,.010,.011),(.30,.012,.012),(.90,.009,.010)],12)
    stroke(f,"steel",[hand+[-s*.031,-.001,-.021],hand+[-s*.044,-.024,-.046],
                      hand+[-s*.021,-.037,-.055]],.012,.009)
    if s==-1:
        shield(f,hand)
        return
    # The blade sits along the grasp, canted forward and down in the resting pose.
    grip=hand+[0,-.039,-.040]
    axis=np.array([.14,-.44,-.887]);axis/=np.linalg.norm(axis)
    wide=np.cross([0,1,0],axis);wide/=np.linalg.norm(wide)
    thin=np.cross(axis,wide)
    origin=grip+axis*.080
    band(f,"leather",grip-axis*.101,origin,[(0,.016,.021),(.12,.019,.022),(.85,.018,.021),(1,.016,.020)])
    oval(f,"steel",grip-axis*.123,(.029,.030,.030))
    for i in range(8):
        p=grip+axis*(-.089+.019*i)
        band(f,"dark",p,p+axis*.004,[(0,.018,.022),(1,.018,.022)],16)
    stroke(f,"steel",[origin-wide*.101+axis*.022,origin-wide*.060,origin,
                      origin+wide*.064,origin+wide*.103+axis*.022],.012,.009)
    f.rings("edge",[[origin+axis*t+wide*u*w+thin*v*d for u,v in [(1,0),(0,1),(-1,0),(0,-1)]][::-1]
                    for t,w,d in [(0,.026,.005),(.08,.026,.005),(.51,.020,.004),(.735,.012,.003),(.802,.0004,.0003)]])


def leg(f,s):
    hip=np.array([s*.094,.871,.005])
    knee=np.array([s*.127,.485,-.017])
    ankle=np.array([s*.134,.097,.015])
    f.pivot("LeftLeg" if s==-1 else "RightLeg",hip)
    band(f,"padding",hip,knee,[(0,.082,.092),(.26,.093,.096),(.64,.075,.079),(1,.063,.064)])
    oval(f,"steel",knee+[0,.003,-.034],(.080,.098,.055))
    band(f,"steel",knee,ankle,[(.12,.062,.066),(.24,.067,.069),(.42,.062,.074),
                              (.72,.044,.048),(.94,.039,.045)])
    for q in (.28,.77):
        band(f,"leather",knee,ankle,[(q,.072-.034*q,.081-.041*q),(q+.042,.072-.034*q,.081-.041*q)])
    f.shell("leather",[(.013,.061,.125,ankle[0],-.042),(.033,.066,.129,ankle[0],-.043),
                      (.059,.064,.124,ankle[0],-.041),(.092,.049,.075,ankle[0],-.010),
                      (.151,.042,.044,ankle[0],.014)],28)
    for i in range(4):
        oval(f,"steel",(ankle[0],.047+.011*i,-.123+.031*i),(.053+.003*i,.025+.004*i,.044),20)


def make():
    f=Figure()
    harness(f)
    helm(f)
    for s in (-1,1):
        leg(f,s)
        arm(f,s)
    write_glb(f)


def textures(name):
    """Periodic colour, micro-normal and ORM maps for the portable model."""
    size=256
    v,u=np.mgrid[:size,:size]/size
    rng=np.random.default_rng(142)
    noise=rng.normal(0,1,(size,size))
    if name=="mail":
        # Staggered rows of oval links with alternating over-under relief.
        x=u*6; y=v*8
        relief=np.zeros_like(u)
        for row in range(-1,10):
            dx=(x-(row%2)*.5+.5)%1-.5
            dy=y-row
            torus=np.sqrt((dx/.43)**2+(dy/.66)**2)
            relief=np.maximum(relief,np.sqrt(np.maximum(0,1-((torus-1)/.20)**2))*(.85+.15*np.sin(dy*4)))
        shade=.33+relief*.80
        rgb=[134,132,130]; rough=.53; metal=.95
    elif name in ("oxblood","padding"):
        twill=np.sin(TAU*(u*64+np.where((v*64).astype(int)%4<2,0,.45)))
        chevron=np.cos(TAU*(v*28+np.abs((u*8)%1-.5)*3))
        relief=.28*twill+.22*np.sin(TAU*v*64)+.32*chevron
        rgb=[128,54,44] if name=="oxblood" else [52,56,64]
        shade=1+.13*relief+.025*noise; rough=.92; metal=0
    elif name=="oak":
        phase=TAU*(u*7+.24*np.sin(TAU*v)+.1*np.sin(TAU*(u*3+v)))
        relief=.55*np.sin(phase)+.23*np.sin(phase*5)+.1*np.sin(phase*11)
        rgb=[140,96,63]; shade=1+.22*relief+.025*noise;rough=.79;metal=0
    else:
        brushed=name in ("steel","edge","dark")
        relief=.2*np.sin(TAU*(v*45+.15*np.sin(TAU*u)))+.16*noise
        rgb={"steel":[160,161,163],"edge":[183,182,180],"dark":[51,48,45],"leather":[87,58,42]}[name]
        shade=1+(.03 if brushed else .11)*relief
        rough={"steel":.37,"edge":.29,"dark":.67,"leather":.68}[name]
        metal=.92 if brushed else 0
    base=np.clip(shade[:,:,None]*np.array(rgb),0,255)
    dx=(np.roll(relief,-1,1)-np.roll(relief,1,1))
    dy=(np.roll(relief,-1,0)-np.roll(relief,1,0))
    gain={"mail":1.12,"steel":.021,"edge":.015,"dark":.032,"leather":.14}.get(name,.32)
    normal=np.stack([-gain*dx,gain*dy,np.ones_like(u)],axis=2)
    normal/=np.linalg.norm(normal,axis=2)[:,:,None]
    orm=np.stack([np.ones_like(u),np.clip(rough+(.009 if name in ("steel","edge") else .032)*noise,0,1),np.full_like(u,metal)],axis=2)
    return [base,(normal*.5+.5)*255,orm*255]


def write_glb(f):
    blob=bytearray()
    doc={"asset":{"version":"2.0","generator":"Ashen Court portrait warden"},"scene":0,
         "scenes":[{"nodes":[]}],**{k:[] for k in ("nodes","meshes","materials","textures","images","bufferViews","accessors")}}
    def view(data):
        blob.extend(bytes(-len(blob)%4))
        idx=len(doc["bufferViews"])
        doc["bufferViews"].append({"buffer":0,"byteOffset":len(blob),"byteLength":len(data)})
        blob.extend(data)
        return idx
    def acc(values,kind):
        indexed=kind=="SCALAR"
        arr=np.asarray(values,dtype="<u4" if indexed else "<f4")
        record={"bufferView":view(arr.tobytes()),"componentType":5125 if indexed else 5126,
                "type":kind,"count":len(arr)}
        if kind=="VEC3":
            record.update(min=arr.min(0).tolist(),max=arr.max(0).tolist())
        doc["accessors"].append(record)
        return len(doc["accessors"])-1
    slots=list(dict.fromkeys(mat for parts in f.groups.values() for mat in parts))
    for mat in slots:
        ids=[]
        for pixels in textures(mat):
            stream=io.BytesIO()
            Image.fromarray(np.uint8(np.clip(pixels,0,255))).save(stream,format="PNG")
            i=len(doc["images"])
            doc["images"].append({"bufferView":view(stream.getvalue()),"mimeType":"image/png","name":mat+str(len(ids))})
            doc["textures"].append({"source":i})
            ids.append(i)
        doc["materials"].append({"name":mat,"pbrMetallicRoughness":{"baseColorTexture":{"index":ids[0]},
                "metallicRoughnessTexture":{"index":ids[2]}},"normalTexture":{"index":ids[1]},
                "doubleSided":mat in ("oxblood","padding")})
    for part, batch in f.groups.items():
        primitives=[]
        for mat,pieces in batch.items():
            vertices=[]; normals=[]; uv=[]; indices=[]; offset=0
            tile={"mail":.063,"oxblood":.18,"padding":.16,"oak":.32}.get(mat,.22)
            for piece in pieces:
                points,inv=np.unique(piece.reshape(-1,3),axis=0,return_inverse=True)
                tris=inv.reshape(-1,3)
                face=np.cross(piece[:,1]-piece[:,0],piece[:,2]-piece[:,0])
                smooth=np.zeros_like(points)
                np.add.at(smooth,tris.ravel(),np.repeat(face,3,axis=0))
                norm=np.linalg.norm(smooth,axis=1)
                smooth/=np.maximum(norm[:,None],1e-10)
                smooth[norm<1e-10]=[0,1,0]
                # Box-project by face, splitting UV seams while preserving shading normals.
                axes=np.argmax(abs(face),axis=1)
                keys,remap=np.unique(np.stack([tris.ravel(),np.repeat(axes,3)],1),axis=0,return_inverse=True)
                idx,axis=keys.T
                pos=points[idx]
                world=pos+f.origins[part]
                uv.append(np.stack([np.where(axis==0,world[:,2],world[:,0]),
                                    -np.where(axis==1,world[:,2],world[:,1])],1)/tile)
                vertices.append(pos); normals.append(smooth[idx]); indices.append(remap+offset);offset+=len(idx)
            primitives.append({"attributes":{"POSITION":acc(np.concatenate(vertices),"VEC3"),
                            "NORMAL":acc(np.concatenate(normals),"VEC3"),"TEXCOORD_0":acc(np.concatenate(uv),"VEC2")},
                            "indices":acc(np.concatenate(indices),"SCALAR"),"material":slots.index(mat)})
        i=len(doc["nodes"])
        doc["scenes"][0]["nodes"].append(i)
        doc["nodes"].append({"name":part,"mesh":i,"translation":f.origins[part].tolist()})
        doc["meshes"].append({"name":part,"primitives":primitives})
    blob.extend(bytes(-len(blob)%4))
    doc["buffers"]=[{"byteLength":len(blob)}]
    header=json.dumps(doc,separators=(",",":")).encode()
    header+=b" "*(-len(header)%4)
    (DEST/"hero.glb").write_bytes(struct.pack("<4sII",b"glTF",2,28+len(header)+len(blob))
        +struct.pack("<I4s",len(header),b"JSON")+header+struct.pack("<I4s",len(blob),b"BIN\0")+blob)


if __name__=="__main__":
    make()
