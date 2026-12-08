@tool
extends RefCounted
## Read-only tools: status, scene_tree, node_get, api.

const Values := preload("res://addons/current_ai/core/values.gd")
const SU := preload("res://addons/current_ai/core/scene_util.gd")
const Paths := preload("res://addons/current_ai/core/paths.gd")
const Names := preload("res://addons/current_ai/core/names.gd")

## Godot 3 -> 4 renames: the single most common source of hallucinated code.
const GODOT3_RENAMES := {
	"KinematicBody2D": "CharacterBody2D", "KinematicBody": "CharacterBody3D", "Spatial": "Node3D",
	"RigidBody": "RigidBody3D", "StaticBody": "StaticBody3D", "Area": "Area3D", "Camera": "Camera3D",
	"MeshInstance": "MeshInstance3D", "CollisionShape": "CollisionShape3D", "Position2D": "Marker2D",
	"Position3D": "Marker3D", "Sprite": "Sprite2D", "AnimatedSprite": "AnimatedSprite2D",
	"Particles2D": "GPUParticles2D", "Particles": "GPUParticles3D", "Navigation2D": "NavigationRegion2D",
	"YSort": "Node2D (set y_sort_enabled = true)", "Tween (node)": "create_tween()", "PoolStringArray": "PackedStringArray",
	"PoolVector2Array": "PackedVector2Array", "ARVROrigin": "XROrigin3D", "Listener": "AudioListener3D",
	"DirectionalLight": "DirectionalLight3D", "OmniLight": "OmniLight3D", "SpotLight": "SpotLight3D",
	"VisibilityNotifier2D": "VisibleOnScreenNotifier2D", "ViewportContainer": "SubViewportContainer",
	"TextureProgress": "TextureProgressBar", "ToolButton": "Button (flat = true)", "GIProbe": "VoxelGI",
	"BakedLightmap": "LightmapGI", "CSGShape": "CSGShape3D", "RayCast": "RayCast3D", "Path": "Path3D",
	"PathFollow": "PathFollow3D", "TileMap (layers)": "TileMapLayer", "File": "FileAccess", "Directory": "DirAccess",
}
const GODOT3_MEMBERS := {
	"move_and_slide(velocity)": "set `velocity` then call move_and_slide() with no arguments",
	"connect(\"signal\", target, \"method\")": "signal_name.connect(callable)", "yield": "await",
	"rand_range": "randf_range", "deg2rad": "deg_to_rad", "rad2deg": "rad_to_deg", "stepify": "snapped",
	"instance()": "instantiate()", "get_tree().change_scene": "get_tree().change_scene_to_file",
	"export var": "@export var", "onready var": "@onready var", "is_action_just_pressed": "(unchanged, on Input)",
}

var ctx


func _init(context) -> void:
	ctx = context


func tools() -> Array[Dictionary]:
	return [
		{
			"name": "status",
			"description": "Snapshot of the editor: Godot version, project, open scenes, the edited scene, selection, whether the game is running, and the log cursor. Call this first.",
			"inputSchema": {"type": "object", "properties": {}, "additionalProperties": false},
			"annotations": {"readOnlyHint": true},
			"handler": status,
		},
		{
			"name": "scene_tree",
			"description": "List nodes of the currently edited scene (name, type, path, script, instanced scene, groups). Paths are relative to the scene root and are what other tools take. Prefer format=outline: an indented text tree, a fraction of the size, where identical sibling subtrees are written once (Crate{0..39} means Crate0 to Crate39).",
			"inputSchema": {"type": "object", "properties": {
				"root": {"type": "string", "description": "Subtree to list, relative to the scene root. Default '.'"},
				"max_depth": {"type": "integer", "description": "Default 8"},
				"include_properties": {"type": "boolean", "description": "Also include each node's non-default properties. Default false (keeps output small)."},
				"format": {"type": "string", "enum": ["json", "outline"], "description": "json (default): a nested object per node. outline: indented text, one line per node or group of identical siblings."},
			}, "additionalProperties": false},
			"annotations": {"readOnlyHint": true},
			"handler": scene_tree,
		},
		{
			"name": "node_get",
			"description": "Read a node's properties from the edited scene. By default returns only values that differ from the defaults; pass `properties` to read specific ones (including defaults). Also lists signal connections.",
			"inputSchema": {"type": "object", "properties": {
				"node": {"type": "string", "description": "Node path relative to the scene root, '.' for the root"},
				"properties": {"type": "array", "items": {"type": "string"}, "description": "Specific property names to read"},
			}, "required": ["node"], "additionalProperties": false},
			"annotations": {"readOnlyHint": true},
			"handler": node_get,
		},
		{
			"name": "api",
			"description": "Ground truth for the Godot API of THIS engine version (from ClassDB, never stale). Give `class` for its members, `class`+`member` for one method/property/signal/constant (searches parents), or `search` to find classes/members by keyword. Unknown names return suggestions, including Godot 3 -> 4 renames. Also knows the project's own `class_name` scripts.",
			"inputSchema": {"type": "object", "properties": {
				"class": {"type": "string"},
				"member": {"type": "string"},
				"search": {"type": "string"},
				"include_inherited": {"type": "boolean", "description": "With `class`: also list members of parent classes. Default false."},
			}, "additionalProperties": false},
			"annotations": {"readOnlyHint": true},
			"handler": api,
		},
	]


func status(_args: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	var sel := []
	for n in EditorInterface.get_selection().get_selected_nodes():
		if root and (n == root or root.is_ancestor_of(n)):
			sel.append(SU.rel_path(root, n))
	var v := Engine.get_version_info()
	return {
		"godot_version": v.string,
		"project": ProjectSettings.get_setting("application/config/name", ""),
		"main_scene": ProjectSettings.get_setting("application/run/main_scene", ""),
		"edited_scene": root.scene_file_path if root else null,
		"edited_scene_root": ({"name": String(root.name), "type": root.get_class()} if root else null),
		"edited_scene_unsaved": root != null and root.scene_file_path == "",
		"open_scenes": Array(EditorInterface.get_open_scenes()),
		"selection": sel,
		"game_running": EditorInterface.is_playing_scene(),
		"game_bridge_connected": ctx.bridge.is_connected_to_game(),
		"log_cursor": ctx.logs.cursor(),
		"current_ai_version": ctx.version,
	}


func scene_tree(args: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"error": "no scene is open. Use scene_open or scene_create first."}
	var start := SU.resolve(root, args.get("root", "."))
	if start == null:
		return {"error": SU.not_found(root, args.get("root"))}
	var max_depth := int(args.get("max_depth", 8))
	var with_props: bool = args.get("include_properties", false)
	var count := [0]
	var outline := str(args.get("format", "json")) == "outline"
	var tree := _walk(root, start, 0, max_depth, with_props, count, outline)
	if outline:
		var lines := PackedStringArray()
		_outline(tree, "", lines, with_props)
		return {"scene": root.scene_file_path, "node_count": count[0], "root": tree.path,
			"legend": OUTLINE_LEGEND + (OUTLINE_LEGEND_PROPS if with_props else ""), "outline": "\n".join(lines)}
	return {"scene": root.scene_file_path, "node_count": count[0], "tree": tree}


const OUTLINE_LEGEND := "Two spaces of indent per level. The first line is `root`; below it, a node's path is the names on the lines leading to it joined by '/' (prefixed by `root` when that is not '.'). 'Name{0..39} (Type) x40' is 40 siblings Name0..Name39 with identical subtrees, and 'A, B (Type) x2' two."
const OUTLINE_LEGEND_PROPS := " Non-default properties follow ' | '. Under a group, '= Name | ...' gives a member's own properties; 'transform' is left out when position, rotation and scale give it."


## One line per node, or per run of consecutive siblings whose subtrees are the same apart from
## the top node's name (and, with properties, its own properties, listed under the group).
func _outline(d: Dictionary, indent: String, lines: PackedStringArray, with_props: bool) -> void:
	lines.append(indent + _outline_line(d, String(d.name), with_props))
	_outline_children(d, indent + "  ", lines, with_props)


func _outline_children(d: Dictionary, indent: String, lines: PackedStringArray, with_props: bool) -> void:
	if d.has("children_omitted"):
		lines.append(indent + "... %d children (max_depth)" % d.children_omitted)
	var kids: Array = d.get("children", [])
	var i := 0
	while i < kids.size():
		var sig := _signature(kids[i], true)
		var j := i + 1
		while j < kids.size() and _signature(kids[j], true) == sig:
			j += 1
		if j - i == 1:
			_outline(kids[i], indent, lines, with_props)
		else:
			var run := kids.slice(i, j)
			var names := Names.compact(run.map(func(k): return String(k.name)))
			var head: Dictionary = run[0]
			lines.append(indent + _outline_line(head, ", ".join(names), with_props, false) + " x%d" % run.size())
			if with_props:
				var same := run.all(func(k): return k.get("properties", {}) == head.get("properties", {}))
				if same:
					if not head.get("properties", {}).is_empty():
						lines.append(indent + "  = all |" + _props_text(head.properties))
				else:
					for k in run:
						lines.append(indent + "  = %s |%s" % [k.name, _props_text(k.get("properties", {}))])
			_outline_children(head, indent + "  ", lines, with_props)
		i = j


func _outline_line(d: Dictionary, label: String, with_props: bool, own_props := true) -> String:
	var s := "%s (%s)" % [label, d.type]
	if d.has("class_name"):
		s += " class " + d.class_name
	if d.has("script"):
		s += " script=" + d.script
	if d.has("instance_of"):
		s += " scene=" + d.instance_of
	if d.has("groups"):
		s += " groups=" + ",".join(d.groups)
	if with_props and own_props and not d.get("properties", {}).is_empty():
		s += " |" + _props_text(d.properties)
	return s


func _props_text(props: Dictionary) -> String:
	var s := ""
	for k in props:
		var v: Variant = props[k]
		s += " %s=%s" % [k, v if v is String else JSON.stringify(v)]
	return s


## What a subtree looks like, apart from the top node's name (and its own properties when
## `skip_top_props`); children's names and properties count.
func _signature(d: Dictionary, skip_top_props: bool) -> String:
	var parts := [d.type, d.get("class_name", ""), d.get("script", ""), d.get("instance_of", ""),
		",".join(d.get("groups", [])), d.get("children_omitted", 0)]
	if not skip_top_props:
		parts.append(JSON.stringify(d.get("properties", {})))
	for c in d.get("children", []):
		parts.append("[%s:%s]" % [c.name, _signature(c, false)])
	return "|".join(parts.map(func(x): return str(x)))


func _walk(root: Node, n: Node, depth: int, max_depth: int, with_props: bool, count: Array, outline := false) -> Dictionary:
	count[0] += 1
	var d := SU.describe(root, n)
	if with_props:
		d["properties"] = SU.changed_properties(n)
		if outline and n is Node3D and d.properties.has("transform") and _trs_exact(n):
			d.properties.erase("transform")
	# Children of instanced scenes belong to the sub-scene; don't expand them.
	var kids := n.get_children().filter(func(c): return c.owner == root)
	if kids.is_empty():
		return d
	if depth >= max_depth or count[0] > 1500:
		d["children_omitted"] = kids.size()
		return d
	d["children"] = kids.map(func(c): return _walk(root, c, depth + 1, max_depth, with_props, count, outline))
	return d


## True when position, rotation and scale rebuild the node's transform (no shear), so the
## transform adds nothing.
static func _trs_exact(n: Node3D) -> bool:
	var b := Basis.from_euler(n.rotation, n.rotation_order) * Basis.from_scale(n.scale)
	return Transform3D(b, n.position).is_equal_approx(n.transform)


func node_get(args: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"error": "no scene is open."}
	var n := SU.resolve(root, args.node)
	if n == null:
		return {"error": SU.not_found(root, args.node)}
	var filter: Array = args.get("properties", [])
	var unknown := []
	for p in filter:
		if SU.property_info(n, p).is_empty():
			unknown.append(p)
	if not unknown.is_empty():
		var names := SU.property_names(n)
		return {"error": "unknown properties %s on %s. Closest: %s" % [unknown, n.get_class(), unknown.map(func(u): return SU.closest(u, names))]}
	var conns := []
	for s in n.get_signal_list():
		for c in n.get_signal_connection_list(s.name):
			if c.flags & CONNECT_PERSIST and c.callable.get_object() is Node:
				conns.append({"signal": s.name, "to": SU.rel_path(root, c.callable.get_object()), "method": String(c.callable.get_method())})
	var out := SU.describe(root, n)
	out["properties"] = SU.changed_properties(n, filter)
	if not conns.is_empty():
		out["connections"] = conns
	return out


func api(args: Dictionary) -> Dictionary:
	if args.has("search"):
		return _api_search(str(args.search))
	if not args.has("class"):
		return {"error": "give `class`, `class` + `member`, or `search`"}
	var cls := str(args["class"])
	var info := _resolve_class(cls)
	if info.has("error"):
		return info
	if args.has("member"):
		return _api_member(info, str(args.member))
	return _api_class(info, args.get("include_inherited", false))


## Engine class or project class_name script.
func _resolve_class(cls: String) -> Dictionary:
	if ClassDB.class_exists(cls):
		return {"kind": "engine", "name": cls}
	for g in ProjectSettings.get_global_class_list():
		if String(g["class"]) == cls:
			return {"kind": "script", "name": cls, "path": g.path, "base": String(g.base)}
	var hint := ""
	if GODOT3_RENAMES.has(cls):
		hint = "'%s' is Godot 3. In Godot 4 use %s." % [cls, GODOT3_RENAMES[cls]]
	var guess := SU.closest(cls, Array(ClassDB.get_class_list()))
	return {"error": "class '%s' does not exist in Godot %s. %s%s" % [cls, Engine.get_version_info().string, hint,
		(" Did you mean '%s'?" % guess) if guess != "" and hint == "" else ""]}


func _api_class(info: Dictionary, inherited: bool) -> Dictionary:
	if info.kind == "script":
		var s: Script = load(info.path)
		return {
			"class": info.name, "defined_in": info.path, "extends": info.base,
			"methods": s.get_script_method_list().map(_fmt_method).filter(func(m): return not m.begins_with("_") or m.begins_with("_ready") or m.begins_with("_process") or m.begins_with("_physics")),
			"properties": s.get_script_property_list().filter(func(p): return p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE).map(_fmt_prop),
			"signals": s.get_script_signal_list().map(_fmt_signal),
		}
	var cls: String = info.name
	var chain := []
	var p := ClassDB.get_parent_class(cls)
	while p != "":
		chain.append(p)
		p = ClassDB.get_parent_class(p)
	var no_inh := not inherited
	var props := ClassDB.class_get_property_list(cls, no_inh).filter(func(q): return q.usage & PROPERTY_USAGE_EDITOR and not (q.usage & (PROPERTY_USAGE_GROUP | PROPERTY_USAGE_CATEGORY | PROPERTY_USAGE_SUBGROUP)))
	var methods := ClassDB.class_get_method_list(cls, no_inh).filter(func(m): return not String(m.name).begins_with("_") or m.flags & METHOD_FLAG_VIRTUAL)
	var consts := []
	for c in ClassDB.class_get_integer_constant_list(cls, true):
		consts.append(c)
	return {
		"class": cls, "inherits": chain,
		"instantiable": ClassDB.can_instantiate(cls),
		"properties": props.map(_fmt_prop),
		"methods": methods.map(_fmt_method),
		"signals": ClassDB.class_get_signal_list(cls, no_inh).map(_fmt_signal),
		"constants": consts.slice(0, 80),
		"note": "" if inherited else "Own members only. Parent members exist too (see `inherits`); pass include_inherited=true or query a parent.",
	}


func _api_member(info: Dictionary, member: String) -> Dictionary:
	var cls: String = info.name
	if info.kind == "script":
		var s: Script = load(info.path)
		for m in s.get_script_method_list():
			if m.name == member:
				return {"class": cls, "kind": "method", "signature": _fmt_method(m), "defined_in": info.path}
		for pr in s.get_script_property_list():
			if pr.name == member:
				return {"class": cls, "kind": "property", "signature": _fmt_prop(pr), "defined_in": info.path}
		for sg in s.get_script_signal_list():
			if sg.name == member:
				return {"class": cls, "kind": "signal", "signature": _fmt_signal(sg), "defined_in": info.path}
		cls = info.base
		if not ClassDB.class_exists(cls):
			return {"error": "'%s' not found on %s" % [member, info.name]}
	var c := cls
	while c != "":
		for m in ClassDB.class_get_method_list(c, true):
			if m.name == member:
				return {"class": c, "kind": "method", "signature": _fmt_method(m), "virtual": bool(m.flags & METHOD_FLAG_VIRTUAL), "static": bool(m.flags & METHOD_FLAG_STATIC)}
		for pr in ClassDB.class_get_property_list(c, true):
			if pr.name == member:
				return {"class": c, "kind": "property", "signature": _fmt_prop(pr),
					"setter": ClassDB.class_get_property_setter(c, member), "getter": ClassDB.class_get_property_getter(c, member),
					"default": Values.to_json(ClassDB.class_get_property_default_value(c, member))}
		for sg in ClassDB.class_get_signal_list(c, true):
			if sg.name == member:
				return {"class": c, "kind": "signal", "signature": _fmt_signal(sg)}
		if ClassDB.class_has_integer_constant(c, member):
			return {"class": c, "kind": "constant", "value": ClassDB.class_get_integer_constant(c, member), "enum": String(ClassDB.class_get_integer_constant_enum(c, member, true))}
		c = ClassDB.get_parent_class(c)
	var all_names := []
	c = cls
	while c != "":
		for m in ClassDB.class_get_method_list(c, true):
			all_names.append(m.name)
		for pr in ClassDB.class_get_property_list(c, true):
			all_names.append(pr.name)
		for sg in ClassDB.class_get_signal_list(c, true):
			all_names.append(sg.name)
		c = ClassDB.get_parent_class(c)
	var hint := ""
	for k in GODOT3_MEMBERS:
		if k.begins_with(member):
			hint = " Godot 3 -> 4: %s -> %s." % [k, GODOT3_MEMBERS[k]]
	var guess := SU.closest(member, all_names)
	return {"error": "'%s' is not a member of %s or its parents.%s%s" % [member, info.name, hint, (" Did you mean '%s'?" % guess) if guess != "" else ""]}


func _api_search(term: String) -> Dictionary:
	var t := term.to_lower()
	if t.length() < 2:
		return {"error": "search term too short"}
	var classes := []
	var members := []
	for cls in ClassDB.get_class_list():
		if String(cls).to_lower().contains(t):
			classes.append(String(cls))
		if members.size() >= 60:
			continue
		for m in ClassDB.class_get_method_list(cls, true):
			if String(m.name).to_lower().contains(t) and not String(m.name).begins_with("_"):
				members.append("%s.%s()" % [cls, m.name])
		for pr in ClassDB.class_get_property_list(cls, true):
			if String(pr.name).to_lower().contains(t) and pr.usage & PROPERTY_USAGE_EDITOR:
				members.append("%s.%s" % [cls, pr.name])
		for sg in ClassDB.class_get_signal_list(cls, true):
			if String(sg.name).to_lower().contains(t):
				members.append("%s.%s (signal)" % [cls, sg.name])
	for g in ProjectSettings.get_global_class_list():
		if String(g["class"]).to_lower().contains(t):
			classes.append("%s (project script %s)" % [g["class"], g.path])
	classes.sort()
	var renames := []
	for k in GODOT3_RENAMES:
		if k.to_lower().contains(t):
			renames.append("%s -> %s" % [k, GODOT3_RENAMES[k]])
	var out := {"classes": classes.slice(0, 40), "members": members.slice(0, 60)}
	if not renames.is_empty():
		out["godot3_renames"] = renames
	return out


static func _type_name(d: Dictionary) -> String:
	if d.type == TYPE_OBJECT and String(d.get("class_name", "")) != "":
		return String(d.class_name)
	if d.type == TYPE_NIL:
		return "Variant" if d.get("usage", 0) & PROPERTY_USAGE_NIL_IS_VARIANT else "void"
	if d.type == TYPE_INT and d.get("usage", 0) & PROPERTY_USAGE_CLASS_IS_ENUM and String(d.get("class_name", "")) != "":
		return String(d.class_name)
	if d.type == TYPE_ARRAY and d.get("hint", 0) == PROPERTY_HINT_ARRAY_TYPE:
		return "Array[%s]" % d.hint_string
	return type_string(d.type)


static func _fmt_method(m: Dictionary) -> String:
	var args := []
	var defaults: Array = m.get("default_args", [])
	var first_default: int = m.args.size() - defaults.size()
	for i in m.args.size():
		var a: Dictionary = m.args[i]
		var s := "%s: %s" % [a.name, _type_name(a)]
		if i >= first_default:
			s += " = %s" % var_to_str(defaults[i - first_default])
		args.append(s)
	if m.get("flags", 0) & METHOD_FLAG_VARARG:
		args.append("...")
	return "%s(%s) -> %s" % [m.name, ", ".join(args), _type_name(m.get("return", {"type": TYPE_NIL}))]


static func _fmt_prop(p: Dictionary) -> String:
	return "%s: %s" % [p.name, _type_name(p)]


static func _fmt_signal(s: Dictionary) -> String:
	return "%s(%s)" % [s.name, ", ".join(s.args.map(func(a): return "%s: %s" % [a.name, _type_name(a)]))]
