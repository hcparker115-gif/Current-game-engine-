# Foliage board: each proposed foliage species close up in the courtyard's own lighting, then the
# planted courtyard from the gameplay camera height. For review (and the GPU check).
#   godot --path . res://tests/foliage_board.tscn -- OUT_DIR [claude|gpt]
extends Node

const SPOT := Vector3(-3.0, 0, 7.6)     # open floor near the south wall, out of the combat area


func _ready() -> void:
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "user://foliage_board"
	DirAccess.make_dir_recursive_absolute(out)
	Settings.looks = "proposed"
	var ua := OS.get_cmdline_user_args()
	if ua.size() > 1 and ua[1] in ["claude", "gpt"]:
		Settings.foliage = ua[1]
	var yard := Courtyard.new()
	add_child(yard)
	yard.build()
	if yard.foliage:
		yard.foliage.visible = false
	var cam := Camera3D.new()
	cam.fov = 40.0
	add_child(cam)
	cam.make_current()
	var report := {"counts": yard.foliage.counts if yard.foliage else {}}
	var f := Foliage.new()
	f.source = Settings.foliage
	add_child(f)
	f._rng.seed = 1
	for sp: String in Foliage.SPECIES:
		f._load(sp)
	var i := 0
	for sp: String in Foliage.SPECIES:
		var row := Node3D.new()
		add_child(row)
		for v in f._variants[sp]:
			var mi := MeshInstance3D.new()
			mi.mesh = f._meshes["%s/%d" % [sp, v]]
			if sp == "ivy_strip":
				mi.position = Vector3(-4.0 + v * 2.1, 0, 0.002)
				row.add_child(mi)
			else:
				mi.position = SPOT + Vector3((v - 1) * 0.45, 0, 0)
				row.add_child(mi)
		var at: Vector3
		var eye: Vector3
		if sp == "ivy_strip":
			# on the north wall's inner face, beside the gate
			row.position = Vector3(-6.0, 0, -yard.half + 0.125)
			at = row.position + Vector3(-1.0, 1.0, 0)
			eye = at + Vector3(0.8, 0.3, 5.0)
		else:
			at = SPOT + Vector3(0, 0.08, 0)
			eye = SPOT + Vector3(0.5, 0.55, -1.3)
		cam.look_at_from_position(eye, at, Vector3.UP)
		for k in 4:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out.path_join("%d_%s.png" % [i, sp]))
		row.queue_free()
		i += 1
	# the planted courtyard
	if yard.foliage:
		yard.foliage.visible = true
	for v in [["yard_gameplay", Vector3(0, 3.2, 6.5), Vector3(0, 0.8, -2.0)], ["yard_corner", Vector3(-4.0, 2.0, -5.0), Vector3(-9.5, 0.3, -9.5)],
			["yard_wall", Vector3(3.0, 1.6, 4.0), Vector3(9.5, 0.6, 7.0)],
			["props_north", Vector3(-1.0, 2.0, -3.0), Vector3(-2.5, 0.9, -9.5)], ["props_well", Vector3(3.0, 1.9, -3.4), Vector3(6.6, 0.6, -7.2)]]:
		cam.look_at_from_position(v[1], v[2], Vector3.UP)
		for k in 4:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out.path_join("%d_%s.png" % [i, v[0]]))
		i += 1
	var fh := FileAccess.open(out.path_join("foliage_counts.json"), FileAccess.WRITE)
	fh.store_string(JSON.stringify(report, "  "))
	fh.close()
	print("FOLIAGE BOARD: %d images, counts %s" % [i, report.counts])
	get_tree().quit()
