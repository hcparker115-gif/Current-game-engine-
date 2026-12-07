# The Current

A hopeful substitute for a game engine: AI-integrated, MIT-licensed, and built on Godot 4.5+. There's no engine
fork. It ships as an editor add-on and native GDExtension modules that you drop into a normal Godot project.

| Part | Folder | What it is |
|---|---|---|
| **Current AI** | [`ai/`](ai/) | Safe, undoable AI control of the live Godot editor over MCP. 23 tools, including experimental 3D tools to measure, check, render and roll back scenes; listens only on this machine and needs a token; every AI change is one Ctrl+Z; checks the AI's code against the running engine's real API; live playtesting with input, screenshots, logs and frame-time percentiles; scripted playtests that save as regression tests. |
| **Current Kit** | [`kit/`](kit/) | Pure-GDScript add-ons for what every game needs: **SaveFile** (versioned saves with atomic writes, a backup, corrupt-file recovery and migrations) and **behaviour trees** (shareable, deterministic, inspectable while running). |
| **Current Native** | [`native/`](native/) | Native C++ performance modules. The first is **CrowdSim**: thousands of agents with flow-field pathing, spatial hashing and batched drawing, about 90–100× faster than the same logic in GDScript. |

Game rules stay in GDScript, where the AI tooling can read and edit them. Hot loops move into Current Native,
behind small interfaces that check their inputs.

Version **0.2.0** ([changelog](CHANGELOG.md)). One version covers all three parts; [docs/stability.md](docs/stability.md)
says what it promises, and CI checks the public API against it.

## Quick start

Download `current_ai`, `current_native` and `current_kit` from a GitHub release. Each zip holds `addons/<name>/`
with Current Native's binaries for every platform, ready to unzip into a project. To use the repository
instead:

1. Copy `ai/addons/current_ai` into your project and enable **Current AI** under Project Settings → Plugins.
2. In the Current AI dock, click **Copy Claude Code setup** and run the copied command in your project folder.
3. For saves and other game-side helpers, copy `kit/addons/current_kit` into your project.
4. For the native modules, build them, then copy `native/addons/current_native` into your project:

```bash
cd native && ./bootstrap.sh && scons -j4
```

## Tests

| Suite | Command | Checks |
|---|---|---|
| Current AI end-to-end (headless editor over real MCP) | `GODOT=/path/to/godot ai/tests/run_e2e.sh` | 133 |
| Current Native unit tests | `cd native && scons tests` | 845 |
| Current Kit (SaveFile, behaviour trees) | `GODOT=/path/to/godot kit/tests/run.sh` | 109 |
| Sanitizers (ASan + UBSan, then TSan, over the native tests) | `native/tools/sanitize.sh` | memory errors, leaks, undefined behaviour, data races |
| Determinism (two battles, serial and threaded) | `cd native && scons tests` | Linux, Windows, macOS, WebAssembly with and without threads |
| Public API and versions | `GODOT=/path/to/godot tools/api_surface.py`, `tools/release.py check` | 240 API items against `api/surface.txt` |
| Binding fuzz (hostile calls to every method) | see [adding a module](docs/adding-a-module.md#4-fuzz-it) | 12,000 calls per Godot version |

| Nightly stress ([`nightly.yml`](.github/workflows/nightly.yml)) | `native/tests/stress.cpp`, `ai/tests/run_e2e.sh tests/stress.py`, 12-seed fuzz, Fracture Line soaks | id churn, stacked spawns, long threaded determinism, the editor server under load, a 15-minute bot run per level that fails on a hung wave |

All of these except the nightly stress run in CI on every push. The end-to-end suite runs on Godot 4.5.1, 4.6.2 and 4.7.1 on Linux, and on
4.7.1 on Windows and macOS. CI builds Current Native for Linux, Windows, macOS, the web (with and without threads),
Android (arm64, x86_64) and iOS (arm64).

## Docs

- [Architecture](docs/architecture.md): how the parts fit, and what each one guarantees.
- [Determinism](docs/determinism.md): the rule, what is tested, and what a module must do.
- [Adding a native module](docs/adding-a-module.md): core, binding, tests, fuzzing, docs and benchmark.
- [API reference](docs/api/): every Current Native class, generated from `native/doc_classes`.
- [API stability and versions](docs/stability.md): what is public, what each version number promises, and how to
  release.
- [Asset Library](docs/asset-library/README.md): the three entries, ready to submit.

## Proving ground

Sentinel Rise (in the `Sentinel-rise` repository, branch `godot-remake`) is being rebuilt on The Current as a
full-scale test. All 20 generated maps are identical to the original's, the native mission sim replays recorded games
from the original on all 20 maps checksum for checksum, saves are versioned, and it has a web build.

[Long Howl](demos/long-howl/) is a small game set in the Sentinel Verse, built from nothing through Current AI.
Claude wrote every script, built the scene and playtested it inside a live editor, and the playtests changed
the game's design. It runs on all three parts: CrowdSim for the crowds, a behaviour tree for its boss, and
SaveFile for the best night. Building it also found three bugs in Current AI, now fixed and tested.

![Long Howl](demos/long-howl/screenshots/howl.png)

[Room Kit](demos/room-kit/) proves the experimental 3D tools. A script has Current AI build a room with two
planted problems, find both, fix them inside one changeset, then make a bad change, catch it against the saved
report and roll it back byte for byte. Building it found two bugs in Current AI and three gaps in the new
checks. The bugs: overwriting an open scene kept its old contents, and a navigation query could read a stale
mesh. The subtlest gap: a doorway wide enough for the agent's body was still too narrow for its baked navmesh.

## History

Current AI was developed under the working name "Gamewright" and Current Native as "Forge". Both were imported
here with their full commit history.

## License

MIT. See [LICENSE](LICENSE).
