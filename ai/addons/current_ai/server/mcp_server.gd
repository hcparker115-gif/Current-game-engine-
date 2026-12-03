@tool
extends RefCounted
## MCP JSON-RPC layer: initialize, tools/list, tools/call, ping.
## Tools are plain dictionaries: {name, description, inputSchema, handler, annotations?}.
## Handlers return a Dictionary (the result) or {"error": "..."} — and may `await`.

const PROTOCOL_VERSIONS := ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
const SERVER_NAME := "current_ai"
const HttpServer := preload("res://addons/current_ai/server/http_server.gd")

const INSTRUCTIONS := """Current AI drives a live Godot editor. Ground rules:
1. Never guess Godot APIs: call `api` to check a class, method, property or signal exists in THIS engine version (Godot 3 names like KinematicBody2D or Spatial do not exist in Godot 4).
2. Look before you change: `status` and `scene_tree` show what is open; `node_get` shows current values.
3. Change scenes with `edit` — it applies a list of operations atomically as ONE undo step and verifies each value actually stuck. If any operation is invalid, nothing is applied and you get the reason.
4. Change scripts with `script_read` then `script_edit`/`script_write` (pass the sha from script_read). Code is compile-checked before saving; errors come back with line numbers.
5. After running the game, read only new log lines with `logs` using the returned cursor.
6. If you made a mistake, `undo` reverts your last change."""

var version := "0.2.0"
var tools: Dictionary = {}  # name -> tool dict
var tool_order: Array[String] = []
var on_call: Callable  # optional hook(name, args, result) for the journal/UI


func register(tool: Dictionary) -> void:
	assert(tool.has("name") and tool.has("handler") and tool.has("inputSchema"))
	tools[tool.name] = tool
	if not tool_order.has(tool.name):
		tool_order.append(tool.name)


func handle_http(req: Dictionary, respond: Callable) -> void:
	if req.path.split("?")[0] != "/mcp":
		respond.call(404, {"error": "MCP endpoint is /mcp"}, {})
		return
	if req.method == "GET":
		respond.call(405, null, {"Allow": "POST"})  # no server-initiated stream
		return
	if req.method == "DELETE":
		respond.call(200, null, {})
		return
	if req.method != "POST":
		respond.call(405, null, {"Allow": "POST"})
		return
	var msg: Variant = JSON.parse_string(req.body)
	if msg == null:
		respond.call(400, _rpc_error(null, -32700, "Parse error: body is not valid JSON"), {})
		return
	if msg is Array:
		var results := []
		for m in msg:
			var r: Variant = await _handle_message(m)
			if r != null:
				results.append(r)
		if results.is_empty():
			respond.call(202, null, {})
		else:
			respond.call(200, results, {})
		return
	var res: Variant = await _handle_message(msg)
	if res == null:
		respond.call(202, null, {})
	else:
		respond.call(200, res, {})


func _handle_message(m: Variant) -> Variant:
	if not (m is Dictionary) or m.get("jsonrpc") != "2.0" or not m.has("method"):
		if m is Dictionary and not m.has("method") and m.has("id"):
			return null  # a response to a server request; we never send any
		return _rpc_error(m.get("id") if m is Dictionary else null, -32600, "Invalid Request")
	var id: Variant = _fix_id(m.get("id"))
	var is_notification: bool = not m.has("id")
	var params: Dictionary = m.get("params", {}) if m.get("params") is Dictionary else {}
	var result: Variant
	match m.method:
		"initialize":
			var asked: String = str(params.get("protocolVersion", PROTOCOL_VERSIONS[0]))
			result = {
				"protocolVersion": asked if PROTOCOL_VERSIONS.has(asked) else PROTOCOL_VERSIONS[0],
				"capabilities": {"tools": {"listChanged": false}},
				"serverInfo": {"name": SERVER_NAME, "title": "The Current for Godot", "version": version},
				"instructions": INSTRUCTIONS,
			}
		"ping":
			result = {}
		"tools/list":
			var list := []
			for n in tool_order:
				var t: Dictionary = tools[n]
				var entry := {"name": t.name, "description": t.description, "inputSchema": t.inputSchema}
				if t.has("annotations"):
					entry["annotations"] = t.annotations
				if t.get("experimental", false):
					entry["_meta"] = {"thecurrent/experimental": true}
				list.append(entry)
			result = {"tools": list}
		"tools/call":
			result = await _call_tool(str(params.get("name", "")), params.get("arguments", {}))
		_:
			if m.method.begins_with("notifications/"):
				return null
			if is_notification:
				return null
			return _rpc_error(id, -32601, "Method not found: %s" % m.method)
	if is_notification:
		return null
	return {"jsonrpc": "2.0", "id": id, "result": result}


func _call_tool(name: String, args: Variant) -> Dictionary:
	if not tools.has(name):
		return _tool_result({"error": "unknown tool '%s'. Available: %s" % [name, ", ".join(tool_order)]})
	if args == null:
		args = {}
	if not (args is Dictionary):
		return _tool_result({"error": "arguments must be an object"})
	var schema_err := _validate_args(tools[name].inputSchema, args)
	if schema_err != "":
		return _tool_result({"error": schema_err})
	var out: Variant = await tools[name].handler.call(args)
	if not (out is Dictionary):
		out = {"result": out}
	if on_call.is_valid():
		on_call.call(name, args, out)
	return _tool_result(out)


func _tool_result(out: Dictionary) -> Dictionary:
	var is_error := out.has("error")
	var content := []
	if out.has("_image_png_base64"):
		content.append({"type": "image", "data": out._image_png_base64, "mimeType": "image/png"})
		out.erase("_image_png_base64")
	for img in out.get("_images_png_base64", []):
		content.append({"type": "image", "data": img, "mimeType": "image/png"})
	out.erase("_images_png_base64")
	content.push_front({"type": "text", "text": HttpServer.json_safe(JSON.stringify(out, "", false))})
	return {"content": content, "isError": is_error}


## Light schema validation so bad input fails loudly instead of half-working.
func _validate_args(schema: Dictionary, args: Dictionary) -> String:
	var props: Dictionary = schema.get("properties", {})
	for req in schema.get("required", []):
		if not args.has(req):
			return "missing required argument '%s'" % req
	for k in args:
		if not props.has(k):
			if schema.get("additionalProperties", true) == false:
				return "unknown argument '%s'. Allowed: %s" % [k, ", ".join(props.keys())]
			continue
		var t: Variant = props[k].get("type")
		var v: Variant = args[k]
		if t == null:
			continue
		var types: Array = t if t is Array else [t]
		var ok := false
		for ty in types:
			match ty:
				"string": ok = ok or v is String
				"integer": ok = ok or ((v is float or v is int) and is_equal_approx(float(v), roundf(float(v))))
				"number": ok = ok or v is float or v is int
				"boolean": ok = ok or v is bool
				"array": ok = ok or v is Array
				"object": ok = ok or v is Dictionary
				"null": ok = ok or v == null
		if not ok:
			return "argument '%s' must be %s" % [k, " or ".join(types)]
		if props[k].has("enum") and not props[k].enum.has(v):
			return "argument '%s' must be one of %s" % [k, props[k].enum]
	return ""


static func _fix_id(id: Variant) -> Variant:
	if id is float and is_equal_approx(id, roundf(id)):
		return int(id)
	return id


static func _rpc_error(id: Variant, code: int, message: String) -> Dictionary:
	return {"jsonrpc": "2.0", "id": _fix_id(id), "error": {"code": code, "message": message}}
