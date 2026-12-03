#!/usr/bin/env python3
"""The Current 3D benchmark: rendering, physics, navigation and Current AI's
spatial layer, in one run of Godot.

  GODOT=/path/to/godot tools/bench3d.py                 full run, prints a table
  GODOT=... tools/bench3d.py --quick                     smaller scenes, ~1 minute
  GODOT=... tools/bench3d.py --suites=physics,nav        only some suites
  GODOT=... tools/bench3d.py --json out.json            also save the results
  GODOT=... tools/bench3d.py --compare base.json        compare with a saved run

Rendering needs a window. On a Linux machine without a display, run it under Xvfb
(xvfb-run, or set DISPLAY); the other suites also run headless (--headless).
Compare runs on the same machine and the same Godot build: absolute numbers
depend on both. Lower is better for ms; higher is better for /s and k/s.
"""
import json, os, shutil, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def run(godot, args, headless):
    work = tempfile.mkdtemp()
    try:
        shutil.copytree(os.path.join(ROOT, "ai", "addons"), os.path.join(work, "addons"))
        shutil.copy(os.path.join(ROOT, "tools", "bench3d.gd"), work)
        open(os.path.join(work, "project.godot"), "w").write(
            'config_version=5\n[application]\nconfig/name="bench3d"\n'
            '[display]\nwindow/size/viewport_width=1280\nwindow/size/viewport_height=720\n'
            'window/vsync/vsync_mode=0\n'
            '[rendering]\nrenderer/rendering_method="%s"\n' % os.environ.get("BENCH_RENDERER", "gl_compatibility"))
        subprocess.run([godot, "--headless", "--import", "--path", work], capture_output=True, timeout=300)
        cmd = [godot] + (["--headless"] if headless else []) + ["--path", work, "--script", "res://bench3d.gd", "--"] + args
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=1800)
        for line in r.stdout.splitlines():
            if line.startswith("BENCH3D "):
                return json.loads(line[8:])
        sys.exit("bench3d: no result. Output:\n" + r.stdout[-3000:] + r.stderr[-3000:])
    finally:
        shutil.rmtree(work, ignore_errors=True)


def better_is_lower(unit):
    return unit == "ms"


def main():
    godot = os.environ.get("GODOT") or sys.exit("bench3d: set GODOT to a Godot 4.5+ editor binary")
    argv = sys.argv[1:]
    out = argv[argv.index("--json") + 1] if "--json" in argv else None
    base = argv[argv.index("--compare") + 1] if "--compare" in argv else None
    passthru = [a for a in argv if a == "--quick" or a.startswith("--suites=")]
    base_data = json.load(open(base)) if base else None
    if base_data and base_data["env"].get("quick", False) != ("--quick" in argv):
        sys.exit("bench3d: %s is a %s run; compare it with a %s run (scene sizes differ)"
                 % (base, *(("quick", "--quick") if base_data["env"].get("quick") else ("full", "full"))))
    data = run(godot, passthru, "--headless" in argv)
    e = data["env"]
    print(f"# The Current 3D benchmark\n\nGodot {e['godot']}, {e['renderer']} on {e['adapter']}; "
          f"{e['cpu']} ({e['cores']} threads); physics {e.get('physics_engine', '?')}; window {e['window'][0]}x{e['window'][1]}"
          f"{'; quick' if e['quick'] else ''}\n")
    old = {}
    if base:
        be = base_data["env"]
        for k in ("godot", "renderer", "adapter", "cpu"):
            if be.get(k) != e.get(k):
                print(f"Warning: the baseline ran with {k} {be.get(k)!r}, this run with {e.get(k)!r}. "
                      "Differences may come from that, not from the code.\n")
        for r in base_data["results"]:
            old[(r["suite"], r["name"])] = r["value"]
    print("| Suite | Measure | Value | " + ("Baseline | Change | " if base else "") + "Notes |")
    print("|---|---|---:|" + ("---:|---:|" if base else "") + "---|")
    for r in data["results"]:
        if r["name"] == "suite_wall_time":
            continue
        row = f"| {r['suite']} | {r['name']} | {r['value']:g} {r['unit']} |"
        if base:
            o = old.get((r["suite"], r["name"]))
            if o:
                pct = (r["value"] - o) / o * 100
                worse = pct > 0 if better_is_lower(r["unit"]) else pct < 0
                row += f" {o:g} | {pct:+.0f}%{' (worse)' if worse and abs(pct) >= 10 else ''} |"
            else:
                row += " | |"
        print(row + f" {r['note']} |")
    total = sum(r["value"] for r in data["results"] if r["name"] == "suite_wall_time") / 1000
    print(f"\nTotal {total:.0f} s.")
    if out:
        json.dump(data, open(out, "w"), indent=1)
        print(f"Saved {out}")


if __name__ == "__main__":
    main()
