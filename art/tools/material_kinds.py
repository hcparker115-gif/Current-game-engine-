# SPDX-License-Identifier: MIT
"""Material kinds for recipe format 0.2 (limestone, oak, woven canvas, dry soil). PROPOSED.

Pure numpy; no Blender API, so this file is MIT. bake_material_blender.py (GPL) bakes the
seamless noise fields each kind asks for (FIELDS) and passes them here; compose() turns them
into maps, and checks() measures the maps against the recipe.

Conventions (RESPONSE-001):
- base colour: the recipe gives sRGB endpoints (approximate art-directed texture values, not
  measured reflectance). A field t in [0, 1] interpolates between them in linear light.
- roughness: t in [0, 1] interpolated between the condition's range.
- height: peak-to-valley in mm. The stored height map spans exactly 0..1 and means
  0..height_pv_mm.
- normals: computed from that height at the physical texel size (wrap-around differences), so
  the normal map and the height map agree, and the maps tile.
- detail finer than the texel grid is not drawn: every noise is at most N/4 features per tile
  across (4 px per feature), checked by nyquist_ok(). Finer structure (oak pores, canvas fibres,
  soil silt) shows only as its average effect on colour and roughness.
- weathering in the tile is intrinsic surface ageing only (decision B): wear that follows a
  mesh's edges, contact or exposure is applied per mesh later.
"""
import hashlib, os, struct, zlib

import numpy as np

TAU = 2.0 * np.pi

# One field: (name, type, along, across, f_along, f_across, offset, detail)
# type "noise" (Blender 4D noise, Fac) or "cells" (Blender 4D Voronoi F1 distance).
# f_* are features per tile; along/across are integer (u, v) directions on the torus.
ISO = ((1, 0), (0, 1))


def _iso(name, typ, f, off, detail=0.0):
    return (name, typ, ISO[0], ISO[1], f, f, off, detail)


def fields(recipe):
    k = recipe["kind"]
    t = recipe["tile_m"][0]
    if k == "limestone":
        return [_iso("macro1", "noise", 7, 3.0, 2.0), _iso("macro2", "noise", 22, 11.0, 2.0),
                _iso("fine1", "noise", 180, 23.0, 1.0), _iso("fine2", "noise", 400, 37.0),
                _iso("pits", "noise", 250, 41.0), _iso("patch", "noise", 12, 53.0, 3.0)]
    if k == "oak":
        return [("warp", "noise", (1, 0), (0, 1), 2, 4, 3.0, 2.0),
                ("pores", "noise", (1, 0), (0, 1), 40, 500, 11.0, 0.0),
                ("fibre", "noise", (1, 0), (0, 1), 20, 380, 23.0, 0.0),
                ("tone", "noise", (1, 0), (0, 1), 2, 5, 37.0, 2.0),
                ("patch", "noise", (1, 0), (0, 1), 6, 12, 53.0, 2.0)]
    if k == "canvas":
        return [("weft_var", "noise", (1, 0), (0, 1), 24, 200, 3.0, 0.0),
                ("warp_var", "noise", (0, 1), (1, 0), 24, 200, 11.0, 0.0),
                ("mottle", "noise", ISO[0], ISO[1], 10, 10, 23.0, 3.0),
                ("fuzz", "noise", ISO[0], ISO[1], 400, 400, 37.0, 0.0),
                ("patch", "noise", ISO[0], ISO[1], 6, 6, 53.0, 2.0)]
    if k == "soil":
        return [_iso("clods", "cells", 110, 3.0), _iso("crumbs", "cells", 250, 11.0),
                _iso("grains", "noise", 420, 23.0), _iso("macro", "noise", 4, 37.0, 3.0),
                _iso("tone", "noise", 6, 47.0, 3.0), _iso("dust", "noise", 30, 53.0, 2.0)]
    raise ValueError("unknown material kind %r" % k)


def nyquist_ok(recipe, n):
    """Highest frequency per tile of any field (Blender noise adds octaves at 2x each) must
    leave at least 4 px per feature."""
    worst = 0.0
    for name, typ, a, c, fa, fc, off, detail in fields(recipe):
        worst = max(worst, max(fa, fc) * (2.0 ** int(detail)))
    return worst <= n / 4.0, worst


# --- small helpers ------------------------------------------------------------------------
def norm(x, lo=0.5, hi=99.5):
    """Robust [0, 1] rescale by percentiles, clipped."""
    a, b = np.percentile(x, [lo, hi])
    return np.clip((x - a) / max(b - a, 1e-9), 0.0, 1.0)


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def blur(x, sigma_px):
    """Wrap-around Gaussian blur (the tile is periodic, so the blur is too)."""
    n0, n1 = x.shape
    f0 = np.fft.fftfreq(n0)[:, None]
    f1 = np.fft.fftfreq(n1)[None, :]
    g = np.exp(-2.0 * (np.pi * sigma_px) ** 2 * (f0 ** 2 + f1 ** 2))
    return np.real(np.fft.ifft2(np.fft.fft2(x) * g))


def srgb_to_linear(c):
    c = np.asarray(c, dtype=np.float64)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def linear_to_srgb(x):
    x = np.clip(x, 0.0, 1.0)
    return np.where(x <= 0.0031308, x * 12.92, 1.055 * np.power(x, 1.0 / 2.4) - 0.055)


def normal_from_height(h01, pv_mm, tile_m):
    """OpenGL (+Y up in the image) tangent-space normals, encoded 0..1. Image rows go down;
    v goes up. h01 spans 0..1 = 0..pv_mm."""
    n = h01.shape[0]
    texel = tile_m / n
    h = h01 * pv_mm / 1000.0
    dhdu = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) / (2.0 * texel)
    dhdv = (np.roll(h, 1, axis=0) - np.roll(h, -1, axis=0)) / (2.0 * texel)
    v = np.stack([-dhdu, -dhdv, np.ones_like(h)], axis=2)
    v /= np.linalg.norm(v, axis=2, keepdims=True)
    return v * 0.5 + 0.5


def cavity_ao(h01, pv_mm, tile_m, ao):
    """Cheap cavity occlusion: how far a texel sits below its blurred neighbourhood, in mm.
    ao = {"sigma_mm", "depth_mm", "max"}; None means no AO (1.0)."""
    if not ao:
        return np.ones_like(h01)
    n = h01.shape[0]
    sigma_px = ao["sigma_mm"] / 1000.0 / (tile_m / n)
    depth = (blur(h01, sigma_px) - h01) * pv_mm
    return 1.0 - ao["max"] * np.clip(depth / ao["depth_mm"], 0.0, 1.0)


# --- kinds --------------------------------------------------------------------------------
def _limestone(F, cond, n):
    m = 0.65 * norm(F["macro1"]) + 0.35 * norm(F["macro2"])
    f = 0.5 * norm(F["fine1"]) + 0.5 * norm(F["fine2"])
    pit = smoothstep(0.80, 0.90, norm(F["pits"]))
    h = 0.70 * m + 0.15 * f - 0.15 * pit                      # relief is mostly mineral-scale
    col = 0.60 * m + 0.30 * f - 0.30 * pit
    rough = 0.45 * (1.0 - f) + 0.35 * pit + 0.20 * (1.0 - m)
    w = cond.get("weathering", 0.0)
    if w:
        cav = np.clip(blur(h, 6.0) - h, 0.0, None)
        cav = cav / max(np.percentile(cav, 99.5), 1e-9)
        patch = smoothstep(0.35, 0.75, norm(F["patch"]))
        col = col - w * (0.35 * cav + 0.20 * patch)          # grime settles in pores and patches
        rough = rough + w * (0.40 * cav + 0.25 * patch)
    return h, col, rough


def _oak(F, cond, n):
    v = (np.arange(n)[::-1, None] + 0.5) / n                   # v up the image
    v = np.repeat(v, n, axis=1)
    k = cond["_rings_per_tile"]
    phase = TAU * (k * v) + 2.5 * (norm(F["warp"]) - 0.5) * TAU / 2.0   # rings drift gently, not wave
    early = (0.5 + 0.5 * np.sin(phase)) ** 3                  # narrow porous earlywood band
    pores = smoothstep(0.55, 0.85, norm(F["pores"])) * (0.3 + 0.7 * early)
    fibre = norm(F["fibre"])
    tone = norm(F["tone"])
    # sanded oak: fine fibre streaks carry most of the relief; earlywood sits only slightly lower
    h = -0.20 * early - 0.30 * pores + 0.50 * fibre
    col = -0.30 * early - 0.20 * pores + 0.30 * fibre + 0.20 * tone
    rough = 0.45 * early + 0.35 * pores + 0.20 * (1.0 - fibre)
    w = cond.get("weathering", 0.0)
    if w:
        patch = norm(F["patch"])
        h = h - w * 0.25 * early                               # softer earlywood wears: raised grain
        col = col - w * (0.25 * pores + 0.10 * patch)
        rough = rough + w * (0.30 * early + 0.20 * patch)
    return h, col, rough


def _weave(n, pitch_px, ss=4):
    """Plain weave height (0..~1.5) at n x n px, thread pitch in px, supersampled ss x ss."""
    m = n * ss
    p = pitch_px * ss
    c = (np.arange(m) + 0.5) / p                               # thread coordinates
    i = np.floor(c).astype(np.int64)
    s = c - i
    prof = np.sqrt(np.clip(1.0 - (2.0 * s - 1.0) ** 2, 0.0, 1.0))
    und = np.cos(np.pi * (c - 0.5))                            # +-1 at thread centres
    # weft runs along x (row index j from y), warp along y (column index i from x)
    sgn_j = np.where(i % 2 == 0, 1.0, -1.0)
    # tightly packed threads: the shallow gap between neighbours (GAP) stays well below the
    # over/under undulation, so the crossings read as capsules along their own thread (a basket
    # texture), not as a grid of gaps (a checkerboard)
    GAP = 0.3
    weft = 0.5 * und[None, :] * sgn_j[:, None] + GAP * prof[:, None]   # [y, x]
    warp = -0.5 * und[:, None] * sgn_j[None, :] + GAP * prof[None, :]
    h = np.maximum(weft, warp)
    top_weft = (weft >= warp)
    h = h.reshape(n, ss, n, ss).mean(axis=(1, 3))
    top_weft = top_weft.reshape(n, ss, n, ss).mean(axis=(1, 3))
    return h, top_weft


def _canvas(F, cond, n):
    h, top_weft = _weave(n, cond["_pitch_px"])
    # Phase the weave 1 px off the texel grid. Godot builds mips by 2 x 2 averaging; aligned, the
    # first mip keeps the weave at full strength and the next drops it to nothing, which
    # shimmers as moire at grazing angles (seen on the RTX 5070 Ti board run). Off by 1 px,
    # every 2 x 2 block straddles a thread edge, so the weave fades out mip by mip instead
    # (normal strength 0.52, 0.08, 0.04, 0). The full-resolution weave is unchanged.
    ph = cond.get("_weave_phase_px", 1)
    h = np.roll(np.roll(h, ph, axis=0), ph, axis=1)
    top_weft = np.roll(np.roll(top_weft, ph, axis=0), ph, axis=1)
    var = top_weft * norm(F["weft_var"]) + (1.0 - top_weft) * norm(F["warp_var"])
    mottle = norm(F["mottle"])
    fuzz = norm(F["fuzz"])
    hn = norm(h, 0.0, 100.0)
    col = 0.35 * hn + 0.20 * var + 0.20 * mottle + 0.25 * fuzz
    rough = 0.45 * (1.0 - hn) + 0.30 * fuzz + 0.25 * (1.0 - var)
    h = h + 0.05 * (var - 0.5)
    w = cond.get("weathering", 0.0)
    if w:
        patch = smoothstep(0.2, 0.9, norm(F["patch"]))
        col = col - w * (0.12 * patch + 0.20 * (1.0 - hn))   # dirt in the weave's hollows
        rough = rough + w * (0.30 * hn + 0.20 * patch)          # fibres on the crowns roughen
    return h, col, rough


def _soil(F, cond, n):
    clods = 1.0 - norm(F["clods"])
    crumbs = 1.0 - norm(F["crumbs"])
    grains = norm(F["grains"])
    macro = norm(F["macro"])
    tone = norm(F["tone"])
    h = 0.45 * clods ** 1.5 + 0.25 * crumbs + 0.15 * grains + 0.15 * macro
    col = 0.45 * norm(h) + 0.20 * grains + 0.35 * tone          # dry tops lighter, crevices darker
    rough = 0.40 * norm(h) + 0.30 * grains + 0.30 * (1.0 - tone)
    w = cond.get("weathering", 0.0)
    if w:
        dust = smoothstep(0.3, 0.8, norm(F["dust"]))
        col = col + w * 0.25 * dust                              # dry dust settles, lighter
        rough = rough + w * 0.30 * dust
        h = h - w * 0.15 * macro * clods                         # trodden clods flatten
    return h, col, rough


KINDS = {"limestone": _limestone, "oak": _oak, "canvas": _canvas, "soil": _soil}


def prepare(recipe):
    """Derived per-recipe constants, recorded in the report."""
    n = int(recipe["size_px"])
    tile = recipe["tile_m"][0]
    out = {}
    if recipe["kind"] == "oak":
        spacing = recipe["pattern"]["ring_spacing_mm"]
        out["_rings_per_tile"] = int(round(tile * 1000.0 / spacing))
    if recipe["kind"] == "canvas":
        repeat = recipe["pattern"]["weave_repeat_mm"]
        texel_mm = tile * 1000.0 / n
        pitch = int(round(repeat / texel_mm / 2.0))            # two threads per repeat
        if n % (2 * pitch):
            raise ValueError("weave repeat must divide the tile")
        out["_pitch_px"] = pitch
        out["weave_repeat_mm_snapped"] = 2 * pitch * texel_mm
        out["weave_repeats_per_tile"] = n // (2 * pitch)
    return out


def compose(recipe, F, cond_name):
    n = int(recipe["size_px"])
    tile = recipe["tile_m"][0]
    cond = dict(recipe["conditions"][cond_name])
    cond.update(prepare(recipe))
    h, col, rough = KINDS[recipe["kind"]](F, cond, n)
    h01 = (h - h.min()) / (h.max() - h.min())                 # exactly 0..1 = 0..height_pv_mm
    lo, hi = srgb_to_linear(np.array(recipe["base_color_srgb"], dtype=np.float64) / 255.0)
    tcol = norm(col)
    base = lo[None, None, :] + (hi - lo)[None, None, :] * tcol[:, :, None]
    rlo, rhi = cond["roughness"]
    r = rlo + (rhi - rlo) * norm(rough)
    pv = recipe["height_pv_mm"]
    normal = normal_from_height(h01, pv, tile)
    ao = cavity_ao(h01, pv, tile, recipe.get("ao"))
    return {"base_linear": base, "roughness": r, "height": h01, "normal": normal, "ao": ao,
            "_tcol": tcol}


# --- checks -------------------------------------------------------------------------------
def seam_rank(a):
    """Percentile of the wrap-around step among interior steps (max of both axes)."""
    a = a if a.ndim == 2 else a.mean(axis=2)
    ranks = []
    for axis in (0, 1):
        inner = np.abs(np.diff(a, axis=axis)).mean(axis=1 - axis)
        wrap = np.abs(np.take(a, 0, axis=axis) - np.take(a, -1, axis=axis)).mean()
        ranks.append(100.0 * (inner < wrap).mean())
    return max(ranks)


def checks(recipe, cond_name, out):
    """[(name, ok, detail)] for one condition's composed maps (before 8-bit quantisation)."""
    res = []
    c = cond_name + ": "
    cond = recipe["conditions"][cond_name]
    n = int(recipe["size_px"])
    rlo, rhi = cond["roughness"]
    r = out["roughness"]
    p1, p50, p99 = np.percentile(r, [1, 50, 99])
    res.append((c + "roughness in recipe range", rlo - 0.005 <= p1 and p99 <= rhi + 0.005,
                "p1 %.3f p50 %.3f p99 %.3f, range %s" % (p1, p50, p99, cond["roughness"])))
    res.append((c + "roughness uses its range", (p99 - p1) >= 0.5 * (rhi - rlo), "p1..p99 spans %.3f of %.3f" % (p99 - p1, rhi - rlo)))
    srgb = np.round(linear_to_srgb(out["base_linear"]) * 255.0)
    lo, hi = np.array(recipe["base_color_srgb"][0]), np.array(recipe["base_color_srgb"][1])
    smin, smax = srgb.reshape(-1, 3).min(axis=0), srgb.reshape(-1, 3).max(axis=0)
    res.append((c + "base colour inside the art-directed sRGB range", bool(np.all(smin >= lo - 1) and np.all(smax <= hi + 1)),
                "sRGB min %s max %s, range %s..%s" % (smin.astype(int).tolist(), smax.astype(int).tolist(), lo.tolist(), hi.tolist())))
    t1, t99 = np.percentile(out["_tcol"], [1, 99])
    res.append((c + "base colour uses its range (not flat)", t99 - t1 >= 0.5, "p1..p99 covers %.2f of the range" % (t99 - t1)))
    nv = out["normal"] * 2.0 - 1.0
    length = np.linalg.norm(nv, axis=2)
    res.append((c + "normals are unit length", abs(length.mean() - 1.0) < 0.001, "length mean %.4f" % length.mean()))
    mean_n = nv.reshape(-1, 3).mean(axis=0)
    res.append((c + "normals average straight up (no tilt baked in)", abs(mean_n[0]) < 0.01 and abs(mean_n[1]) < 0.01,
                "mean %s" % np.round(mean_n, 4).tolist()))
    tilt = np.degrees(np.arccos(np.clip(nv[:, :, 2], -1, 1)))
    t50, t99 = np.percentile(tilt, [50, 99])
    lim = recipe["checks"]["tilt_p99_max_deg"]
    res.append((c + "normal map carries relief after 8-bit encoding", t50 > 0.5, "tilt p50 %.2f deg (one 8-bit step is about 0.45 deg)" % t50))
    res.append((c + "relief within the recipe's limit", t99 < lim, "tilt p99 %.1f deg, limit %.0f" % (t99, lim)))
    h = out["height"]
    pv = (h.max() - h.min()) * recipe["height_pv_mm"]
    res.append((c + "height peak-to-valley is the recipe's", abs(pv - recipe["height_pv_mm"]) < 1e-9,
                "%.4f mm (recipe %.4f mm)" % (pv, recipe["height_pv_mm"])))
    dx = np.abs(np.diff(h, axis=1)).mean()
    dy = np.abs(np.diff(h, axis=0)).mean()
    pat = recipe["pattern"]["direction"]
    if pat == "U":
        res.append((c + "grain runs along U", dy > 2.0 * dx, "step across %.5f vs along %.5f" % (dy, dx)))
    elif pat == "isotropic":
        res.append((c + "pattern is isotropic", 0.8 < dy / dx < 1.25, "step ratio across/along %.3f" % (dy / dx)))
    elif pat == "weave":
        spec = np.abs(np.fft.rfft(h - h.mean(), axis=1)).mean(axis=0)
        k = int(np.argmax(spec[1:])) + 1
        speq = np.abs(np.fft.rfft(h - h.mean(), axis=0)).mean(axis=1)
        kq = int(np.argmax(speq[1:])) + 1
        want = prepare(recipe)["weave_repeats_per_tile"]
        res.append((c + "weave repeats on both axes at the snapped period", k in (want, 2 * want) and kq in (want, 2 * want),
                    "spectral peak %d (U) and %d (V) cycles per tile; weave %d, thread %d" % (k, kq, want, 2 * want)))
    for name, arr in (("base_color", out["base_linear"]), ("roughness", r), ("height", h), ("normal", out["normal"]), ("ao", out["ao"])):
        if name == "ao" and not recipe.get("ao"):
            continue
        rk = seam_rank(arr)
        res.append((c + "%s tiles without a seam" % name, rk <= 99.9, "wrap step at percentile %.1f of interior steps" % rk))
    if recipe.get("ao"):
        a1 = np.percentile(out["ao"], 1)
        res.append((c + "AO stays a subtle cavity term", a1 >= 1.0 - recipe["ao"]["max"] - 1e-9 and out["ao"].mean() > 0.85,
                    "AO p1 %.3f mean %.3f" % (a1, out["ao"].mean())))
    return res


def dome_swatch(n=256):
    """A dome through normal_from_height: proves the convention of the function the maps use."""
    y, x = np.mgrid[0:n, 0:n]
    r2 = ((x + 0.5) / n - 0.5) ** 2 + ((y + 0.5) / n - 0.5) ** 2
    h = np.maximum(1.0 - r2 * 16.0, 0.0)
    return normal_from_height(h, 50.0, 1.0)


def write_png(path, arr, depth):
    """arr: HxW (gray) or HxWx3 floats in [0,1]. Fixed zlib level, no metadata: reproducible bytes."""
    a = np.clip(arr, 0.0, 1.0)
    h, w = a.shape[:2]
    ch = 1 if a.ndim == 2 else a.shape[2]
    q = np.round(a * 65535.0).astype(">u2") if depth == 16 else np.round(a * 255.0).astype(np.uint8)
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
