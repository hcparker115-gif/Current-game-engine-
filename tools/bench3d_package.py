#!/usr/bin/env python3
"""Build the downloadable 3D benchmark: a Windows and a Linux program, each zipped
with launchers and a readme. Double-click it, wait a few minutes, read the results.

  GODOT=/path/to/godot-4.7.1 python3 tools/bench3d_package.py [--out DIR] [--reference run.json ...]

Needs the Godot editor binary in GODOT and that version's export templates installed
(Windows x86_64 and Linux x86_64 release). Each --reference is a saved
tools/bench3d.py --json run (one full, one --quick). The app shows its results next
to the reference run in the same mode, so people can see how their machine compares.
"""
import os, shutil, subprocess, sys, tempfile, time, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NAME = "TheCurrentBench3D"

PROJECT = """config_version=5

[application]

config/name="The Current 3D Benchmark"
config/features=PackedStringArray("4.7", "Forward Plus")
run/main_scene="res://main.tscn"
run/main_loop_type="CurrentBench3D"

[display]

window/size/viewport_width=1280
window/size/viewport_height=720
window/size/resizable=false
window/vsync/vsync_mode=0

[rendering]

renderer/rendering_method="forward_plus"
"""

MAIN = '[gd_scene format=3]\n\n[node name="Main" type="Node"]\n'

PRESETS = """[preset.0]

name="Windows"
platform="Windows Desktop"
runnable=true
export_filter="all_resources"
include_filter="reference/*.json"
exclude_filter=""
export_path=""

[preset.0.options]

binary_format/embed_pck=true
binary_format/architecture="x86_64"
application/modify_resources=false
debug/export_console_wrapper=0

[preset.1]

name="Linux"
platform="Linux"
runnable=true
export_filter="all_resources"
include_filter="reference/*.json"
exclude_filter=""
export_path=""

[preset.1.options]

binary_format/embed_pck=true
binary_format/architecture="x86_64"
"""

README = """The Current 3D benchmark
========================

Measures how fast Godot {godot} runs 3D on this computer: rendering, physics,
navigation, and The Current's AI scene checks. Nothing is installed and nothing is
sent anywhere.

Run it
------
{run}
A window opens and shows the test scenes. The full run took 3 minutes on the
build machine, which has no graphics card; a PC with one is usually quicker.
Leave it alone until the results table appears;
moving or covering the window can slow it down. Close other programs (games,
video, browsers) first for steadier numbers.

{options}
To combine options, run it from a terminal, e.g.
  {cmdline}

Results
-------
The table appears in the window, with buttons to copy it as Markdown or open the
folder. Each run is saved in the "results" folder next to the program, as .md and
.json. The JSON can be compared with another run using tools/bench3d.py --compare
from The Current's repository.

"Reference" is the same test on the computer that built this download:
{ref}.
"Speed-up" is how many times faster your computer is on each measure (higher is
better). The reference uses software rendering on the CPU, so expect render
numbers on a real graphics card to be many times faster.

  frame p50 / p95   time per frame, typical and slow frames (lower is better)
  render cpu / gpu  time the renderer spent on the CPU / GPU per frame
                    (gpu shows 0 if the driver does not report it)
  step p50 / p95    time per physics step (lower is better)
  /s, k/s           operations per second (higher is better)

Compare runs made with the same renderer. Differences under about 10% are noise.
{warning}
Built from The Current (MIT licence) with Godot Engine {godot} (MIT licence,
godotengine.org).
"""


def _options(rows):
    w = max(len(a) for a, _ in rows) + 2
    return "".join("  %s%s\n" % (a.ljust(w), b) for a, b in rows)


def die(msg):
    sys.exit("bench3d_package: " + msg)


def main():
    godot = os.environ.get("GODOT") or die("set GODOT to a Godot 4.7 editor binary")
    argv = sys.argv[1:]
    out = os.path.abspath(argv[argv.index("--out") + 1]) if "--out" in argv else os.path.join(ROOT, "build", "bench3d")
    refs = [argv[i + 1] for i, a in enumerate(argv) if a == "--reference"]
    version = subprocess.run([godot, "--version"], capture_output=True, text=True).stdout.strip()
    short = ".".join(version.split(".")[:3])           # e.g. 4.7.1
    ref_note = "none included"
    with tempfile.TemporaryDirectory() as tmp:
        proj = os.path.join(tmp, "project")
        core = os.path.join(proj, "addons", "current_ai", "core")
        os.makedirs(core)
        for f in ("spatial.gd", "checks.gd"):
            shutil.copy(os.path.join(ROOT, "ai", "addons", "current_ai", "core", f), core)
        shutil.copy(os.path.join(ROOT, "tools", "bench3d.gd"), proj)
        os.makedirs(os.path.join(proj, "reference"))
        for i, r in enumerate(refs):
            shutil.copy(r, os.path.join(proj, "reference", "run%d.json" % i))
            import json
            e = json.load(open(r))["env"]
            ref_note = "%s on %s, %s" % (e["renderer"], e["adapter"], e["cpu"])
        for name, text in (("project.godot", PROJECT), ("main.tscn", MAIN), ("export_presets.cfg", PRESETS)):
            open(os.path.join(proj, name), "w").write(text)
        subprocess.run([godot, "--headless", "--import", "--path", proj], capture_output=True, timeout=300)

        shutil.rmtree(out, ignore_errors=True)
        os.makedirs(out)
        for preset, plat, exe in (("Windows", "windows", NAME + ".exe"), ("Linux", "linux", NAME + ".x86_64")):
            folder = os.path.join(out, "%s-%s-%s" % (NAME, short, plat))
            os.makedirs(folder)
            r = subprocess.run([godot, "--headless", "--path", proj, "--export-release", preset, os.path.join(folder, exe)],
                               capture_output=True, text=True, timeout=600)
            if not os.path.exists(os.path.join(folder, exe)):
                die("export %s failed:\n%s%s" % (preset, r.stdout[-3000:], r.stderr[-3000:]))
            if plat == "windows":
                launchers = {
                    "Quick run.bat": '@start "" "%~dp0' + exe + '" -- --quick\r\n',
                    "Compatibility renderer.bat": '@start "" "%~dp0' + exe + '" --rendering-method gl_compatibility\r\n',
                    "Vulkan driver.bat": '@start "" "%~dp0' + exe + '" --rendering-driver vulkan\r\n',
                }
                text = README.format(
                    godot=short,
                    run="Unzip the folder anywhere (not inside Program Files), then double-click\n%s.\n" % exe,
                    options=_options([(exe, "full run, Forward+ renderer (the default)"),
                                      ("Quick run.bat", "about a minute, smaller scenes"),
                                      ("Compatibility renderer.bat", "the Compatibility (OpenGL) renderer"),
                                      ("Vulkan driver.bat", "Forward+ on Vulkan instead of Direct3D 12")]),
                    cmdline=exe + " --rendering-method gl_compatibility -- --quick", ref=ref_note,
                    warning="\nThe program is not code-signed, so Windows SmartScreen may warn the first\n"
                            "time. Click \"More info\", then \"Run anyway\".\n").replace("\n", "\r\n")
            else:
                launchers = {
                    "quick-run.sh": '#!/bin/sh\ncd "$(dirname "$0")" && exec ./' + exe + ' -- --quick\n',
                    "compatibility-renderer.sh": '#!/bin/sh\ncd "$(dirname "$0")" && exec ./' + exe + ' --rendering-method gl_compatibility\n',
                }
                text = README.format(
                    godot=short,
                    run="Unzip, then run ./%s (or double-click it).\n" % exe,
                    options=_options([("./" + exe, "full run, Forward+ renderer (the default)"),
                                      ("./quick-run.sh", "about a minute, smaller scenes"),
                                      ("./compatibility-renderer.sh", "the Compatibility (OpenGL) renderer")]),
                    cmdline="./" + exe + " --rendering-method gl_compatibility -- --quick", ref=ref_note, warning="")
            for fname, body in launchers.items():
                open(os.path.join(folder, fname), "w", newline="").write(body)
            open(os.path.join(folder, "README.txt"), "w", newline="").write(text)
            zpath = folder + ".zip"
            with zipfile.ZipFile(zpath, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
                for fname in sorted(os.listdir(folder)):
                    info = zipfile.ZipInfo(os.path.basename(folder) + "/" + fname, date_time=time.localtime()[:6])
                    executable = fname.endswith((".sh", ".x86_64"))
                    info.external_attr = (0o755 if executable else 0o644) << 16
                    info.compress_type = zipfile.ZIP_DEFLATED
                    z.writestr(info, open(os.path.join(folder, fname), "rb").read())
                    if executable:
                        os.chmod(os.path.join(folder, fname), 0o755)
            print("%s  %.1f MB" % (zpath, os.path.getsize(zpath) / 1e6))


if __name__ == "__main__":
    main()
