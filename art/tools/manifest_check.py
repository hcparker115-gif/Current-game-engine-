#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Check Current asset manifests (schema v0.3, PROPOSED) beyond what JSON Schema can express.

    python3 art/tools/manifest_check.py                 # every art/**/manifest.json
    python3 art/tools/manifest_check.py PATH...         # these manifests only (registry = all of them)
    python3 art/tools/manifest_check.py --digest PATH   # print a manifest's output digest

Checks, per record:
  schema       the record validates against art/schema/asset-manifest.v0.3.schema.json
  registry     IDs are unique across the registry
  dependencies every dependency resolves to a record of that version, its sha256 is that record's
               output digest, and there are no cycles
  files        every URI exists (repo-relative) and matches its sha256; a null hash is a warning on a
               record that is not approved (the schema forbids it on an approved one)
  maps         one map per role (per condition: clean, weathered); colour space by role (base_color and emissive sRGB, the rest
               linear); ORM is marked derived; PNG size and bit depth match what the record says;
               texels per metre agree with the map size and tile size
  conventions  a material's normal maps are OpenGL (+Y); DirectX maps are converted on intake
  tests        not_applicable carries a reason; a "pass" validation has no pending or failed test
  approval     an approved record's approval.output_sha256 is its current output digest

The output digest binds what a record delivers: SHA-256 over sorted lines of
"kind<TAB>name<TAB>uri<TAB>sha256" for the source, the recipe, every map and every variant.

Exit status: 0 when nothing failed (warnings allowed), 1 on any failure, 2 on bad usage.
Needs the `jsonschema` package for the schema step (pip install jsonschema).
"""
import hashlib, json, os, struct, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SCHEMA = os.path.join(ROOT, "art", "schema", "asset-manifest.v0.3.schema.json")
SRGB_ROLES = {"base_color", "emissive"}


def load_json(path):
    with open(path) as f:
        return json.load(f)


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def output_digest(m):
    lines = []
    src = m.get("source") or {}
    lines.append("source\t-\t%s\t%s" % (src.get("uri"), src.get("sha256")))
    lines.append("recipe\t-\t%s\t%s" % (src.get("recipe_uri"), src.get("recipe_sha256")))
    for mp in ((m.get("physical") or {}).get("maps") or []):
        name = mp.get("role") if not mp.get("condition") else "%s/%s" % (mp.get("condition"), mp.get("role"))
        lines.append("map\t%s\t%s\t%s" % (name, mp.get("uri"), mp.get("sha256")))
    for v in m.get("variants") or []:
        lines.append("variant\t%s/%s/%s\t%s\t%s" % (v.get("name"), v.get("tier"), v.get("platform"), v.get("uri"), v.get("sha256")))
    return hashlib.sha256("\n".join(sorted(lines)).encode()).hexdigest()


def png_info(path):
    """(width, height, bit_depth) from a PNG header, or None if the file is not a PNG."""
    with open(path, "rb") as f:
        head = f.read(26)
    if len(head) < 26 or head[:8] != b"\x89PNG\r\n\x1a\n" or head[12:16] != b"IHDR":
        return None
    w, h = struct.unpack(">II", head[16:24])
    return w, h, head[24]


class Report:
    def __init__(self):
        self.items = []

    def add(self, level, where, msg):
        self.items.append((level, where, msg))

    def fail(self, where, msg):
        self.add("FAIL", where, msg)

    def warn(self, where, msg):
        self.add("WARN", where, msg)

    @property
    def failed(self):
        return any(l == "FAIL" for l, _, _ in self.items)


def find_manifests(root):
    out = []
    for dirpath, dirnames, filenames in os.walk(os.path.join(root, "art")):
        dirnames[:] = [d for d in dirnames if not d.startswith(".") and d not in ("captures",)]
        if "manifest.json" in filenames:
            out.append(os.path.join(dirpath, "manifest.json"))
    return sorted(out)


def check(paths, root=ROOT, schema_path=SCHEMA):
    rep = Report()
    records = {}
    try:
        import jsonschema
        validator = jsonschema.Draft202012Validator(load_json(schema_path),
                                                    format_checker=jsonschema.FormatChecker())
    except ImportError:
        validator = None
        rep.fail("schema", "the jsonschema package is not installed (pip install jsonschema)")
    for p in paths:
        where = os.path.relpath(p, root)
        try:
            m = load_json(p)
        except (OSError, ValueError) as e:
            rep.fail(where, "cannot read: %s" % e)
            continue
        if validator:
            for e in sorted(validator.iter_errors(m), key=lambda e: list(e.path)):
                rep.fail(where, "schema: %s at /%s" % (e.message, "/".join(str(x) for x in e.path)))
        mid = m.get("id")
        if mid in records:
            rep.fail(where, "id %s is also used by %s" % (mid, records[mid][0]))
            continue
        records[mid] = (where, m)
    for mid, (where, m) in records.items():
        _check_files(rep, where, m, root)
        _check_maps(rep, where, m, root)
        _check_tests(rep, where, m)
        _check_deps(rep, where, m, records)
        ap = m.get("approval")
        if m.get("status") == "approved" and isinstance(ap, dict) and ap.get("output_sha256") != output_digest(m):
            rep.fail(where, "approval.output_sha256 does not match the current output digest %s: the outputs "
                     "changed after approval" % output_digest(m))
    _check_cycles(rep, records)
    return rep, records


def _uri_targets(m):
    src = m.get("source") or {}
    yield "source", src.get("uri"), src.get("sha256")
    yield "recipe", src.get("recipe_uri"), src.get("recipe_sha256")
    for mp in ((m.get("physical") or {}).get("maps") or []):
        yield "map %s" % mp.get("role"), mp.get("uri"), mp.get("sha256")
    for v in m.get("variants") or []:
        yield "variant %s" % v.get("name"), v.get("uri"), v.get("sha256")


def _check_files(rep, where, m, root):
    for what, uri, sha in _uri_targets(m):
        if uri is None:
            continue
        path = os.path.join(root, *uri.split("/"))
        if not os.path.isfile(path):
            rep.fail(where, "%s: %s does not exist" % (what, uri))
            continue
        if sha is None:
            if m.get("status") != "approved":
                rep.warn(where, "%s: %s has no sha256 yet" % (what, uri))
        elif sha256_file(path) != sha:
            rep.fail(where, "%s: %s does not match its sha256" % (what, uri))
    reports = [("validation report", (m.get("validation") or {}).get("report_uri"))]
    reports += [("test %s report" % t.get("id"), t.get("report_uri")) for t in m.get("tests") or []]
    for what, uri in reports:
        if uri and not os.path.isfile(os.path.join(root, *uri.split("/"))):
            rep.fail(where, "%s: %s does not exist" % (what, uri))


def _check_maps(rep, where, m, root):
    phys = m.get("physical") or {}
    maps = phys.get("maps") or []
    seen = {}
    sizes = set()
    for mp in maps:
        role = mp.get("role")
        key = (role, mp.get("condition"))
        if key in seen:
            rep.fail(where, "map role %s%s appears twice (%s, %s)" % (role, " (%s)" % key[1] if key[1] else "", seen[key], mp.get("uri")))
        seen[key] = mp.get("uri")
        want = "srgb" if role in SRGB_ROLES else "linear"
        if mp.get("color_space") != want:
            rep.fail(where, "map %s is %s; the convention is %s" % (role, mp.get("color_space"), want))
        if role == "orm" and mp.get("derived") is not True:
            rep.fail(where, "the ORM map must be marked derived (R=AO, G=roughness, B=metallic): it is never a master")
        path = os.path.join(root, *str(mp.get("uri")).split("/"))
        info = png_info(path) if os.path.isfile(path) else None
        if info:
            if "size_px" in mp and list(mp["size_px"]) != [info[0], info[1]]:
                rep.fail(where, "map %s is %dx%d, the record says %s" % (role, info[0], info[1], mp["size_px"]))
            if "bit_depth" in mp and mp["bit_depth"] != info[2]:
                rep.fail(where, "map %s is %d-bit, the record says %d" % (role, info[2], mp["bit_depth"]))
            if not mp.get("derived"):
                sizes.add((info[0], info[1]))
            dims, tpm = phys.get("dimensions_m"), phys.get("texels_per_meter")
            if m.get("category") == "material" and dims and tpm and not mp.get("derived"):
                got = info[0] / dims[0]
                if abs(got - tpm) > 0.01 * tpm:
                    rep.fail(where, "map %s gives %.1f texels per metre over %.3f m; the record says %s" % (role, got, dims[0], tpm))
    if len(sizes) > 1:
        rep.warn(where, "master maps differ in size: %s" % sorted(sizes))
    if m.get("category") == "material":
        roles = {r for r, _ in seen}
        if "normal" in roles and phys.get("normal_convention") != "OpenGL":
            rep.fail(where, "normal maps must be OpenGL (+Y); convert DirectX maps on intake")
        for cond in sorted({c for _, c in seen}, key=str):
            have = {r for r, c in seen if c == cond}
            for role in ("base_color", "roughness", "normal"):
                if role not in have and not (role == "roughness" and "orm" in have):
                    rep.warn(where, "material%s has no %s map" % (" (%s)" % cond if cond else "", role))


def _check_tests(rep, where, m):
    tests = m.get("tests") or []
    ids = [t.get("id") for t in tests]
    for t in tests:
        if ids.count(t.get("id")) > 1:
            rep.fail(where, "test %s is listed twice" % t.get("id"))
        if t.get("state") == "not_applicable" and not t.get("reason"):
            rep.fail(where, "test %s is not_applicable without a reason" % t.get("id"))
    if (m.get("validation") or {}).get("state") == "pass":
        open_ = [t.get("id") for t in tests if t.get("state") in ("pending", "fail")]
        if open_:
            rep.fail(where, "validation is pass but tests are pending or failed: %s" % ", ".join(open_))


def _check_deps(rep, where, m, records):
    for d in m.get("dependencies") or []:
        dep = records.get(d.get("id"))
        if dep is None:
            rep.fail(where, "dependency %s is not in the registry" % d.get("id"))
            continue
        dm = dep[1]
        if dm.get("version") != d.get("version"):
            rep.fail(where, "dependency %s is version %s in the registry, not %s" % (d.get("id"), dm.get("version"), d.get("version")))
        if d.get("sha256") is not None and d.get("sha256") != output_digest(dm):
            rep.fail(where, "dependency %s changed: its output digest is %s" % (d.get("id"), output_digest(dm)))
        if m.get("status") == "approved" and dm.get("status") != "approved":
            rep.fail(where, "an approved record depends on %s, which is %s" % (d.get("id"), dm.get("status")))
        if dm.get("status") == "deprecated":
            rep.warn(where, "dependency %s is deprecated" % d.get("id"))


def _check_cycles(rep, records):
    state = {}

    def visit(mid, stack):
        if state.get(mid) == 1:
            rep.fail(records[mid][0], "dependency cycle: %s" % " -> ".join(stack + [mid]))
            return
        if state.get(mid) == 2 or mid not in records:
            return
        state[mid] = 1
        for d in records[mid][1].get("dependencies") or []:
            visit(d.get("id"), stack + [mid])
        state[mid] = 2

    for mid in sorted(records):
        visit(mid, [])


def main(argv):
    if argv[:1] == ["--digest"]:
        if len(argv) != 2:
            print(__doc__)
            return 2
        print(output_digest(load_json(argv[1])))
        return 0
    if any(a.startswith("-") for a in argv):
        print(__doc__)
        return 2
    paths = [os.path.abspath(p) for p in argv] or find_manifests(ROOT)
    if not paths:
        print("MANIFESTS: none found under art/")
        return 1
    rep, records = check(paths)
    for level, where, msg in rep.items:
        print("%s %s: %s" % (level, where, msg))
    n_warn = sum(1 for l, _, _ in rep.items if l == "WARN")
    if rep.failed:
        print("MANIFESTS FAIL: %d records, %d failures, %d warnings" % (len(records), len(rep.items) - n_warn, n_warn))
        return 1
    print("MANIFESTS OK: %d records, %d warnings" % (len(records), n_warn))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
