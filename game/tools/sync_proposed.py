#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Bring the PROPOSED art Ashen Court tries out into the game, kept apart from approved art.

    python3 tools/sync_proposed.py          # copy from the engine's art records, write PROPOSED.json
    python3 tools/sync_proposed.py --check  # verify content/proposed against PROPOSED.json

Proposed records are used only with Settings.looks "proposed". Each record's runtime files (a mesh's
glTF and maps, a shader's source) are copied to content/proposed/<path under art/calibration>,
except that the wide gate goes to kit/gate_4m as the game names it. PROPOSED.json pins each record's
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

# GPT's proposals that are not records yet (no TC- ID, no v0.3 manifest): taken from an engine branch at an
# exact commit, each file checked against the sha256 in GPT's own manifest.json there.
GIT_RECORDS = [
    {"id": "GPT courtyard-furnishings (REQUEST-002, no TC- ID yet)", "branch": "art/courtyard-furnishings",
     "commit": "8a70c98a9f6b1a8fe2550a7c176189db8354c199", "path": "art/proposals/courtyard-furnishings",
     "dir": "furnishings", "files": ["well.glb", "brazier.glb", "banner.glb"]},
    # REQUEST-004 bake-off: GPT's independent foliage entry (provisional GPT-COURTYARD-001..005)
    {"id": "GPT courtyard foliage bake-off (REQUEST-004, GPT-COURTYARD-001..005)", "branch": "art/request-004-gpt-courtyard",
     "commit": "ffe72abac8809395ea1a4e57c9b335801ddb380f", "path": "art/calibration/courtyard_gpt",
     "dir": "foliage_gpt", "files": ["grass/grass.glb", "dock/dock.glb", "moss/moss.glb", "ivy/ivy.glb",
                                     "litter/litter.glb", "placement.json"]},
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


def git_fetch(g):
    """Make sure the engine checkout has GPT's commit (the submodule clones only its own branch)."""
    try:
        subprocess.check_call(["git", "-C", REPO, "cat-file", "-e", g["commit"] + "^{commit}"], stderr=subprocess.DEVNULL)
    except subprocess.CalledProcessError:
        subprocess.check_call(["git", "-C", REPO, "fetch", "-q", "origin", g["branch"]])


def git_blob(ref, path):
    return subprocess.check_output(["git", "-C", REPO, "show", "%s:%s" % (ref, path)], stderr=subprocess.DEVNULL)


def git_record(g):
    git_fetch(g)
    # expected hashes: a furnishings-style manifest.json listing "assets", or a v0.3 record beside each glb;
    # files neither names (placement.json) are pinned by the commit alone
    want, status = {}, "proposed"
    for name in g["files"]:
        d = os.path.dirname(name)
        try:
            man = json.loads(git_blob(g["commit"], "/".join(x for x in (g["path"], d, "manifest.json") if x)))
        except subprocess.CalledProcessError:
            continue
        status = man.get("status", status)
        for a in man.get("assets", []):
            want[os.path.join(d, a["file"])] = a["sha256"]
        for v in man.get("variants", []):
            want[os.path.relpath(v["uri"], g["path"])] = v["sha256"]
    files = {}
    for name in g["files"]:
        data = git_blob(g["commit"], "%s/%s" % (g["path"], name))
        h = hashlib.sha256(data).hexdigest()
        if name in want and h != want[name] or (name.endswith(".glb") and name not in want):
            raise SystemExit("PROPOSED FAIL: %s %s does not match GPT's manifest" % (g["id"], name))
        dst = os.path.join(DEST, g["dir"], name)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        with open(dst, "wb") as f:
            f.write(data)
        files[os.path.relpath(dst, DEST)] = h
    return {"id": g["id"], "version": None, "status": status, "dir": g["dir"],
            "source_record": "%s@%s:%s/manifest.json" % (g["branch"], g["commit"], g["path"]),
            "output_sha256": None, "files": files}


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
    for g in GIT_RECORDS:
        records.append(git_record(g))
    with open(INDEX, "w") as f:
        json.dump({"note": "PROPOSED art, not approved: used only when Settings.looks is 'proposed'. Written by "
                           "tools/sync_proposed.py from the engine's art records; do not edit.",
                   "records": records}, f, indent=2)
        f.write("\n")
    print("PROPOSED OK: %d records copied" % len(records))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
