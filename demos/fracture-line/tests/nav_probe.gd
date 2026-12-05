## Prints where the navigation mesh is closest to some points (zone debugging).
##   godot --headless --path demos/fracture-line -s tests/nav_probe.gd -- level x,y,z x,y,z ...
extends SceneTree

const Level := preload("res://scripts/level.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var level: Node3D = Level.new()
	root.add_child(level)
	level.build(int(args[0]), false)
	for i in 10:
		await physics_frame
		await process_frame
	var map: RID = level.region.get_navigation_map()
	for a in args.slice(1):
		if a.contains(">"):
			var ends := a.split(">")
			var f := ends[0].split_floats(",")
			var t := ends[1].split_floats(",")
			var path := NavigationServer3D.map_get_path(map, Vector3(f[0], f[1], f[2]), Vector3(t[0], t[1], t[2]), true)
			print("path %s: %s" % [a, path])
			continue
		var c := a.split_floats(",")
		var p := Vector3(c[0], c[1], c[2])
		var q := NavigationServer3D.map_get_closest_point(map, p)
		print("%s -> %s (%.2f)" % [p, q.snapped(Vector3.ONE * 0.01), p.distance_to(q)])
	quit()
