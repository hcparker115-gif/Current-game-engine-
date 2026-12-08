# Checks the material review boards against their manifests, headless:
#
#   godot --headless --path art/calibration -s tools/validate_board.gd
#
# For each material: the map files match the manifest's hashes; the runtime maps are imported
# VRAM-compressed with mipmaps (the normal map as a normal map) and the masters the runtime does
# not read are kept, not imported; each board material uses the right condition's maps, at the
# physical texture scale (1 m of tile on 1 m of panel and of sphere); anisotropy is on, with the
# sign that stretches highlights across the grain, except in the A/B column; the board has its
# presets and cameras. It records each runtime texture's resident size (format and bytes with
# mipmaps, not the PNG's size) and writes materials/<slug>/godot_report.json; then
# art/tools/record_board_tests.py copies the result into the manifest's "godot-import" test
# (Godot's JSON would turn the record's integers into floats, so Godot never writes a manifest).
# An approved material is checked but none of its files are written. Prints
# "BOARD VALIDATE OK N checks".
extends SceneTree

const Builder := preload("res://tools/build_board.gd")

var failures := 0
var checks := 0
var report := {}


func _ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("  FAIL: " + what)
	report.checks.append({"check": what, "pass": cond})


func _initialize() -> void:
	var total_fail := 0
	var total := 0
	for slug: String in Builder.MATERIALS:
		failures = 0
		checks = 0
		report = {"material": slug, "godot": Engine.get_version_info().string, "checks": [], "textures": {}}
		_validate(slug)
		var dir := "res://materials/%s/" % slug
		var m: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "manifest.json"))
		if m.get("status") == "approved":
			# an approved material's files are never rewritten: it is checked, and a failure fails
			# the run, but its report and record stay as they were approved
			print("  %s is approved: checked (%d checks, %d failed), files left unchanged" % [slug, checks, failures])
		else:
			var f := FileAccess.open(dir + "godot_report.json", FileAccess.WRITE)
			f.store_string(JSON.stringify(report, "  ", false) + "\n")
			f.close()
		total_fail += failures
		total += checks
	if total_fail:
		print("BOARD VALIDATE FAIL: %d of %d checks" % [total_fail, total])
		quit(1)
	else:
		print("BOARD VALIDATE OK %d checks" % total)
		quit(0)


func _res(uri: String) -> String:
	return "res://" + uri.trim_prefix("art/calibration/")


func _validate(slug: String) -> void:
	var dir := "res://materials/%s/" % slug
	var m: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "manifest.json"))
	var tile: float = m.physical.dimensions_m[0]
	var by_cond := {}
	for mp: Dictionary in m.physical.maps:
		var path := _res(mp.uri)
		_ok(FileAccess.get_sha256(path) == mp.sha256, "%s: %s matches its manifest hash" % [slug, path])
		by_cond[mp.get("condition", "") + "/" + mp.role] = path
		var cfg := ConfigFile.new()
		_ok(cfg.load(path + ".import") == OK, "%s: %s has import settings" % [slug, path])
		var runtime: bool = mp.role in Builder.RUNTIME_ROLES
		if runtime:
			_ok(cfg.get_value("remap", "importer", "") == "texture"
				and int(cfg.get_value("params", "compress/mode", -1)) == 2
				and bool(cfg.get_value("params", "mipmaps/generate", false)),
				"%s: %s is imported VRAM-compressed with mipmaps" % [slug, path])
			_ok((int(cfg.get_value("params", "compress/normal_map", -1)) == 1) == (mp.role == "normal"),
				"%s: %s is imported %s" % [slug, path, "as a normal map" if mp.role == "normal" else "as colour or data, not a normal map"])
			if mp.role == "orm":
				var want_src: String = by_normal_src(m, mp) if not Builder.is_anisotropic(m) else ""
				_ok(int(cfg.get_value("params", "roughness/mode", 0)) == (2 if want_src != "" else 0)
					and String(cfg.get_value("params", "roughness/src_normal", "")) == want_src,
					"%s: %s %s" % [slug, path, "limits roughness from its normal map (specular anti-aliasing)" if want_src != "" else "has no roughness limiter (as approved)"])
			var tex: Texture2D = load(path)
			_ok(tex != null, "%s: %s loads" % [slug, path])
			if tex:
				var img := tex.get_image()
				report.textures[path] = {"size": [tex.get_width(), tex.get_height()],
					"format": img.get_format() if img else -1, "mipmaps": img.has_mipmaps() if img else false,
					"resident_bytes": img.get_data_size() if img else -1, "png_bytes": FileAccess.get_file_as_bytes(path).size()}
				_ok(img != null and img.is_compressed() and img.has_mipmaps(), "%s: %s is compressed in memory, with mipmaps" % [slug, path])
		else:
			_ok(cfg.get_value("remap", "importer", "") == "keep", "%s: %s (master, not read at runtime) is kept, not imported" % [slug, path])

	var board_path := dir + "board.tscn"
	_ok(ResourceLoader.exists(board_path), "%s: board.tscn exists" % slug)
	if not ResourceLoader.exists(board_path):
		return
	var board: Node3D = load(board_path).instantiate()
	root.add_child(board)
	_ok(board.PRESETS == ["neutral_daylight", "grazing", "studio", "outdoor"], "%s: board presets" % slug)
	_ok(board.cameras().size() == 5, "%s: board has 5 cameras" % slug)
	for p: String in board.PRESETS:
		var node: Node3D = board.apply_preset(p)
		var we: WorldEnvironment = node.get_node("WorldEnvironment")
		_ok(not we.camera_attributes.auto_exposure_enabled, "%s: %s has fixed exposure" % [slug, p])
		if p == "grazing":
			var sun: DirectionalLight3D = node.get_node("Sun")
			_ok(absf(rad_to_deg(asin(sun.transform.basis.z.y)) - board.GRAZING_ELEVATION_DEG) < 0.01,
				"%s: grazing sun is %.1f degrees up" % [slug, board.GRAZING_ELEVATION_DEG])
	var cols: Array = Builder.columns_for(m)
	_ok(board.get_node("Columns").get_child_count() == cols.size(), "%s: board has %d columns (%s)" % [slug, cols.size(),
		"clean, clean without anisotropy, weathered" if Builder.is_anisotropic(m) else "clean, weathered"])
	var ao: bool = Builder.has_ao(m)
	for spec: Array in cols:
		var col_name: String = spec[0]
		var col := board.get_node("Columns/" + col_name)
		var cond: String = spec[1]
		var aniso: bool = spec[2]
		var panel: MeshInstance3D = col.get_node("Panel")
		var sphere: MeshInstance3D = col.get_node("Sphere")
		var psize: Vector2 = (panel.mesh as PlaneMesh).size
		var r: float = (sphere.mesh as SphereMesh).radius
		var expect := {panel: Vector2(psize.x / tile, psize.y / tile), sphere: Vector2(TAU * r / tile, PI * r / tile)}
		for mi: MeshInstance3D in expect:
			var mat := mi.material_override as ORMMaterial3D
			var where := "%s: %s/%s" % [slug, col_name, mi.name]
			_ok(mat != null, where + " has an ORM material")
			if mat == null:
				continue
			_ok(mat.albedo_texture and mat.albedo_texture.resource_path == by_cond.get(cond + "/base_color"), where + " uses the %s base colour" % cond)
			_ok(mat.orm_texture and mat.orm_texture.resource_path == by_cond.get(cond + "/orm"), where + " uses the %s ORM" % cond)
			_ok(mat.normal_enabled and mat.normal_texture and mat.normal_texture.resource_path == by_cond.get(cond + "/normal"), where + " uses the %s normal map" % cond)
			var uv := Vector2(mat.uv1_scale.x, mat.uv1_scale.y)
			_ok(uv.distance_to(expect[mi]) < 1e-4, where + " texture scale %s is physical (%s)" % [uv, expect[mi]])
			_ok(mat.anisotropy_enabled == aniso and (not aniso or mat.anisotropy < 0.0),
				where + (" anisotropy on, negative (across the grain)" if aniso else " anisotropy off"))
			_ok(mat.ao_enabled == ao, where + (" AO on (cavity AO in ORM red)" if ao else " AO off (no AO derived)"))
			_ok(mat.texture_filter == BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC, where + " filters anisotropically")
	board.queue_free()


func by_normal_src(m: Dictionary, orm: Dictionary) -> String:
	for mp: Dictionary in m.physical.maps:
		if mp.role == "normal" and mp.get("condition", "") == orm.get("condition", ""):
			return _res(mp.uri)
	return ""
