# Unit test for core/spatial.gd: run by run_e2e.sh as a plain SceneTree script.
# Builds a room in memory (floor, crates, walls, a CSG doorway, a camera, navigation)
# and checks every query against known answers.
extends SceneTree
const Spatial := preload("res://addons/current_ai/core/spatial.gd")
var fails := 0
func ok(name, cond, detail = ""):
	print(("  ok   " if cond else "  FAIL ") + name + ("" if cond else "  " + str(detail)))
	if not cond: fails += 1

func box(parent, name, size: Vector3, pos: Vector3, body := false) -> Node3D:
	var host: Node3D
	if body:
		host = StaticBody3D.new()
		var cs := CollisionShape3D.new(); var sh := BoxShape3D.new(); sh.size = size; cs.shape = sh; host.add_child(cs)
	else:
		host = Node3D.new()
	host.name = name; host.position = pos
	var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = size; mi.mesh = bm; host.add_child(mi)
	parent.add_child(host)
	return host

func _initialize():
	var root := Node3D.new(); root.name = "Room"; get_root().add_child(root)
	box(root, "Floor", Vector3(10, 0.2, 10), Vector3(0, -0.1, 0), true)
	var resting := box(root, "Resting", Vector3(1, 1, 1), Vector3(2, 0.5, 2), true)
	var floating := box(root, "Floating", Vector3(1, 1, 1), Vector3(-2, 0.75, 2))
	var buried := box(root, "Buried", Vector3(1, 1, 1), Vector3(2, 0.3, -2))
	var stacked := box(root, "Stacked", Vector3(0.5, 0.5, 0.5), Vector3(2, 1.25, 2))
	var wall_a := box(root, "WallA", Vector3(4, 3, 0.2), Vector3(0, 1.5, -4), true)
	var wall_b := box(root, "WallB", Vector3(0.2, 3, 4), Vector3(1.9, 1.5, -2.3), true)   # pokes 0.1 through WallA? A spans z -4.1..-3.9; B spans z -4.3..-0.3 and x 1.8..2.0 inside A's x -2..2 -> crosses
	var wall_c := box(root, "WallC", Vector3(0.2, 3, 4), Vector3(-2.1, 1.5, -2.1), true)  # x -2.2..-2.0 meets A's end face at x=-2: touching only
	var ghost := box(root, "Hidden", Vector3(1, 1, 1), Vector3(-2, 0.5, -2)); ghost.visible = false
	# A CSG wall with a 1 x 2 m doorway, as a body for physics
	var comb := CSGCombiner3D.new(); comb.name = "DoorWall"; comb.use_collision = true; comb.position = Vector3(0, 0, 4)
	var w := CSGBox3D.new(); w.size = Vector3(4, 3, 0.2); w.position.y = 1.5
	var d := CSGBox3D.new(); d.size = Vector3(1, 2, 1); d.position.y = 1.0; d.operation = CSGShape3D.OPERATION_SUBTRACTION
	comb.add_child(w); comb.add_child(d); root.add_child(comb)
	for i in 4: await physics_frame
	var S = Spatial.new(root)
	ok("hidden nodes are skipped", not S.has_geometry(ghost))
	ok("bounds in metres", S.bounds_of(resting).size.is_equal_approx(Vector3.ONE), S.bounds_of(resting))
	ok("csg root shape collected", S.has_geometry(comb), S.items.map(func(i): return i.node.name))
	var g: Dictionary = S.ground(resting)
	ok("resting crate is resting on Floor", g.status == "resting" and g.support.get_parent().name == "Floor", g)
	g = S.ground(floating)
	ok("floating crate: gap 0.25", g.status == "floating" and is_equal_approx(g.gap, 0.25), g)
	g = S.ground(buried)
	ok("buried crate: depth 0.2", g.status == "buried" and is_equal_approx(g.depth, 0.2), g)
	g = S.ground(stacked)
	ok("crate stacked on a crate rests on it", g.status == "resting" and g.support.get_parent().name == "Resting", g)
	var ov: Dictionary = S.overlaps([wall_a, wall_b, wall_c, resting, root.get_node("Floor")])
	var names: Array = ov.pairs.map(func(p): return [str(p.a.name), str(p.b.name)])
	ok("walls crossing are found", names.has(["WallA", "WallB"]), names)
	ok("walls meeting at a corner are not an overlap", not names.has(["WallA", "WallC"]), names)
	ok("a crate on the floor is not an overlap", not names.has(["Resting", "Floor"]), names)
	var h: Dictionary = S.ray_mesh(Vector3(0, 1, 6), Vector3(0, 1, 2))
	ok("mesh ray passes through the doorway", h.is_empty() or h.node != comb, h)
	h = S.ray_mesh(Vector3(1.5, 1, 6), Vector3(1.5, 1, 2))
	ok("mesh ray hits the wall beside it", not h.is_empty() and h.node == comb and is_equal_approx(h.position.z, 4.1), h)
	var world := root.get_world_3d()
	var cl := Spatial.clearance(world, Vector3(0, 0, 4), Vector3(0.6, 1.8, 0.6), 0, 0.01)
	ok("a 0.6 x 1.8 m agent fits the doorway", cl.clear, cl)
	cl = Spatial.clearance(world, Vector3(0, 0, 4), Vector3(0.6, 2.2, 0.6), 0, 0.01)
	ok("a 2.2 m agent does not", not cl.clear, cl)
	cl = Spatial.clearance(world, Vector3(0, 0, 4), Vector3(1.2, 1.8, 0.6), 0, 0.01)
	ok("a 1.2 m wide agent does not", not cl.clear, cl)
	var hp := Spatial.ray_physics(world, Vector3(2, 5, 2), Vector3(2, -5, 2))
	ok("physics ray hits the resting crate's collider top", not hp.is_empty() and is_equal_approx(hp.position.y, 1.0), hp)
	var v: Dictionary = S.visible(Vector3(0, 1.5, -10), resting)
	ok("crate hidden behind the wall from outside", v.fraction < 0.5, v)
	v = S.visible(Vector3(5, 3, 5), resting)
	ok("crate visible from inside the room", v.fraction > 0.5, v)
	var cam := Camera3D.new(); root.add_child(cam); cam.look_at_from_position(Vector3(0, 2, 8), Vector3(0, 0.5, 0))
	ok("in_camera_view: point ahead", Spatial.in_camera_view(cam, Vector3(0, 0.5, 0), 16.0 / 9.0))
	ok("in_camera_view: point behind", not Spatial.in_camera_view(cam, Vector3(0, 2, 12), 16.0 / 9.0))
	# navigation: two floors joined, plus an island
	var nm := NavigationMesh.new()
	nm.vertices = PackedVector3Array([Vector3(-5,0,-5), Vector3(5,0,-5), Vector3(5,0,5), Vector3(-5,0,5), Vector3(20,0,20), Vector3(22,0,20), Vector3(22,0,22)])
	nm.add_polygon(PackedInt32Array([0,1,2,3])); nm.add_polygon(PackedInt32Array([4,5,6]))
	var empty_reg := NavigationRegion3D.new(); empty_reg.navigation_mesh = NavigationMesh.new(); root.add_child(empty_reg)
	var r := Spatial.reach(root, Vector3(-4, 0, -4), Vector3(4, 0, 4))
	ok("reach with only an unbaked region says to bake", "bake" in str(r.get("error", "")), r)
	var reg := NavigationRegion3D.new(); reg.navigation_mesh = nm; root.add_child(reg)
	# No waiting: queries run on a private map built from the meshes as they are now.
	r = Spatial.reach(root, Vector3(-4, 0, -4), Vector3(4, 0, 4))
	ok("reach across the floor", r.reachable and r.path_length > 11.0, r)
	r = Spatial.reach(root, Vector3(-4, 0, -4), Vector3(21.5, 0, 20.5))
	ok("the island is not reachable", not r.reachable, r)
	r = Spatial.reach(root, Vector3(-4, 0, -4), Vector3(0, 5, 0))
	ok("a point far above the mesh is reported as off-mesh", not r.reachable and "destination" in r.reason, r)
	# Swap in a mesh split down the middle and ask again on the same frame: the answer
	# must come from the new mesh, not the one the world's map still holds.
	var split := NavigationMesh.new()
	split.vertices = PackedVector3Array([Vector3(-5,0,-5), Vector3(-1,0,-5), Vector3(-1,0,5), Vector3(-5,0,5), Vector3(1,0,-5), Vector3(5,0,-5), Vector3(5,0,5), Vector3(1,0,5)])
	split.add_polygon(PackedInt32Array([0,1,2,3])); split.add_polygon(PackedInt32Array([4,5,6,7]))
	reg.navigation_mesh = split
	r = Spatial.reach(root, Vector3(-4, 0, -4), Vector3(4, 0, 4))
	ok("a re-baked mesh is used at once (no stale answer)", not r.reachable, r)
	print("SPATIAL %d failed" % fails)
	quit(1 if fails else 0)
