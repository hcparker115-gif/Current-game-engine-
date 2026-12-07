@tool
extends RefCounted
## The check core (experimental, Phase II): a registry of scene checks, the
## profile that tunes them, and the report they produce.
##
## Every check states its evidence class, so a reader knows how far to trust it:
##   deterministic  measured from the scene's geometry, colliders or resources; the
##                  same scene gives the same answer
##   heuristic      a rule of thumb applied to measurements; can be wrong on purpose-
##                  built content and says so
##   visual_ai      judged by a model from rendered images (none yet)
##   human          needs a person (none yet)
## Each finding carries its check's evidence class, the node, what was measured and,
## where one exists, a suggested fix. Checks never change the scene.

const Spatial := preload("res://addons/current_ai/core/spatial.gd")

const PROFILE_VERSION := 1
const DEFAULT_PROFILE := {
	"version": PROFILE_VERSION,
	"tolerance": 0.001,          # metres: contact closer than this is touching
	"ground_groups": ["ground"], # objects that ARE the ground: not checked for resting
	"free_groups": ["no_ground_check"],  # objects allowed to float (lamps, signs, birds)
	"overlap_allow": 0.01,       # metres: crossings smaller than this are ignored
	"collision_tolerance": 0.05, # metres: collider vs mesh bounds
	"agent": {"height": 1.8, "radius": 0.3, "step": 0.15},  # step: the highest ledge the body can walk up
	"doorway_groups": ["doorway"],
	"budgets": {"triangles_per_mesh": 100000, "triangles_total": 1000000},
	"size_limits": {"min": 0.001, "max": 1000.0},
	"kinds": {},                 # name -> {"match": "Crate*", "size": [w, h, d], "tolerance": 0.25}
	"severity": {},              # check id -> "error" | "warning" | "info" | "off"
	"exceptions": [],            # [{"check": id or "*", "node": "path or pattern", "reason": "..."}]
}

## id -> {title, evidence, tags, severity, about, limits}
const CHECKS := {
	"ground_contact": {"title": "Objects rest on what is under them", "evidence": "deterministic",
		"tags": ["placement"], "severity": "error",
		"about": "Casts five rays down through each object's footprint against visible meshes and reports objects floating above or sunk into the surface below.",
		"limits": "Five rays per object: a support thinner than the gap between rays can be missed. Objects in ground_groups or free_groups (or inside a node that is), and the lowest object when nothing is under it, are not checked."},
	"surface_overlap": {"title": "Surfaces do not cut through each other", "evidence": "deterministic",
		"tags": ["placement"], "severity": "warning",
		"about": "Tests every edge of each object against the other objects' triangles. Contact at an edge's ends (meeting corners, resting faces) does not count.",
		"limits": "Stops after a fixed number of edges per pair and says so; an object entirely inside another without crossing edges is not found."},
	"transform_scale": {"title": "Physics bodies have sane scale", "evidence": "deterministic",
		"tags": ["physics"], "severity": "error",
		"about": "Finds zero or negative scale anywhere, and non-uniform scale on physics bodies and collision shapes, which Godot's physics does not support.",
		"limits": ""},
	"size_sanity": {"title": "Object sizes are plausible", "evidence": "heuristic",
		"tags": ["scale"], "severity": "warning",
		"about": "Compares each object's size with size_limits and with the reference sizes of matching kinds in the profile.",
		"limits": "Only as good as the profile: without kinds it only catches absurd sizes."},
	"missing_resources": {"title": "Meshes, shapes and materials are present", "evidence": "deterministic",
		"tags": ["content"], "severity": "error",
		"about": "Finds MeshInstance3D without a mesh, CollisionShape3D without a shape, and meshes with no material at all (they render in the default grey).",
		"limits": "A missing material is reported as info: it can be intended during blockout."},
	"mesh_budget": {"title": "Meshes are clean and within budget", "evidence": "deterministic",
		"tags": ["content", "performance"], "severity": "warning",
		"about": "Counts triangles per mesh and in total against the profile's budgets, and finds degenerate (zero-area) triangles in authored meshes.",
		"limits": "Counts the meshes as authored; LODs and culling are not taken into account. Godot's generated primitives (BoxMesh, SphereMesh...) are not checked for degenerate triangles."},
	"doorway_clearance": {"title": "Doorways fit the agent", "evidence": "deterministic",
		"tags": ["navigation"], "severity": "error",
		"about": "For each marker in doorway_groups (a Node3D at floor level in the doorway, facing through it), tests whether a box as wide and tall as the profile's agent fits there without touching a collider, and, when navigation is baked, whether the walkable mesh actually reaches the doorway.",
		"limits": "Uses physics colliders: a wall without collision does not block. Only doorways marked with a group are tested. The navigation part runs only when a NavigationRegion3D is baked, and needs the bake to be current."},
	"navigation_steps": {"title": "Navigation only climbs steps the agent can", "evidence": "deterministic",
		"tags": ["navigation"], "severity": "error",
		"about": "Samples the baked navigation mesh, finds the real floor under each sample with a physics ray, and reports places where the walkable mesh crosses a near-vertical lip taller than the profile's agent.step. Agents path over such a lip and then press against it forever: the navigation mesh was baked with an agent_max_climb larger than what the character body can actually climb.",
		"limits": "Samples every cell (or coarser on very large meshes, and says so): a lip narrower than the spacing can be missed. Uses physics colliders, so a ledge with no collider is not seen. Measures the last bake. agent.step must match the character controller: a plain CharacterBody3D with a capsule climbs only a few centimetres."},
	"collision_alignment": {"title": "Colliders match what you see", "evidence": "deterministic",
		"tags": ["physics"], "severity": "warning",
		"about": "For each physics body, compares the bounds of its visible meshes with the bounds of its collision shapes, and finds solid-looking bodies with no collider.",
		"limits": "Compares bounding boxes: a collider of the right size but the wrong shape passes."},
}

var root: Node3D
var profile: Dictionary
var sp: Spatial
var world: World3D
var findings: Array[Dictionary] = []
var _objects: Array[Node3D] = []


func _init(scene_root: Node3D, prof: Dictionary) -> void:
	root = scene_root
	profile = prof
	sp = Spatial.new(root)
	world = root.get_world_3d()


## The default profile with `over` merged into it (one level deep for dictionaries).
## Returns {"profile": ...} or {"error": ...}.
static func merge_profile(over: Dictionary) -> Dictionary:
	var p: Dictionary = DEFAULT_PROFILE.duplicate(true)
	for k in over:
		if not p.has(k):
			return {"error": "unknown profile key '%s'. Known: %s" % [k, ", ".join(p.keys())]}
		if p[k] is Dictionary and over[k] is Dictionary and k not in ["kinds", "severity"]:
			p[k].merge(over[k], true)
		else:
			p[k] = over[k]
	if int(p.version) != PROFILE_VERSION:
		return {"error": "profile version %s is not supported (this is version %d)" % [p.version, PROFILE_VERSION]}
	for id in p.severity:
		if not CHECKS.has(id):
			return {"error": "profile severity names unknown check '%s'" % id}
	return {"profile": p}


## Which check ids `want` (ids or tags; empty = all) selects. {"ids": [...]} or {"error": ...}.
static func select(want: Array) -> Dictionary:
	if want.is_empty():
		return {"ids": CHECKS.keys()}
	var ids := []
	for w in want:
		var hit := false
		for id in CHECKS:
			if id == w or w in CHECKS[id].tags:
				hit = true
				if id not in ids:
					ids.append(id)
		if not hit:
			var tags := {}
			for id in CHECKS:
				for t in CHECKS[id].tags:
					tags[t] = true
			return {"error": "no check or tag '%s'. Checks: %s. Tags: %s" % [w, ", ".join(CHECKS.keys()), ", ".join(tags.keys())]}
	return {"ids": ids}


## Run the checks `ids` on the objects under `scope`. Returns the report.
func run(scope: Node3D, ids: Array) -> Dictionary:
	_objects.clear()
	_collect_objects(scope, scope)
	var ran := []
	var limits := []
	var incomplete := false
	for id in ids:
		var sev := _severity(id)
		if sev == "off":
			ran.append({"check": id, "evidence": CHECKS[id].evidence, "status": "off"})
			continue
		var before := findings.size()
		var done = call("_check_" + id)
		var n := findings.size() - before
		if done != true:
			# A script error inside a check stops it part-way: never report that as a pass.
			ran.append({"check": id, "evidence": CHECKS[id].evidence, "status": "error", "findings": n})
			limits.append("%s: did not finish (internal error, see the editor log); its result is unknown" % id)
			incomplete = true
			continue
		ran.append({"check": id, "evidence": CHECKS[id].evidence, "status": "pass" if n == 0 else "findings", "findings": n})
		if CHECKS[id].limits != "":
			limits.append("%s: %s" % [id, CHECKS[id].limits])
	_apply_exceptions()
	for c in ran:
		if c.status in ["pass", "findings"]:
			c.findings = findings.filter(func(f): return f.check == c.check).size()
			c.status = "pass" if c.findings == 0 else "findings"
	var counts := {"error": 0, "warning": 0, "info": 0}
	for f in findings:
		counts[f.severity] += 1
	var res := "pass" if counts.error == 0 and counts.warning == 0 else ("fail" if counts.error > 0 else "warn")
	if incomplete and res != "fail":
		res = "incomplete"
	return {
		"result": res, "scene": root.scene_file_path, "scope": _path(scope),
		"objects": _objects.size(), "counts": counts, "checks": ran,
		"findings": findings, "waived": waived, "limitations": limits,
		"units": "metres; +Y up",
	}


# --- what counts as an object ------------------------------------------------

## An object is a physics body, a root CSG shape, a mesh, an instanced scene or a
## node in group "object". Plain Node3D groupings are looked through.
func _collect_objects(n: Node, scope: Node) -> void:
	for c in n.get_children():
		if not c is Node3D or not (c as Node3D).is_visible_in_tree():
			continue
		var is_obj: bool = c is PhysicsBody3D or (c is CSGShape3D and c.is_root_shape()) \
			or c is MeshInstance3D or c.is_in_group("object") \
			or (c.scene_file_path != "" and c != root)
		if is_obj:
			if sp.has_geometry(c) or c is PhysicsBody3D:
				_objects.append(c)
		else:
			_collect_objects(c, scope)


func _g(key: String) -> String:
	return str(profile[key][0]) if not profile[key].is_empty() else "(none)"


## True if `n` or any node above it (up to the scene root) is in one of the
## profile's groups under `key`: grouping a Lamp covers the meshes inside it.
func _in_groups(n: Node, key: String) -> bool:
	var p := n
	while p != null:
		for g in profile[key]:
			if p.is_in_group(g):
				return true
		if p == root:
			break
		p = p.get_parent()
	return false


# --- the checks ----------------------------------------------------------------

func _check_ground_contact() -> bool:
	var tol: float = profile.tolerance
	var lowest := INF
	for o in _objects:
		if sp.has_geometry(o):
			lowest = minf(lowest, sp.bounds_of(o).position.y)
	for o in _objects:
		if not sp.has_geometry(o) or _in_groups(o, "ground_groups") or _in_groups(o, "free_groups"):
			continue
		var g := sp.ground(o, tol)
		match str(g.get("status", "")):
			"floating":
				_find("ground_contact", o, "floats %.3f m above %s" % [g.gap, _name(g.get("below"))],
					{"gap": g.gap, "below": _path(g.get("below"))},
					"edit op snap on %s, or add it to group '%s' if it should float" % [_path(o), _g("free_groups")])
			"buried":
				_find("ground_contact", o, "is sunk %.3f m into %s" % [g.depth, _name(g.get("below", g.get("support")))],
					{"depth": g.depth}, "edit op snap on %s" % _path(o))
			"no_ground":
				if absf(sp.bounds_of(o).position.y - lowest) <= tol:
					continue  # the lowest thing in the scene is the ground itself
				_find("ground_contact", o, "has nothing under it",
					{"bottom_y": g.bottom_y},
					"add a floor under it, or add it to group '%s' (or '%s' if it is the ground)" % [_g("free_groups"), _g("ground_groups")])
	return true


func _check_surface_overlap() -> bool:
	var r := sp.overlaps(_objects, profile.tolerance)
	var allow: float = profile.overlap_allow
	for p in r.pairs:
		var box: Vector3 = p.overlap_size
		var depth := minf(box.x, minf(box.y, box.z))  # how far one pushes into the other
		if depth <= allow:
			continue
		_find("surface_overlap", p.a, "cuts through %s, about %.3f m deep" % [_path(p.b), depth],
			{"other": _path(p.b), "at": Spatial._v(p.at), "depth": Spatial._r(depth), "overlap_box": Spatial._v(box)},
			"move one of them apart, or snap/align them so they meet instead of crossing")
	if r.truncated:
		_find("surface_overlap", root, "stopped early: too many edges to test them all", {}, "", "info")
	return true


func _check_transform_scale() -> bool:
	_walk(root, func(n: Node) -> void:
		if not n is Node3D:
			return
		var s: Vector3 = (n as Node3D).scale
		if is_zero_approx(s.x) or is_zero_approx(s.y) or is_zero_approx(s.z):
			_find("transform_scale", n, "has zero scale %s" % [Spatial._v(s)], {"scale": Spatial._v(s)}, "set scale to a positive value")
		elif s.x < 0 or s.y < 0 or s.z < 0:
			_find("transform_scale", n, "has negative scale %s (mirrored)" % [Spatial._v(s)], {"scale": Spatial._v(s)},
				"use a positive scale; mirror the mesh itself instead")
		elif (n is PhysicsBody3D or n is CollisionShape3D) and not (is_equal_approx(s.x, s.y) and is_equal_approx(s.y, s.z)):
			_find("transform_scale", n, "is a %s with non-uniform scale %s; physics will misbehave" % [n.get_class(), Spatial._v(s)],
				{"scale": Spatial._v(s)}, "keep scale 1 on bodies and shapes; size the shape (e.g. BoxShape3D.size) instead"))
	return true


func _check_size_sanity() -> bool:
	var lim: Dictionary = profile.size_limits
	for o in _objects:
		if not sp.has_geometry(o):
			continue
		var size := sp.bounds_of(o).size
		var big := maxf(size.x, maxf(size.y, size.z))
		if big > float(lim.max):
			_find("size_sanity", o, "is %.1f m across, over the %.0f m limit" % [big, lim.max], {"size": Spatial._v(size)},
				"check its scale and the units it was modelled in")
		elif big < float(lim.min):
			_find("size_sanity", o, "is only %.4f m across" % big, {"size": Spatial._v(size)}, "check its scale")
		for kind in profile.kinds:
			var k: Dictionary = profile.kinds[kind]
			if not (o.name.match(str(k.get("match", kind))) or o.is_in_group(kind)):
				continue
			var ref := Vector3(k.size[0], k.size[1], k.size[2])
			var t := float(k.get("tolerance", 0.25))
			var worst := 0.0
			for i in 3:
				if ref[i] > 0:
					worst = maxf(worst, absf(size[i] / ref[i] - 1.0))
			if worst > t:
				_find("size_sanity", o, "is %s; a %s is about %s (off by %d%%)" % [Spatial._v(size), kind, Spatial._v(ref), int(worst * 100)],
					{"size": Spatial._v(size), "kind": kind, "reference": Spatial._v(ref)},
					"scale it to the %s reference size" % kind)
			break
	return true


func _check_missing_resources() -> bool:
	var bare := []  # Arrays are shared with the lambda
	_walk(root, func(n: Node) -> void:
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh == null:
				_find("missing_resources", n, "is a MeshInstance3D with no mesh", {}, "assign a mesh or remove the node")
			elif mi.material_override == null:
				for s in mi.mesh.get_surface_count():
					if mi.get_surface_override_material(s) == null and mi.mesh.surface_get_material(s) == null:
						bare.append(_path(n))
						break
		elif n is CollisionShape3D and (n as CollisionShape3D).shape == null:
			_find("missing_resources", n, "is a CollisionShape3D with no shape", {}, "assign a shape (e.g. new:BoxShape3D)"))
	if not bare.is_empty():
		_find("missing_resources", root, "%d mesh(es) have no material and render default grey: %s" % [bare.size(), ", ".join(bare.slice(0, 12)) + (" ..." if bare.size() > 12 else "")],
			{"nodes": bare}, "", "info")
	return true


func _check_mesh_budget() -> bool:
	var per: int = int(profile.budgets.triangles_per_mesh)
	var acc := {"total": 0}   # lambdas capture locals by value; a Dictionary is shared
	var counted := {}
	_walk(root, func(n: Node) -> void:
		if not n is MeshInstance3D or (n as MeshInstance3D).mesh == null:
			return
		var mesh: Mesh = n.mesh
		var faces := mesh.get_faces()
		var tris := faces.size() / 3
		acc.total += tris
		if counted.has(mesh):
			return
		counted[mesh] = true
		if tris > per:
			_find("mesh_budget", n, "has %d triangles, over the %d budget" % [tris, per], {"triangles": tris}, "use a lower-detail mesh or LODs")
		if mesh is PrimitiveMesh:
			return  # Godot generates these (spheres have zero-area triangles at the poles)
		var bad := 0
		for i in range(0, faces.size(), 3):
			if (faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i]).length_squared() < 1e-14:
				bad += 1
		if bad > 0:
			_find("mesh_budget", n, "has %d degenerate (zero-area) triangles" % bad, {"degenerate": bad}, "clean up the mesh"))
	if acc.total > int(profile.budgets.triangles_total):
		_find("mesh_budget", root, "the scene has %d triangles, over the %d budget" % [acc.total, profile.budgets.triangles_total],
			{"triangles": acc.total}, "")
	return true


func _check_doorway_clearance() -> bool:
	var a: Dictionary = profile.agent
	var w := float(a.radius) * 2.0
	var h := float(a.height)
	var nav := Spatial.private_nav(root)  # {"error"} when nothing is baked: then skip that part
	_walk(root, func(n: Node) -> void:
		if not n is Node3D or not _in_groups(n, "doorway_groups"):
			return
		var t := (n as Node3D).global_transform
		var yaw := rad_to_deg(t.basis.get_euler().y)
		var r := Spatial.clearance(world, t.origin + Vector3.UP * 0.02, Vector3(w, h - 0.02, 0.05), yaw)
		if not r.clear:
			_find("doorway_clearance", n, "is too tight for a %.2f m wide, %.2f m tall agent: touches %s" % [w, h, ", ".join(r.blocked_by.map(func(b): return _path(b)))],
				{"agent": {"width": w, "height": h}, "blocked_by": r.blocked_by.map(func(b): return _path(b))},
				"widen or heighten the opening, or move the walls apart")
			return
		# The body fits. If navigation is baked, does the walkable mesh go through too?
		# A bake shrinks openings by the agent radius rounded up to whole cells.
		if nav.has("error"):
			return
		var p := NavigationServer3D.map_get_closest_point(nav.map, t.origin)
		var off := Vector2(p.x - t.origin.x, p.z - t.origin.z).length()
		var cell: float = nav.cell_size
		if off > cell * 1.5:
			_find("doorway_clearance", n, "fits the agent's body, but the baked navigation mesh does not reach it (nearest walkable point %.2f m away), so agents cannot path through" % off,
				{"navmesh_gap": Spatial._r(off), "cell_size": cell, "baked_agent_radius": nav.agent_radius},
				"widen the opening: the bake narrows it by the agent radius rounded up to whole %.2f m cells on each side, and loses part of a cell to grid alignment. Or bake with a smaller cell size. Re-bake after moving walls: this measures the last bake" % cell))
	Spatial.free_nav(nav)
	return true


const STEP_SAMPLES_MAX := 300000
const STEP_REPORT_MAX := 12


func _check_navigation_steps() -> bool:
	var step := float(profile.agent.get("step", 0.15))
	var regions := root.find_children("*", "NavigationRegion3D", true, false)
	if root is NavigationRegion3D:
		regions.push_front(root)
	var space := world.direct_space_state
	for reg: NavigationRegion3D in regions:
		var nm := reg.navigation_mesh
		if not reg.enabled or nm == null or nm.get_polygon_count() == 0:
			continue
		var xf := reg.global_transform
		var verts := nm.get_vertices()
		var gv := PackedVector3Array()
		for v in verts:
			gv.append(xf * v)
		var area := 0.0
		for i in nm.get_polygon_count():
			area += _poly_area_xz(gv, nm.get_polygon(i))
		var sp_s := maxf(nm.cell_size, 0.2)
		var coarse := false
		if area / (sp_s * sp_s) > STEP_SAMPLES_MAX:
			sp_s = sqrt(area / STEP_SAMPLES_MAX)
			coarse = true
		# (ix, iz) -> [[nav height, floor height, floor point], ...]
		var cells := {}
		var reach := float(profile.agent.height) * 0.5
		for i in nm.get_polygon_count():
			var poly := nm.get_polygon(i)
			var lo := Vector2(INF, INF)
			var hi := Vector2(-INF, -INF)
			for k in poly:
				lo = Vector2(minf(lo.x, gv[k].x), minf(lo.y, gv[k].z))
				hi = Vector2(maxf(hi.x, gv[k].x), maxf(hi.y, gv[k].z))
			for ix in range(ceili(lo.x / sp_s), floori(hi.x / sp_s) + 1):
				for iz in range(ceili(lo.y / sp_s), floori(hi.y / sp_s) + 1):
					var x := ix * sp_s
					var z := iz * sp_s
					var h = _poly_height(gv, poly, x, z)
					if h == null:
						continue
					var q := PhysicsRayQueryParameters3D.create(Vector3(x, h + reach, z), Vector3(x, h - 1.0, z))
					q.collide_with_areas = false
					var hit := space.intersect_ray(q)
					if hit.is_empty() or hit.normal.y < 0.5:
						continue
					var key := Vector2i(ix, iz)
					if not cells.has(key):
						cells[key] = []
					cells[key].append([h, hit.position.y])
		var lips := []
		for key: Vector2i in cells:
			for nb in [Vector2i(1, 0), Vector2i(0, 1)]:
				var other: Array = cells.get(key + nb, [])
				for a in cells[key]:
					for b in other:
						if absf(a[0] - b[0]) > float(nm.agent_max_climb) + nm.cell_height * 2.0:
							continue  # another floor
						var rise: float = absf(a[1] - b[1])
						if rise <= step:
							continue
						var low_k: Vector2i = key if a[1] < b[1] else key + nb
						var high_k: Vector2i = key + nb if a[1] < b[1] else key
						var y: float = minf(a[1], b[1]) + step + 0.02
						var from := Vector3(low_k.x * sp_s, y, low_k.y * sp_s)
						var to := Vector3(high_k.x * sp_s, y, high_k.y * sp_s)
						var q := PhysicsRayQueryParameters3D.create(from, to)
						q.collide_with_areas = false
						var hit := space.intersect_ray(q)
						if hit.is_empty() or absf(hit.normal.y) > 0.5:
							continue  # a slope, not a lip
						lips.append({"at": hit.position, "rise": rise, "by": hit.collider})
		if lips.is_empty():
			continue
		# One finding per lip cluster (1.5 m buckets), highest first.
		var groups := {}
		for l in lips:
			var g := Vector3i((l.at / 1.5).floor())
			if not groups.has(g) or l.rise > groups[g].rise:
				var n: int = groups[g].n + 1 if groups.has(g) else 1
				groups[g] = l.duplicate()
				groups[g].n = n
			else:
				groups[g].n += 1
		var list := groups.values()
		list.sort_custom(func(a, b): return a.rise > b.rise)
		var fix := "bake with agent_max_climb at most %.2f m (now %.2f m) and re-bake, add a ramp, or give the character a step-up of %.2f m and set agent.step to it" % [step, nm.agent_max_climb, list[0].rise]
		for l in list.slice(0, STEP_REPORT_MAX):
			_find("navigation_steps", reg, "walks agents over a %.2f m lip at %s (%s) that a body climbing %.2f m cannot step up" % [l.rise, Spatial._v(l.at), _path(l.by), step],
				{"rise": Spatial._r(l.rise), "at": Spatial._v(l.at), "collider": _path(l.by), "samples": l.n, "step": step,
				"baked_max_climb": nm.agent_max_climb, "spacing": Spatial._r(sp_s), "coarse": coarse}, fix)
		if list.size() > STEP_REPORT_MAX:
			_find("navigation_steps", reg, "has %d more such lips (%d reported)" % [list.size() - STEP_REPORT_MAX, STEP_REPORT_MAX],
				{"more": list.size() - STEP_REPORT_MAX}, fix)
	return true


static func _poly_area_xz(v: PackedVector3Array, poly: PackedInt32Array) -> float:
	var a := 0.0
	for k in poly.size():
		var p := v[poly[k]]
		var q := v[poly[(k + 1) % poly.size()]]
		a += p.x * q.z - q.x * p.z
	return absf(a) * 0.5


## Height of the (convex) polygon at x, z, or null when the point is outside it.
static func _poly_height(v: PackedVector3Array, poly: PackedInt32Array, x: float, z: float):
	var p0 := v[poly[0]]
	for k in range(1, poly.size() - 1):
		var a := v[poly[k]]
		var b := v[poly[k + 1]]
		var d := (a.z - b.z) * (p0.x - b.x) + (b.x - a.x) * (p0.z - b.z)
		if absf(d) < 1e-9:
			continue
		var w0 := ((a.z - b.z) * (x - b.x) + (b.x - a.x) * (z - b.z)) / d
		var w1 := ((b.z - p0.z) * (x - b.x) + (p0.x - b.x) * (z - b.z)) / d
		var w2 := 1.0 - w0 - w1
		if w0 >= -1e-4 and w1 >= -1e-4 and w2 >= -1e-4:
			return w0 * p0.y + w1 * a.y + w2 * b.y
	return null


func _check_collision_alignment() -> bool:
	var tol: float = profile.collision_tolerance
	for o in _objects:
		if not o is PhysicsBody3D:
			continue
		var shapes := o.find_children("*", "CollisionShape3D", true, false).filter(func(c): return c.shape != null and not c.disabled)
		var has_mesh := sp.has_geometry(o)
		if shapes.is_empty():
			if has_mesh and not o is Area3D:
				_find("collision_alignment", o, "looks solid but has no collision shape", {}, "add a CollisionShape3D")
			continue
		if not has_mesh:
			continue
		var cb := AABB()
		var first := true
		for s in shapes:
			var dm: ArrayMesh = s.shape.get_debug_mesh()
			if dm == null:
				continue
			var bb: AABB = s.global_transform * dm.get_aabb()
			cb = bb if first else cb.merge(bb)
			first = false
		if first:
			continue
		var mb := sp.bounds_of(o)
		var d := maxf((cb.position - mb.position).abs()[(cb.position - mb.position).abs().max_axis_index()],
			(cb.end - mb.end).abs()[(cb.end - mb.end).abs().max_axis_index()])
		if d > tol:
			_find("collision_alignment", o, "collider bounds differ from the visible mesh by up to %.3f m" % d,
				{"mesh_bounds": Spatial.aabb_json(mb), "collider_bounds": Spatial.aabb_json(cb), "difference": Spatial._r(d)},
				"resize or move the CollisionShape3D to match the mesh")
	return true


# --- findings ------------------------------------------------------------------

func _severity(id: String) -> String:
	return str(profile.severity.get(id, CHECKS[id].severity))


func _find(id: String, node, msg: String, measured: Dictionary, fix: String, sev := "") -> void:
	var f := {"check": id, "severity": sev if sev != "" else _severity(id), "evidence": CHECKS[id].evidence,
		"node": _path(node), "message": "%s %s" % [_path(node), msg], "measured": measured}
	if fix != "":
		f["fix"] = fix
	findings.append(f)


var waived: Array[Dictionary] = []


func _apply_exceptions() -> void:
	var kept: Array[Dictionary] = []
	for f in findings:
		var reason := ""
		for e in profile.exceptions:
			if (str(e.get("check", "*")) in ["*", f.check]) and f.node.match(str(e.get("node", "*"))):
				reason = str(e.get("reason", "excepted by the profile"))
				break
		if reason == "":
			kept.append(f)
		else:
			waived.append({"check": f.check, "node": f.node, "reason": reason})
	findings = kept


func _walk(n: Node, fn: Callable) -> void:
	fn.call(n)
	for c in n.get_children():
		_walk(c, fn)


func _path(n) -> String:
	if n == null or not n is Node:
		return ""
	return "." if n == root else str(root.get_path_to(n))


func _name(n) -> String:
	return "the surface below" if n == null else _path(n)
