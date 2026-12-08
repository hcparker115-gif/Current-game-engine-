# Builds the material review boards (AD-008) from each material's manifest.json:
#   materials/<slug>/board.tscn   board.gd root: clean, clean without anisotropy, weathered
#
#   godot --headless --path art/calibration -s tools/build_board.gd -- --import-settings
#   godot --headless --path art/calibration --import
#   godot --headless --path art/calibration -s tools/build_board.gd
#
# The first step writes each map's .import settings: the runtime maps (base colour, normal,
# ORM) are VRAM-compressed with mipmaps, the normal map as a normal map (two-channel, Z
# rebuilt); the masters the runtime does not read (roughness, metallic, height) and the
# normal-convention swatch are kept as files and not imported. The material's Blender source
# folder has a .gdignore, so Godot never tries to import the .blend.
#
# The board itself is a recipe like the calibration scene: every size is here, and the
# texture scales are physical (the 1 m tile covers 1 m on the panel and on the sphere).
extends SceneTree

const MATERIALS := ["brushed_steel", "limestone", "oak", "woven_canvas", "dry_soil"]
const RUNTIME_ROLES := ["base_color", "normal", "orm"]
const COLUMN_X := [-2.2, 0.0, 2.2]  # brushed metal: clean, clean without anisotropy (A/B), weathered
const COLUMN_X_2 := [-1.1, 1.1]     # isotropic materials: clean, weathered
const PANEL := 2.0                  # m: the 1 m tile repeats 2 x 2
const PANEL_Z := 0.2
const SPHERE_R := 0.25
const SPHERE_Z := -1.3
# Brushed metal stretches highlights ACROSS the grain. The grain runs along U (the mesh tangent);
# Godot's positive anisotropy stretches along the tangent, so the value is negative. board.gd
# measures the highlight shape on the spheres and capture --check fails if this is wrong.
const ANISOTROPY := -0.6

var top: Node3D
var dir := ""


func _initialize() -> void:
	var settings_only := "--import-settings" in OS.get_cmdline_user_args()
	for slug: String in MATERIALS:
		dir = "res://materials/%s/" % slug
		var m: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "manifest.json"))
		_import_settings(m)
		if settings_only:
			continue
		if m.get("status") == "approved" and FileAccess.file_exists(dir + "board.tscn") and not "--force" in OS.get_cmdline_user_args():
			print("  %sboard.tscn kept (approved material; --force rebuilds it)" % dir)
			continue
		if not _imported(m):
			printerr("BOARD FAIL: %s maps are not imported; run godot --headless --path art/calibration --import" % slug)
			quit(1)
			return
		_build(slug, m)
	print("BOARD OK" if not settings_only else "IMPORT SETTINGS OK")
	quit()


func _res(uri: String) -> String:
	return "res://" + uri.trim_prefix("art/calibration/")


func _import_settings(m: Dictionary) -> void:
	var files := []
	# Specular anti-aliasing (stock Godot import): the ORM's roughness mips absorb the normal
	# map's variance, so fine relief seen from far or at grazing angles turns into roughness
	# instead of shimmering or moire. Format 0.2 materials only: the approved steel 0.1.0 keeps
	# the import it was approved with.
	var limiter := not is_anisotropic(m)
	var normal_for := {}
	for mp: Dictionary in m.physical.maps:
		if mp.role == "normal":
			normal_for[mp.get("condition", "")] = _res(mp.uri)
	for mp: Dictionary in m.physical.maps:
		files.append([_res(mp.uri), mp.role in RUNTIME_ROLES, mp.role == "normal",
			normal_for.get(mp.get("condition", ""), "") if limiter and mp.role == "orm" else ""])
	files.append([dir + "maps/normal_swatch.png", false, false, ""])
	for f in files:
		var path: String = f[0] + ".import"
		var cfg := ConfigFile.new()
		if FileAccess.file_exists(path):
			cfg.load(path)
		if f[1]:
			cfg.set_value("remap", "importer", "texture")
			cfg.set_value("remap", "type", "CompressedTexture2D")
			cfg.set_value("params", "compress/mode", 2)           # VRAM compressed (BPTC/S3TC, ASTC/ETC2)
			cfg.set_value("params", "compress/high_quality", false)
			cfg.set_value("params", "compress/normal_map", 1 if f[2] else 2)
			cfg.set_value("params", "mipmaps/generate", true)
			cfg.set_value("params", "roughness/mode", 2 if f[3] != "" else 0)    # 2: roughness in green
			cfg.set_value("params", "roughness/src_normal", f[3])
			cfg.set_value("params", "detect_3d/compress_to", 0)
		else:
			for section in cfg.get_sections():
				cfg.erase_section(section)
			cfg.set_value("remap", "importer", "keep")
		cfg.save(path)
	var ignore := dir + "source/.gdignore"
	if not FileAccess.file_exists(ignore):
		FileAccess.open(ignore, FileAccess.WRITE).store_string("")


func _imported(m: Dictionary) -> bool:
	for mp: Dictionary in m.physical.maps:
		if mp.role in RUNTIME_ROLES and not ResourceLoader.exists(_res(mp.uri)):
			return false
	return true


func _map(m: Dictionary, cond: String, role: String) -> Texture2D:
	for mp: Dictionary in m.physical.maps:
		if mp.role == role and mp.get("condition", "") == cond:
			return load(_res(mp.uri))
	return null


# brushed metal gets anisotropy and its A/B column; the recipe's kind says which (format 0.1
# recipes have no kind and are brushed metal). AO is on when the recipe derives one.
static func recipe_of(m: Dictionary) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://" + String(m.source.recipe_uri).trim_prefix("art/calibration/")))


static func is_anisotropic(m: Dictionary) -> bool:
	return recipe_of(m).get("kind", "brushed_metal") == "brushed_metal"


static func has_ao(m: Dictionary) -> bool:
	return recipe_of(m).get("ao") != null


static func columns_for(m: Dictionary) -> Array:
	if is_anisotropic(m):
		return [["Clean", "clean", true, "clean", COLUMN_X[0]], ["CleanNoAniso", "clean", false, "clean, anisotropy off (A/B)", COLUMN_X[1]],
			["Weathered", "weathered", true, "weathered", COLUMN_X[2]]]
	return [["Clean", "clean", false, "clean", COLUMN_X_2[0]], ["Weathered", "weathered", false, "weathered", COLUMN_X_2[1]]]


func _material(id: String, m: Dictionary, cond: String, aniso: bool, uv: Vector2) -> ORMMaterial3D:
	var mat := ORMMaterial3D.new()
	mat.resource_scene_unique_id = id
	mat.albedo_texture = _map(m, cond, "base_color")
	mat.orm_texture = _map(m, cond, "orm")
	# ORMMaterial3D reads roughness (G) and metallic (B) straight from the ORM texture; it has
	# no scalar multipliers to set
	mat.normal_enabled = true
	mat.normal_texture = _map(m, cond, "normal")
	mat.anisotropy_enabled = aniso
	mat.anisotropy = ANISOTROPY if aniso else 0.0
	if has_ao(m):
		mat.ao_enabled = true          # R of the ORM texture: cavity AO derived from the height map
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.uv1_scale = Vector3(uv.x, uv.y, 1.0)
	return mat


func _plain(id: String, srgb: Color, roughness: float, metallic := 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.resource_scene_unique_id = id
	mat.albedo_color = srgb
	mat.roughness = roughness
	mat.metallic = metallic
	return mat


func _add(parent: Node, n: Node, name: String) -> Node:
	n.name = name
	parent.add_child(n)
	n.owner = top
	return n


func _mesh(parent: Node, name: String, mesh: Mesh, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	return _add(parent, mi, name)


func _cam(name: String, from: Vector3, to: Vector3, fov := 40.0) -> void:
	var c := Camera3D.new()
	c.transform = Transform3D(Basis(), from).looking_at(to, Vector3.UP)
	c.fov = fov
	c.near = 0.02
	_add(top.get_node("Cameras"), c, name)


func _build(slug: String, m: Dictionary) -> void:
	top = Node3D.new()
	top.name = "MaterialBoard"
	top.set_script(load("res://board.gd"))
	_add(top, Node3D.new(), "Lighting")
	var floor_mesh := PlaneMesh.new()
	floor_mesh.resource_scene_unique_id = "floor_mesh"
	floor_mesh.size = Vector2(14, 10)
	_mesh(top, "Floor", floor_mesh, Vector3.ZERO, _plain("floor", Color(0.18, 0.18, 0.18).linear_to_srgb(), 1.0))

	var panel_mesh := PlaneMesh.new()
	panel_mesh.resource_scene_unique_id = "panel_mesh"
	panel_mesh.size = Vector2(PANEL, PANEL)
	var sphere_mesh := SphereMesh.new()
	sphere_mesh.resource_scene_unique_id = "sphere_mesh"
	sphere_mesh.radius = SPHERE_R
	sphere_mesh.height = SPHERE_R * 2.0
	sphere_mesh.radial_segments = 96
	sphere_mesh.rings = 48
	# physical texture scale: the tile is tile_m wide; a SphereMesh's U runs round the equator
	# (2 pi r) and its V from pole to pole (pi r)
	var tile: float = m.physical.dimensions_m[0]
	var panel_uv := Vector2(PANEL / tile, PANEL / tile)
	var sphere_uv := Vector2(TAU * SPHERE_R / tile, PI * SPHERE_R / tile)
	var columns := columns_for(m)
	var boards := _add(top, Node3D.new(), "Columns")
	for i in columns.size():
		var col: Array = columns[i]
		var x: float = col[4]
		var c := _add(boards, Node3D.new(), col[0])
		var id_base: String = String(col[0]).to_snake_case()
		_mesh(c, "Panel", panel_mesh, Vector3(x, 0.002, PANEL_Z), _material(id_base + "_panel", m, col[1], col[2], panel_uv))
		_mesh(c, "Sphere", sphere_mesh, Vector3(x, SPHERE_R, SPHERE_Z), _material(id_base + "_sphere", m, col[1], col[2], sphere_uv))
		var label := Label3D.new()
		label.text = col[3]
		label.pixel_size = 0.0025
		label.font_size = 48
		label.modulate = Color(0.85, 0.85, 0.85)
		label.position = Vector3(x, SPHERE_R * 2.0 + 0.15, SPHERE_Z)
		_add(c, label, "Label")
	var refs := _add(top, Node3D.new(), "References")
	var ball := SphereMesh.new()
	ball.resource_scene_unique_id = "ref_ball"
	ball.radius = 0.15
	ball.height = 0.3
	_mesh(refs, "Gray18", ball, Vector3(3.6, 0.15, SPHERE_Z), _plain("gray_18", Color(0.18, 0.18, 0.18).linear_to_srgb(), 1.0))
	_mesh(refs, "Chrome", ball, Vector3(3.6, 0.15, SPHERE_Z + 0.45), _plain("chrome", Color.WHITE, 0.0, 1.0))

	_add(top, Node3D.new(), "Cameras")
	_cam("Board", Vector3(0, 2.7, 5.6), Vector3(0, 0.0, -0.4), 45.0)
	_cam("Spheres", Vector3(0, 0.6, 3.4), Vector3(0, 0.3, SPHERE_Z), 45.0)
	_cam("Grazing", Vector3(-1.5, 0.3, 2.4), Vector3(0.5, 0.0, -0.3), 40.0)
	var xc: float = columns[0][4]
	var xw: float = columns[-1][4]
	_cam("MacroClean", Vector3(xc, 0.32, PANEL_Z + 0.35), Vector3(xc, 0.0, PANEL_Z), 25.0)
	_cam("MacroWeathered", Vector3(xw, 0.32, PANEL_Z + 0.35), Vector3(xw, 0.0, PANEL_Z), 25.0)

	var ps := PackedScene.new()
	var err := ps.pack(top)
	assert(err == OK, "pack board: %s" % err)
	err = ResourceSaver.save(ps, dir + "board.tscn")
	assert(err == OK, "save board: %s" % err)
	top.free()
	print("  %sboard.tscn" % dir)
