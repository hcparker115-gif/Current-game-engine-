# Godot AI/MCP add-ons: what's broken, and how we answer it

Research date: 2026-12-02. Method: cloned the 10 largest projects and read their code; read the first page of
issues for 7 of them; web search for user reports. Star counts are from GitHub search on that date.

| Project | ★ | Architecture | Notes from code |
|---|---|---|---|
| Coding-Solo/godot-mcp | 6.9k | Node server spawns `godot --headless --script` per operation | Edits `.tscn` files on disk behind the open editor's back; 0 undo/redo |
| yurineko73/Godot-MCP-Native | 0.9k | GDScript-native HTTP server | Legacy mode listens on all interfaces |
| youichi-uda/godot-mcp-pro | 0.65k | Plugin + **paid closed-source** server | 162–190 tools; needs "modes" to fit clients' 100-tool cap |
| ee0pdt/Godot-MCP | 0.6k | Node + WebSocket plugin | `TCPServer.listen(port)` binds `*` (all interfaces) + `execute_editor_script` runs arbitrary code, no auth → **published CVSS 9.6 RCE advisory** |
| tugcantopaloglu/godot-mcp | 0.55k | Node, headless CLI + injected autoload | 157 tools; 0 undo/redo; schemas without `items` |
| tomyud1/godot-mcp | 0.46k | Node + WebSocket plugin | Visualizer server binds all interfaces; users asking for a token handshake |
| IvanMurzak/Godot-MCP | 0.4k | C#/.NET + TS | Heavy (C# compile issues in consumer projects) |
| satelliteoflove/godot-mcp | 0.2k | Node + WebSocket plugin | Strong runtime tooling; 0 undo/redo |
| NPGameDev/godot-mcp-toolkit | 0.16k | GDScript plugin | Most careful of the group (bind setting, origin checks) |
| FlamxGames/godot-ai-assistant-hub | 0.3k | In-editor chat, multi-provider | Not MCP; API keys stored in the project folder |

## The biggest problems, ranked by evidence

1. **Silent false success.** Tools report success and do nothing, or store the wrong value.
   Evidence: tugcantopaloglu #13 "Several tools return success:true while silently doing nothing", #12 "schemas advertise
   actions the handler doesn't implement"; IvanMurzak #370 "resource-modify reports success while silently dropping a
   type-mismatched value", #292 "parameters silently deserialize to Nil", #310; satelliteoflove #363 "an array for a
   Color becomes black with no error", #383.
2. **Security.** Two projects have public RCE reports (ee0pdt #35: unauthenticated RCE, CVSS 9.6; Coding-Solo #64: RCE via
   unsanitized `projectPath`; tugcantopaloglu #9: autoload injection via `projectPath`). Default Godot `TCPServer.listen(port)`
   binds every interface, and most servers have no auth. Users are asking for tokens (tomyud1 #68, satelliteoflove #404).
3. **Editor desync and corruption.** Servers that write `.tscn`/`.gd` files directly while the editor holds its own copy
   cause edits that silently revert, plus UID breakage. That's 3 of the 10 have no undo integration at all, so AI changes
   can't be Ctrl+Z'd.
4. **Connection and setup fragility.** This is the most common complaint category: Node sidecars, stdout pollution breaking
   JSON-RPC (Coding-Solo #24, ee0pdt #21), orphan/zombie servers (tomyud1 #66, #36), port conflicts.
5. **Tool bloat.** 150–190 tools blow past client limits (godot-mcp-pro ships "modes" to stay under a 100-tool cap) and
   waste context. Schemas declaring arrays without `items` get rejected by VS Code Copilot (tugcantopaloglu #31,
   tomyud1 #44).
6. **Hallucinated Godot 3 APIs.** These are the #1 source of broken GDScript per several projects (`KinematicBody2D`,
   `move_and_slide(velocity)`, `yield`).
7. **Unbounded logs.** `get_debug_output returns entire accumulated output every call — can stall the MCP connection`
   (tugcantopaloglu #25). Users also want game-side output, not just editor output (IvanMurzak #293).
8. **Overwriting human work.** One user asked for "Read the code before editing/rewriting it" (tomyud1 #55).

## How this build answers each one

| Problem | Our design | Verified by test |
|---|---|---|
| Silent success | Every `edit` validates all ops first, applies, then **reads every value back**; a mismatch is reported as an error. Strict value parsing: bad colors and vectors are rejected with an example, never coerced. | `invalid batch -> NOTHING applied`, `values verified`, `duplicate name rejected (no silent rename)` |
| Security | Binds `127.0.0.1` only; 256-bit bearer token kept in `.godot/` (git-ignored); Host check blocks DNS rebinding; any browser `Origin` refused; `res://`-only path sandbox; **no arbitrary-code tool** | 401/403 tests, LAN-unreachable test, traversal tests |
| Desync/corruption | All scene changes go through `EditorUndoRedoManager` as one "AI: …" step. Script writes update the editor's in-memory copy, and refuse if the developer has unsaved changes. | `undo reverts AI action`, saved `.tscn` contents checked |
| Setup fragility | No sidecar: the MCP server runs inside the editor (pure GDScript, Streamable HTTP). One "Copy Claude Code setup" button. | protocol tests |
| Tool bloat | **17 composable tools**; `edit` takes a batch of 10 op types. All schemas strict (`items` everywhere, unknown args rejected). | schema test |
| Hallucinated APIs | `api` tool reads **ClassDB of the running engine** (always version-exact) plus a Godot 3→4 rename map; `edit` and `script_*` give "did you mean" errors. Broken GDScript is refused **before** hitting disk, with line numbers. | api + compile tests |
| Unbounded logs | Cursor-based ring buffer: `logs(since=cursor)` returns only new entries. Game output is streamed over Godot's debugger channel. | `cursor returns only new lines`, `game print() reaches logs` |
| Overwriting work | Optimistic concurrency: replacing a file needs the sha256 from `script_read`; a stale sha is refused. | `stale sha refused` |
| Undo safety | `undo` only reverts actions labelled "AI: …"; it refuses to undo the developer's own work. | `undo` test |

## Gaps that remain (honest list)

- C# scripts can be written but not compile-checked; the tools say so in every result (`compile_checked: false`).
- No animation, TileMap, shader-graph or import-settings tools yet (a few of the 150-tool servers have these).
- Screenshots work, but there is no visual diffing yet.
- Tested in CI on Godot 4.5.1, 4.6.2 and 4.7.1 (Linux) and 4.7.1 on Windows and macOS. The `Logger` API needs Godot 4.5+.
- Renamed from the working name "Current AI" (which collided with a board-game publisher) to The Current.
