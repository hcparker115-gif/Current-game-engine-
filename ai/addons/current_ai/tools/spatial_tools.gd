@tool
extends RefCounted
## `spatial`: read-only measurement and queries on the edited 3D scene. Experimental.
## The maths lives in core/spatial.gd; this module parses arguments, resolves nodes
## and turns the answers into compact JSON (metres, [x, y, z], degrees).

const Spatial := preload("res://addons/current_ai/core/spatial.gd")
const Values := preload("res://addons/current_ai/core/values.gd")
const SU := preload("res://addons/current_ai/core/scene_util.gd")

const FIELDS := ["transform", "global", "bounds", "mesh", "collision", "camera", "light", "groups"]

var ctx


func _init(context) -> void:
	ctx = context


func tools() -> Array[Dictionary]:
	var vec := {"description": "[x, y, z] in metres, or \"Vector3(x, y, z)\"", "type": ["array", "string"], "items": {"type": "number"}}
	return [{
		"name": "spatial",
		"experimental": true,
		"description": "(Experimental) Measure and query the edited 3D scene. Units are metres, +Y is up, -Z is forward; vectors are [x, y, z]; angles are degrees. Read-only. Actions: inspect (Node3D nodes under `node` with `fields`: transform, global, bounds, mesh, collision, camera, light, groups; paged by `offset`/`limit`), measure (one node's size, or the distance and per-axis gap between `node` and `other`), ground (is `node` resting on something below it? resting / floating with gap / buried with depth / no_ground), overlap (surfaces crossing between the children of `node`, or the listed `nodes`), raycast (`from` -> `to`, against visible meshes or `using`: physics colliders), clearance (would a box `size` standing at `at` touch a collider? e.g. an agent in a doorway), reach (can an agent walk from `from` to `to` on the navigation mesh?), visible (fraction of `node` seen from `from`, or from camera `camera`, including whether it is in that camera's view). Answers say which geometry they used: 'mesh' (what you see) or 'physics' (what collides).",
		"inputSchema": {"type": "object", "properties": {
			"action": {"type": "string", "enum": ["inspect", "measure", "ground", "overlap", "raycast", "clearance", "reach", "visible"]},
			"node": {"type": "string", "description": "Node path relative to the scene root ('.' is the root)"},
			"other": {"type": "string", "description": "measure: second node"},
			"nodes": {"type": "array", "items": {"type": "string"}, "description": "overlap: objects to test against each other (default: the children of `node`)"},
			"fields": {"type": "array", "items": {"type": "string", "enum": FIELDS}, "description": "inspect: what to include (default transform, bounds)"},
			"max_depth": {"type": "integer", "description": "inspect: levels below `node` (default 3)"},
			"offset": {"type": "integer", "description": "inspect: skip this many nodes (paging)"},
			"limit": {"type": "integer", "description": "inspect: at most this many nodes (default 50, max 500)"},
			"from": vec, "to": vec, "at": vec,
			"size": vec.merged({"description": "clearance: box [width, height, depth] in metres"}),
			"yaw": {"type": "number", "description": "clearance: box rotation about +Y in degrees"},
			"camera": {"type": "string", "description": "visible: a Camera3D to look from"},
			"using": {"type": "string", "enum": ["mesh", "physics"], "description": "raycast: geometry to test (default mesh)"},
			"tolerance": {"type": "number", "description": "metres; contact closer than this counts as touching (default 0.001)"},
		}, "required": ["action"], "additionalProperties": false},
		"annotations": {"readOnlyHint": true},
		"handler": spatial,
	}]


func spatial(args: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"error": "no scene is open. Use scene_open or scene_create first."}
	if not root is Node3D:
		return {"error": "the edited scene's root is a %s, not a Node3D. `spatial` works on 3D scenes." % root.get_class()}
	var tol := float(args.get("tolerance", Spatial.DEFAULT_TOL))
	if tol < 0.0 or tol > 1.0:
		return {"error": "tolerance must be between 0 and 1 metre"}
	var r: Dictionary
	match str(args.action):
		"inspect": r = _inspect(root, args)
		"measure": r = _measure(root, args)
		"ground": r = _ground(root, args, tol)
		"overlap": r = _overlap(root, args, tol)
		"raycast": r = _raycast(root, args)
		"clearance": r = _clearance(root, args)
		"reach": r = _reach(root, args)
		"visible": r = _visible(root, args, tol)
		_: return {"error": "unknown action '%s'" % args.action}
	return _paths(root, r)


# ---------------------------------------------------------------- actions

func _inspect(root: Node, args: Dictionary) -> Dictionary:
	var start = _node(root, args.get("node", "."))
	if start is String:
		return {"error": start}
	var fields: Array = args.get("fields", ["transform", "bounds"])
	var limit := clampi(int(args.get("limit", 50)), 1, 500)
	var offset := maxi(0, int(args.get("offset", 0)))
	var max_depth := clampi(int(args.get("max_depth", 3)), 0, 64)
	var flat: Array[Node] = []
	_flatten(root, start, 0, max_depth, flat)
	var S := Spatial.new(root)
	var out := []
	for i in range(offset, mini(flat.size(), offset + limit)):
		out.append(_describe(root, flat[i], fields, S))
	var res := {"count": flat.size(), "offset": offset, "nodes": out, "units": "metres, degrees"}
	if fields.has("transform") or fields.has("bounds"):
		res["omitted"] = "rotation when 0,0,0 and scale when 1,1,1; bounds give min, max and size (centre = (min + max) / 2)"
	if offset + limit < flat.size():
		res["next_offset"] = offset + limit
	return res


func _flatten(root: Node, n: Node, depth: int, max_depth: int, out: Array[Node]) -> void:
	if n is Node3D:
		out.append(n)
	if depth >= max_depth:
		return
	for c in n.get_children():
		if c.owner == root or c == root:
			_flatten(root, c, depth + 1, max_depth, out)


func _describe(root: Node, n: Node3D, fields: Array, S) -> Dictionary:
	var d := {"path": SU.rel_path(root, n), "type": n.get_class()}
	if fields.has("transform"):
		d["position"] = Spatial._v(n.position)
		if not n.rotation_degrees.is_zero_approx():
			d["rotation"] = Spatial._v(n.rotation_degrees)
		if not n.scale.is_equal_approx(Vector3.ONE):
			d["scale"] = Spatial._v(n.scale)
	if fields.has("global"):
		d["global_position"] = Spatial._v(n.global_position)
		d["global_rotation"] = Spatial._v(n.global_rotation_degrees)
	if fields.has("bounds") and S.has_geometry(n):
		d["bounds"] = Spatial.aabb_json(S.bounds_of(n))
		d.bounds.erase("center")
	if fields.has("groups"):
		var g := Array(n.get_groups()).map(func(x): return String(x)).filter(func(x): return not x.begins_with("_"))
		if not g.is_empty():
			d["groups"] = g
	if fields.has("mesh"):
		var m := _mesh_summary(n)
		if not m.is_empty():
			d["mesh"] = m
	if fields.has("collision"):
		var c := _collision_summary(n)
		if not c.is_empty():
			d["collision"] = c
	if fields.has("camera") and n is Camera3D:
		d["camera"] = {"projection": ["perspective", "orthogonal", "frustum"][n.projection], "fov": n.fov, "size": n.size,
			"near": n.near, "far": n.far, "current": n.current}
	if fields.has("light") and n is Light3D:
		var l := {"kind": n.get_class().trim_suffix("3D").to_snake_case(), "energy": n.light_energy, "color": n.light_color.to_html(false),
			"shadows": n.shadow_enabled}
		if n is OmniLight3D:
			l["range"] = n.omni_range
		elif n is SpotLight3D:
			l["range"] = n.spot_range
			l["angle"] = n.spot_angle
		d["light"] = l
	return d


func _mesh_summary(n: Node) -> Dictionary:
	var mesh: Mesh = null
	if n is MeshInstance3D:
		mesh = n.mesh
	elif n is CSGShape3D and n.is_root_shape():
		var m: Array = n.get_meshes()
		mesh = m[1] if m.size() >= 2 else null
	if mesh == null:
		return {} if not n is MeshInstance3D else {"mesh": null}
	var surfaces := []
	var tris := 0
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var verts: int = arr[Mesh.ARRAY_VERTEX].size()
		var idx = arr[Mesh.ARRAY_INDEX]
		var t: int = (idx.size() if idx != null and idx.size() > 0 else verts) / 3
		tris += t
		var mat: Material = null
		if n is GeometryInstance3D and n.material_override:
			mat = n.material_override
		elif n is MeshInstance3D:
			mat = n.get_active_material(s)
		else:
			mat = mesh.surface_get_material(s)
		surfaces.append({"triangles": t, "vertices": verts, "material": Values.to_json(mat) if mat else null})
	var out := {"surfaces": surfaces, "triangles": tris}
	if mesh.resource_path != "" and not mesh.resource_path.contains("::"):
		out["resource"] = mesh.resource_path
	return out


func _collision_summary(n: Node) -> Dictionary:
	if n is CollisionObject3D:
		return {"body": n.get_class(), "layer": n.collision_layer, "mask": n.collision_mask}
	if n is CollisionShape3D:
		var s: Shape3D = n.shape
		if s == null:
			return {"shape": null, "disabled": n.disabled}
		var d := {"shape": s.get_class(), "disabled": n.disabled}
		if s is BoxShape3D:
			d["size"] = Spatial._v(s.size)
		elif s is SphereShape3D:
			d["radius"] = s.radius
		elif s is CapsuleShape3D or s is CylinderShape3D:
			d["radius"] = s.radius
			d["height"] = s.height
		return d
	if n is CSGShape3D and n.is_root_shape():
		return {"csg_collision": n.use_collision}
	return {}


func _measure(root: Node, args: Dictionary) -> Dictionary:
	var a = _node(root, args.get("node", "."))
	if a is String:
		return {"error": a}
	var S := Spatial.new(root)
	var ba: AABB = S.bounds_of(a)
	var out := {"node": a, "bounds": Spatial.aabb_json(ba), "geometry": "mesh"}
	if not S.has_geometry(a):
		out["note"] = "no visible geometry: bounds are the node's position"
	if not args.has("other"):
		return out
	var b = _node(root, args.other)
	if b is String:
		return {"error": b}
	var bb: AABB = S.bounds_of(b)
	var gap := Vector3(
		maxf(0.0, maxf(ba.position.x - bb.end.x, bb.position.x - ba.end.x)),
		maxf(0.0, maxf(ba.position.y - bb.end.y, bb.position.y - ba.end.y)),
		maxf(0.0, maxf(ba.position.z - bb.end.z, bb.position.z - ba.end.z)))
	out["other"] = b
	out["other_bounds"] = Spatial.aabb_json(bb)
	out["centre_distance"] = Spatial._r(ba.get_center().distance_to(bb.get_center()))
	out["gap"] = Spatial._v(gap)
	out["gap_distance"] = Spatial._r(gap.length())
	out["bounds_overlap"] = ba.intersects(bb)
	return out


func _ground(root: Node, args: Dictionary, tol: float) -> Dictionary:
	var n = _node(root, args.get("node", ""))
	if n is String:
		return {"error": n}
	var g: Dictionary = Spatial.new(root).ground(n, tol)
	if g.has("error"):
		return {"error": "%s %s" % [SU.rel_path(root, n), g.error]}
	g["node"] = n
	g["geometry"] = "mesh"
	g["tolerance"] = tol
	return g


func _overlap(root: Node, args: Dictionary, tol: float) -> Dictionary:
	var S := Spatial.new(root)
	var objs := []
	if args.has("nodes"):
		for p in args.nodes:
			var n = _node(root, p)
			if n is String:
				return {"error": n}
			objs.append(n)
	else:
		var parent = _node(root, args.get("node", "."))
		if parent is String:
			return {"error": parent}
		objs = parent.get_children().filter(func(c): return c is Node3D and S.has_geometry(c))
	if objs.size() > 200:
		return {"error": "%d objects: test at most 200 at once (pass `nodes`, or a smaller `node`)" % objs.size()}
	var r: Dictionary = S.overlaps(objs, tol)
	var pairs: Array = r.pairs.map(func(p): return {"a": p.a, "b": p.b, "at": Spatial._v(p.at), "overlap_size": Spatial._v(p.overlap_size)})
	var out := {"objects": objs.size(), "pairs": pairs, "geometry": "mesh", "tolerance": tol,
		"limitation": "surfaces that touch, or one object entirely inside another without surfaces crossing, are not reported"}
	if r.truncated:
		out["truncated"] = "some objects have too many triangles to test fully; results may be incomplete"
	return out


func _raycast(root: Node, args: Dictionary) -> Dictionary:
	var f = _vec(args, "from")
	var t = _vec(args, "to")
	if f is String or t is String:
		return {"error": f if f is String else t}
	var using := str(args.get("using", "mesh"))
	var hit: Dictionary
	if using == "physics":
		hit = Spatial.ray_physics(root.get_world_3d(), f, t)
	else:
		hit = Spatial.new(root).ray_mesh(f, t)
	if hit.is_empty():
		return {"hit": false, "geometry": using}
	return {"hit": true, "node": hit.node, "position": Spatial._v(hit.position), "normal": Spatial._v(hit.normal),
		"distance": Spatial._r(hit.distance), "geometry": using}


func _clearance(root: Node, args: Dictionary) -> Dictionary:
	var at = _vec(args, "at")
	var size = _vec(args, "size")
	if at is String or size is String:
		return {"error": at if at is String else size}
	if size.x <= 0 or size.y <= 0 or size.z <= 0:
		return {"error": "size must be positive in every axis"}
	var r := Spatial.clearance(root.get_world_3d(), at, size, float(args.get("yaw", 0.0)), float(args.get("tolerance", Spatial.DEFAULT_TOL)))
	r["geometry"] = "physics"
	r["note"] = "only colliders count: a mesh with no collision shape never blocks"
	return r


func _reach(root: Node, args: Dictionary) -> Dictionary:
	var f = _vec(args, "from")
	var t = _vec(args, "to")
	if f is String or t is String:
		return {"error": f if f is String else t}
	var r := Spatial.reach(root, f, t)
	if not r.has("error"):
		r["geometry"] = "navigation"
	return r


func _visible(root: Node, args: Dictionary, tol: float) -> Dictionary:
	var target = _node(root, args.get("node", ""))
	if target is String:
		return {"error": target}
	var S := Spatial.new(root)
	if not S.has_geometry(target):
		return {"error": "%s has no visible geometry" % SU.rel_path(root, target)}
	var eye: Vector3
	var out := {}
	if args.has("camera"):
		var cam = _node(root, args.camera)
		if cam is String:
			return {"error": cam}
		if not cam is Camera3D:
			return {"error": "%s is a %s, not a Camera3D" % [args.camera, cam.get_class()]}
		eye = cam.global_position
		var size := Vector2(ProjectSettings.get_setting("display/window/size/viewport_width", 1152), ProjectSettings.get_setting("display/window/size/viewport_height", 648))
		out["in_camera_view"] = Spatial.in_camera_view(cam, S.bounds_of(target).get_center(), size.x / size.y)
		out["camera"] = cam
	else:
		var e = _vec(args, "from")
		if e is String:
			return {"error": "give `from` or `camera`"}
		eye = e
	out.merge(S.visible(eye, target, tol))
	out["node"] = target
	out["geometry"] = "mesh"
	return out


# ---------------------------------------------------------------- helpers

func _node(root: Node, path: Variant) -> Variant:
	if path == null or str(path) == "":
		return "give a `node`"
	var n := SU.resolve(root, path)
	if n == null:
		return SU.not_found(root, path)
	if not n is Node3D:
		return "%s is a %s, not a Node3D" % [path, n.get_class()]
	return n


func _vec(args: Dictionary, key: String) -> Variant:
	if not args.has(key):
		return "give `%s` as [x, y, z]" % key
	var v = args[key]
	if v is Array and v.size() == 3 and v.all(func(x): return x is float or x is int):
		return Vector3(v[0], v[1], v[2])
	var r := Values.from_json(v, TYPE_VECTOR3)
	if not r.ok:
		return "%s: %s" % [key, r.error]
	return r.value


## Replace every Node in a result with its path, recursively.
static func _paths(root: Node, v: Variant) -> Variant:
	if v is Node:
		return SU.rel_path(root, v) if (v == root or root.is_ancestor_of(v)) else str(v.name)
	if v is Dictionary:
		var d := {}
		for k in v:
			d[k] = _paths(root, v[k])
		return d
	if v is Array:
		return v.map(func(x): return _paths(root, x))
	return v
