# Builds the modular kit review board (kit/board.tscn, root kit_board.gd) from the kit recipe,
# the piece records and the material records:
#
#   godot --headless --path art/calibration -s tools/build_kit_board.gd -- --import-settings
#   godot --headless --path art/calibration --import
#   godot --headless --path art/calibration -s tools/build_kit_board.gd
#
# The first step writes import settings: each piece's GLB as a scene with generated LODs and
# shadow meshes (AD-009's "importer recipe" for LODs), the wear masks as VRAM-compressed
# textures with mipmaps. Every surface gets the weathered-blend shader (TC-SHD-000001) with its
# material's clean and weathered maps, the piece's wear mask and the material's physical scale.
extends SceneTree

const Mat := preload("res://tools/build_board.gd")
const SHADER := "res://shaders/weathered_blend/weathered_blend.gdshader"
const KIT := "res://kit/"

var top: Node3D
var recipe: Dictionary
var materials := {}       # name -> material manifest
var cache := {}
var grime := {}           # color (sRGB), roughness: the grime material's means


func _initialize() -> void:
	recipe = JSON.parse_string(FileAccess.get_file_as_string(KIT + "recipe.json"))
	if "--import-settings" in OS.get_cmdline_user_args():
		_import_settings()
		print("KIT IMPORT SETTINGS OK")
		quit()
		return
	for mname: String in recipe.materials:
		materials[mname] = JSON.parse_string(FileAccess.get_file_as_string("res://materials/%s/manifest.json" % mname))
	_grime_means()
	for piece: String in recipe.pieces:
		if not ResourceLoader.exists(KIT + "%s/%s.glb" % [piece, piece]):
			printerr("KIT BOARD FAIL: %s is not imported; run godot --headless --path art/calibration --import" % piece)
			quit(1)
			return
	_build()
	print("KIT BOARD OK")
	quit()


func _write_import(path: String, values: Dictionary) -> void:
	var cfg := ConfigFile.new()
	if FileAccess.file_exists(path + ".import"):
		cfg.load(path + ".import")
	for key: String in values:
		var parts := key.split("/", true, 1)
		cfg.set_value(parts[0], parts[1], values[key])
	cfg.save(path + ".import")


func _import_settings() -> void:
	var scene_params := {"remap/importer": "scene", "remap/type": "PackedScene",
		"params/meshes/generate_lods": true, "params/meshes/create_shadow_meshes": true,
		"params/meshes/light_baking": 1, "params/meshes/ensure_tangents": true}
	for piece: String in recipe.pieces:
		_write_import(KIT + "%s/%s.glb" % [piece, piece], scene_params)
		_write_import(KIT + "%s/wear_mask.png" % piece, {"remap/importer": "texture", "remap/type": "CompressedTexture2D",
			"params/compress/mode": 2, "params/compress/normal_map": 2, "params/mipmaps/generate": true,
			"params/detect_3d/compress_to": 0})
	_write_import(KIT + "axis_marker.glb", scene_params)
	if not FileAccess.file_exists(KIT + "source/.gdignore"):
		FileAccess.open(KIT + "source/.gdignore", FileAccess.WRITE).store_string("")


func _res(uri: String) -> String:
	return "res://" + uri.trim_prefix("art/calibration/")


func _map(m: Dictionary, cond: String, role: String) -> Texture2D:
	for mp: Dictionary in m.physical.maps:
		if mp.role == role and mp.get("condition", "") == cond:
			return load(_res(mp.uri))
	return null


## Mean clean albedo (in linear light) and roughness of the grime material, from its records.
func _grime_means() -> void:
	var g: Dictionary = recipe.weathering_mask.grime
	var m: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://materials/%s/manifest.json" % g.material))
	var sums := {}
	for mp: Dictionary in m.physical.maps:
		if mp.get("condition", "") != "clean" or not mp.role in ["base_color", "orm"]:
			continue
		var img := Image.new()
		img.load_png_from_buffer(FileAccess.get_file_as_bytes(_res(mp.uri)))
		img.convert(Image.FORMAT_RGBF)
		var srgb: bool = mp.role == "base_color"
		var acc := Vector3.ZERO
		for y in range(0, img.get_height(), 4):
			for x in range(0, img.get_width(), 4):
				var c := img.get_pixel(x, y)
				if srgb:
					c = c.srgb_to_linear()
				acc += Vector3(c.r, c.g, c.b)
		sums[mp.role] = acc / float((img.get_height() / 4) * (img.get_width() / 4))
	var lin: Vector3 = sums.base_color
	grime.color = Color(lin.x, lin.y, lin.z).linear_to_srgb()
	grime.roughness = sums.orm.y
	print("  grime from %s: albedo %s roughness %.3f" % [g.material, grime.color, grime.roughness])


## One shader material per (piece, material, wear); shared by every surface that uses it.
func shader_material(piece: String, mname: String, wear: float) -> ShaderMaterial:
	var key := "%s/%s/%s" % [piece, mname, wear]
	if cache.has(key):
		return cache[key]
	var m: Dictionary = materials[mname]
	var mat := ShaderMaterial.new()
	mat.resource_scene_unique_id = key.replace("/", "_").replace(".", "_")
	mat.shader = load(SHADER)
	for cond in ["clean", "weathered"]:
		mat.set_shader_parameter(cond + "_albedo", _map(m, cond, "base_color"))
		mat.set_shader_parameter(cond + "_orm", _map(m, cond, "orm"))
		mat.set_shader_parameter(cond + "_normal", _map(m, cond, "normal"))
	mat.set_shader_parameter("wear_mask", load(KIT + "%s/wear_mask.png" % piece))
	var tile: float = m.physical.dimensions_m[0]
	mat.set_shader_parameter("uv_scale", Vector2(1.0 / tile, 1.0 / tile))
	mat.set_shader_parameter("wear_amount", wear)
	var g: Dictionary = recipe.weathering_mask.grime
	mat.set_shader_parameter("grime_color", grime.color)
	mat.set_shader_parameter("grime_roughness", grime.roughness)
	mat.set_shader_parameter("grime_weights", Vector2(g.weights.cavity, g.weights.ground))
	mat.set_shader_parameter("grime_strength", g.strength)
	mat.set_shader_parameter("use_ao", Mat.has_ao(m))
	mat.set_shader_parameter("anisotropy_ratio", Mat.ANISOTROPY if Mat.is_anisotropic(m) else 0.0)
	cache[key] = mat
	return mat


func _add(parent: Node, n: Node, name: String) -> Node:
	n.name = name
	parent.add_child(n)
	n.owner = top
	return n


## Instances a piece and overrides each surface with the blend shader for its material.
func piece(parent: Node, name: String, piece_name: String, xf: Transform3D, wear: float) -> Node3D:
	# The board takes the imported meshes (with their LODs and shadow meshes) into its own
	# MeshInstance3D nodes: overrides on nodes inside an instanced GLB are not saved by pack().
	var src_scene: Node3D = load(KIT + "%s/%s.glb" % [piece_name, piece_name]).instantiate()
	var holder: Node3D = _add(parent, Node3D.new(), name)
	holder.transform = xf
	for src_mi in src_scene.find_children("*", "MeshInstance3D", true, false):
		var mi := MeshInstance3D.new()
		mi.mesh = (src_mi as MeshInstance3D).mesh
		mi.transform = src_scene.global_transform.affine_inverse() * (src_mi as MeshInstance3D).global_transform if src_mi.is_inside_tree() else (src_mi as MeshInstance3D).transform
		_add(holder, mi, src_mi.name)
		for s in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s)
			var mname := src.resource_name if src else ""
			if materials.has(mname):
				mi.set_surface_override_material(s, shader_material(piece_name, mname, wear))
	src_scene.free()
	return holder


func _at(pos: Vector3, yaw_deg := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), pos)


func vignette(name: String, ox: float, wear: float) -> void:
	var g: Node3D = _add(top.get_node("Vignettes"), Node3D.new(), name)
	for i in 3:
		for j in 2:
			piece(g, "Floor_%d_%d" % [i, j], "floor_2m", _at(Vector3(ox + 2 * i, 0, 2 * j)), wear)
	piece(g, "WallL", "wall_2m", _at(Vector3(ox, 0, -0.125)), wear)
	piece(g, "Doorway", "doorway_2m", _at(Vector3(ox + 2, 0, -0.125)), wear)
	piece(g, "WallR", "wall_2m", _at(Vector3(ox + 4, 0, -0.125)), wear)
	piece(g, "Crate1", "crate_0_6m", _at(Vector3(ox + 0.9, 0, 0.8)), wear)
	piece(g, "Crate2", "crate_0_6m", _at(Vector3(ox + 1.6, 0, 1.0), 12.0), wear)
	piece(g, "Crate3", "crate_0_6m", _at(Vector3(ox + 0.95, 0.6, 0.85), 25.0), wear)
	piece(g, "PipeWall", "pipe_2m", _at(Vector3(ox + 4.0, 2.4, 0.12)), wear)
	piece(g, "PipeFloor", "pipe_2m", _at(Vector3(ox + 3.3, 0.11, 2.9), 30.0), wear)


func _cam(name: String, from: Vector3, to: Vector3, fov := 40.0, ortho := 0.0, wire := false) -> void:
	var c := Camera3D.new()
	c.transform = Transform3D(Basis(), from).looking_at(to, Vector3.UP)
	c.fov = fov
	c.near = 0.05
	c.far = 200.0
	if ortho > 0.0:
		c.projection = Camera3D.PROJECTION_ORTHOGONAL
		c.size = ortho
	if wire:
		c.set_meta("wireframe", true)
	_add(top.get_node("Cameras"), c, name)


func _build() -> void:
	top = Node3D.new()
	top.name = "KitBoard"
	top.set_script(load("res://kit_board.gd"))
	_add(top, Node3D.new(), "Lighting")
	var ground := PlaneMesh.new()
	ground.resource_scene_unique_id = "ground"
	ground.size = Vector2(60, 40)
	var gm := StandardMaterial3D.new()
	gm.resource_scene_unique_id = "ground_mat"
	gm.albedo_color = Color(0.18, 0.18, 0.18).linear_to_srgb()
	gm.roughness = 1.0
	var gi := MeshInstance3D.new()
	gi.mesh = ground
	gi.material_override = gm
	gi.position = Vector3(0, -0.105, 0)
	_add(top, gi, "Ground")
	_add(top, Node3D.new(), "Vignettes")
	vignette("Clean", -7.0, 0.0)
	vignette("Weathered", 1.0, 1.0)
	# exploded modular fit: the same pieces with 0.3 m gaps, so each joint and pivot shows
	var ex: Node3D = _add(top, Node3D.new(), "Exploded")
	var ez := -9.0
	for i in 3:
		piece(ex, "Floor_%d" % i, "floor_2m", _at(Vector3(-4.0 + i * 2.3, 0, ez + 0.6)), 1.0)
	piece(ex, "WallL", "wall_2m", _at(Vector3(-4.0, 0, ez)), 1.0)
	piece(ex, "Doorway", "doorway_2m", _at(Vector3(-1.7, 0, ez)), 1.0)
	piece(ex, "WallR", "wall_2m", _at(Vector3(0.6, 0, ez)), 1.0)
	piece(ex, "Crate", "crate_0_6m", _at(Vector3(3.4, 0, ez + 1.2)), 1.0)
	piece(ex, "Pipe", "pipe_2m", _at(Vector3(3.0, 0.11, ez + 2.4)), 1.0)
	var marker: Node3D = load(KIT + "axis_marker.glb").instantiate()
	marker.position = Vector3(5.0, 0.0, ez + 1.0)
	_add(ex, marker, "AxisMarker")

	_add(top, Node3D.new(), "Cameras")
	_cam("CleanHero", Vector3(-7.0 + 4.6, 1.7, 7.0), Vector3(-7.0 + 2.6, 1.0, 1.0), 45.0)
	_cam("WeatheredHero", Vector3(1.0 + 4.6, 1.7, 7.0), Vector3(1.0 + 2.6, 1.0, 1.0), 45.0)
	_cam("MacroWear", Vector3(1.0 + 2.3, 1.0, 2.6), Vector3(1.0 + 1.1, 0.35, 0.4), 35.0)
	_cam("Front", Vector3(4.0, 1.5, 25.0), Vector3(4.0, 1.5, 0.0), 40.0, 7.5)
	_cam("Side", Vector3(30.0, 1.5, 2.0), Vector3(0.0, 1.5, 2.0), 40.0, 5.5)
	_cam("Back", Vector3(4.0, 1.5, -6.0), Vector3(4.0, 1.5, 0.0), 40.0, 7.5)
	_cam("Exploded", Vector3(0.5, 4.5, ez + 9.0), Vector3(0.5, 0.8, ez + 0.5), 50.0)
	for d in [["Near", 4.0], ["Mid", 12.0], ["Far", 40.0]]:
		var dist: float = d[1]
		_cam("Silhouette" + d[0], Vector3(4.0, 1.6, 1.5 + dist), Vector3(4.0, 1.2, 1.5), 40.0)
	_cam("Wireframe", Vector3(1.0 + 4.6, 1.7, 7.0), Vector3(1.0 + 2.6, 1.0, 1.0), 45.0, 0.0, true)

	var ps := PackedScene.new()
	var err := ps.pack(top)
	assert(err == OK, "pack kit board: %s" % err)
	err = ResourceSaver.save(ps, KIT + "board.tscn")
	assert(err == OK, "save kit board: %s" % err)
	top.free()
	print("  %sboard.tscn" % KIT)
