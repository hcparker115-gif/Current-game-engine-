#!/usr/bin/env python3
"""Versions and release packages for The Current.

  tools/release.py check            VERSION, every copy of it, and CHANGELOG.md agree
  tools/release.py set 0.3.0        write a new version everywhere it is kept
  tools/release.py notes [VERSION]  print that version's CHANGELOG section (the release notes)
  tools/release.py package [--out build/release] [--strict]
                                    zip each add-on as the Asset Library and GitHub releases ship it

One version covers all three parts. `package` takes Current Native's binaries from
native/addons/current_native/bin, so build (or download the CI artifacts) first; it lists
which platforms are in the zip and warns about any missing (--strict: fails instead).
"""
import hashlib, os, re, sys, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Every other place the version is written: (file, regex whose group 1 is the version).
COPIES = [
    ("ai/addons/current_ai/plugin.cfg", r'^version="([^"]+)"'),
    ("ai/addons/current_ai/plugin.gd", r'^\s*var version := "([^"]+)"'),
    ("ai/addons/current_ai/server/mcp_server.gd", r'^var version := "([^"]+)"'),
]
SEMVER = re.compile(r"^\d+\.\d+\.\d+(-[0-9A-Za-z.]+)?$")
ADDONS = {
    "current_ai": ("ai/addons/current_ai", ["ai/README.md", "ai/LICENSE"]),
    "current_native": ("native/addons/current_native", ["native/README.md", "native/LICENSE"]),
    "current_kit": ("kit/addons/current_kit", ["kit/README.md", "LICENSE"]),
}
SKIP = re.compile(r"(^|/)(\.godot|__pycache__)(/|$)|\.pyc$|\.import$")


def read(p):
    return open(os.path.join(ROOT, p), encoding="utf-8").read()


def version():
    return read("VERSION").strip()


def check():
    v, bad = version(), []
    if not SEMVER.match(v):
        bad.append(f"VERSION {v!r} is not MAJOR.MINOR.PATCH")
    for f, rx in COPIES:
        m = re.search(rx, read(f), re.M)
        if not m:
            bad.append(f"{f}: no version found")
        elif m.group(1) != v:
            bad.append(f"{f}: {m.group(1)}, VERSION says {v}")
    if notes(v) is None:
        bad.append(f"CHANGELOG.md: no '## {v}' section")
    for b in bad:
        print("release: " + b)
    if not bad:
        print(f"release: version {v} consistent")
    return 1 if bad else 0


def set_version(v):
    if not SEMVER.match(v):
        sys.exit(f"release: {v!r} is not MAJOR.MINOR.PATCH")
    open(os.path.join(ROOT, "VERSION"), "w").write(v + "\n")
    for f, rx in COPIES:
        text = read(f)
        m = re.search(rx, text, re.M)
        text = text[:m.start(1)] + v + text[m.end(1):]
        open(os.path.join(ROOT, f), "w", encoding="utf-8").write(text)
    print(f"release: version set to {v}; add a '## {v}' section to CHANGELOG.md")
    return 0


def notes(v):
    m = re.search(rf"^## {re.escape(v)}\b.*?$(.*?)(?=^## |\Z)", read("CHANGELOG.md"), re.M | re.S)
    return m.group(1).strip() if m else None


def package(out, strict=False):
    v = version()
    out = os.path.join(ROOT, out)
    os.makedirs(out, exist_ok=True)
    sums = []
    for name, (src, extra) in ADDONS.items():
        zpath = os.path.join(out, f"{name}-{v}.zip")
        with zipfile.ZipFile(zpath, "w", zipfile.ZIP_DEFLATED) as z:
            base = os.path.join(ROOT, src)
            for dp, dn, files in os.walk(base):
                dn.sort()
                for f in sorted(files):
                    full = os.path.join(dp, f)
                    rel = os.path.relpath(full, base).replace(os.sep, "/")
                    if SKIP.search(rel):
                        continue
                    if name == "current_native" and rel.startswith("bin/") and "/" in rel[4:] and ".framework/" not in rel:
                        continue  # stray build folders
                    z.write(full, f"addons/{name}/{rel}")
            for e in extra:
                z.write(os.path.join(ROOT, e), f"addons/{name}/{os.path.basename(e)}")
        sums.append(f"{hashlib.sha256(open(zpath, 'rb').read()).hexdigest()}  {os.path.basename(zpath)}")
        print(f"release: {os.path.relpath(zpath, ROOT)}")
    # Which native platforms made it in, against what the .gdextension asks for.
    ext = read("native/addons/current_native/current_native.gdextension")
    want = re.findall(r'^([\w.]+) = "res://addons/current_native/(bin/[^"]+)"', ext, re.M)
    have = [k for k, p in want if os.path.exists(os.path.join(ROOT, "native/addons/current_native", p))]
    missing = [k for k, p in want if k not in have]
    print(f"release: native binaries for {len(have)}/{len(want)} targets: {', '.join(have) or 'none'}")
    if missing:
        print(f"release: {'ERROR' if strict else 'WARNING'}, missing: {', '.join(missing)}")
    open(os.path.join(out, "SHA256SUMS"), "w").write("\n".join(sums) + "\n")
    return 1 if (strict and missing) else 0


def main(a):
    if not a or a[0] == "check":
        return check()
    if a[0] == "set" and len(a) == 2:
        return set_version(a[1])
    if a[0] == "notes":
        n = notes(a[1] if len(a) > 1 else version())
        if n is None:
            sys.exit("release: no such CHANGELOG section")
        print(n)
        return 0
    if a[0] == "package":
        return package(a[a.index("--out") + 1] if "--out" in a else "build/release", "--strict" in a)
    sys.exit(__doc__)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
