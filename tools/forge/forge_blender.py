# SPDX-License-Identifier: GPL-3.0-or-later
# Current Creature Forge, Blender back end. This file imports Blender's Python API (bpy),
# so it is licensed GPL-3.0-or-later, separately from the rest of The Current (MIT).
# Its output (meshes, textures, animations) is not covered by the GPL.
#
# Run through tools/forge/forge.py, not directly:
#   blender -b --factory-startup --python forge_blender.py -- DEFINITION.json OUT.glb WORKDIR
#
# Definition space: metres, +Y up, +Z forward (the way Godot characters in The Current face).
import bpy, bmesh, json, sys, math, random, os, fnmatch
from mathutils import Vector, Quaternion, Matrix
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

argv = sys.argv[sys.argv.index("--") + 1:]
SPEC = json.load(open(argv[0]))
OUT = argv[1]
WORK = argv[2]
os.makedirs(WORK, exist_ok=True)
FPS = 24
rng = random.Random(SPEC.get("seed", 1))
report = {"name": SPEC["name"], "blender": bpy.app.version_string, "checks": [], "warnings": []}

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.fps = FPS


def bv(p):
    """Definition space (Y up, +Z forward) -> Blender (Z up, -Y forward)."""
    return Vector((p[0], -p[2], p[1]))


def dv(v):
    return [round(v.x, 4), round(v.z, 4), round(-v.y, 4)]


FWD = Vector((0, -1, 0))
UP = Vector((0, 0, 1))
PITCH_AXIS = Vector((-1, 0, 0))   # positive pitch moves a limb's tip forward and up

# ------------------------------------------------------------------ joints and bones

joints = {}      # name -> (Vector, (rx, ry))
for name, j in SPEC["joints"].items():
    r = j[3] if isinstance(j[3], list) else [j[3], j[3]]
    joints[name] = (bv(j[:3]), (r[0], r[1]))

bones = []       # dicts: name, parent, head, tail, skin, deform
skin_edges = [tuple(e) for e in SPEC.get("skin_edges", [])]
for b in SPEC["bones"]:
    flags = b[4] if len(b) > 4 else {}
    bones.append({"name": b[0], "parent": b[1], "head": b[2], "tail": b[3],
                  "skin": flags.get("skin", True), "deform": flags.get("deform", True)})


def add_digits(d):
    """Five-digit (or n-digit) hand: knuckle joints across the palm end, curled chains."""
    hand = next(b for b in bones if b["name"] == d["hand"])
    side = d["side"]
    h0, _ = joints[hand["head"]]
    h1, hr = joints[hand["tail"]]
    dirv = (h1 - h0).normalized()
    n = bv(d["palm_normal"]).normalized()
    spread = dirv.cross(n).normalized() * d.get("thumb_side", 1)
    names = ["index", "middle", "ring", "pinky"]
    lengths = d.get("lengths", [0.034, 0.024, 0.019])
    r0 = d.get("radius", 0.012)
    width = d.get("spacing", 0.019)
    for i, fname in enumerate(names[: d.get("count", 5) - 1]):
        off = (1.5 - i) * width
        k = f"{fname}_knuckle_{side}"
        joints[k] = (h1 + spread * off - n * 0.004, (r0, r0))
        skin_edges.append((hand["tail"], k))
        prev, cur_dir, pos = k, dirv.copy(), joints[k][0]
        scale = [1.0, 1.08, 1.0, 0.82][i]
        for s in range(3):
            cur_dir = (Quaternion(dirv.cross(n).normalized(), math.radians(d.get("curl", 18))) @ cur_dir).normalized()
            pos = pos + cur_dir * lengths[s] * scale
            jn = f"{fname}_{s + 1:02d}_end_{side}"
            joints[jn] = (pos.copy(), (r0 * (0.9 - 0.15 * s),) * 2)
            bones.append({"name": f"{fname}_{s + 1:02d}_{side}", "parent": hand["name"] if s == 0 else f"{fname}_{s:02d}_{side}",
                          "head": prev, "tail": jn, "skin": True, "deform": True})
            prev = jn
    # thumb: two joints, from the side of the palm, angled toward the spread side
    t0 = f"thumb_root_{side}"
    joints[t0] = (h0.lerp(h1, 0.45) + spread * (width * 2.2) + n * 0.01, (r0 * 1.1,) * 2)
    skin_edges.append((hand["head"], t0))
    tdir = (dirv + spread * 0.9 + n * 0.5).normalized()
    prev, pos = t0, joints[t0][0]
    tl = d.get("thumb_lengths", [0.03, 0.024])
    for s in range(2):
        pos = pos + tdir * tl[s]
        jn = f"thumb_{s + 1:02d}_end_{side}"
        joints[jn] = (pos.copy(), (r0 * (0.95 - 0.15 * s),) * 2)
        bones.append({"name": f"thumb_{s + 1:02d}_{side}", "parent": hand["name"] if s == 0 else f"thumb_{s:02d}_{side}",
                      "head": prev, "tail": jn, "skin": True, "deform": True})
        prev = jn
        tdir = (Quaternion(dirv.cross(n).normalized(), math.radians(15)) @ tdir).normalized()


for d in SPEC.get("digits", []):
    add_digits(d)

bone_by = {b["name"]: b for b in bones}

# ------------------------------------------------------------------ 1. smooth body (connective tissue)

# A closed sphere at every joint and a closed tapered cone along every edge; the voxel remesh
# fuses them into one watertight surface. (Blender's skin modifier leaves open seams at
# branching joints such as the pelvis, chest and palms, and the remesh then drops those parts.)
used = []
edges = [(b["head"], b["tail"]) for b in bones if b["skin"]] + skin_edges
for a_, c_ in edges:
    for j in (a_, c_):
        if j not in used:
            used.append(j)


def jr(j):
    r = joints[j][1]
    return (r[0] + r[1]) / 2


bm = bmesh.new()
for j in used:
    bmesh.ops.create_icosphere(bm, subdivisions=2, radius=jr(j), matrix=Matrix.Translation(joints[j][0]))
seen = set()
for a_, c_ in edges:
    key = tuple(sorted((a_, c_)))
    if key in seen:
        continue
    seen.add(key)
    pa, pc = joints[a_][0], joints[c_][0]
    d = pc - pa
    if d.length < 1e-4:
        continue
    rot = d.to_track_quat("Z", "Y").to_matrix().to_4x4()
    mtx = Matrix.Translation((pa + pc) / 2) @ rot
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=12, radius1=jr(a_), radius2=jr(c_),
                          depth=d.length, matrix=mtx)
# muscle and bone masses: ellipsoids, either free in definition space or laid along a bone
for m in SPEC.get("masses", []):
    for mirror in ([1, -1] if m.get("mirror") else [1]):
        r = m["radii"]
        if "bone" in m:
            bname = m["bone"] if mirror == 1 else m["bone"][:-2] + ("_R" if m["bone"].endswith("_L") else "_L")
            bdef = next(b for b in bones if b["name"] == bname)
            h, t = joints[bdef["head"]][0], joints[bdef["tail"]][0]
            sh = m.get("shift", [0, 0, 0])
            c = h.lerp(t, m.get("t", 0.5)) + bv([sh[0] * mirror, sh[1], sh[2]])
            rot = (t - h).to_track_quat("Z", "Y").to_matrix().to_4x4()
            scl = Matrix.Diagonal((r[0], r[1], r[2], 1.0))
        else:
            at = m["at"]
            c = bv([at[0] * mirror, at[1], at[2]])
            rot = Matrix.Identity(4)
            scl = Matrix.Diagonal((r[0], r[2], r[1], 1.0))   # def (x, y-up, z-fwd) radii -> Blender axes
        bmesh.ops.create_icosphere(bm, subdivisions=3, radius=1.0, matrix=Matrix.Translation(c) @ rot @ scl)
me = bpy.data.meshes.new("body")
bm.to_mesh(me)
bm.free()
body = bpy.data.objects.new(SPEC["name"], me)
scene.collection.objects.link(body)
rm = body.modifiers.new("remesh", "REMESH")
rm.mode = "VOXEL"
rm.voxel_size = SPEC.get("voxel", 0.01)
sm = body.modifiers.new("smooth", "SMOOTH")
sm.factor = 0.5
sm.iterations = SPEC.get("smooth", 3)
bpy.context.view_layer.objects.active = body
body.select_set(True)
for m in list(body.modifiers):
    bpy.ops.object.modifier_apply(modifier=m.name)
raw_tris = sum(len(p.vertices) - 2 for p in me.polygons)
budget = SPEC.get("body_tris", 8000)
if raw_tris > budget:
    dm = body.modifiers.new("dec", "DECIMATE")
    dm.ratio = budget / raw_tris
    bpy.ops.object.modifier_apply(modifier="dec")
bpy.ops.object.shade_smooth()
report["body"] = {"voxel_tris": raw_tris, "tris": sum(len(p.vertices) - 2 for p in me.polygons)}

# ------------------------------------------------------------------ 2. skeleton from the same definition

arm_data = bpy.data.armatures.new("rig")
arm = bpy.data.objects.new(SPEC["name"] + "_rig", arm_data)
scene.collection.objects.link(arm)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode="EDIT")
for b in bones:
    eb = arm_data.edit_bones.new(b["name"])
    eb.head = joints[b["head"]][0]
    eb.tail = joints[b["tail"]][0]
for b in bones:
    if b["parent"]:
        arm_data.edit_bones[b["name"]].parent = arm_data.edit_bones[b["parent"]]
        arm_data.edit_bones[b["name"]].use_connect = False
# roll: keep each bone's local X as close to the world lateral axis as possible, for predictable poses
bpy.ops.armature.select_all(action="SELECT")
bpy.ops.armature.calculate_roll(type="GLOBAL_POS_X")
bpy.ops.object.mode_set(mode="OBJECT")

# ------------------------------------------------------------------ 3. smooth weights on the body, from skin bones only

for b in bones:
    arm_data.bones[b["name"]].use_deform = b["skin"] and b["deform"]
bpy.ops.object.select_all(action="DESELECT")
body.select_set(True)
arm.select_set(True)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.parent_set(type="ARMATURE_AUTO")
bpy.context.view_layer.objects.active = body
bpy.ops.object.select_all(action="DESELECT")
body.select_set(True)
bpy.ops.object.mode_set(mode="WEIGHT_PAINT")
bpy.ops.object.vertex_group_clean(group_select_mode="ALL", limit=0.01)
bpy.ops.object.vertex_group_limit_total(limit=4)
bpy.ops.object.vertex_group_normalize_all(lock_active=False)
bpy.ops.object.mode_set(mode="OBJECT")
# automatic weights skip islands they can't reach (a free-floating mass): bind any such vertex
# fully to the nearest skin bone, so it moves with the body instead of staying behind
skin_bones = [b for b in bones if b["skin"] and b["deform"]]
_bvg = {g.name: g for g in body.vertex_groups}
from mathutils.geometry import intersect_point_line
for v in body.data.vertices:
    if any(g.weight > 0.001 for g in v.groups):
        continue
    best, bd = None, 1e9
    for b in skin_bones:
        h, t = joints[b["head"]][0], joints[b["tail"]][0]
        q, f = intersect_point_line(v.co, h, t)
        q = h if f < 0 else (t if f > 1 else q)
        d = (v.co - q).length
        if d < bd:
            best, bd = b["name"], d
    if best:
        g = _bvg.get(best) or body.vertex_groups.new(name=best)
        _bvg[best] = g
        g.add([v.index], 1.0, "REPLACE")
for b in bones:
    arm_data.bones[b["name"]].use_deform = b["deform"]

# ------------------------------------------------------------------ 4. hard parts: faceted, rigidly weighted

def part_object(name, bm_, bone, material):
    pm = bpy.data.meshes.new(name)
    bm_.to_mesh(pm)
    bm_.free()
    for p in pm.polygons:
        p.use_smooth = False
    o = bpy.data.objects.new(name, pm)
    scene.collection.objects.link(o)
    g = o.vertex_groups.new(name=bone)
    g.add(list(range(len(pm.vertices))), 1.0, "REPLACE")
    pg = o.vertex_groups.new(name="part:" + name)
    pg.add(list(range(len(pm.vertices))), 1.0, "REPLACE")
    o["material"] = material
    return o


def shell(p):
    """A thick, broken curved plate: part of a tube around an axis, with jagged edges."""
    a, b = bv(p["from"]), bv(p["to"])
    if "along" in p:          # trim the axis: [start, end] as fractions (may go past 1)
        a, b = a.lerp(b, p["along"][0]), a.lerp(b, p["along"][1])
    w = (b - a)
    L = w.length
    w.normalize()
    ref = bv(p["ref"])
    u0 = (ref - w * ref.dot(w)).normalized()
    v0 = w.cross(u0)
    r0, r1 = (p["radius"] if isinstance(p["radius"], list) else [p["radius"]] * 2)
    th = p.get("thickness", 0.02)
    a0, a1 = math.radians(p["angles"][0]), math.radians(p["angles"][1])
    nu, nv = p.get("segs", [7, 3])
    jag = p.get("jag", 0.0)
    off = bv(p.get("offset", [0, 0, 0]))
    bm_ = bmesh.new()
    grid = {}
    for side, dr in (("o", th), ("i", 0.0)):
        for iu in range(nu + 1):
            for iv in range(nv + 1):
                t = a0 + (a1 - a0) * iu / nu
                s = iv / nv
                edge_u = iu in (0, nu)
                edge_v = iv in (0, nv)
                key = (iu, iv)
                if side == "o":
                    jt = (rng.uniform(-1, 1) * jag / max(r0, 0.01)) if edge_u else 0.0
                    js = (rng.uniform(-1, 1) * jag / max(L, 0.01)) if edge_v else 0.0
                    grid[("j",) + key] = (jt, js)
                jt, js = grid[("j",) + key]
                tt, ss = t + jt, min(max(s + js, -0.2), 1.2)
                r = r0 + (r1 - r0) * ss + dr
                pos = a + w * (ss * L) + (u0 * math.cos(tt) + v0 * math.sin(tt)) * r + off
                grid[(side,) + key] = bm_.verts.new(pos)
    def q(v1, v2, v3, v4):
        bm_.faces.new((v1, v2, v3, v4))
    for iu in range(nu):
        for iv in range(nv):
            o = lambda u, v: grid[("o", u, v)]
            i = lambda u, v: grid[("i", u, v)]
            q(o(iu, iv), o(iu + 1, iv), o(iu + 1, iv + 1), o(iu, iv + 1))
            q(i(iu, iv + 1), i(iu + 1, iv + 1), i(iu + 1, iv), i(iu, iv))
    for iu in range(nu):
        for iv, flip in ((0, False), (nv, True)):
            vs = [grid[("o", iu, iv)], grid[("o", iu + 1, iv)], grid[("i", iu + 1, iv)], grid[("i", iu, iv)]]
            q(*(reversed(vs) if flip else vs))
    for iv in range(nv):
        for iu, flip in ((0, True), (nu, False)):
            vs = [grid[("o", iu, iv)], grid[("o", iu, iv + 1)], grid[("i", iu, iv + 1)], grid[("i", iu, iv)]]
            q(*(reversed(vs) if flip else vs))
    bmesh.ops.recalc_face_normals(bm_, faces=bm_.faces)
    return bm_


def crystal(p):
    """A faceted shard along a direction."""
    c, d = bv(p["at"]), bv(p["dir"]).normalized()
    L, rad, sides = p["length"], p["radius"], p.get("sides", 5)
    side = d.cross(UP if abs(d.dot(UP)) < 0.9 else FWD).normalized()
    side2 = d.cross(side)
    bm_ = bmesh.new()
    tip = bm_.verts.new(c + d * L * 0.6)
    base = bm_.verts.new(c - d * L * 0.4)
    ring = []
    for k in range(sides):
        a = 2 * math.pi * k / sides + rng.uniform(-0.25, 0.25)
        rr = rad * rng.uniform(0.75, 1.15)
        ring.append(bm_.verts.new(c + d * L * rng.uniform(0.0, 0.12) + (side * math.cos(a) + side2 * math.sin(a)) * rr))
    for k in range(sides):
        bm_.faces.new((ring[k], ring[(k + 1) % sides], tip))
        bm_.faces.new((ring[(k + 1) % sides], ring[k], base))
    bmesh.ops.recalc_face_normals(bm_, faces=bm_.faces)
    return bm_


def leaf(bm_, c, along, out, L, W, th, ridge):
    """One faceted, pointed plate: a raised ridge down the middle, thick bevelled rim."""
    side = out.cross(along).normalized()
    j = lambda a: 1.0 + rng.uniform(-a, a)
    outline = [(0, 0.55 * j(0.15)), (0.5 * j(0.2), 0.12), (0.38 * j(0.2), -0.32), (0, -0.48 * j(0.1)),
               (-0.38 * j(0.2), -0.32), (-0.5 * j(0.2), 0.12)]
    pts = [c + side * (x * W) + along * (y * L) for x, y in outline]
    top = [bm_.verts.new(p + out * th * 0.35) for p in pts]
    bot = [bm_.verts.new(p - out * th * 0.65) for p in pts]
    apex = bm_.verts.new(c + along * (0.05 * L) + out * (th * 0.35 + ridge))
    n = len(pts)
    for k in range(n):
        bm_.faces.new((top[k], top[(k + 1) % n], apex))
        bm_.faces.new((top[(k + 1) % n], top[k], bot[k], bot[(k + 1) % n]))
    bm_.faces.new(list(reversed(bot)))


def scatter(p):
    """Leaf plates spread over a bone's surface, tips pointing down the limb, lower edges lifted."""
    bdef = next(b for b in bones if b["name"] == p["bone"])
    a, b = joints[bdef["head"]][0], joints[bdef["tail"]][0]
    ra, rb = sum(joints[bdef["head"]][1]) / 2, sum(joints[bdef["tail"]][1]) / 2
    if "from" in p:
        a, b = bv(p["from"]), bv(p["to"])
    w = (b - a)
    L = w.length
    w.normalize()
    ref = bv(p.get("ref", [0, 0, 1]))
    u0 = (ref - w * ref.dot(w)).normalized()
    v0 = w.cross(u0)
    bm_ = bmesh.new()
    n = p["count"]
    rows = max(1, p.get("rows", 3))
    a0, a1 = [math.radians(x) for x in p.get("angles", [-180, 180])]
    for i in range(n):
        row, k = i % rows, i // rows
        per = math.ceil(n / rows)
        t = p["along"][0] + (p["along"][1] - p["along"][0]) * ((k + rng.uniform(0.2, 0.8)) / per)
        th_ = a0 + (a1 - a0) * ((row + rng.uniform(0.15, 0.85)) / rows) + (0.5 * (a1 - a0) / rows if k % 2 else 0)
        out = (u0 * math.cos(th_) + v0 * math.sin(th_)).normalized()
        r = ra + (rb - ra) * t + p.get("offset", 0.02) + rng.uniform(0, 0.008)
        c = a + w * (t * L) + out * r
        dn = w * p.get("point", 1)
        tilt = math.radians(p.get("tilt", 14) + rng.uniform(-5, 5))
        al = (dn * math.cos(tilt) + out * math.sin(tilt)).normalized()
        nn = (out * math.cos(tilt) - dn * math.sin(tilt)).normalized()
        twist = Quaternion(nn, math.radians(rng.uniform(-18, 18)))
        al = twist @ al
        sc = rng.uniform(*p.get("jitter", [0.8, 1.15]))
        size = p["size"]
        leaf(bm_, c, al, nn, size[0] * sc, size[1] * sc, p.get("thick", 0.014), p.get("ridge", 0.012))
    bmesh.ops.recalc_face_normals(bm_, faces=bm_.faces)
    return bm_


def leaves(p):
    """Hand-placed leaf plates: [[centre], [tip direction], [outward], length, width]."""
    bm_ = bmesh.new()
    for c, d, o, L, W in p["items"]:
        o_ = bv(o).normalized()
        d_ = bv(d)
        d_ = (d_ - o_ * d_.dot(o_)).normalized()
        leaf(bm_, bv(c), d_, o_, L, W, p.get("thick", 0.014), p.get("ridge", 0.012))
    bmesh.ops.recalc_face_normals(bm_, faces=bm_.faces)
    return bm_


def plate(p):
    """A flat slab cut to an outline (door shields, fins): outline points [x, y] in units of
    size [w, h], laid in the plane through `at` spanned by `side` (x) and `up` (y), extruded
    `thick` along `out`. A raised `ridge` runs along the y axis on the outer face."""
    c, up = bv(p["at"]), bv(p["up"]).normalized()
    out = bv(p["out"])
    out = (out - up * out.dot(up)).normalized()
    side = up.cross(out).normalized()
    w, h = p["size"]
    th = p.get("thick", 0.03)
    pts2 = [Vector((x * w, y * h, 0)) for x, y in p["outline"]]
    from mathutils.geometry import tessellate_polygon
    tris = tessellate_polygon([pts2])
    bm_ = bmesh.new()
    pos = [c + side * q.x + up * q.y for q in pts2]
    top = [bm_.verts.new(q + out * th * 0.5) for q in pos]
    bot = [bm_.verts.new(q - out * th * 0.5) for q in pos]
    for t in tris:
        bm_.faces.new([top[i] for i in t])
        bm_.faces.new([bot[i] for i in reversed(t)])
    n = len(pos)
    for k in range(n):
        bm_.faces.new((top[k], bot[k], bot[(k + 1) % n], top[(k + 1) % n]))
    if p.get("ridge"):
        ys = [q.y for q in pts2]
        a_, b_ = c + up * (min(ys) * 0.85), c + up * (max(ys) * 0.85)
        rw = p.get("ridge_width", 0.15) * w
        base = [bm_.verts.new(v + out * th * 0.5) for v in (a_ - side * rw, b_ - side * rw, b_ + side * rw, a_ + side * rw)]
        apx = [bm_.verts.new(v + out * (th * 0.5 + p["ridge"])) for v in (a_, b_)]
        bm_.faces.new((base[0], base[1], apx[1], apx[0]))
        bm_.faces.new((base[2], base[3], apx[0], apx[1]))
        bm_.faces.new((base[1], base[2], apx[1]))
        bm_.faces.new((base[3], base[0], apx[0]))
    bmesh.ops.recalc_face_normals(bm_, faces=bm_.faces)
    return bm_


def core(p):
    bm_ = bmesh.new()
    r = p["radius"]
    rr = r if isinstance(r, list) else [r, r, r]          # [x, y-up, z-fwd] radii: an ellipsoid
    bmesh.ops.create_icosphere(bm_, subdivisions=p.get("subdiv", 1), radius=1.0,
                               matrix=Matrix.Translation(bv(p["at"])) @ Matrix.Diagonal((rr[0], rr[2], rr[1], 1.0)))
    return bm_


def mirrored(p):
    q = json.loads(json.dumps(p))
    sw = lambda n: n[:-2] + "_R" if n.endswith("_L") else n
    q["name"], q["bone"] = sw(p["name"]), sw(p["bone"])
    for k in ("from", "to", "at", "dir", "ref", "offset", "up", "out"):
        if isinstance(q.get(k), list):
            q[k][0] = -q[k][0]
    if "angles" in q:
        q["angles"] = [-q["angles"][1], -q["angles"][0]]
    if "items" in q:
        q["items"] = [[[-c[0], c[1], c[2]], [-d[0], d[1], d[2]], [-o[0], o[1], o[2]], L, W] for c, d, o, L, W in q["items"]]
    q.pop("mirror", None)
    return q


part_specs = []
for p in SPEC.get("parts", []):
    part_specs.append(p)
    if p.get("mirror"):
        part_specs.append(mirrored(p))
parts = []
for p in part_specs:
    builder = {"shell": shell, "crystal": crystal, "core": core, "scatter": scatter, "leaves": leaves,
               "plate": plate}[p["type"]]
    parts.append(part_object(p["name"], builder(p), p["bone"], p.get("material", "chitin")))

# ------------------------------------------------------------------ 5. join; materials; masks

bpy.ops.object.select_all(action="DESELECT")
for o in parts:
    o.select_set(True)
body.select_set(True)
bpy.context.view_layer.objects.active = body
part_materials = {o.name: o["material"] for o in parts}
bpy.ops.object.join()
me = body.data
gi = {g.name: g.index for g in body.vertex_groups}


def verts_in_group(name):
    idx = gi[name]
    return {v.index for v in me.vertices if any(g.group == idx and g.weight > 0.5 for g in v.groups)}


part_verts = {n: verts_in_group("part:" + n) for n in part_materials}
all_part_verts = set().union(*part_verts.values()) if part_verts else set()

MAT = SPEC["materials"]
# "chitin" (default): one baked dark-chitin surface on the body. "slots": no bake; the body is split
# into named material regions by its dominant bone ("body_regions"), the parts keep their own material
# names, and the game puts real materials on those names (see section 6).
SURFACE = SPEC.get("surface", "chitin")
BODY = "chitin" if SURFACE == "chitin" else SPEC["body_material"]
REGIONS = SPEC.get("body_regions", []) if SURFACE == "slots" else []   # [{"material", "bones": [glob, ...]}]
region_names = [r["material"] for r in REGIONS]
slots = {}
for mname in [BODY] + sorted({m for m in list(part_materials.values()) + region_names if m != BODY}):
    m = bpy.data.materials.new(mname)
    m.use_nodes = True
    me.materials.append(m)
    slots[mname] = len(me.materials) - 1
group_name = {g.index: g.name for g in body.vertex_groups}


def region_of(vi):
    """The material region of a body vertex: the first region whose bone patterns match its
    most-weighted bone."""
    best = max(me.vertices[vi].groups, key=lambda g: g.weight if not group_name[g.group].startswith("part:") else -1,
               default=None)
    if best is None:
        return BODY
    bname = group_name[best.group]
    for r in REGIONS:
        if any(fnmatch.fnmatch(bname, pat) for pat in r["bones"]):
            return r["material"]
    return BODY


for poly in me.polygons:
    poly.material_index = slots[BODY]
    for pn, vs in part_verts.items():
        if poly.vertices[0] in vs:
            poly.material_index = slots[part_materials[pn]]
            break
    else:
        if REGIONS:
            poly.material_index = slots[region_of(poly.vertices[0])]

# masks: R = joint glow, G = connective tissue (1) or plate (0)
glow = []
for j in SPEC.get("glow_joints", []):   # "joint" or ["joint", size scale]
    name, k = (j, 1.0) if isinstance(j, str) else j
    glow.append((joints[name][0], max(joints[name][1]) * k))
ca = me.color_attributes.new("masks", "FLOAT_COLOR", "POINT") if SURFACE == "chitin" else None
for v in (me.vertices if ca is not None else []):   # slots mode: no bake, so no masks (they'd export as vertex colour)
    if v.index in all_part_verts:
        ca.data[v.index].color = (0, 0, 0, 1)
        continue
    g = 0.0
    for c, r in glow:
        k = 1.0 - ((v.co - c).length - r * SPEC.get("glow_core", 0.85)) / (r * SPEC.get("glow_width", 1.0))
        g = max(g, min(max(k, 0.0), 1.0))
    ca.data[v.index].color = (g ** SPEC.get("glow_falloff", 1.4), 1, 0, 1)

# ------------------------------------------------------------------ 6. UVs and the baked dark-chitin texture set

bpy.context.view_layer.objects.active = body
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.004)
bpy.ops.object.mode_set(mode="OBJECT")


def rgb(h):
    """A hex colour as written by a person (sRGB) -> the linear value Blender's shader inputs expect."""
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c) + (1.0,)


if SURFACE == "slots":
    # Uniform texel density: every UV island at the same scale, packed. Then one UV unit spans
    # uv_metres of surface, so a tiling material of tile T metres repeats uv_metres / T times.
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.average_islands_scale()
    bpy.ops.uv.pack_islands(margin=0.004)
    bpy.ops.object.mode_set(mode="OBJECT")
    uvl = me.uv_layers.active.data
    area3d = areauv = 0.0
    for poly in me.polygons:
        area3d += poly.area
        uv = [uvl[li].uv for li in poly.loop_indices]
        areauv += abs(sum(uv[i].x * uv[(i + 1) % len(uv)].y - uv[(i + 1) % len(uv)].x * uv[i].y for i in range(len(uv)))) / 2
    report["uv_metres"] = round(math.sqrt(area3d / max(areauv, 1e-9)), 4)
    report["surface"] = "slots"
    size = 0   # no baked textures in this mode
    # preview materials only: the game replaces each by name with an approved (or proposed) material
    for mname, slot in slots.items():
        m = me.materials[slot]
        md = MAT.get(mname, {})
        b = m.node_tree.nodes.get("Principled BSDF")
        b.inputs["Base Color"].default_value = rgb(md.get("color", "#808080"))
        b.inputs["Roughness"].default_value = md.get("rough", 0.6)
        b.inputs["Metallic"].default_value = md.get("metal", 0.0)
else:
    def build_bake_material(m):
        """Procedural dark chitin: plate cells and seams on hard parts, fibrous sinew on the body,
        violet glow at the joints and in the seams near them. Baked to textures afterwards."""
        nt = m.node_tree
        nt.nodes.clear()
        N, L = nt.nodes, nt.links
        out = N.new("ShaderNodeOutputMaterial")
        bsdf = N.new("ShaderNodeBsdfPrincipled")
        L.new(bsdf.outputs[0], out.inputs[0])
        tc = N.new("ShaderNodeTexCoord")
        attr = N.new("ShaderNodeAttribute")
        attr.attribute_name = "masks"
        sep = N.new("ShaderNodeSeparateColor")
        L.new(attr.outputs["Color"], sep.inputs[0])
        joint, sinew = sep.outputs[0], sep.outputs[1]
        vor = N.new("ShaderNodeTexVoronoi")
        vor.feature = "DISTANCE_TO_EDGE"
        vor.inputs["Scale"].default_value = MAT["chitin"].get("cell_scale", 26.0)
        L.new(tc.outputs["Object"], vor.inputs["Vector"])
        plates = N.new("ShaderNodeMapRange")
        plates.inputs["From Min"].default_value = 0.0
        plates.inputs["From Max"].default_value = 0.07
        L.new(vor.outputs["Distance"], plates.inputs["Value"])
        noise = N.new("ShaderNodeTexNoise")
        noise.inputs["Scale"].default_value = 60.0
        noise.inputs["Detail"].default_value = 6.0
        L.new(tc.outputs["Object"], noise.inputs["Vector"])
        fib = N.new("ShaderNodeTexWave")
        fib.wave_type = "BANDS"
        fib.inputs["Scale"].default_value = 55.0
        fib.inputs["Distortion"].default_value = 6.0
        L.new(tc.outputs["Object"], fib.inputs["Vector"])

        def mix(fac, a, b, kind="RGBA"):
            mx = N.new("ShaderNodeMix")
            mx.data_type = kind
            if kind == "RGBA":
                ia, ib, io = mx.inputs[6], mx.inputs[7], mx.outputs[2]
            else:
                ia, ib, io = mx.inputs[2], mx.inputs[3], mx.outputs[0]
            L.new(fac, mx.inputs[0]) if not isinstance(fac, float) else setattr(mx.inputs[0], "default_value", fac)
            for sock, val in ((ia, a), (ib, b)):
                if isinstance(val, (tuple, float)):
                    sock.default_value = val
                else:
                    L.new(val, sock)
            return io

        c = MAT["chitin"]
        plate_col = mix(noise.outputs["Fac"], rgb(c["plate"]), rgb(c["plate_hi"]))
        chitin_col = mix(plates.outputs["Result"], rgb(c["seam"]), plate_col)
        sinew_col = mix(fib.outputs["Fac"], rgb(c["sinew"]), rgb(c["sinew_hi"]))
        geo = N.new("ShaderNodeNewGeometry")
        wear = N.new("ShaderNodeMapRange")
        wear.inputs["From Min"].default_value = c.get("wear_from", 0.52)
        wear.inputs["From Max"].default_value = c.get("wear_to", 0.62)
        L.new(geo.outputs["Pointiness"], wear.inputs["Value"])
        if "edge" in c:
            chitin_col = mix(wear.outputs["Result"], chitin_col, rgb(c["edge"]))
        base = mix(sinew, chitin_col, sinew_col)
        base = mix(joint, base, rgb(c["joint_tint"]))
        L.new(base, bsdf.inputs["Base Color"])
        rough = mix(plates.outputs["Result"], c.get("seam_rough", 0.75), c.get("plate_rough", 0.28), "FLOAT")
        rough = mix(sinew, rough, c.get("sinew_rough", 0.55), "FLOAT")
        L.new(rough, bsdf.inputs["Roughness"])
        # bump: raised plates, fine pitting, sinew fibres
        h1 = mix(sinew, plates.outputs["Result"], fib.outputs["Fac"], "FLOAT")
        h = mix(0.15, h1, noise.outputs["Fac"], "FLOAT")
        bump = N.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = 0.55
        bump.inputs["Distance"].default_value = 0.01
        L.new(h, bump.inputs["Height"])
        L.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
        # glow: the joint mask, plus seams near the joints (veins), as an emission strength 0..1
        seams = N.new("ShaderNodeMath")
        seams.operation = "SUBTRACT"
        seams.inputs[0].default_value = 1.0
        L.new(plates.outputs["Result"], seams.inputs[1])
        veins = N.new("ShaderNodeMath")
        veins.operation = "MULTIPLY"
        L.new(seams.outputs[0], veins.inputs[0])
        L.new(joint, veins.inputs[1])
        gsum = N.new("ShaderNodeMath")
        gsum.operation = "MAXIMUM"
        L.new(joint, gsum.inputs[0])
        L.new(veins.outputs[0], gsum.inputs[1])
        bsdf.inputs["Emission Color"].default_value = rgb(c["glow"])
        L.new(gsum.outputs[0], bsdf.inputs["Emission Strength"])
        return N


    chitin = me.materials[slots["chitin"]]
    nodes = build_bake_material(chitin)
    size = SPEC.get("texture_size", 1024)
    imgs = {}
    for key, color in (("albedo", True), ("rough", False), ("normal", False), ("emit", True)):
        im = bpy.data.images.new(f'{SPEC["name"]}_{key}', size, size, alpha=False)
        im.colorspace_settings.name = "sRGB" if color else "Non-Color"
        imgs[key] = im
    # every material on the object needs an active image node while baking
    dummy = bpy.data.images.new("dummy", 4, 4)
    for m in me.materials:
        if m != chitin:
            n = m.node_tree.nodes.new("ShaderNodeTexImage")
            n.image = dummy
            m.node_tree.nodes.active = n
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 1
    scene.cycles.use_denoising = False   # this Blender build has no denoiser, and the bake comes out empty if it asks for one
    scene.render.bake.margin = 6
    bpy.context.view_layer.objects.active = body
    body.select_set(True)
    tnode = nodes.new("ShaderNodeTexImage")
    for key, btype, kw in (("albedo", "DIFFUSE", {"pass_filter": {"COLOR"}}), ("rough", "ROUGHNESS", {}),
                           ("normal", "NORMAL", {}), ("emit", "EMIT", {})):
        tnode.image = imgs[key]
        nodes.active = tnode
        bpy.ops.object.bake(type=btype, use_clear=True, **kw)
        imgs[key].filepath_raw = os.path.join(WORK, f'{SPEC["name"]}_{key}.png')
        imgs[key].file_format = "PNG"
        imgs[key].save()

    # swap in the export material: plain glTF-friendly PBR on the baked textures
    nt = chitin.node_tree
    nt.nodes.clear()
    N, Lk = nt.nodes, nt.links
    out = N.new("ShaderNodeOutputMaterial")
    bsdf = N.new("ShaderNodeBsdfPrincipled")
    Lk.new(bsdf.outputs[0], out.inputs[0])


    def img_node(key):
        n = N.new("ShaderNodeTexImage")
        n.image = imgs[key]
        return n


    Lk.new(img_node("albedo").outputs["Color"], bsdf.inputs["Base Color"])
    Lk.new(img_node("rough").outputs["Color"], bsdf.inputs["Roughness"])
    nmap = N.new("ShaderNodeNormalMap")
    Lk.new(img_node("normal").outputs["Color"], nmap.inputs["Color"])
    Lk.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    Lk.new(img_node("emit").outputs["Color"], bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = MAT["chitin"].get("glow_strength", 5.0)
    bsdf.inputs["Metallic"].default_value = 0.0
    for mname, slot in slots.items():
        if mname == "chitin":
            continue
        m = me.materials[slot]
        md = MAT[mname]
        m.node_tree.nodes.clear()
        o = m.node_tree.nodes.new("ShaderNodeOutputMaterial")
        b = m.node_tree.nodes.new("ShaderNodeBsdfPrincipled")
        m.node_tree.links.new(b.outputs[0], o.inputs[0])
        b.inputs["Base Color"].default_value = rgb(md["color"])
        b.inputs["Roughness"].default_value = md.get("rough", 0.15)
        b.inputs["Emission Color"].default_value = rgb(md.get("glow", md["color"]))
        b.inputs["Emission Strength"].default_value = md.get("glow_strength", 0.0)
        if md.get("alpha", 1.0) < 1.0:   # glass: exported as an alpha-blended glTF material
            b.inputs["Alpha"].default_value = md["alpha"]
            m.blend_method = "BLEND"

# ------------------------------------------------------------------ 7. animation

bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode="POSE")
for pb in arm.pose.bones:
    pb.rotation_mode = "QUATERNION"
rest_q = {pb.name: pb.bone.matrix_local.to_quaternion() for pb in arm.pose.bones}
AX = {"pitch": PITCH_AXIS, "yaw": UP, "roll": FWD, "turn": UP}


def clear_pose():
    for pb in arm.pose.bones:
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.location = (0, 0, 0)
        pb.scale = (1, 1, 1)


def apply_pose(pose):
    """pose: bone -> {pitch, yaw, roll (degrees, armature space, about the bone's head), move [x,y,z]}.
    Applied yaw, then pitch, then roll; then `turn`, a second yaw about the up axis that sweeps a
    limb already raised by pitch sideways (yaw on a hanging limb only twists it)."""
    for bname, p in pose.items():
        pb = arm.pose.bones.get(bname)
        if pb is None:
            report["warnings"].append(f"pose names a missing bone: {bname}")
            continue
        R = Quaternion()
        for k in ("yaw", "pitch", "roll", "turn"):
            if p.get(k):
                R = Quaternion(AX[k], math.radians(p[k])) @ R
        M = rest_q[bname]
        pb.rotation_quaternion = M.inverted() @ R @ M
        if "move" in p:
            pb.location = M.inverted() @ bv(p["move"])
        if "scale" in p:     # bone-local: a number, or [across, along the bone, across]
            sc = p["scale"]
            pb.scale = (sc, sc, sc) if not isinstance(sc, list) else tuple(sc)


def _s3(s):
    return list(s) if isinstance(s, list) else [s, s, s]


def lerp_pose(a, b, t):
    out = {}
    for bn in set(a) | set(b):
        pa, pbb = a.get(bn, {}), b.get(bn, {})
        e = {}
        for k in ("pitch", "yaw", "roll", "turn"):
            e[k] = pa.get(k, 0.0) + (pbb.get(k, 0.0) - pa.get(k, 0.0)) * t
        ma, mb = pa.get("move", [0, 0, 0]), pbb.get("move", [0, 0, 0])
        e["move"] = [ma[i] + (mb[i] - ma[i]) * t for i in range(3)]
        if "scale" in pa or "scale" in pbb:
            sa, sb = [_s3(pa.get("scale", 1.0)), _s3(pbb.get("scale", 1.0))]
            e["scale"] = [sa[i] + (sb[i] - sa[i]) * t for i in range(3)]
        out[bn] = e
    return out


def ease(t, kind):
    if kind == "linear":
        return t
    if kind == "in":
        return t * t
    if kind == "out":
        return 1 - (1 - t) * (1 - t)
    return t * t * (3 - 2 * t)


FEET = SPEC.get("feet", [])
bpy.context.view_layer.update()
rest_low = min(min(arm.pose.bones[f].head.z, arm.pose.bones[f].tail.z) for f in FEET) if FEET else 0.0
IGNORE = set(SPEC.get("ground_ignore", [])) | {"root"}
rest_low_all = min(min(pb.head.z, pb.tail.z) for pb in arm.pose.bones if pb.name not in IGNORE)
rest_feet = {f: arm.pose.bones[f].head.copy() for f in FEET}


def ground(mode):
    """Move the root so the body rests on the ground: feet at their rest height, or the lowest bone on it."""
    bpy.context.view_layer.update()
    if mode == "feet" and FEET:
        low = min(min(arm.pose.bones[f].head.z, arm.pose.bones[f].tail.z) for f in FEET)
        dz = rest_low - low
    elif mode == "all":
        low = min(min(pb.head.z, pb.tail.z) for pb in arm.pose.bones if pb.name not in IGNORE)
        dz = max(rest_low_all, 0.04) - low
    else:
        return
    root = arm.pose.bones["root"]
    root.location = rest_q["root"].inverted() @ Vector((0, 0, dz))
    bpy.context.view_layer.update()
    fc = SPEC.get("floor_clamp")
    if fc:   # loose bones (falling shards) rest on the floor instead of sinking through it
        for bn in fc["bones"]:
            pb = arm.pose.bones[bn]
            low = min(pb.head.z, pb.tail.z)
            if low < fc["height"]:
                B = pb.matrix @ pb.matrix_basis.inverted()
                pb.location = pb.location + B.to_3x3().inverted() @ Vector((0, 0, fc["height"] - low))
        bpy.context.view_layer.update()


def gait_pose(g, t):
    pose = {}
    for leg in g["legs"]:
        ph = 2 * math.pi * (t + leg.get("phase", 0.0))
        swing = g["stride"] * math.cos(ph)
        lift = max(0.0, math.sin(ph))
        pose[leg["thigh"]] = {"pitch": swing + g.get("lean", 0.0)}
        pose[leg["shin"]] = {"pitch": -g["knee"] * lift - g.get("knee_base", 0.0)}
        pose[leg["foot"]] = {"pitch": g.get("foot", 10.0) * lift - swing * 0.4 + g.get("knee_base", 0.0) * 0.5}
    for a in g.get("arms", []):
        ph = 2 * math.pi * (t + a.get("phase", 0.0))
        pose[a["bone"]] = {"pitch": a["amp"] * math.cos(ph) + a.get("base", 0.0)}
    for s in g.get("spine", []):
        ph = 2 * math.pi * (t * 2 + s.get("phase", 0.0))
        pose[s["bone"]] = {"yaw": s.get("yaw", 0.0) * math.cos(ph / 2), "pitch": s.get("pitch", 0.0) + s.get("bob", 0.0) * math.cos(ph)}
    for bn, extra in g.get("hold", {}).items():
        pose.setdefault(bn, {}).update(extra)
    return pose


def limb_gait_pose(g, t):
    """Many-legged gait. Each limb swings its root bone forward and back about the up axis
    (yaw) and lifts it sideways (roll) while swinging; the middle and end bones bend the knee."""
    pose = {}
    for leg in g["limbs"]:
        side = 1 if leg["bones"][0].endswith("_L") else -1
        ph = 2 * math.pi * (t + leg.get("phase", 0.0))
        swing = g["swing"] * leg.get("swing_scale", 1.0) * math.cos(ph)
        lift = max(0.0, math.sin(ph))
        b0, b1, b2 = leg["bones"]
        pose[b0] = {"yaw": -side * swing, "roll": side * g["lift"] * lift}
        pose[b1] = {"roll": side * g.get("knee", 0.0) * lift}
        pose[b2] = {"roll": -side * g.get("knee", 0.0) * lift * 0.5}
    for bn, extra in g.get("hold", {}).items():
        pose.setdefault(bn, {}).update(extra)
    for s_ in g.get("sway", []):
        ph = 2 * math.pi * (t * 2 + s_.get("phase", 0.0))
        pose.setdefault(s_["bone"], {}).update({k: s_[k] * math.cos(ph) for k in ("pitch", "yaw", "roll") if k in s_})
    return pose


def pose_at(clip, t):
    """The pose dictionary for a clip at time t (seconds)."""
    if "gait" in clip:
        return gait_pose(clip["gait"], t / clip["length"])
    if "limb_gait" in clip:
        return limb_gait_pose(clip["limb_gait"], t / clip["length"])
    keys = clip["keys"]
    if t <= keys[0]["t"]:
        return keys[0]["pose"]
    for a, b in zip(keys, keys[1:]):
        if a["t"] <= t <= b["t"]:
            u = (t - a["t"]) / max(b["t"] - a["t"], 1e-6)
            return lerp_pose(a["pose"], b["pose"], ease(u, b.get("ease", "smooth")))
    return keys[-1]["pose"]


def set_clip_pose(clip, t):
    clear_pose()
    base = SPEC.get("base_pose", {})
    pose = dict(lerp_pose(base, {}, 0.0)) if base else {}
    for bn, p in pose_at(clip, t).items():
        q = dict(pose.get(bn, {}))
        for k in ("pitch", "yaw", "roll", "turn"):
            q[k] = q.get(k, 0.0) + p.get(k, 0.0)
        if "move" in p:
            q["move"] = p["move"]
        if "scale" in p:
            q["scale"] = p["scale"]
        pose[bn] = q
    apply_pose(pose)
    ground(clip.get("ground", "feet"))


arm.animation_data_create()
clip_info = {}
SCALED = "\"scale\"" in json.dumps(SPEC.get("clips", {}))   # scale tracks only for rigs that use them
for cname, clip in SPEC["clips"].items():
    act = bpy.data.actions.new(cname)
    arm.animation_data.action = act
    frames = max(2, round(clip["length"] * FPS))
    for f in range(frames + 1):
        set_clip_pose(clip, clip["length"] * f / frames)
        for pb in arm.pose.bones:
            pb.keyframe_insert("rotation_quaternion", frame=f + 1)
            pb.keyframe_insert("location", frame=f + 1)
            if SCALED:
                pb.keyframe_insert("scale", frame=f + 1)
    clip_info[cname] = {"frames": frames + 1, "length": clip["length"], "loop": clip.get("loop", False)}
    arm.animation_data.action = None

# ------------------------------------------------------------------ 8. pose checks on the deformed mesh

def deformed(clip, t):
    set_clip_pose(SPEC["clips"][clip], t)
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    ev = body.evaluated_get(dg)
    m = ev.to_mesh()
    co = [v.co.copy() for v in m.vertices]
    polys = [tuple(p.vertices) for p in m.polygons]
    ev.to_mesh_clear()
    return co, polys


def vset(spec_list):
    out = set()
    for s in spec_list:
        if s.startswith("part:"):
            for pn, vs in part_verts.items():
                if fnmatch.fnmatch(pn, s[5:]):
                    out |= vs
        elif s.startswith("bone:"):
            out |= {i for i in verts_in_group(s[5:]) if i not in all_part_verts}
    return out


def check(c):
    co, polys = deformed(c["clip"], c["t"])
    res = {"name": c["name"], "type": c["type"], "clip": c["clip"], "t": c["t"], "evidence": "deterministic"}
    if c["type"] == "clearance":
        A, B = vset(c["a"]), vset(c["b"])
        kd = KDTree(len(B))
        for i in B:
            kd.insert(co[i], i)
        kd.balance()
        d = min(kd.find(co[i])[2] for i in A) if A and B else None
        res.update(measured=round(d, 4) if d is not None else None, min=c["min"], passed=d is not None and d >= c["min"],
                   detail=f"closest distance between {len(A)} and {len(B)} vertices")
    elif c["type"] == "feet_planted":
        bpy.context.view_layer.update()
        lows = {f: round(min(arm.pose.bones[f].head.z, arm.pose.bones[f].tail.z) - rest_low, 4) for f in c["bones"]}
        slip = {f: round((arm.pose.bones[f].head - rest_feet[f]).to_2d().length, 4) for f in c["bones"]}
        worst = max(abs(v) for v in lows.values())
        res.update(measured={"height": lows, "slide": slip}, tolerance=c["tol"], slide_tolerance=c["slide"],
                   passed=worst <= c["tol"] and max(slip.values()) <= c["slide"],
                   detail="each foot's lowest point above its rest height, and how far its ankle slid along the ground")
    elif c["type"] == "drop":
        bpy.context.view_layer.update()
        pb = arm.pose.bones[c["bone"]]
        drop = arm.data.bones[c["bone"]].head_local.z - pb.head.z
        res.update(measured=round(drop, 4), min=c["min"], passed=drop >= c["min"], detail=f'{c["bone"]} lowered from rest')
    elif c["type"] == "visible":
        target = vset(c["part"])
        tris = []
        for p in polys:
            if p[0] in target:
                continue
            for k in range(1, len(p) - 1):
                tris.append((p[0], p[k], p[k + 1]))
        bvh = BVHTree.FromPolygons(co, tris)
        centre = sum((co[i] for i in target), Vector()) / len(target)
        eye = centre + FWD * c.get("distance", 3.0)
        seen = facing = 0
        for i in target:
            if (co[i] - centre).dot(eye - co[i]) <= 0:
                continue   # the core's far side can't be seen anyway
            facing += 1
            d = co[i] - eye
            hit = bvh.ray_cast(eye, d.normalized(), d.length - 0.002)
            if hit[0] is None:
                seen += 1
        frac = seen / max(facing, 1)
        res.update(measured=round(frac, 3), min=c["min"], passed=frac >= c["min"],
                   detail="share of the camera-facing core points with a clear line of sight from the front")
    elif c["type"] == "rigid":
        bad = 0
        for i in vset(c["parts"]):
            ws = [g for g in me.vertices[i].groups if not body.vertex_groups[g.group].name.startswith("part:") and g.weight > 0.001]
            if len(ws) != 1 or abs(ws[0].weight - 1.0) > 0.001:
                bad += 1
        res.update(measured=bad, passed=bad == 0, detail="part vertices not bound 100% to exactly one bone")
    report["checks"].append(res)


arm.animation_data.use_nla = False
for c in SPEC.get("checks", []):
    check(c)
clear_pose()
bpy.context.view_layer.update()
bpy.ops.object.mode_set(mode="OBJECT")

# ------------------------------------------------------------------ 9. export

for cname in SPEC["clips"]:
    tr = arm.animation_data.nla_tracks.new()
    tr.name = cname
    tr.strips.new(cname, 1, bpy.data.actions[cname])
arm.animation_data.use_nla = True
arm.animation_data.action = None
# the part:* groups are bookkeeping only; drop them so they don't reach the game
for g in list(body.vertex_groups):
    if g.name.startswith("part:"):
        body.vertex_groups.remove(g)
unweighted = sum(1 for v in me.vertices if not any(g.weight > 0.001 for g in v.groups))
bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=True, export_animations=True,
                          export_animation_mode="NLA_TRACKS", export_yup=True, export_image_format="JPEG",
                          export_image_quality=90, export_apply=False,
                          # clips start at frame 1; without this each one opens with a 1/24 s hold.
                          # On for slots-mode rigs only, so existing creatures re-forge byte-identical.
                          export_anim_slide_to_zero=SURFACE == "slots")
report.update({
    "tris": sum(len(p.vertices) - 2 for p in me.polygons), "verts": len(me.vertices),
    "bones": [[b.name, b.parent.name if b.parent else ""] for b in arm_data.bones],
    "unweighted_verts": unweighted, "materials": list(slots), "clips": clip_info,
    "parts": {n: len(v) for n, v in part_verts.items()}, "texture_size": size,
    "hands": len(SPEC.get("digits", [])),
    "size": [round(body.dimensions.x, 3), round(body.dimensions.z, 3), round(body.dimensions.y, 3)],
})
print("FORGE_REPORT " + json.dumps(report))
