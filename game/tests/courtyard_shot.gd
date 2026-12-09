# Renders the courtyard from a few fixed cameras (no hero, no enemies) for review:
#   xvfb-run -a godot --path demos/ashen-court -s tests/courtyard_shot.gd -- OUT_DIR
extends SceneTree

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "user://shots"
	DirAccess.make_dir_recursive_absolute(out)
	var court: Node3D = load("res://scripts/courtyard.gd").new()
	root.add_child(court)
	court.build()
	var cam := Camera3D.new()
	cam.fov = 60.0
	root.add_child(cam)
	var shots := {
		"yard": [Vector3(-6.5, 1.7, 7.5), Vector3(2.0, 1.0, -4.0)],
		"gate": [Vector3(2.5, 1.7, -3.0), Vector3(0.0, 1.2, -9.0)],
		"high": [Vector3(-12.0, 9.0, 12.0), Vector3(0.0, 0.0, 0.0)],
		"wall": [Vector3(3.0, 1.2, 4.5), Vector3(7.0, 1.0, 8.6)],
	}
	for n: String in shots:
		cam.look_at_from_position(shots[n][0], shots[n][1], Vector3.UP)
		for i in 8:
			await process_frame
		root.get_texture().get_image().save_png(out.path_join(n + ".png"))
	var regs := NavigationServer3D.get_maps()
	print("SHOT OK: navmesh polygons %d" % court.nav_region.navigation_mesh.get_polygon_count())
	quit()
