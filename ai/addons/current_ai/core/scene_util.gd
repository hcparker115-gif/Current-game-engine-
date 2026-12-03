@tool
extends RefCounted
## Node addressing and description helpers shared by tools.

const Values := preload("res://addons/current_ai/core/values.gd")


## Resolve a node path relative to the edited scene root.
## Accepts ".", "", the root's own name, "Root/Child", or "Child/Sub".
static func resolve(root: Node, path: Variant) -> Node:
	if root == null:
		return null
	var p := str(path if path != null else ".").strip_edges()
	if p == "" or p == "." or p == "/" or p == String(root.name):
		return root
	if p.begins_with("/root/"):
		return null
	if p.begins_with(String(root.name) + "/"):
		p = p.substr(String(root.name).length() + 1)
	return root.get_node_or_null(NodePath(p))


static func rel_path(root: Node, node: Node) -> String:
	if node == root:
		return "."
	return str(root.get_path_to(node))


static func not_found(root: Node, path: Variant) -> String:
	var names := []
	_collect_paths(root, root, names, 60)
	var guess := _closest(str(path), names)
	var msg := "node '%s' not found in scene '%s'." % [path, root.scene_file_path]
	if guess != "":
		msg += " Did you mean '%s'?" % guess
	msg += " Use scene_tree to list nodes; paths are relative to the root ('.' is the root)."
	return msg


static func _collect_paths(root: Node, n: Node, out: Array, limit: int) -> void:
	if out.size() >= limit:
		return
	out.append(rel_path(root, n))
	for c in n.get_children():
		if c.owner == root or c.owner == null:
			_collect_paths(root, c, out, limit)


static func closest(word: String, candidates: Array) -> String:
	return _closest(word, candidates)


static func _closest(word: String, candidates: Array) -> String:
	var best := ""
	var best_score := 0.0
	var w := word.to_lower()
	for c in candidates:
		var s: float = w.similarity(str(c).to_lower())
		if str(c).to_lower().ends_with(w.get_file()) and w.get_file() != "":
			s += 0.3
		if s > best_score:
			best_score = s
			best = str(c)
	return best if best_score > 0.45 else ""


## Describe a node for tree listings.
static func describe(root: Node, n: Node) -> Dictionary:
	var d := {"name": String(n.name), "type": n.get_class(), "path": rel_path(root, n)}
	var s: Script = n.get_script()
	if s:
		d["script"] = s.resource_path
		var gname := s.get_global_name()
		if gname != &"":
			d["class_name"] = String(gname)
	if n != root and n.scene_file_path != "":
		d["instance_of"] = n.scene_file_path
	var groups := []
	for g in n.get_groups():
		if not String(g).begins_with("_"):
			groups.append(String(g))
	if not groups.is_empty():
		d["groups"] = groups
	return d


## Properties that differ from the class default (what a human would see as "set").
static func changed_properties(n: Object, filter: Array = []) -> Dictionary:
	var out := {}
	var cls := n.get_class()
	var class_props := {}
	for q in ClassDB.class_get_property_list(cls):
		class_props[q.name] = true
	for p in n.get_property_list():
		var name: String = p.name
		if not (p.usage & PROPERTY_USAGE_STORAGE) and not (p.usage & PROPERTY_USAGE_EDITOR):
			continue
		if p.usage & (PROPERTY_USAGE_GROUP | PROPERTY_USAGE_CATEGORY | PROPERTY_USAGE_SUBGROUP):
			continue
		if name in ["script", "owner", "scene_file_path", "unique_name_in_owner"] and filter.is_empty():
			continue
		if not filter.is_empty():
			if filter.has(name):
				out[name] = Values.to_json(n.get(name))
			continue
		var v: Variant = n.get(name)
		if class_props.has(name):
			var dv: Variant = ClassDB.class_get_property_default_value(cls, name)
			if typeof(dv) == typeof(v) and Values.same(dv, v):
				continue
		elif n.get_script() != null and (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
			var sdv: Variant = n.get_script().get_property_default_value(name)
			if typeof(sdv) == typeof(v) and Values.same(sdv, v):
				continue
		elif v == null:
			continue
		out[name] = Values.to_json(v)
	return out


## Find property metadata on an object (includes script-exported vars).
static func property_info(o: Object, prop: String) -> Dictionary:
	var base := prop.split(":")[0]
	for p in o.get_property_list():
		if p.name == base:
			return p
	return {}


static func property_names(o: Object) -> Array:
	var out := []
	for p in o.get_property_list():
		if p.usage & PROPERTY_USAGE_EDITOR and not (p.usage & (PROPERTY_USAGE_GROUP | PROPERTY_USAGE_CATEGORY | PROPERTY_USAGE_SUBGROUP)):
			out.append(p.name)
	return out
