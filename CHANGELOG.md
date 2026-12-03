# Changelog

All three parts of The Current (Current AI, Current Native, Current Kit) share one version number, kept in
`VERSION`. [docs/stability.md](docs/stability.md) says what a version number promises. Each release lists
**Breaking**, **Added** and **Fixed** changes; anything under Breaking also changed `api/surface.txt`.

## Unreleased

Nothing yet.

## 0.2.0 (2026-12-03)

The first release of the whole engine under one version. Earlier builds were Current AI 0.1.0 on its own.

### Added

- **Current AI:** live inspection and a scripted playtest tool (`playtest`), `game perf` frame-time percentiles
  and custom monitors, a project and input-map tool, and a Python client.
- **Current Native:** `CrowdSim` with an engine-free core, threaded on Godot's WorkerThreadPool and bit-identical
  to single-threaded on every platform, including WebAssembly with and without threads.
  - A civilian crowd role (fleeing, shelters, saved and attacked events).
  - Big worlds: a sparse spatial hash, incremental `FlowField.update()`, and field rebuilds in the background.
  - `FlowField` for grid pathing with costs.
  - `DeterministicMath` and `drandom.h`, for maths that gives the same bits everywhere.
- **Current Kit:** `SaveFile` (versioned saves with migrations, backups and recovery) and a behaviour-tree runtime
  (`BT`, `BTPlayer` and 14 ready-made node types).
- **Tooling:**
  - golden-test and perf harnesses, with a CI gate against the previous commit;
  - a binding fuzz test;
  - a generated API reference;
  - a public API surface check (`tools/api_surface.py`) and release packaging (`tools/release.py`).
- **Platforms:** threaded web builds (`web.*.threads.wasm32`), and Android (arm64, x86_64) and iOS (arm64)
  entries in `current_native.gdextension`, all built in CI.

### Fixed

- `CrowdSim` no longer uploads into an empty MultiMesh, which WebGL rejects.
- Bad input to any binding gives an error instead of a crash; the fuzz test covers this.
