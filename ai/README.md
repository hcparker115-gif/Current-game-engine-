# Gamewright (working name)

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
- **Small toolset.** 18 tools, with batch editing, so it fits every client.

## Tools

| Tool | What it does |
|---|---|
| `status` | Editor snapshot: version, open/edited scenes, selection, game state, log cursor |
| `scene_tree`, `node_get` | Inspect the edited scene (non-default properties, connections) |
| `api` | Look up classes, members and keywords from ClassDB, plus project `class_name`s and Godot 3→4 hints |
| `edit` | Atomic batch: `add`, `instance`, `set`, `remove`, `rename`, `move`, `attach_script`, `connect`, `disconnect`, `group` |
| `scene_create`, `scene_open`, `scene_save` | Scene files |
| `undo` | Revert the last change, but only if the AI made it |
| `script_read`, `script_edit`, `script_write`, `script_check` | sha-guarded file edits; GDScript compile-checked before saving |
| `project` | Project settings and input map (type-checked, verified) |
| `run`, `stop` | Play the game, waiting until the in-game runtime connects |
| `logs` | Cursor-based editor and game logs (errors include file:line) |
| `game` | Live game: `tree`, `get`, `set` (incl. time_scale), `input` (actions, keys, left/right clicks, drags), `wait`, `screenshot`, `perf` (frame-time percentiles + custom monitors) |

## Install

1. Copy `addons/gamewright` into your project and enable **Gamewright** in Project Settings → Plugins
   (Godot 4.5+). This also registers a `GamewrightRuntime` autoload. It does nothing unless the game is launched
   from the editor with the debugger attached, and it frees itself in exported builds.
2. In the Gamewright dock, click **Copy Claude Code setup** and run the copied command in your project folder:

```bash
claude mcp add --transport http gamewright http://127.0.0.1:7820/mcp --header "Authorization: Bearer <token>"
```

Any MCP client that speaks Streamable HTTP with a bearer header works. The token and URL are also written to
`.godot/editor/gamewright_connection.json`, which is git-ignored by default.

## Tests

`tests/run_e2e.sh` starts a headless editor on `test_project/` and runs 66 end-to-end checks over real MCP:
security, protocol, API grounding, atomic edits, undo, scripts, and a full play-test loop. The play-test loop
launches the game, checks live physics, injects a jump, reads game logs and takes a screenshot.

```bash
GODOT=/path/to/godot tests/run_e2e.sh
```

## License

MIT. Not affiliated with the Godot Foundation; "Godot" is their trademark.
