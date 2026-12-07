# Current Native

Native performance modules for Godot 4.5+, delivered as a GDExtension. No engine fork.

Game rules stay in GDScript, where they're easy to change and where the AI tooling (Current AI) can read and edit
them. Hot loops that GDScript can't run fast enough move here, behind small, explicit interfaces.

The first module is **CrowdSim**: thousands of hostile agents that path, target, attack and keep apart.

## Layout

```
src/core/     engine-free C++17: no Godot headers, unit-tested and benchmarked on their own
src/godot/    thin bindings: Godot types in, Godot types out, ERR_FAIL_* on bad input
tests/        unit tests, the determinism battle, bench_crowd.cpp (benchmarks); tests/godot/ binding tests and fuzzer
tools/        api_docs.py, perf_gate.py, prepare_project.sh
addons/current_native/ drop-in addon: current_native.gdextension + built libraries in bin/
```

Each new feature follows the same three rules:

- The algorithm lives in `core/` and can be tested without the engine.
- The binding validates its inputs, so a scripting mistake gives an error with a GDScript backtrace instead of a
  crash.
- It ships with a benchmark against what it replaces.

## Build

```bash
./bootstrap.sh
```

```bash
scons -j4
```

```bash
scons tests
```

`bootstrap.sh` fetches godot-cpp pinned at `godot-4.5-stable`. `scons -j4` builds the addon into
`addons/current_native/bin/`. `scons tests` runs the unit tests and builds the benchmark.

godot-cpp `master` tracks the next engine release (4.8 at the time of writing) and its bindings crashed the 4.7.1
editor, so the build pins the 4.5 bindings. These are forward compatible and load on 4.5, 4.6 and 4.7.

## CrowdSim

Full reference: [docs/api/CrowdSim.md](../docs/api/CrowdSim.md) (also in the editor's help, F1). To add a
module, see [docs/adding-a-module.md](../docs/adding-a-module.md).

A `Node2D`. The script side gives it three things:

- **The map:** `configure`, `set_terrain`, `set_walls` (cell → handle of a breakable structure), `set_goal`,
  `rebuild_field`.
- **What it can attack each frame:** `set_targets(handles, kinds, rects, radii)`, where kinds are 0 soldier,
  1 civilian, 2 structure. Handles are opaque `int`s; Sentinel Rise uses `get_instance_id()`.
- **Time:** `advance(delta)`.

It gives back:

- **What it hit:** `take_attacks()` returns packed arrays of agent, kind, target (0 = the goal), damage, ranged,
  from and to.
- **What died:** `take_deaths()`.
- **Who got away:** `take_saved()`, for civilian agents (below).
- **Queries for the game's weapons:** `nearest`, `query_radius`, `query_segment` (nearest-first, pierce limit),
  `damage`, `damage_radius`, `push_radius`, `slow_radius`, `get_positions`.

### Civilian agents

A kind added with `"civilian": true` is a crowd to protect rather than fight. Civilians never attack. They walk to
the cells given to `set_shelters` on a second flow field, which treats walls as solid, and leave the crowd through
`take_saved()` when they arrive. A hostile within `flee_radius` tiles makes them run, `flee_speed` times faster,
away from the threat and toward shelter where those agree. Hostile kinds hunt them with `hunt_civilians` and
`civ_seek`, choosing the nearer of a civilian agent and a script civilian. The crowd applies that damage itself;
the attack still appears in `take_attacks()` with `on_agent` set so the game can draw it. The game's weapons skip
civilians unless `queries_include_civilians` is on.

```gdscript
var people := crowd.add_kind({"civilian": true, "speed": 1.8, "flee_radius": 5.0, "color": Color.WHEAT})
crowd.set_shelters(bunker_cells)
crowd.rebuild_field()                     # rebuilds both fields
...
var saved := crowd.take_saved()
score += saved.id.size()
```

Civilians see each other's and the hostiles' positions as they were at the start of the step, so mixed crowds stay
deterministic across threads (the second battle in `tests/determinism.cpp`). Threat scans run a few times a second
rather than every step. With a third of 20,000 agents civilian, a step costs about 1.3× an all-hostile crowd.

### Big worlds

Maps up to 4,096 cells a side (8 million cells) work. Three things keep their cost tied to what is happening
rather than to the size of the map:

- **The spatial hash follows the agents.** On a big map with agents spread thin, it keeps a table of only the
  occupied cells. Each cell still holds its agents in the same order, so results are bit-identical to the
  one-bucket-per-cell layout (a unit test runs both). 2,000 agents on a 2048×2048 map: 4.6 → 0.49 ms per step.
- **Rebuilds repair what changed.** `rebuild_field()` recomputes only from the cells that changed when every change
  can only make paths shorter (a wall broken, terrain opened, a cost lowered). Anything else, or a repair that
  reaches more than a sixth of the map, is a full rebuild. Either way the field is exactly what a full rebuild gives;
  720 random edit sequences are checked cell by cell. (`FlowField.update()` offers the same.)
- **Rebuilds can run in the background.** Some changes really do alter the whole map: breaking into a walled fort
  around the goal moves the distance of every cell outside it, about 0.5 s of work at 2048×2048.
  `rebuild_field_later(steps)` runs that on the WorkerThreadPool while the crowd follows the old field, and
  switches at a step fixed when you call it, waiting if the work is late. The switch step never depends on
  timing, so the result matches a `rebuild_field()` made just before that step, on any machine.

```gdscript
func _on_wall_destroyed(cell: int) -> void:
    walls[cell] = 0
    crowd.set_walls(walls)
    crowd.rebuild_field_later(6)   # new paths from 0.1 s from now
```

### Inside

- **Storage:** agents are stored as a structure of arrays. Ids are generational, so a stale id held by a soldier
  never hits a new agent that reuses the slot. A slot whose 12-bit generation would wrap is retired rather than
  reused, so this holds forever, not just for the first 4096 reuses (about four billion spawns fit in the id space).
- **Pathing:** a Dijkstra flow field toward the goal. Breakable walls are passable at a cost, and agents attack the
  wall when it's next on their path. A precomputed per-cell "next step" table makes path following O(1).
- **Neighbour lookup:** a counting-sort spatial hash rebuilt every step. Separation uses Jacobi updates, which are
  order-independent and ready for threading. Exactly stacked agents are split along a direction derived from their
  ids. Each agent is pushed by at most 32 overlapping neighbours, so a crowd spawned on one spot costs O(agents),
  not O(agents²), until it spreads.
- **Clock:** a fixed 60 Hz timestep with its own RNG, so identical inputs give identical state (tested by
  checksum).
- **Dropped time:** time beyond `max_steps` per frame (default 64) is dropped to avoid a death spiral, and is counted
  in `dropped_seconds`.
- **Rendering:** three RenderingServer MultiMeshes (outline, body, health bars) with per-instance colour. That's
  three draw commands for any crowd size. `add_to_canvas_item()` lets a parent draw the crowd between its own
  layers.

## FlowField

Full reference: [docs/api/FlowField.md](../docs/api/FlowField.md). The crowd's pathing on its own, for any game
where many units share destinations. One `rebuild()` searches outward from the goal cells. After that, each unit's
`direction_at(position)` is a lookup.

```gdscript
var field := FlowField.new()
field.configure(Vector2i(120, 80), 16.0)
field.set_blocked(walls)            # one byte per cell
field.set_costs(mud)                # optional: extra cost per cell, in tenths of a cell
field.set_goals([Vector2i(5, 40)])
field.rebuild()
unit.velocity = field.direction_at(unit.position) * unit.speed
```

It searches with a bucket queue (Dial's algorithm), since every step costs a small integer. The distances are
exactly those of a heap-based Dijkstra (the unit tests compare the two on random grids), and it is about 1.75×
faster. `max_distance` stops the search early on big maps.

## Benchmarks

### Sentinel Rise

The same scene and harness (`bench/baseline.py` driven through Current AI `game perf`), with combat frozen so crowd
size stays constant.

| Hive | GDScript, sim ms / frame | Current Native, sim ms / step |
|---:|---:|---:|
| 250 | 6.3 | ~0.1 |
| 1,000 | 28.9 | 0.31 |
| 2,000 | 73.4 | 0.68 |
| 5,000 | — (≈ 180 est.) | **2.09** |
| 10,000 | — | 5.9 |

- **What moves the needle:** sim cost drops by roughly 90–100×.
- **Hive drawing:** about 18 ms at 2,000 Hive with GDScript `draw_*` calls, against a flat 0.8 ms for the whole
  world pass with Current Native's batched draw.
- **Target:** 5,000 Hive needs 2.1 ms of a 16.7 ms frame.
- **Measurement caveat:** the container uses software rendering (llvmpipe), so FPS figures from it aren't
  meaningful. An empty scene runs at only 40–50 FPS there. The CPU costs above transfer to real hardware; the
  frame rate does not.

### Engine-free benchmarks

`build/bench_crowd`, Xeon 2.1 GHz. Median ms per fixed step (or per field rebuild):

| Case | p50 ms | ns / item |
|---|---:|---:|
| 1,000 agents | 0.21 | 207 |
| 5,000 agents | 1.34 | 268 |
| 20,000 agents | 11.6 | 580 |
| 50,000 agents | 53.6 | 1,071 |
| 20,000 agents, 4 threads | 3.61 | 181 |
| 50,000 agents, 4 threads | 15.2 | 304 |
| 20,000 agents, a third civilian | 16.4 | 819 |
| 5,000 agents on a 2048×2048 map | 1.33 | 266 |
| Flow field rebuild, 64×64 | 0.32 | 78 per cell |
| Flow field rebuild, 256×256 | 4.9 | 75 per cell |

CI runs these at every commit and at the one before it on the same machine, and fails if the geometric mean of
the per-case changes is more than 10% slower (`tools/perf_gate.py`; the table goes in the job summary).
To check a change locally against `main`:

```bash
python3 tools/perf_gate.py --bin build/bench_crowd --ref main --build 'g++ -O2 -std=c++17 -ffp-contract=off -pthread -Isrc/core tests/bench_crowd.cpp src/core/*.cpp -o {out}'
```

Cost per agent rises with density because packed crowds have more neighbours per cell. Above 1,024 agents the
per-agent loop runs on Godot's WorkerThreadPool (`threaded`, on by default) with identical results.

## Known issues

- **Crash on exit after a project's first scan (upstream bug, worked around).** On Godot 4.5.1, 4.6.2 and 4.7.1, if
  a GDExtension that registers any class is discovered during a project's first scan (for example the first
  `godot --headless --import` in CI), Godot crashes with signal 11 while shutting down. The import itself has
  finished. Isolation:
  - an extension that registers nothing exits cleanly;
  - one empty `Node2D` subclass is enough to crash;
  - the godot-cpp `4.5` branch head behaves the same as the `godot-4.5-stable` tag;
  - `reloadable = false` makes no difference;
  - later runs, and any project where the extension is already known, exit cleanly.

  **Workaround:** run `native/tools/prepare_project.sh <project>` before the first import. It lists the project's
  extensions in `.godot/extension_list.cfg`, so Godot loads them at startup, and the import exits with 0. Normal
  editor use and exported games were never affected.

## License

MIT. Written from public descriptions of the techniques (flow fields, spatial hashing, steering), not from any
engine's source.
