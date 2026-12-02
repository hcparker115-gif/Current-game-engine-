@tool
extends RefCounted
## Path sandboxing: the AI can only touch files inside the project (res://),
## never the engine's own folders or anything on the wider filesystem.


## Returns {ok, path} or {ok:false, error}.
static func sanitize(p: Variant, allowed_ext: PackedStringArray = []) -> Dictionary:
	if not (p is String) or (p as String).strip_edges() == "":
		return {"ok": false, "error": "path must be a non-empty string like \"res://scenes/main.tscn\""}
	var s: String = (p as String).strip_edges().replace("\\", "/")
	if s.begins_with("uid://"):
		var id := ResourceUID.text_to_id(s)
		if id == ResourceUID.INVALID_ID or not ResourceUID.has_id(id):
			return {"ok": false, "error": "unknown uid: %s" % s}
		s = ResourceUID.get_id_path(id)
	if not s.begins_with("res://"):
		if s.begins_with("/") or s.contains(":"):
			return {"ok": false, "error": "only project paths are allowed (res://...). Got: %s" % s}
		s = "res://" + s
	var inner := s.substr(6).simplify_path()
	if inner.begins_with("..") or inner.contains("/../"):
		return {"ok": false, "error": "path escapes the project: %s" % s}
	s = "res://" + inner
	if s.begins_with("res://.godot") or s.begins_with("res://addons/gamewright"):
		return {"ok": false, "error": "that folder is protected: %s" % s}
	if not allowed_ext.is_empty() and not allowed_ext.has(s.get_extension().to_lower()):
		return {"ok": false, "error": "expected a file ending in %s, got %s" % [", ".join(allowed_ext), s]}
	return {"ok": true, "path": s}


static func ensure_dir(res_path: String) -> Error:
	var dir := res_path.get_base_dir()
	if DirAccess.dir_exists_absolute(dir):
		return OK
	return DirAccess.make_dir_recursive_absolute(dir)
