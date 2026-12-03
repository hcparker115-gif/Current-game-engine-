extends Node
## Game side of the bridge, registered as the "CurrentAIRuntime" autoload.
## It does NOTHING unless the game was launched from the editor with the
## debugger attached — in exported games it frees itself on the first frame.

var _logger: _GameLogger
var _held: Array[Dictionary] = []  # actions to release later


func _ready() -> void:
	if not EngineDebugger.is_active() or OS.has_feature("template"):
		queue_free()
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	EngineDebugger.register_message_capture("current_ai", _on_message)
	_logger = _GameLogger.new()
	OS.add_logger(_logger)
	EngineDebugger.send_message("current_ai:hello", [Engine.get_version_info().string])


func _exit_tree() -> void:
	if _logger:
		OS.remove_logger(_logger)
		EngineDebugger.unregister_message_capture("current_ai")


func _process(_delta: float) -> void:
	if _logger:
		var batch := _logger.drain()
		if not batch.is_empty():
			EngineDebugger.send_message("current_ai:log", batch)
	var now := Time.get_ticks_msec()
	for h in _held.duplicate():
		if now >= h.release_at:
			Input.action_release(h.action)
			_held.erase(h)


func _on_message(message: String, data: Array) -> bool:
	if message != "request":
		return false
	var id: int = data[0]
	var action: String = data[1]
	var args: Dictionary = data[2]
	_handle.call_deferred(id, action, args)
	return true


func _handle(id: int, action: String, args: Dictionary) -> void:
	var result: Dictionary
	match action:
		"tree": result = _tree(args)
		"get": result = _get_props(args)
		"input": result = await _send_input(args)
		"set": result = _set_props(args)
		"perf": result = await _perf(args)
		"screenshot": result = await _screenshot(args)
		"wait": result = await _wait(args)
		"call": result = _call(args)
		"watch": result = await _watch(args)
		"check": result = _check(args)
		"until": result = await _until(args)
		_: result = {"error": "unknown action '%s'" % action}
	EngineDebugger.send_message("current_ai:reply", [id, result])


func _scene_root() -> Node:
	return get_tree().current_scene if get_tree().current_scene else get_tree().root


func _find(path: String) -> Node:
	if path == "" or path == ".":
		return _scene_root()
	if path.begins_with("/root"):
		return get_node_or_null(path)
	return _scene_root().get_node_or_null(path)


func _tree(args: Dictionary) -> Dictionary:
	var start := _find(str(args.get("root", ".")))
	if start == null:
		return {"error": "node '%s' not found in the running game" % args.get("root")}
	var max_depth := int(args.get("max_depth", 6))
	return {"current_scene": get_tree().current_scene.scene_file_path if get_tree().current_scene else null,
		"fps": Engine.get_frames_per_second(), "tree": _walk(start, 0, max_depth)}


func _walk(n: Node, depth: int, max_depth: int) -> Dictionary:
	var d := {"name": String(n.name), "type": n.get_class()}
	if n is Node2D:
		d["global_position"] = var_to_str(n.global_position)
	elif n is Node3D:
		d["global_position"] = var_to_str(n.global_position)
	elif n is Control:
		d["rect"] = var_to_str(n.get_global_rect())
		if n is Button or n is Label:
			d["text"] = n.text
	if n is CanvasItem and not n.is_visible_in_tree():
		d["visible"] = false
	if n.get_child_count() > 0:
		if depth >= max_depth:
			d["children_omitted"] = n.get_child_count()
		else:
			d["children"] = n.get_children().slice(0, 100).map(func(c): return _walk(c, depth + 1, max_depth))
	return d


func _get_props(args: Dictionary) -> Dictionary:
	var n := _find(str(args.get("node", ".")))
	if n == null:
		return {"error": "node '%s' not found in the running game" % args.get("node")}
	var out := {}
	for p in args.get("properties", []):
		var r := _read_path(n, str(p))
		if r.has("error"):
			return {"error": "%s: %s" % [p, r.error], "node": str(n.get_path()), "values": out}
		out[p] = r.value
	return {"node": str(n.get_path()), "type": n.get_class(), "values": out}


## Strictly walk "prop:sub:sub". Arrays/dicts support ":size" and integer indices.
func _read_path(n: Object, path: String) -> Dictionary:
	var parts := path.split(":")
	var cur: Variant = n
	for i in parts.size():
		var key := parts[i]
		if cur is Object:
			var names := (cur as Object).get_property_list().map(func(q): return q.name)
			if not names.has(key):
				if (cur as Object).has_method(key):
					return {"error": "'%s' is a method, not a property" % key}
				return {"error": "no property '%s' on %s" % [key, (cur as Object).get_class()]}
			cur = (cur as Object).get(key)
		elif cur is Array:
			if key == "size":
				cur = (cur as Array).size()
			elif key.is_valid_int() and int(key) < (cur as Array).size():
				cur = cur[int(key)]
			else:
				return {"error": "arrays support ':size' or an index (got '%s')" % key}
		elif cur is Dictionary:
			if key == "size":
				cur = (cur as Dictionary).size()
			elif (cur as Dictionary).has(key):
				cur = cur[key]
			else:
				return {"error": "dictionary has no key '%s'" % key}
		elif typeof(cur) in [TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_VECTOR3, TYPE_VECTOR3I, TYPE_VECTOR4, TYPE_COLOR] and key in ["x", "y", "z", "w", "r", "g", "b", "a"]:
			cur = cur[key]
		else:
			return {"error": "can't read '%s' of a %s" % [key, type_string(typeof(cur))]}
	return {"value": _jsonable(cur)}


func _jsonable(v: Variant) -> Variant:
	match typeof(v):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING:
			return v
		TYPE_ARRAY:
			return "<Array size=%d>" % v.size() if v.size() > 20 else v.map(_jsonable)
		TYPE_DICTIONARY:
			return "<Dictionary size=%d>" % v.size() if v.size() > 20 else var_to_str(v)
		TYPE_OBJECT:
			return "<%s>" % v.get_class() if v else null
		TYPE_CALLABLE:
			return "<Callable>"
	return var_to_str(v)


func _send_input(args: Dictionary) -> Dictionary:
	var done := []
	for e in args.get("events", []):
		if e.has("action"):
			var a := str(e.action)
			if not InputMap.has_action(a):
				return {"error": "input action '%s' is not defined. Defined: %s" % [a, InputMap.get_actions().filter(func(x): return not String(x).begins_with("ui_"))], "done": done}
			Input.action_press(a, float(e.get("strength", 1.0)))
			_held.append({"action": a, "release_at": Time.get_ticks_msec() + int(e.get("hold_ms", 100))})
			done.append("pressed %s for %d ms" % [a, int(e.get("hold_ms", 100))])
		elif e.has("click"):
			var pos := Vector2(e.click[0], e.click[1])
			var btn: int = {"left": MOUSE_BUTTON_LEFT, "right": MOUSE_BUTTON_RIGHT, "middle": MOUSE_BUTTON_MIDDLE}.get(str(e.get("button", "left")), MOUSE_BUTTON_LEFT)
			_mouse_move(pos)
			await get_tree().process_frame
			_mouse_button(pos, btn, true, e.get("shift", false))
			await get_tree().process_frame
			_mouse_button(pos, btn, false, e.get("shift", false))
			await get_tree().process_frame
			done.append("%s-clicked %s" % [e.get("button", "left"), pos])
		elif e.has("drag"):
			var a2 := Vector2(e.drag[0][0], e.drag[0][1])
			var b2 := Vector2(e.drag[1][0], e.drag[1][1])
			_mouse_move(a2)
			await get_tree().process_frame
			_mouse_button(a2, MOUSE_BUTTON_LEFT, true, false)
			var steps := 6
			for i in range(1, steps + 1):
				await get_tree().process_frame
				_mouse_move(a2.lerp(b2, float(i) / steps), MOUSE_BUTTON_MASK_LEFT)
			await get_tree().process_frame
			_mouse_button(b2, MOUSE_BUTTON_LEFT, false, false)
			await get_tree().process_frame
			done.append("dragged %s -> %s" % [a2, b2])
		elif e.has("move"):
			_mouse_move(Vector2(e.move[0], e.move[1]))
			await get_tree().process_frame
			done.append("moved mouse to %s" % [e.move])
		elif e.has("key"):
			var code := OS.find_keycode_from_string(str(e.key))
			if code == KEY_NONE:
				return {"error": "unknown key '%s'" % e.key, "done": done}
			var hold := int(e.get("hold_ms", 0))
			_key(code, true)
			if hold > 0:
				await get_tree().create_timer(hold / 1000.0, true, false, true).timeout
			else:
				await get_tree().process_frame
			_key(code, false)
			await get_tree().process_frame
			done.append("key %s%s" % [e.key, (" held %d ms" % hold) if hold > 0 else ""])
	return {"done": done}


func _mouse_move(pos: Vector2, mask: int = 0) -> void:
	get_viewport().warp_mouse(pos)
	var m := InputEventMouseMotion.new()
	m.position = pos
	m.global_position = pos
	m.button_mask = mask
	Input.parse_input_event(m)


func _mouse_button(pos: Vector2, btn: int, pressed: bool, shift: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = btn
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	ev.shift_pressed = shift
	Input.parse_input_event(ev)


func _key(code: int, pressed: bool) -> void:
	var k := InputEventKey.new()
	k.keycode = code & KEY_CODE_MASK
	k.physical_keycode = code & KEY_CODE_MASK
	k.shift_pressed = bool(code & KEY_MASK_SHIFT)
	k.pressed = pressed
	Input.parse_input_event(k)


func _set_props(args: Dictionary) -> Dictionary:
	if args.has("time_scale"):
		Engine.time_scale = clampf(float(args.time_scale), 0.0, 16.0)
	var out := {"time_scale": Engine.time_scale}
	if args.has("node"):
		var n := _find(str(args.node))
		if n == null:
			return {"error": "node '%s' not found in the running game" % args.node}
		var applied := {}
		for p in args.get("values", {}):
			var cur: Variant = n.get_indexed(NodePath(p))
			var v: Variant = args.values[p]
			if v is String and typeof(cur) not in [TYPE_STRING, TYPE_STRING_NAME, TYPE_NIL]:
				var parsed: Variant = str_to_var(v)
				if parsed != null:
					v = parsed
			if cur != null and typeof(cur) != typeof(v):
				v = type_convert(v, typeof(cur))
			n.set_indexed(NodePath(p), v)
			var back: Variant = n.get_indexed(NodePath(p))
			applied[p] = var_to_str(back)
			if back != v:
				return {"error": "%s did not accept %s (holds %s)" % [p, var_to_str(v), var_to_str(back)], "applied": applied}
		out["applied"] = applied
	return out


## Call a method on a live node, e.g. a debug or stats getter. Strings that
## look like Godot values ("Vector2(1, 2)") are converted, as in `set`.
func _call(args: Dictionary) -> Dictionary:
	var n := _find(str(args.get("node", ".")))
	if n == null:
		return {"error": "node '%s' not found in the running game" % args.get("node")}
	var method := str(args.get("method", ""))
	if method == "":
		return {"error": "call needs `method`"}
	if not n.has_method(method):
		var own: Array = []
		if n.get_script():
			own = (n.get_script() as Script).get_script_method_list().map(func(m): return m.name).filter(func(m): return not m.begins_with("_"))
		return {"error": "%s has no method '%s'" % [n.get_class(), method], "script_methods": own.slice(0, 40)}
	if method in ["free", "queue_free"] and n == _scene_root():
		return {"error": "refusing to free the scene root; use `stop` to end the game"}
	var call_args: Array = []
	for a in args.get("args", []):
		if a is String:
			var parsed: Variant = str_to_var(a)
			call_args.append(parsed if parsed != null else a)
		else:
			call_args.append(a)
	var want := n.get_method_argument_count(method)
	if call_args.size() > want:
		return {"error": "%s takes at most %d argument(s), got %d" % [method, want, call_args.size()]}
	var ret: Variant = n.callv(method, call_args)
	return {"node": str(n.get_path()), "method": method, "result": _jsonable(ret)}


## Sample properties every `every_ms` for `ms`, as time series. Numbers also
## get min, max, first and last, so a trend is visible at a glance.
func _watch(args: Dictionary) -> Dictionary:
	var targets: Array = args.get("targets", [])
	if targets.is_empty() and args.has("properties"):
		targets = [{"node": args.get("node", "."), "properties": args.properties}]
	if targets.is_empty():
		return {"error": "watch needs `properties` (with `node`) or `targets`: [{node, properties}]"}
	var ms := clampi(int(args.get("ms", 1000)), 0, 60000)
	var every := clampi(int(args.get("every_ms", 100)), 16, 10000)
	var series := {}
	var keys: Array = []
	for t in targets:
		for p in t.get("properties", []):
			var key := "%s:%s" % [t.get("node", "."), p]
			keys.append([str(t.get("node", ".")), str(p), key])
			series[key] = []
	var times: Array = []
	var start := Time.get_ticks_msec()
	while true:
		times.append(Time.get_ticks_msec() - start)
		for k in keys:
			var n := _find(k[0])
			if n == null:
				series[k[2]].append(null)
				continue
			var r := _read_path(n, k[1])
			if r.has("error"):
				return {"error": "%s: %s" % [k[2], r.error]}
			series[k[2]].append(r.value)
		if Time.get_ticks_msec() - start + every > ms or times.size() >= 600:
			break
		await get_tree().create_timer(every / 1000.0, true, false, true).timeout
	var summary := {}
	for key in series:
		var nums: Array = series[key].filter(func(v): return v is int or v is float)
		if nums.size() == series[key].size() and not nums.is_empty():
			summary[key] = {"first": nums[0], "last": nums[-1], "min": nums.min(), "max": nums.max()}
	return {"samples": times.size(), "t_ms": times, "values": series, "summary": summary}


const _OPS := ["==", "!=", "<", "<=", ">", ">=", "contains", "exists", "missing"]

## Evaluate {node, property, op, value} now.
func _check(args: Dictionary) -> Dictionary:
	var op := str(args.get("op", "=="))
	if op not in _OPS:
		return {"error": "op must be one of %s" % ", ".join(_OPS)}
	var n := _find(str(args.get("node", ".")))
	if op == "exists" or op == "missing":
		return {"ok": (n != null) == (op == "exists"), "actual": n != null}
	if n == null:
		return {"ok": false, "actual": null, "reason": "node '%s' not found" % args.get("node")}
	var r := _read_path(n, str(args.get("property", "")))
	if r.has("error"):
		return {"error": "%s: %s" % [args.get("property"), r.error]}
	return {"ok": _compare(r.value, op, args.get("value")), "actual": r.value}


## Wait (up to timeout_ms, in game time unaffected by time_scale) until a check passes.
func _until(args: Dictionary) -> Dictionary:
	var timeout := clampi(int(args.get("timeout_ms", 5000)), 0, 120000)
	var start := Time.get_ticks_msec()
	var last := {}
	while true:
		last = _check(args)
		if last.has("error") or last.ok:
			break
		if Time.get_ticks_msec() - start >= timeout:
			break
		await get_tree().process_frame
	last["waited_ms"] = Time.get_ticks_msec() - start
	return last


static func _compare(actual: Variant, op: String, expected: Variant) -> bool:
	var both_num := (actual is int or actual is float) and (expected is int or expected is float)
	match op:
		"==": return actual == expected if both_num else str(actual) == str(expected)
		"!=": return actual != expected if both_num else str(actual) != str(expected)
		"contains": return str(expected) in str(actual)
	if not both_num:
		return false
	match op:
		"<": return actual < expected
		"<=": return actual <= expected
		">": return actual > expected
		">=": return actual >= expected
	return false


## Sample real frame timings over a window. Percentiles, not just averages:
## a smooth 60 FPS average can hide 50 ms hitches.
func _perf(args: Dictionary) -> Dictionary:
	var ms := clampi(int(args.get("ms", 2000)), 200, 30000)
	var frames: PackedFloat64Array = []
	var process: PackedFloat64Array = []
	var physics: PackedFloat64Array = []
	var custom := {}
	for n in Performance.get_custom_monitor_names():
		custom[String(n)] = PackedFloat64Array()
	var start := Time.get_ticks_usec()
	var last := start
	while Time.get_ticks_usec() - start < ms * 1000:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		frames.append((now - last) / 1000.0)
		last = now
		process.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
		physics.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
		for n in custom:
			custom[n].append(float(Performance.get_custom_monitor(StringName(n))))
	if frames.size() > 1:
		frames.remove_at(0)  # first sample includes the request's own frame
	var out := {
		"window_ms": ms, "frames": frames.size(),
		"fps": snappedf(1000.0 / maxf(_mean(frames), 0.001), 0.1),
		"frame_ms": _stats(frames), "process_ms": _stats(process), "physics_ms": _stats(physics),
		"objects": Performance.get_monitor(Performance.OBJECT_COUNT),
		"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"static_memory_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1),
		"time_scale": Engine.time_scale,
		"renderer": RenderingServer.get_video_adapter_name(),
	}
	if not custom.is_empty():
		var c := {}
		for n in custom:
			c[n] = _stats(custom[n])
		out["custom"] = c
	return out


static func _mean(a: PackedFloat64Array) -> float:
	var t := 0.0
	for v in a:
		t += v
	return t / maxf(a.size(), 1)


static func _stats(a: PackedFloat64Array) -> Dictionary:
	if a.is_empty():
		return {}
	var s := a.duplicate()
	s.sort()
	var pick := func(q: float) -> float: return s[clampi(int(q * (s.size() - 1)), 0, s.size() - 1)]
	return {"avg": snappedf(_mean(a), 0.001), "p50": snappedf(pick.call(0.5), 0.001),
		"p95": snappedf(pick.call(0.95), 0.001), "max": snappedf(s[s.size() - 1], 0.001)}


func _wait(args: Dictionary) -> Dictionary:
	var frames := clampi(int(args.get("physics_frames", 0)), 0, 3600)
	var ms := clampi(int(args.get("ms", 0)), 0, 30000)
	for i in frames:
		await get_tree().physics_frame
	if ms > 0:
		await get_tree().create_timer(ms / 1000.0, true, false, true).timeout
	return {"waited_physics_frames": frames, "waited_ms": ms}


func _screenshot(args: Dictionary) -> Dictionary:
	await RenderingServer.frame_post_draw
	var tex := get_viewport().get_texture()
	var img := tex.get_image() if tex else null
	if img == null or img.is_empty():
		return {"error": "no image available (the game may be running headless or with a dummy renderer)"}
	var max_w := int(args.get("max_width", 960))
	if img.get_width() > max_w:
		img.resize(max_w, int(img.get_height() * float(max_w) / img.get_width()), Image.INTERPOLATE_BILINEAR)
	return {"width": img.get_width(), "height": img.get_height(), "png_base64": Marshalls.raw_to_base64(img.save_png_to_buffer())}


class _GameLogger extends Logger:
	var _mutex := Mutex.new()
	var _buf: Array[Dictionary] = []
	const TYPES := ["error", "warning", "script_error", "shader_error"]

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _bt: Array[ScriptBacktrace]) -> void:
		_push({"level": TYPES[error_type] if error_type < TYPES.size() else "error",
			"message": rationale if rationale != "" else code, "file": file, "line": line, "function": function})

	func _log_message(message: String, error: bool) -> void:
		_push({"level": "stderr" if error else "info", "message": message.strip_edges(false, true)})

	func _push(e: Dictionary) -> void:
		_mutex.lock()
		if _buf.size() < 500:
			_buf.append(e)
		_mutex.unlock()

	func drain() -> Array[Dictionary]:
		_mutex.lock()
		var out := _buf
		_buf = []
		_mutex.unlock()
		return out
