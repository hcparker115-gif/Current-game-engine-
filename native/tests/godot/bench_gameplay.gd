# SpatialQuery and ProjectileSim against the GDScript they replace, at test-bed size and
# at horde sizes. Prints a markdown table of milliseconds per frame.
#
#   godot --headless --path native/tests/godot -s bench_gameplay.gd [-- --frames=N]
#
# The GDScript baselines are the code Fracture Line runs today: every enemy pushing away
# from every other (enemy.gd), and spit globs as nodes, each stepped with a physics ray
# (game.gd _bolts_step). The same work is also timed with a GDScript spatial hash, so the
# native number is not only compared against an O(n^2) loop.
extends SceneTree

var frames := 60
var rng := RandomNumberGenerator.new()
var rows: Array[String] = []


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--frames="):
			frames = int(a.substr(9))
	_run.call_deferred()


func _run() -> void:
	rng.seed = 5
	rows.append("| Work | Count | GDScript as in Fracture Line (ms) | GDScript spatial hash (ms) | Native (ms) | vs Fracture Line | vs hash | Notes |")
	rows.append("|---|---:|---:|---:|---:|---:|---:|---|")
	for n in [40, 400, 4000]:
		_bench_separation(n)
	for n in [40, 400, 4000]:
		_bench_nearest(n)
	await _bench_projectiles_world()
	for n in [100, 1000, 10000]:
		await _bench_projectiles(n)
	for r in rows:
		print(r)
	print("BENCH DONE")
	quit()


func _bodies(n: int) -> Array:
	# The arena grows with the horde, so density stays like a busy Fracture Line wave.
	var side := sqrt(float(n)) * 3.0
	var out := []
	for i in n:
		out.append({"pos": Vector3(rng.randf_range(-side, side), 0.0, rng.randf_range(-side, side)), "size": rng.randf_range(0.7, 1.4)})
	return out


func _drift(b: Array, f: int) -> void:
	for i in b.size():
		b[i].pos += Vector3(sin(f * 0.1 + i), 0.0, cos(f * 0.13 + i)) * 0.05


func _bench_separation(n: int) -> void:
	var b := _bodies(n)
	# GDScript, as enemy.gd: every body against every other.
	var gd_ms := INF
	if n <= 4000:
		var t := Time.get_ticks_usec()
		var fr := frames if n <= 400 else maxi(3, frames / 20)
		for f in fr:
			_drift(b, f)
			for e in b:
				var sep := Vector3.ZERO
				for o in b:
					if o == e:
						continue
					var d: Vector3 = e.pos - o.pos
					d.y = 0.0
					var r: float = (e.size + o.size) * 0.45
					var l := d.length()
					if l < r and l > 0.001:
						sep += d / l * (r - l) / r
				e["sep"] = sep
		gd_ms = (Time.get_ticks_usec() - t) / 1000.0 / fr
	# GDScript with a spatial hash (what a careful script would do).
	var t2 := Time.get_ticks_usec()
	for f in frames:
		_drift(b, f)
		var cell := 2.0
		var grid := {}
		for i in b.size():
			var k := Vector2i(floori(b[i].pos.x / cell), floori(b[i].pos.z / cell))
			if not grid.has(k):
				grid[k] = []
			grid[k].append(i)
		for i in b.size():
			var e: Dictionary = b[i]
			var sep := Vector3.ZERO
			var k := Vector2i(floori(e.pos.x / cell), floori(e.pos.z / cell))
			for dx in [-1, 0, 1]:
				for dz in [-1, 0, 1]:
					for j in grid.get(k + Vector2i(dx, dz), []):
						if j == i:
							continue
						var o: Dictionary = b[j]
						var d: Vector3 = e.pos - o.pos
						d.y = 0.0
						var r: float = (e.size + o.size) * 0.45
						var l := d.length()
						if l < r and l > 0.001:
							sep += d / l * (r - l) / r
			e["sep2"] = sep
	var hash_ms := (Time.get_ticks_usec() - t2) / 1000.0 / frames
	# Native: radius = size * 0.45, so a pair pushes at the same distance as the script's.
	var q := SpatialQuery.new()
	q.cell_size = 2.0
	var handles := PackedInt64Array()
	var positions := PackedVector3Array()
	for i in b.size():
		q.set_item(i + 1, b[i].pos, b[i].size * 0.45)
		handles.append(i + 1)
		positions.append(b[i].pos)
	var t3 := Time.get_ticks_usec()
	var sep_native := PackedVector3Array()
	for f in frames:
		_drift(b, f)
		for i in b.size():
			positions[i] = b[i].pos
		q.move_items(handles, positions)
		sep_native = q.get_separation(handles)
	var nat_ms := (Time.get_ticks_usec() - t3) / 1000.0 / frames
	# Same answer as the script (to float rounding): the comparison is like for like.
	# The script's answer on the same (final) positions.
	var worst := 0.0
	for i in b.size():
		var sep := Vector3.ZERO
		for j in b.size():
			if j == i:
				continue
			var d: Vector3 = b[i].pos - b[j].pos
			d.y = 0.0
			var r: float = (b[i].size + b[j].size) * 0.45
			var l := d.length()
			if l < r and l > 0.001:
				sep += d / l * (r - l) / r
		worst = maxf(worst, (sep_native[i] - sep).length())
	_row("Separation (every enemy, every frame)", n, gd_ms, hash_ms, nat_ms, "largest difference from the script's push: %s" % String.num_scientific(worst))


func _bench_nearest(n: int) -> void:
	# Each of n/10 turrets (or bots) finds its nearest enemy.
	var b := _bodies(n)
	var shooters := []
	for i in maxi(4, n / 10):
		shooters.append(Vector3(rng.randf_range(-20, 20), 0, rng.randf_range(-20, 20)))
	var t := Time.get_ticks_usec()
	var got_gd := []
	for f in frames:
		got_gd.clear()
		for s in shooters:
			var best := -1
			var bd := INF
			for i in b.size():
				var d: float = s.distance_squared_to(b[i].pos)
				if d < bd:
					bd = d
					best = i
			got_gd.append(best + 1)
	var gd_ms := (Time.get_ticks_usec() - t) / 1000.0 / frames
	var q := SpatialQuery.new()
	q.cell_size = 4.0
	for i in b.size():
		q.set_item(i + 1, b[i].pos, 0.0)
	var t3 := Time.get_ticks_usec()
	var got := []
	for f in frames:
		got.clear()
		for s in shooters:
			got.append(q.nearest(s))
	var nat_ms := (Time.get_ticks_usec() - t3) / 1000.0 / frames
	_row("Nearest enemy for n/10 shooters", n, gd_ms, -1.0, nat_ms, "same answers: %s" % [got == got_gd])


func _bench_projectiles_world() -> void:
	# A floor, so the physics world has something in it.
	var floor_body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1000, 1, 1000)
	cs.shape = box
	floor_body.add_child(cs)
	floor_body.position = Vector3(0, -0.5, 0)
	root.add_child(floor_body)
	await physics_frame
	await physics_frame


func _bench_projectiles(n: int) -> void:
	var space := root.world_3d.direct_space_state
	var side := sqrt(float(n)) * 4.0
	var shots := []
	for i in n:
		shots.append({"pos": Vector3(rng.randf_range(-side, side), rng.randf_range(0.5, 3.0), rng.randf_range(-side, side)),
			"vel": Vector3(rng.randf_range(-20, 20), rng.randf_range(-2, 2), rng.randf_range(-20, 20))})
	# GDScript, as game.gd: a node per glob, a ray per glob per frame.
	var parent := Node3D.new()
	root.add_child(parent)
	var bolts := []
	for s in shots:
		var m := Node3D.new()
		parent.add_child(m)
		m.global_position = s.pos
		bolts.append({"node": m, "vel": s.vel, "life": 1e9})
	var dt := 1.0 / 60.0
	var t := Time.get_ticks_usec()
	for f in frames:
		for bo in bolts:
			var nd: Node3D = bo.node
			var p0 := nd.global_position
			var p1: Vector3 = p0 + bo.vel * dt
			bo.life -= dt
			var q := PhysicsRayQueryParameters3D.create(p0, p1, 1)
			var r := space.intersect_ray(q)
			if r.is_empty():
				nd.global_position = p1
	var gd_ms := (Time.get_ticks_usec() - t) / 1000.0 / frames
	parent.free()
	# Native, the same world rays.
	var ps := ProjectileSim.new()
	ps.gravity = Vector3.ZERO
	ps.world = root.world_3d
	ps.world_collision_mask = 1
	for s in shots:
		ps.spawn(s.pos, s.vel, 0.0, 0.0, 1e9)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var t2 := Time.get_ticks_usec()
	for f in frames:
		ps.step(dt)
		ps.update_multimesh(mm)
	var nat_ms := (Time.get_ticks_usec() - t2) / 1000.0 / frames
	# Native against 400 targets in a SpatialQuery, no world rays (shots that only hit bodies).
	var tq := SpatialQuery.new()
	for i in 400:
		tq.set_item(i + 1, Vector3(rng.randf_range(-side, side), 1.0, rng.randf_range(-side, side)), 0.5)
	var ps2 := ProjectileSim.new()
	ps2.gravity = Vector3.ZERO
	ps2.targets = tq
	var t3 := Time.get_ticks_usec()
	var spawned := 0
	for f in frames:
		while ps2.get_count() < n:
			var s: Dictionary = shots[spawned % n]
			spawned += 1
			ps2.spawn(s.pos, s.vel, 1.0, 0.05, 2.0)
		ps2.step(dt)
	var tgt_ms := (Time.get_ticks_usec() - t3) / 1000.0 / frames
	_row("Projectiles stepped with a world ray each", n, gd_ms, -1.0, nat_ms, "against 400 target spheres instead of world rays: %.3f ms" % tgt_ms)
	await process_frame


func _row(what: String, n: int, gd: float, hashed: float, nat: float, note: String) -> void:
	var nat_c := maxf(nat, 0.0005)
	rows.append("| %s | %d | %s | %s | %.3f | %s | %s | %s |" % [what, n,
		"%.3f" % gd if gd < INF else "-", "%.3f" % hashed if hashed >= 0.0 else "-", nat,
		"%.0fx" % (gd / nat_c) if gd < INF else "-", "%.0fx" % (hashed / nat_c) if hashed >= 0.0 else "-", note])
