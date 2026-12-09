# Renders the hero and one of each enemy side by side in the courtyard for model review:
# (run as a scene so the Art and Settings autoloads exist)
#   xvfb-run -a godot --path game res://tests/lineup_shot.tscn -- OUT_DIR [proposed|stand-in]
extends Node

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var a := OS.get_cmdline_user_args()
	var out: String = a[0] if a.size() > 0 else "user://lineup"
	Settings.looks = a[1] if a.size() > 1 else "proposed"
	DirAccess.make_dir_recursive_absolute(out)
	var court: Courtyard = load("res://scripts/courtyard.gd").new()
	add_child(court)
	court.build()
	var hero := Hero.new()
	court.add_child(hero)
	hero.global_position = Vector3(-1.8, 0.05, 0)
	var x := -0.2
	for k in ["skeleton", "ghoul", "brute"]:
		var e := Enemy.new()
		e.setup(k, hero, null)
		court.add_child(e)
		e.global_position = Vector3(x, 0.05, 0)
		e.set_physics_process(false)
		x += 1.5 if k != "ghoul" else 1.9
	hero.set_physics_process(false)
	var cam := Camera3D.new()
	cam.fov = 45.0
	add_child(cam)
	for shot in [["front", Vector3(0.8, 1.5, -6.2)], ["three_quarter", Vector3(4.6, 1.8, -4.4)]]:
		cam.look_at_from_position(shot[1], Vector3(0.6, 1.0, 0), Vector3.UP)
		for i in 8:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out.path_join("%s_%s.png" % [a[1] if a.size() > 1 else "proposed", shot[0]]))
	print("LINEUP OK")
	get_tree().quit()
