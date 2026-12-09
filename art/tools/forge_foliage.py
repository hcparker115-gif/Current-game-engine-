#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Build the courtyard foliage pilot from its recipe and write one asset record per species
(schema v0.3, PROPOSED).

    python3 art/tools/forge_foliage.py art/calibration/foliage/recipe.json

Runs Blender headless on forge_foliage_blender.py (GPL, kept separate), which writes, next to the
recipe:
    <species>/<species>.glb    the species' variants (<species>_v0..), geometry with vertex colour:
                               RGB albedo (linear), A wind weight (0 anchored .. 1 free tip)
    foliage_report.json        the checks
Then writes <species>/manifest.json. Approved species are frozen: if a rebuild would change an
approved species' output, its files are restored and the run fails.
"""
import json, os, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import manifest_check as mc
from bake_material import git_commit, rel

SHADER_ID = "TC-SHD-000002"


def main(argv):
    if len(argv) != 1:
        print(__doc__)
        return 2
    recipe_path = os.path.abspath(argv[0])
    d = os.path.dirname(recipe_path)
    recipe = mc.load_json(recipe_path)
    blender = os.environ.get("BLENDER") or shutil.which("blender")
    if not blender:
        print("FOLIAGE FAIL: Blender not found")
        return 1
    olds = {n: (mc.load_json(os.path.join(d, n, "manifest.json")) if os.path.isfile(os.path.join(d, n, "manifest.json")) else {})
            for n in recipe["species"]}
    frozen = [n for n, o in olds.items() if o.get("status") == "approved" and o.get("version") == recipe["version"]]
    backup = tempfile.mkdtemp(prefix="foliage-approved-")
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
    cmd = [blender, "-b", "--factory-startup", "--python", os.path.join(HERE, "forge_foliage_blender.py"), "--", recipe_path, d]
    p = subprocess.run(cmd, capture_output=True, text=True)
    for line in p.stdout.splitlines():
        if line.startswith(("building", "  ok", "  FAIL", "FOLIAGE")):
            print(line)
    rp = os.path.join(d, "foliage_report.json")
    if p.returncode != 0 or not os.path.isfile(rp):
        print(p.stdout[-3000:], p.stderr[-3000:])
        print("FOLIAGE FAIL: Blender exited with %d" % p.returncode)
        return 1
    report = mc.load_json(rp)
    tools = [{"name": "Blender", "version": report["blender"]}] + [
        {"name": n, "uri": rel(os.path.join(HERE, n)), "sha256": mc.sha256_file(os.path.join(HERE, n))}
        for n in ("forge_foliage.py", "forge_foliage_blender.py")] + [{"name": "git", "version": git_commit()}]
    bad = list(report["failed"])
    for name, spec in recipe["species"].items():
        pd = os.path.join(d, name)
        glb = os.path.join(pd, name + ".glb")
        info = report["species"][name]["variants"]
        own = [c for c in report["checks"] if c["check"].startswith(name)]
        failed = [c["check"] for c in own if not c["pass"]]
        old = olds[name]
        aabbs = [v["aabb_godot"] for v in info]
        dims = [round(max(b[1][i] - b[0][i] for b in aabbs), 3) for i in range(3)]
        m = {
            "schema_version": "0.3", "id": spec["id"], "version": recipe["version"], "status": "proposed",
            "category": "mesh",
            "tags": ["pilot", "foliage", "ad-011", "procedural", "request-002", name],
            "style": old.get("style") or {"id": recipe["style"]["id"], "version": recipe["style"]["version"], "sha256": None},
            "source": {
                "uri": rel(recipe_path), "sha256": mc.sha256_file(recipe_path),
                "recipe_uri": rel(recipe_path), "recipe_sha256": mc.sha256_file(recipe_path),
                "license": "MIT",
                "provenance": "Procedural: built by art/tools/forge_foliage.py (Blender %s, from_pydata) from the foliage "
                              "recipe, after RESPONSE-002's planting schedule; geometry with vertex colour, no textures, "
                              "scans or third-party meshes." % report["blender"],
                "tools": tools,
            },
            "dependencies": [],
            "variants": [{"name": "runtime glTF (%d variants: %s_v0..; vertex colour RGB albedo, A wind weight)" % (len(info), name),
                          "tier": "high", "platform": "any", "uri": rel(glb), "sha256": mc.sha256_file(glb),
                          "bytes": os.path.getsize(glb), "resident_bytes": None}],
            "physical": {
                "dimensions_m": dims,
                "pivot": spec.get("placement", "") + ". Pivot at the plant's root on the ground (ivy: the wall face's foot); Godot +Y up.",
                "maps": [],
            },
            "tests": [
                {"id": "geometry-checks", "state": "fail" if failed else "pass", "report_uri": rel(os.path.join(d, "foliage_report.json")),
                 "reason": "%d checks: finite, no degenerates, triangle budget, size, wind anchoring, albedo range, vertex colour "
                           "exported; %s triangles" % (len(own), "/".join(str(v["triangles"]) for v in info))},
            ] + [t for t in old.get("tests", []) if t.get("id") != "geometry-checks"],
            "validation": {"state": "pending", "report_uri": None},
            "approval": None,
        }
        if len(m["tests"]) == 1:
            m["tests"] += [
                {"id": "godot-import", "state": "pending", "reason": "imported and rendered with the foliage shader (%s) in Ashen Court's tests/foliage_board.tscn" % SHADER_ID},
                {"id": "board-render-gpu", "state": "pending", "reason": "wind, backlight and density on the owner's GPU (REQUEST-003 stage C)"},
                {"id": "owner-review", "state": "pending", "reason": "silhouette, colour and density against RESPONSE-002's courtyard-plants panel"},
            ]
        if name in frozen:
            want, got = old["approval"]["output_sha256"], mc.output_digest(m)
            if got != want:
                print("FOLIAGE FAIL: %s is approved (%s); this build gives %s. Approved files restored." % (spec["id"], want[:12], got[:12]))
                bad.append(name)
            continue
        with open(os.path.join(pd, "manifest.json"), "w") as f:
            json.dump(m, f, indent=2)
            f.write("\n")
    write_shader_record(recipe, recipe_path, d)
    print("FOLIAGE %s: %d species" % ("OK" if not bad else "FAIL", len(recipe["species"])))
    return 1 if bad else 0


def write_shader_record(recipe, recipe_path, d):
    """The foliage shader's record (PROPOSED), next to the other calibration shaders. Left alone
    once approved."""
    sd = os.path.join(mc.ROOT, "art", "calibration", "shaders", "foliage_wind")
    src = os.path.join(sd, "foliage_wind.gdshader")
    mp = os.path.join(sd, "manifest.json")
    old = mc.load_json(mp) if os.path.isfile(mp) else {}
    if old.get("status") == "approved":
        return
    m = {
        "schema_version": "0.3", "id": SHADER_ID, "version": recipe["version"], "status": "proposed",
        "category": "shader", "tags": ["pilot", "foliage", "ad-013", "wind", "request-002"],
        "style": {"id": recipe["style"]["id"], "version": recipe["style"]["version"], "sha256": None},
        "source": {
            "uri": rel(src), "sha256": mc.sha256_file(src),
            "recipe_uri": rel(recipe_path), "recipe_sha256": mc.sha256_file(recipe_path),
            "license": "MIT",
            "provenance": "Hand-written Godot spatial shader after RESPONSE-002's foliage record: vertex-colour albedo, "
                          "wind sway weighted by vertex alpha with a per-instance phase (0.5 Hz, 2-5 cm tips), stock "
                          "BACKLIGHT translucency per species, two-sided lighting, dithered distance fade.",
            "tools": [{"name": "Godot", "version": "4.7.1"}],
        },
        "dependencies": [],
        "variants": [{"name": "Godot spatial shader (Forward+, Mobile)", "tier": "high", "platform": "any",
                      "uri": rel(src), "sha256": mc.sha256_file(src), "bytes": os.path.getsize(src), "resident_bytes": None}],
        "physical": None,
        "tests": old.get("tests") or [
            {"id": "godot-compile", "state": "pending", "reason": "Ashen Court tests/foliage_board.tscn"},
            {"id": "board-render-gpu", "state": "pending", "reason": "wind, backlight, fade and overdraw on the owner's GPU (REQUEST-003 stage C)"},
            {"id": "owner-review", "state": "pending", "reason": "against RESPONSE-002's courtyard-plants and woodland panels"},
        ],
        "validation": {"state": "pending", "report_uri": None},
        "approval": None,
    }
    with open(mp, "w") as f:
        json.dump(m, f, indent=2)
        f.write("\n")


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
