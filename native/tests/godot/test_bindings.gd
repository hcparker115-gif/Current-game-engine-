# Behaviour tests for Current Native's bindings, run inside a real Godot.
# Prints "BINDINGS OK" and exits 0 when every check passes.
#
#   godot --headless --path native/tests/godot -s test_bindings.gd
extends SceneTree

var checks := 0
var failed := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		printerr("FAIL ", what)


func _init() -> void:
	_deterministic_math()
	_golden_trace()
	_flow_field()
	_crowd_civilians()
	_crowd_big_field()
	_spatial_query()
	_projectile_sim()
	_finish.call_deferred()


# Tests that need a physics world that has stepped once.
func _finish() -> void:
	await _projectile_world()
	print("%d checks, %d failed" % [checks, failed])
	print("BINDINGS OK" if failed == 0 else "BINDINGS FAILED")
	quit(1 if failed else 0)


func _spatial_query() -> void:
	var q := SpatialQuery.new()
	q.cell_size = 1.5
	check(q.cell_size == 1.5, "SpatialQuery cell_size")
	check(q.set_item(11, Vector3(0, 0, 0), 0.5) and q.set_item(12, Vector3(2, 0, 0), 0.5, 2) and q.set_item(13, Vector3(5, 0, 0), 1.0), "set_item")
	check(q.get_item_count() == 3 and q.has_item(12) and not q.has_item(14), "count and has_item")
	check(q.query_sphere(Vector3(1.2, 0, 0), 0.75) == PackedInt64Array([12, 11]), "query_sphere: nearest surface first")
	check(q.query_sphere(Vector3(1.2, 0, 0), 0.75, 1) == PackedInt64Array([11]), "query_sphere: layers")
	check(q.query_sphere(Vector3(1.1, 0, 0), 10.0, 0xFFFFFFFF, 2).size() == 2, "query_sphere: max_results")
	check(q.nearest(Vector3(4.5, 0, 0)) == 13 and q.nearest(Vector3(4.5, 0, 0), INF, 0xFFFFFFFF, 13) == 12, "nearest, and ignore")
	check(q.nearest(Vector3(40, 0, 0), 1.0) == 0, "nearest: 0 when nothing is within max_distance")
	check(q.nearest_k(Vector3(0, 0, 0), 2) == PackedInt64Array([11, 12]), "nearest_k")
	check(q.query_box(AABB(Vector3(1.6, -1, -1), Vector3(4, 2, 2))) == PackedInt64Array([12, 13]), "query_box")
	var hit := q.raycast(Vector3(-5, 0, 0), Vector3(10, 0, 0))
	check(hit.get("handle") == 11 and hit.position.is_equal_approx(Vector3(-0.5, 0, 0)) and hit.normal.is_equal_approx(Vector3(-1, 0, 0)), "raycast: first hit, its point and normal")
	check(q.raycast(Vector3(-5, 3, 0), Vector3(10, 3, 0)).is_empty(), "raycast: miss is empty")
	var sw := q.sweep(Vector3(-5, 0, 0), Vector3(10, 0, 0), 0.0, 0xFFFFFFFF, PackedInt64Array([12]))
	check(sw.handles == PackedInt64Array([11, 13]) and sw.fractions.size() == 2 and sw.fractions[0] < sw.fractions[1], "sweep: in order, ignore")
	check(q.move_items(PackedInt64Array([12, 99]), PackedVector3Array([Vector3(0.6, 0, 0), Vector3.ZERO])) == 1, "move_items moves the known ones")
	check(q.get_pairs() == PackedInt64Array([11, 12]), "get_pairs")
	var sep := q.get_separation(PackedInt64Array([11, 12, 13]))
	check(sep[0].x < 0.0 and sep[1].x > 0.0 and is_equal_approx(sep[0].x, -sep[1].x) and sep[2] == Vector3.ZERO, "get_separation pushes the pair apart")
	check(q.get_handles() == PackedInt64Array([11, 12, 13]) and q.get_item_position(12) == Vector3(0.6, 0, 0) and q.get_item_radius(13) == 1.0, "item getters")
	check(q.remove_item(11) and not q.remove_item(11) and q.get_item_count() == 2, "remove_item")
	q.clear()
	check(q.get_item_count() == 0, "clear")


func _projectile_sim() -> void:
	var t := SpatialQuery.new()
	t.set_item(7, Vector3(10, 1, 0), 0.5)
	t.set_item(8, Vector3(20, 1, 0), 0.5)
	var p := ProjectileSim.new()
	p.targets = t
	p.gravity = Vector3.ZERO
	var a := p.spawn(Vector3(0, 1, 0), Vector3(60, 0, 0), 12.0, 0.05, 3.0, 0xFFFFFFFF, 0, 1, 5)
	check(a != 0 and p.is_alive(a) and p.get_count() == 1, "spawn")
	var hits := []
	for i in 30:
		p.step(1.0 / 30.0)
		var ev := p.get_events()
		for k in ev.ids.size():
			hits.append([ev.targets[k], ev.kinds[k], ev.stopped[k], ev.tags[k], ev.damage[k]])
	check(hits == [[7, ProjectileSim.EVENT_HIT, 0, 5, 12.0], [8, ProjectileSim.EVENT_HIT, 1, 5, 12.0]], "pierces the first target, stops in the second: %s" % [hits])
	check(not p.is_alive(a) and p.get_count() == 0, "gone after it stopped")
	var b := p.spawn(Vector3.ZERO, Vector3(1, 0, 0), 0.0, 0.05, 0.1)
	p.step(0.2)
	check(p.get_events().kinds == PackedByteArray([ProjectileSim.EVENT_EXPIRED]), "expires")
	check(p.spawn(Vector3.ZERO, Vector3(INF, 0, 0)) == 0, "a bad spawn returns 0")
	var c := p.spawn(Vector3(0, 0, 50), Vector3(0, 0, 3))
	check(p.get_position(c) == Vector3(0, 0, 50) and p.get_velocity(c) == Vector3(0, 0, 3) and p.get_ids() == PackedInt64Array([c]), "getters")
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	p.update_multimesh(mm, 0.1)
	check(mm.visible_instance_count == 1 and mm.instance_count >= 1, "update_multimesh sizes the MultiMesh")
	# Read back from the buffer: a headless (dummy) renderer keeps no instance transforms.
	var f := mm.buffer
	var xf := Transform3D(Vector3(f[0], f[4], f[8]), Vector3(f[1], f[5], f[9]), Vector3(f[2], f[6], f[10]), Vector3(f[3], f[7], f[11]))
	check(xf.origin == Vector3(0, 0, 50) and (-xf.basis.z).normalized().is_equal_approx(Vector3(0, 0, 1)) and is_equal_approx(xf.basis.z.length(), 0.3),
		"instances face along the velocity, stretched by speed x stretch")
	check(p.remove(c) and not p.remove(c), "remove")
	check(b != c, "ids are not reused")


func _projectile_world() -> void:
	# A wall 0.2 m thick at x = 5 on the root world's physics.
	var wall := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.2, 10, 10)
	cs.shape = box
	wall.add_child(cs)
	wall.position = Vector3(5, 0, 0)
	root.add_child(wall)
	await physics_frame
	await physics_frame
	var t := SpatialQuery.new()
	t.set_item(1, Vector3(3, 0, 0), 0.5)
	t.set_item(2, Vector3(8, 0, 0), 0.5)
	var p := ProjectileSim.new()
	p.targets = t
	p.world = root.world_3d
	p.world_collision_mask = 1
	p.spawn(Vector3(0, 0, 0), Vector3(60, 0, 0), 1.0, 0.05, 3.0, 0xFFFFFFFF, 0, 5)
	var seen := []
	var at := Vector3.ZERO
	for i in 20:
		p.step(1.0 / 60.0)
		var ev := p.get_events()
		for k in ev.ids.size():
			seen.append(ev.kinds[k])
			at = ev.points[k]
	check(seen == [ProjectileSim.EVENT_HIT, ProjectileSim.EVENT_WORLD] and is_equal_approx(at.x, 4.9), "the wall stops a piercing shot after the target in front of it: %s %s" % [seen, at])
	p.world_collision_mask = 0
	p.spawn(Vector3(0, 0, 0), Vector3(60, 0, 0), 1.0, 0.05, 3.0, 0xFFFFFFFF, 0, 5)
	seen.clear()
	for i in 20:
		p.step(1.0 / 60.0)
		seen.append_array(Array(p.get_events().targets))
	check(seen.has(2), "with world_collision_mask 0 the world is ignored")
	wall.queue_free()


func _deterministic_math() -> void:
	var D = DeterministicMath
	# Values JavaScript (V8) prints for the same calls.
	check(D.sin(1.0) == 0.8414709848078965, "sin(1) matches V8")
	check(D.cos(1.0) == 0.5403023058681398, "cos(1) matches V8")
	check(D.atan2(1.0, -1.0) == 2.356194490192345, "atan2 matches V8")
	check(D.exp(1.0) == 2.718281828459045, "exp(1) is Math.E")
	check(D.log(10.0) == 2.302585092994046, "log(10) matches V8")
	check(D.hypot(3.0, 4.0) == 5.0, "hypot")
	check(D.hash01(1, 2, 3) == D.hash01(1, 2, 3) and D.hash01(1, 2, 3) != D.hash01(1, 2, 4), "hash01 is a pure function")
	var h: float = D.hash01(123)
	check(h >= 0.0 and h < 1.0, "hash01 is in [0, 1)")


func _golden_trace() -> void:
	var state := {"units": [Vector2(1, 2), Vector2(3, 4)], "hp": PackedFloat32Array([10.0, 7.5]), "turn": 3}
	check(GoldenTrace.hash(state) == GoldenTrace.hash(state.duplicate(true)), "equal values hash equally")
	check(GoldenTrace.hash(1) != GoldenTrace.hash(1.0), "int and float hash differently")
	check(GoldenTrace.hash(NAN) == GoldenTrace.hash(-NAN), "every NaN hashes the same")
	check(GoldenTrace.hash([1, [2, 3]]) != GoldenTrace.hash([[1, 2], 3]), "nesting matters")

	var a := _run(0)
	check(a.get_checkpoint_count() == 5, "five checkpoints recorded")
	var path := "user://golden_test.txt"
	check(a.save(path) == OK, "saved")
	var same := _run(0).compare_file(path)
	check(same.ok and same.matched == 5 and same.expected == 5, "an identical run matches")
	var off := _run(3).compare_file(path)
	check(not off.ok and off.matched == 3, "a change at step 30 is found at checkpoint 4")
	check(String(off.message).contains("last match: 20 world"), "the report names the last matching checkpoint")
	var missing := _run(0).compare_file("user://does_not_exist.txt")
	check(not missing.ok and String(missing.message).contains("record one"), "a missing golden file is explained")
	var bad := a.compare_text("not a trace")
	check(not bad.ok and String(bad.message).contains("malformed"), "a malformed golden file is explained")
	var t := GoldenTrace.new()
	check(t.put(1).put("x") == t, "put() chains")
	t.clear()
	check(t.get_checkpoint_count() == 0 and t.get_text() == "", "clear() empties the trace")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# A toy simulation: five steps, one checkpoint each. `bump` changes the state at
# checkpoint index `bump` (0 means never).
func _run(bump: int) -> GoldenTrace:
	var t := GoldenTrace.new()
	var pos := Vector2.ZERO
	for i in 5:
		pos += Vector2(DeterministicMath.cos(i), DeterministicMath.sin(i))
		if bump > 0 and i == bump:
			pos.x += 0.001
		t.put(pos).put(i)
		t.checkpoint(i * 10, "world", "x=%.2f" % pos.x)
	return t


func _flow_field() -> void:
	# A 10x5 grid of 10 px cells with a wall down column 5, open only at row 4.
	var f := FlowField.new()
	f.configure(Vector2i(10, 5), 10.0)
	check(f.get_size() == Vector2i(10, 5) and f.get_cell_size() == 10.0, "FlowField size")
	var b := PackedByteArray()
	b.resize(50)
	for y in 4:
		b[y * 10 + 5] = 1
	f.set_blocked(b)
	f.set_goals([Vector2i(0, 0)])
	f.rebuild()
	check(f.rebuild_ms >= 0.0, "rebuild_ms set")
	check(f.get_cell_distance(Vector2i(0, 0)) == 0.0, "goal distance 0")
	check(f.get_cell_distance(Vector2i(1, 0)) == 1.0, "one straight step is 1 cell")
	check(is_equal_approx(f.get_cell_distance(Vector2i(1, 1)), 1.4), "one diagonal step is 1.4 cells")
	check(f.get_cell_distance(Vector2i(5, 0)) == INF, "blocked cell unreachable")
	check(f.is_cell_blocked(Vector2i(5, 0)) and not f.is_cell_blocked(Vector2i(5, 4)), "is_cell_blocked")
	check(f.cell_at(Vector2(15, 25)) == Vector2i(1, 2) and f.cell_at(Vector2(-1, 0)) == Vector2i(-1, -1), "cell_at")
	check(f.cell_center(Vector2i(1, 2)) == Vector2(15, 25), "cell_center")
	var path := f.get_path(Vector2(95, 5))
	check(path.size() > 0 and path[0] == Vector2(95, 5) and path[-1] == Vector2(5, 5), "path runs from start cell to goal")
	var through_gap := false
	for p in path:
		if f.cell_at(p) == Vector2i(5, 4):
			through_gap = true
		check(not f.is_cell_blocked(f.cell_at(p)), "path avoids blocked cells")
	check(through_gap, "path goes through the gap")
	check(f.direction_at(Vector2(5, 5)) == Vector2.ZERO, "no direction at the goal")
	var d := f.direction_at(Vector2(15, 5))
	check(is_equal_approx(d.length(), 1.0) and d.x < 0, "direction points toward the goal")
	check(f.get_distances().size() == 50, "get_distances covers every cell")
	# Four-way and costs.
	f.diagonals = false
	f.rebuild()
	check(f.get_cell_distance(Vector2i(1, 1)) == 2.0, "four-way: diagonal is two steps")
	f.diagonals = true
	f.set_cell_cost(Vector2i(1, 0), 30)
	f.rebuild()
	check(f.get_cell_distance(Vector2i(1, 0)) == 4.0, "cell cost adds tenths of a cell")
	f.set_costs(PackedByteArray())
	# Distance cap.
	f.max_distance = 3.0
	f.rebuild()
	check(f.max_distance == 3.0 and f.get_cell_distance(Vector2i(3, 0)) == 3.0 and f.get_cell_distance(Vector2i(4, 0)) == INF, "max_distance cap")
	check(not f.is_reachable(Vector2(45, 5)) and f.get_path(Vector2(45, 5)).is_empty(), "beyond the cap: unreachable, no path")
	f.max_distance = 0.0
	# Bad input gives errors and leaves the field alone.
	f.configure(Vector2i(0, 5), 10.0)
	f.configure(Vector2i(100000, 100000), 10.0)
	f.set_blocked(PackedByteArray([1, 2, 3]))
	f.set_goals([Vector2i(99, 99)])
	f.set_cell_cost(Vector2i(0, 0), 999)
	check(f.get_size() == Vector2i(10, 5), "bad configure ignored")
	f.rebuild()
	check(f.get_cell_distance(Vector2i(1, 0)) == 1.0, "bad calls left the field unchanged")
	var empty := FlowField.new()
	check(empty.direction_at(Vector2.ZERO) == Vector2.ZERO and empty.get_path(Vector2.ZERO).is_empty(), "unconfigured field returns safe values")

	# update(): a local repair equals a full rebuild.
	var u := FlowField.new()
	u.configure(Vector2i(64, 64), 8.0)
	var wall := PackedByteArray()
	wall.resize(64 * 64)
	for y in 64:
		wall[y * 64 + 32] = 1
	u.set_blocked(wall)
	u.set_goals([Vector2i(63, 32)])
	u.set_cell_cost(Vector2i(60, 60), 200)
	check(u.update() == 2, "FlowField.update: first is a rebuild")
	check(u.update() == 0, "FlowField.update: nothing changed")
	u.set_cell_cost(Vector2i(60, 60), 0)
	check(u.update() == 1, "FlowField.update: a local cost cut repairs")
	var repaired := u.get_distances()
	u.rebuild()
	check(repaired == u.get_distances(), "FlowField.update: repair equals rebuild")
	u.set_cell_blocked(Vector2i(32, 10), false)
	check(u.update() == 2, "FlowField.update: a change reaching half the map rebuilds")
	repaired = u.get_distances()
	u.rebuild()
	check(repaired == u.get_distances(), "FlowField.update: after a rebuild-sized change too")


func _crowd_civilians() -> void:
	# 30x10 tiles of 16 px: hostile goal on the left edge, shelter column on the right.
	var c := CrowdSim.new()
	c.threaded = false
	c.configure(30, 10, 16.0, 3)
	var goal := PackedInt32Array()
	var shelter := PackedInt32Array()
	for y in 10:
		goal.append(y * 30)
		shelter.append(y * 30 + 29)
	c.set_goal(goal, Rect2(0, 0, 16, 160))
	c.set_shelters(shelter)
	c.rebuild_field()
	var field := c.get_shelter_field()
	check(field.size() == 300 and field[29] == 0 and field[28] == 10, "shelter field distances")
	var hostile := c.add_kind({"speed": 2.0, "civ_seek": 6.0})
	var civ := c.add_kind({"civilian": true, "speed": 3.0, "flee_radius": 3.0, "flee_speed": 2.0})
	check(civ == hostile + 1, "civilian kind added")
	check(c.add_kind({"civilian": true, "flee_speed": -1.0}) == -1, "bad flee_speed refused")
	check(c.add_kind({"civilian": true, "flee_radius": INF}) == -1, "bad flee_radius refused")
	var walker := c.spawn(civ, Vector2(20 * 16 + 8, 5 * 16 + 8), 20.0, 0.0, 1.0, false)
	check(c.get_agent_kind(walker) == civ and c.get_agent_kind(-5) == -1, "get_agent_kind")
	check(c.nearest(c.get_agent_position(walker), 16.0) == -1, "queries skip civilians by default")
	c.queries_include_civilians = true
	check(c.nearest(c.get_agent_position(walker), 16.0) == walker, "queries_include_civilians")
	c.queries_include_civilians = false
	var saved := {}
	for i in 240:
		c.advance(1.0 / 60.0)
		var s := c.take_saved()
		if s.id.size() > 0:
			saved = s
			break
	check(saved.size() > 0 and saved.id[0] == walker and saved.kind[0] == civ, "civilian reaches shelter and is saved")
	check(saved.size() > 0 and saved.pos[0].x >= 29 * 16, "saved at the shelter")
	check(not c.is_alive(walker) and c.take_deaths().id.size() == 0, "saved, not dead")
	# A hunter kills a civilian that cannot move; the crowd applies the damage.
	var still := c.add_kind({"civilian": true, "speed": 0.0})
	var victim := c.spawn(still, Vector2(10 * 16 + 8, 5 * 16 + 8), 10.0, 0.0, 1.0, false)
	c.spawn(hostile, Vector2(5 * 16 + 8, 5 * 16 + 8), 30.0, 4.0, 0.3, false)
	var hits_on_agent := 0
	for i in 600:
		c.advance(1.0 / 60.0)
		var a := c.take_attacks()
		for k in a.agent.size():
			if a.on_agent[k] == 1 and a.target[k] == victim:
				hits_on_agent += 1
		if not c.is_alive(victim):
			break
	check(hits_on_agent >= 3, "hunter hits the civilian agent (%d hits)" % hits_on_agent)
	check(not c.is_alive(victim), "civilian killed by the crowd")
	var d := c.take_deaths()
	check(d.id.size() == 1 and d.id[0] == victim and d.kind[0] == still, "civilian death reported")
	c.set_shelters(PackedInt32Array([300]))  # out of range: error, no change
	c.free()


func _crowd_big_field() -> void:
	# A 1024x1024 map with a wall line; breaking it is rebuilt in the background.
	var c := CrowdSim.new()
	c.configure(1024, 1024, 8.0, 1)
	var walls := PackedInt64Array()
	walls.resize(1024 * 1024)
	for y in 1024:
		walls[y * 1024 + 512] = 1 + y
	c.set_walls(walls)
	c.set_goal(PackedInt32Array([512 * 1024 + 1023]), Rect2(1023 * 8, 512 * 8, 8, 8))
	c.rebuild_field()
	var before: int = c.get_field()[512 * 1024]
	for y in range(500, 520):
		walls[y * 1024 + 512] = 0
	c.set_walls(walls)
	c.rebuild_field_later(3)
	check(c.field_pending, "field_pending after rebuild_field_later")
	check(c.get_field()[512 * 1024] == before, "old field until the switch")
	for i in 3:
		c.advance(1.0 / 60.0)
	check(c.field_pending, "still pending for 3 steps")
	c.advance(1.0 / 60.0)
	check(not c.field_pending, "switched on the 4th step")
	check(c.get_field()[512 * 1024] < before, "new field is shorter through the gap")
	c.rebuild_field_later(0)  # error: out of range
	c.rebuild_field_later(600)
	c.free()  # waits for the pending job
