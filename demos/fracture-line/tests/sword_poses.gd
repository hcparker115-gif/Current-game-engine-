## Renders the Riftward in hand in the real game: the blade forming (stowed -> deployed), the rest
## pose, and each move's wind-up and follow-through. Writes OUT_DIR/<n>_<pose>.png and a sheet.
##   godot --resolution 960x540 --path demos/fracture-line -s tests/sword_poses.gd -- OUT_DIR [yaw, in half-turns]
extends SceneTree

var game
var p


func _initialize() -> void:
	_run.call_deferred()


func _shot(out: String, name: String, shots: Array) -> void:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var f := out.path_join("%02d_%s.png" % [shots.size() + 1, name])
	root.get_texture().get_image().save_png(f)
	shots.append(f)


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	var scene: Node = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await process_frame
	game = scene
	game.start_level(0)
	game._countdown = -1.0
	p = game.player
	game.hud.visible = false
	for i in 30:
		await physics_frame
	p.rotation.y = PI * float(OS.get_cmdline_user_args()[1]) if OS.get_cmdline_user_args().size() > 1 else 0.0
	var s = p.sword
	var shots: Array = []
	p.toggle_sword()
	s.set_process(false)
	# the blade forming: the player's tick is paused so the deploy can be held at each stage
	p.set_physics_process(false)
	for d in [0.0, 0.35, 0.6, 1.0]:
		s.deploy = d
		for i in 20:
			s._animate(0.05)
		await _shot(out, "deploy_%d" % int(d * 100), shots)
	var Campaign = load("res://scripts/campaign.gd")
	for mv in ["light0", "light1", "light2", "heavy", "phase"]:
		var kind: String = "light" if mv.begins_with("light") else mv
		var d: Dictionary = game.campaign.melee_move(kind, int(mv.substr(5)) if kind == "light" else 0)
		if kind == "heavy":
			d.hit = d.windup
		s.move = mv
		s._mv = d
		var hit := float(d.hit)
		var sweep := 0.09 if mv != "heavy" else 0.12
		for pair in [["windup", maxf(hit - sweep * 0.6, 0.0) - 0.001], ["through", hit + sweep * 0.4 - 0.001]]:
			s._t = pair[1]
			s._animate(0.016)
			await _shot(out, "%s_%s" % [mv, pair[0]], shots)
	s.move = ""
	var imgs: Array[Image] = []
	for f in shots:
		imgs.append(Image.load_from_file(f))
	var w := imgs[0].get_width()
	var h := imgs[0].get_height()
	var cols := 4
	var sheet := Image.create(w * cols, h * int(ceil(imgs.size() / float(cols))), false, imgs[0].get_format())
	for i in imgs.size():
		sheet.blit_rect(imgs[i], Rect2i(0, 0, w, h), Vector2i((i % cols) * w, (i / cols) * h))
	sheet.save_png(out.path_join("sheet.png"))
	print("sword poses: %d" % shots.size())
	quit()
