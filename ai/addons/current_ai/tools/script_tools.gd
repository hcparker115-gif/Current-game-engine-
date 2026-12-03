@tool
extends RefCounted
## Script tools: script_read, script_write, script_edit, script_check.
##  * optimistic concurrency: writes to an existing file require the sha256 the AI
##    last read, so it can never clobber edits the developer made in the meantime;
##  * GDScript is compile-checked BEFORE it touches disk; errors come back with lines;
##  * the editor's in-memory copy is updated too, so nothing silently reverts.

const Paths := preload("res://addons/current_ai/core/paths.gd")
const CS_NOTE := "C# is not compile-checked by Current AI: the files are written as given. Build the project with the Godot .NET editor or `dotnet build` to find C# errors. Only GDScript is checked."
const TEXT_EXT: PackedStringArray = ["gd", "gdshader", "gdshaderinc", "cs", "json", "txt", "md", "cfg", "csv"]

var ctx


func _init(context) -> void:
	ctx = context


func tools() -> Array[Dictionary]:
	return [
		{
			"name": "script_read",
			"description": "Read a script or text file in the project. Returns content with its sha256 — pass that sha to script_edit/script_write to prove you're editing the latest version.",
			"inputSchema": {"type": "object", "properties": {
				"path": {"type": "string"},
				"start_line": {"type": "integer", "description": "1-based, optional"},
				"end_line": {"type": "integer", "description": "inclusive, optional"},
			}, "required": ["path"], "additionalProperties": false},
			"annotations": {"readOnlyHint": true},
			"handler": script_read,
		},
		{
			"name": "script_edit",
			"description": "Edit a file by exact text replacement. Each `old` must match exactly once (include surrounding lines to disambiguate) unless replace_all. GDScript is compile-checked first; on errors nothing is written and you get line-numbered errors.",
			"inputSchema": {"type": "object", "properties": {
				"path": {"type": "string"},
				"sha": {"type": "string", "description": "sha256 from script_read"},
				"edits": {"type": "array", "minItems": 1, "items": {"type": "object", "properties": {
					"old": {"type": "string"}, "new": {"type": "string"}, "replace_all": {"type": "boolean"}},
					"required": ["old", "new"]}},
			}, "required": ["path", "sha", "edits"], "additionalProperties": false},
			"handler": script_edit,
		},
		{
			"name": "script_write",
			"description": "Create a file, or replace an existing one (then `sha` from script_read is required). GDScript is compile-checked first; on errors nothing is written unless allow_errors=true.",
			"inputSchema": {"type": "object", "properties": {
				"path": {"type": "string", "description": "res://... (.gd, .gdshader, .cs, .json, .txt, .md, .cfg, .csv)"},
				"content": {"type": "string"},
				"sha": {"type": "string", "description": "Required when the file exists"},
				"allow_errors": {"type": "boolean"},
			}, "required": ["path", "content"], "additionalProperties": false},
			"handler": script_write,
		},
		{
			"name": "script_check",
			"description": "Compile-check GDScript without saving (GDScript only; C# is not checked): give `path` to check a file, or `content` (+ optional `path` for context) to check code. Returns errors with line numbers.",
			"inputSchema": {"type": "object", "properties": {
				"path": {"type": "string"}, "content": {"type": "string"}},
				"additionalProperties": false},
			"annotations": {"readOnlyHint": true},
			"handler": script_check,
		},
	]


func script_read(args: Dictionary) -> Dictionary:
	var sp := Paths.sanitize(args.path, TEXT_EXT)
	if not sp.ok:
		return {"error": sp.error}
	if not FileAccess.file_exists(sp.path):
		return {"error": "file not found: %s" % sp.path}
	var text := _current_text(sp.path)
	var lines := text.split("\n")
	var out := {"path": sp.path, "sha": text.sha256_text(), "line_count": lines.size()}
	if args.has("start_line") or args.has("end_line"):
		var a := clampi(int(args.get("start_line", 1)), 1, lines.size())
		var b := clampi(int(args.get("end_line", lines.size())), a, lines.size())
		out["start_line"] = a
		out["content"] = "\n".join(lines.slice(a - 1, b))
	else:
		out["content"] = text
	return out


func script_edit(args: Dictionary) -> Dictionary:
	var sp := Paths.sanitize(args.path, TEXT_EXT)
	if not sp.ok:
		return {"error": sp.error}
	if not FileAccess.file_exists(sp.path):
		return {"error": "file not found: %s (use script_write to create it)" % sp.path}
	var text := _current_text(sp.path)
	if text.sha256_text() != args.sha:
		return {"error": "the file changed since you read it (sha mismatch). Call script_read again and redo the edit.", "current_sha": text.sha256_text()}
	for i in args.edits.size():
		var e: Dictionary = args.edits[i]
		var old := str(e.old)
		if old == "":
			return {"error": "edit #%d: 'old' is empty" % i}
		var count := text.count(old)
		if count == 0:
			return {"error": "edit #%d: 'old' text not found. Nothing was changed. Re-read the file; whitespace/tabs must match exactly." % i}
		if count > 1 and not e.get("replace_all", false):
			return {"error": "edit #%d: 'old' matches %d places; add surrounding lines to make it unique or set replace_all. Nothing was changed." % [i, count]}
		text = text.replace(old, str(e.new))
	return _write(sp.path, text, false, "script_edit")


func script_write(args: Dictionary) -> Dictionary:
	var sp := Paths.sanitize(args.path, TEXT_EXT)
	if not sp.ok:
		return {"error": sp.error}
	if FileAccess.file_exists(sp.path):
		var cur := _current_text(sp.path)
		if not args.has("sha"):
			return {"error": "%s already exists. Read it with script_read and pass its sha (or use script_edit) so you don't overwrite changes you haven't seen." % sp.path, "current_sha": cur.sha256_text()}
		if cur.sha256_text() != args.sha:
			return {"error": "the file changed since you read it (sha mismatch). Re-read it first.", "current_sha": cur.sha256_text()}
	return _write(sp.path, str(args.content), args.get("allow_errors", false), "script_write")


func script_check(args: Dictionary) -> Dictionary:
	var path := ""
	if args.has("path"):
		if String(args.path).get_extension() == "cs":
			return {"error": CS_NOTE}
		var sp := Paths.sanitize(args.path, ["gd"] as PackedStringArray)
		if not sp.ok:
			return {"error": sp.error}
		path = sp.path
	var content: String
	if args.has("content"):
		content = args.content
	elif path != "":
		if not FileAccess.file_exists(path):
			return {"error": "file not found: %s" % path}
		content = _current_text(path)
	else:
		return {"error": "give `path` or `content`"}
	var errors := check_gdscript(content, path)
	return {"ok": errors.is_empty(), "errors": errors}


static var _CLASS_NAME := RegEx.create_from_string("(?m)^[ \\t]*class_name[ \\t]+([A-Za-z_]\\w*)")


## The source to compile for a check. The check compiles a pathless copy, and a copy
## whose class_name is already registered to `path` would "hide" that global class and
## fail, so the statement is blanked (with spaces, keeping lines and columns). Giving
## the copy the file's path instead would corrupt the editor's cached copy of it.
static func compilable_source(content: String, path: String) -> String:
	var m := _CLASS_NAME.search(content)
	if m == null or path == "":
		return content
	for c in ProjectSettings.get_global_class_list():
		if c["class"] == m.get_string(1):
			if c["path"] != path:
				return content  # a real clash with another file: let the compiler say so
			return content.substr(0, m.get_start()) + " ".repeat(m.get_end() - m.get_start()) + content.substr(m.get_end())
	return content


## Returns [] if the GDScript compiles, else [{line, message}].
func check_gdscript(content: String, path: String) -> Array:
	var gd := GDScript.new()
	gd.source_code = compilable_source(content, path)
	var result := [OK]
	var logged: Array[Dictionary] = ctx.logs.capture_during(func():
		result[0] = gd.reload())
	if result[0] == OK:
		return []
	var errors := []
	for e in logged:
		if e.level in ["error", "script_error", "warning"]:
			var msg: String = e.message
			var line := int(e.get("line", -1))
			# GDScript reports "Parse Error: ..." with the line in the entry.
			errors.append({"line": line, "message": msg})
	if errors.is_empty():
		errors.append({"line": -1, "message": "compile failed (%s); details are in the editor Output panel" % error_string(result[0])})
	return errors


func _write(path: String, text: String, allow_errors: bool, tool_name: String) -> Dictionary:
	if path.get_extension() == "gd":
		var errors := check_gdscript(text, path)
		if not errors.is_empty() and not allow_errors:
			return {"error": "GDScript does not compile; nothing was written.", "compile_errors": errors}
	var existed := FileAccess.file_exists(path)
	if existed and ResourceLoader.has_cached(path):
		var cached := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REUSE)
		if cached is Script and cached.source_code != FileAccess.get_file_as_string(path):
			return {"error": "%s has unsaved changes in the Godot script editor. Ask the developer to save (Ctrl+S) first; nothing was written." % path}
	var cerr: String = ctx.checkpoint(path)
	if cerr != "":
		return {"error": cerr + "; nothing was written."}
	Paths.ensure_dir(path)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {"error": "cannot write %s: %s" % [path, error_string(FileAccess.get_open_error())]}
	f.store_string(text)
	f.close()
	# Keep the editor's in-memory copy in sync so it won't revert or prompt later.
	if ResourceLoader.has_cached(path):
		var res := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REUSE)
		if res is Script:
			res.source_code = text
			res.reload(true)
	EditorInterface.get_resource_filesystem().update_file(path)
	if path.get_extension() == "gd" and text.contains("class_name"):
		EditorInterface.get_resource_filesystem().scan()
	# Verify the bytes on disk are what we meant to write.
	var back := FileAccess.get_file_as_string(path)
	if back != text:
		return {"error": "wrote %s but reading it back gave different content" % path}
	ctx.journal.record(tool_name, ("modified " if existed else "created ") + path)
	var out := {"path": path, "sha": text.sha256_text(), "created": not existed, "line_count": text.count("\n") + 1,
		"compile_checked": path.get_extension() == "gd"}
	if path.get_extension() == "cs":
		out["note"] = CS_NOTE
	return out


func _current_text(path: String) -> String:
	return FileAccess.get_file_as_string(path)
