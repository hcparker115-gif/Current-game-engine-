#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Bring the PROPOSED art Ashen Court tries out into the game, kept apart from approved art.

    python3 tools/sync_proposed.py          # copy from the engine's art records, write PROPOSED.json
    python3 tools/sync_proposed.py --check  # verify content/proposed against PROPOSED.json

Proposed records are used only with Settings.looks "proposed". Each record's runtime files (a mesh's
glTF and maps, a shader's source) are copied to content/proposed/<path under art/calibration>,
except that the wide gate goes to kit/gate_4m as the game names it. GPT's furnishings, which have no
record yet, are checked against GPT's own manifest.json. Everything is read from the engine checkout
(the engine/ submodule on 3d-testing), so nothing depends on GPT's art branches. PROPOSED.json pins each record's
ID, version, status, output digest and file hashes. Once the owner approves a record it moves to
sync_approved.py's list instead.
"""
import hashlib, json, os, shutil, subprocess, sys

GAME = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEST = os.path.join(GAME, "content", "proposed")
INDEX = os.path.join(DEST, "PROPOSED.json")
REPO = os.path.normpath(os.environ.get("ASHEN_ENGINE") or os.path.join(GAME, "..", "engine"))
CAL = os.path.join(REPO, "art", "calibration")

# record directory under art/calibration -> directory under content/proposed
RECORDS = {
    "kit_gate/gate_4m": "kit/gate_4m",
    "foliage/grass_tuft": "foliage/grass_tuft",
    "foliage/dock_rosette": "foliage/dock_rosette",
    "foliage/moss_patch": "foliage/moss_patch",
    "foliage/ivy_strip": "foliage/ivy_strip",
    "foliage/leaf_litter": "foliage/leaf_litter",
    "shaders/foliage_wind": "shaders/foliage_wind",
}

# REQUEST-004 bake-off: GPT's foliage entry, the game's choice. These are v0.3 records with provisional
# IDs GPT-COURTYARD-001..005, merged into the engine's 3d-testing.
RECORDS.update({
    "courtyard_gpt/grass": "foliage_gpt/grass",
    "courtyard_gpt/dock": "foliage_gpt/dock",
    "courtyard_gpt/moss": "foliage_gpt/moss",
    "courtyard_gpt/ivy": "foliage_gpt/ivy",
    "courtyard_gpt/litter": "foliage_gpt/litter",
})
# GPT's scatter for that entry: not a record file, pinned by its hash in PROPOSED.json
EXTRA_FILES = {"art/calibration/courtyard_gpt/placement.json": "foliage_gpt/placement.json"}

# GPT's proposals that are not records yet: no v0.3 manifest, only GPT's own manifest.json, which lists
# each export with its sha256. Each file is checked against that list.
LISTED = [
    {"id": "GPT courtyard-furnishings (REQUEST-002, no TC- ID yet)", "path": "art/proposals/courtyard-furnishings",
     "dir": "furnishings", "files": ["well.glb", "brazier.glb", "banner.glb"]},
]


def sha(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def runtime_files(m):
    if m["category"] == "mesh":
        return [m["variants"][0]["uri"]] + [mp["uri"] for mp in (m["physical"] or {}).get("maps", [])]
    if m["category"] == "shader":
        return [m["variants"][0]["uri"]]
    raise SystemExit("unexpected category %s" % m["category"])


def digest(manifest_path):
    out = subprocess.check_output([sys.executable, os.path.join(REPO, "art", "tools", "manifest_check.py"), "--digest", manifest_path], text=True)
    return out.split()[0]


def listed_record(g):
    man = json.load(open(os.path.join(REPO, g["path"], "manifest.json")))
    want = {a["file"]: a["sha256"] for a in man["assets"]}
    files = {}
    for name in g["files"]:
        src = os.path.join(REPO, g["path"], name)
        if sha(src) != want.get(name):
            raise SystemExit("PROPOSED FAIL: %s %s does not match GPT's manifest" % (g["id"], name))
        dst = os.path.join(DEST, g["dir"], name)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.copyfile(src, dst)
        files[os.path.relpath(dst, DEST)] = sha(dst)
    return {"id": g["id"], "version": None, "status": man["status"], "dir": g["dir"],
            "source_record": "%s/manifest.json" % g["path"], "output_sha256": None, "files": files}


def main(argv):
    if argv == ["--check"]:
        idx = json.load(open(INDEX))
        bad = 0
        for r in idx["records"]:
            for rel, h in r["files"].items():
                p = os.path.join(DEST, rel)
                if not os.path.isfile(p) or sha(p) != h:
                    print("PROPOSED FAIL: %s %s differs from PROPOSED.json" % (r["id"], rel))
                    bad += 1
        print("PROPOSED %s: %d records" % ("OK" if not bad else "FAIL", len(idx["records"])))
        return 1 if bad else 0
    records = []
    for src_dir, dst_dir in RECORDS.items():
        mp = os.path.join(CAL, src_dir, "manifest.json")
        m = json.load(open(mp))
        files = {}
        for uri in runtime_files(m):
            src = os.path.join(REPO, uri)
            dst = os.path.join(DEST, dst_dir, os.path.basename(uri))
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copyfile(src, dst)
            files[os.path.relpath(dst, DEST)] = sha(dst)
        records.append({"id": m["id"], "version": m["version"], "status": m["status"], "dir": dst_dir,
                        "source_record": "art/calibration/%s/manifest.json" % src_dir, "output_sha256": digest(mp), "files": files})
    for g in LISTED:
        records.append(listed_record(g))
    extra = {}
    for src, rel in EXTRA_FILES.items():
        dst = os.path.join(DEST, rel)
        shutil.copyfile(os.path.join(REPO, src), dst)
        extra[rel] = sha(dst)
    records.append({"id": "GPT courtyard foliage scatter (REQUEST-004)", "version": None, "status": "proposed",
                    "dir": "foliage_gpt", "source_record": None, "output_sha256": None, "files": extra})
    with open(INDEX, "w") as f:
        json.dump({"note": "PROPOSED art, not approved: used only when Settings.looks is 'proposed'. Written by "
                           "tools/sync_proposed.py from the engine's art records; do not edit.",
                   "records": records}, f, indent=2)
        f.write("\n")
    print("PROPOSED OK: %d records copied" % len(records))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
