# SPDX-License-Identifier: GPL-3.0-or-later
# Current material bake, Blender back end. This file imports Blender's Python API (bpy), so it
# is licensed GPL-3.0-or-later, separately from the rest of The Current (MIT). Its output (maps,
# the .blend source) is not covered by the GPL.
#
# Run through art/tools/bake_material.py, not directly:
#   blender -b --factory-startup --python bake_material_blender.py -- RECIPE.json OUT_DIR
#
# Builds the recipe as a Cycles node graph on a 1-tile plane and bakes it, per condition, to
# float images; the maps are then encoded here with fixed formulas (linear -> sRGB for base
# colour, raw values for data maps), so no view transform or colour-management default can
# change them. Every noise is evaluated on a 4D torus over the UV square, so the maps tile
# without seams by construction (not by blending). Writes OUT_DIR/source/<slug>.blend (the node
# graph, for a person to open in Blender), OUT_DIR/maps/<condition>/<role>.png and
# OUT_DIR/bake_report.json.
import bpy, json, math, os, sys, struct, zlib, hashlib
import numpy as np

argv = sys.argv[sys.argv.index("--") + 1:]
RECIPE_PATH, OUT = argv[0], argv[1]
R = json.load(open(RECIPE_PATH))
N = int(R["size_px"])
TAU = 2.0 * math.pi
report = {"recipe": os.path.basename(RECIPE_PATH), "blender": bpy.app.version_string, "size_px": N,
          "maps": {}, "checks": []}

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 1
scene.cycles.seed = 0
scene.cycles.use_denoising = False
scene.render.bake.margin = 0
scene.render.bake.use_clear = True

bpy.ops.mesh.primitive_plane_add(size=float(R["tile_m"][0]))   # 1 Blender unit = 1 m, UV = [0,1]^2
plane = bpy.context.active_object
plane.name = R["slug"] + "_tile"
if R["tile_m"][0] != R["tile_m"][1]:
    plane.scale.y = R["tile_m"][1] / R["tile_m"][0]
    bpy.ops.object.transform_apply(scale=True)


class Graph:
    """Small helpers over a material node tree. Values are node sockets or Python floats."""

    def __init__(self, mat):
        self.nt = mat.node_tree
        self.nt.nodes.clear()
        self.x = 0
        uv = self.node("ShaderNodeTexCoord").outputs["UV"]
        sep = self.node("ShaderNodeSeparateXYZ")
        self.link(uv, sep.inputs[0])
        self.u, self.v = sep.outputs["X"], sep.outputs["Y"]

    def node(self, kind, **props):
        n = self.nt.nodes.new(kind)
        n.location = (self.x, 0)
        self.x += 30
        for k, val in props.items():
            setattr(n, k, val)
        return n

    def link(self, a, b):
        if isinstance(a, (int, float)):
            b.default_value = a
        else:
            self.nt.links.new(a, b)

    def math(self, op, a, b=0.0, clamp=False):
        n = self.node("ShaderNodeMath", operation=op, use_clamp=clamp)
        self.link(a, n.inputs[0])
        self.link(b, n.inputs[1])
        return n.outputs[0]

    def add(self, a, b): return self.math("ADD", a, b)
    def mul(self, a, b): return self.math("MULTIPLY", a, b)
    def sub(self, a, b): return self.math("SUBTRACT", a, b)

    def lerp(self, a, b, t):
        return self.add(a, self.mul(self.sub(b, a), t))

    def remap(self, x, lo, hi):
        """(x - lo) / (hi - lo), clamped to [0, 1]."""
        n = self.node("ShaderNodeMapRange", clamp=True)
        self.link(x, n.inputs["Value"])
        n.inputs["From Min"].default_value, n.inputs["From Max"].default_value = lo, hi
        n.inputs["To Min"].default_value, n.inputs["To Max"].default_value = 0.0, 1.0
        return n.outputs["Result"]

    def torus_noise(self, along, across, f_along, f_across, offset, detail=3.0, rough=0.5):
        """Seamless 4D noise. `along` and `across` are integer (u, v) directions; the noise has
        about f_along features per tile along the first and f_across along the second."""
        a1 = self.mul(self.add(self.mul(self.u, along[0] * TAU), self.mul(self.v, along[1] * TAU)), 1.0)
        a2 = self.add(self.mul(self.u, across[0] * TAU), self.mul(self.v, across[1] * TAU))
        r1, r2 = f_along / TAU, f_across / TAU
        vec = self.node("ShaderNodeCombineXYZ")
        self.link(self.mul(self.math("COSINE", a1), r1), vec.inputs[0])
        self.link(self.mul(self.math("SINE", a1), r1), vec.inputs[1])
        self.link(self.mul(self.math("COSINE", a2), r2), vec.inputs[2])
        n = self.node("ShaderNodeTexNoise", noise_dimensions="4D")
        self.link(vec.outputs[0], n.inputs["Vector"])
        self.link(self.add(self.mul(self.math("SINE", a2), r2), offset), n.inputs["W"])
        n.inputs["Scale"].default_value = 1.0
        n.inputs["Detail"].default_value = detail
        n.inputs["Roughness"].default_value = rough
        n.inputs["Distortion"].default_value = 0.0
        return n.outputs["Fac"]


def build(cond_name, cond):
    mat = bpy.data.materials.new("%s_%s" % (R["slug"], cond_name))
    mat.use_nodes = True
    g = Graph(mat)
    gr = R["grain"]
    tile = float(R["tile_m"][0])
    f_len = tile / gr["streak_length_m"]
    # brushing grain: long along U, dense across V; two scales
    g1 = g.torus_noise((1, 0), (0, 1), f_len, gr["streaks_per_m"][0] * tile, 0.0, detail=2.0)
    g2 = g.torus_noise((1, 0), (0, 1), f_len * 3.0, gr["streaks_per_m"][1] * tile, 17.0, detail=2.0)
    grain = g.remap(g.add(g.mul(g1, 0.6), g.mul(g2, 0.4)), gr["contrast"][0], gr["contrast"][1])
    # weathering: low-frequency smudges and sparse fine scratches on both diagonals
    smudge = g.mul(g.remap(g.torus_noise((1, 0), (0, 1), 4.0, 4.0, 31.0, detail=4.0), 0.42, 0.62), cond["smudge"])
    s1 = g.remap(g.torus_noise((1, 1), (1, -1), 2.0, 900.0, 47.0, detail=1.0), 0.70, 0.74)
    s2 = g.remap(g.torus_noise((1, -1), (1, 1), 2.0, 700.0, 59.0, detail=1.0), 0.71, 0.75)
    mask = g.remap(g.torus_noise((1, 0), (0, 1), 6.0, 6.0, 73.0, detail=2.0), 0.45, 0.65)   # scratches cluster
    scratch = g.mul(g.mul(g.math("MAXIMUM", s1, s2), mask), cond["scratches"])
    # height (0..1 over height_amplitude_mm): grain ridges, scratches cut grooves
    height = g.math("MULTIPLY", g.add(0.1, g.mul(grain, 0.8)), g.sub(1.0, g.mul(scratch, 0.6)), clamp=True)
    # roughness: grain valleys a little rougher; smudges and scratches rougher still
    rlo, rhi = cond["roughness"]
    rt = g.math("ADD", g.math("ADD", g.mul(g.sub(1.0, grain), 0.55), g.mul(smudge, 0.45)), g.mul(scratch, 0.6), clamp=True)
    rough = g.lerp(rlo, rhi, rt)
    # base colour: reflectance times brightness, smudges dull and tint it
    blo, bhi = cond["brightness"]
    bright = g.mul(g.lerp(blo, bhi, g.add(g.mul(grain, 0.6), 0.4)), g.sub(1.0, g.mul(smudge, 0.08)))
    base = []
    for i in range(3):
        tint = g.lerp(1.0, cond["tint_linear"][i], smudge)
        base.append(g.mul(g.mul(bright, R["base_color_linear"][i]), tint))
    col = g.node("ShaderNodeCombineColor")
    for i in range(3):
        g.link(base[i], col.inputs[i])
    bump = g.node("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 1.0
    bump.inputs["Distance"].default_value = R["height_amplitude_mm"] / 1000.0
    g.link(height, bump.inputs["Height"])
    bsdf = g.node("ShaderNodeBsdfPrincipled")
    g.link(col.outputs[0], bsdf.inputs["Base Color"])
    g.link(rough, bsdf.inputs["Roughness"])
    bsdf.inputs["Metallic"].default_value = R["metallic"]
    g.link(bump.outputs["Normal"], bsdf.inputs["Normal"])
    emit = g.node("ShaderNodeEmission")
    emit.inputs["Strength"].default_value = 1.0
    out = g.node("ShaderNodeOutputMaterial")
    img_node = g.node("ShaderNodeTexImage")
    g.nt.nodes.active = img_node
    return mat, g, {"base_color": col.outputs[0], "roughness": rough, "height": height}, bsdf, emit, out, img_node


def bake_to_array(kind, mat, g, socket, bsdf, emit, out, img_node):
    img = bpy.data.images.new("bake_%s" % kind, N, N, alpha=False, float_buffer=True)
    img.colorspace_settings.name = "Non-Color"     # raw values in, raw values out
    img_node.image = img
    for l in list(out.inputs["Surface"].links):
        g.nt.links.remove(l)
    if kind == "normal":
        g.nt.links.new(bsdf.outputs[0], out.inputs["Surface"])
        bpy.ops.object.bake(type="NORMAL", normal_space="TANGENT", normal_r="POS_X", normal_g="POS_Y", normal_b="POS_Z")
    else:
        for l in list(emit.inputs["Color"].links):
            g.nt.links.remove(l)
        g.nt.links.new(socket, emit.inputs["Color"])
        g.nt.links.new(emit.outputs[0], out.inputs["Surface"])
        bpy.ops.object.bake(type="EMIT")
    px = np.empty(N * N * 4, dtype=np.float32)
    img.pixels.foreach_get(px)
    bpy.data.images.remove(img)
    return px.reshape(N, N, 4)[::-1, :, :3].astype(np.float64)   # Blender rows go bottom-up


def linear_to_srgb(x):
    x = np.clip(x, 0.0, 1.0)
    return np.where(x <= 0.0031308, x * 12.92, 1.055 * np.power(x, 1.0 / 2.4) - 0.055)


def write_png(path, arr, depth):
    """arr: HxW (gray) or HxWx3 floats in [0,1]. Fixed zlib level, no metadata: reproducible bytes."""
    a = np.clip(arr, 0.0, 1.0)
    h, w = a.shape[:2]
    ch = 1 if a.ndim == 2 else a.shape[2]
    if depth == 16:
        q = np.round(a * 65535.0).astype(">u2")
    else:
        q = np.round(a * 255.0).astype(np.uint8)
    raw = b"".join(b"\x00" + q[y].tobytes() for y in range(h))
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    ctype = 0 if ch == 1 else 2
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, depth, ctype, 0, 0, 0))
    data += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)
    return hashlib.sha256(data).hexdigest()


def check(name, ok, detail):
    report["checks"].append({"check": name, "pass": bool(ok), "detail": detail})
    print("  %s %s: %s" % ("ok  " if ok else "FAIL", name, detail))


def seam_rank(a):
    """Where the wrap-around step (last row to first, last column to first) falls among the
    steps between neighbouring rows (columns) inside the map, as a percentile. A seam is a
    step larger than nearly every interior one; a seamless map's wrap is an ordinary step."""
    a = a if a.ndim == 2 else a.mean(axis=2)
    ranks = []
    for axis in (0, 1):
        inner = np.abs(np.diff(a, axis=axis)).mean(axis=1 - axis)
        wrap = np.abs(np.take(a, 0, axis=axis) - np.take(a, -1, axis=axis)).mean()
        ranks.append(100.0 * (inner < wrap).mean())
    return max(ranks)


def torus_cells(g, f, offset):
    """Seamless 4D Voronoi (F1 distance), about f cells per tile on each axis."""
    a1 = g.mul(g.u, TAU)
    a2 = g.mul(g.v, TAU)
    r = f / TAU
    vec = g.node("ShaderNodeCombineXYZ")
    g.link(g.mul(g.math("COSINE", a1), r), vec.inputs[0])
    g.link(g.mul(g.math("SINE", a1), r), vec.inputs[1])
    g.link(g.mul(g.math("COSINE", a2), r), vec.inputs[2])
    n = g.node("ShaderNodeTexVoronoi", voronoi_dimensions="4D", feature="F1", distance="EUCLIDEAN")
    g.link(vec.outputs[0], n.inputs["Vector"])
    g.link(g.add(g.mul(g.math("SINE", a2), r), offset), n.inputs["W"])
    n.inputs["Scale"].default_value = 1.0
    n.inputs["Randomness"].default_value = 1.0
    if "Detail" in n.inputs:
        n.inputs["Detail"].default_value = 0.0
    return n.outputs["Distance"]


def bake_kind():
    """Recipe format 0.2 (material_kinds.py): Blender bakes the seamless noise fields, three to
    a bake; material_kinds composes the maps and measures them."""
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import material_kinds as mk
    ok, worst = mk.nyquist_ok(R, N)
    check("no noise finer than 4 px (sub-texel detail is filtered, not drawn)", ok,
          "highest field frequency %.0f per tile, limit %d" % (worst, N // 4))
    specs = mk.fields(R)
    mat = bpy.data.materials.new("%s_fields" % R["slug"])
    mat.use_nodes = True
    g = Graph(mat)
    sockets = []
    for name, typ, along, across, fa, fc, off, detail in specs:
        if typ == "cells":
            sockets.append(torus_cells(g, fa, off))
        else:
            sockets.append(g.torus_noise(along, across, fa, fc, off, detail=max(detail, 0.0), rough=0.5))
    emit = g.node("ShaderNodeEmission")
    out = g.node("ShaderNodeOutputMaterial")
    img_node = g.node("ShaderNodeTexImage")
    g.nt.nodes.active = img_node
    plane.data.materials.clear()
    plane.data.materials.append(mat)
    bpy.context.view_layer.objects.active = plane
    plane.select_set(True)
    F = {}
    for i in range(0, len(specs), 3):
        grp = specs[i:i + 3]
        col = g.node("ShaderNodeCombineColor")
        for j in range(3):
            g.link(sockets[i + j] if j < len(grp) else 0.0, col.inputs[j])
        print("baking %s fields %s" % (R["slug"], ", ".join(s[0] for s in grp)))
        arr = bake_to_array("fields", mat, g, col.outputs[0], None, emit, out, img_node)
        for j, s in enumerate(grp):
            F[s[0]] = arr[:, :, j]
    report["derived"] = {k: v for k, v in mk.prepare(R).items()}
    for cond_name in R["conditions"]:
        o = mk.compose(R, F, cond_name)
        d = os.path.join(OUT, "maps", cond_name)
        files = {}
        files["base_color"] = (mk.write_png(os.path.join(d, "base_color.png"), mk.linear_to_srgb(o["base_linear"]), 8), 8)
        files["normal"] = (mk.write_png(os.path.join(d, "normal.png"), o["normal"], 8), 8)
        files["roughness"] = (mk.write_png(os.path.join(d, "roughness.png"), o["roughness"], 8), 8)
        files["metallic"] = (mk.write_png(os.path.join(d, "metallic.png"), np.full((N, N), R["metallic"]), 8), 8)
        files["height"] = (mk.write_png(os.path.join(d, "height.png"), o["height"], 16), 16)
        orm = np.stack([o["ao"], o["roughness"], np.full((N, N), R["metallic"])], axis=2)
        files["orm"] = (mk.write_png(os.path.join(d, "orm.png"), orm, 8), 8)
        report["maps"][cond_name] = {k: {"sha256": v[0], "bit_depth": v[1]} for k, v in files.items()}
        report.setdefault("base_color_srgb_mean", {})[cond_name] = \
            (mk.linear_to_srgb(o["base_linear"]).mean(axis=(0, 1)) * 255).round(1).tolist()
        for name, ok, detail in mk.checks(R, cond_name, o):
            check(name, ok, detail)
    ramp = np.tile(np.linspace(0.0, 1.0, N)[:, None], (1, N)) + 0.01 * np.sin(np.arange(N) * 1.7)[None, :]
    check("seam test flags a map that does not tile", mk.seam_rank(ramp) > 99.9, "ramp wrap at percentile %.1f" % mk.seam_rank(ramp))
    sw = mk.dome_swatch(256)
    top, bottom, right = sw[128 - 40, 128, 1], sw[128 + 40, 128, 1], sw[128, 128 + 40, 0]
    check("normal convention: OpenGL (+Y up in the image, +X right)", top > 0.6 and bottom < 0.4 and right > 0.6,
          "dome: green top %.2f bottom %.2f, red right %.2f" % (top, bottom, right))
    mk.write_png(os.path.join(OUT, "maps", "normal_swatch.png"), sw, 8)
    os.makedirs(os.path.join(OUT, "source"), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "source", R["slug"] + ".blend"), compress=True)
    report["failed"] = [c["check"] for c in report["checks"] if not c["pass"]]
    with open(os.path.join(OUT, "bake_report.json"), "w") as f:
        json.dump(report, f, indent=2)
    print("BAKE %s: %d checks, %d failed" % ("OK" if not report["failed"] else "FAIL", len(report["checks"]), len(report["failed"])))


if R.get("kind", "brushed_metal") != "brushed_metal":
    bake_kind()
    sys.exit(0)

for cond_name, cond in R["conditions"].items():
    print("baking %s / %s at %d px" % (R["slug"], cond_name, N))
    mat, g, sockets, bsdf, emit, out, img_node = build(cond_name, cond)
    plane.data.materials.clear()
    plane.data.materials.append(mat)
    bpy.context.view_layer.objects.active = plane
    plane.select_set(True)
    base = bake_to_array("base_color", mat, g, sockets["base_color"], bsdf, emit, out, img_node)
    rough = bake_to_array("roughness", mat, g, sockets["roughness"], bsdf, emit, out, img_node)[:, :, 0]
    height = bake_to_array("height", mat, g, sockets["height"], bsdf, emit, out, img_node)[:, :, 0]
    normal = bake_to_array("normal", mat, g, None, bsdf, emit, out, img_node)
    d = os.path.join(OUT, "maps", cond_name)
    files = {}
    files["base_color"] = (write_png(os.path.join(d, "base_color.png"), linear_to_srgb(base), 8), 8)
    files["normal"] = (write_png(os.path.join(d, "normal.png"), normal, 8), 8)
    files["roughness"] = (write_png(os.path.join(d, "roughness.png"), rough, 8), 8)
    files["metallic"] = (write_png(os.path.join(d, "metallic.png"), np.full((N, N), R["metallic"]), 8), 8)
    files["height"] = (write_png(os.path.join(d, "height.png"), height, 16), 16)
    orm = np.stack([np.ones((N, N)), rough, np.full((N, N), R["metallic"])], axis=2)
    files["orm"] = (write_png(os.path.join(d, "orm.png"), orm, 8), 8)
    report["maps"][cond_name] = {k: {"sha256": v[0], "bit_depth": v[1]} for k, v in files.items()}

    # --- checks on the baked values (before 8-bit quantisation) ---------------------------
    c = cond_name + ": "
    rlo, rhi = cond["roughness"]
    p1, p50, p99 = np.percentile(rough, [1, 50, 99])
    check(c + "roughness in recipe range", rlo - 0.005 <= p1 and p99 <= rhi + 0.005,
          "p1 %.3f p50 %.3f p99 %.3f, range %s" % (p1, p50, p99, cond["roughness"]))
    lum = base.mean(axis=2)
    blo, bhi = cond["brightness"]
    ref = float(np.mean(R["base_color_linear"]))
    check(c + "base colour within reflectance x brightness", lum.min() >= ref * blo * 0.9 - 1e-3 and lum.max() <= ref * bhi + 1e-3,
          "linear %.3f..%.3f (mean %.3f), reflectance %.3f, brightness %s" % (lum.min(), lum.max(), lum.mean(), ref, cond["brightness"]))
    srgb_mean = (linear_to_srgb(base).mean(axis=(0, 1)) * 255).round(1).tolist()
    report.setdefault("base_color_srgb_mean", {})[cond_name] = srgb_mean
    nv = normal * 2.0 - 1.0
    length = np.linalg.norm(nv, axis=2)
    check(c + "normals are unit length", abs(length.mean() - 1.0) < 0.01 and length.min() > 0.95,
          "length mean %.4f min %.4f" % (length.mean(), length.min()))
    mean_n = nv.reshape(-1, 3).mean(axis=0)
    check(c + "normals average straight up (no tilt baked in)", abs(mean_n[0]) < 0.01 and abs(mean_n[1]) < 0.01 and mean_n[2] > 0.98,
          "mean %s" % np.round(mean_n, 4).tolist())
    tilt = np.degrees(np.arccos(np.clip(nv[:, :, 2], -1, 1)))
    t50, t99 = np.percentile(tilt, 50), np.percentile(tilt, 99)
    check(c + "normal map carries the grain (visible after 8-bit encoding)", t50 > 0.5,
          "tilt p50 %.2f deg (one 8-bit step is about 0.45 deg)" % t50)
    check(c + "surface relief is subtle (brushed, not corrugated)", t99 < 20.0, "tilt p99 %.1f deg" % t99)
    # grain direction: height varies far faster across V (rows) than along U (columns)
    dx = np.abs(np.diff(height, axis=1)).mean()
    dy = np.abs(np.diff(height, axis=0)).mean()
    check(c + "grain runs along U (horizontal streaks)", dy > 4.0 * dx, "step across %.5f vs along %.5f" % (dy, dx))
    for name, arr in (("base_color", base), ("roughness", rough), ("height", height), ("normal", normal)):
        r = seam_rank(arr)
        check(c + "%s tiles without a seam" % name, r <= 99.9, "wrap step at percentile %.1f of interior steps" % r)
    check(c + "height uses its range", height.max() - height.min() > 0.5, "%.3f..%.3f" % (height.min(), height.max()))

# negative control: the seam test must flag a map that does not tile (a ramp across V)
ramp = np.tile(np.linspace(0.0, 1.0, N)[:, None], (1, N)) + 0.01 * np.sin(np.arange(N) * 1.7)[None, :]
check("seam test flags a map that does not tile", seam_rank(ramp) > 99.9, "ramp wrap at percentile %.1f" % seam_rank(ramp))

# --- normal convention test swatch: a dome, baked the same way ---------------------------
# OpenGL (+Y) normals: on the upper half of a bump in the image, green is above 0.5.
sw = bpy.data.materials.new("normal_swatch")
sw.use_nodes = True
g = Graph(sw)
du, dv = g.sub(g.u, 0.5), g.sub(g.v, 0.5)
r2 = g.add(g.mul(du, du), g.mul(dv, dv))
dome = g.math("MAXIMUM", g.sub(1.0, g.mul(r2, 16.0)), 0.0)      # radius 0.25 tile
bump = g.node("ShaderNodeBump")
bump.inputs["Distance"].default_value = 0.05
g.link(dome, bump.inputs["Height"])
bsdf = g.node("ShaderNodeBsdfPrincipled")
g.link(bump.outputs["Normal"], bsdf.inputs["Normal"])
out = g.node("ShaderNodeOutputMaterial")
img_node = g.node("ShaderNodeTexImage")
g.nt.nodes.active = img_node
plane.data.materials.clear()
plane.data.materials.append(sw)
N_full = N
N = 256
sw_n = bake_to_array("normal", sw, g, None, bsdf, None, out, img_node)
N = N_full
top = sw_n[256 // 2 - 40, 128, 1]      # image row near the top of the dome (v > 0.5)
bottom = sw_n[256 // 2 + 40, 128, 1]
right = sw_n[128, 256 // 2 + 40, 0]
check("normal convention: OpenGL (+Y up in the image, +X right)", top > 0.6 and bottom < 0.4 and right > 0.6,
      "dome: green top %.2f bottom %.2f, red right %.2f" % (top, bottom, right))
write_png(os.path.join(OUT, "maps", "normal_swatch.png"), sw_n, 8)

# keep the graph (with the clean material on the tile) for a person to open in Blender
plane.data.materials.clear()
plane.data.materials.append(bpy.data.materials["%s_clean" % R["slug"]])
bpy.data.materials.remove(sw)
os.makedirs(os.path.join(OUT, "source"), exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "source", R["slug"] + ".blend"), compress=True)
report["failed"] = [c["check"] for c in report["checks"] if not c["pass"]]
with open(os.path.join(OUT, "bake_report.json"), "w") as f:
    json.dump(report, f, indent=2)
print("BAKE %s: %d checks, %d failed" % ("OK" if not report["failed"] else "FAIL", len(report["checks"]), len(report["failed"])))
