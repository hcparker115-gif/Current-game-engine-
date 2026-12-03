# 3D benchmark

`tools/bench3d.py` measures Godot's 3D engine and the Current AI 3D tools in one run. It copies `ai/addons` and
`tools/bench3d.gd` into a temporary project, runs Godot once, and prints a markdown table.

```bash
GODOT=/path/to/godot python3 tools/bench3d.py                     # full run, a few minutes
GODOT=/path/to/godot python3 tools/bench3d.py --quick             # smaller scenes, about a minute
GODOT=/path/to/godot python3 tools/bench3d.py --suites=render,nav # some suites only
GODOT=/path/to/godot python3 tools/bench3d.py --json now.json --compare base.json
```

- `BENCH_RENDERER=forward_plus` (or `mobile`) picks the renderer. The default is `gl_compatibility`.
- The render suite needs a display. On a Linux server, use Xvfb. `--headless` runs without one but skips
  rendering.
- `--compare` adds baseline and change columns, and marks results that are 10% or more worse.

## Downloadable app

`tools/bench3d_package.py` builds the same benchmark as a program anyone can run without Godot: a Windows and a
Linux zip, each with launchers and a readme.

```bash
GODOT=/path/to/godot-4.7.1 python3 tools/bench3d_package.py --reference full.json --reference quick.json
```

- It needs that Godot version's export templates for Windows and Linux (x86_64, release).
- `--reference` takes saved `--json` runs, one full and one quick. The app shows a Reference and a Speed-up column
  next to its own results.
- Double-clicking the program does a full run with Forward+. The launchers run a quick run, the Compatibility
  renderer, or (on Windows) Vulkan instead of Direct3D 12.
- When the run finishes, the window shows the results table, with buttons to copy it as Markdown and to open the
  results folder. Each run is saved as `.md` and `.json` in a `results` folder next to the program, or in the
  user data folder if that one can't be written to. The JSON works with `--compare`.
- Every render scene also reports GPU time per frame (`render gpu`). It is 0 when the driver doesn't report it. With software rendering it is CPU time spent drawing.
- The zips are written to `build/bench3d/`, which git ignores.

## Suites

| Suite | Measures |
|---|---|
| render | Frame time (p50, p95) and the renderer's CPU time for 1k/4k/16k separate meshes, 10k/100k/400k instances in one MultiMesh, 2,000 meshes with a shadowed sun, and the same with 64 omni lights. Vsync off, no FPS cap. |
| physics | Step time for 3,000 boxes dropped onto a floor, first while falling and then while landing and piling up. Also how many bodies are asleep at the end, and ray casts per second over the pile. |
| nav | Parsing collider geometry and baking a navmesh for a 120×120 m floor with 400 obstacles, then path queries per second on a private navigation map. |
| ai | The Current AI `spatial` and `check` code on 600 crates, 24 of them floating on purpose: indexing, the ground test, overlaps, and each of the 8 checks. The run confirms the planted floaters are found and that no overlaps are reported. |

Physics step time is the frame's physics time divided by the number of steps that frame ran. Frames that catch up
by running several steps are counted, so slow steps aren't left out.

## Results

Godot 4.7.1, Compatibility renderer on llvmpipe (software rendering), Xeon at 2.1 GHz with 4 threads, under Xvfb at
1280×720. Full run, 169 s.

| Scene | Frame p50 | Renderer CPU |
|---|---:|---:|
| 1,000 meshes | 11.5 ms | 4.6 ms |
| 4,000 meshes | 26.0 ms | 15.8 ms |
| 16,000 meshes | 79.3 ms | 64.9 ms |
| 10k instanced | 30.7 ms | 18.5 ms |
| 100k instanced | 184 ms | 170 ms |
| 400k instanced | 688 ms | 667 ms |
| 2,000 meshes + shadowed sun | 52.6 ms | 20.4 ms |
| + 64 omni lights | 63.3 ms | 22.8 ms |

| Physics, nav and AI | Result |
|---|---:|
| 3,000 boxes falling, step p50 | 61.9 ms |
| 3,000 boxes piling up, step p50 / p95 | 49.9 / 58.6 ms |
| 1,000 boxes piling up, step p50 (quick run) | 6.1 ms |
| Ray casts | 250k per second |
| Navmesh bake, 120×120 m | 75 ms (3,279 polygons) |
| Path queries | 2,257 per second (mean path 63 m) |
| Spatial index, 600 objects | 3.6 ms |
| All 8 checks, 600 objects | 2.27 s (`ground_contact` 1.56 s) |

## Reading the numbers

- These numbers come from software rendering on a small CPU, so the render figures mostly measure llvmpipe. On a
  GPU they will be much lower, and Forward+ behaves differently again. Only compare runs made on the same machine,
  with the same Godot build and the same renderer.
- Runs vary by about 10% on a shared machine. Treat smaller differences as noise.
- Physics used the project's default 3D physics engine. The header of each run names the setting.
- `ground_contact` is the slowest check. It casts five rays per object against the mesh geometry, and the
  geometry is built once per run. At 600 objects it takes about 1.5 s.
