#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Bake a material recipe to maps and write its asset record (schema v0.3, PROPOSED).

    python3 art/tools/bake_material.py art/calibration/materials/brushed_steel/recipe.json

Runs Blender headless on bake_material_blender.py (GPL, kept separate), which writes, next to
the recipe:
    maps/<condition>/{base_color,normal,roughness,metallic,height,orm}.png
    maps/normal_swatch.png       the dome used to prove the normal convention
    source/<slug>.blend          the node graph, for a person to open in Blender
    bake_report.json             the checks (ranges, unit normals, seams, grain direction,
                                 OpenGL convention)
Then writes manifest.json: every map with its role, colour space, size, bit depth and SHA-256,
the recipe and source hashes, the tool versions and the tests, all `proposed`/`pending` until the
owner approves an exact output digest.

An approved version is immutable. If the record at this recipe's version is approved, the bake
runs, and its outputs are compared with the approved digest: identical outputs leave every file
and the record exactly as they were ("rebake matches approval"); different outputs are thrown
away, the approved files are restored, and the bake fails. To change an approved material,
raise the recipe's version.

Exit status is non-zero if Blender fails or any bake check fails. Needs Blender 4.0+ on PATH
(or BLENDER=/path/to/blender).
"""
import json, os, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import manifest_check as mc

ROOT = mc.ROOT
ROLES = [("base_color", "srgb"), ("normal", "linear"), ("roughness", "linear"), ("metallic", "linear"), ("height", "linear")]


def rel(path):
    return os.path.relpath(path, ROOT).replace(os.sep, "/")


def git_commit():
    """The commit the tools ran from, with "+dirty" if tracked files had local changes."""
    try:
        head = subprocess.run(["git", "-C", ROOT, "rev-parse", "HEAD"], capture_output=True, text=True, check=True).stdout.strip()
        dirty = subprocess.run(["git", "-C", ROOT, "status", "--porcelain", "--untracked-files=no"],
                               capture_output=True, text=True, check=True).stdout.strip()
        return head + ("+dirty" if dirty else "")
    except (OSError, subprocess.CalledProcessError):
        return "unknown"


PROTECTED = ["maps", "source", "bake_report.json"]


def main(argv):
    if len(argv) != 1:
        print(__doc__)
        return 2
    recipe_path = os.path.abspath(argv[0])
    d = os.path.dirname(recipe_path)
    recipe = mc.load_json(recipe_path)
    blender = os.environ.get("BLENDER") or shutil.which("blender")
    if not blender:
        print("BAKE FAIL: Blender not found (put it on PATH or set BLENDER)")
        return 1
    old = mc.load_json(os.path.join(d, "manifest.json")) if os.path.isfile(os.path.join(d, "manifest.json")) else {}
    frozen = old.get("status") == "approved" and old.get("version") == recipe["version"]
    backup = None
    if frozen:
        backup = tempfile.mkdtemp(prefix="bake-approved-")
        for name in PROTECTED:
            src = os.path.join(d, name)
            if os.path.isdir(src):
                shutil.copytree(src, os.path.join(backup, name))
            elif os.path.isfile(src):
                shutil.copy2(src, os.path.join(backup, name))
    try:
        return bake(recipe, recipe_path, d, blender, old, backup)
    finally:
        if backup:
            for name in PROTECTED:
                dst, src = os.path.join(d, name), os.path.join(backup, name)
                if os.path.isdir(dst):
                    shutil.rmtree(dst)
                elif os.path.isfile(dst):
                    os.remove(dst)
                if os.path.isdir(src):
                    shutil.copytree(src, dst)
                elif os.path.isfile(src):
                    shutil.copy2(src, dst)
            shutil.rmtree(backup)


def bake(recipe, recipe_path, d, blender, old, frozen):
    cmd = [blender, "-b", "--factory-startup", "--python", os.path.join(HERE, "bake_material_blender.py"), "--", recipe_path, d]
    p = subprocess.run(cmd, capture_output=True, text=True)
    for line in p.stdout.splitlines():
        if line.startswith(("baking", "  ok", "  FAIL", "BAKE", "Blender 4", "Blender 5")):
            print(line)
    report_path = os.path.join(d, "bake_report.json")
    if p.returncode != 0 or not os.path.isfile(report_path):
        print(p.stdout[-3000:], p.stderr[-3000:])
        print("BAKE FAIL: Blender exited with %d" % p.returncode)
        return 1
    report = mc.load_json(report_path)
    v1 = recipe.get("kind", "brushed_metal") == "brushed_metal"
    n = int(recipe["size_px"])
    maps = []
    for cond in recipe["conditions"]:
        for role, cs in ROLES + [("orm", "linear")]:
            path = os.path.join(d, "maps", cond, role + ".png")
            w, h, depth = mc.png_info(path)
            entry = {"role": role, "condition": cond, "uri": rel(path), "color_space": cs,
                     "sha256": mc.sha256_file(path), "size_px": [w, h], "bit_depth": depth}
            if role == "orm":
                entry["derived"] = True
            maps.append(entry)
    blend = os.path.join(d, "source", recipe["slug"] + ".blend")
    m = {
        "schema_version": "0.3",
        "id": recipe["id"],
        "version": recipe["version"],
        "status": "proposed",
        "category": "material",
        "tags": old.get("tags") or (["pilot", "ad-008", "metal", "procedural", "implementation-test"] if v1
                                    else ["pilot", "ad-008", recipe["kind"], "procedural", "response-001"]),
        "style": old.get("style") or {"id": "neutral-calibration", "version": "0.2.0", "sha256": None},
        "source": {
            # the recipe (with the bake script, pinned in tools) is the source: it reproduces the
            # maps byte for byte. The .blend is a convenience copy of the node graph for a person
            # to open; Blender writes different bytes on every save, so it is not hashed.
            "uri": rel(recipe_path), "sha256": mc.sha256_file(recipe_path),
            "recipe_uri": rel(recipe_path), "recipe_sha256": mc.sha256_file(recipe_path),
            "license": "MIT",
            "provenance": "Procedural: generated by art/tools/bake_material.py (Blender %s, Cycles bake) from the recipe; "
                          "no scans or third-party images. The node graph is in %s (not hashed: Blender's saves are not "
                          "byte-reproducible). %s" % (report["blender"], rel(blend), recipe.get("base_color_source", "")),
            "tools": [{"name": "Blender", "version": report["blender"]}]
                     + [{"name": n, "uri": rel(os.path.join(HERE, n)), "sha256": mc.sha256_file(os.path.join(HERE, n))}
                        for n in ("bake_material.py", "bake_material_blender.py") + (() if v1 else ("material_kinds.py",))]
                     + [{"name": "git", "version": git_commit()}],
        },
        "dependencies": [],
        "variants": [],
        "physical": {
            "dimensions_m": recipe["tile_m"],
            "texels_per_meter": n / recipe["tile_m"][0],
            # format 0.1 (steel): the recipe's amplitude parameter. Format 0.2: peak-to-valley
            # (RESPONSE-001), and the height map spans exactly 0..1 of it.
            "height_amplitude_mm": recipe["height_amplitude_mm"] if v1 else recipe["height_pv_mm"],
            "pivot": "tile; U along +X, V along +Y of the texture; " + (
                "grain along U" if v1 else {"U": "grain along U", "isotropic": "isotropic",
                                            "weave": "plain weave, warp along V, weft along U"}[recipe["pattern"]["direction"]]),
            "normal_convention": recipe["normal_convention"],
            "maps": maps,
        },
        "tests": [
            {"id": "bake-checks", "state": "fail" if report["failed"] else "pass", "report_uri": rel(report_path),
             "reason": "%d checks: ranges, unit normals, %sseams, pattern direction, OpenGL swatch"
                       % (len(report["checks"]), "" if v1 else "height peak-to-valley, sub-texel filtering, ")},
        ] + [t for t in old.get("tests", []) if t.get("id") != "bake-checks"],
        "validation": {"state": "pending", "report_uri": None},
        "approval": None,
    }
    if len(m["tests"]) == 1:
        m["tests"] += [
            {"id": "godot-import", "state": "pending", "reason": "art/calibration/tools/build_board.gd + validate"},
            {"id": "board-render-gpu", "state": "pending", "reason": "material board on the owner's GPU"},
            {"id": "owner-review", "state": "pending", "reason": "identity: " + (
                "reads as brushed steel, not chrome, plastic or wet" if v1 else recipe["identity"])},
        ]
    if frozen:
        want, got = old["approval"]["output_sha256"], mc.output_digest(m)
        if got == want and not report["failed"]:
            print("BAKE OK: rebake matches approval %s; %s %s and its files are unchanged" % (want[:12], recipe["id"], recipe["version"]))
            return 0
        print("BAKE FAIL: %s %s is approved (%s) and this bake gives %s. The approved files are restored. "
              "Raise the recipe's version to make a new one." % (recipe["id"], recipe["version"], want[:12], got[:12]))
        return 1
    with open(os.path.join(d, "manifest.json"), "w") as f:
        json.dump(m, f, indent=2)
        f.write("\n")
    rep, _ = mc.check([os.path.join(d, "manifest.json")])
    for level, where, msg in rep.items:
        print("%s %s: %s" % (level, where, msg))
    if report["failed"] or rep.failed:
        print("BAKE FAIL: %s" % (", ".join(report["failed"]) or "manifest check"))
        return 1
    print("BAKE OK: %s, %d maps, manifest %s" % (recipe["slug"], len(maps), rel(os.path.join(d, "manifest.json"))))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
