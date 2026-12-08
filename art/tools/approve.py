#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Record an owner's approval of an asset, bound to its exact outputs.

    python3 art/tools/approve.py MANIFEST --owner NAME --reference TEXT [--profile PROFILE.json]

Refuses unless the record passes art/tools/manifest_check.py and every test is pass or
not_applicable. Then sets status "approved", validation "pass" (with a report listing each
test), the style profile's hash, and approval {owner, reference, date, output_sha256,
profile_sha256}, and keeps a snapshot in history/<version>.json beside the record. From then on
manifest_check.py fails the record if any output of an approved version changes.
"""
import argparse, datetime, json, os, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import manifest_check as mc


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("manifest")
    ap.add_argument("--owner", required=True)
    ap.add_argument("--reference", required=True)
    ap.add_argument("--profile", help="style profile file (default: the profile the record names, under art/styles/)")
    a = ap.parse_args(argv)
    path = os.path.abspath(a.manifest)
    m = mc.load_json(path)
    profile = a.profile or os.path.join(mc.ROOT, "art", "styles", m["style"]["id"] + ".json")
    profile = a.profile or mc.profile_path(mc.ROOT, m["style"]) or profile
    if not os.path.isfile(profile):
        print("APPROVE REFUSED: no style profile at %s" % os.path.relpath(profile, mc.ROOT))
        return 1
    open_tests = [t["id"] for t in m.get("tests", []) if t.get("state") not in ("pass", "not_applicable")]
    if not m.get("tests") or open_tests:
        print("APPROVE REFUSED: tests not passed: %s" % (", ".join(open_tests) or "none listed"))
        return 1
    # check against every record, so dependencies resolve
    others = [p for p in mc.find_manifests(mc.ROOT) if os.path.abspath(p) != path]
    rep, _ = mc.check([path] + others)
    if rep.failed:
        for level, where, msg in rep.items:
            print("%s %s: %s" % (level, where, msg))
        print("APPROVE REFUSED: the records do not pass manifest_check.py")
        return 1
    by_id = {mc.load_json(p).get("id"): mc.load_json(p) for p in others}
    unapproved = ["%s (%s)" % (d["id"], by_id.get(d["id"], {}).get("status", "missing"))
                  for d in m.get("dependencies") or [] if by_id.get(d["id"], {}).get("status") != "approved"]
    if unapproved:
        print("APPROVE REFUSED: an approved record may depend only on approved records; not approved: %s" % ", ".join(unapproved))
        return 1
    d = os.path.dirname(path)
    digest = mc.output_digest(m)
    profile_sha = mc.sha256_file(profile)
    report = {"id": m["id"], "version": m["version"], "output_sha256": digest, "profile": os.path.relpath(profile, mc.ROOT).replace(os.sep, "/"),
              "profile_sha256": profile_sha, "tests": m["tests"], "checked_by": "art/tools/manifest_check.py"}
    report_path = os.path.join(d, "validation.json")
    with open(report_path, "w") as f:
        json.dump(report, f, indent=2)
        f.write("\n")
    m["status"] = "approved"
    m["style"]["sha256"] = profile_sha
    m["validation"] = {"state": "pass", "report_uri": os.path.relpath(report_path, mc.ROOT).replace(os.sep, "/")}
    m["approval"] = {"owner": a.owner, "reference": a.reference, "date": datetime.date.today().isoformat(),
                     "output_sha256": digest, "profile_sha256": profile_sha}
    with open(path, "w") as f:
        json.dump(m, f, indent=2)
        f.write("\n")
    hdir = os.path.join(d, "history")
    os.makedirs(hdir, exist_ok=True)
    snap = os.path.join(hdir, "%s.json" % m["version"])
    if os.path.exists(snap):
        print("APPROVE REFUSED: %s %s already has an approved snapshot; approved versions are immutable" % (m["id"], m["version"]))
        return 1
    with open(snap, "w") as f:
        json.dump(m, f, indent=2)
        f.write("\n")
    rep, _ = mc.check([path] + others)
    if rep.failed:
        for level, where, msg in rep.items:
            print("%s %s: %s" % (level, where, msg))
        print("APPROVE FAIL: the approved record does not check")
        return 1
    print("APPROVED %s %s: output %s, profile %s" % (m["id"], m["version"], digest, profile_sha[:12]))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
