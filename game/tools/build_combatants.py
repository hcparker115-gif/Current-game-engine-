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

        for part, batches in self.groups.items():
            primitives = []
            for mat, pieces in batches.items():
                triangles = np.concatenate(pieces)
                normal = np.cross(triangles[:,1]-triangles[:,0], triangles[:,2]-triangles[:,0])
                normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-12)
                primitives.append({"attributes": {"POSITION": accessor(triangles.reshape(-1,3), True),
                                                   "NORMAL": accessor(np.repeat(normal,3,axis=0))},
                                   "material": list(PALETTE).index(mat)})
            idx = len(doc["nodes"])
            doc["nodes"].append({"name": part, "mesh": idx, "translation": self.origins[part].tolist()})
            doc["scenes"][0]["nodes"].append(idx)
            doc["meshes"].append({"name": part, "primitives": primitives})
        doc["buffers"] = [{"byteLength": len(blob)}]
        header = json.dumps(doc, separators=(",", ":")).encode()
        header += b" " * (-len(header)%4)
        (DEST / (name+".glb")).write_bytes(struct.pack("<4sII", b"glTF",2,28+len(header)+len(blob))
            + struct.pack("<I4s",len(header),b"JSON")+header+struct.pack("<I4s",len(blob),b"BIN\0")+blob)


def make(kind):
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
        f.shell("oak" if hero else hide,[(.014,r*.82,r*1.5+.035,ankle[0],ankle[2]-.065),
            (.065,r*.92,r*1.6+.03,ankle[0],ankle[2]-.065),(ankle[1]+.045,r*.62,r*.65,ankle[0],ankle[2])])
    f.part = "Body"
    if bones:
        f.link("bone",(0,hip,0),(0,shoulder,.03),.045)
        f.shell("bone",[(hip-.06,.11,.085,0,0),(hip+.015,.163,.105,0,0),(hip+.085,.12,.08,0,.015)])
        for i in range(5):
            y = h*.632+i*.060
            w = width*(.70+.27*math.sin((i+1)*.55))
            for side in (-1,1):
                ends = [(0,y+.025,.042),(side*w,y+.035,0),(side*w*.92,y,-.065),(side*.032,y-.025,-.095)]
                for a,b in zip(ends,ends[1:]):
                    f.link("bone",a,b,.015,.013,7)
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
        hand = (s*width*1.32,shoulder-h*(.29 if ghoul else .18),lean-(.23 if ghoul else .17))
        f.link(hide,top,elbow,r,r*.73)
        f.link("iron" if hero else hide,elbow,hand,r*.8,r*.57)
        f.link(hide,hand,(hand[0],hand[1]-.055,hand[2]-.04),r*.68)
        if hero or brute:
            f.shell("iron" if hero else "bone",[(shoulder-.10,r*1.36,r*1.52,top[0],lean),
                (shoulder-.03,r*1.57,r*1.66,top[0],lean),(shoulder+.06,r*.70,r*.78,top[0],lean)])
        if ghoul:
            for i in range(5):
                x=hand[0]+(i-2)*.020
                f.link("bone",(x,hand[1]-.04,hand[2]-.023),(x+(i-2)*.009,hand[1]-.11,hand[2]-.13+.012*abs(i-2)),.013,.003)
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
    f.export(kind)


if __name__ == "__main__":
    DEST.mkdir(parents=True, exist_ok=True)
    for role in ("hero","skeleton","ghoul","brute"):
        make(role)
