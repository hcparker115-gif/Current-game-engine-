@tool
extends RefCounted
## Spatial reasoning over a 3D scene, for `spatial` and `check`.
##
## Conventions (docs/phase2/spatial.md): metres, Godot axes (+Y up, -Z forward),
## vectors as [x, y, z] rounded to 0.1 mm, angles in degrees.
##
## Two kinds of geometry answer two kinds of question, and every answer says which:
##   "mesh"    what you SEE: the triangles of MeshInstance3D and root CSG shapes,
##             in world space. Needs no colliders. Used for resting on the ground,
##             overlaps, visibility and rays by default.
##   "physics" what COLLIDES: the edited world's physics space. Used for clearance
##             (can a body of this size stand here?) and on request for rays.
## Nothing here uses editor-only API, so it works on any scene tree.

const DEFAULT_TOL := 0.001  # 1 mm
const FAR := 10000.0


class Item:
	var node: Node3D        # the MeshInstance3D or CSG shape
	var mesh: Mesh
	var xform: Transform3D  # mesh space -> world
	var inv: Transform3D
	var aabb: AABB          # world
	var _tm: TriangleMesh

	func tm() -> TriangleMesh:
		if _tm == null:
			_tm = mesh.generate_triangle_mesh()
		return _tm


var root: Node
var items: Array[Item] = []
# A Spatial is a snapshot of one moment: these caches are filled on first use and never go stale.
var _of := {}                      # node -> Array[Item], for items_of
var _grid := {}                    # Vector2i (x, z cell) -> PackedInt32Array of item indices, ascending
var _grid_cell := 0.0              # cell size; 0 until the grid is built
var _wide := PackedInt32Array()    # items too big to list cell by cell: in every vertical query


func _init(scene_root: Node, include_hidden := false) -> void:
	root = scene_root
	_collect(scene_root, include_hidden)


func _collect(n: Node, include_hidden: bool) -> void:
	if n is Node3D and (include_hidden or n.is_visible_in_tree()):
		if n is MeshInstance3D and n.mesh != null and n.mesh.get_surface_count() > 0:
			_add(n, n.mesh, n.global_transform)
		elif n is CSGShape3D and n.is_root_shape():
			var m: Array = n.get_meshes()
			if m.size() >= 2 and m[1] is Mesh and m[1].get_surface_count() > 0:
				_add(n, m[1], n.global_transform * (m[0] as Transform3D))
	for c in n.get_children():
		_collect(c, include_hidden)


func _add(n: Node3D, mesh: Mesh, xf: Transform3D) -> void:
	var it := Item.new()
	it.node = n
	it.mesh = mesh
	it.xform = xf
	it.inv = xf.affine_inverse()
	it.aabb = xf * mesh.get_aabb()
	items.append(it)


# ---------------------------------------------------------------- geometry of a node

## Items belonging to `n` (itself and its descendants).
func items_of(n: Node) -> Array[Item]:
	if _of.has(n):
		return _of[n]
	var out: Array[Item] = []
	for it in items:
		if it.node == n or n.is_ancestor_of(it.node):
			out.append(it)
	_of[n] = out
	return out


## World bounds of everything `n` draws, or an empty AABB with has_volume() false.
func bounds_of(n: Node) -> AABB:
	var out := AABB()
	var first := true
	for it in items_of(n):
		out = it.aabb if first else out.merge(it.aabb)
		first = false
	if first and n is Node3D:
		return AABB(n.global_position, Vector3.ZERO)
	return out


func has_geometry(n: Node) -> bool:
	return not items_of(n).is_empty()


func triangle_count(n: Node) -> int:
	var t := 0
	for it in items_of(n):
		t += it.mesh.get_faces().size() / 3
	return t


# ---------------------------------------------------------------- rays

## Nearest mesh hit on the segment from -> to, skipping `exclude` nodes and their
## descendants. Returns {} or {node, position, normal, distance}.
func ray_mesh(from: Vector3, to: Vector3, exclude: Array = []) -> Dictionary:
	var best := {}
	var best_d := INF
	# A vertical ray (ground, snap, support) only meets items whose footprint holds its x, z: the
	# grid lists them in the same order as `items`, so the answer is the same, ties included.
	var vertical := from.x == to.x and from.z == to.z
	var idx: PackedInt32Array = _grid_items(from.x, from.z) if vertical else PackedInt32Array()
	var count := idx.size() if vertical else items.size()
	for j in count:
		var it: Item = items[idx[j]] if vertical else items[j]
		if not it.aabb.grow(0.001).intersects_segment(from, to) or _excluded(it.node, exclude):
			continue
		var hit: Dictionary = it.tm().intersect_segment(it.inv * from, it.inv * to)
		if hit.is_empty():
			continue
		var p: Vector3 = it.xform * hit.position
		var d := from.distance_to(p)
		if d < best_d:
			best_d = d
			var nrm: Vector3 = (it.xform.basis.inverse().transposed() * hit.normal).normalized()
			best = {"node": it.node, "position": p, "normal": nrm, "distance": d}
	return best


## The items whose footprint (x, z, grown by 1 mm as in ray_mesh) may hold the point.
func _grid_items(x: float, z: float) -> PackedInt32Array:
	if _grid_cell == 0.0:
		_build_grid()
	var cell: PackedInt32Array = _grid.get(Vector2i(floori(x / _grid_cell), floori(z / _grid_cell)), PackedInt32Array())
	if _wide.is_empty():
		return cell
	# merge the two ascending lists, so items are still met in their original order
	var out := PackedInt32Array()
	var a := 0
	var b := 0
	while a < cell.size() or b < _wide.size():
		if b >= _wide.size() or (a < cell.size() and cell[a] < _wide[b]):
			out.append(cell[a])
			a += 1
		else:
			out.append(_wide[b])
			b += 1
	return out


func _build_grid() -> void:
	var span := AABB()
	for i in items.size():
		span = items[i].aabb if i == 0 else span.merge(items[i].aabb)
	# about one item per cell on average, never finer than 0.25 m
	var area := maxf(span.size.x * span.size.z, 1.0)
	_grid_cell = maxf(sqrt(area / maxf(items.size(), 1.0)), 0.25)
	for i in items.size():
		var b: AABB = items[i].aabb.grow(0.001)
		var x0 := floori(b.position.x / _grid_cell)
		var x1 := floori(b.end.x / _grid_cell)
		var z0 := floori(b.position.z / _grid_cell)
		var z1 := floori(b.end.z / _grid_cell)
		if (x1 - x0 + 1) * (z1 - z0 + 1) > 4096:
			# a huge item (a terrain, a floor): too many cells to list it in, so it goes in every
			# query instead, via the grid's catch-all list
			_wide.append(i)
			continue
		for cx in range(x0, x1 + 1):
			for cz in range(z0, z1 + 1):
				var k := Vector2i(cx, cz)
				var a: PackedInt32Array = _grid.get(k, PackedInt32Array())
				a.append(i)
				_grid[k] = a


## Nearest physics hit (colliders) on the segment. Returns {} or {node, position, normal, distance}.
static func ray_physics(world: World3D, from: Vector3, to: Vector3, exclude_rids: Array[RID] = []) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.exclude = exclude_rids
	q.collide_with_areas = false
	var hit := world.direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return {}
	return {"node": hit.collider, "position": hit.position, "normal": hit.normal, "distance": from.distance_to(hit.position)}


static func _excluded(n: Node, exclude: Array) -> bool:
	for e in exclude:
		if e == n or (e is Node and e.is_ancestor_of(n)):
			return true
	return false


# ---------------------------------------------------------------- ground contact

## Is `n` resting on something below it? Casts down from the top of its bounds at
## the centre and four inset corners, against every OTHER mesh.
##   resting   at least one sample touches a surface within `tol`
##   floating  every sample has a gap; `gap` is the smallest
##   buried    the surface under the centre is above the bottom by more than `tol`
##   no_ground nothing below at all
func ground(n: Node, tol := DEFAULT_TOL) -> Dictionary:
	var b := bounds_of(n)
	if not has_geometry(n):
		return {"error": "has no visible geometry to measure"}
	var bottom := b.position.y
	var top := b.end.y + 0.01
	var c := b.get_center()
	var hx := b.size.x * 0.45
	var hz := b.size.z * 0.45
	var samples := [Vector2(c.x, c.z), Vector2(c.x - hx, c.z - hz), Vector2(c.x + hx, c.z - hz),
		Vector2(c.x - hx, c.z + hz), Vector2(c.x + hx, c.z + hz)]
	var gaps := []
	var support: Node = null
	var touching := 0
	var centre_hit_y := NAN
	for i in samples.size():
		var s: Vector2 = samples[i]
		var hit := ray_mesh(Vector3(s.x, top, s.y), Vector3(s.x, top - FAR, s.y), [n])
		if hit.is_empty():
			gaps.append(null)
			continue
		var gap: float = bottom - hit.position.y
		gaps.append(gap)
		if i == 0:
			centre_hit_y = hit.position.y
		if absf(gap) <= tol:
			touching += 1
			if support == null:
				support = hit.node
	var real := gaps.filter(func(g): return g != null)
	var out := {"bottom_y": _r(bottom), "samples": samples.size(), "touching": touching}
	if real.is_empty():
		out["status"] = "no_ground"
		return out
	if not is_nan(centre_hit_y) and centre_hit_y - bottom > tol:
		out["status"] = "buried"
		out["depth"] = _r(centre_hit_y - bottom)
	elif touching > 0:
		out["status"] = "resting"
	else:
		var positive := real.filter(func(g): return g > 0.0)
		out["status"] = "floating" if not positive.is_empty() else "buried"
		if positive.is_empty():
			out["depth"] = _r(-real.max())
		else:
			out["gap"] = _r(positive.min())
	if support != null:
		out["support"] = support
	else:
		# What is under the centre (or the nearest sample) even if not touching.
		var hit := ray_mesh(Vector3(c.x, top, c.z), Vector3(c.x, top - FAR, c.z), [n])
		if not hit.is_empty():
			out["below"] = hit.node
	return out


## The highest surface under `n`'s footprint (centre and four inset corners), or NAN.
func support_height(n: Node) -> float:
	var b := bounds_of(n)
	var c := b.get_center()
	var hx := b.size.x * 0.45
	var hz := b.size.z * 0.45
	var best := NAN
	for s in [Vector2(c.x, c.z), Vector2(c.x - hx, c.z - hz), Vector2(c.x + hx, c.z - hz), Vector2(c.x - hx, c.z + hz), Vector2(c.x + hx, c.z + hz)]:
		var hit := ray_mesh(Vector3(s.x, b.end.y + 0.01, s.y), Vector3(s.x, b.end.y - FAR, s.y), [n])
		if not hit.is_empty() and (is_nan(best) or hit.position.y > best):
			best = hit.position.y
	return best


# ---------------------------------------------------------------- overlaps

## Surface intersections between the objects in `objects` (each an object's root
## node). Two objects intersect when an edge of one passes through a face of the
## other; edges that only touch at their ends (a box sitting on a floor, walls
## meeting at a corner) don't count. Limitation: an object entirely inside another,
## with no surfaces crossing, is not reported.
func overlaps(objects: Array, tol := DEFAULT_TOL, max_edges := 60000) -> Dictionary:
	var found := []
	var truncated := false
	var boxes := objects.map(func(o): return bounds_of(o))
	for i in objects.size():
		for j in range(i + 1, objects.size()):
			var a: AABB = boxes[i]
			var b: AABB = boxes[j]
			if not a.grow(-tol).intersects(b.grow(-tol)):
				continue
			var r := _edge_cross(objects[i], objects[j], tol, max_edges)
			if r.truncated:
				truncated = true
			if not r.hit:
				r = _edge_cross(objects[j], objects[i], tol, max_edges)
				truncated = truncated or r.truncated
			if r.hit:
				var inter := a.intersection(b)
				found.append({"a": objects[i], "b": objects[j], "at": r.at, "overlap_size": inter.size})
	return {"pairs": found, "truncated": truncated}


func _edge_cross(a: Node, b: Node, tol: float, max_edges: int) -> Dictionary:
	var targets := items_of(b)
	var bb := bounds_of(b).grow(tol)
	var edges := 0
	for it in items_of(a):
		var f := it.mesh.get_faces()
		for t in range(0, f.size(), 3):
			var p := [it.xform * f[t], it.xform * f[t + 1], it.xform * f[t + 2]]
			for e in 3:
				var u: Vector3 = p[e]
				var v: Vector3 = p[(e + 1) % 3]
				edges += 1
				if edges > max_edges:
					return {"hit": false, "truncated": true}
				if not bb.intersects_segment(u, v):
					continue
				var len := u.distance_to(v)
				if len <= tol * 2.0:
					continue
				for tg in targets:
					if not tg.aabb.grow(tol).intersects_segment(u, v):
						continue
					var hit: Dictionary = tg.tm().intersect_segment(tg.inv * u, tg.inv * v)
					if hit.is_empty():
						continue
					var w: Vector3 = tg.xform * hit.position
					var along := u.distance_to(w)
					if along > tol and along < len - tol:
						return {"hit": true, "at": w, "truncated": false}
	return {"hit": false, "truncated": false}


# ---------------------------------------------------------------- clearance (physics)

## Would a box `size` (x width, y height, z depth) standing with its base centre at
## `at` touch any collider? Returns {clear, blocked_by[]}.
static func clearance(world: World3D, at: Vector3, size: Vector3, yaw_deg := 0.0, margin := 0.0) -> Dictionary:
	var shape := BoxShape3D.new()
	shape.size = size - Vector3.ONE * margin * 2.0
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), at + Vector3(0, size.y * 0.5, 0))
	q.collide_with_areas = false
	var hits := world.direct_space_state.intersect_shape(q, 32)
	var by := []
	for h in hits:
		if not by.has(h.collider):
			by.append(h.collider)
	return {"clear": by.is_empty(), "blocked_by": by}


# ---------------------------------------------------------------- navigation

## Can an agent walk from `from` to `to` on the world's navigation map?
## A private navigation map holding the scene's baked regions, synced and ready to
## query. Queries never touch the editor's (or a game's) own map, whose updates land
## a frame or more later: this reads exactly the meshes the regions hold now.
## Returns {"map": RID, "regions": [RID...]} or {"error": ...}. Free it with free_nav().
static func private_nav(root: Node3D) -> Dictionary:
	var all := root.find_children("*", "NavigationRegion3D", true, false).filter(func(n): return n.enabled)
	if root is NavigationRegion3D and root.enabled:
		all.push_front(root)
	if all.is_empty():
		return {"error": "this scene has no NavigationRegion3D (or none is enabled), so there is nothing to walk on"}
	var baked := all.filter(func(n): return n.navigation_mesh != null and n.navigation_mesh.get_polygon_count() > 0)
	if baked.is_empty():
		return {"error": "the navigation mesh is empty: bake it first (edit op bake_navigation)"}
	var first: NavigationMesh = baked[0].navigation_mesh
	var map := NavigationServer3D.map_create()
	NavigationServer3D.map_set_cell_size(map, first.cell_size)
	NavigationServer3D.map_set_cell_height(map, first.cell_height)
	if NavigationServer3D.has_method("map_set_use_async_iterations"):
		NavigationServer3D.call("map_set_use_async_iterations", map, false)
	NavigationServer3D.map_set_active(map, true)
	var regions := []
	for n in baked:
		var reg := NavigationServer3D.region_create()
		if NavigationServer3D.has_method("region_set_use_async_iterations"):
			NavigationServer3D.call("region_set_use_async_iterations", reg, false)
		NavigationServer3D.region_set_transform(reg, n.global_transform)
		NavigationServer3D.region_set_navigation_layers(reg, n.navigation_layers)
		NavigationServer3D.region_set_map(reg, map)
		NavigationServer3D.region_set_navigation_mesh(reg, n.navigation_mesh)
		regions.append(reg)
	NavigationServer3D.map_force_update(map)
	return {"map": map, "regions": regions, "cell_size": first.cell_size, "agent_radius": first.agent_radius}


static func free_nav(nav: Dictionary) -> void:
	for r in nav.get("regions", []):
		NavigationServer3D.free_rid(r)
	if nav.has("map"):
		NavigationServer3D.free_rid(nav.map)


## Can an agent walk from `from` to `to` on the scene's baked navigation meshes?
static func reach(root: Node3D, from: Vector3, to: Vector3, snap := 0.5, tol := 0.05) -> Dictionary:
	var nav := private_nav(root)
	if nav.has("error"):
		return nav
	var out := _reach_on(nav.map, from, to, snap, tol)
	free_nav(nav)
	return out


static func _reach_on(map: RID, from: Vector3, to: Vector3, snap: float, tol: float) -> Dictionary:
	var a := NavigationServer3D.map_get_closest_point(map, from)
	var b := NavigationServer3D.map_get_closest_point(map, to)
	var out := {"from_on_mesh": _v(a), "to_on_mesh": _v(b), "from_snap": _r(a.distance_to(from)), "to_snap": _r(b.distance_to(to))}
	if a.distance_to(from) > snap:
		out["reachable"] = false
		out["reason"] = "the start is %.2f m from the navigation mesh (more than %.2f)" % [a.distance_to(from), snap]
		return out
	if b.distance_to(to) > snap:
		out["reachable"] = false
		out["reason"] = "the destination is %.2f m from the navigation mesh (more than %.2f)" % [b.distance_to(to), snap]
		return out
	var path := NavigationServer3D.map_get_path(map, a, b, true)
	if path.is_empty():
		out["reachable"] = false
		out["reason"] = "no path"
		return out
	var end := path[path.size() - 1]
	var length := 0.0
	for i in range(1, path.size()):
		length += path[i - 1].distance_to(path[i])
	out["reachable"] = end.distance_to(b) <= tol
	if not out.reachable:
		out["reason"] = "the path stops %.2f m short: the destination is on a part of the mesh not connected to the start" % end.distance_to(b)
	out["path_length"] = _r(length)
	out["path"] = Array(path).slice(0, 40).map(func(p): return _v(p))
	return out


# ---------------------------------------------------------------- visibility

## How much of `target` can be seen from `eye`? Rays to the centre and eight inset
## corners of its bounds; a ray is blocked if another mesh is hit before it arrives.
func visible(eye: Vector3, target: Node, tol := DEFAULT_TOL) -> Dictionary:
	var b := bounds_of(target)
	var c := b.get_center()
	var pts := [c]
	for i in 8:
		var corner := b.get_endpoint(i)
		pts.append(c + (corner - c) * 0.8)
	var seen := 0
	var blockers := []
	for p in pts:
		var hit := ray_mesh(eye, p, [target])
		if hit.is_empty() or hit.distance >= eye.distance_to(p) - tol:
			seen += 1
		elif not blockers.has(hit.node):
			blockers.append(hit.node)
	return {"fraction": _r(float(seen) / pts.size()), "samples": pts.size(), "blocked_by": blockers}


## Is a world point inside a camera's view? Uses the camera's own projection and the
## given aspect ratio (the project's window), so it works without a live viewport.
static func in_camera_view(cam: Camera3D, p: Vector3, aspect: float) -> bool:
	var local := cam.global_transform.affine_inverse() * p
	if -local.z < cam.near or -local.z > cam.far:
		return false
	if cam.projection == Camera3D.PROJECTION_ORTHOGONAL:
		var half_v := cam.size * 0.5 if cam.keep_aspect == Camera3D.KEEP_HEIGHT else cam.size * 0.5 / aspect
		return absf(local.y) <= half_v and absf(local.x) <= half_v * aspect
	var half := deg_to_rad(cam.fov) * 0.5
	var tv := tan(half) if cam.keep_aspect == Camera3D.KEEP_HEIGHT else tan(half) / aspect
	var th := tv * aspect
	return absf(local.x / -local.z) <= th and absf(local.y / -local.z) <= tv


# ---------------------------------------------------------------- formatting

static func _r(x: float) -> float:
	return snappedf(x, 0.0001)


static func _v(v: Vector3) -> Array:
	return [_r(v.x), _r(v.y), _r(v.z)]


static func aabb_json(b: AABB) -> Dictionary:
	return {"min": _v(b.position), "max": _v(b.end), "size": _v(b.size), "center": _v(b.get_center())}
