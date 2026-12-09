"""Build Ashen Court's four articulated glTF costumes. Coordinates are metres, Y up, facing -Z."""
import json
import math
import struct
from collections import defaultdict
from pathlib import Path

import numpy as np

DEST = Path(__file__).resolve().parents[1] / "content/combatants"
# Preview colours. The game binds these slots to its approved triplanar materials.
PALETTE = {"iron": "737778", "steel": "adb3b1", "cloth": "743e34", "lining": "343c48",
           "oak": "725139", "bone": "c0ae8b", "earth": "766b53", "shadow": "3c3832"}


class Figure:
    def __init__(self):
        self.groups = defaultdict(lambda: defaultdict(list))
        self.origins = {"Body": np.zeros(3)}
        self.part = "Body"

    def pivot(self, name, position):
        self.part = name
        self.origins[name] = np.array(position)

    def rings(self, mat, rings):
        """Join closed contours and cap the ends. Contours wind around the Y axis."""
        n = len(rings[0])
        points = np.reshape(rings, (-1, 3)) - self.origins[self.part]
        faces = []
        for row in range(len(rings) - 1):
            for i in range(n):
                a = row*n + i
                b = row*n + (i+1) % n
                faces.extend([(a, a+n, b), (b, a+n, b+n)])
        end = len(points)-n
        for i in range(1, n-1):
            faces.extend([(0, i, i+1), (end, end+i+1, end+i)])
        self.groups[self.part][mat].append(points[np.array(faces)])

    def shell(self, mat, rows, sides=14, pleat=0):
        """Each row gives height, half width/depth and horizontal centre."""
        rings = []
        for y, w, d, x, z in rows:
            ring = []
            for i in range(sides):
                a = (i + .5)*math.tau/sides
                k = 1 + pleat * (-1)**i
                ring.append([x+w*math.cos(a)*k, y, z+d*math.sin(a)*k])
            rings.append(ring)
        self.rings(mat, rings)

    def link(self, mat, a, b, r, tip=None, sides=9):
        """Tapered, bevelled segment following the joint axis."""
        a, b = np.array(a), np.array(b)
        axis = b-a
        unit = axis / np.linalg.norm(axis)
        ref = [0, 0, 1] if abs(unit[2]) < .85 else [1, 0, 0]
        u = np.cross(unit, ref)
        u /= np.linalg.norm(u)
        v = np.cross(u, unit)
        tip = r if tip is None else tip
        rings = []
        for t, radius in [(0, r*.67), (.12, r), (.82, tip), (1, tip*.65)]:
            rings.append([a+t*axis + radius*(u*math.cos(i*math.tau/sides)+v*math.sin(i*math.tau/sides))
                          for i in range(sides)])
        self.rings(mat, rings)

    def export(self, name):
        blob = bytearray()
        doc = {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": []}],
               "nodes": [], "meshes": [], "bufferViews": [], "accessors": [], "materials": []}
        for slot, color in PALETTE.items():
            rgb = [(int(color[i:i+2], 16)/255)**2.2 for i in (0, 2, 4)]
            doc["materials"].append({"name": slot, "pbrMetallicRoughness":
                {"baseColorFactor": rgb+[1], "metallicFactor": .68 if slot in ("iron","steel") else 0,
                 "roughnessFactor": .42 if slot in ("iron","steel") else .86}})

        def accessor(values, bounds=False):
            values = np.asarray(values, dtype="<f4")
            data = values.tobytes()
            index = len(doc["accessors"])
            doc["bufferViews"].append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data)})
            blob.extend(data)
            record = {"bufferView": index, "componentType": 5126, "count": len(values), "type": "VEC3"}
            if bounds:
                record.update(min=values.min(axis=0).tolist(), max=values.max(axis=0).tolist())
            doc["accessors"].append(record)
            return index

        def indices(values):
            values = np.asarray(values, dtype="<u2")
            index = len(doc["accessors"])
            data = values.tobytes()
            doc["bufferViews"].append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data)})
            blob.extend(data)
            blob.extend(bytes(-len(blob) % 4))
            doc["accessors"].append({"bufferView": index, "componentType": 5123,
                                     "count": len(values), "type": "SCALAR"})
            return index

        for part, batches in self.groups.items():
            primitives = []
            for mat, pieces in batches.items():
                # Average normals within each sculpted piece. Separate pieces retain their seams.
                positions, normals, faces = [], [], []
                offset = 0
                for piece in pieces:
                    points, inverse = np.unique(piece.reshape(-1,3), axis=0, return_inverse=True)
                    tris = inverse.reshape(-1,3)
                    directions = np.cross(piece[:,1]-piece[:,0], piece[:,2]-piece[:,0])
                    n = np.zeros_like(points)
                    np.add.at(n, tris.ravel(), np.repeat(directions,3,axis=0))
                    n /= np.maximum(np.linalg.norm(n,axis=1,keepdims=True),1e-12)
                    positions.extend(points)
                    normals.extend(n)
                    faces.extend(tris.ravel()+offset)
                    offset += len(points)
                if offset > 65536:
                    raise ValueError(f"{part}/{mat} exceeds 16-bit index capacity")
                primitives.append({"attributes": {"POSITION": accessor(positions, True),
                                                   "NORMAL": accessor(normals)},
                                   "indices": indices(faces), "material": list(PALETTE).index(mat)})
            idx = len(doc["nodes"])
            doc["nodes"].append({"name": part, "mesh": idx, "translation": self.origins[part].tolist()})
            doc["scenes"][0]["nodes"].append(idx)
            doc["meshes"].append({"name": part, "primitives": primitives})
        doc["buffers"] = [{"byteLength": len(blob)}]
        header = json.dumps(doc, separators=(",", ":")).encode()
        header += b" " * (-len(header)%4)
        (DEST / (name+".glb")).write_bytes(struct.pack("<4sII", b"glTF",2,28+len(header)+len(blob))
            + struct.pack("<I4s",len(header),b"JSON")+header+struct.pack("<I4s",len(blob),b"BIN\0")+blob)



def oval(f, mat, center, size, sides=18):
    """Rounded masses with a true longitudinal profile, in local anatomical axes."""
    x,y,z = center
    w,h,d = size
    rows = [(y+h*math.sin(t), w*math.cos(t), d*math.cos(t), x,z)
            for t in np.linspace(-1.52,1.52,11)]
    f.shell(mat,rows,sides)


def plate(f, mat, outline, z, depth, ridge=0):
    """Embossed, bevel-edged plate with its front toward the camera (-Z)."""
    xy = np.array(outline)
    mid = xy.mean(axis=0)
    # From back to front the profile must wind anticlockwise in XY.
    if np.sum(xy[:,0]*np.roll(xy[:,1],-1)-np.roll(xy[:,0],-1)*xy[:,1]) < 0:
        xy = xy[::-1]
    rings=[]
    for scale,offset in [(0.96,depth),(1,depth*.6),(.95,0),(.58,-ridge*.75),(.12,-ridge)]:
        points = mid + (xy-mid)*scale
        rings.append(np.column_stack([points, np.full(len(xy),z+offset)]))
    f.rings(mat,rings)


def stroke(f, mat, pts, radius, end=None):
    """Continuous tapered bent section with a shared ring at each bend."""
    pts=np.array(pts,float)
    rings=[]
    for i, p in enumerate(pts):
        tangent=pts[min(i+1,len(pts)-1)]-pts[max(0,i-1)]
        tangent /= np.linalg.norm(tangent)
        ref=[0,0,1] if abs(tangent[2])<.92 else [0,1,0]
        u=np.cross(tangent,ref)
        u/=np.linalg.norm(u)
        v=np.cross(u,tangent)
        r=radius+((end if end is not None else radius)-radius)*i/(len(pts)-1)
        rings.append([p+r*(u*math.cos(a)+v*math.sin(a)) for a in np.arange(10)*math.tau/10])
    f.rings(mat,rings)


def mantle(f, mat, rows, start, end, rag):
    """Heavy draped cloth with open fronts, irregular hems and thickness on both sides."""
    sections=39
    rings=[]
    for y,w,d,z in rows:
        front=[]
        back=[]
        for i,a in enumerate(np.linspace(start,end,sections)):
            folds=.045*math.sin(9*a+.4)+.025*math.cos(5*a)
            sag=rag*(.48+.29*math.cos(11*a)+.20*math.sin(17*a)) if not rings else 0
            x=w*math.sin(a)*(1+folds)
            dz=d*math.cos(a)*(1+folds)
            front.append([x,y-sag,z+dz])
            back.append([x*.94,y-sag+.003,z+dz*.94])
        rings.append(front+back[::-1])
    # The outer arc starts on the wearer's left and sweeps across the back.
    f.rings(mat,[list(reversed(r)) for r in rings])


def dress(f, kind, h, w, lean):
    f.part="Body"
    hero=kind=="hero"
    skeleton=kind=="skeleton"
    ghoul=kind=="ghoul"
    brute=kind=="brute"
    shoulder=h*.80
    hy=h*(.89 if ghoul else .92)
    hz=lean-(.09 if ghoul else .018)
    if hero:
        # Breastplate with a medial ridge and overlapping waist lames.
        plate(f,"iron",[(-.20,1.40),(-.12,1.48),(.12,1.48),(.20,1.40),
                        (.165,1.22),(0,1.105),(-.165,1.22)],-.144,.06,.071)
        for i in range(3):
            y=1.08+i*.045
            plate(f,"steel" if i==0 else "iron",[(-.18,y+.047),(0,y+.004),(.18,y+.047),
                    (.168,y+.008),(0,y-.051),(-.168,y+.008)],-.147,.053,.029)
        mantle(f,"cloth",[(.64,.256,.16,.091),(.94,.254,.173,.05),(1.34,.25,.16,.055),
                         (1.46,.285,.17,.016),(1.51,.135,.117,0)],-1.75,1.16,.125)
        # Shield is a door of the court in miniature: lancets, boss and perimeter rivets.
        f.part="Shield"
        x,y,z=f.origins["Shield"]
        for i in range(8):
            a=i*math.tau/8
            def radial(radius,offset):
                return (x+radius*math.sin(a)+offset*math.cos(a),
                        y+radius*math.cos(a)-offset*math.sin(a),z-.122)
            stroke(f,"iron",[radial(.094,-.019),radial(.172,-.041),radial(.240,0),
                             radial(.172,.041),radial(.094,.019)],.008)
            for shift in (0,.5):
                b=a+shift*math.tau/8
                oval(f,"steel",(x+.277*math.sin(b),y+.277*math.cos(b),z-.102),(.009,.009,.009),10)
        f.part="Body"
        plate(f,"iron",[(-.109,hy+.006),(-.034,hy-.014),(0,hy-.020),(.105,hy+.006),
                        (.086,hy-.083),(0,hy-.130),(-.086,hy-.083)],hz-.111,.042,.046)
        for s in (-1,1):
            for i in range(3):
                x=s*(.030+i*.019)
                stroke(f,"shadow",[(x,hy-.046,hz-.154+i*.009),(x,hy-.072,hz-.148+i*.009)],.004)
        # A pointed surcoat panel and raised stitched seam continue the shield motif.
        plate(f,"cloth",[(-.092,1.045),(.091,1.045),(.101,.711),(.038,.618),
                (-.075,.670)],-.196,.045,.009)
        stroke(f,"oak",[(-.081,.99,-.202),(-.074,.691,-.205),(.037,.632,-.202),
               (.088,.718,-.202)],.005)
        # The shoulder gorget frames the helmet when viewed from the gameplay camera.
        f.shell("steel",[(1.45,.174,.15,0,0),(1.49,.156,.137,0,0),(1.545,.117,.11,0,0)],24)
    if skeleton:
        # Individual vertebrae, a projecting sternum and suspended burial shreds.
        for k in range(10):
            y=.984+k*.045
            oval(f,"bone",(0,y,.038),(.048,.020,.047),12)
        plate(f,"bone",[(-.030,1.44),(.028,1.44),(.022,1.28),(0,1.19),(-.020,1.27)],-.109,.027,.012)
        mantle(f,"lining",[(.68,.155,.105,.015),(.90,.159,.12,.005),(.99,.122,.095,0)],
               -.97,2.90,.20)
        mantle(f,"cloth",[(1.26,.213,.135,.002),(1.42,.236,.137,.008),(1.49,.122,.09,.005)],
               -.9,2.7,.092)
    if skeleton or ghoul:
        # Eye sockets are large recessed dark masses under an orbital arch.
        for s in (-1,1):
            x=.053*s
            oval(f,"shadow",(x,hy+.012,hz-.113),(.040,.034,.017))
            stroke(f,"bone" if skeleton else "earth",[(s*.011,hy+.033,hz-.135),
                (s*.048,hy+.055,hz-.133),(s*.088,hy+.043,hz-.108),(s*.101,hy+.005,hz-.092)],.015,.010)
            oval(f,"bone" if skeleton else "earth",(s*.083,hy-.028,hz-.092),(.029,.023,.036))
        oval(f,"shadow",(0,hy-.065,hz-.110),(.073,.031,.020))
        for s in (-1,1):
            for i in range(3):
                x=s*(.012+i*.016)
                f.link("bone",(x,hy-.048,hz-.132+i*.004),(x,hy-.067-.008*(i==2),hz-.129+i*.004),.008,.004)
        stroke(f,"bone" if skeleton else "earth",[(-.080,hy-.042,hz-.063),(-.064,hy-.095,hz-.098),
                (0,hy-.110,hz-.111),(.064,hy-.095,hz-.098),(.080,hy-.042,hz-.063)],.016)
    if ghoul:
        # Hood wraps the skull around an open aperture; the ragged burial shroud falls unevenly.
        mantle(f,"lining",[(1.03,.232,.164,lean+.04),(1.22,.258,.19,lean+.05),
            (1.29,.188,.155,hz+.038),(1.36,.15,.145,hz+.018),(1.427,.141,.149,hz+.012),
            (1.472,.096,.121,hz+.028),(1.496,.035,.071,hz+.049)],-2.42,2.42,.19)
        mantle(f,"shadow",[(.70,.187,.118,.02),(.91,.153,.13,lean*.4),(1.09,.197,.152,lean*.64)],
               -2.40,1.47,.12)
        for s in (-1,1):
            for i in range(4):
                y=.907+i*.055
                stroke(f,"earth",[(s*.16,y+.061,lean*.58),(s*.153,y+.06,lean-.09),
                       (s*.073,y+.018,lean-.132)],.025,.012)
    if brute:
        # A walking funerary monument: stacked stone collar, inscribed breast slab, trailing pall.
        mantle(f,"cloth",[(.81,.424,.273,.042),(1.18,.40,.264,.02),(1.65,.408,.238,lean+.04),
                         (1.90,.451,.279,lean),(1.97,.251,.195,lean)],-1.80,1.32,.25)
        for i in range(3):
            y=1.48+i*.13
            plate(f,"bone",[(-.28,y+.120),(.28,y+.120),(.32,y+.05),(.248,y-.012),(0,y-.092),
                            (-.248,y-.012),(-.32,y+.05)],lean-.294-i*.016,.10,.048)
        for s in (-1,1):
            stroke(f,"shadow",[(s*.095,1.925,-.414),(s*.152,1.842,-.428),(s*.12,1.809,-.429),
                    (s*.188,1.746,-.421)],.009,.004)
        plate(f,"iron",[(-.133,hy+.016),(.125,hy+.016),(.131,hy-.071),
                (.057,hy-.142),(-.038,hy-.137),(-.127,hy-.085)],hz-.142,.055,.034)
        for i in range(5):
            x=(i-2)*.031
            stroke(f,"shadow",[(x,hy-.036,hz-.179),(x*.88,hy-.090,hz-.171)],.008)
    for sign in (-1,1):
        x=sign*w*.60*1.14
        y=h*.265
        z=-.095 if ghoul else -.03
        f.part="LeftLeg" if sign==-1 else "RightLeg"
        if hero or brute:
            size=.084 if hero else .145
            plate(f,"iron" if hero else "bone",[(x-size,y+.018),(x,y+size*1.27),(x+size,y+.018),
                (x+.75*size,y-.06),(x,y-size*1.55),(x-.75*size,y-.06)],z-size*.69,.043,.029)
            for k in (0,1):
                yy=h*(.135+.068*k)
                f.shell("oak",[(yy,size*.79,size*.85,x,.005),(yy+.025,size*.83,size*.89,x,.005)],16)
        elif ghoul:
            for i in range(3):
                xx=x+(i-1)*.031
                stroke(f,"bone",[(xx,.06,-.03),(xx,.045,-.102),(xx+(i-1)*.018,.014,-.155)],.016,.003)
        f.part="Body" if sign==-1 else "Weapon"
        r=w*(.16 if skeleton else .37)
        xx=sign*w
        if hero or brute or (skeleton and sign==1):
            size=.116 if hero else .188 if brute else .081
            for j in range(3):
                cy=shoulder-.059+j*.040
                f.shell("iron" if hero or skeleton else "bone",[
                    (cy-.036,size*1.16,size*1.32,xx,lean),(cy-.024,size*1.20,size*1.34,xx,lean),
                    (cy+.027,size*.98,size*1.12,xx,lean),(cy+.060,size*.51,size*.78,xx,lean)],20)
        # Forearm wrappings follow the taper, perpendicular to the ulnar axis.
        elbow=np.array((sign*w*1.30,shoulder-h*.145,lean+.014))
        hand=np.array((sign*w*1.32,shoulder-h*(.335 if ghoul else .18),lean-(.29 if ghoul else .17)))
        forearm=hand-elbow
        for t in (.22,.42,.68):
            f.link("cloth" if ghoul or skeleton else "oak",elbow+forearm*t,
                   elbow+forearm*(t+.085),r*(.86-.2*t),sides=14)
        if not ghoul:
            for i in range(4):
                dx=sign*(i-1.5)*(.014 if not brute else .025)
                a=hand+[dx,-.020,-.028]
                stroke(f, "oak" if hero else "bone" if skeleton else "earth",
                       [a,a+[0,-.045,-.005],a+[-sign*.009,-.054,-.032]],
                       .010 if not brute else .017)
            stroke(f, "oak" if hero else "bone" if skeleton else "earth",
                   [hand+[sign*-.025,-.012,-.020],hand+[sign*-.040,-.034,-.043],
                    hand+[sign*-.019,-.045,-.049]],.013 if not brute else .021)
        if sign==1 and not ghoul:
            # Pommel and spiral wrapping stay on the animated hand.
            x,y,z=hand
            grip=.46 if brute else .19
            radius=.053 if brute else .026
            pts=[(x+radius*math.cos(a),y+radius*math.sin(a),z+.056-grip*.86*j/64)
                 for j,a in enumerate(np.linspace(0,math.tau*5,65))]
            stroke(f,"lining",pts,.007 if brute else .004)
            oval(f,"iron",(x,y,z+.084),(radius*1.6,radius*1.6,radius*1.4))


def make(kind):
    if kind == "hero":
        from build_warden import make as make_warden
        make_warden()
        return
    f = Figure()
    hero, bones, ghoul, brute = [kind == k for k in ("hero","skeleton","ghoul","brute")]
    h, width, lean = {"hero": (1.80,.235,0), "skeleton": (1.80,.197,-.015),
                      "ghoul": (1.50,.205,-.18), "brute": (2.30,.42,-.07)}[kind]
    hide = "lining" if hero else "bone" if bones else "earth"
    hip, shoulder = h*.49, h*.80
    # Legs are separate articulated meshes, with an offset knee and a planted, forward-facing toe.
    for side, label in [(-1,"LeftLeg"),(1,"RightLeg")]:
        x = side*width*.60
        knee = (x*1.14,h*.265,-.095 if ghoul else -.03)
        ankle = (x*1.22,h*.075,.10 if ghoul else .015)
        f.pivot(label,(x,hip,0))
        r = width*(.19 if bones else .45)
        f.link(hide,(x,hip,0),knee,r,r*.75)
        f.link("iron" if hero else hide,knee,ankle,r*.76,r*.48)
        if bones:
            f.link("bone",(knee[0]+side*.022,knee[1]-.04,knee[2]),ankle,.019,.014)
        if bones or ghoul:
            # Metatarsals fan from a compact heel; the toes have separate knuckles.
            oval(f,hide,(ankle[0],.067,ankle[2]),(r*.67,.061,r*.86))
            for i in range(5):
                t=(i-2)/2
                start=np.array([ankle[0]+t*r*.35,.082,ankle[2]-.015])
                end=np.array([ankle[0]+t*(.057 if bones else .084),.038,ankle[2]-.144+.019*abs(t)])
                stroke(f,hide,[start,(start+end)/2+[0,.014,0],end],.012 if bones else .022,.010)
                stroke(f,"bone",[end,end+[t*.009,.000,-.033],end+[t*.015,-.020,-.056]],.011,.005)
        else:
            f.shell("oak" if hero else "shadow",[(.017,r*.79,r*1.48+.035,ankle[0],ankle[2]-.065),
                (.048,r*.85,r*1.52+.032,ankle[0],ankle[2]-.065),(.095,r*.78,r*1.2,ankle[0],ankle[2]-.042),
                (ankle[1]+.052,r*.61,r*.64,ankle[0],ankle[2])],22)
            for i in range(3):
                oval(f,"iron" if hero else "bone",(ankle[0],.064+.013*i,ankle[2]-.159+.035*i),
                     (r*(.67+.045*i),.038+.006*i,.053),18)
    f.part = "Body"
    if bones:
        f.link("bone",(0,hip,0),(0,shoulder,.03),.045)
        f.shell("bone",[(hip-.06,.11,.085,0,0),(hip+.015,.163,.105,0,0),(hip+.085,.12,.08,0,.015)])
        for i in range(5):
            y = h*.632+i*.060
            w = width*(.70+.27*math.sin((i+1)*.55))
            for side in (-1,1):
                ends = [(0,y+.025,.042),(side*w,y+.035,0),(side*w*.92,y,-.065),(side*.032,y-.025,-.095)]
                stroke(f,"bone",ends,.019,.009)
        f.link("bone",(-width,shoulder,0),(width,shoulder,0),.035)
    else:
        f.shell("iron" if hero else hide, [(hip-.05,width*.74,width*.52,0,.015),
            (h*.59,width*.72,width*.55,0,lean*.3),(h*.72,width*1.05,width*.74,0,lean*.85),
            (shoulder,width,width*.60,0,lean),(h*.84,width*.47,width*.41,0,lean)])
        if hero or brute:
            f.shell("cloth" if hero else "lining",[(hip-h*.115,width*1.08,width*.78,0,.018),
                (hip+.03,width*.94,width*.67,0,.014),(h*.59,width*.78,width*.58,0,0)],24,.055)
            f.shell("oak",[(h*.564,width*.84,width*.64,0,0),(h*.59,width*.84,width*.64,0,0)])
        if hero:
            # A split oxblood half-cape and separate shoulder lames give the back camera a strong read.
            for side in (-1,1):
                f.shell("cloth",[(hip-.09+side*.04,.105,.028,side*.12,.17),
                    (h*.69,.115,.045,side*.115,.16),(shoulder+.035,.108,.08,side*.105,.09)],12,.09)
        if brute:
            for i in range(3):
                y=h*.67+i*.11
                f.link("oak",(-width*.91,y+.10,lean-.09),(width*.85,y-.11,lean-.09),.043)
        if ghoul:
            for i in range(5):
                y=h*.67+i*.058
                z=lean*(.45+i*.13)+.12
                f.link("bone",(0,y,z),(0,y+.055,z+.048),.037,.009)

    head_z = lean - (.09 if ghoul else .018)
    head_y = h*(.89 if ghoul else .92)
    hr = .125 if not brute else .165
    f.link(hide,(0,shoulder,lean),(0,head_y,head_z),hr*.53)
    # A stepped jaw, projecting brow and recessed dark orbit band carry at mid-distance.
    f.shell("iron" if hero else "bone" if bones else hide,[
        (head_y-hr*.82,hr*.67,hr*.74,0,head_z-.015),(head_y-hr*.30,hr*.91,hr*.94,0,head_z),
        (head_y+.02,hr,hr*1.06,0,head_z),(head_y+hr*.62,hr*.89,hr*.90,0,head_z),
        (head_y+hr*.88,hr*.48,hr*.51,0,head_z)])
    for s in (-1,1):
        f.link("shadow",(s*.014,head_y+.012,head_z-hr*1.01),
               (s*hr*.78,head_y+.038,head_z-hr*.80),hr*.18,hr*.16)
    if hero:
        f.shell("steel",[(head_y+.036,hr*1.13,hr*1.17,0,head_z),
            (head_y+.057,hr*1.05,hr*1.12,0,head_z),(head_y+hr*.98,hr*.23,hr*.50,0,head_z)])
        f.link("steel",(0,head_y+.05,head_z-hr*1.11),(0,head_y-.057,head_z-hr*1.03),.018,.013)
    if brute:
        # A broken capital strapped over the head, with a pitted brow and an uneven crown.
        f.shell("bone",[(head_y+.022,hr*1.24,hr*1.10,0,head_z),
            (head_y+.075,hr*1.32,hr*1.19,0,head_z),(head_y+.105,hr*1.16,hr*1.07,0,head_z)],8)
        for x, height in [(-.125,.074),(-.058,.042),(.085,.106)]:
            f.link("bone",(x,head_y+.092,head_z+.016),(x-.009,head_y+.095+height,head_z+.028),.045,.026,5)
        for s in (-1,1):
            f.link("bone",(s*.095,head_y-.081,head_z-.08),(s*.091,head_y-.021,head_z-.16),.030,.007)
    if bones:
        f.link("shadow",(0,head_y-.019,head_z-.124),(0,head_y-.052,head_z-.117),.018,.011,5)
        for i in range(6):
            x=(i-2.5)*.016
            f.link("bone",(x,head_y-.055,head_z-.113),(x,head_y-.072-.004*(i%2),head_z-.112),.008,.006,5)
        for s in (-1,1):
            f.link("bone",(s*.076,head_y-.015,head_z-.074),(s*.063,head_y-.102,head_z-.082),.019)
    if ghoul:
        f.shell("lining",[(shoulder-.07,width*1.07,.19,0,lean+.025),
            (shoulder+.05,width*.90,.156,0,lean),(head_y+.015,.12,.115,0,head_z+.05)],16,.07)
    for s in (-1,1):
        top = (s*width,shoulder,lean)
        if s==1:
            f.pivot("Weapon",top)
        else:
            f.part="Body"
        r = width*(.16 if bones else .37)
        elbow = (s*width*1.30,shoulder-h*.145,lean+.014)
        hand = (s*width*1.32,shoulder-h*(.335 if ghoul else .18),lean-(.29 if ghoul else .17))
        f.link(hide,top,elbow,r,r*.73)
        f.link("iron" if hero else hide,elbow,hand,r*.8,r*.57)
        f.link(hide,hand,(hand[0],hand[1]-.055,hand[2]-.04),r*.68)
        if hero or brute:
            f.shell("iron" if hero else "bone",[(shoulder-.10,r*1.36,r*1.52,top[0],lean),
                (shoulder-.03,r*1.57,r*1.66,top[0],lean),(shoulder+.06,r*.70,r*.78,top[0],lean)])
        if ghoul:
            for i in range(5):
                x=hand[0]+(i-2)*.020
                stroke(f,"bone",[(x,hand[1]-.035,hand[2]-.022),(x+(i-2)*.009,hand[1]-.072,hand[2]-.102),(x+(i-2)*.012,hand[1]-.16+.012*abs(i-2),hand[2]-.145)],.016,.002)
        if s==-1 and hero:
            f.pivot("Shield",hand)
            x,y,z=hand
            f.link("oak",(x,y,z-.04),(x,y,z-.09),.295,.29,32)
            f.link("iron",(x,y,z-.085),(x,y,z-.10),.30,.30,32)
            f.link("oak",(x,y,z-.098),(x,y,z-.112),.275,.27,32)
            f.link("steel",(x,y,z-.11),(x,y,z-.18),.089,.035,16)
        if s==1 and not ghoul:
            x,y,z=hand
            grip = .19 if not brute else .46
            f.link("oak",(x,y,z+.07),(x,y,z-grip),.026 if not brute else .051)
            if brute:
                f.link("oak",(x,y,z-grip),(x,y,z-.91),.049)
                f.link("bone",(x-.20,y,z-.88),(x+.20,y,z-.88),.16,.16,8)
                f.link("iron",(x-.06,y,z-.88),(x+.06,y,z-.88),.171,.171,8)
            else:
                f.link("iron",(x-.093,y,z-grip),(x+.093,y,z-grip),.020)
                # A diamond section with a distinct ridge, shoulders and tapered point.
                rings=[]
                for length,w,d in [(grip,.033,.012),(.67,.026,.010),(.87,.020,.008),(.96,.001,.001)]:
                    rings.append([[x+w,y,z-length],[x,y+d,z-length],[x-w,y,z-length],[x,y-d,z-length]])
                f.rings("steel" if hero else "iron", rings)
    dress(f, kind, h, width, lean)
    f.export(kind)


if __name__ == "__main__":
    DEST.mkdir(parents=True, exist_ok=True)
    for role in ("hero","skeleton","ghoul","brute"):
        make(role)
