@tool
extends RefCounted
## Play-testing tools: run, stop, logs, game.

const Paths := preload("res://addons/current_ai/core/paths.gd")

var ctx


func _init(context) -> void:
	ctx = context


func tools() -> Array[Dictionary]:
	return [
		{
			"name": "run",
			"description": "Launch the game from the editor (saves scenes first, like F5). Waits until the Current AI runtime inside the game reports in, so `game` calls work immediately afterwards. Returns the log cursor from before launch — pass it to `logs` to see only this run's output.",
			"inputSchema": {"type": "object", "properties": {
				"scene": {"type": "string", "description": "'main' (default), 'current', or a res:// .tscn path"},
				"wait_ms": {"type": "integer", "description": "How long to wait for the game to come up. Default 15000"},
			}, "additionalProperties": false},
			"handler": run,
		},
		{
			"name": "stop",
			"description": "Stop the running game.",
			"inputSchema": {"type": "object", "properties": {}, "additionalProperties": false},
			"handler": stop,
		},
		{
			"name": "logs",
			"description": "Read editor and game log entries newer than `since` (a cursor). Errors carry file and line. Always returns a new cursor; pass it next time to get only new lines — output never grows unbounded.",
			"inputSchema": {"type": "object", "properties": {
				"since": {"type": "integer", "description": "Cursor from a previous call/status/run. Default 0 (everything retained)"},
				"levels": {"type": "array", "items": {"type": "string", "enum": ["error", "warning", "script_error", "shader_error", "info", "stderr"]}},
				"source": {"type": "string", "enum": ["editor", "game"]},
				"limit": {"type": "integer", "description": "Max entries (newest kept). Default 100"},
			}, "additionalProperties": false},
			"annotations": {"readOnlyHint": true},
			"handler": logs,
		},
		{
			"name": "game",
			"description": "Interact with the RUNNING game. action=tree (live node tree with positions/text), get (read live properties), set (change live properties for testing, and/or time_scale to fast-forward), call (call a method on a live node, e.g. a stats getter: `method`, `args`), watch (sample `properties` of `node`, or several `targets`, every `every_ms` for `ms`: time series plus min/max/first/last), check (evaluate `node` `property` `op` `value` now), until (wait up to `timeout_ms` for that check to pass), input (actions, keys, left/right clicks, drags, mouse moves — coordinates are window pixels), wait (physics frames and/or ms), screenshot (PNG image), perf (sample frame-time avg/p50/p95/max, process/physics time, draw calls, memory, and every Performance custom monitor the game registers, over `ms`).",
			"inputSchema": {"type": "object", "properties": {
				"action": {"type": "string", "enum": ["tree", "get", "set", "input", "wait", "screenshot", "perf", "call", "watch", "check", "until"]},
				"node": {"type": "string", "description": "get: path relative to the current scene, or /root/..."},
				"properties": {"type": "array", "items": {"type": "string"}, "description": "get: property names (sub-properties like 'velocity:x' ok)"},
				"root": {"type": "string", "description": "tree: subtree to list"},
				"max_depth": {"type": "integer"},
				"events": {"type": "array", "description": "input, run in order: {\"action\":\"jump\",\"hold_ms\":200}, {\"click\":[320,240],\"button\":\"right\"}, {\"drag\":[[x1,y1],[x2,y2]]}, {\"move\":[x,y]}, {\"key\":\"Space\",\"hold_ms\":500}",
					"items": {"type": "object", "properties": {
						"action": {"type": "string"}, "hold_ms": {"type": "integer"}, "strength": {"type": "number"},
						"click": {"type": "array", "items": {"type": "number"}}, "button": {"type": "string", "enum": ["left", "right", "middle"]},
						"shift": {"type": "boolean"},
						"drag": {"type": "array", "items": {"type": "array", "items": {"type": "number"}}},
						"move": {"type": "array", "items": {"type": "number"}}, "key": {"type": "string"}}}},
				"values": {"type": "object", "description": "set: property -> value on `node`"},
				"method": {"type": "string", "description": "call: method name on `node`"},
				"args": {"type": "array", "items": {}, "description": "call: arguments (strings like 'Vector2(1, 2)' are parsed)"},
				"targets": {"type": "array", "description": "watch: [{node, properties}] to sample several nodes", "items": {"type": "object", "properties": {"node": {"type": "string"}, "properties": {"type": "array", "items": {"type": "string"}}}}},
				"every_ms": {"type": "integer", "description": "watch: sampling interval (default 100)"},
				"property": {"type": "string", "description": "check/until: property path on `node` (e.g. 'hp', 'position:x')"},
				"op": {"type": "string", "enum": ["==", "!=", "<", "<=", ">", ">=", "contains", "exists", "missing"]},
				"value": {"description": "check/until: value to compare with"},
				"timeout_ms": {"type": "integer", "description": "until: give up after this long (default 5000)"},
				"time_scale": {"type": "number", "description": "set: game speed multiplier (e.g. 4 to fast-forward)"},
				"physics_frames": {"type": "integer"},
				"ms": {"type": "integer"},
				"max_width": {"type": "integer", "description": "screenshot: downscale to this width. Default 960"},
			}, "required": ["action"], "additionalProperties": false},
			"handler": game,
		},
	]


func run(args: Dictionary) -> Dictionary:
	if EditorInterface.is_playing_scene():
		EditorInterface.stop_playing_scene()
		await ctx.plugin.get_tree().create_timer(0.5).timeout
	var cursor: int = ctx.logs.cursor()
	var which := str(args.get("scene", "main"))
	match which:
		"main":
			var main: String = ProjectSettings.get_setting("application/run/main_scene", "")
			if main == "":
				return {"error": "no main scene set (Project Settings > Application > Run). Pass scene='current' or a path."}
			EditorInterface.play_main_scene()
		"current":
			if EditorInterface.get_edited_scene_root() == null:
				return {"error": "no scene is open"}
			EditorInterface.play_current_scene()
		_:
			var sp := Paths.sanitize(which, ["tscn", "scn"])
			if not sp.ok:
				return {"error": sp.error}
			if not ResourceLoader.exists(sp.path):
				return {"error": "scene not found: %s" % sp.path}
			EditorInterface.play_custom_scene(sp.path)
	var up: bool = await ctx.bridge.wait_for_game(ctx.plugin.get_tree(), int(args.get("wait_ms", 15000)))
	ctx.journal.record("run", which)
	var out := {"started": EditorInterface.is_playing_scene(), "runtime_connected": up, "log_cursor": cursor}
	if not up:
		var errs: Dictionary = ctx.logs.query(cursor, ["error", "script_error"], "", 20)
		out["error"] = "the game did not connect within the wait time." + (" It reported errors (see `errors`)." if not errs.entries.is_empty() else " Is the CurrentAIRuntime autoload enabled?")
		out["errors"] = errs.entries
	return out


func stop(_args: Dictionary) -> Dictionary:
	if not EditorInterface.is_playing_scene():
		return {"stopped": false, "note": "game was not running"}
	EditorInterface.stop_playing_scene()
	return {"stopped": true}


func logs(args: Dictionary) -> Dictionary:
	return ctx.logs.query(int(args.get("since", 0)), args.get("levels", []), str(args.get("source", "")), clampi(int(args.get("limit", 100)), 1, 1000))


func game(args: Dictionary) -> Dictionary:
	var action: String = args.action
	var timeout := 5000
	if action == "wait":
		timeout = int(args.get("ms", 0)) + int(args.get("physics_frames", 0)) * 50 + 5000
	elif action == "perf" or action == "watch":
		timeout = int(args.get("ms", 2000)) + 5000
	elif action == "until":
		timeout = int(args.get("timeout_ms", 5000)) + 5000
	elif action == "input":
		for e in args.get("events", []):
			timeout += int(e.get("hold_ms", 0)) if e is Dictionary else 0
	var payload := args.duplicate()
	payload.erase("action")
	var r: Dictionary = await ctx.bridge.request(ctx.plugin.get_tree(), action, payload, timeout)
	if action == "screenshot" and r.has("png_base64"):
		r["_image_png_base64"] = r.png_base64
		r.erase("png_base64")
	return r
