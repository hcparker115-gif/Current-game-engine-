#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Build the AD-009 pilot modular kit from its recipe and write one asset record per piece
(schema v0.3, PROPOSED).

    python3 art/tools/forge_kit.py art/calibration/kit/recipe.json

Runs Blender headless on forge_kit_blender.py (GPL, kept separate), which writes, next to the
recipe:
    <piece>/<piece>.glb        render mesh (UV1 physical, UV2 unique) + "-convcolonly" collision
    <piece>/wear_mask.png      baked weathering mask on UV2 (R edge, G cavity, B ground), linear
    axis_marker.glb            asymmetric marker for the axis-conversion test
    source/kit.blend           for a person to open (not hashed: Blender saves differ each time)
    geometry_report.json       the checks
Then writes <piece>/manifest.json. Each piece depends on the exact versions and output digests
of the materials it uses. Approved pieces are frozen like approved materials: identical
outputs leave them untouched, different outputs are restored and the run fails.
"""
import json, os, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import manifest_check as mc
from bake_material import git_commit, rel

ROOT = mc.ROOT
PROTECTED_FILES = ["wear_mask.png"]


def material_record(mid):
    for p in sorted(__import__("glob").glob(os.path.join(ROOT, "art", "calibration", "materials", "*", "manifest.json"))):
        m = mc.load_json(p)
        if m["id"] == mid:
            return m
    raise SystemExit("material %s has no record" % mid)


def main(argv):
    if len(argv) != 1:
        print(__doc__)
        return 2
    recipe_path = os.path.abspath(argv[0])
    d = os.path.dirname(recipe_path)
    recipe = mc.load_json(recipe_path)
    blender = os.environ.get("BLENDER") or shutil.which("blender")
    if not blender:
        print("KIT FAIL: Blender not found")
        return 1
    olds = {}
    for name in recipe["pieces"]:
        mp = os.path.join(d, name, "manifest.json")
        olds[name] = mc.load_json(mp) if os.path.isfile(mp) else {}
    frozen = [n for n, o in olds.items() if o.get("status") == "approved" and o.get("version") == recipe["version"]]
    backup = tempfile.mkdtemp(prefix="kit-approved-")
    for n in frozen:
        shutil.copytree(os.path.join(d, n), os.path.join(backup, n))
    try:
        return run(recipe, recipe_path, d, blender, olds, frozen)
    finally:
        for n in frozen:
            shutil.rmtree(os.path.join(d, n))
            shutil.copytree(os.path.join(backup, n), os.path.join(d, n))
        shutil.rmtree(backup)


def run(recipe, recipe_path, d, blender, olds, frozen):
    cmd = [blender, "-b", "--factory-startup", "--python", os.path.join(HERE, "forge_kit_blender.py"), "--", recipe_path, d]
    p = subprocess.run(cmd, capture_output=True, text=True)
    for line in p.stdout.splitlines():
        if line.startswith(("building", "baking", "  ok", "  FAIL", "KIT")):
            print(line)
    rp = os.path.join(d, "geometry_report.json")
    if p.returncode != 0 or not os.path.isfile(rp):
        print(p.stdout[-3000:], p.stderr[-3000:])
        print("KIT FAIL: Blender exited with %d" % p.returncode)
        return 1
    report = mc.load_json(rp)
    tools = [{"name": "Blender", "version": report["blender"]}] + [
        {"name": n, "uri": rel(os.path.join(HERE, n)), "sha256": mc.sha256_file(os.path.join(HERE, n))}
        for n in ("forge_kit.py", "forge_kit_blender.py", "material_kinds.py")] + [{"name": "git", "version": git_commit()}]
    mats = {k: material_record(v["id"]) for k, v in recipe["materials"].items()}
    bad = list(report["failed"])
    for name, spec in recipe["pieces"].items():
        pd = os.path.join(d, name)
        info = report["pieces"][name]
        glb = os.path.join(pd, name + ".glb")
        mask = os.path.join(pd, "wear_mask.png")
        w, h, depth = mc.png_info(mask)
        old = olds[name]
        own = [c for c in report["checks"] if c["check"].startswith(name + ":")]
        shared = [c for c in report["checks"] if c["check"].startswith("seam:") and name.split("_")[0] in c["check"]]
        failed = [c["check"] for c in own + shared if not c["pass"]]
        m = {
            "schema_version": "0.3", "id": spec["id"], "version": recipe["version"], "status": "proposed",
            "category": "mesh",
            "tags": ["pilot", "ad-009", "modular" if spec.get("modular", True) else "prop", "procedural"],
            "style": old.get("style") or {"id": "neutral-calibration", "version": "0.2.0", "sha256": None},
            "source": {
                "uri": rel(recipe_path), "sha256": mc.sha256_file(recipe_path),
                "recipe_uri": rel(recipe_path), "recipe_sha256": mc.sha256_file(recipe_path),
                "license": "MIT",
                "provenance": "Procedural: built by art/tools/forge_kit.py (Blender %s, bmesh; Cycles bake of the wear "
                              "mask) from the kit recipe; no scans or third-party meshes. The Blender scene is %s "
                              "(not hashed: Blender's saves are not byte-reproducible)." % (report["blender"], rel(os.path.join(d, "source", "kit.blend"))),
                "tools": tools,
            },
            "dependencies": [{"id": mats[k]["id"], "version": mats[k]["version"], "sha256": mc.output_digest(mats[k])}
                             for k in info["materials"]],
            "variants": [{"name": "runtime glTF (render mesh, UV1 physical, UV2 unique, convex collision boxes)",
                          "tier": "high", "platform": "any", "uri": rel(glb), "sha256": mc.sha256_file(glb),
                          "bytes": os.path.getsize(glb), "resident_bytes": None}],
            "physical": {
                "dimensions_m": spec["dimensions_m"],
                "pivot": spec["pivot"] + ". Front faces Godot +Z.",
                "maps": [{"role": "weathering_mask", "uri": rel(mask), "color_space": "linear", "sha256": mc.sha256_file(mask),
                          "size_px": [w, h], "bit_depth": depth}],
            },
            "tests": [
                {"id": "geometry-checks", "state": "fail" if failed else "pass", "report_uri": rel(os.path.join(d, "geometry_report.json")),
                 "reason": "%d checks: finite, no degenerates, outward normals, size, grid, physical UV1, non-overlapping UV2, "
                           "collision, wear mask%s; %d triangles" % (len(own) + len(shared), ", seam fit" if shared else "", info["triangles"])},
            ] + [t for t in old.get("tests", []) if t.get("id") != "geometry-checks"],
            "validation": {"state": "pending", "report_uri": None},
            "approval": None,
        }
        if len(m["tests"]) == 1:
            m["tests"] += [
                {"id": "godot-import", "state": "pending", "reason": "art/calibration/tools/validate_kit.gd"},
                {"id": "board-render-gpu", "state": "pending", "reason": "kit board on the owner's GPU"},
                {"id": "owner-review", "state": "pending", "reason": "identity, modular fit and silhouette at three distances (AD-009)"},
            ]
        if name in frozen:
            want, got = old["approval"]["output_sha256"], mc.output_digest(m)
            if got != want:
                print("KIT FAIL: %s %s is approved (%s); this build gives %s. Approved files restored." % (spec["id"], recipe["version"], want[:12], got[:12]))
                bad.append(name)
            else:
                print("%s: rebuild matches approval %s; unchanged" % (name, want[:12]))
            continue
        with open(os.path.join(pd, "manifest.json"), "w") as f:
            json.dump(m, f, indent=2)
            f.write("\n")
        bad += failed
    rep, _ = mc.check(mc.find_manifests(ROOT))
    for level, where, msg in rep.items:
        print("%s %s: %s" % (level, where, msg))
    if bad or rep.failed:
        print("KIT FAIL")
        return 1
    print("KIT OK: %d pieces" % len(recipe["pieces"]))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
