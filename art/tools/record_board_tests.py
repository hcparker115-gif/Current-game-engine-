#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Copy Godot's validation results into the asset records:

  * each material board's godot_report.json (art/calibration/tools/validate_board.gd) into its
    manifest's "godot-import" test;
  * the kit's kit/godot_report.json (art/calibration/tools/validate_kit.gd) into each piece's
    "godot-import" test and the weathered-blend shader's "godot-compile" test. The shader's
    record (TC-SHD-000001, proposed) is written here too, from the shader file's hash.

    python3 art/tools/record_board_tests.py

Approved records are never written: the tool only confirms that their recorded test still
passes. Exit status is non-zero if any report has a failed check.
"""
import glob, json, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import manifest_check as mc

ROOT = mc.ROOT


def _write(path, m):
    with open(path, "w") as f:
        json.dump(m, f, indent=2)
        f.write("\n")


def _rel(path):
    return os.path.relpath(path, ROOT).replace(os.sep, "/")


SHADER_DIR = os.path.join(ROOT, "art", "calibration", "shaders", "weathered_blend")


def shader_record(sha):
    """The weathered-blend shader's record as it should stand for a shader file of hash sha."""
    src = _rel(os.path.join(SHADER_DIR, "weathered_blend.gdshader"))
    return {
        "schema_version": "0.3", "id": "TC-SHD-000001", "version": "0.1.0", "status": "proposed",
        "category": "shader", "tags": ["pilot", "ad-009", "decision-b", "weathering"],
        "style": {"id": "neutral-calibration", "version": "0.2.0", "sha256": None},
        "source": {"uri": src, "sha256": sha, "recipe_uri": "art/calibration/kit/recipe.json",
                   "recipe_sha256": mc.sha256_file(os.path.join(ROOT, "art", "calibration", "kit", "recipe.json")),
                   "license": "MIT",
                   "provenance": "Hand-written Godot spatial shader (decision B): mixes a material's clean and weathered "
                                 "map sets by a per-mesh wear mask on UV2, plus grime toward the dry soil material's means.",
                   "tools": [{"name": "Godot", "version": "4.7.1"}]},
        "dependencies": [],
        "variants": [{"name": "Godot spatial shader (Forward+, Mobile)", "tier": "high", "platform": "any",
                      "uri": src, "sha256": sha, "bytes": os.path.getsize(os.path.join(SHADER_DIR, "weathered_blend.gdshader")),
                      "resident_bytes": None}],
        "physical": None,
        "tests": [
            {"id": "godot-compile", "state": "pending", "reason": "art/calibration/tools/validate_kit.gd"},
            {"id": "board-render-gpu", "state": "pending", "reason": "kit board on the owner's GPU"},
            {"id": "owner-review", "state": "pending", "reason": "wear and grime strength on the kit board (decision B)"},
        ],
        "validation": {"state": "pending", "report_uri": None},
        "approval": None,
    }


def record_kit():
    """Kit pieces and the shader, from kit/godot_report.json. Returns the number of failed reports."""
    kit = os.path.join(ROOT, "art", "calibration", "kit")
    rep_path = os.path.join(kit, "godot_report.json")
    if not os.path.exists(rep_path):
        return 0
    rep = mc.load_json(rep_path)
    by_asset = {}
    for c in rep["checks"]:
        by_asset.setdefault(c["asset"], []).append(c)
    bad = 0
    targets = [(os.path.join(kit, p, "manifest.json"), p, "godot-import") for p in sorted(os.listdir(kit))
               if os.path.exists(os.path.join(kit, p, "manifest.json"))]
    shader_man = os.path.join(SHADER_DIR, "manifest.json")
    sha = mc.sha256_file(os.path.join(SHADER_DIR, "weathered_blend.gdshader"))
    if not os.path.exists(shader_man):
        _write(shader_man, shader_record(sha))
    targets.append((shader_man, "weathered_blend", "godot-compile"))
    for man_path, asset, test_id in targets:
        m = mc.load_json(man_path)
        checks = by_asset.get(asset, [])
        failed = [c["check"] for c in checks if not c["pass"]]
        bad += bool(failed) or not checks
        if m.get("status") == "approved":
            print("%s: approved, record unchanged" % m["id"])
            continue
        if asset == "weathered_blend" and m["source"]["sha256"] != sha:
            fresh = shader_record(sha)          # the shader changed: its GPU result no longer holds
            m.update(source=fresh["source"], variants=fresh["variants"], tests=fresh["tests"])
        test = next(t for t in m["tests"] if t["id"] == test_id)
        test.update(state="fail" if failed or not checks else "pass", report_uri=_rel(rep_path),
                    reason="tools/validate_kit.gd: %d checks on %s" % (len(checks), rep.get("renderer", "?")))
        _write(man_path, m)
        print("%s: %s %s (%d checks)" % (m["id"], test_id, test["state"], len(checks)))
    return bad


def main():
    bad = record_kit()
    for rep_path in sorted(glob.glob(os.path.join(ROOT, "art", "calibration", "materials", "*", "godot_report.json"))):
        d = os.path.dirname(rep_path)
        man_path = os.path.join(d, "manifest.json")
        rep, m = mc.load_json(rep_path), mc.load_json(man_path)
        failed = [c["check"] for c in rep["checks"] if not c["pass"]]
        bad += bool(failed)
        test = next(t for t in m["tests"] if t["id"] == "godot-import")
        if m.get("status") == "approved":
            print("%s: approved, record unchanged (recorded %s)" % (m["id"], test["state"]))
            continue
        test.update(state="fail" if failed else "pass",
                    report_uri=os.path.relpath(rep_path, ROOT).replace(os.sep, "/"),
                    reason="tools/validate_board.gd: %d checks" % len(rep["checks"]))
        _write(man_path, m)
        print("%s: godot-import %s (%d checks)" % (m["id"], test["state"], len(rep["checks"])))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
