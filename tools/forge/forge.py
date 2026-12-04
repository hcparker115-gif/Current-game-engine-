#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Current Creature Forge runner.

    python3 tools/forge/forge.py path/to/creature.json [--blender PATH] [--out DIR]

Runs Blender headless on forge_blender.py (GPL, kept separate), writes <name>.glb and
<name>.report.json next to the definition (or into --out), and exits non-zero if any
check in the definition failed. Blender is a build-time tool only: the game ships the .glb.
"""
import argparse, json, os, shutil, subprocess, sys, tempfile, time

HERE = os.path.dirname(os.path.abspath(__file__))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("definition")
    ap.add_argument("--blender", default=os.environ.get("BLENDER", shutil.which("blender") or "blender"))
    ap.add_argument("--out")
    a = ap.parse_args()
    spec = json.load(open(a.definition))
    out_dir = a.out or os.path.dirname(os.path.abspath(a.definition))
    glb = os.path.join(out_dir, spec["name"] + ".glb")
    work = tempfile.mkdtemp(prefix="forge_")
    t0 = time.time()
    cmd = [a.blender, "-b", "--factory-startup", "--python-exit-code", "1",
           "--python", os.path.join(HERE, "prop_blender.py" if spec.get("kind") == "prop" else "forge_blender.py"), "--", os.path.abspath(a.definition), glb, work]
    p = subprocess.run(cmd, capture_output=True, text=True)
    line = next((l for l in p.stdout.splitlines() if l.startswith("FORGE_REPORT ")), None)
    if p.returncode != 0 or line is None:
        sys.stderr.write(p.stdout[-4000:] + p.stderr[-4000:])
        sys.exit("forge: Blender failed")
    rep = json.loads(line[len("FORGE_REPORT "):])
    rep["seconds"] = round(time.time() - t0, 1)
    rep["glb_bytes"] = os.path.getsize(glb)
    json.dump(rep, open(os.path.join(out_dir, spec["name"] + ".report.json"), "w"), indent=1)
    shutil.rmtree(work, ignore_errors=True)
    failed = [c for c in rep["checks"] if not c["passed"]]
    print(f'{spec["name"]}: {rep["tris"]} tris, {len(rep.get("nodes", []))} nodes, {len(rep["bones"])} bones, {len(rep["clips"])} clips, '
          f'{rep["unweighted_verts"]} unweighted verts, {rep["glb_bytes"] // 1024} KB, {rep["seconds"]} s')
    for c in rep["checks"]:
        print(f'  [{"PASS" if c["passed"] else "FAIL"}] {c["name"]}: {c.get("measured")}')
    for w in rep["warnings"]:
        print("  warning:", w)
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
