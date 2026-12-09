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
import hashlib, json, os, re, struct, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SCHEMA = os.path.join(ROOT, "art", "schema", "asset-manifest.v0.3.schema.json")
SRGB_ROLES = {"base_color", "emissive"}
# tests every record of a category must list (state pass, pending, fail, or not_applicable with a reason)
REQUIRED_TESTS = {
    "material": ["bake-checks", "godot-import", "board-render-gpu", "owner-review"],
    "technical": ["owner-review"],
    "mesh": ["geometry-checks", "godot-import", "board-render-gpu", "owner-review"],
    "shader": ["godot-compile", "board-render-gpu", "owner-review"],
}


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


PROVISIONAL_ID = re.compile(r"^[A-Z][A-Z0-9]*(-[A-Z0-9]+)*-[0-9]{3}$")


def find_manifests(root):
    out = []
    for dirpath, dirnames, filenames in os.walk(os.path.join(root, "art")):
        dirnames[:] = [d for d in dirnames if not d.startswith(".") and d not in ("captures",)]
        if "manifest.json" in filenames:
            out.append(os.path.join(dirpath, "manifest.json"))
    return sorted(out)


def safe_path(root, uri):
    """The file a repo-relative URI names, or None if it escapes the repository (absolute,
    drive-qualified, or with a '..' segment)."""
    if not isinstance(uri, str) or uri.startswith("/") or ":" in uri or "\\" in uri or ".." in uri.split("/"):
        return None
    path = os.path.normpath(os.path.join(root, *uri.split("/")))
    return path if path.startswith(os.path.normpath(root) + os.sep) else None


def profile_path(root, style):
    """The style profile file for {id, version}: art/styles/<id>/<version>.json, or
    art/styles/<id>.json (which must then declare that version)."""
    sid = str(style.get("id", ""))
    if not sid or "/" in sid or ".." in sid:
        return None
    for cand in (os.path.join(root, "art", "styles", sid, "%s.json" % style.get("version")),
                 os.path.join(root, "art", "styles", sid + ".json")):
        if os.path.isfile(cand):
            return cand
    return None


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
        if not isinstance(m, dict) or "schema_version" not in m:
            # e.g. an artist's own export list beside a proposal: not an asset record, so not registered
            rep.warn(where, "not an asset record (no schema_version): skipped")
            continue
        mid = m.get("id")
        provisional = isinstance(mid, str) and not mid.startswith("TC-") and PROVISIONAL_ID.match(mid) is not None
        if validator:
            for e in sorted(validator.iter_errors(m), key=lambda e: list(e.path)):
                if provisional and list(e.path) == ["id"]:
                    continue
                rep.fail(where, "schema: %s at /%s" % (e.message, "/".join(str(x) for x in e.path)))
        if provisional:
            # a submission's own ID (e.g. GPT-COURTYARD-001), allowed only until the owner picks it
            (rep.fail if m.get("status") != "proposed" else rep.warn)(
                where, "provisional id %s: it must be given a TC- ID before it can be approved" % mid)
        if mid in records:
            rep.fail(where, "id %s is also used by %s" % (mid, records[mid][0]))
            continue
        records[mid] = (where, m)
    for mid, (where, m) in records.items():
        _check_files(rep, where, m, root)
        _check_maps(rep, where, m, root)
        _check_tests(rep, where, m)
        _check_deps(rep, where, m, records)
        _check_style(rep, where, m, root)
        _check_history(rep, where, m, root, paths)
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
        path = safe_path(root, uri)
        if path is None:
            rep.fail(where, "%s: %s escapes the repository" % (what, uri))
            continue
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
        if not uri:
            continue
        path = safe_path(root, uri)
        if path is None:
            rep.fail(where, "%s: %s escapes the repository" % (what, uri))
        elif not os.path.isfile(path):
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
        path = safe_path(root, mp.get("uri"))
        info = png_info(path) if path and os.path.isfile(path) else None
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
                    rep.fail(where, "material%s has no %s map" % (" (%s)" % cond if cond else "", role))


def _check_tests(rep, where, m):
    tests = m.get("tests") or []
    ids = [t.get("id") for t in tests]
    for t in tests:
        if ids.count(t.get("id")) > 1:
            rep.fail(where, "test %s is listed twice" % t.get("id"))
        if t.get("state") == "not_applicable" and not t.get("reason"):
            rep.fail(where, "test %s is not_applicable without a reason" % t.get("id"))
    for req in REQUIRED_TESTS.get(m.get("category"), []):
        if req not in ids:
            rep.fail(where, "required test %s is not listed (use not_applicable with a reason if it does not apply)" % req)
    if (m.get("validation") or {}).get("state") == "pass":
        open_ = [t.get("id") for t in tests if t.get("state") in ("pending", "fail")]
        if open_:
            rep.fail(where, "validation is pass but tests are pending or failed: %s" % ", ".join(open_))


def _check_style(rep, where, m, root):
    style = m.get("style") or {}
    path = profile_path(root, style)
    ap = m.get("approval") if isinstance(m.get("approval"), dict) else None
    if path is None:
        (rep.fail if m.get("status") == "approved" else rep.warn)(
            where, "style profile %s %s has no file under art/styles/" % (style.get("id"), style.get("version")))
        return
    try:
        declared = load_json(path).get("version")
    except (OSError, ValueError):
        declared = None
    if declared != style.get("version"):
        rep.fail(where, "style profile %s is version %s, the record says %s" % (os.path.relpath(path, root), declared, style.get("version")))
    actual = sha256_file(path)
    if style.get("sha256") is not None and style["sha256"] != actual:
        rep.fail(where, "style profile %s changed: pinned %s, now %s (profiles are versioned, never edited)"
                 % (os.path.relpath(path, root), style["sha256"][:12], actual[:12]))
    if ap and ap.get("profile_sha256") != style.get("sha256"):
        rep.fail(where, "approval.profile_sha256 does not match style.sha256")


def _check_history(rep, where, m, root, paths):
    """Approved versions are immutable. approve.py keeps a snapshot of each approved record in
    history/<version>.json beside it: the snapshot's files must still exist and match (outputs of
    an approved version are never overwritten), the record may not go back to an older version,
    and while it is at an approved version it must stay approved with the same outputs."""
    rec_path = next((p for p in paths if os.path.relpath(p, root) == where), None)
    hdir = os.path.join(os.path.dirname(rec_path), "history") if rec_path else None
    if not hdir or not os.path.isdir(hdir):
        if m.get("status") == "approved":
            rep.fail(where, "approved, but there is no history/%s.json snapshot (approve with art/tools/approve.py)" % m.get("version"))
        return
    def vkey(v):
        return tuple(int(x) for x in str(v).split(".")) if str(v).replace(".", "").isdigit() else (0,)
    seen_current = False
    for f in sorted(os.listdir(hdir)):
        if not f.endswith(".json"):
            continue
        snap = load_json(os.path.join(hdir, f))
        tag = "history/%s" % f
        if f != "%s.json" % snap.get("version") or snap.get("id") != m.get("id"):
            rep.fail(where, "%s does not hold %s %s" % (tag, m.get("id"), f[:-5]))
            continue
        ap = snap.get("approval") or {}
        if snap.get("status") != "approved" or ap.get("output_sha256") != output_digest(snap):
            rep.fail(where, "%s is not an intact approved record" % tag)
        for what, uri, sha in _uri_targets(snap):
            path = safe_path(root, uri) if uri else None
            if uri and (path is None or not os.path.isfile(path) or (sha and sha256_file(path) != sha)):
                rep.fail(where, "%s: %s %s was changed or removed; approved outputs are immutable" % (tag, what, uri))
        if vkey(m.get("version")) < vkey(snap.get("version")):
            rep.fail(where, "version %s is older than approved %s" % (m.get("version"), snap.get("version")))
        if snap.get("version") == m.get("version"):
            seen_current = True
            if m.get("status") != "approved" or output_digest(m) != ap.get("output_sha256"):
                rep.fail(where, "version %s was approved; change the version instead of the approved record" % m.get("version"))
    if m.get("status") == "approved" and not seen_current:
        rep.fail(where, "approved, but there is no history/%s.json snapshot" % m.get("version"))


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
