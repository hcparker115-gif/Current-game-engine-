# Renders a forged character (with its held weapons) in a grid of clip frames, for review:
#   xvfb-run -a godot --path game --resolution 1600x900 res://tests/pose_sheet.tscn -- KIND OUT.png clip@t [clip@t ...] [--view front|side|three]
# Each cell: one clip at one time, seen from the chosen side. Run as a scene so the autoloads exist.
extends Node

const CELL := Vector2i(400, 450)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var a := OS.get_cmdline_user_args()
	var kind: String = a[0]
	var out: String = a[1]
	var view := "three"
	var frames: Array = []
	var i := 2
	while i < a.size():
		if a[i] == "--view":
			view = a[i + 1]
			i += 2
			continue
		frames.append(a[i])
		i += 1
	get_window().size = CELL
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.32, 0.33, 0.35)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.55, 0.55, 0.6)
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var floor_ := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(8, 8)
	floor_.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.45, 0.44, 0.42)
	floor_.material_override = fm
	add_child(floor_)
	var rig := Rig.new()
	add_child(rig)
	rig.build(kind)
	var height: float = {"brute": 2.4, "ghoul": 1.7}.get(kind, 1.9)
	var cam := Camera3D.new()
	cam.fov = 40.0
	add_child(cam)
	var d := height * 1.75
	var at := Vector3(0, height * 0.5, 0)
	var pos: Vector3 = {"front": Vector3(0, height * 0.6, -d), "side": Vector3(-d, height * 0.6, 0),
		"three": Vector3(-d * 0.65, height * 0.7, -d * 0.75), "back": Vector3(0, height * 0.6, d)}[view]
	cam.look_at_from_position(pos, at, Vector3.UP)
	var label := Label.new()
	label.add_theme_font_size_override("font_size", 20)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 5)
	label.position = Vector2(8, 6)
	add_child(label)
	var images: Array[Image] = []
	for f: String in frames:
		var parts := f.split("@")
		var t := float(parts[1]) if parts.size() > 1 else 0.0
		rig.show_pose(parts[0], t)
		label.text = "%s %s @ %.2f s" % [kind, parts[0], t]
		for k in 3:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		if OS.get_environment("POSE_DEBUG") != "":
			var sk := rig.skeleton
			var hand := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("hand_R"))
			var w: Node3D = rig.held.get("R")
			var tip := w.global_transform * Vector3(0, 0, -0.85) if w else Vector3.ZERO
			print("POSE %s hand %s tip-hand %s" % [f, hand.origin.snapped(Vector3.ONE * 0.01), (tip - hand.origin).snapped(Vector3.ONE * 0.01)])
		images.append(get_viewport().get_texture().get_image())
	var cols := mini(frames.size(), 4)
	var rows := ceili(frames.size() / 4.0)
	var w := images[0].get_width()
	var h := images[0].get_height()
	var sheet := Image.create(w * cols, h * rows, false, images[0].get_format())
	for j in images.size():
		sheet.blit_rect(images[j], Rect2i(0, 0, w, h), Vector2i((j % 4) * w, (j / 4) * h))
	sheet.save_png(out)
	print("SHEET OK ", out)
	get_tree().quit()
