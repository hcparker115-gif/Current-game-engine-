# Publishing to the Godot Asset Library

Each part of The Current is its own Asset Library entry. The entries point at the zips a GitHub release publishes
(see [stability.md](../stability.md#making-a-release)). Each zip holds `addons/<name>/` and nothing else, so
Godot's installer puts the files straight into `res://addons/`. It leaves an `addons/` root in place rather than
stripping it.

**Before submitting:** the Asset Library fetches the download, the icon and the browse page anonymously, so the
repository (or a public mirror holding the releases) must be **public**. While it is private, every entry below
fails review.

Submit at <https://godotengine.org/asset-library/asset/submit> with an account there. For each new version, edit
the entry: change the version string and the download URL, and moderators review it again.

| Field | Current AI | Current Native | Current Kit |
|---|---|---|---|
| Asset name | Current AI | Current Native | Current Kit |
| Category | Tools | Scripts | Scripts |
| Godot version | 4.5 | 4.5 | 4.5 |
| Version string | from `VERSION` | from `VERSION` | from `VERSION` |
| Repository host | Custom | Custom | Custom |
| Repository URL | https://github.com/hcparker115-gif/current-game-engine- | https://github.com/hcparker115-gif/current-game-engine- | https://github.com/hcparker115-gif/current-game-engine- |
| Issues URL | https://github.com/hcparker115-gif/current-game-engine-/issues | https://github.com/hcparker115-gif/current-game-engine-/issues | https://github.com/hcparker115-gif/current-game-engine-/issues |
| Download URL | `https://github.com/hcparker115-gif/current-game-engine-/releases/download/v<version>/current_ai-<version>.zip` | `…/current_native-<version>.zip` | `…/current_kit-<version>.zip` |
| Icon URL | `https://github.com/hcparker115-gif/current-game-engine-/raw/main/docs/asset-library/current_ai.png` | `…/current_native.png` | `…/current_kit.png` |
| Licence | MIT | MIT | MIT |

Icons are 256×256 PNGs rendered from the SVGs beside them.

## Descriptions

**Current AI.** Lets an AI assistant work in the Godot editor over MCP (Model Context Protocol), safely:

- localhost only, with a token;
- every change undoable with Ctrl+Z;
- GDScript checked before it is saved.

It reads the scene tree and Godot's own API, makes atomic edits, runs the game, and drives it with scripted
playtests, live inspection and frame-time measurements.

**Current Native.** A GDExtension for crowds of tens of thousands of agents:

- `CrowdSim`: flow-field pathing, separation, attacks, wall-breaking, and a civilian role that flees to
  shelters. It draws in three draw calls and runs threaded.
- `FlowField` for grid pathing.
- `DeterministicMath`.

Results are tested bit-identical on Windows, macOS, Linux and the web, with or without threads, so lockstep
multiplayer and replays work. It ships binaries for those platforms plus Android and iOS.

**Current Kit.** Pure GDScript:

- `SaveFile`: versioned saves with migrations, backups and recovery from corrupt files.
- A behaviour-tree runtime (`BT` builder, `BTPlayer` node, 14 node types) with fixed-rate ticking and debug
  tracing.
