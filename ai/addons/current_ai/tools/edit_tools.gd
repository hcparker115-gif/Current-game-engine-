@tool
extends RefCounted
## Scene-changing tools: scene_create, scene_open, scene_save, edit, undo.
##
## `edit` is the heart of Current AI. It takes a list of operations and:
##   1. validates ALL of them first (types exist, properties exist, values parse,
##      names don't collide) — if anything is wrong, nothing is touched;
##   2. applies them as ONE editor undo action named "AI: <description>";
##   3. reads every value back and reports anything that didn't stick.
## No silent no-ops, no half-applied batches, no edits behind the editor's back.

const Values := preload("res://addons/current_ai/core/values.gd")
const SU := preload("res://addons/current_ai/core/scene_util.gd")
const Paths := preload("res://addons/current_ai/core/paths.gd")
const ScriptTools := preload("res://addons/current_ai/tools/script_tools.gd")
const Spatial := preload("res://addons/current_ai/core/spatial.gd")

var ctx


func _init(context) -> void:
	ctx = context


func tools() -> Array[Dictionary]:
	var op_schema := {
		"type": "object",
		"properties": {
			"op": {"type": "string", "enum": ["add", "instance", "set", "remove", "rename", "move", "attach_script", "connect", "disconnect", "group", "snap", "align", "distribute", "frame", "bake_navigation"]},
			"node": {"type": "string", "description": "Target node path (set/remove/rename/move/attach_script/group; source node for connect)"},
			"parent": {"type": "string", "description": "add/instance: parent path. move: new parent"},
			"type": {"type": "string", "description": "add: engine class (e.g. CharacterBody2D) or project class_name"},
			"scene": {"type": "string", "description": "instance: res:// path of a .tscn to instance"},
			"name": {"type": "string", "description": "add/instance: node name. rename: new name"},
			"properties": {"type": "object", "description": "add/instance/set: property -> value. Vectors as \"Vector2(1, 2)\" or [1, 2]; colors \"#ff0000\"; resources \"res://x.tres\" or \"new:CircleShape2D\". Sub-properties allowed: \"shape:radius\""},
			"index": {"type": "integer", "description": "add/move: position among siblings"},
			"script": {"type": ["string", "null"], "description": "attach_script: res:// path to a script, or null to detach"},
			"signal": {"type": "string"},
			"target": {"type": "string", "description": "connect: node that receives the signal"},
			"method": {"type": "string", "description": "connect: method on target"},
			"group": {"type": "string"},
			"remove": {"type": "boolean", "description": "group: remove instead of add"},
			"nodes": {"type": "array", "items": {"type": "string"}, "description": "align/distribute: the nodes to arrange"},
			"axis": {"type": "string", "enum": ["x", "y", "z"], "description": "align/distribute: world axis"},
			"to": {"type": "string", "enum": ["min", "center", "max"], "description": "align: which side of the bounds to line up (default min)"},
			"of": {"type": "string", "description": "align: line up with this node's bounds (default the first in `nodes`). frame: the node to frame"},
			"offset": {"type": "number", "description": "snap: metres above the surface (default 0)"},
			"view": {"type": "string", "enum": ["front", "back", "left", "right", "top", "three_quarter"], "description": "frame: direction to look from (default three_quarter)"},
			"margin": {"type": "number", "description": "frame: extra room around the target, 1.0 = tight (default 1.2)"},
			"source": {"type": "string", "enum": ["children", "scene"], "description": "bake_navigation: geometry under the region (default) or the whole scene"},
			"agent": {"type": "object", "description": "bake_navigation: {height, radius, climb, slope} in metres/degrees",
				"properties": {"height": {"type": "number"}, "radius": {"type": "number"}, "climb": {"type": "number"}, "slope": {"type": "number"}}},
		},
		"required": ["op"],
	}
	return [
		{
			"name": "edit",
			"description": "Apply a batch of scene edits atomically to the currently edited scene as ONE undo step. Ops: add, instance, set, remove, rename, move, attach_script, connect, disconnect, group. 3D helpers (experimental), for nodes already in the scene: snap (drop `node` onto the surface below it, plus `offset`), align (line up the bounds of `nodes` on `axis` at `to` min/center/max, with `of` or the first), distribute (space the centres of `nodes` evenly along `axis` between the first and last), frame (aim camera `node` at `of` from `view` with `margin`), bake_navigation (bake NavigationRegion3D `node` from its children or the whole scene for an `agent`). Later ops can reference nodes added earlier in the same batch (by path). Everything is validated before anything changes; each written value is read back and verified. `dry_run` validates and reports what would change without changing anything. Returns the resulting paths.",
			"inputSchema": {"type": "object", "properties": {
				"ops": {"type": "array", "items": op_schema, "minItems": 1},
				"description": {"type": "string", "description": "Short label shown in the editor's undo history, e.g. 'Add player with collision'"},
				"save": {"type": "boolean", "description": "Save the scene afterwards. Default false."},
				"dry_run": {"type": "boolean", "description": "Validate and report what would change, without changing anything. Default false."},
			}, "required": ["ops"], "additionalProperties": false},
			"annotations": {"destructiveHint": false, "idempotentHint": false},
			"handler": edit,
		},
		{
			"name": "scene_create",
			"description": "Create a new scene file with a root node, save it, and open it in the editor.",
			"inputSchema": {"type": "object", "properties": {
				"path": {"type": "string", "description": "res://... .tscn"},
				"root_type": {"type": "string", "description": "Engine class or project class_name, e.g. Node2D"},
				"root_name": {"type": "string"},
				"overwrite": {"type": "boolean", "description": "Default false"},
			}, "required": ["path", "root_type"], "additionalProperties": false},
			"handler": scene_create,
		},
		{
			"name": "scene_open",
			"description": "Open a scene in the editor (or switch to it if already open). It becomes the target of edit/scene_tree/node_get.",
			"inputSchema": {"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"], "additionalProperties": false},
			"handler": scene_open,
		},
		{
			"name": "scene_save",
			"description": "Save the edited scene (or all open scenes).",
			"inputSchema": {"type": "object", "properties": {"all": {"type": "boolean"}}, "additionalProperties": false},
			"handler": scene_save,
		},
		{
			"name": "undo",
			"description": "Undo the most recent change in the edited scene's history, but only if it was made by the AI (the developer's own work is never undone). Returns what was undone.",
			"inputSchema": {"type": "object", "properties": {}, "additionalProperties": false},
			"handler": undo,
		},
	]


# --------------------------------------------------------------------------- edit

class Plan:
	var root: Node
	var pending := {}      # path -> Node created in this batch (not yet in tree)
	var removed := {}      # path -> true
	var steps: Array[Callable] = []    # each: func(ur) registering do/undo
	var checks: Array[Callable] = []   # each: func() -> String ("" if OK) after commit
	var created: Array[Node] = []      # free these if the batch is aborted
	var results := []
	var moved := {}  # Node -> true: its transform changes in this batch

	func find(path: Variant) -> Node:
		var p := str(path if path != null else ".")
		if p.begins_with(String(root.name) + "/"):
			p = p.substr(String(root.name).length() + 1)
		if removed.has(p):
			return null
		if pending.has(p):
			return pending[p]
		var n := SU.resolve(root, p)
		if n != null:
			for r in removed:
				var rn := SU.resolve(root, r)
				if rn and (rn == n or rn.is_ancestor_of(n)):
					return null
		return n

	func path_of(n: Node) -> String:
		for k in pending:
			if pending[k] == n:
				return k
		return SU.rel_path(root, n)

	func is_pending(n: Node) -> bool:
		return pending.values().has(n)


func edit(args: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"error": "no scene is open. Use scene_open or scene_create first."}
	var plan := Plan.new()
	plan.root = root
	var ops: Array = args.ops
	for i in ops.size():
		var op: Variant = ops[i]
		if not (op is Dictionary):
			return _abort(plan, i, "each op must be an object")
		var err := _plan_op(plan, op)
		if err != "":
			return _abort(plan, i, err)

	if args.get("dry_run", false):
		_abort(plan, 0, "")
		return {"dry_run": true, "would_apply": plan.results, "note": "nothing was changed"}

	var label := "AI: " + str(args.get("description", "%d edit(s)" % ops.size())).left(80)
	if args.get("save", false) and root.scene_file_path != "":
		var cerr: String = ctx.checkpoint(root.scene_file_path)
		if cerr != "":
			_abort(plan, 0, "")
			return {"error": cerr + ". Nothing was changed."}
	ctx.checkpoint_scene(root)
	var ur: EditorUndoRedoManager = ctx.undo
	ur.create_action(label, UndoRedo.MERGE_DISABLE, root)
	for step in plan.steps:
		step.call(ur)
	ur.commit_action()

	var problems := []
	for check in plan.checks:
		var msg: String = check.call()
		if msg != "":
			problems.append(msg)
	var out := {"applied": plan.results, "undo_label": label}
	if not problems.is_empty():
		out["error"] = "applied, but some values did not stick (the engine changed or rejected them): %s. Use `undo` to revert." % "; ".join(problems)
	if args.get("save", false):
		var e := EditorInterface.save_scene()
		out["saved"] = e == OK
		if e != OK:
			out["save_error"] = error_string(e)
	ctx.journal.record("edit", label.substr(4), plan.results)
	return out


func _abort(plan: Plan, index: int, msg: String) -> Dictionary:
	for n in plan.created:
		if is_instance_valid(n) and n.get_parent() == null:
			n.queue_free()
	return {"error": "op #%d: %s. Nothing was changed." % [index, msg.trim_suffix(".")]}


func _plan_op(plan: Plan, op: Dictionary) -> String:
	match str(op.get("op", "")):
		"add": return _plan_add(plan, op)
		"instance": return _plan_instance(plan, op)
		"set": return _plan_set(plan, op)
		"remove": return _plan_remove(plan, op)
		"rename": return _plan_rename(plan, op)
		"move": return _plan_move(plan, op)
		"attach_script": return _plan_script(plan, op)
		"connect": return _plan_connect(plan, op, true)
		"disconnect": return _plan_connect(plan, op, false)
		"group": return _plan_group(plan, op)
		"snap": return _plan_snap(plan, op)
		"align": return _plan_align(plan, op, false)
		"distribute": return _plan_align(plan, op, true)
		"frame": return _plan_frame(plan, op)
		"bake_navigation": return _plan_bake_nav(plan, op)
	return "unknown op '%s'" % op.get("op")


func _need(op: Dictionary, keys: Array) -> String:
	for k in keys:
		if not op.has(k):
			return "'%s' op needs '%s'" % [op.op, k]
	return ""


func _get_node(plan: Plan, path: Variant) -> Variant:
	var n := plan.find(path)
	if n == null:
		return SU.not_found(plan.root, path)
	return n


func _check_owned(plan: Plan, n: Node, what: String) -> String:
	if n == plan.root or plan.is_pending(n) or n.owner == plan.root:
		return ""
	return "cannot %s '%s': it belongs to the instanced scene '%s'. Edit that scene instead, or set properties on the instance root" % [what, plan.path_of(n), n.owner.scene_file_path if n.owner else "?"]


func _instantiate_type(type: String) -> Variant:
	if ClassDB.class_exists(type):
		if not ClassDB.is_parent_class(type, "Node"):
			return "'%s' is not a Node type" % type
		if not ClassDB.can_instantiate(type):
			return "'%s' is abstract; pick a concrete subclass" % type
		return ClassDB.instantiate(type)
	for g in ProjectSettings.get_global_class_list():
		if String(g["class"]) == type:
			var s: Script = load(g.path)
			if s == null or not _compiles(s):
				return "script class '%s' (%s) has errors; fix it first (script_check)" % [type, g.path]
			# Like the editor: instantiate the native base type, then attach the script.
			var base := String(s.get_instance_base_type())
			if not ClassDB.is_parent_class(base, "Node"):
				return "'%s' is not a Node" % type
			var obj: Node = ClassDB.instantiate(base)
			obj.set_script(s)
			return obj
	var renamed: String = preload("res://addons/current_ai/tools/inspect_tools.gd").GODOT3_RENAMES.get(type, "")
	if renamed != "":
		return "'%s' is a Godot 3 class; use %s" % [type, renamed]
	var guess := SU.closest(type, Array(ClassDB.get_inheriters_from_class("Node")))
	return "unknown node type '%s'%s" % [type, (". Did you mean '%s'?" % guess) if guess != "" else ""]


## In the editor, non-@tool scripts report can_instantiate()==false, so compile a copy instead.
func _compiles(s: Script) -> bool:
	if not (s is GDScript):
		return true
	var copy := GDScript.new()
	copy.source_code = ScriptTools.compilable_source(s.source_code, s.resource_path)
	return copy.reload() == OK


func _check_name(plan: Plan, parent: Node, name: String) -> String:
	if name == "" or name.validate_node_name() != name:
		return "invalid node name '%s' (no . : @ / \" %% allowed)" % name
	if parent.has_node(NodePath(name)) and not plan.removed.has(_join(plan.path_of(parent), name)):
		return "'%s' already has a child named '%s'" % [plan.path_of(parent), name]
	if plan.pending.has(_join(plan.path_of(parent), name)):
		return "a node named '%s' is already being added under '%s'" % [name, plan.path_of(parent)]
	return ""


static func _join(parent_path: String, name: String) -> String:
	return name if parent_path == "." else parent_path + "/" + name


func _plan_add(plan: Plan, op: Dictionary) -> String:
	var e := _need(op, ["type"])
	if e != "":
		return e
	var parent: Variant = _get_node(plan, op.get("parent", "."))
	if parent is String:
		return parent
	var made: Variant = _instantiate_type(str(op.type))
	if made is String:
		return made
	var node: Node = made
	plan.created.append(node)
	var name := str(op.get("name", op.type))
	e = _check_name(plan, parent, name)
	if e != "":
		return e
	node.name = name
	return _attach_new(plan, parent, node, op, name)


func _plan_instance(plan: Plan, op: Dictionary) -> String:
	var e := _need(op, ["scene"])
	if e != "":
		return e
	var sp := Paths.sanitize(op.scene, ["tscn", "scn"])
	if not sp.ok:
		return sp.error
	if sp.path == plan.root.scene_file_path:
		return "a scene can't contain itself"
	if not ResourceLoader.exists(sp.path):
		return "scene not found: %s" % sp.path
	var ps: PackedScene = load(sp.path)
	if ps == null or not ps.can_instantiate():
		return "can't instantiate %s" % sp.path
	var parent: Variant = _get_node(plan, op.get("parent", "."))
	if parent is String:
		return parent
	var node := ps.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	plan.created.append(node)
	var name := str(op.get("name", node.name))
	e = _check_name(plan, parent, name)
	if e != "":
		return e
	node.name = name
	return _attach_new(plan, parent, node, op, name)


func _attach_new(plan: Plan, parent: Node, node: Node, op: Dictionary, name: String) -> String:
	# Set properties directly on the fresh node (it's discarded on undo anyway).
	var props: Dictionary = op.get("properties", {})
	for prop in props:
		var r := _convert(node, prop, props[prop])
		if not r.ok:
			return "%s.%s: %s" % [name, prop, r.error]
		_apply_value(node, prop, r.value)
		if not Values.same(_read_value(node, prop), r.value):
			return "%s.%s: the engine did not accept %s (it holds %s)" % [name, prop, JSON.stringify(props[prop]), Values.to_json(_read_value(node, prop))]
	var path := _join(plan.path_of(parent), name)
	var root := plan.root
	var index := int(op.get("index", -1))
	if plan.is_pending(parent):
		parent.add_child(node, true)
		if index >= 0:
			parent.move_child(node, mini(index, parent.get_child_count() - 1))
		plan.steps.append(func(ur):
			ur.add_do_method(node, "set_owner", root))
	else:
		plan.steps.append(func(ur):
			ur.add_do_method(parent, "add_child", node, true)
			if index >= 0:
				ur.add_do_method(parent, "move_child", node, index)
			ur.add_do_method(node, "set_owner", root)
			ur.add_do_reference(node)
			ur.add_undo_method(parent, "remove_child", node))
	plan.pending[path] = node
	plan.checks.append(func() -> String:
		if not node.is_inside_tree() or node.get_parent() != parent:
			return "%s was not added" % path
		if node.owner != root:
			return "%s has no owner (would not be saved)" % path
		return "")
	plan.results.append({"op": op.op, "path": path, "type": node.get_class()})
	return ""


func _convert(node: Object, prop: String, value: Variant) -> Dictionary:
	var base := prop.split(":")[0]
	if base == "script":
		return {"ok": false, "error": "use the attach_script op to change scripts"}
	var info := SU.property_info(node, base)
	if info.is_empty():
		var guess := SU.closest(base, SU.property_names(node))
		return {"ok": false, "error": "%s has no property '%s'%s. Check with `api`." % [node.get_class(), base, (" — did you mean '%s'?" % guess) if guess != "" else ""]}
	if prop.contains(":"):
		var current: Variant = node.get_indexed(NodePath(prop))
		var t := typeof(current)
		var hint: String = current.get_class() if current is Object else ""
		if current == null:
			var parent_val: Variant = node.get_indexed(NodePath(prop.rsplit(":", true, 1)[0]))
			if parent_val == null:
				return {"ok": false, "error": "'%s' is empty, so '%s' can't be set yet. Set '%s' first (e.g. \"new:CircleShape2D\")" % [prop.rsplit(":", true, 1)[0], prop, prop.rsplit(":", true, 1)[0]]}
			t = TYPE_NIL
		return Values.from_json(value, t, hint)
	if info.type == TYPE_INT and info.hint == PROPERTY_HINT_ENUM and value is String and not value.is_valid_int():
		var opts: PackedStringArray = info.hint_string.split(",")
		for i in opts.size():
			var parts := opts[i].split(":")
			if parts[0].strip_edges().to_lower() == value.to_lower():
				return {"ok": true, "value": int(parts[1]) if parts.size() > 1 else i}
		return {"ok": false, "error": "'%s' is not a valid option. Options: %s" % [value, info.hint_string]}
	return Values.from_json(value, info.type, info.get("class_name", ""))


func _apply_value(node: Object, prop: String, v: Variant) -> void:
	if prop.contains(":"):
		node.set_indexed(NodePath(prop), v)
	else:
		node.set(prop, v)


func _read_value(node: Object, prop: String) -> Variant:
	return node.get_indexed(NodePath(prop)) if prop.contains(":") else node.get(prop)


func _plan_set(plan: Plan, op: Dictionary) -> String:
	var e := _need(op, ["node", "properties"])
	if e != "":
		return e
	var n: Variant = _get_node(plan, op.node)
	if n is String:
		return n
	var node: Node = n
	if not (op.properties is Dictionary) or op.properties.is_empty():
		return "'properties' must be a non-empty object"
	var applied := {}
	for prop in op.properties:
		if node is Node3D and str(prop).get_slice(":", 0) in TRANSFORM_PROPS:
			plan.moved[node] = true
		var r := _convert(node, prop, op.properties[prop])
		if not r.ok:
			return "%s.%s: %s" % [plan.path_of(node), prop, r.error]
		var value: Variant = r.value
		if plan.is_pending(node):
			_apply_value(node, prop, value)
			if not Values.same(_read_value(node, prop), value):
				return "%s.%s: the engine did not accept the value" % [plan.path_of(node), prop]
		else:
			var old: Variant = _read_value(node, prop)
			# Sub-resources: duplicate-on-write is the user's choice; we edit in place like the inspector.
			if prop.contains(":"):
				plan.steps.append(func(ur):
					ur.add_do_method(node, "set_indexed", NodePath(prop), value)
					ur.add_undo_method(node, "set_indexed", NodePath(prop), old))
			else:
				plan.steps.append(func(ur):
					ur.add_do_property(node, prop, value)
					ur.add_undo_property(node, prop, old))
			var label := "%s.%s" % [plan.path_of(node), prop]
			plan.checks.append(func() -> String:
				var now: Variant = _read_value(node, prop)
				return "" if Values.same(now, value) else "%s is %s, expected %s" % [label, Values.to_json(now), Values.to_json(value)])
		applied[prop] = Values.to_json(value)
	plan.results.append({"op": "set", "path": plan.path_of(node), "values": applied})
	return ""


func _plan_remove(plan: Plan, op: Dictionary) -> String:
	var e := _need(op, ["node"])
	if e != "":
		return e
	var n: Variant = _get_node(plan, op.node)
	if n is String:
		return n
	var node: Node = n
	if node == plan.root:
		return "can't remove the scene root"
	e = _check_owned(plan, node, "remove")
	if e != "":
		return e
	var path := plan.path_of(node)
	if plan.is_pending(node):
		return "'%s' was added in this same batch; just don't add it" % path
	var parent := node.get_parent()
	var idx := node.get_index()
	var root := plan.root
	var owned: Array[Node] = []
	_collect_owned(node, root, owned)
	plan.steps.append(func(ur):
		ur.add_do_method(parent, "remove_child", node)
		ur.add_undo_method(parent, "add_child", node, true)
		ur.add_undo_method(parent, "move_child", node, idx)
		for o in owned:
			ur.add_undo_method(o, "set_owner", root)
		ur.add_undo_reference(node))
	plan.removed[path] = true
	plan.checks.append(func() -> String:
		return "" if node.get_parent() == null else "%s is still in the tree" % path)
	plan.results.append({"op": "remove", "path": path})
	return ""


func _collect_owned(n: Node, root: Node, out: Array[Node]) -> void:
	if n.owner == root:
		out.append(n)
	for c in n.get_children():
		_collect_owned(c, root, out)


func _plan_rename(plan: Plan, op: Dictionary) -> String:
	var e := _need(op, ["node", "name"])
	if e != "":
		return e
	var n: Variant = _get_node(plan, op.node)
	if n is String:
		return n
	var node: Node = n
	var new_name := str(op.name)
	var old_path := plan.path_of(node)
	if node != plan.root:
		e = _check_name(plan, node.get_parent(), new_name)
		if e != "":
			return e
	if plan.is_pending(node):
		return "rename '%s' by giving it the right name in its add op" % old_path
	var old := String(node.name)
	plan.steps.append(func(ur):
		ur.add_do_property(node, "name", new_name)
		ur.add_undo_property(node, "name", old))
	plan.checks.append(func() -> String:
		return "" if String(node.name) == new_name else "rename of %s did not stick (now '%s')" % [old_path, node.name])
	var new_path := "." if node == plan.root else _join(plan.path_of(node.get_parent()), new_name)
	plan.results.append({"op": "rename", "from": old_path, "path": new_path})
	return ""


func _plan_move(plan: Plan, op: Dictionary) -> String:
	var e := _need(op, ["node"])
	if e != "":
		return e
	var n: Variant = _get_node(plan, op.node)
	if n is String:
		return n
	var node: Node = n
	if node == plan.root:
		return "can't move the scene root"
	if plan.is_pending(node):
		return "set the parent/index of '%s' in its add op instead" % plan.path_of(node)
	e = _check_owned(plan, node, "move")
	if e != "":
		return e
	var old_parent := node.get_parent()
	var old_idx := node.get_index()
	var new_parent: Node = old_parent
	if op.has("parent"):
		var p: Variant = _get_node(plan, op.parent)
		if p is String:
			return p
		new_parent = p
		if plan.is_pending(new_parent):
			return "can't move an existing node under a node added in the same batch; split into two edit calls"
		if new_parent == node or node.is_ancestor_of(new_parent):
			return "can't move '%s' into its own subtree" % plan.path_of(node)
		if new_parent != old_parent:
			e = _check_name(plan, new_parent, String(node.name))
			if e != "":
				return e
	var idx := int(op.get("index", -1))
	plan.steps.append(func(ur):
		if new_parent != old_parent:
			ur.add_do_method(node, "reparent", new_parent, true)
		if idx >= 0:
			ur.add_do_method(new_parent, "move_child", node, idx)
		if new_parent != old_parent:
			ur.add_undo_method(node, "reparent", old_parent, true)
		ur.add_undo_method(old_parent, "move_child", node, old_idx))
	var dest := _join(plan.path_of(new_parent), String(node.name))
	plan.checks.append(func() -> String:
		return "" if node.get_parent() == new_parent else "move of %s did not happen" % dest)
	plan.results.append({"op": "move", "path": dest})
	return ""


func _plan_script(plan: Plan, op: Dictionary) -> String:
	var e := _need(op, ["node", "script"])
	if e != "":
		return e
	var n: Variant = _get_node(plan, op.node)
	if n is String:
		return n
	var node: Node = n
	e = _check_owned(plan, node, "change the script of")
	if e != "":
		return e
	var script: Script = null
	if op.script != null:
		var sp := Paths.sanitize(op.script, ["gd", "cs", "gdshader"] as PackedStringArray)
		if not sp.ok:
			return sp.error
		if not ResourceLoader.exists(sp.path):
			return "script not found: %s (create it with script_write first)" % sp.path
		script = load(sp.path)
		if script == null or not (script is Script):
			return "%s is not a script" % sp.path
		if not _compiles(script):
			return "%s has errors and can't be attached; run script_check on it" % sp.path
		var base := script.get_instance_base_type()
		if base != &"" and not node.is_class(base):
			return "%s extends %s, but '%s' is a %s" % [sp.path, base, plan.path_of(node), node.get_class()]
	if plan.is_pending(node):
		node.set_script(script)
	else:
		var old: Variant = node.get_script()
		plan.steps.append(func(ur):
			ur.add_do_property(node, "script", script)
			ur.add_undo_property(node, "script", old))
	var label := plan.path_of(node)
	plan.checks.append(func() -> String:
		return "" if node.get_script() == script else "script on %s did not change" % label)
	plan.results.append({"op": "attach_script", "path": label, "script": script.resource_path if script else null})
	return ""


func _plan_connect(plan: Plan, op: Dictionary, do_connect: bool) -> String:
	var e := _need(op, ["node", "signal", "target", "method"])
	if e != "":
		return e
	var a: Variant = _get_node(plan, op.node)
	if a is String:
		return a
	var b: Variant = _get_node(plan, op.target)
	if b is String:
		return b
	var src: Node = a
	var dst: Node = b
	var sig := str(op.signal)
	var method := str(op.method)
	if not src.has_signal(sig):
		var sigs := src.get_signal_list().map(func(s): return s.name)
		var guess := SU.closest(sig, sigs)
		return "%s (%s) has no signal '%s'%s" % [plan.path_of(src), src.get_class(), sig, (". Did you mean '%s'?" % guess) if guess != "" else ""]
	var callable := Callable(dst, method)
	var already := src.is_connected(sig, callable)
	if do_connect and already:
		return "%s.%s is already connected to %s.%s" % [plan.path_of(src), sig, plan.path_of(dst), method]
	if not do_connect and not already:
		return "%s.%s is not connected to %s.%s" % [plan.path_of(src), sig, plan.path_of(dst), method]
	var warn := ""
	if do_connect and not dst.has_method(method):
		warn = "target has no method '%s' yet — add `func %s(...)` to its script or the game will error when the signal fires" % [method, method]
	var flags := CONNECT_PERSIST
	if plan.is_pending(src) and do_connect:
		src.connect(sig, callable, flags)
	else:
		plan.steps.append(func(ur):
			if do_connect:
				ur.add_do_method(src, "connect", sig, callable, flags)
				ur.add_undo_method(src, "disconnect", sig, callable)
			else:
				ur.add_do_method(src, "disconnect", sig, callable)
				ur.add_undo_method(src, "connect", sig, callable, flags))
	plan.checks.append(func() -> String:
		return "" if src.is_connected(sig, callable) == do_connect else "signal %s was not %s" % [sig, "connected" if do_connect else "disconnected"])
	var res := {"op": op.op, "from": plan.path_of(src), "signal": sig, "to": plan.path_of(dst), "method": method}
	if warn != "":
		res["warning"] = warn
	plan.results.append(res)
	return ""


func _plan_group(plan: Plan, op: Dictionary) -> String:
	var e := _need(op, ["node", "group"])
	if e != "":
		return e
	var n: Variant = _get_node(plan, op.node)
	if n is String:
		return n
	var node: Node = n
	var g := str(op.group)
	var rem: bool = op.get("remove", false)
	if plan.is_pending(node):
		if rem:
			node.remove_from_group(g)
		else:
			node.add_to_group(g, true)
	else:
		plan.steps.append(func(ur):
			if rem:
				ur.add_do_method(node, "remove_from_group", g)
				ur.add_undo_method(node, "add_to_group", g, true)
			else:
				ur.add_do_method(node, "add_to_group", g, true)
				ur.add_undo_method(node, "remove_from_group", g))
	plan.checks.append(func() -> String:
		return "" if node.is_in_group(g) != rem else "group change on %s did not stick" % node.name)
	plan.results.append({"op": "group", "path": plan.path_of(node), "group": g, "removed": rem})
	return ""


# --------------------------------------------------------------------------- scenes

func scene_create(args: Dictionary) -> Dictionary:
	var sp := Paths.sanitize(args.path, ["tscn", "scn"])
	if not sp.ok:
		return {"error": sp.error}
	var path: String = sp.path
	if FileAccess.file_exists(path) and not args.get("overwrite", false):
		return {"error": "%s already exists. Open it with scene_open, or pass overwrite=true." % path}
	var made: Variant = _instantiate_type(str(args.root_type))
	if made is String:
		return {"error": made}
	var root: Node = made
	root.name = str(args.get("root_name", path.get_file().get_basename().to_pascal_case()))
	var ps := PackedScene.new()
	var e := ps.pack(root)
	root.free()
	if e != OK:
		return {"error": "pack failed: %s" % error_string(e)}
	var cerr: String = ctx.checkpoint(path)
	if cerr != "":
		return {"error": cerr}
	Paths.ensure_dir(path)
	e = ResourceSaver.save(ps, path)
	if e != OK:
		return {"error": "save failed: %s" % error_string(e)}
	EditorInterface.get_resource_filesystem().update_file(path)
	if path in EditorInterface.get_open_scenes():
		# Overwriting a scene that is open: show the new file, not the old copy in memory.
		EditorInterface.reload_scene_from_path(path)
	EditorInterface.open_scene_from_path(path)
	await ctx.plugin.get_tree().process_frame
	var opened := EditorInterface.get_edited_scene_root()
	ctx.journal.record("scene_create", path)
	if opened != null and opened.scene_file_path == path and opened.get_child_count() > 0:
		return {"error": "overwrote %s but the editor still shows its old contents; close that scene and try again" % path}
	if opened == null or opened.scene_file_path != path:
		return {"error": "created %s but the editor did not open it" % path}
	return {"created": path, "root": {"name": String(opened.name), "type": opened.get_class()}}


func scene_open(args: Dictionary) -> Dictionary:
	var sp := Paths.sanitize(args.path, ["tscn", "scn"])
	if not sp.ok:
		return {"error": sp.error}
	if not ResourceLoader.exists(sp.path):
		return {"error": "scene not found: %s" % sp.path}
	EditorInterface.open_scene_from_path(sp.path)
	await ctx.plugin.get_tree().process_frame
	var root := EditorInterface.get_edited_scene_root()
	if root == null or root.scene_file_path != sp.path:
		return {"error": "the editor did not open %s (is it a valid scene? check `logs`)" % sp.path}
	return {"opened": sp.path, "root": {"name": String(root.name), "type": root.get_class()}}


func scene_save(args: Dictionary) -> Dictionary:
	if args.get("all", false):
		for p in EditorInterface.get_open_scenes():
			var cerr: String = ctx.checkpoint(p)
			if cerr != "":
				return {"error": cerr}
		EditorInterface.save_all_scenes()
		return {"saved": Array(EditorInterface.get_open_scenes())}
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"error": "no scene is open"}
	if root.scene_file_path == "":
		return {"error": "scene has never been saved; use scene_create for new scenes"}
	var cerr: String = ctx.checkpoint(root.scene_file_path)
	if cerr != "":
		return {"error": cerr}
	var e := EditorInterface.save_scene()
	if e != OK:
		return {"error": "save failed: %s" % error_string(e)}
	return {"saved": root.scene_file_path}


func undo(_args: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"error": "no scene is open"}
	var ur: EditorUndoRedoManager = ctx.undo
	var ids := [ur.get_object_history_id(root), EditorUndoRedoManager.GLOBAL_HISTORY]
	for id in ids:
		var h := ur.get_history_undo_redo(id)
		if h == null or not h.has_undo():
			continue
		var name := h.get_current_action_name()
		if not name.begins_with("AI: "):
			return {"error": "the latest change ('%s') was made by the developer, not the AI; refusing to undo it" % name}
		h.undo()
		ctx.journal.record("undo", name)
		return {"undone": name}
	return {"error": "nothing to undo"}


# --------------------------------------------------------------------------- 3D helpers
# Each computes a new transform from the scene as it stands, then plans it as an
# ordinary `set`, so it is validated, read back and undone like any other edit.

const TRANSFORM_PROPS := ["position", "rotation", "rotation_degrees", "scale", "transform", "basis", "quaternion",
	"global_position", "global_rotation", "global_rotation_degrees", "global_transform", "global_basis"]


## 3D helpers measure the scene as it stands before the batch, so a node whose
## transform already changes earlier in the same batch would be measured wrongly.
func _placed(plan: Plan, path: Variant, what: String) -> Variant:
	var n: Variant = _get_node(plan, path)
	if n is String:
		return n
	if not n is Node3D:
		return "%s is a %s, not a Node3D" % [path, n.get_class()]
	if plan.is_pending(n) or not n.is_inside_tree():
		return "%s works on nodes already in the scene: add '%s' in one edit, then %s it in the next" % [what, path, what]
	if plan.moved.has(n):
		return "%s was already moved earlier in this batch, and %s measures the scene as it was before the batch: put this %s in a separate edit" % [path, what, what]
	return n


func _set_global(plan: Plan, n: Node3D, xf: Transform3D, op_name: String, extra: Dictionary) -> String:
	var parent_xf: Transform3D = n.get_parent().global_transform if n.get_parent() is Node3D else Transform3D.IDENTITY
	var local := parent_xf.affine_inverse() * xf
	var props := {"position": var_to_str(local.origin)} if local.basis.is_equal_approx(n.transform.basis) else {"transform": var_to_str(local)}
	var e := _plan_set(plan, {"op": "set", "node": plan.path_of(n), "properties": props})
	if e != "":
		return e
	var r: Dictionary = plan.results.pop_back()
	r["op"] = op_name
	r.merge(extra)
	plan.results.append(r)
	return ""


func _plan_snap(plan: Plan, op: Dictionary) -> String:
	var n: Variant = _placed(plan, op.get("node", ""), "snap")
	if n is String:
		return n
	var S := Spatial.new(plan.root)
	if not S.has_geometry(n):
		return "%s has no visible geometry to rest on anything" % plan.path_of(n)
	var top: float = S.support_height(n)
	if is_nan(top):
		return "there is no surface below %s to snap to" % plan.path_of(n)
	var dy: float = top + float(op.get("offset", 0.0)) - S.bounds_of(n).position.y
	var xf: Transform3D = n.global_transform
	xf.origin.y += dy
	return _set_global(plan, n, xf, "snap", {"moved_y": Spatial._r(dy)})


func _plan_align(plan: Plan, op: Dictionary, distribute: bool) -> String:
	var e := _need(op, ["nodes", "axis"])
	if e != "":
		return e
	var what := "distribute" if distribute else "align"
	var nodes := []
	for p in op.nodes:
		var n: Variant = _placed(plan, p, what)
		if n is String:
			return n
		nodes.append(n)
	if nodes.size() < (3 if distribute else 2):
		return "%s needs at least %d nodes" % [what, 3 if distribute else 2]
	var ax: int = {"x": 0, "y": 1, "z": 2}.get(str(op.axis), -1)
	if ax < 0:
		return "axis must be x, y or z"
	var S := Spatial.new(plan.root)
	var boxes := nodes.map(func(n): return S.bounds_of(n))
	var targets := []
	if distribute:
		var a: float = boxes[0].get_center()[ax]
		var b: float = boxes[-1].get_center()[ax]
		for i in nodes.size():
			targets.append(lerpf(a, b, float(i) / (nodes.size() - 1)) - boxes[i].get_center()[ax])
	else:
		var side := str(op.get("to", "min"))
		var ref: AABB = boxes[0]
		if op.has("of"):
			var o: Variant = _placed(plan, op.of, what)
			if o is String:
				return o
			ref = S.bounds_of(o)
		var pick := func(b: AABB) -> float:
			match side:
				"max": return b.end[ax]
				"center": return b.get_center()[ax]
			return b.position[ax]
		var goal: float = pick.call(ref)
		for b in boxes:
			targets.append(goal - pick.call(b))
	for i in nodes.size():
		if absf(targets[i]) < 1e-6:
			continue
		var xf: Transform3D = nodes[i].global_transform
		xf.origin[ax] += targets[i]
		e = _set_global(plan, nodes[i], xf, what, {"moved": Spatial._r(targets[i]), "axis": op.axis})
		if e != "":
			return e
	return ""


const VIEW_DIRS := {"front": Vector3(0, 0, 1), "back": Vector3(0, 0, -1), "left": Vector3(-1, 0, 0), "right": Vector3(1, 0, 0),
	"top": Vector3(0, 1, 0.0001), "three_quarter": Vector3(1, 0.8, 1)}


func _plan_frame(plan: Plan, op: Dictionary) -> String:
	var e := _need(op, ["node", "of"])
	if e != "":
		return e
	var cam: Variant = _placed(plan, op.node, "frame")
	if cam is String:
		return cam
	if not cam is Camera3D:
		return "frame needs a Camera3D, %s is a %s" % [op.node, cam.get_class()]
	var target: Variant = _placed(plan, op.of, "frame")
	if target is String:
		return target
	var view := str(op.get("view", "three_quarter"))
	if not VIEW_DIRS.has(view):
		return "view must be one of %s" % ", ".join(VIEW_DIRS.keys())
	var b: AABB = Spatial.new(plan.root).bounds_of(target)
	var xf := frame_transform(b, VIEW_DIRS[view], cam.fov, float(op.get("margin", 1.2)))
	return _set_global(plan, cam, xf, "frame", {"view": view, "distance": Spatial._r(xf.origin.distance_to(b.get_center()))})


## Where a camera with vertical `fov` should stand to see all of `b` from direction `dir`.
## Camera transform looking along -`dir` at `b`, placed so that all eight corners
## fit a vertical field of view `fov` (degrees) at `aspect` (width / height) with
## `margin` extra room (1.0 = touching the edges), and centred in the picture: the
## camera slides sideways in its own plane, so a near corner does not push the far
## side into a corner of the frame.
static func frame_transform(b: AABB, dir: Vector3, fov: float, margin: float, aspect := 16.0 / 9.0) -> Transform3D:
	var d := dir.normalized()
	var up := Vector3.UP if absf(d.dot(Vector3.UP)) < 0.99 else Vector3(0, 0, -1)
	var c := b.get_center()
	var basis := Basis.looking_at(-d, up)
	var tv := tan(deg_to_rad(fov) * 0.5)
	var th := tv * aspect
	var pts: Array[Vector3] = []
	for i in 8:
		pts.append(basis.inverse() * (b.get_endpoint(i) - c))  # x right, y up, z towards the camera
	var shift := Vector2.ZERO
	var dist := 0.05
	for it in 6:
		dist = 0.05
		for p in pts:
			dist = maxf(dist, p.z + absf(p.x - shift.x) / th)
			dist = maxf(dist, p.z + absf(p.y - shift.y) / tv)
		# Where the corners land on screen (-1..1); move the camera to centre them.
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for p in pts:
			var depth := maxf(dist - p.z, 0.001)
			var s := Vector2((p.x - shift.x) / depth / th, (p.y - shift.y) / depth / tv)
			lo = lo.min(s)
			hi = hi.max(s)
		var mid := (lo + hi) * 0.5
		if mid.length() < 0.002:
			break
		shift += Vector2(mid.x * th, mid.y * tv) * (dist - (pts.reduce(func(a, p): return a + p.z, 0.0) / 8.0))
	var far := dist * maxf(margin, 0.5)
	return Transform3D(basis, c + basis.x * shift.x + basis.y * shift.y + d * far)


func _plan_bake_nav(plan: Plan, op: Dictionary) -> String:
	var n: Variant = _placed(plan, op.get("node", ""), "bake_navigation")
	if n is String:
		return n
	if not n is NavigationRegion3D:
		return "bake_navigation needs a NavigationRegion3D, %s is a %s" % [op.node, n.get_class()]
	var old: NavigationMesh = n.navigation_mesh
	var nm: NavigationMesh = old.duplicate() if old else NavigationMesh.new()
	nm.clear_polygons()
	nm.vertices = PackedVector3Array()
	var agent: Dictionary = op.get("agent", {})
	nm.agent_height = float(agent.get("height", nm.agent_height))
	nm.agent_radius = float(agent.get("radius", nm.agent_radius))
	nm.agent_max_climb = float(agent.get("climb", nm.agent_max_climb))
	nm.agent_max_slope = float(agent.get("slope", nm.agent_max_slope))
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_BOTH
	var parse_root: Node = plan.root if str(op.get("source", "children")) == "scene" else n
	nm.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_ROOT_NODE_CHILDREN
	var src := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nm, src, parse_root)
	if not src.has_data():
		return "found no geometry to bake under %s (put the floor and walls under the region, or use source: scene)" % plan.path_of(parse_root)
	NavigationServer3D.bake_from_source_geometry_data(nm, src)
	if nm.get_polygon_count() == 0:
		return "baking produced an empty navigation mesh: nothing is walkable for an agent %.2f m tall and %.2f m wide" % [nm.agent_height, nm.agent_radius * 2]
	plan.steps.append(func(ur):
		ur.add_do_property(n, "navigation_mesh", nm)
		ur.add_undo_property(n, "navigation_mesh", old))
	plan.results.append({"op": "bake_navigation", "path": plan.path_of(n), "polygons": nm.get_polygon_count(),
		"agent": {"height": snappedf(nm.agent_height, 0.001), "radius": snappedf(nm.agent_radius, 0.001),
			"climb": snappedf(nm.agent_max_climb, 0.001), "slope": snappedf(nm.agent_max_slope, 0.01)}})
	return ""
