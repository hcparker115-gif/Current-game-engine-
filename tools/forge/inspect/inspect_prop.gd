# SPDX-License-Identifier: MIT
## Forge inspector for props (guns, tools): loads the .glb the way the game does, checks that the
## nodes and markers the game drives are there, and renders a contact sheet.
##
##   godot --path tools/forge/inspect -s inspect_prop.gd -- PROP.glb PROP.report.json OUT_DIR
extends SceneTree

var checks: Array = []
var label: Label


func _check(name: String, passed: bool, measured) -> void:
	checks.append({"name": name, "passed": passed, "measured": measured})
	print("  [%s] %s: %s" % ["PASS" if passed else "FAIL", name, str(measured)])


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var rep: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[1]))
	var out := args[2]
	DirAccess.make_dir_recursive_absolute(out)
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_file(args[0], st) != OK:
		push_error("could not load " + args[0])
		quit(1)
		return
	var prop: Node3D = doc.generate_scene(st)
	root.add_child(prop)
	var missing: Array = []
	for n: String in rep.nodes + rep.markers:
		if prop.find_child(n, true, false) == null:
			missing.append(n)
	_check("every node and marker the game drives is present", missing.is_empty(), missing if missing else rep.nodes + rep.markers)
	var tris := 0
	for mi in prop.find_children("*", "MeshInstance3D", true, false):
		for s in (mi as MeshInstance3D).mesh.get_surface_count():
			tris += ((mi as MeshInstance3D).mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	_check("triangle count", true, tris)
	var box := AABB()
	var first := true
	for mi in prop.find_children("*", "MeshInstance3D", true, false):
		var t := Transform3D.IDENTITY          # composed by hand: not in the tree yet during _initialize
		var n: Node = mi
		while n is Node3D:
			t = (n as Node3D).transform * t
			n = n.get_parent()
		var b: AABB = t * (mi as MeshInstance3D).get_aabb()
		box = b if first else box.merge(b)
		first = false
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("1a1a20")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.45, 0.47, 0.55)
	env.environment.glow_enabled = true
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	root.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-35, 50, 0)
	root.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-10, 220, 0)
	rim.light_energy = 0.8
	rim.light_color = Color("9fc8ff")
	root.add_child(rim)
	var cam := Camera3D.new()
	cam.fov = 30
	root.add_child(cam)
	cam.current = true
	var ui := CanvasLayer.new()
	root.add_child(ui)
	label = Label.new()
	label.position = Vector2(12, 8)
	label.add_theme_font_size_override("font_size", 18)
	ui.add_child(label)
	_views.call_deferred(cam, out, box)


func _views(cam: Camera3D, out: String, box: AABB) -> void:
	var d := box.get_longest_axis_size() * 1.4   # frames the whole prop at fov 30
	var c := box.get_center()
	var shots := [["right", "right side", c + Vector3(d, 0, 0)], ["left", "left side", c + Vector3(-d, 0, 0)],
		["front_q", "front three-quarter", c + Vector3(d * 0.6, d * 0.25, -d * 0.75)],
		["rear_q", "rear three-quarter", c + Vector3(-d * 0.55, d * 0.3, d * 0.75)],
		["muzzle", "muzzle", c + Vector3(0, 0, -d)], ["top", "top", c + Vector3(0, d, 0.001)]]
	var images: Array[Image] = []
	for s in shots:
		cam.position = s[2]
		cam.look_at(c, Vector3.UP if absf((c - s[2]).normalized().y) < 0.95 else Vector3.FORWARD)
		label.text = s[1]
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		img.save_png(out.path_join(s[0] + ".png"))
		images.append(img)
	var w := images[0].get_width()
	var h := images[0].get_height()
	var sheet := Image.create(w * 3, h * 2, false, images[0].get_format())
	for i in images.size():
		sheet.blit_rect(images[i], Rect2i(0, 0, w, h), Vector2i((i % 3) * w, (i / 3) * h))
	sheet.save_png(out.path_join("sheet.png"))
	var failed := checks.filter(func(k): return not k.passed).size()
	print("inspect: %d checks, %d failed" % [checks.size(), failed])
	quit(1 if failed else 0)
