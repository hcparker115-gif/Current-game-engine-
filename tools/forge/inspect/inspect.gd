# SPDX-License-Identifier: MIT
## Current Creature Forge inspector. Loads a forged .glb the way the game will (GLTFDocument at
## runtime), checks what Godot actually got against the forge report, and renders a contact sheet.
##
##   godot --path tools/forge/inspect -s inspect.gd -- CREATURE.glb CREATURE.report.json OUT_DIR
##
## Writes OUT_DIR/sheet.png, one PNG per view, and OUT_DIR/inspect.json; exits 1 if a check fails.
extends SceneTree

const DIGITS := {"thumb": 2, "index": 3, "middle": 3, "ring": 3, "pinky": 3}

var out := ""
var checks: Array = []
var label: Label


func _check(name: String, passed: bool, measured) -> void:
	checks.append({"name": name, "passed": passed, "measured": measured})
	print("  [%s] %s: %s" % ["PASS" if passed else "FAIL", name, str(measured)])


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var glb := args[0]
	var rep: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[1]))
	out = args[2]
	DirAccess.make_dir_recursive_absolute(out)
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_file(glb, st) != OK:
		push_error("could not load " + glb)
		quit(1)
		return
	var creature: Node3D = doc.generate_scene(st)
	root.add_child(creature)
	var skel: Skeleton3D = creature.find_children("*", "Skeleton3D", true, false)[0]
	var mi: MeshInstance3D = creature.find_children("*", "MeshInstance3D", true, false)[0]
	var ap: AnimationPlayer = creature.find_children("*", "AnimationPlayer", true, false)[0]
	print("inspect %s (Godot %s)" % [glb.get_file(), Engine.get_version_info().string])

	# skeleton: every bone and parent exactly as the definition asked for
	var got := {}
	for b in skel.get_bone_count():
		var p := skel.get_bone_parent(b)
		got[skel.get_bone_name(b)] = skel.get_bone_name(p) if p >= 0 else ""
	var wrong: Array = []
	for pair in rep.bones:
		if got.get(pair[0], "<missing>") != pair[1]:
			wrong.append("%s (parent %s, expected %s)" % [pair[0], got.get(pair[0], "<missing>"), pair[1]])
	_check("bones and parents match the definition", wrong.is_empty() and got.size() == rep.bones.size(),
		{"bones": got.size(), "expected": rep.bones.size(), "wrong": wrong})
	# hands: five digits, thumb two joints, fingers three
	var digits := {}
	for n: String in got:
		for d: String in DIGITS:
			if n.begins_with(d + "_"):
				var key := d + n.substr(n.length() - 2)
				digits[key] = digits.get(key, 0) + 1
	var bad_digits: Array = []
	for side in ["_L", "_R"]:
		for d: String in DIGITS:
			if digits.get(d + side, 0) != DIGITS[d]:
				bad_digits.append("%s%s has %d" % [d, side, digits.get(d + side, 0)])
	if int(rep.get("hands", 0)) > 0:
		_check("five digits per hand (thumb 2 joints, fingers 3)", bad_digits.is_empty(), digits if bad_digits.is_empty() else bad_digits)

	# mesh: influences, normalisation, triangles
	var tris := 0
	var max_inf := 0
	var unnorm := 0
	var unweighted := 0
	var surfaces: Array = []
	for s in mi.mesh.get_surface_count():
		var a := mi.mesh.surface_get_arrays(s)
		surfaces.append(str(mi.mesh.surface_get_material(s).resource_name) if mi.mesh.surface_get_material(s) else "?")
		tris += (a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		var verts: int = (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var w: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
		var per := w.size() / verts
		for v in verts:
			var n := 0
			var sum := 0.0
			for k in per:
				if w[v * per + k] > 0.001:
					n += 1
				sum += w[v * per + k]
			max_inf = maxi(max_inf, n)
			if n == 0:
				unweighted += 1
			elif absf(sum - 1.0) > 0.01:
				unnorm += 1
	_check("at most 4 bone influences per vertex", max_inf <= 4, max_inf)
	_check("every vertex weighted and normalised", unweighted == 0 and unnorm == 0, {"unweighted": unweighted, "unnormalised": unnorm})
	_check("triangle count matches the forge", tris == int(rep.tris), {"godot": tris, "forge": rep.tris})
	_check("surfaces include the core material", "core" in surfaces, surfaces)
	var clips: Array = Array(ap.get_animation_list())
	var missing: Array = []
	for c: String in rep.clips:
		if not clips.has(c):
			missing.append(c)
	_check("all clips imported", missing.is_empty(), clips)

	# views
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("15121c")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.5, 0.5, 0.6)
	env.environment.glow_enabled = true
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 35, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-15, 200, 0)
	rim.light_energy = 0.9
	rim.light_color = Color("8fb8ff")
	root.add_child(rim)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(8, 8)
	ground.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color("2a2733")
	ground.material_override = fm
	root.add_child(ground)
	var cam := Camera3D.new()
	cam.fov = 38
	root.add_child(cam)
	cam.current = true
	var ui := CanvasLayer.new()
	root.add_child(ui)
	label = Label.new()
	label.position = Vector2(12, 8)
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)
	ui.add_child(label)
	_views.call_deferred(creature, ap, mi, cam, rep)


func _views(creature: Node3D, ap: AnimationPlayer, mi: MeshInstance3D, cam: Camera3D, rep: Dictionary) -> void:
	# [file, caption, camera position, look-at, clip, time in seconds]
	var shots := [
		["front", "idle: front", Vector3(0, 1.0, 3.6), Vector3(0, 0.92, 0), "idle", 0.0],
		["side", "idle: side (facing right)", Vector3(3.6, 1.0, 0), Vector3(0, 0.92, 0), "idle", 0.0],
		["back", "idle: back", Vector3(0, 1.0, -3.6), Vector3(0, 0.92, 0), "idle", 0.0],
		["three_quarter", "idle: three-quarter", Vector3(2.4, 1.6, 2.6), Vector3(0, 0.9, 0), "idle", 0.0],
		["chest", "close-up: core", Vector3(0.35, 1.45, 1.3), Vector3(0, 1.3, 0), "idle", 0.0],
		["windup_front", "attack: wind-up (front)", Vector3(0, 1.0, 3.6), Vector3(0, 0.8, 0), "attack", 0.55],
		["windup_side", "attack: wind-up (side)", Vector3(3.6, 1.0, 0.4), Vector3(0, 0.8, 0), "attack", 0.55],
		["strike", "attack: strike", Vector3(2.8, 1.1, 2.4), Vector3(0, 0.8, 0), "attack", 0.8],
		["walk_a", "walk: contact", Vector3(3.4, 1.1, 1.2), Vector3(0, 0.9, 0), "walk", 0.0],
		["walk_b", "walk: passing", Vector3(3.4, 1.1, 1.2), Vector3(0, 0.9, 0), "walk", 0.25],
		["death_shards", "defeat: core dark", Vector3(2.4, 1.2, 2.8), Vector3(0, 0.6, 0), "death", 0.62],
		["death_end", "defeat: end pose", Vector3(2.4, 1.2, 2.8), Vector3(0, 0.4, 0), "death", 1.7],
	]
	var core_mat: StandardMaterial3D = null
	for s in mi.mesh.get_surface_count():
		var m := mi.mesh.surface_get_material(s)
		if m and m.resource_name == "core":
			core_mat = (m as StandardMaterial3D).duplicate()
			mi.set_surface_override_material(s, core_mat)
	var images: Array[Image] = []
	# frame the views to the creature: the shot list is laid out for a 1.85 m biped
	var dims: Array = rep.get("size", [0.8, 1.85, 0.5])
	var k := maxf(float(dims[1]), maxf(float(dims[0]), float(dims[2])) * 0.75) / 1.85
	for s in shots:
		s[2] = s[2] * k
		s[3] = s[3] * k
	for s in shots:
		ap.play(s[4])
		ap.seek(float(s[5]), true)
		ap.pause()
		if core_mat:   # the game darkens the core at runtime, first thing in the defeat
			core_mat.emission_energy_multiplier = 0.0 if s[4] == "death" else 1.0
			core_mat.albedo_color = Color(0.08, 0.07, 0.12) if s[4] == "death" else Color.WHITE
		cam.position = s[2]
		cam.look_at(s[3])
		label.text = s[1]
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		img.save_png(out.path_join(s[0] + ".png"))
		images.append(img)
	# contact sheet, 4 x 3
	var w := images[0].get_width()
	var h := images[0].get_height()
	var sheet := Image.create(w * 4, h * 3, false, images[0].get_format())
	for i in images.size():
		sheet.blit_rect(images[i], Rect2i(0, 0, w, h), Vector2i((i % 4) * w, (i / 4) * h))
	sheet.save_png(out.path_join("sheet.png"))
	var f := FileAccess.open(out.path_join("inspect.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"checks": checks, "godot": Engine.get_version_info().string}, " "))
	f.close()
	var failed := checks.filter(func(c): return not c.passed).size()
	print("inspect: %d checks, %d failed; sheet at %s" % [checks.size(), failed, out.path_join("sheet.png")])
	quit(1 if failed else 0)
