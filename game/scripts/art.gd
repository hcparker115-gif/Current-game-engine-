# The game's view of its approved art (content/approved/LOCK.json, written by tools/sync_approved.py).
# Every kit piece is drawn with the approved weathered-blend shader (TC-SHD-000001). How worn it looks is
# set here, per use and environment (owner decision, 2026-12-08). The courtyard's values come from the
# grounded-fantasy style overlay.
extends Node

const ROOT := "res://content/approved/"
const PROPOSED := "res://content/proposed/"   # proposed kit pieces (not approved): "proposed/kit/gate_4m"
const SHADER := ROOT + "shaders/weathered_blend/weathered_blend.gdshader"
const ANISOTROPY := -0.6          # brushed metal, across the grain (as the calibration board)
const GRIME_MATERIAL := "materials/dry_soil"

var records := {}                 # dir -> lock entry
var _cache := {}
var _scenes := {}


func _ready() -> void:
	var lock: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ROOT + "LOCK.json"))
	for r: Dictionary in lock.records:
		records[r.dir] = r


func _map(mdir: String, cond: String, role: String) -> Texture2D:
	return load(ROOT + "%s/maps/%s/%s.png" % [mdir, cond, role])


## A material for kit piece `piece` (e.g. "kit/wall_2m") surfaces made of `mname` (e.g. "limestone").
## wear: 0 clean .. 1 fully weathered, scaling the piece's baked mask. grime: dust strength toward the
## dry soil material's mean colour. Cached: every surface with the same inputs shares one material.
func kit_material(piece: String, mname: String, wear: float, grime: float) -> ShaderMaterial:
	var key := "%s|%s|%.2f|%.2f" % [piece, mname, wear, grime]
	if _cache.has(key):
		return _cache[key]
	var mdir := "materials/" + mname
	var m: Dictionary = records[mdir]
	var mat := ShaderMaterial.new()
	mat.shader = load(SHADER)
	for cond in ["clean", "weathered"]:
		mat.set_shader_parameter(cond + "_albedo", _map(mdir, cond, "base_color"))
		mat.set_shader_parameter(cond + "_orm", _map(mdir, cond, "orm"))
		mat.set_shader_parameter(cond + "_normal", _map(mdir, cond, "normal"))
	mat.set_shader_parameter("wear_mask", load(_piece_dir(piece) + "/wear_mask.png"))
	var tile: float = m.physical.dimensions_m[0]
	mat.set_shader_parameter("uv_scale", Vector2(1.0 / tile, 1.0 / tile))
	mat.set_shader_parameter("wear_amount", wear)
	var soil: Dictionary = records[GRIME_MATERIAL].mean_clean
	var lin: Array = soil.albedo_linear
	mat.set_shader_parameter("grime_color", Color(lin[0], lin[1], lin[2]).linear_to_srgb())
	mat.set_shader_parameter("grime_roughness", soil.roughness)
	mat.set_shader_parameter("grime_strength", grime)
	mat.set_shader_parameter("use_ao", m.render.ao)
	mat.set_shader_parameter("anisotropy_ratio", ANISOTROPY if m.render.anisotropic else 0.0)
	_cache[key] = mat
	return mat


## A plain ORM material from an approved material's clean or weathered maps, for surfaces that are not
## kit pieces (ground beyond the walls, weapons until they are forged). uv_scale_m: metres per tile repeat.
func plain_material(mname: String, cond := "clean", tint := Color.WHITE) -> ORMMaterial3D:
	var key := "plain|%s|%s|%s" % [mname, cond, tint]
	if _cache.has(key):
		return _cache[key]
	var mdir := "materials/" + mname
	var m: Dictionary = records[mdir]
	var mat := ORMMaterial3D.new()
	mat.albedo_texture = _map(mdir, cond, "base_color")
	mat.albedo_color = tint
	mat.orm_texture = _map(mdir, cond, "orm")
	mat.normal_enabled = true
	mat.normal_texture = _map(mdir, cond, "normal")
	mat.ao_enabled = m.render.ao
	if m.render.anisotropic:
		mat.anisotropy_enabled = true
		mat.anisotropy = ANISOTROPY
	mat.uv1_triplanar = true
	var tile: float = m.physical.dimensions_m[0]
	mat.uv1_scale = Vector3.ONE / tile
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_cache[key] = mat
	return mat


## A kit piece's folder: "kit/wall_2m" is approved content, "proposed/kit/gate_4m" proposed content.
func _piece_dir(piece: String) -> String:
	return PROPOSED + piece.trim_prefix("proposed/") if piece.begins_with("proposed/") else ROOT + piece


## Whether proposed kit piece `piece` ("proposed/kit/gate_4m") is in this build.
func has_piece(piece: String) -> bool:
	return ResourceLoader.exists(_piece_dir(piece) + "/%s.glb" % piece.get_file())


## An instance of an approved kit piece with every surface on the weathered blend.
## Surfaces are matched by the material name the glTF carries (limestone, oak, brushed_steel).
func kit_piece(piece: String, wear: float, grime: float) -> Node3D:
	if not _scenes.has(piece):
		_scenes[piece] = load(_piece_dir(piece) + "/%s.glb" % piece.get_file())
	var inst: Node3D = _scenes[piece].instantiate()
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			var src := mesh.surface_get_material(s)
			if src:
				(mi as MeshInstance3D).set_surface_override_material(s, kit_material(piece, src.resource_name, wear, grime))
	return inst


## A forged prop (weapon, shield) with each surface on the approved material it is named after
## ("brushed_steel", "oak", "limestone", ...), mapped triplanar in the prop's own space so the maps
## stay put as it swings. cond: "clean" or "weathered"; tint multiplies the albedo (rust, soot).
## `tint` is one Color for every slot, or a Dictionary of slot name -> Color (others stay white).
## A slot named "<material>__<variant>" (woven_canvas__cape) gets the approved <material>, so one
## model can wear an approved material in several tints.
func forged_prop(path: String, cond := "clean", tint: Variant = Color.WHITE) -> Node3D:
	if not _scenes.has(path):
		_scenes[path] = load(path)
	var inst: Node3D = _scenes[path].instantiate()
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			var src := mesh.surface_get_material(s)
			if not src:
				continue
			var mname := src.resource_name.get_slice("__", 0)
			if records.has("materials/" + mname):
				var tc: Color = tint.get(src.resource_name, Color.WHITE) if tint is Dictionary else tint
				(mi as MeshInstance3D).set_surface_override_material(s, plain_material(mname, cond, tc))
	return inst
