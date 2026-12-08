# Current AI

Safe, undoable AI control of the Godot 4 editor over [MCP](https://modelcontextprotocol.io).
It's a drop-in editor plugin written in pure GDScript: no Node.js, no sidecar process, and no engine fork.

**Why another Godot MCP?** The existing ones share a few problems: tools that report success while doing
nothing, unauthenticated servers open to the LAN (one has a published CVSS 9.6 RCE advisory), edits made behind
the editor's back that silently revert, and 150+ tool lists that overflow clients. This one is built around those
failures. See [docs/competitive-analysis.md](docs/competitive-analysis.md).

## Principles

- **Nothing silent.** Every edit is validated up front, applied atomically, and read back. If a value didn't stick,
  you get an error.
- **Every AI change is one Ctrl+Z.** Scene edits go through the editor's own undo history, labelled `AI: …`.
- **Locked down by default.** Loopback only, a bearer token, no browser origins, `res://` paths only, and no
  "run arbitrary code" tool.
- **Grounded in your engine version.** The `api` tool reads the live ClassDB, so the AI checks real APIs instead of
  guessing Godot 3 names.
- **Small toolset.** 23 tools (4 of them experimental), with batch editing, so it fits every client.

## Tools

| Tool | What it does |
|---|---|
| `status` | Editor snapshot: version, open/edited scenes, selection, game state, log cursor |
| `scene_tree`, `node_get` | Inspect the edited scene (non-default properties, connections). `format: "outline"` gives an indented text tree that writes identical siblings once (`Crate{0..39} (StaticBody3D) x40`) |
| `api` | Look up classes, members and keywords from ClassDB, plus project `class_name`s and Godot 3→4 hints |
| `edit` | Atomic batch: `add`, `instance`, `set`, `remove`, `rename`, `move`, `attach_script`, `connect`, `disconnect`, `group` |
| `scene_create`, `scene_open`, `scene_save` | Scene files |
| `undo` | Revert the last change, but only if the AI made it |
| `script_read`, `script_edit`, `script_write`, `script_check` | sha-guarded file edits; GDScript compile-checked before saving |
| `project` | Project settings and input map (type-checked, verified) |
| `run`, `stop` | Play the game, waiting until the in-game runtime connects |
| `logs` | Cursor-based editor and game logs (errors include file:line) |
| `game` | Live game: `tree`, `get`, `set` (incl. time_scale), `input` (actions, keys, left/right clicks, drags), `wait`, `screenshot`, `perf` (frame-time percentiles + custom monitors), `call` (a method on a live node), `watch` (properties sampled over time), `check` and `until` (conditions, now or within a timeout) |
| `playtest` | A whole scripted play session in one call: launch, steps (input, waits, calls, checks, watches, screenshots, perf budgets), one pass/fail report with every error the game logged. Save a scenario with `save_as` and re-run it with `file`, so a playtest becomes a regression test |

**Experimental (Phase II, 3D).** These can change in any release; see [docs/stability.md](../docs/stability.md#experimental) and [docs/phase2/m1.md](../docs/phase2/m1.md).

| Tool | What it does |
|---|---|
| `spatial` | Measure and query the edited 3D scene in metres: `inspect`, `measure`, `ground` (resting / floating / buried), `overlap`, `raycast` (meshes or physics), `clearance` (would an agent-sized box fit), `reach` (can an agent walk from A to B on the baked navigation mesh), `visible` (how much of a node a camera sees). Every answer says which geometry it used |
| `edit` 3D ops | `snap` onto the surface below, `align`, `distribute`, `frame` a camera on a node, `bake_navigation`; and `dry_run` on any edit |
| `check` | Scene checks with an evidence class on every finding: objects floating or sunk, surfaces cutting through each other, bad scale on bodies, implausible sizes, missing meshes and materials, triangle budgets, doorways too tight for the agent (by collider and by baked navmesh), colliders that don't match the mesh. Tuned by a JSON profile; `save_as` and `baseline` turn a report into a regression test |
| `changeset` | Group many calls into one change: every write is checkpointed first, and `rollback` restores files byte for byte, undoes the AI's scene edits and settings, and deletes what it created. Refuses if the developer edited a touched scene in between |
| `view` | Render the edited scene, unsaved changes included, from named views or a scene camera, `lit`, `clay` or `silhouette`, with luminance and coverage for each picture. Runs in a separate Godot process, so it works with a headless editor |

## Install

1. Copy `addons/current_ai` into your project and enable **Current AI** in Project Settings → Plugins
   (Godot 4.5+). This also registers a `CurrentAIRuntime` autoload. It does nothing unless the game is launched
   from the editor with the debugger attached, and it frees itself in exported builds.
2. In the Current AI dock, click **Copy Claude Code setup** and run the copied command in your project folder:

```bash
claude mcp add --transport http the-current http://127.0.0.1:7820/mcp --header "Authorization: Bearer <token>"
```

Any MCP client that speaks Streamable HTTP with a bearer header works. The token and URL are also written to
`.godot/editor/current_ai_connection.json`, which is git-ignored by default.

## C#

C# files can be read and written, but Current AI does not compile-check them. Write results say
`"compile_checked": false` with a note, and `script_check` refuses `.cs` files. Build with the Godot .NET editor or
`dotnet build` to find C# errors. GDScript is checked before anything is saved.

## Tests

`tests/run_e2e.sh` starts a headless editor on a scratch copy of `test_project/` and runs 159 end-to-end checks over real MCP:
security, protocol, API grounding, atomic edits, undo, scripts, and a full play-test loop. The play-test loop
launches the game, checks live physics, injects a jump, reads game logs, takes a screenshot, calls and watches live
nodes, and runs scripted playtests that pass, fail, save and re-run.

`tests/usage.py` measures how much text an agent reads: it builds a level of 121 nodes and a 240-line script,
then makes the calls an agent typically makes and reports the bytes and estimated tokens of each reply
(`GODOT=... tests/run_e2e.sh tests/usage.py`; `USAGE_JSON` saves a run, `USAGE_BASE` compares with one,
`USAGE_DUMP` writes each reply to a folder). On that level a typical session reads about 12,800 tokens, down
from 24,600: `scene_tree` with `format: "outline"` is 93% smaller than the JSON tree, and `check` replies
82-88% smaller.

## Playtests

A playtest is a list of steps, run in one call:

```json
{"scene": "main", "steps": [
  {"label": "settle", "wait": {"ms": 800}},
  {"label": "jump", "input": [{"action": "jump", "hold_ms": 50}]},
  {"label": "rises", "until": {"node": "Player", "property": "position:y", "op": "<", "value": 180, "timeout_ms": 2000}},
  {"label": "frame budget", "perf": {"ms": 1000, "max_p95_ms": 20}},
  {"screenshot": {}}
]}
```

The report says which step failed and why, and lists every error and warning the game logged during the run (an
error fails the playtest unless `fail_on_errors` is false). Save a scenario with `save_as: "res://tests/playtests/jump.json"`;
`playtest` with `file` re-runs it, so a playtest an assistant wrote once becomes a regression test.

```bash
GODOT=/path/to/godot tests/run_e2e.sh
```

## License

MIT. Not affiliated with the Godot Foundation; "Godot" is their trademark.
