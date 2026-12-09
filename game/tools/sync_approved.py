#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Bring Ashen Court's approved art into the game, and check it is still what was approved.

    python3 tools/sync_approved.py          # copy from the repository's art records, write LOCK.json
    python3 tools/sync_approved.py --check  # verify content/approved against LOCK.json (and the records)

Only records with status "approved" are copied, and only their runtime files: for a material, its base
colour, ORM and normal maps (clean and weathered); for a kit piece, its glTF and wear mask; for a shader,
its source. Each file keeps its path relative to art/calibration, under content/approved/. Godot's import
settings come too, with their resource paths moved.

content/approved/LOCK.json lists every record's ID, version, approved output digest and each copied
file's SHA-256. --check verifies those hashes. Inside The Current's repository it also confirms that
each record is still approved and still has that digest, so the game cannot drift from its approvals.
Outside the repository (when the game has its own project), the lock alone is checked.
"""
import argparse, hashlib, json, os, shutil, sys

GAME = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEST = os.path.join(GAME, "content", "approved")
LOCK = os.path.join(DEST, "LOCK.json")
# The Current's repository: the engine/ submodule beside the game (Ashen Court's own repository), or,
# for the copy that still lives under demos/ in The Current, two folders up. ASHEN_ENGINE overrides.
REPO = os.environ.get("ASHEN_ENGINE") or next(
    (p for p in (os.path.join(GAME, "..", "engine"), os.path.join(GAME, "..", ".."))
     if os.path.isdir(os.path.join(p, "art", "calibration"))),
    os.path.join(GAME, "..", "engine"))
REPO = os.path.normpath(REPO)
CAL = os.path.join(REPO, "art", "calibration")

# what the game uses, by record directory under art/calibration
RECORDS = [
    "materials/limestone", "materials/oak", "materials/brushed_steel", "materials/dry_soil", "materials/woven_canvas",
    "kit/wall_2m", "kit/doorway_2m", "kit/floor_2m", "kit/crate_0_6m",
    "shaders/weathered_blend",
]
MATERIAL_ROLES = ("base_color", "orm", "normal")


def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def runtime_files(m):
    """Repository-relative URIs of a record's runtime files."""
    if m["category"] == "material":
        return [mp["uri"] for mp in m["physical"]["maps"] if mp["role"] in MATERIAL_ROLES]
    if m["category"] == "mesh":
        return [m["variants"][0]["uri"]] + [mp["uri"] for mp in m["physical"]["maps"]]
    if m["category"] == "shader":
        return [m["variants"][0]["uri"]]
    raise SystemExit("unexpected category %s" % m["category"])


def copy_import(src, dst, rel_dir_old, rel_dir_new):
    """Copy Godot's import settings ([remap] importer/type and [params]); drop the cache paths and UID so
    Godot rebuilds them, and move res:// paths to the new location."""
    if not os.path.exists(src + ".import"):
        return
    keep, section = [], None
    for line in open(src + ".import"):
        s = line.strip()
        if s.startswith("["):
            section = s
            if section in ("[remap]", "[params]"):
                keep.append(line)
            continue
        if section == "[remap]" and (s.startswith("importer=") or s.startswith("type=")):
            keep.append(line)
        elif section == "[params]":
            keep.append(line.replace("res://" + rel_dir_old, "res://" + rel_dir_new))
    with open(dst + ".import", "w") as f:
        f.write("".join(keep).replace("[params]", "\n[params]"))


def render_hints(m):
    """How the game shades a material, from its recipe (as the calibration board does): cavity AO in the
    ORM's red channel when the recipe derives one; anisotropic highlights for brushed metal."""
    rec = json.load(open(os.path.join(REPO, m["source"]["recipe_uri"])))
    return {"ao": rec.get("ao") is not None, "anisotropic": rec.get("kind", "brushed_metal") == "brushed_metal"}


def mean_linear(path, srgb):
    """Mean of an image in linear light (sampled every 4 px), for uniforms such as the grime colour."""
    from PIL import Image                      # build-time only, like Blender for the art itself
    im = Image.open(path).convert("RGB")
    w, h = im.size
    px = im.load()
    acc = [0.0, 0.0, 0.0]
    n = 0
    for y in range(0, h, 4):
        for x in range(0, w, 4):
            for c, v in enumerate(px[x, y]):
                v /= 255.0
                if srgb:
                    v = v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
                acc[c] += v
            n += 1
    return [round(a / n, 5) for a in acc]


def sync():
    if not os.path.isdir(CAL):
        raise SystemExit("sync needs The Current's repository at %s (art/calibration not found).\n"
                         "Run: git submodule update --init   (or set ASHEN_ENGINE), or use --check" % REPO)
    lock = {"note": "Generated by tools/sync_approved.py. Do not edit: re-run the sync.", "records": []}
    for rd in RECORDS:
        m = json.load(open(os.path.join(CAL, rd, "manifest.json")))
        if m["status"] != "approved":
            raise SystemExit("REFUSED: %s (%s) is %s, not approved" % (m["id"], rd, m["status"]))
        files = {}
        for uri in runtime_files(m):
            rel = uri[len("art/calibration/"):]
            src, dst = os.path.join(REPO, uri), os.path.join(DEST, rel)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copyfile(src, dst)
            copy_import(src, dst, "", "content/approved/")
            files[rel] = sha(dst)
        entry_extra = {}
        if m["category"] == "material":
            entry_extra["render"] = render_hints(m)
            maps = {(mp["role"], mp.get("condition")): os.path.join(REPO, mp["uri"]) for mp in m["physical"]["maps"]}
            entry_extra["mean_clean"] = {"albedo_linear": mean_linear(maps[("base_color", "clean")], True),
                                         "roughness": mean_linear(maps[("orm", "clean")], False)[1]}
        lock["records"].append({"id": m["id"], "version": m["version"], "category": m["category"], "dir": rd,
                                "output_sha256": m["approval"]["output_sha256"], "files": files,
                                "physical": {k: m["physical"][k] for k in ("dimensions_m",) if m.get("physical") and k in m["physical"]},
                                "tags": m.get("tags", []), **entry_extra})
    with open(LOCK, "w") as f:
        json.dump(lock, f, indent=2)
        f.write("\n")
    print("SYNC OK: %d approved records, %d files" % (len(lock["records"]), sum(len(r["files"]) for r in lock["records"])))


def check():
    lock = json.load(open(LOCK))
    bad = []
    for r in lock["records"]:
        for rel, h in r["files"].items():
            p = os.path.join(DEST, rel)
            if not os.path.exists(p):
                bad.append("%s: %s is missing" % (r["id"], rel))
            elif sha(p) != h:
                bad.append("%s: %s changed" % (r["id"], rel))
        man = os.path.join(CAL, r["dir"], "manifest.json")
        if os.path.exists(man):
            m = json.load(open(man))
            if m["status"] != "approved" or m["version"] != r["version"] or m["approval"]["output_sha256"] != r["output_sha256"]:
                bad.append("%s: the record is no longer the approved %s (%s)" % (r["id"], r["version"], r["output_sha256"][:12]))
    for b in bad:
        print("  FAIL " + b)
    inside = os.path.isdir(CAL)
    print("LOCK %s: %d records%s" % ("FAIL" if bad else "OK", len(lock["records"]),
                                     ", checked against the art records" if inside else ", files only (no art records here)"))
    return 1 if bad else 0


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    sys.exit(check() if a.check else sync() or 0)
