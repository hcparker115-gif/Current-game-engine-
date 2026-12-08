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
- **Current Native:** `native/tools/sanitize.sh` runs the native tests under AddressSanitizer +
  UndefinedBehaviorSanitizer and ThreadSanitizer, and CI runs it on every push. Android release builds now use
  link-time optimisation (godot-cpp leaves it off for Android unless asked).
- **Current Kit:** `SaveFile` writes a SHA-256 of each save as its last key and checks it on load, so a damaged
  save falls back to the backup instead of loading wrong values (a stress run of 300 single-bit flips loaded 146
  changed saves silently before, none now). Saves without one, older or hand-edited, still load. `store_async()`
  encodes and writes on a worker thread (5 ms of main-thread time instead of 18 ms for a 300 KB save) and emits
  `stored`; `max_kept_copies` bounds the corrupt copies kept beside the save.
- **CI:** a nightly stress workflow ([`nightly.yml`](.github/workflows/nightly.yml)): `native/tests/stress.cpp`
  (id churn, stacked spawns, a long determinism battle on 1, 3 and 4 threads, the agent cap, step times up to
  400,000 agents), a 12-seed bindings fuzz, `ai/tests/stress.py` against a live editor, and Fracture Line played
  by its bot for 15 minutes per level, failing on a hung wave. macOS and iOS release builds use link-time
  optimisation. Every action runs on Node 24 (`ilammy/msvc-dev-cmd`, still on Node 20, is replaced by a vswhere
  step).
- **Current AI:** a `navigation_steps` check (tag `navigation`). It samples the baked navigation mesh, finds the
  real floor with physics rays, and reports each lip taller than the profile's new `agent.step` that the mesh
  walks agents over. Recast keeps heights in `cell_height` steps, so a 0.5 m climb at 0.25 m cells let lips of
  ~0.7 m through. In Fracture Line it found 45 across four levels.
- **Current AI:** a `navigation_fit` check (tag `navigation`): each agent's body against the agent size of every
  navigation mesh it paths on, with the bake's radius rounded up to whole cells as Recast does. Agents are
  character bodies with a `NavigationAgent3D`, matched to regions by map and layers, and the profile's new
  `agents` list for bodies spawned at runtime. In Fracture Line it found the Bulwark (0.71 m radius, 3.06 m
  tall) and the Apex pathing on a mesh baked for 0.5 m and 2 m.
- **Current AI:** a `navigation_islands` check (tag `navigation`): joins the baked polygons as the navigation
  server does (shared edges, edges within the edge connection margin across regions, `NavigationLink3D` ends)
  and finds the walkable parts of each map with no way to or from the largest. A marker in the profile's new
  `spawn_groups` standing on one is an error; other islands of `island_min_area` (2 m²) or more are info. On
  Fracture Line's old Docks geometry it finds the pocket west of the dock stairs that hung a wave.
- **Current Native:** `SpatialQuery` and `ProjectileSim`, for the per-frame loops action games write in script.
  `SpatialQuery` answers near, nearest, swept-sphere, overlapping-pair and separation questions about many
  spheres; `ProjectileSim` steps many shots together against a `SpatialQuery` of targets and the physics world,
  returns hits as event arrays and draws them with one MultiMesh. Answers come back in a stable order, so the same
  inputs give the same results. Against the GDScript in Fracture Line (`native/tests/godot/bench_gameplay.gd`):
  separation for 400 enemies takes 0.20 ms a frame instead of 40 ms (11× faster than a GDScript spatial hash too),
  the nearest of 4,000 enemies for 400 shooters 0.14 ms instead of 189 ms, and 1,000 shots with a world ray each
  0.22 ms instead of 0.83 ms. The new cases are in the CI perf gate. Tested against brute force
  (`native/tests/test_spatial.cpp`, also under the sanitizers), in the bindings test and in the fuzzer.
- **Current AI:** replies cost an agent about half as much on a 121-node level (24,600 to 12,800 estimated
  tokens over a typical session, measured by the new `ai/tests/usage.py`). `scene_tree` takes
  `format: "outline"`: indented text that writes identical sibling subtrees once (`Crate{0..39} (StaticBody3D)
  x40`), 93% smaller than the JSON tree, which stays the default. With properties it leaves out `transform` when
  position, rotation and scale give it.
- **Current AI (experimental):** `check` groups findings that differ only in their node and numbers (`count`,
  shared `message` and `fix`, then `nodes` or `items`), folds numbered names losslessly, cuts long `measured`
  lists, and lists limitations only for checks that passed; `detail: "full"` gives the old flat reply, and
  `save_as` always writes every finding. 82-88% smaller on scenes with repeated problems. `spatial` inspect
  leaves out rotation 0,0,0, scale 1,1,1 and the bounds centre, and says so in `omitted`.
- **Demo:** [Room Kit](demos/room-kit/), the Phase II proving scene, built, checked, fixed and rolled back
  through Current AI by a script.

- **Demo:** [Long Howl](demos/long-howl/), a Sentinel Verse night built entirely through Current AI, with two
  saved playtests (`tests/playtests/night.json` and `apex.json`).

### Fixed

- **Tests:** the bindings fuzzer sent its random values to `GoldenTrace.save` as paths, leaving hundreds of
  files named after them wherever Godot was started. It now saves to `user://` (and to paths that must fail).
- **Current Native:** a `CrowdSim` agent id is never reused. Slot generations are 12 bits, and the 4097th reuse of
  a slot used to hand out the first id again, so a script holding a dead agent's id could hit a new one. A slot is
  now retired when its generation would wrap (one slot per 4096 reuses; about four billion spawns fit).
- **Current Native:** agents spawned on one spot no longer cost (agents)² per step. 16,000 on one point took
  483 ms for the first step and 66 ms after; now 3 ms and 4 ms. Separation counts at most 32 overlapping
  neighbours per agent, and the civilian search is skipped when the crowd has no civilian agents. Spread-out
  crowds never reach the cap: the determinism goldens are unchanged.
- **Current AI:** the server checks the token as soon as the headers arrive, before reading a body: 40 clients
  sending 8 MB bodies without the token grew the editor by 331 MB, now by 0. Clients still sending headers get
  10 s and at most 64 of them wait at once (the oldest are dropped). Headers are read as ASCII, so garbage no
  longer writes ~70 warnings per request to the editor log, and a large body no longer rescans the whole buffer
  in GDScript every frame (garbage requests answered in under 10 ms, from up to 2.5 s).
- **Current Kit:** `SaveFile` copies a corrupt file once, however often it is loaded, and keeps only the newest
  `max_kept_copies` (600 bad loads used to leave 531 copies). A write that fails part-way (a full disk) leaves
  the current save untouched. Loading converts whole numbers about 20% faster.
- **Demo:** Fracture Line waves no longer hang on an enemy that cannot reach the player. Enemies step up ledges as
  high as the navigation mesh is baked to climb (0.5 m; a bare capsule climbed about 0.15 m, so paths over kerbs,
  grate edges and rock lips ended against them), broodlings are summoned onto the navigation mesh on the caller's
  side of any wall, a watchdog re-paths and then respawns an enemy that has not moved for 10 s, and the HUD
  marks the last three Hive of a wave. The autoplay bot hunts enemies it cannot see and reports `SOFT-LOCK` when
  a wave stalls. Soak runs that hung on three of four levels now finish all four. The navigation mesh is baked
  at 0.05 m cell height and 0.45 m climb, so it no longer walks enemies over lips up to 0.7 m (the
  `navigation_steps` check, run nightly on every level by `tests/nav_check.gd`). On the Docks, the waterline's
  edge is solid, so the shingle stays one strip past the dock stairs instead of a pocket west of them with no
  way out. An enemy with no path to the arena's main area for 10 s is moved back in (a spitter that fell into
  that pocket used to hang the wave, shooting from where the bot could not reach it). Navigation is baked per
  enemy size (0.5, 0.75 and 1.5 m radius, each larger size on its own map), so Bulwarks and the Apex no longer
  follow paths cut for smaller bodies into corners they snag on; `tests/nav_check.gd` also walks every spawn
  to the player's start on each size's map. An enemy whose path ends short of the player holds there instead of
  pressing into the wall at the end, turns at a path corner only 0.3 m from it (0.6 m cut wall ends close enough
  to catch a grunt on the dock stairs), and works itself free when it pushes hard but barely moves (a Bulwark
  wedged in the crease of a sloped rock or balanced on a 45° edge, or a runner that zigzagged into a rock at full
  speed and ended up inside it). In the Forge, the iron stairs' rail no longer pokes past their foot and the
  gallery deck reaches the house wall, closing a 0.5 m slot that trapped enemies.
  The autoplay bot steps back onto the navigation mesh before hunting, so it no longer stands in the slot behind
  the Docks barge cabin walking into its corner while two spitters wait beyond it.
- **Current Native:** `CrowdSim` steps faster, with results bit for bit the same (the determinism goldens are
  unchanged). Crowd separation reads positions gathered in spatial-hash order and visits agents in that order;
  the civilian flee and prey scans read a per-step snapshot gathered the same way. On the benchmark: 31% faster
  at 50,000 agents, 35% with civilians, 23% on the geometric mean.
- **Current Native:** the attack, death and saved event arrays, `query_radius`, `query_segment` and the field
  getters fill Godot's packed arrays through one write pointer instead of a checked `set` per element.
- **Current AI:** `check` and the ground, snap and support queries are much faster on big scenes: vertical rays
  test only the meshes whose footprint holds them (a grid built once per query), `items_of` is cached, and a ray
  tests the cheap bounding box before node ancestry. Same answers; on 600 objects `ground_contact` went from
  1.2 s to about 0.1 s.

- **Current Native:** `DeterministicMath.exp` no longer left-shifts a negative integer, which is undefined
  behaviour in C++17 (UBSan caught it); the bits are the same. The atan2 quadrant sign test no longer relies on
  an implementation-defined shift, and the crowd's event structs start fully initialised.

- **Current AI:** `scene_create` with `overwrite` on a scene that is open now shows the new file, not the old
  copy still in memory.
- **Current AI:** the server starts listening only once the editor has finished its first scan and reopened
  its scenes. An agent that connected straight away could create a scene and then find the editor had swapped
  the previous one back in, so its edits landed in the wrong scene.
- **CI:** a newer push to a branch cancels that branch's run in progress (not on `main`), and commits that only
  touch `concept-art/` run nothing. The macOS and iOS builds that showed as cancelled never got a runner: four
  quick pushes queued twelve macOS jobs, and the ones that waited longest were dropped without running a step.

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
