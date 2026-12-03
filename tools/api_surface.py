#!/usr/bin/env python3
"""The Current's public API surface, and the check that keeps it stable.

  GODOT=/path/to/godot tools/api_surface.py           check against api/surface.txt
  GODOT=/path/to/godot tools/api_surface.py --update  rewrite api/surface.txt

The surface is one sorted line per public item:
  native  every class, method, property, signal and constant in native/doc_classes
          (tools/api_docs.py --check proves those match the compiled bindings)
  kit     every class_name script: public funcs, vars, signals, consts and enums,
          plus `_` methods whose doc comment says "Virtual" (override points)
  ai      every Current AI tool with its parameters, types and which are optional;
          experimental tools are recorded as `ai experimental-tool ...`
  behaviour  a hash of each file of recorded results (determinism checkpoints, maths
          outputs): a simulation that gives different bits is a breaking change too

The check follows docs/stability.md:
  - a line that disappears or changes is a breaking change. It fails unless VERSION
    has had a breaking bump since the surface was recorded (major, or minor while 0.x);
  - a tool that gains only optional parameters, keeping the others exactly, is an
    addition, not a breaking change;
  - an `experimental` line may change or disappear in any release: it is recorded so
    reviews see it, but its removal is never breaking;
  - a new line is an addition. It fails until api/surface.txt is updated, so every
    change to the surface shows up in review;
  - after a breaking bump, --update records the new version.
"""
import hashlib, os, re, subprocess, sys, shutil, tempfile, xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SURFACE = os.path.join(ROOT, "api", "surface.txt")


def version():
    return open(os.path.join(ROOT, "VERSION")).read().strip()


def vtuple(v):
    return tuple(int(x) for x in v.split("-")[0].split("."))


def breaking_bump(old, new):
    o, n = vtuple(old), vtuple(new)
    if n[0] != o[0]:
        return n[0] > o[0]
    return o[0] == 0 and n[1] > o[1]


def native_surface():
    out = []
    xml_dir = os.path.join(ROOT, "native", "doc_classes")
    for f in sorted(os.listdir(xml_dir)):
        if not f.endswith(".xml"):
            continue
        c = ET.parse(os.path.join(xml_dir, f)).getroot()
        name = c.get("name")
        out.append(f"native class {name} extends {c.get('inherits')}")
        for m in c.iter("method"):
            ret = m.find("return")
            args = [f"{a.get('name')}: {a.get('type')}" + (f" = {a.get('default')}" if a.get("default") is not None else "")
                    for a in sorted(m.findall("param"), key=lambda a: int(a.get("index")))]
            q = f" {m.get('qualifiers')}" if m.get("qualifiers") else ""
            out.append(f"native {name}.{m.get('name')}({', '.join(args)}) -> {ret.get('type') if ret is not None else 'void'}{q}")
        for p in c.iter("member"):
            out.append(f"native {name}.{p.get('name')}: {p.get('type')}")
        for s in c.iter("signal"):
            args = [f"{a.get('name')}: {a.get('type')}" for a in sorted(s.findall("param"), key=lambda a: int(a.get("index")))]
            out.append(f"native {name} signal {s.get('name')}({', '.join(args)})")
        for k in c.iter("constant"):
            e = f" ({k.get('enum')})" if k.get("enum") else ""
            out.append(f"native {name}.{k.get('name')} = {k.get('value')}{e}")
    return out


BEHAVIOUR = {
    "determinism checkpoints": "native/tests/determinism_expected.txt",
    "deterministic maths": "native/tests/dmath_expected.txt",
}


def behaviour_surface():
    out = []
    for what, f in BEHAVIOUR.items():
        data = open(os.path.join(ROOT, f), "rb").read().replace(b"\r\n", b"\n")
        out.append(f"behaviour {what} ({f}) sha256:{hashlib.sha256(data).hexdigest()[:16]}")
    return out


FUNC = re.compile(r"^(static )?func (\w+)\((.*?)\)\s*(->\s*([^:]+))?:")
VAR = re.compile(r"^(@export\S* )?var (\w+)\s*(:\s*([^=]+?))?\s*(:?=.*)?$")


def kit_surface():
    out = []
    kit = os.path.join(ROOT, "kit", "addons", "current_kit")
    for dp, _, files in os.walk(kit):
        for f in sorted(files):
            if not f.endswith(".gd"):
                continue
            lines = open(os.path.join(dp, f), encoding="utf-8").read().splitlines()
            cls = next((l.split()[1] for l in lines if l.startswith("class_name ")), None)
            if not cls:
                continue
            ext = next((l.split()[1] for l in lines if l.startswith("extends ")), "?")
            out.append(f"kit class {cls} extends {ext}")
            doc = []
            i = 0
            while i < len(lines):
                l = lines[i]
                if l.startswith("##"):
                    doc.append(l)
                    i += 1
                    continue
                m = FUNC.match(l)
                if m:
                    name = m.group(2)
                    if not name.startswith("_") or any("Virtual" in d for d in doc):
                        args = re.sub(r"\s+", " ", m.group(3)).strip()
                        st = "static " if m.group(1) else ""
                        out.append(f"kit {cls}.{st}{name}({args}) -> {(m.group(5) or 'Variant').strip()}")
                elif l.startswith("signal "):
                    out.append(f"kit {cls} {l.strip()}")
                elif l.startswith("const ") and not l.split()[1].startswith("_"):
                    out.append(f"kit {cls}.{l[6:].strip()}")
                elif l.startswith("enum "):
                    body = l.split("##")[0]
                    while "}" not in body:
                        i += 1
                        body += " " + lines[i].split("##")[0].strip()
                    body = re.sub(r"\s+", " ", body).replace(", }", " }")
                    out.append(f"kit {cls}.{body.strip()}")
                else:
                    v = VAR.match(l)
                    if v and not v.group(2).startswith("_"):
                        ty = (v.group(4) or "").strip() or ("inferred " + v.group(5).lstrip(":= ").split("(")[0] if v.group(5) else "Variant")
                        out.append(f"kit {cls}.{v.group(2)}: {ty}{' (export)' if v.group(1) else ''}")
                doc = []
                i += 1
    return out


def ai_surface():
    godot = os.environ.get("GODOT")
    if not godot:
        sys.exit("api_surface: set GODOT to a Godot 4.5+ binary (the AI tools are read from Godot itself)")
    work = tempfile.mkdtemp()
    try:
        shutil.copytree(os.path.join(ROOT, "ai", "addons"), os.path.join(work, "addons"))
        shutil.copy(os.path.join(ROOT, "tools", "ai_tools_dump.gd"), work)
        open(os.path.join(work, "project.godot"), "w").write('config_version=5\n[application]\nconfig/name="surface"\n')
        subprocess.run([godot, "--headless", "--import", "--path", work], capture_output=True, timeout=300)
        r = subprocess.run([godot, "--headless", "--path", work, "-s", "ai_tools_dump.gd"], capture_output=True, text=True, timeout=300)
        if "AI DUMP OK" not in r.stdout:
            sys.exit("api_surface: reading the AI tools failed:\n" + r.stdout[-3000:] + r.stderr[-3000:])
        return [l for l in r.stdout.splitlines() if l.startswith(("ai tool ", "ai experimental-tool "))]
    finally:
        shutil.rmtree(work, ignore_errors=True)


TOOL_RE = re.compile(r"^ai (tool|experimental-tool) (\w+)\((.*)\)$")


def tool_params(line):
    m = TOOL_RE.match(line)
    if not m:
        return None
    ps = [p.strip() for p in m.group(3).split(", ") if p.strip()]
    return m.group(1), m.group(2), set(ps)


def only_new_optional(old_line, cur):
    """A tool that kept every parameter exactly and gained only optional ones."""
    o = tool_params(old_line)
    if not o:
        return None
    for l in cur:
        c = tool_params(l)
        if c and c[0] == o[0] and c[1] == o[1] and o[2] <= c[2] and all(p.endswith("?") for p in c[2] - o[2]):
            return l
    return None


def is_experimental(line):
    return line.startswith("ai experimental-tool ")


def main():
    update = "--update" in sys.argv
    cur = sorted(set(native_surface() + kit_surface() + ai_surface() + behaviour_surface()))
    ver = version()
    if not os.path.exists(SURFACE):
        old_ver, old = ver, []
    else:
        text = open(SURFACE, encoding="utf-8").read().splitlines()
        old_ver = re.search(r"version (\d+\.\d+\.\d+)", text[0]).group(1)
        old = [l for l in text if l and not l.startswith("#")]
    gone = sorted(set(old) - set(cur))
    widened = {l: only_new_optional(l, cur) for l in gone if not is_experimental(l)}
    widened = {k: v for k, v in widened.items() if v}
    removed = [l for l in gone if not is_experimental(l) and l not in widened]
    dropped = [l for l in gone if is_experimental(l)]
    added = sorted(set(cur) - set(old))
    for old_line, new_line in widened.items():
        print(f"api_surface: compatible change (new optional parameters): {new_line}")
    if update:
        if removed and not breaking_bump(old_ver, ver):
            print(f"api_surface: refusing to record {len(removed)} breaking change(s) without a breaking VERSION bump "
                  f"(recorded {old_ver}, VERSION {ver}; see docs/stability.md):")
            for l in removed:
                print("  - " + l)
            return 1
        os.makedirs(os.path.dirname(SURFACE), exist_ok=True)
        with open(SURFACE, "w", encoding="utf-8") as f:
            f.write(f"# The Current public API surface, version {ver}. Generated by tools/api_surface.py --update.\n")
            f.write("\n".join(cur) + "\n")
        print(f"api_surface: recorded {len(cur)} items for {ver} (+{len(added)} -{len(removed)} -{len(dropped)} experimental)")
        return 0
    status = 0
    if removed:
        if breaking_bump(old_ver, ver):
            print(f"api_surface: {len(removed)} breaking change(s), allowed by the bump {old_ver} -> {ver}; run --update")
        else:
            print(f"api_surface: {len(removed)} BREAKING change(s) since {old_ver} with no breaking VERSION bump "
                  f"(docs/stability.md):")
        for l in removed:
            print("  - " + l)
        status = 1
    if dropped:
        print(f"api_surface: {len(dropped)} experimental item(s) changed or removed (not breaking); run --update to record:")
        for l in dropped:
            print("  ~ " + l)
        status = 1
    if added:
        print(f"api_surface: {len(added)} addition(s) not yet recorded; run tools/api_surface.py --update and commit api/surface.txt:")
        for l in added:
            print("  + " + l)
        status = 1
    if not status:
        print(f"api_surface: OK, {len(cur)} items match api/surface.txt ({ver})")
    return status


if __name__ == "__main__":
    sys.exit(main())
