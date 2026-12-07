## Renders the first-person arms holding each forged gun and the Riftward, in the real game: from
## the player's eye, and (with "side") from a camera beside the hands, to check the grips.
## Writes OUT_DIR/<n>_<weapon>.png and a sheet.
##   godot --resolution 960x540 --path demos/fracture-line -s tests/arms_poses.gd -- OUT_DIR [side [left] | close | closeleft]
extends SceneTree

const Campaign := preload("res://scripts/campaign.gd")


func _initialize() -> void:
	_run.call_deferred()


func _shot(out: String, name: String, shots: Array) -> void:
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var f := out.path_join("%02d_%s.png" % [shots.size() + 1, name])
	root.get_texture().get_image().save_png(f)
	shots.append(f)


## Puts the camera 0.25 m from a hand, looking at it from the outside (the back of the hand).
func _frame(cam: Camera3D, p, side: String) -> void:
	var palm: Node3D = p.arms.sides[side].palm
	if not palm.visible:
		return
	var c: Vector3 = palm.global_transform * Vector3(0, 0, -0.06)
	var from: Vector3 = c + (palm.global_basis.y.normalized() * 0.7 + p.camera.global_basis.z * 0.5 + p.camera.global_basis.y * 0.3).normalized() * 0.25
	cam.global_transform = Transform3D(Basis.looking_at(c - from, p.camera.global_basis.y), from)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	var side := args.size() > 1 and args[1] in ["side", "close", "closeleft"]
	var close := "" if args.size() < 2 or not args[1].begins_with("close") else ("left" if args[1] == "closeleft" else "right")
	DirAccess.make_dir_recursive_absolute(out)
	var game: Node = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	await process_frame
	game.start_level(0)
	game._countdown = -1.0
	game.hud.visible = false
	var p = game.player
	for w in Campaign.WEAPONS:
		if not game.campaign.owned.has(w.id):
			game.campaign.owned[w.id] = 0
	p.arsenal.refresh_loadout(true)
	for i in 30:
		await physics_frame
	p.rotation.y = PI
	var cam: Camera3D
	if side:
		cam = Camera3D.new()
		cam.near = 0.01
		p.camera.add_child(cam)
		var at := Vector3(0.55, 0.0, -0.2) if args.size() < 3 else Vector3(-0.6, 0.0, -0.2)
		cam.transform = Transform3D(Basis.looking_at(Vector3(0.1, -0.25, -0.5) - at, Vector3.UP), at)
		var lamp := OmniLight3D.new()
		lamp.omni_range = 3.0
		lamp.light_energy = 0.8
		cam.add_child(lamp)
		cam.current = true
	var shots: Array = []
	var ids: Array = p.arsenal.order.duplicate()
	for i in ids.size():
		p.arsenal.switch_to(i)
		for k in 30:
			await physics_frame
		if close != "":
			_frame(cam, p, close)
		await _shot(out, ids[i], shots)
	if p.sword:
		p.toggle_sword()
		for k in 40:
			await physics_frame
		if close != "":
			_frame(cam, p, "right")
		await _shot(out, "riftward", shots)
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
	print("arms poses: %d" % shots.size())
	quit()
