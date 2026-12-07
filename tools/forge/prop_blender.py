# SPDX-License-Identifier: GPL-3.0-or-later
# Current Creature Forge, hard-surface prop back end (guns, tools, pickups). Imports Blender's
# Python API (bpy), so it is GPL-3.0-or-later, kept apart from the MIT code. Its output is not
# covered by the GPL. Run through tools/forge/forge.py (a definition with "kind": "prop").
#
#   blender -b --factory-startup --python prop_blender.py -- DEFINITION.json OUT.glb WORKDIR
#
# Prop space is the space the game holds the prop in: metres, +X right, +Y up, muzzle / front
# toward -Z. Side-view outlines are written as [u, v]: u = distance forward (toward -Z), v = up.
import bpy, bmesh, json, sys, math, os
from mathutils import Vector, Matrix

argv = sys.argv[sys.argv.index("--") + 1:]
SPEC = json.load(open(argv[0]))
OUT = argv[1]
report = {"name": SPEC["name"], "kind": "prop", "blender": bpy.app.version_string, "checks": [], "warnings": []}
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
OFF = SPEC.get("offset", [0, 0, 0])


def P(x, y, z):
    """Prop space (Y up, -Z forward) -> Blender (Z up, -Y forward)."""
    x, y, z = x + OFF[0], y + OFF[1], z + OFF[2]
    return Vector((x, -z, y))


def side(u, v, x):
    return P(x, v, -u)


def rgb(h):
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c) + (1.0,)


# ------------------------------------------------------------------ materials

mats = {}
for name, m in SPEC["materials"].items():
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    b = mat.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = rgb(m["color"])
    b.inputs["Metallic"].default_value = m.get("metal", 0.0)
    b.inputs["Roughness"].default_value = m.get("rough", 0.5)
    if m.get("glow", 0):
        b.inputs["Emission Color"].default_value = rgb(m.get("glow_color", m["color"]))
        b.inputs["Emission Strength"].default_value = m["glow"]
    elif "glow_color" in m:          # dark at rest; the game turns its glow up (heat)
        b.inputs["Emission Color"].default_value = rgb(m["glow_color"])
        b.inputs["Emission Strength"].default_value = 0.0
    if m.get("alpha", 1.0) < 1.0:   # glass: exported as an alpha-blended glTF material
        b.inputs["Alpha"].default_value = m["alpha"]
        mat.blend_method = "BLEND"
    mats[name] = mat

# ------------------------------------------------------------------ shape builders (into a bmesh)


def extrude_poly(bm, pts, x1):
    """A closed outline (Blender points, all at one X) extruded along X to x1. The caps are
    tessellated with mathutils (Blender's own n-gon ear clip fills in concave notches)."""
    from mathutils.geometry import tessellate_polygon
    a = [bm.verts.new(p) for p in pts]
    b = [bm.verts.new(Vector((x1, p.y, p.z))) for p in pts]
    n = len(pts)
    for i, j, k in tessellate_polygon([[Vector((p.y, p.z, 0.0)) for p in pts]]):
        bm.faces.new((a[i], a[j], a[k]))
        bm.faces.new((b[k], b[j], b[i]))
    for k in range(n):
        bm.faces.new((a[k], b[k], b[(k + 1) % n], a[(k + 1) % n]))


def profile(bm, p):
    t = p["thickness"]
    cx = p.get("x", 0.0)
    pts = [side(u, v, cx - t / 2) for u, v in p["points"]]
    extrude_poly(bm, pts, cx + t / 2 + OFF[0])


def strip(bm, p):
    """A bent bar along a side-view polyline (trigger guards, triggers, hooks)."""
    w, t = p["width"], p["thickness"]
    pts = [Vector(q) for q in p["points"]]
    left, right = [], []
    for k, q in enumerate(pts):
        a = pts[max(k - 1, 0)]
        b = pts[min(k + 1, len(pts) - 1)]
        d = (b - a).normalized()
        n = Vector((-d.y, d.x)) * (w / 2)
        left.append(q + n)
        right.append(q - n)
    outline = left + list(reversed(right))
    cx = p.get("x", 0.0)
    extrude_poly(bm, [side(q.x, q.y, cx - t / 2) for q in outline], cx + t / 2 + OFF[0])


def box(bm, p):
    c, s = p["at"], p["size"]
    m = Matrix.Translation(P(*c)) @ Matrix.Diagonal((s[0], s[2], s[1], 1.0))
    bmesh.ops.create_cube(bm, size=1.0, matrix=m)


AXIS = {"z": Matrix.Rotation(math.radians(90), 4, "X"), "x": Matrix.Rotation(math.radians(90), 4, "Y"),
        "y": Matrix.Identity(4)}


def cylinder(bm, p):
    """Along the prop's Z axis (front to back) unless "axis" is "x" or "y", centred at "at".
    "spin" turns it about its own axis in degrees (to sit a flat side up)."""
    c = P(*p["at"])
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=p.get("sides", 16), radius1=p["radius"],
                          radius2=p.get("radius2", p["radius"]), depth=p["length"],
                          matrix=Matrix.Translation(c) @ AXIS[p.get("axis", "z")] @ Matrix.Rotation(math.radians(p.get("spin", 0)), 4, "Z"))


def tube(bm, p):
    """A hollow ring along the prop's Z axis (cage rings, collars): outer and inner radius."""
    c, n, L = P(*p["at"]), p.get("sides", 20), p["length"]
    ro, ri = p["radius"], p["inner"]
    ring = lambda r, y: [bm.verts.new(c + Vector((math.cos(2 * math.pi * i / n) * r, y, math.sin(2 * math.pi * i / n) * r))) for i in range(n)]
    of, ob, inf, ib = ring(ro, -L / 2), ring(ro, L / 2), ring(ri, -L / 2), ring(ri, L / 2)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((of[i], ob[i], ob[j], of[j]))
        bm.faces.new((inf[j], ib[j], ib[i], inf[i]))
        bm.faces.new((of[j], inf[j], inf[i], of[i]))
        bm.faces.new((ob[i], ib[i], ib[j], ob[j]))


def prism(bm, p):
    """A long faceted crystal along Z: an n-sided prism with a pointed front tip and a short back
    point. Placed in a ring around the Z axis with "count"/"radius"/"phase" (a lens rotor), or
    once at "at"."""
    c0 = P(*p["at"])
    n, r, L = p.get("sides", 6), p["radius"], p["length"]
    tipL, tailL = p.get("tip", r * 2.5), p.get("tail_tip", r * 0.8)
    for k in ([p["only"]] if "only" in p else range(p.get("count", 1))):
        a = 2 * math.pi * k / p.get("count", 1) + math.radians(p.get("phase", 0))
        c = c0 + Vector((math.cos(a), 0, math.sin(a))) * p.get("ring", 0.0)
        front = [bm.verts.new(c + Vector((math.cos(2 * math.pi * i / n + math.pi / n) * r, -L / 2, math.sin(2 * math.pi * i / n + math.pi / n) * r))) for i in range(n)]
        back = [bm.verts.new(c + Vector((math.cos(2 * math.pi * i / n + math.pi / n) * r, L / 2, math.sin(2 * math.pi * i / n + math.pi / n) * r))) for i in range(n)]
        tip = bm.verts.new(c + Vector((0, -L / 2 - tipL, 0)))
        tail = bm.verts.new(c + Vector((0, L / 2 + tailL, 0)))
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((front[i], back[i], back[j], front[j]))
            bm.faces.new((front[j], tip, front[i]))
            bm.faces.new((back[i], tail, back[j]))


def ring_boxes(bm, p):
    """Boxes spaced around the Z axis (glow strips on a cylinder)."""
    c = P(*p["at"])
    for k in ([p["only"]] if "only" in p else range(p["count"])):
        a = 2 * math.pi * k / p["count"] + math.radians(p.get("phase", 0))
        r = p["radius"]
        s = p["size"]   # [tangential, radial, length]
        m = (Matrix.Translation(c + Vector((math.cos(a) * r, 0, math.sin(a) * r))) @
             Matrix.Rotation(-a, 4, "Y") @ Matrix.Diagonal((s[1], s[2], s[0], 1.0)))
        bmesh.ops.create_cube(bm, size=1.0, matrix=m)


def hex_cells(bm, p):
    """Hexagonal crystal prisms set into a face, in a ring around the Z axis."""
    c = P(*p["at"])
    for k in ([p["only"]] if "only" in p else range(p["count"])):
        a = 2 * math.pi * k / p["count"] + math.radians(p.get("phase", 30))
        cc = c + Vector((math.cos(a) * p["radius"], 0, math.sin(a) * p["radius"]))
        bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=6, radius1=p["cell"], radius2=p["cell"] * 0.82,
                              depth=p["depth"], matrix=Matrix.Translation(cc) @ Matrix.Rotation(math.radians(90 if p.get("face", "front") == "front" else -90), 4, "X") @ Matrix.Rotation(math.radians(30), 4, "Z"))


def crystal(bm, p):
    """A diamond: two pyramids base to base, long axis along Z."""
    c, L, r = P(*p["at"]), p["length"], p["radius"]
    sides = p.get("sides", 4)
    tip = bm.verts.new(c + Vector((0, -L / 2, 0)))
    tail = bm.verts.new(c + Vector((0, L / 2 * p.get("tail", 0.7), 0)))
    ring = [bm.verts.new(c + Vector((math.cos(2 * math.pi * k / sides) * r * p.get("wide", 1.0), 0, math.sin(2 * math.pi * k / sides) * r)))
            for k in range(sides)]
    for k in range(sides):
        bm.faces.new((ring[k], ring[(k + 1) % sides], tip))
        bm.faces.new((ring[(k + 1) % sides], ring[k], tail))


def ball(bm, p):
    """An ellipsoid (knuckles, a palm, fingertips): "radii" along the prop's x, y, z."""
    rx, ry, rz = p["radii"]
    bmesh.ops.create_uvsphere(bm, u_segments=p.get("sides", 12), v_segments=p.get("rings", 8), radius=1.0,
                              matrix=Matrix.Translation(P(*p["at"])) @ Matrix.Diagonal((rx, rz, ry, 1.0)))


BUILD = {"profile": profile, "ball": ball, "strip": strip, "box": box, "cylinder": cylinder, "ring_boxes": ring_boxes,
         "hex_cells": hex_cells, "crystal": crystal, "prism": prism, "tube": tube}

# ------------------------------------------------------------------ nodes: one object per moving piece

objects = []
tri_total = 0
for node, ndef in SPEC["nodes"].items():
    pivot = P(*ndef.get("pivot", [0, 0, 0]))
    me = bpy.data.meshes.new(node)
    bm = bmesh.new()
    slot_of = {}
    face_mat = []
    for p in ndef["parts"]:
        before = set(bm.faces)
        BUILD[p["type"]](bm, p)
        mname = p["material"]
        if mname not in slot_of:
            slot_of[mname] = len(slot_of)
        for f in bm.faces:
            if f not in before:
                f.material_index = slot_of[mname]
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bmesh.ops.translate(bm, verts=bm.verts, vec=-pivot)
    bm.to_mesh(me)
    bm.free()
    for mname, i in sorted(slot_of.items(), key=lambda kv: kv[1]):
        me.materials.append(mats[mname])
    ob = bpy.data.objects.new(node, me)
    ob.location = pivot
    scene.collection.objects.link(ob)
    bev = ob.modifiers.new("bevel", "BEVEL")
    bev.width = SPEC.get("bevel", 0.0012)
    bev.segments = 2
    bev.limit_method = "ANGLE"
    bev.angle_limit = math.radians(35)
    bev.harden_normals = True
    me.use_auto_smooth = True
    me.auto_smooth_angle = math.radians(35)
    objects.append(ob)
    dg = bpy.context.evaluated_depsgraph_get()
    ev = ob.evaluated_get(dg).to_mesh()
    tri_total += sum(len(pl.vertices) - 2 for pl in ev.polygons)
    ob.evaluated_get(dg).to_mesh_clear()

# parents: moving pieces hang off the frame (or the node named in "parent"), so they move together
root = next(o for o in objects if o.name == SPEC.get("root", objects[0].name))
by_name = {o.name: o for o in objects}
for o in objects:
    if o is not root:
        mw = o.matrix_world.copy()
        o.parent = by_name[SPEC["nodes"][o.name].get("parent", root.name)]
        o.matrix_world = mw
for name, pos in SPEC.get("markers", {}).items():
    e = bpy.data.objects.new(name, None)
    e.location = P(*pos)
    scene.collection.objects.link(e)
    e.parent = root
    e.matrix_parent_inverse = root.matrix_world.inverted()

# ------------------------------------------------------------------ checks and export

bpy.context.view_layer.update()
lo = Vector((1e9,) * 3)
hi = Vector((-1e9,) * 3)
for o in objects:
    for c in o.bound_box:
        w = o.matrix_world @ Vector(c)
        lo = Vector(map(min, lo, w))
        hi = Vector(map(max, hi, w))
size = [round(hi.x - lo.x, 3), round(hi.z - lo.z, 3), round(hi.y - lo.y, 3)]   # prop x, y (up), z (length)
for c in SPEC.get("checks", []):
    if c["type"] == "size":
        k = c["axis"]
        v = size["xyz".index(k)]
        report["checks"].append({"name": c["name"], "measured": v, "range": c["range"], "passed": c["range"][0] <= v <= c["range"][1]})
    elif c["type"] == "tris":
        report["checks"].append({"name": c["name"], "measured": tri_total, "max": c["max"], "passed": tri_total <= c["max"]})
for o in objects:
    o.select_set(True)
for o in scene.objects:
    o.select_set(True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
                          export_animations=False)
report.update({"tris": tri_total, "nodes": [o.name for o in objects], "markers": list(SPEC.get("markers", {})),
               "size": size, "materials": list(mats), "bones": [], "clips": {}, "unweighted_verts": 0})
print("FORGE_REPORT " + json.dumps(report))
