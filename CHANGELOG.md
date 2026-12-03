# Changelog

All three parts of The Current (Current AI, Current Native, Current Kit) share one version number, kept in
`VERSION`. [docs/stability.md](docs/stability.md) says what a version number promises. Each release lists
**Breaking**, **Added** and **Fixed** changes; anything under Breaking also changed `api/surface.txt`.

## Unreleased

### Added

- **Current AI (experimental, Phase II M1):** four tools for 3D scenes, marked experimental
  ([docs/phase2/m1.md](docs/phase2/m1.md)): `spatial` measures and queries the edited scene; `check` runs scene
  checks that state their evidence class, tuned by a JSON profile, with saved reports as regression baselines;
  `changeset` groups calls into one change that rolls back byte for byte; `view` renders the edited scene from
  named views or a camera in lit, clay or silhouette mode. `edit` gains the 3D ops `snap`, `align`,
  `distribute`, `frame` and `bake_navigation`.
- **Current AI:** `edit` takes `dry_run` to validate a batch and report what it would change without changing
  anything.
- **Demo:** [Room Kit](demos/room-kit/), the Phase II proving scene, built, checked, fixed and rolled back
  through Current AI by a script.

- **Demo:** [Long Howl](demos/long-howl/), a Sentinel Verse night built entirely through Current AI, with two
  saved playtests (`tests/playtests/night.json` and `apex.json`).

### Fixed

- **Current AI:** `scene_create` with `overwrite` on a scene that is open now shows the new file, not the old
  copy still in memory.

- **Current AI:** rewriting a script that declares a `class_name` no longer fails its compile check with "hides
  a global script class" (in `script_write`, `script_edit`, `script_check` and `edit`'s `attach_script`).
- **Current AI:** `logs` and every other tool reply are valid JSON when the game prints ANSI colour codes or
  other control characters. Colour codes are stripped from captured lines.
- **Current AI:** enabling the plugin by editing `project.godot` now registers the `CurrentAIRuntime` autoload
  too, so `run` can connect to the game.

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

- **Current AI:** `scene_create` with `overwrite` on a scene that is open now shows the new file, not the old
  copy still in memory.

- `CrowdSim` no longer uploads into an empty MultiMesh, which WebGL rejects.
- Bad input to any binding gives an error instead of a crash; the fuzz test covers this.
