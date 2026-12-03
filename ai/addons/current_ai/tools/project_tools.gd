@tool
extends RefCounted
## Project-level configuration: settings (main scene, window, physics...) and the input map.
## Every write is type-checked against the existing setting and read back.

const Values := preload("res://addons/current_ai/core/values.gd")
const SU := preload("res://addons/current_ai/core/scene_util.gd")

const MOUSE := {"left": MOUSE_BUTTON_LEFT, "right": MOUSE_BUTTON_RIGHT, "middle": MOUSE_BUTTON_MIDDLE,
	"wheel_up": MOUSE_BUTTON_WHEEL_UP, "wheel_down": MOUSE_BUTTON_WHEEL_DOWN}

var ctx


func _init(context) -> void:
	ctx = context


func tools() -> Array[Dictionary]:
	return [
		{
			"name": "project",
			"description": "Read or change project settings and input actions. action=get {keys}; action=set {settings: {\"application/run/main_scene\": \"res://main.tscn\", \"display/window/size/viewport_width\": 1280}}; action=inputs (list actions); action=set_inputs {inputs: {\"build_wall\": [\"1\"], \"select\": [\"mouse:left\"], \"pan_left\": [\"A\", \"Left\"]}} — replaces each named action's bindings. Saved to project.godot and verified.",
			"inputSchema": {"type": "object", "properties": {
				"action": {"type": "string", "enum": ["get", "set", "inputs", "set_inputs"]},
				"keys": {"type": "array", "items": {"type": "string"}},
				"settings": {"type": "object"},
				"inputs": {"type": "object", "description": "action name -> array of bindings: key names (\"Space\", \"W\", \"Escape\", \"Shift+S\") or \"mouse:left|right|middle|wheel_up|wheel_down\""},
			}, "required": ["action"], "additionalProperties": false},
			"handler": project,
		},
	]


func project(args: Dictionary) -> Dictionary:
	match args.action:
		"get":
			var out := {}
			for k in args.get("keys", []):
				out[k] = Values.to_json(ProjectSettings.get_setting(k)) if ProjectSettings.has_setting(k) else "<not set>"
			return {"settings": out}
		"set":
			return _apply_settings(args.get("settings", {}))
		"inputs":
			var acts := {}
			for p in ProjectSettings.get_property_list():
				var n: String = p.name
				if n.begins_with("input/") and not n.begins_with("input/ui_"):
					var v: Dictionary = ProjectSettings.get_setting(n)
					acts[n.substr(6)] = v.get("events", []).map(_describe_event)
			return {"actions": acts}
		"set_inputs":
			return _set_inputs(args.get("inputs", {}))
	return {"error": "unknown action"}


func _apply_settings(settings: Dictionary) -> Dictionary:
	if settings.is_empty():
		return {"error": "settings is empty"}
	var planned := {}
	for k in settings:
		if k.begins_with("input/") or k.begins_with("autoload/") or k.begins_with("editor_plugins/"):
			return {"error": "'%s' is managed elsewhere (use set_inputs for input; autoloads/plugins are off-limits). Nothing was changed." % k}
		if not ProjectSettings.has_setting(k):
			var names := []
			for p in ProjectSettings.get_property_list():
				names.append(p.name)
			var guess := SU.closest(k, names)
			return {"error": "unknown setting '%s'%s. Nothing was changed." % [k, (". Did you mean '%s'?" % guess) if guess != "" else ""]}
		var cur: Variant = ProjectSettings.get_setting(k)
		var r := Values.from_json(settings[k], typeof(cur)) if cur != null else {"ok": true, "value": settings[k]}
		if k == "application/run/main_scene" and r.ok and not ResourceLoader.exists(str(r.value)):
			return {"error": "main scene %s does not exist. Nothing was changed." % r.value}
		if not r.ok:
			return {"error": "%s: %s. Nothing was changed." % [k, r.error]}
		planned[k] = r.value
	var cerr: String = ctx.checkpoint("res://project.godot")
	if cerr != "":
		return {"error": cerr + ". Nothing was changed."}
	_remember(planned.keys().map(func(k): return str(k)), "settings " + ", ".join(planned.keys()))
	for k in planned:
		ProjectSettings.set_setting(k, planned[k])
	var e := ProjectSettings.save()
	if e != OK:
		return {"error": "could not save project.godot: %s" % error_string(e)}
	var bad := []
	for k in planned:
		if not Values.same(ProjectSettings.get_setting(k), planned[k]):
			bad.append(k)
	ctx.journal.record("project", "set " + ", ".join(planned.keys()))
	var out := {"set": planned.keys().map(func(k): return {k: Values.to_json(planned[k])})}
	if not bad.is_empty():
		out["error"] = "did not stick: %s" % bad
	if planned.keys().any(func(k): return k.begins_with("display/") or k.begins_with("rendering/")):
		out["note"] = "display/rendering settings apply the next time the game is run"
	return out


func _set_inputs(inputs: Dictionary) -> Dictionary:
	if inputs.is_empty():
		return {"error": "inputs is empty"}
	var planned := {}
	for action in inputs:
		if not (inputs[action] is Array) or inputs[action].is_empty():
			return {"error": "'%s': give an array of bindings like [\"Space\"]. Nothing was changed." % action}
		if String(action).begins_with("ui_"):
			return {"error": "built-in ui_* actions are not editable here. Nothing was changed."}
		var events := []
		for b in inputs[action]:
			var ev: Variant = _parse_binding(str(b))
			if ev is String:
				return {"error": "'%s': %s. Nothing was changed." % [action, ev]}
			events.append(ev)
		planned[action] = events
	var cerr: String = ctx.checkpoint("res://project.godot")
	if cerr != "":
		return {"error": cerr + ". Nothing was changed."}
	_remember(planned.keys().map(func(a): return "input/" + str(a)), "input map " + ", ".join(planned.keys()))
	for action in planned:
		ProjectSettings.set_setting("input/" + action, {"deadzone": 0.2, "events": planned[action]})
	var e := ProjectSettings.save()
	if e != OK:
		return {"error": "could not save project.godot: %s" % error_string(e)}
	ctx.journal.record("project", "input map: " + ", ".join(planned.keys()))
	var out := {}
	for a in planned:
		out[a] = planned[a].map(_describe_event)
	return {"actions": out, "note": "applies the next time the game is run"}


func _parse_binding(b: String) -> Variant:
	if b.begins_with("mouse:"):
		var m := b.substr(6).to_lower()
		if not MOUSE.has(m):
			return "unknown mouse button '%s' (use %s)" % [m, ", ".join(MOUSE.keys())]
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE[m]
		return mb
	var code := OS.find_keycode_from_string(b)
	if code == KEY_NONE:
		return "unknown key '%s' (examples: A, Space, Escape, Shift+S, F1, Up)" % b
	var k := InputEventKey.new()
	k.keycode = code & KEY_CODE_MASK
	k.shift_pressed = bool(code & KEY_MASK_SHIFT)
	k.ctrl_pressed = bool(code & KEY_MASK_CTRL)
	k.alt_pressed = bool(code & KEY_MASK_ALT)
	return k


static func _describe_event(ev: Variant) -> String:
	if ev is InputEventKey:
		return OS.get_keycode_string(ev.get_keycode_with_modifiers() if ev.keycode != KEY_NONE else ev.get_physical_keycode_with_modifiers())
	if ev is InputEventMouseButton:
		for k in MOUSE:
			if MOUSE[k] == ev.button_index:
				return "mouse:" + k
	return str(ev)


## In an open changeset, remember these settings' current values so a rollback can
## put them back in memory (the file itself is restored from its checkpoint).
func _remember(keys: Array, what: String) -> void:
	if ctx.changeset == null:
		return
	var old := {}
	for k in keys:
		old[k] = ProjectSettings.get_setting(k) if ProjectSettings.has_setting(k) else null
	ctx.changeset.add_revert(what, func():
		for k in old:
			ProjectSettings.set_setting(k, old[k])
		ProjectSettings.save())
