# SPDX-License-Identifier: GPL-3.0-or-later
# Current foliage pilot, Blender back end. Imports Blender's Python API (bpy), so this file is
# GPL-3.0-or-later, separately from the rest of The Current (MIT). Its outputs (glTF, the report)
# are not covered by the GPL.
#
# Run through art/tools/forge_foliage.py:
#   blender -b --factory-startup --python forge_foliage_blender.py -- RECIPE.json OUT_DIR
#
# Builds each species as real geometry (no alpha cards): grass blades as tapered, curved strips;
# dock and ivy leaves as small lobed polygons; moss as a low, noisy cushion; fallen oak leaves as
# lobed, curled polygons lying in a clump. Every vertex carries its albedo (linear RGB, from the
# recipe's sRGB endpoints) and a wind weight in alpha (0 anchored .. 1 free tip). Exports one GLB
# per species holding `variants` meshes (<species>_v0..), checks them, and writes
# foliage_report.json.
import bpy, bmesh, json, math, os, sys, random, struct
import numpy as np
from mathutils import Vector, Matrix

argv = sys.argv[sys.argv.index("--") + 1:]
RECIPE_PATH, OUT = argv[0], argv[1]
R = json.load(open(RECIPE_PATH))
report = {"recipe": os.path.basename(RECIPE_PATH), "blender": bpy.app.version_string, "species": {}, "checks": []}


def check(name, ok, detail):
    report["checks"].append({"check": name, "pass": bool(ok), "detail": detail})
    print("  %s %s: %s" % ("ok  " if ok else "FAIL", name, detail))


def srgb_to_linear(hexstr):
    h = hexstr.lstrip("#")
    out = []
    for i in (0, 2, 4):
        c = int(h[i:i + 2], 16) / 255.0
        out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return np.array(out)


def lerp(a, b, t):
    return a + (b - a) * t


bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


class Mesh:
    """Triangles with a colour (linear RGB) and a wind weight per vertex."""

    def __init__(self):
        self.v, self.c, self.w, self.f = [], [], [], []

    def vert(self, p, col, wind):
        self.v.append(tuple(p))
        self.c.append(tuple(np.clip(col, 0, 1)))
        self.w.append(float(min(1.0, max(0.0, wind))))
        return len(self.v) - 1

    def tri(self, a, b, c):
        # drop zero-area triangles (a leaf seen exactly edge-on to its own axis, a clamped stem)
        p, q, r = (np.array(self.v[i]) for i in (a, b, c))
        if np.linalg.norm(np.cross(q - p, r - p)) > 2e-9:
            self.f.append((a, b, c))

    def quad(self, a, b, c, d):
        self.tri(a, b, c)
        self.tri(a, c, d)


# --- species -----------------------------------------------------------------------------------
def grass_tuft(s, rng):
    m = Mesh()
    lo, hi = srgb_to_linear(s["albedo_srgb"][0]), srgb_to_linear(s["albedo_srgb"][1])
    hmax = rng.uniform(*s["height_m"])
    nb = rng.randint(*s["blades"])
    br = rng.uniform(*s["base_radius_m"])
    segs = s["segments"]
    for _ in range(nb):
        a = rng.uniform(0, math.tau)
        r = br * math.sqrt(rng.random())
        base = Vector((r * math.cos(a), r * math.sin(a), 0.0))
        h = hmax * rng.uniform(0.45, 1.0)
        lean = rng.uniform(0.15, 0.6) * (0.4 + 0.6 * r / br)          # outer blades lean out more
        out = Vector((math.cos(a), math.sin(a), 0.0))
        face = rng.uniform(0, math.tau)                                 # blade's flat faces this way
        side = Vector((math.cos(face), math.sin(face), 0.0))
        wdt = rng.uniform(*s["blade_width_m"])
        col = lerp(lo, hi, rng.random())
        prev = None
        for k in range(segs + 1):
            t = k / segs
            # curve: the lean grows with height, so the blade arcs over
            p = base + out * (lean * h * t * t) + Vector((0, 0, h * t * (1 - 0.25 * lean * t)))
            shade = 0.55 + 0.45 * t
            wind = t ** 1.5
            if k == segs:
                tip = m.vert(p, col * shade, wind)
                m.tri(prev[0], prev[1], tip)
            else:
                half = wdt * 0.5 * (1 - t * 0.85)
                l = m.vert(p - side * half, col * shade, wind)
                rr = m.vert(p + side * half, col * shade, wind)
                if prev:
                    m.quad(prev[0], prev[1], rr, l)
                prev = (l, rr)
    return m


def leaf_outline(n, lobes, rng, length, width, blunt=0.8):
    """Points (u along the leaf 0..1, v across -1..1) around a leaf, with `lobes` bumps per side.
    `blunt` < 0.8 widens the envelope toward a broad, rounded leaf (dock); 0.8 is a pointed oval."""
    pts = []
    for i in range(n + 1):
        u = i / n
        env = math.sin(math.pi * u) ** blunt
        lobe = 1.0 + (0.22 * math.sin(u * math.pi * 2 * lobes) if lobes else 0.0)
        pts.append((u * length, width * 0.5 * env * lobe))
    return pts


def leaf(m, origin, direction, up, length, width, col, wind_root, wind_tip, rng, lobes=0, curl=0.0, arch=0.0, n=5, blunt=0.8):
    """A leaf as a strip of quads along its midrib, from `origin` along `direction`, flat face
    toward `up`, optionally arched (rises then droops) and curled (edges lift)."""
    side = direction.cross(up).normalized()
    outline = leaf_outline(n, lobes, rng, length, width, blunt)
    prev = None
    stalk = None
    for i, (u, hw) in enumerate(outline):
        t = i / n
        lift = up * (arch * length * math.sin(math.pi * t * 0.8) - arch * 0.4 * length * t * t)
        p = origin + direction * u + lift
        edge_lift = up * (curl * hw)
        shade = 0.86 + 0.14 * t
        w = lerp(wind_root, wind_tip, t)
        if i == 0:
            stalk = m.vert(p, col * shade * 0.9, w)
            continue
        if i == n:                                   # close the leaf at its tip
            tip = m.vert(p, col * shade, w)
            m.tri(prev[0], tip, prev[2])
            m.tri(prev[2], tip, prev[1])
            break
        l = m.vert(p - side * hw + edge_lift, col * shade, w)
        rr = m.vert(p + side * hw + edge_lift, col * shade, w)
        mid = m.vert(p - up * (0.08 * hw), col * shade * 0.92, w)              # a shallow midrib crease
        if prev is None:                             # fan out from the stalk
            m.tri(stalk, l, mid)
            m.tri(stalk, mid, rr)
        else:
            m.quad(prev[0], l, mid, prev[2])
            m.quad(prev[2], mid, rr, prev[1])
        prev = (l, rr, mid)
    return m


def dock_rosette(s, rng):
    m = Mesh()
    lo, hi = srgb_to_linear(s["albedo_srgb"][0]), srgb_to_linear(s["albedo_srgb"][1])
    n = rng.randint(*s["leaves"])
    hmax = rng.uniform(*s["height_m"])
    a0 = rng.uniform(0, math.tau)
    for i in range(n):
        a = a0 + i * math.tau / n + rng.uniform(-0.25, 0.25)
        L = rng.uniform(*s["leaf_length_m"])
        rise = min(0.7, hmax / max(L, 1e-3)) * rng.uniform(0.35, 0.7)
        d = Vector((math.cos(a), math.sin(a), rise)).normalized()
        up = Vector((0, 0, 1))
        up = (up - d * up.dot(d)).normalized()
        leaf(m, Vector((0, 0, 0.004)), d, up, L, L * s["leaf_width_ratio"], lerp(lo, hi, rng.random()),
             0.0, 0.5, rng, lobes=0, curl=0.3, arch=0.12, n=6, blunt=0.45)
    return m


def moss_patch(s, rng):
    m = Mesh()
    lo, hi = srgb_to_linear(s["albedo_srgb"][0]), srgb_to_linear(s["albedo_srgb"][1])
    spread = rng.uniform(*s["spread_m"]) / 2
    th = rng.uniform(*s["thickness_m"])
    nr, ns = s["rings"], s["sectors"]
    ph = [rng.uniform(0, math.tau) for _ in range(4)]
    def edge(a):           # irregular outline
        return spread * (1 + 0.18 * math.sin(3 * a + ph[0]) + 0.1 * math.sin(5 * a + ph[1]) + 0.06 * math.sin(9 * a + ph[2]))
    ctr = m.vert((0, 0, th), lerp(lo, hi, 0.6), 0.0)
    rings = []
    for k in range(1, nr + 1):
        t = k / nr
        ring = []
        for j in range(ns):
            a = j * math.tau / ns
            r = edge(a) * t
            bump = 0.35 * th * math.sin(17 * a * t + ph[3] + 6 * t) * (1 - t)
            z = th * (1 - t ** 2.2) + bump if k < nr else -0.002            # the rim tucks just below the ground
            c = lerp(lo, hi, 0.5 + 0.5 * math.sin(7 * a + 11 * t + ph[0]) * 0.8) * (0.75 + 0.25 * (1 - t))
            ring.append(m.vert((r * math.cos(a), r * math.sin(a), max(z, -0.002)), c, 0.0))
        rings.append(ring)
    for j in range(ns):
        m.tri(ctr, rings[0][j], rings[0][(j + 1) % ns])
    for k in range(nr - 1):
        A, B = rings[k], rings[k + 1]
        for j in range(ns):
            j1 = (j + 1) % ns
            m.quad(A[j], B[j], B[j1], A[j1])
    return m


def ivy_strip(s, rng):
    """Ivy on a wall face: the wall is the plane y = 0 (Blender), its front toward -Y (Godot +Z)."""
    m = Mesh()
    lo, hi = srgb_to_linear(s["albedo_srgb"][0]), srgb_to_linear(s["albedo_srgb"][1])
    stem = srgb_to_linear(s["stem_srgb"])
    span = rng.uniform(*s["span_m"])
    height = rng.uniform(*s["height_m"])
    front = Vector((0, -1, 0))
    # a few climbing stems from the foot, wandering up and sideways
    nst = max(2, int(span / 0.55))
    leaves_total = int(rng.uniform(*s["leaves_per_m"]) * (span + height) * 0.5)
    pts = []
    extra = []
    for k in range(nst):
        x = span * (k + rng.uniform(0.1, 0.9)) / nst
        z = 0.0
        top = height * rng.uniform(0.45, 1.0)
        path = [Vector((x, -0.004, 0.0))]
        drift = rng.uniform(-0.6, 0.6)                    # each stem leans one way as it climbs
        while z < top:
            z += rng.uniform(0.05, 0.1)
            x = min(span, max(0.0, x + rng.uniform(-0.06, 0.06) + drift * 0.05))
            path.append(Vector((x, -0.004, min(z, top))))
            if rng.random() < 0.18 and len(path) > 2:      # a side runner, nearly level
                bx, bz = x, z
                side = 1 if rng.random() < 0.5 else -1
                branch = [Vector((bx, -0.004, bz))]
                for _ in range(rng.randint(3, 7)):
                    bx = min(span, max(0.0, bx + side * rng.uniform(0.06, 0.11)))
                    bz = max(0.02, bz + rng.uniform(-0.05, 0.03))
                    branch.append(Vector((bx, -0.004, bz)))
                extra.append(branch)
        # stem: a thin flat ribbon against the wall
        for a, b in zip(path, path[1:]):
            if (b - a).length < 0.01:
                continue
            sd = Vector((0.0025, 0, 0))
            i0 = m.vert(a - sd, stem, 0.0)
            i1 = m.vert(a + sd, stem, 0.0)
            i2 = m.vert(b + sd, stem, 0.0)
            i3 = m.vert(b - sd, stem, 0.0)
            m.quad(i0, i3, i2, i1)
        pts += [(p, p.z / max(top, 1e-3)) for p in path[1:]]
        for branch in extra:
            for a, b in zip(branch, branch[1:]):
                if (b - a).length < 0.01:                # clamped at the strip's edge
                    continue
                sd = Vector((0, 0, 0.0025))
                i0 = m.vert(a - sd, stem, 0.0)
                i1 = m.vert(a + sd, stem, 0.0)
                i2 = m.vert(b + sd, stem, 0.0)
                i3 = m.vert(b - sd, stem, 0.0)
                m.quad(i0, i1, i2, i3)
            pts += [(p, p.z / max(top, 1e-3)) for p in branch[1:]]
        extra = []
    for _ in range(leaves_total):
        p, tz = pts[rng.randrange(len(pts))]
        size = rng.uniform(*s["leaf_size_m"]) * (1.15 - 0.35 * tz)
        off = rng.uniform(*s["stand_off_m"])
        ang = rng.uniform(-math.pi, math.pi) * 0.6 - math.pi / 2           # mostly hanging down
        d = Vector((math.cos(ang), 0, math.sin(ang)))
        tilt = Matrix.Rotation(rng.uniform(0.2, 0.7), 3, d.cross(front))
        up = (tilt @ front).normalized()
        d = (d - up * d.dot(up)).normalized()
        base = p + front * off
        # wind: the leaf blade moves, the stalk where it meets the stem barely; higher up, more
        leaf(m, base, d, up, size, size * 0.95, lerp(lo, hi, rng.random()), 0.05 + 0.2 * tz, 0.25 + 0.55 * tz,
             rng, lobes=1, curl=0.15, arch=0.05, n=4)
    return m, span, height


def leaf_litter(s, rng):
    m = Mesh()
    lo, hi = srgb_to_linear(s["albedo_srgb"][0]), srgb_to_linear(s["albedo_srgb"][1])
    spread = rng.uniform(*s["spread_m"]) / 2
    n = rng.randint(*s["leaves"])
    for i in range(n):
        r = spread * math.sqrt(rng.random())
        a = rng.uniform(0, math.tau)
        z = 0.002 + 0.0035 * (i % 6)                                         # stacked, not coplanar
        d = Vector((math.cos(rng.uniform(0, math.tau)), math.sin(rng.uniform(0, math.tau)), 0)).normalized()
        up = Vector((rng.uniform(-0.15, 0.15), rng.uniform(-0.15, 0.15), 1)).normalized()
        d = (d - up * d.dot(up)).normalized()
        L = rng.uniform(*s["leaf_size_m"])
        base = Vector((r * math.cos(a), r * math.sin(a), z)) - d * (L * 0.5)
        leaf(m, base, d, up, L, L * 0.55, lerp(lo, hi, rng.random()) * rng.uniform(0.92, 1.0), 0.0, 0.0,
             rng, lobes=3, curl=0.35, arch=0.04, n=6)
    return m


BUILD = {"grass_tuft": grass_tuft, "dock_rosette": dock_rosette, "moss_patch": moss_patch,
         "ivy_strip": ivy_strip, "leaf_litter": leaf_litter}


def to_object(name, mesh):
    me = bpy.data.meshes.new(name)
    me.from_pydata(mesh.v, [], mesh.f)
    me.update()
    col = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    for i, (c, w) in enumerate(zip(mesh.c, mesh.w)):
        col.data[i].color = (c[0], c[1], c[2], w)
    mat = bpy.data.materials.get("foliage_" + name.rsplit("_v", 1)[0]) or bpy.data.materials.new("foliage_" + name.rsplit("_v", 1)[0])
    me.materials.append(mat)
    for p in me.polygons:
        p.use_smooth = True
    ob = bpy.data.objects.new(name, me)
    scene.collection.objects.link(ob)
    return ob


# --- build, check, export -----------------------------------------------------------------------
os.makedirs(OUT, exist_ok=True)
for sp, spec in R["species"].items():
    print("building %s" % sp)
    objs, info = [], []
    for v in range(R["variants"]):
        rng = random.Random("%s/%s/%d" % (R["seed"], sp, v))
        built = BUILD[sp](spec, rng)
        mesh = built[0] if isinstance(built, tuple) else built
        ob = to_object("%s_v%d" % (sp, v), mesh)
        objs.append(ob)
        co = np.array(mesh.v)
        tris = len(mesh.f)
        lo_, hi_ = co.min(axis=0), co.max(axis=0)
        size = hi_ - lo_
        c = sp + "_v%d: " % v
        check(c + "vertices are finite", np.isfinite(co).all(), "%d vertices" % len(co))
        areas = [np.linalg.norm(np.cross(co[b] - co[a], co[cc] - co[a])) / 2 for a, b, cc in mesh.f]
        check(c + "no degenerate triangles", min(areas) > 1e-9, "smallest %.2e m2, %d triangles" % (min(areas), tris))
        check(c + "within the triangle budget", tris <= R["budget_triangles"][sp], "%d of %d" % (tris, R["budget_triangles"][sp]))
        w = np.array(mesh.w)
        cols = np.array(mesh.c)
        if sp == "grass_tuft":
            check(c + "height in range", spec["height_m"][0] * 0.4 <= size[2] <= spec["height_m"][1] * 1.01, "%.3f m" % size[2])
            low = w[co[:, 2] < 0.002]
            check(c + "anchored: wind weight 0 at the roots", len(low) > 0 and low.max() < 0.02, "max %.3f at the ground" % (low.max() if len(low) else -1))
            check(c + "tips sway: wind weight reaches 1", w.max() > 0.99, "max %.2f" % w.max())
        elif sp == "ivy_strip":
            check(c + "on the wall face (in front of y = 0, standing out at most 10 cm)", co[:, 1].max() <= 1e-6 and co[:, 1].min() > -0.10, "y %.3f..%.3f m" % (co[:, 1].min(), co[:, 1].max()))
            check(c + "span and height in range", spec["span_m"][0] * 0.8 <= size[0] <= spec["span_m"][1] * 1.1 and size[2] <= spec["height_m"][1] * 1.05,
                  "%.2f x %.2f m" % (size[0], size[2]))
            check(c + "stems anchored (wind 0)", w.min() == 0.0, "min %.2f" % w.min())
        elif sp in ("moss_patch", "leaf_litter"):
            check(c + "lies on the ground (top under 6 cm, base within 3 mm of 0)", size[2] < 0.06 and lo_[2] > -0.003, "z %.3f..%.3f m" % (lo_[2], hi_[2]))
            check(c + "spread in range", max(size[0], size[1]) <= spec["spread_m"][1] * 1.45, "%.2f m" % max(size[0], size[1]))
            check(c + "still: wind weight 0", w.max() == 0.0, "max %.2f" % w.max())
        else:
            check(c + "height in range", size[2] <= spec["height_m"][1] * 1.05, "%.3f m" % size[2])
            check(c + "anchored at the centre", w[np.linalg.norm(co[:, :2], axis=1) < 0.006].max() < 0.05, "")
        # albedo within the endpoints' envelope (darkened toward the roots for self-shadow)
        e = np.array([srgb_to_linear(x) for x in spec["albedo_srgb"]])
        leaf_cols = cols if sp != "ivy_strip" else cols[w > 0]
        check(c + "albedo inside the recipe's range (or darker, for self-shadow)", (leaf_cols <= e.max(axis=0) * 1.001 + 1e-6).all(),
              "max %s vs %s" % (np.round(leaf_cols.max(axis=0), 3).tolist(), np.round(e.max(axis=0), 3).tolist()))
        info.append({"variant": v, "triangles": tris, "vertices": len(co),
                     "aabb_godot": [[round(lo_[0], 4), round(lo_[2], 4), round(-hi_[1], 4)], [round(hi_[0], 4), round(hi_[2], 4), round(-lo_[1], 4)]]})
    path = os.path.join(OUT, sp, sp + ".glb")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True,
                              export_texcoords=False, export_normals=True, export_tangents=False,
                              export_materials="EXPORT", export_image_format="NONE", export_apply=True,
                              export_colors=True, export_extras=False, export_animations=False, export_skins=False,
                              export_morph=False, export_lights=False, export_cameras=False)
    with open(path, "rb") as fh:
        raw = fh.read()
    gj = json.loads(raw[20:20 + struct.unpack("<I", raw[12:16])[0]])
    has_col = all("COLOR_0" in pr["attributes"] for me_ in gj["meshes"] for pr in me_["primitives"])
    check(sp + ": exported glTF has vertex colour (albedo + wind) on every mesh", has_col, "%d meshes" % len(gj["meshes"]))
    report["species"][sp] = {"variants": info, "glb": os.path.relpath(path, OUT)}

report["failed"] = [c["check"] for c in report["checks"] if not c["pass"]]
with open(os.path.join(OUT, "foliage_report.json"), "w") as f:
    json.dump(report, f, indent=2)
print("FOLIAGE %s: %d checks, %d failed" % ("OK" if not report["failed"] else "FAIL", len(report["checks"]), len(report["failed"])))
