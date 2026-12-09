# SPDX-License-Identifier: GPL-3.0-or-later
# Current modular kit (AD-009), Blender back end. Imports Blender's Python API (bpy), so this
# file is GPL-3.0-or-later, separately from the rest of The Current (MIT). Its outputs (glTF,
# masks, the .blend) are not covered by the GPL.
#
# Run through art/tools/forge_kit.py:
#   blender -b --factory-startup --python forge_kit_blender.py -- RECIPE.json OUT_DIR
#
# Builds each piece from bevelled blocks with bmesh, all sizes from the recipe. UV1 is physical
# (1 UV unit = 1 m) with a seeded offset per block, flagstone or plank; UV2 is a unique unwrap
# for the weathering mask, which Cycles bakes from edge, cavity and ground terms. Exports one
# GLB per piece (render mesh plus "-convcolonly" collision boxes, which Godot turns into static
# collision) and an asymmetric axis marker; checks the geometry; writes geometry_report.json.
import struct
import bpy, bmesh, json, math, os, sys, random
import numpy as np
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
RECIPE_PATH, OUT = argv[0], argv[1]
R = json.load(open(RECIPE_PATH))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import material_kinds as mk        # MIT: write_png

MATS = ["limestone", "oak", "brushed_steel"]
report = {"recipe": os.path.basename(RECIPE_PATH), "blender": bpy.app.version_string, "pieces": {}, "checks": []}


def check(name, ok, detail):
    report["checks"].append({"check": name, "pass": bool(ok), "detail": detail})
    print("  %s %s: %s" % ("ok  " if ok else "FAIL", name, detail))


bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.seed = 0
scene.cycles.use_denoising = False
for name in MATS:
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.diffuse_color = {"limestone": (0.6, 0.57, 0.5, 1), "oak": (0.45, 0.32, 0.18, 1), "brushed_steel": (0.56, 0.57, 0.58, 1)}[name]


# --- building blocks ------------------------------------------------------------------------
class Builder:
    """Collects boxes and cylinders into one bmesh; tags each face with a material index, a part
    index (for the UV offset) and whether the part's grain runs vertically."""

    def __init__(self):
        self.bm = bmesh.new()
        self.mat = self.bm.faces.layers.int.new("mat")
        self.part = self.bm.faces.layers.int.new("part")
        self.vert_grain = self.bm.faces.layers.int.new("vgrain")
        self.cyl = self.bm.faces.layers.int.new("cyl")
        self.parts = 0

    def _tag(self, faces, mat, vgrain=False, cyl=False):
        for f in faces:
            f[self.mat] = mat
            f[self.part] = self.parts
            f[self.vert_grain] = int(vgrain)
            f[self.cyl] = int(cyl)
        self.parts += 1

    def box(self, lo, hi, mat, bevel=0.0, vgrain=False):
        lo, hi = Vector(lo), Vector(hi)
        size = hi - lo
        if min(size) <= 1e-6:
            return
        tmp = bmesh.new()
        bmesh.ops.create_cube(tmp, size=1.0)
        for v in tmp.verts:
            v.co = Vector((lo.x + (v.co.x + 0.5) * size.x, lo.y + (v.co.y + 0.5) * size.y, lo.z + (v.co.z + 0.5) * size.z))
        if bevel > 0:
            b = min(bevel, 0.45 * min(size))
            bmesh.ops.bevel(tmp, geom=list(tmp.edges) + list(tmp.verts), offset=b, segments=1, affect="EDGES", profile=0.5)
        self._merge(tmp, mat, vgrain)

    def cylinder_x(self, x0, x1, radius, segments, mat, bevel=0.0):
        tmp = bmesh.new()
        bmesh.ops.create_cone(tmp, cap_ends=True, cap_tris=False, segments=segments, radius1=radius, radius2=radius, depth=x1 - x0)
        for v in tmp.verts:                       # cone axis is Z; turn it to X
            v.co = Vector((v.co.z + (x0 + x1) / 2.0, v.co.x, v.co.y))
        # orient every face away from the cylinder's centre (create_cone's winding, and Blender's
        # recalculation of it, can leave the sides facing in)
        centre = Vector(((x0 + x1) / 2.0, 0.0, 0.0))
        tmp.normal_update()
        flip = [f for f in tmp.faces if f.normal.dot(f.calc_center_median() - centre) < 0]
        if flip:
            bmesh.ops.reverse_faces(tmp, faces=flip)
        tmp.normal_update()
        if bevel > 0:
            rim = [e for e in tmp.edges if len(e.link_faces) == 2 and abs(e.link_faces[0].normal.dot(e.link_faces[1].normal)) < 0.5]
            bmesh.ops.bevel(tmp, geom=rim, offset=bevel, segments=1, affect="EDGES", profile=0.5)
        self._merge(tmp, mat, False, cyl=True)

    def _merge(self, tmp, mat, vgrain, cyl=False):
        tmp.normal_update()
        vmap = {v: self.bm.verts.new(v.co) for v in tmp.verts}
        faces = [self.bm.faces.new([vmap[v] for v in f.verts]) for f in tmp.faces]
        tmp.free()
        self._tag(faces, mat, vgrain, cyl)


def rect_minus(r, hole):
    """Axis-aligned rectangle r = (x0, z0, x1, z1) minus hole; returns the remaining rectangles."""
    x0, z0, x1, z1 = r
    hx0, hz0, hx1, hz1 = hole
    if hx1 <= x0 or hx0 >= x1 or hz1 <= z0 or hz0 >= z1:
        return [r]
    out = []
    if hx0 > x0: out.append((x0, z0, hx0, z1))
    if hx1 < x1: out.append((hx1, z0, x1, z1))
    cx0, cx1 = max(x0, hx0), min(x1, hx1)
    if hz1 < z1: out.append((cx0, hz1, cx1, z1))
    if hz0 > z0: out.append((cx0, z0, cx1, hz0))
    return [o for o in out if o[2] - o[0] > 1e-6 and o[3] - o[1] > 1e-6]


def build_wall(spec, door):
    b = Builder()
    W, H = spec["dimensions_m"][:2]
    T = spec.get("thickness_m", spec["dimensions_m"][2])      # the stone; a door frame may stand proud of it
    j, bev, course, block = spec["joint_m"], spec["bevel_m"], spec["courses_m"], spec["block_m"]
    hole = None
    if door:
        ow, oh = spec["opening_m"]
        fw, fd = spec["frame_m"]
        ox0, ox1 = (W - ow) / 2.0, (W + ow) / 2.0
        hole = (ox0 - fw, 0.0, ox1 + fw, oh + fw)
    # core slab, recessed 1 cm behind the stone faces: the joints read as recesses, not holes
    core = [(0.0, 0.0, W, H)] if not hole else rect_minus((0.0, 0.0, W, H), hole)
    for x0, z0, x1, z1 in core:
        b.box((x0, -T / 2 + 0.01, z0), (x1, T / 2 - 0.01, z1), 0)
    n = int(round(H / course))
    for c in range(n):
        z0, z1 = c * course, (c + 1) * course
        off = 0.0 if c % 2 == 0 else block / 2.0
        xs = sorted({0.0, W} | {off + k * block for k in range(-1, int(W / block) + 2) if 0.0 < off + k * block < W})
        for x0, x1 in zip(xs, xs[1:]):
            pieces = [(x0, z0, x1, z1)] if not hole else rect_minus((x0, z0, x1, z1), hole)
            for px0, pz0, px1, pz1 in pieces:
                # a joint is shared by two neighbours: each keeps half of it, also at the piece's
                # outer edges, so chained walls meet with a full joint
                b.box((px0 + j / 2, -T / 2, pz0 + j / 2), (px1 - j / 2, T / 2, pz1 - j / 2), 0, bev)
    if door:
        fd2 = fd / 2.0
        b.box((ox0 - fw, -fd2, 0.0), (ox0, fd2, oh), 1, 0.004, vgrain=True)
        b.box((ox1, -fd2, 0.0), (ox1 + fw, fd2, oh), 1, 0.004, vgrain=True)
        b.box((ox0 - fw, -fd2, oh), (ox1 + fw, fd2, oh + fw), 1, 0.004)
    cols = [((0, -T / 2, 0), (W, T / 2, H))] if not door else [
        ((0, -T / 2, 0), (ox0, T / 2, H)), ((ox1, -T / 2, 0), (W, T / 2, H)), ((ox0, -T / 2, oh), (ox1, T / 2, H))]
    return b, cols


def build_floor(spec):
    b = Builder()
    W, Th, D = spec["dimensions_m"]
    j, bev, f = spec["joint_m"], spec["bevel_m"], spec["flag_m"]
    b.box((0, -D, -Th + 0.002), (W, 0, -j), 0)            # core under the joints (2 mm up: no shared faces)
    for ix in range(int(W / f)):
        for iy in range(int(D / f)):
            b.box((ix * f + j / 2, -(iy + 1) * f + j / 2, -Th), ((ix + 1) * f - j / 2, -iy * f - j / 2, 0.0), 0, bev)
    return b, [((0, -D, -Th), (W, 0, 0))]


def build_crate(spec):
    b = Builder()
    s = spec["dimensions_m"][0] / 2.0
    p, gap, bev = spec["plank_m"], spec["plank_gap_m"], spec["bevel_m"]
    post, th = spec["frame_m"]
    H = 2 * s
    b.box((-s + th, -s + th, th), (s - th, s - th, H - th), 1)          # inner box closes the gaps
    b.box((-s, -s, 0.0), (s, s, th), 1, bev)                              # bottom board
    for sx in (-1, 1):
        for sy in (-1, 1):
            x0, x1 = sorted((sx * s, sx * (s - post)))
            y0, y1 = sorted((sy * s, sy * (s - post)))
            b.box((x0, y0, th), (x1, y1, H - th), 1, bev, vgrain=True)    # corner posts
    n = int(round((H - 2 * th) / p))
    ph = (H - 2 * th) / n
    for k in range(n):
        z0, z1 = th + k * ph + gap / 2, th + (k + 1) * ph - gap / 2
        for sy in (-1, 1):                                               # front and back, along X
            y0, y1 = sorted((sy * s, sy * (s - th)))
            b.box((-s + post, y0, z0), (s - post, y1, z1), 1, bev)
        for sx in (-1, 1):                                               # sides, along Y
            x0, x1 = sorted((sx * s, sx * (s - th)))
            b.box((x0, -s + post, z0), (x1, s - post, z1), 1, bev)
    m = int(round(2 * s / p))
    pw = 2 * s / m
    for k in range(m):                                                   # lid planks, along X
        b.box((-s, -s + k * pw + gap / 2, H - th), (s, -s + (k + 1) * pw - gap / 2, H), 1, bev)
    return b, [((-s, -s, 0), (s, s, H))]


def build_pipe(spec):
    b = Builder()
    L = spec["dimensions_m"][0]
    r, R2, f, seg, bev = spec["radius_m"], spec["flange_radius_m"], spec["flange_m"], spec["segments"], spec["bevel_m"]
    b.cylinder_x(f * 0.5, L - f * 0.5, r, seg, 2)
    b.cylinder_x(0.0, f, R2, seg, 2, bev)
    b.cylinder_x(L - f, L, R2, seg, 2, bev)
    return b, [((0, -R2, -R2), (L, R2, R2))]


# --- UVs, object, mask --------------------------------------------------------------------------
def uv1(bm, b, seed):
    """Physical UVs, 1 unit = 1 m. Flat faces project along their dominant axis; cylinders
    unwrap round their axis (U along the pipe, so brushed grain and anisotropy follow it)."""
    rng = random.Random(seed)
    offsets = [(rng.random() * 4.0, rng.random() * 4.0) for _ in range(b.parts)]
    uv = bm.loops.layers.uv.new("UV1")
    for f in bm.faces:
        n = f.normal
        ou, ov = offsets[f[b.part]]
        if f[b.cyl] and abs(n.x) < 0.7:
            c = f.calc_center_median()
            ac = math.atan2(c.z, c.y)
            for l in f.loops:
                a = math.atan2(l.vert.co.z, l.vert.co.y)
                while a - ac > math.pi: a -= 2 * math.pi
                while a - ac < -math.pi: a += 2 * math.pi
                rr = math.hypot(l.vert.co.y, l.vert.co.z)
                l[uv].uv = (l.vert.co.x + ou, a * rr + ov)
            continue
        ax = max(range(3), key=lambda i: abs(n[i]))
        for l in f.loops:
            p = l.vert.co
            if ax == 1:
                u, v = (p.x if n.y < 0 else -p.x), p.z
            elif ax == 0:
                u, v = (p.y if n.x > 0 else -p.y), p.z
            else:
                u, v = p.x, (p.y if n.z > 0 else -p.y)
            if f[b.vert_grain]:
                u, v = v, u
            l[uv].uv = (u + ou, v + ov)
    return uv


def make_object(name, b, seed):
    bm = b.bm
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bm.normal_update()
    uv1(bm, b, seed)
    for f in bm.faces:
        f.material_index = f[b.mat]
    for lay in (b.mat, b.part, b.vert_grain, b.cyl):
        bm.faces.layers.int.remove(lay)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    me.uv_layers.new(name="UV2")
    ob = bpy.data.objects.new(name, me)
    scene.collection.objects.link(ob)
    for mname in MATS:
        ob.data.materials.append(bpy.data.materials[mname])
    # drop unused material slots, keeping the order of the rest
    # (materials.clear() resets every polygon's index, so the indices are remapped afterwards)
    idx = [p.material_index for p in me.polygons]
    used = sorted(set(idx))
    remap = {old: new for new, old in enumerate(used)}
    me.materials.clear()
    for i in used:
        me.materials.append(bpy.data.materials[MATS[i]])
    me.polygons.foreach_set("material_index", [remap[i] for i in idx])
    me.update()
    return ob


def unwrap_uv2(ob):
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    ob.data.uv_layers.active = ob.data.uv_layers["UV2"]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.02, area_weight=1.0, scale_to_bounds=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    ob.data.uv_layers.active = ob.data.uv_layers["UV1"]
    ob.data.uv_layers["UV1"].active_render = True


def bake_mask(ob, size, samples):
    """R edge wear, G cavity, B ground grime, all times a low-frequency breakup; baked to UV2."""
    mat = bpy.data.materials.new("wear_mask_bake")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    N = lambda kind, **kw: _node(nt, kind, **kw)
    geo = N("ShaderNodeNewGeometry")
    bevel = N("ShaderNodeBevel", samples=8)
    bevel.inputs["Radius"].default_value = 0.02
    dot = N("ShaderNodeVectorMath", operation="DOT_PRODUCT")
    nt.links.new(bevel.outputs["Normal"], dot.inputs[0])
    nt.links.new(geo.outputs["Normal"], dot.inputs[1])
    edge = _math(nt, "MULTIPLY", _math(nt, "SUBTRACT", 1.0, dot.outputs["Value"]), 12.0, clamp=True)
    ao = N("ShaderNodeAmbientOcclusion", samples=16, only_local=False)
    ao.inputs["Distance"].default_value = 0.15
    exposed = _math(nt, "POWER", ao.outputs["AO"], 2.0)
    edge = _math(nt, "MULTIPLY", edge, exposed)                   # convex, exposed edges wear
    cavity = _math(nt, "SUBTRACT", 1.0, ao.outputs["AO"])
    cavity = _math(nt, "MULTIPLY", cavity, 1.6, clamp=True)
    sep = N("ShaderNodeSeparateXYZ")
    tc = N("ShaderNodeTexCoord")
    nt.links.new(tc.outputs["Object"], sep.inputs[0])
    zmin = min(v.co.z for v in ob.data.vertices)
    ground = N("ShaderNodeMapRange", clamp=True)
    nt.links.new(sep.outputs["Z"], ground.inputs["Value"])
    ground.inputs["From Min"].default_value = zmin
    ground.inputs["From Max"].default_value = zmin + 0.6
    ground.inputs["To Min"].default_value = 1.0
    ground.inputs["To Max"].default_value = 0.0
    noise = N("ShaderNodeTexNoise")
    nt.links.new(tc.outputs["Object"], noise.inputs["Vector"])
    noise.inputs["Scale"].default_value = 3.0
    noise.inputs["Detail"].default_value = 4.0
    brk = N("ShaderNodeMapRange", clamp=True)
    nt.links.new(noise.outputs["Fac"], brk.inputs["Value"])
    brk.inputs["From Min"].default_value, brk.inputs["From Max"].default_value = 0.35, 0.65
    brk.inputs["To Min"].default_value, brk.inputs["To Max"].default_value = 0.25, 1.0
    col = N("ShaderNodeCombineColor")
    for i, s in enumerate((edge, cavity, ground.outputs["Result"])):
        nt.links.new(_math(nt, "MULTIPLY", s, brk.outputs["Result"]), col.inputs[i])
    emit = N("ShaderNodeEmission")
    nt.links.new(col.outputs[0], emit.inputs["Color"])
    out = N("ShaderNodeOutputMaterial")
    nt.links.new(emit.outputs[0], out.inputs["Surface"])
    img = bpy.data.images.new("mask_" + ob.name, size, size, alpha=False, float_buffer=True)
    img.colorspace_settings.name = "Non-Color"
    tex = N("ShaderNodeTexImage")
    tex.image = img
    nt.nodes.active = tex
    saved = list(ob.data.materials)
    saved_idx = [p.material_index for p in ob.data.polygons]   # clear() resets them
    ob.data.materials.clear()
    ob.data.materials.append(mat)
    ob.data.uv_layers.active = ob.data.uv_layers["UV2"]
    scene.cycles.samples = samples
    scene.render.bake.margin = 8
    scene.render.bake.margin_type = "EXTEND"
    scene.render.bake.use_clear = True
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.bake(type="EMIT")
    px = np.empty(size * size * 4, dtype=np.float32)
    img.pixels.foreach_get(px)
    ob.data.materials.clear()
    for m in saved:
        ob.data.materials.append(m)
    ob.data.polygons.foreach_set("material_index", saved_idx)
    ob.data.update()
    ob.data.uv_layers.active = ob.data.uv_layers["UV1"]
    bpy.data.images.remove(img)
    bpy.data.materials.remove(mat)
    return px.reshape(size, size, 4)[::-1, :, :3].astype(np.float64)


def _node(nt, kind, **props):
    n = nt.nodes.new(kind)
    for k, v in props.items():
        setattr(n, k, v)
    return n


def _math(nt, op, a, b=0.0, clamp=False):
    n = nt.nodes.new("ShaderNodeMath")
    n.operation = op
    n.use_clamp = clamp
    for i, x in enumerate((a, b)):
        if isinstance(x, (int, float)):
            n.inputs[i].default_value = x
        else:
            nt.links.new(x, n.inputs[i])
    return n.outputs[0]


# --- checks ---------------------------------------------------------------------------------------
def godot_aabb(ob):
    """AABB in Godot axes (x, y up, z = -Blender y)."""
    co = np.array([v.co[:] for v in ob.data.vertices])
    g = np.stack([co[:, 0], co[:, 2], -co[:, 1]], axis=1)
    return g.min(axis=0), g.max(axis=0)


def raster_overlap(tris, n):
    """Pixels of an n x n grid covered (at their centres) by more than one UV2 triangle."""
    cover = np.zeros((n, n), dtype=np.int32)
    ys, xs = np.mgrid[0:n, 0:n]
    cx, cy = (xs + 0.5) / n, (ys + 0.5) / n
    for t in tris:
        (x0, y0), (x1, y1), (x2, y2) = t
        lo_x, hi_x = max(int(min(x0, x1, x2) * n) - 1, 0), min(int(max(x0, x1, x2) * n) + 2, n)
        lo_y, hi_y = max(int(min(y0, y1, y2) * n) - 1, 0), min(int(max(y0, y1, y2) * n) + 2, n)
        if lo_x >= hi_x or lo_y >= hi_y:
            continue
        px, py = cx[lo_y:hi_y, lo_x:hi_x], cy[lo_y:hi_y, lo_x:hi_x]
        d = (y1 - y2) * (x0 - x2) + (x2 - x1) * (y0 - y2)
        if abs(d) < 1e-14:
            continue
        a = ((y1 - y2) * (px - x2) + (x2 - x1) * (py - y2)) / d
        bb = ((y2 - y0) * (px - x2) + (x0 - x2) * (py - y2)) / d
        inside = (a > 1e-9) & (bb > 1e-9) & (1 - a - bb > 1e-9)
        cover[lo_y:hi_y, lo_x:hi_x] += inside
    return int((cover > 1).sum()), int((cover > 0).sum())


def boundary_profile(ob, axis, value, tol=1e-5):
    co = np.array([v.co[:] for v in ob.data.vertices])
    sel = np.abs(co[:, axis] - value) < tol
    other = [i for i in range(3) if i != axis]
    return sorted(tuple(np.round(p, 5)) for p in co[sel][:, other])


def check_piece(name, ob, spec):
    c = name + ": "
    me = ob.data
    co = np.array([v.co[:] for v in me.vertices])
    check(c + "vertices are finite", np.isfinite(co).all(), "%d vertices" % len(co))
    me.calc_loop_triangles()
    tris = len(me.loop_triangles)
    areas = np.array([p.area for p in me.polygons])
    check(c + "no degenerate faces", (areas > 1e-9).all(), "smallest face %.2e m2, %d triangles" % (areas.min(), tris))
    bm = bmesh.new()
    bm.from_mesh(me)
    before = [f.normal.copy() for f in bm.faces]
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    flipped = sum(1 for f, n in zip(bm.faces, before) if f.normal.dot(n) < 0)
    vol = bm.calc_volume(signed=True)
    bm.free()
    check(c + "normals face outward", flipped == 0 and vol > 0, "%d flipped, signed volume %.4f m3" % (flipped, vol))
    used = sorted({me.materials[p.material_index].name for p in me.polygons})
    check(c + "surfaces use the recipe's materials", used == sorted(spec["materials"]),
          "%s, recipe %s" % (", ".join(used), ", ".join(spec["materials"])))
    lo, hi = godot_aabb(ob)
    size = hi - lo
    want = np.array(spec["dimensions_m"], dtype=float)
    check(c + "size is the recipe's (Godot axes)", np.allclose(size, want, atol=1e-4),
          "%s m, recipe %s" % (np.round(size, 4).tolist(), want.tolist()))
    snap = R["snap_m"]
    if spec.get("modular", True):
        grid_ok = all(abs(s / snap - round(s / snap)) < 1e-6 for s in size if s >= snap - 1e-6)
        check(c + "modular extents sit on the %.1f m grid" % snap, grid_ok, "extents %s" % np.round(size, 4).tolist())
    # physical UV1: area-weighted UV area over surface area
    uvl = me.uv_layers["UV1"].data
    ua = wa = 0.0
    for t in me.loop_triangles:
        p = [np.array(me.vertices[v].co) for v in t.vertices]
        u = [np.array(uvl[l].uv) for l in t.loops]
        wa += np.linalg.norm(np.cross(p[1] - p[0], p[2] - p[0])) / 2
        ua += abs(np.cross(u[1] - u[0], u[2] - u[0])) / 2
    check(c + "UV1 is physical (1 unit = 1 m)", 0.95 < ua / wa < 1.02, "UV area / surface area %.3f" % (ua / wa))
    uv2 = me.uv_layers["UV2"].data
    t2 = [[tuple(uv2[l].uv) for l in t.loops] for t in me.loop_triangles]
    flat = np.array(t2).reshape(-1, 2)
    check(c + "UV2 inside the unit square", flat.min() >= -1e-6 and flat.max() <= 1 + 1e-6, "range %.4f..%.4f" % (flat.min(), flat.max()))
    over, covered = raster_overlap(t2, 512)
    check(c + "UV2 does not overlap (mask texels are unique)", over == 0, "%d of %d covered texels shared, at 512 px" % (over, covered))
    report["pieces"][name] = {"triangles": tris, "vertices": len(co), "aabb_godot": [lo.round(5).tolist(), hi.round(5).tolist()],
                              "uv2_coverage": round(covered / 512 ** 2, 3), "materials": [m.name for m in me.materials]}
    return lo, hi


# --- build ----------------------------------------------------------------------------------------
builders = {"wall_2m": lambda s: build_wall(s, False), "doorway_2m": lambda s: build_wall(s, True),
            "floor_2m": build_floor, "crate_0_6m": build_crate, "pipe_2m": build_pipe,
            "opening": lambda s: build_wall(s, True)}
objs = {}
for i, (name, spec) in enumerate(R["pieces"].items()):
    print("building %s" % name)
    b, cols = builders[spec.get("builder", name)](spec)
    ob = make_object(name, b, seed=1000 + i)
    unwrap_uv2(ob)
    check_piece(name, ob, spec)
    objs[name] = (ob, cols)

# seam fit: chained walls, a doorway in place of a wall, and chained floors meet exactly
run_kit_seams = "wall_2m" in objs
if not run_kit_seams and R.get("seam_reference"):
    # An extension recipe (e.g. the wide gate): build the reference kit's wall in memory, check this
    # recipe's openings chain with it at both edges, then delete it so it does not reach the bakes.
    ref = json.load(open(os.path.join(os.path.dirname(RECIPE_PATH), R["seam_reference"])))
    rspec = ref["pieces"]["wall_2m"]
    rb, _ = build_wall(rspec, False)
    rwall = make_object("seam_reference_wall", rb, seed=999)
    RW = rspec["dimensions_m"][0]
    for name, spec in R["pieces"].items():
        if spec.get("builder") != "opening":
            continue
        ob, PW = objs[name][0], spec["dimensions_m"][0]
        check("seam: %s edges match the approved wall_2m's (it replaces %d wall segments)" % (name, round(PW / RW)),
              boundary_profile(ob, 0, 0.0) == boundary_profile(rwall, 0, 0.0) and boundary_profile(ob, 0, PW) == boundary_profile(rwall, 0, RW),
              "left %d, right %d edge vertices" % (len(boundary_profile(ob, 0, 0.0)), len(boundary_profile(ob, 0, PW))))
    rme = rwall.data
    bpy.data.objects.remove(rwall)
    bpy.data.meshes.remove(rme)
if run_kit_seams:
    W = R["pieces"]["wall_2m"]["dimensions_m"][0]
    wall, door, floor = objs["wall_2m"][0], objs["doorway_2m"][0], objs["floor_2m"][0]
    check("seam: wall_2m right edge matches its left edge (walls chain)",
          boundary_profile(wall, 0, 0.0) == boundary_profile(wall, 0, W), "%d edge vertices" % len(boundary_profile(wall, 0, 0.0)))
    check("seam: doorway_2m edges match wall_2m's (a doorway replaces a wall)",
          boundary_profile(door, 0, 0.0) == boundary_profile(wall, 0, 0.0) and boundary_profile(door, 0, W) == boundary_profile(wall, 0, W),
          "left %d, right %d edge vertices" % (len(boundary_profile(door, 0, 0.0)), len(boundary_profile(door, 0, W))))
    FW = R["pieces"]["floor_2m"]["dimensions_m"][0]
    check("seam: floor_2m matches itself along X and Z (floors tile)",
          boundary_profile(floor, 0, 0.0) == boundary_profile(floor, 0, FW) and boundary_profile(floor, 1, 0.0) == boundary_profile(floor, 1, -FW),
          "%d / %d edge vertices" % (len(boundary_profile(floor, 0, 0.0)), len(boundary_profile(floor, 1, 0.0))))

# --- weathering masks -------------------------------------------------------------------------------
wm = R["weathering_mask"]
for name, (ob, cols) in objs.items():
    print("baking wear mask for %s" % name)
    mask = bake_mask(ob, wm["size_px"], wm["samples"])
    d = os.path.join(OUT, name)
    sha = mk.write_png(os.path.join(d, "wear_mask.png"), mask, 8)
    means = mask.reshape(-1, 3).mean(axis=0)
    check(name + ": wear mask has all three terms", (means > 0.005).all() and (mask.max(axis=(0, 1)) > 0.3).all(),
          "mean R %.3f G %.3f B %.3f, max %s" % (tuple(means) + (np.round(mask.max(axis=(0, 1)), 2).tolist(),)))
    report["pieces"][name]["wear_mask_sha256"] = sha

# --- export -------------------------------------------------------------------------------------------
def export(objects, path):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True,
                              export_texcoords=True, export_normals=True, export_tangents=True,
                              export_materials="EXPORT", export_image_format="NONE", export_apply=True,
                              export_extras=False, export_animations=False, export_skins=False,
                              export_morph=False, export_lights=False, export_cameras=False)


for name, (ob, cols) in objs.items():
    col_objs = []
    for k, (lo, hi) in enumerate(cols):
        me = bpy.data.meshes.new("%s_col%d" % (name, k))
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        lo, hi = Vector(lo), Vector(hi)
        for v in bm.verts:
            v.co = Vector((lo.x + (v.co.x + 0.5) * (hi.x - lo.x), lo.y + (v.co.y + 0.5) * (hi.y - lo.y), lo.z + (v.co.z + 0.5) * (hi.z - lo.z)))
        bm.to_mesh(me)
        bm.free()
        co = bpy.data.objects.new("%s_col%d-convcolonly" % (name, k), me)
        scene.collection.objects.link(co)
        col_objs.append(co)
    glb_path = os.path.join(OUT, name, name + ".glb")
    export([ob] + col_objs, glb_path)
    # read the exported file back: the materials its render primitives use
    with open(glb_path, "rb") as fh:
        raw = fh.read()
    gj = json.loads(raw[20:20 + struct.unpack("<I", raw[12:16])[0]])
    gmats = sorted({gj["materials"][pr["material"]]["name"] for me_ in gj["meshes"] for pr in me_["primitives"] if "material" in pr})
    check(name + ": exported glTF uses the recipe's materials", gmats == sorted(R["pieces"][name]["materials"]),
          "%s, recipe %s" % (", ".join(gmats), ", ".join(R["pieces"][name]["materials"])))
    lo, hi = godot_aabb(ob)
    clo = np.min([[c.data.vertices[i].co.x, c.data.vertices[i].co.z, -c.data.vertices[i].co.y] for c in col_objs for i in range(8)], axis=0)
    chi = np.max([[c.data.vertices[i].co.x, c.data.vertices[i].co.z, -c.data.vertices[i].co.y] for c in col_objs for i in range(8)], axis=0)
    check(name + ": collision proxy covers the piece (within 1 cm)", np.allclose(clo, lo, atol=0.011) and np.allclose(chi, hi, atol=0.011),
          "%d box(es), %s..%s" % (len(col_objs), np.round(clo, 3).tolist(), np.round(chi, 3).tolist()))
    report["pieces"][name]["collision_boxes"] = len(col_objs)

# asymmetric axis marker: +X 1.0 m, up 0.6 m, front (Godot +Z, Blender -Y) 0.3 m
marker = []
for nm, lo, hi in (("axis_x", (0, -0.02, -0.02), (1.0, 0.02, 0.02)), ("axis_up", (-0.02, -0.02, 0), (0.02, 0.02, 0.6)),
                   ("axis_front", (-0.02, -0.3, -0.02), (0.02, 0.0, 0.02))):
    bb = Builder()
    bb.box(lo, hi, 0)
    me = bpy.data.meshes.new(nm)
    bb.bm.to_mesh(me)
    o = bpy.data.objects.new(nm, me)
    scene.collection.objects.link(o)
    marker.append(o)
export(marker, os.path.join(OUT, "axis_marker.glb"))

os.makedirs(os.path.join(OUT, "source"), exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "source", "kit.blend"), compress=True)
report["failed"] = [c["check"] for c in report["checks"] if not c["pass"]]
with open(os.path.join(OUT, "geometry_report.json"), "w") as f:
    json.dump(report, f, indent=2)
print("KIT %s: %d checks, %d failed" % ("OK" if not report["failed"] else "FAIL", len(report["checks"]), len(report["failed"])))
