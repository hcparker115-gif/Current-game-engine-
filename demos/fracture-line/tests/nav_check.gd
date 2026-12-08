## Runs Current AI's navigation checks on each level as the game builds it:
##  - navigation_steps: does a baked mesh send enemies over a lip taller than they can step up
##    (enemy.gd MAX_STEP)?
##  - navigation_fit: does every enemy kind that can appear on the level path on a mesh baked for
##    a body its size (level.gd NAV_SIZES, Enemy.body_size)?
##  - navigation_islands: does any spawn, or the player's start, stand on walkable ground cut off
##    from the rest of the level?
##  - reach: on each kind's own map, does a path from every spawn end within STRANDED_GAP of the
##    player's start? (A larger body's mesh is narrower: a gap only small enemies fit closes.)
## Needs the Current AI add-on in the project, which the game itself doesn't ship:
##   cp -R ../../ai/addons/current_ai addons/current_ai
##   godot --headless --path . -s tests/nav_check.gd -- [step=0.5] [level, default all]
## Prints "NAV CHECK <n> findings"; nightly CI fails on anything but 0.
extends SceneTree

const Level := preload("res://scripts/level.gd")
const Campaign := preload("res://scripts/campaign.gd")
const Enemy := preload("res://scripts/enemy.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not ResourceLoader.exists("res://addons/current_ai/core/checks.gd"):
		printerr("copy ai/addons/current_ai into this project first (see the top of this file)")
		quit(2)
		return
	var Checks = load("res://addons/current_ai/core/checks.gd")
	var args := OS.get_cmdline_user_args()
	var step := float(args[0]) if args.size() > 0 else 0.5
	var levels := [int(args[1])] if args.size() > 1 else [0, 1, 2, 3]
	var total := 0
	for i in levels:
		var level: Node3D = Level.new()
		root.add_child(level)
		level.build(i, false)
		for f in 3:
			await physics_frame
		var agents := []
		for k in Campaign.ENEMIES:
			if Campaign.can_appear(i, k):
				var b := Enemy.body_size(k)
				agents.append({"name": k, "radius": b.x, "height": b.y, "regions": [Level.NAV_SIZES[Level.nav_size(k)].name]})
		# Spawns and the player's start as markers, so navigation_islands fails on one that stands
		# on a walkable island with no way to the rest of the level.
		for p: Vector3 in level.spawns + [level.player_start]:
			var mk := Marker3D.new()
			level.add_child(mk)
			mk.global_position = p
			mk.add_to_group("spawn")
		var prof: Dictionary = Checks.merge_profile({"agent": {"step": step}, "agents": agents}).profile
		var t := Time.get_ticks_msec()
		var r: Dictionary = Checks.new(level, prof).run(level, ["navigation_steps", "navigation_fit", "navigation_islands"])
		var baked: Array = level.regions.filter(func(x): return x != null).map(func(x): return "%s %d polygons" % [x.name, x.navigation_mesh.get_polygon_count()])
		print("level %d: %s" % [i, ", ".join(baked)])
		print("level %d: %s, %d findings, %d ms" % [i, r.result, r.findings.size(), Time.get_ticks_msec() - t])
		# Islands nothing spawns on (rooftops, areas behind the arena's barriers) come back as info.
		var info: Array = r.findings.filter(func(f): return f.severity == "info")
		for f in r.findings:
			if f.severity != "info":
				print("   ", f.message)
				total += 1
		if not info.is_empty():
			var n := 0
			for f in info:
				n += int(f.measured.get("more", 1))
			print("level %d: %d walkable islands of %.0f m² or more off the main area, none with a spawn on it (info)" % [i, n, prof.island_min_area])
		var maps := {}
		for k in Campaign.ENEMIES:
			if Campaign.can_appear(i, k):
				maps[level.nav_map_for(k)] = maps.get(level.nav_map_for(k), []) + [k]
		# Paths come back empty until the navigation server has synced each map with this level's
		# regions (the default map keeps the last level's iteration count, so wait for it to move).
		var seen := {}
		for m in maps:
			seen[m] = NavigationServer3D.map_get_iteration_id(m)
		for f in 120:
			await physics_frame
			await process_frame
			if f >= 3 and maps.keys().all(func(m): return NavigationServer3D.map_get_iteration_id(m) > seen[m]):
				break
		var worst := 0.0
		var longest := 0.0
		var paths := 0
		for m in maps:
			var home := NavigationServer3D.map_get_closest_point(m, level.player_start)
			for sp in level.spawns:
				var from := NavigationServer3D.map_get_closest_point(m, sp)
				var path := NavigationServer3D.map_get_path(m, from, home, true)
				var gap := INF if path.is_empty() else path[path.size() - 1].distance_to(home)
				paths += 1
				worst = maxf(worst, gap)
				var length := 0.0
				for j in range(1, path.size()):
					length += path[j].distance_to(path[j - 1])
				longest = maxf(longest, length)
				if gap > Enemy.STRANDED_GAP or from.distance_to(sp) > 3.0:
					total += 1
					print("    %s cannot reach the player's start from the spawn at %s (starts %.1f m from it, path ends %.1f m short)" % [
						"/".join(maps[m]), sp, from.distance_to(sp), gap])
		print("level %d: reach: %d spawn paths on %d map(s), longest %.0f m, largest end gap %.2f m" % [i, paths, maps.size(), longest, worst])
		level.queue_free()
		await process_frame
	print("NAV CHECK %d findings" % total)
	quit()
