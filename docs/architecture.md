# Architecture

The Current is not an engine fork. It is three add-ons for a normal Godot 4.5+ project, plus the tests and rules
that hold them to a standard.

```
              ┌──────────────── Godot editor ─────────────────┐
 AI client ──▶│ Current AI (GDScript editor plugin)           │
 (Claude Code │  MCP over HTTP on 127.0.0.1, token required   │
  or any MCP  │  tools → UndoRedo → scene / scripts / project │
  client)     │  debugger bridge ──▶ running game             │
              └───────────────────────────────────────────────┘
              ┌──────────────── Your game ─────────────────────┐
              │ GDScript: game rules, UI, saves                │
              │   │ small, checked calls                       │
              │   ▼                                            │
              │ Current Native (GDExtension, C++17)            │
              │   src/godot/  bindings: validate, convert      │
              │   src/core/   engine-free algorithms           │
              └───────────────────────────────────────────────┘
```

## The split: rules in script, hot loops in C++

Game rules (what a soldier costs, what happens when a wall falls, scoring) stay in GDScript. Designers can
change them, and Current AI can read and edit them with the engine checking every change.

Work that GDScript cannot do fast enough moves into Current Native. That means per-agent loops over thousands of
entities, pathfinding fields and spatial queries. Each module exposes a narrow interface: the script tells it what
exists, advances it, and reads back events. The module never reaches into the scene tree.

## Current AI (`ai/`)

An editor plugin that serves the [Model Context Protocol](https://modelcontextprotocol.io) so an AI assistant can
work in the live editor.

| Folder | Role |
|---|---|
| `server/` | HTTP and MCP on 127.0.0.1 only, with a per-project token written to `current_ai_connection.json` |
| `tools/` | The 23 tools: inspect, API lookup, edit, scripts, project settings, run, play and scripted playtests, and the experimental 3D tools (`spatial`, `check`, `changeset`, `view`) |
| `core/` | The journal (every AI change is one undo step), path safety, value conversion, log capture |
| `runtime/` | An autoload in the running game plus a debugger bridge: input, screenshots, frame timings |
| `ui/` | The dock: status, connection setup, journal |

Safety rules every tool follows:

- **Inside the project only.** Paths are resolved and checked to be inside `res://`.
- **Undoable.** Edits go through the editor's UndoRedo, one action per tool call.
- **Checked against the real engine.** API lookups and script checks ask the running editor's ClassDB and
  GDScript parser, not a model's memory of the API.

The end-to-end suite (`ai/tests/e2e.py`, 159 checks) drives a real headless editor over real MCP. CI runs it on
Godot 4.5, 4.6 and 4.7 on Linux, and on 4.7 on Windows and macOS.

## Current Kit (`kit/`)

Pure-GDScript classes for game-side jobs that every project needs and that are easy to get subtly wrong. They
have no native code, so they run wherever Godot exports.

| Class | Guarantee | How it is held |
|---|---|---|
| `SaveFile` | A crash, a corrupt file or a version change never loses a save | Atomic write with backup; unreadable and newer files copied aside; step-by-step migrations. `kit/tests/test_save.gd` on 4.5, 4.6, 4.7 |
| `BTPlayer`, `BT*` nodes | Behaviour trees: shared trees with per-agent state, clean aborts, the same decisions for the same game time | `kit/tests/test_bt.gd` on 4.5, 4.6, 4.7 |

## Current Native (`native/`)

One GDExtension library, `libcurrent_native`, holding every native module.

| Folder | Role |
|---|---|
| `src/core/` | Engine-free C++17. No Godot headers. Unit-tested, benchmarked and determinism-tested on its own |
| `src/godot/` | Bindings: Godot types in and out, every argument validated |
| `doc_classes/` | The class reference, compiled into debug builds (editor help) and rendered to `docs/api/` |
| `tests/` | Unit tests, the determinism battle, benchmarks (`src/core/perf.h`); `tests/godot/` holds the binding tests and fuzzer |
| `addons/current_native/` | What you copy into a project: the `.gdextension` file and built libraries |

The library is built against godot-cpp `godot-4.5-stable`. Those bindings load on Godot 4.5, 4.6 and 4.7.

### Guarantees

| Guarantee | How it is held |
|---|---|
| Bad input from script never crashes the game | Every binding validates; `tests/godot/fuzz.gd` calls every method with hostile values on 4.5, 4.6, 4.7 |
| Same inputs, same result, everywhere | [Determinism rules](determinism.md); one battle checked on Linux, Windows, macOS and WebAssembly, serial and threaded |
| Faster than what it replaces, and stays fast | Each module ships with a benchmark against the code it replaced; `tools/perf_gate.py` in CI fails a commit that makes the benchmarks >10% slower than its parent |
| Every binding is documented | `tools/api_docs.py --check` in CI |

### Modules

| Module | Class | Reference |
|---|---|---|
| Crowds: flow-field pathing, spatial hashing, batched drawing; hostile and civilian agents (flee, shelter, hunted); maps up to 4096² with incremental and background field rebuilds | `CrowdSim` (Node2D) | [API](api/CrowdSim.md) |
| Flow fields: grid pathing for many units, costs, four- or eight-way, distance cap, incremental update | `FlowField` (RefCounted), `src/core/grid_field.h` | [API](api/FlowField.md) |
| Spatial queries: near, nearest, swept spheres, overlapping pairs and separation pushes for many bodies, in a stable order | `SpatialQuery` (RefCounted), `src/core/spatial_index.h` | [API](api/SpatialQuery.md) |
| Projectiles: many shots stepped together against targets and the physics world, events as arrays, one MultiMesh | `ProjectileSim` (RefCounted), `src/core/projectiles.h` | [API](api/ProjectileSim.md) |
| Deterministic maths: fdlibm trig, exp and log; PCG32 and Mulberry32; hashes; fixed steps | `DeterministicMath` (static), `src/core/dmath.h`, `drandom.h` | [API](api/DeterministicMath.md) |
| Golden tests: checkpoint hashes, saved traces, first-divergence reports | `GoldenTrace` (RefCounted), `src/core/golden.h` | [API](api/GoldenTrace.md) |
| Benchmarks: timed cases, p50/p95, JSON for the CI gate | `src/core/perf.h`, `tools/perf_gate.py` | — |

To add one, see [Adding a native module](adding-a-module.md).

## Platforms

| | Linux | Windows | macOS | Web |
|---|---|---|---|---|
| Current Native builds | ✓ | ✓ | ✓ (universal framework) | ✓ (no threads) |
| Determinism checked | ✓ | ✓ | ✓ (arm64) | ✓ |
| Current AI e2e | 4.5, 4.6, 4.7 | 4.7 | 4.7 | — (editor only) |

## Proving ground

Sentinel Rise, rebuilt on The Current, is the full-scale test. It has its own native module (the mission sim, a
port of the original JavaScript) with golden tests that replay recorded games on all 20 maps, a perf table against
the original, and versioned saves.
