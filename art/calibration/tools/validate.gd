# Checks the AD-001 calibration environment without rendering (runs headless):
#
#   godot --headless --path art/calibration -s tools/validate.gd
#
# - The recipe reproduces the committed files: tools/build_scene.gd is run into user:// and
#   its scene, presets and grid texture compared with the ones here. Godot 4.6+ gives every
#   saved node a random unique_id and external resources a random id suffix; those are the
#   only differences ignored.
# - The scene measures what it claims: 1 m grid, 2 m ruler in 10 cm bands, a 1.80 m
#   mannequin, 1 m primitives, the reference albedos, the 24 chart colours, the cameras.
# - Every preset uses the same fixed exposure and tone mapping, with the optional effects off.
#
# Prints "CALIBRATION OK <n> checks" or each failure and "CALIBRATION FAIL".
# Rendering checks (neutral chart rows, gray card) are in tools/capture.gd --check.
extends SceneTree

const Builder := preload("res://tools/build_scene.gd")

var checks := 0
var failures: PackedStringArray = []


func _initialize() -> void:
	_run.call_deferred()


func _ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond:
		failures.append(what)
		printerr("  FAIL: " + what)


func _near(a: float, b: float, tol: float, what: String) -> void:
	_ok(absf(a - b) <= tol, "%s: %.4f, expected %.4f (±%s)" % [what, a, b, tol])


func _run() -> void:
	_reproducible()
	var scene: Node3D = load("res://calibration.tscn").instantiate()
	root.add_child(scene)
	_manifest()
	_geometry(scene)
	_materials(scene)
	_chart(scene)
	_cameras(scene)
	for p in scene.PRESETS:
		_preset(scene.apply_preset(p), p)
	if failures.is_empty():
		print("CALIBRATION OK %d checks" % checks)
		quit(0)
	else:
		print("CALIBRATION FAIL %d of %d checks" % [failures.size(), checks])
		quit(1)


# --- the recipe reproduces the files ---------------------------------------------------

func _normal(path: String) -> String:
	var t := FileAccess.get_file_as_string(path)
	var re := RegEx.create_from_string(" unique_id=[0-9]+")
	t = re.sub(t, "", true)
	re = RegEx.create_from_string("\"([0-9]+)_[a-z0-9]{5}\"")
	return re.sub(t, "\"$1_x\"", true)


func _reproducible() -> void:
	var out := "user://validate_rebuild/"
	var pid := OS.create_process(OS.get_executable_path(),
		["--headless", "--path", ProjectSettings.globalize_path("res://"), "-s", "res://tools/build_scene.gd", "--", "--out=" + out])
	while OS.is_process_running(pid):
		OS.delay_msec(50)
	_ok(OS.get_process_exit_code(pid) == 0, "the builder runs (exit %d)" % OS.get_process_exit_code(pid))
	_ok(FileAccess.get_sha256("res://textures/grid_5m.png") == FileAccess.get_sha256(out + "textures/grid_5m.png"),
		"textures/grid_5m.png matches a fresh build")
	var v := Engine.get_version_info()
	var here := "%d.%d" % [v.major, v.minor]
	var built := FileAccess.get_file_as_string("res://tools/BUILT_WITH").strip_edges()
	if built != here:
		print("  skipped: the scene files were written by Godot %s, this is %s, and the layout differs; byte comparison runs on %s" % [built, here, built])
		return
	for f in ["calibration.tscn", "presets/neutral_daylight.tscn", "presets/studio.tscn", "presets/low_light.tscn", "presets/outdoor.tscn"]:
		_ok(FileAccess.file_exists(out + f) and _normal("res://" + f) == _normal(out + f),
			"%s matches a fresh build (rebuild with tools/build_scene.gd, do not edit by hand)" % f)


func _manifest() -> void:
	var m = JSON.parse_string(FileAccess.get_file_as_string("res://manifest.json"))
	_ok(m is Dictionary, "manifest.json parses")
	if not m is Dictionary:
		return
	_ok(m.source.sha256 == FileAccess.get_sha256("res://calibration.tscn"), "manifest source hash is the committed scene's")
	_ok(m.source.recipe_sha256 == FileAccess.get_sha256("res://tools/build_scene.gd"), "manifest recipe hash is the builder's")
	for map: Dictionary in m.physical.maps:
		_ok(map.sha256 == FileAccess.get_sha256("res://" + String(map.uri).trim_prefix("art/calibration/")), "manifest hash of " + map.uri)
	_ok(m.status != "approved" or m.approval != null, "an approved manifest names its approval")


# --- geometry -------------------------------------------------------------------------

func _bounds(n: Node) -> AABB:
	var box := AABB()
	var first := true
	for v in n.find_children("*", "VisualInstance3D", true, false) + ([n] if n is VisualInstance3D else []):
		if v is Label3D:
			continue
		var b: AABB = v.global_transform * v.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _geometry(s: Node3D) -> void:
	var grid: Texture2D = load(Builder.GRID_TEX)
	_ok(grid != null and grid.get_width() == Builder.GRID_TEX_PX, "grid texture is %d px for one 5 m tile" % Builder.GRID_TEX_PX)
	if grid:
		var img := grid.get_image()
		var px_m := 5.0 / img.get_width()
		var mid := int(0.5 / px_m)   # half a metre in: bare floor
		_ok(img.get_pixel(mid, mid).r > 0.99, "grid texture is white between lines")
		for m in [1, 2, 3, 4]:
			var at := int(m / px_m)
			var dark := minf(img.get_pixel(at, mid).r, img.get_pixel(at - 1, mid).r)
			_ok(dark < 0.8, "a grid line at %d m in the tile" % m)
		_ok(img.get_pixel(0, mid).r < 0.7, "a major grid line on the tile edge (every 5 m)")
	var fm: StandardMaterial3D = s.get_node("Floor/Floor").material_override
	_ok(fm.uv1_world_triplanar and fm.uv1_scale.is_equal_approx(Vector3.ONE / 5.0), "the floor grid is world-aligned, one tile per 5 m")
	_ok(fm.texture_filter == BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC, "the floor grid is mipmapped and anisotropic")
	var ax: Node3D = s.get_node("Floor/AxisMarker/PlusX")
	_ok(ax.global_position.x > 0.1, "the red axis bar points to +X")
	_ok(s.get_node("Floor/AxisMarker/PlusZ").global_position.z > 0.1, "the blue axis bar points to +Z")
	# Ruler: 20 bands of 10 cm from the floor to 2 m.
	var bands := s.get_node("Ruler").find_children("Band*", "MeshInstance3D", false, false)
	_ok(bands.size() == 20, "ruler has 20 bands (has %d)" % bands.size())
	var rb := AABB()
	for i in bands.size():
		var b: AABB = bands[i].global_transform * bands[i].get_aabb()
		_near(b.size.y, 0.1, 1e-4, "ruler band %d height" % i)
		rb = b if i == 0 else rb.merge(b)
	_near(rb.position.y, 0.0, 1e-4, "ruler starts at the floor")
	_near(rb.end.y, 2.0, 1e-4, "ruler top")
	# Mannequin 1.80 m from sole to crown.
	var mb := _bounds(s.get_node("Mannequin"))
	_near(mb.position.y, 0.0, 0.005, "mannequin soles")
	_near(mb.end.y, 1.80, 0.01, "mannequin height")
	# Primitives: 1 m.
	for n in ["Sphere", "Cube", "Cylinder"]:
		var b := _bounds(s.get_node("Primitives/" + n))
		_ok(b.size.is_equal_approx(Vector3.ONE) or (b.size - Vector3.ONE).length() < 0.01, "%s is 1 m (%s)" % [n, b.size])
		_near(b.position.y, 0.0, 1e-3, n + " rests on the floor")
	var tb := _bounds(s.get_node("Primitives/Torus"))
	_near(tb.size.x, 1.0, 0.01, "torus outer diameter")
	_near(tb.size.y, 1.0, 0.01, "torus height standing on edge")
	_near(tb.size.z, 0.2, 0.01, "torus tube diameter")
	var pb := _bounds(s.get_node("Primitives/Plane"))
	_near(pb.size.x, 1.0, 1e-3, "plane width")
	_near(pb.size.y, 1.0, 1e-3, "plane height (standing)")


# --- materials ------------------------------------------------------------------------

func _albedo_lin(path: String, s: Node3D) -> float:
	var m: StandardMaterial3D = s.get_node(path).material_override
	return m.albedo_color.srgb_to_linear().r


func _materials(s: Node3D) -> void:
	var fm: StandardMaterial3D = s.get_node("Floor/Floor").material_override
	_near(fm.roughness, 1.0, 0.0, "floor roughness (matte)")
	_near(fm.metallic, 0.0, 0.0, "floor metallic")
	_near(fm.albedo_color.srgb_to_linear().r, 0.18, 0.002, "floor reflectance")
	_near(_albedo_lin("References/Gray18", s), 0.18, 0.002, "gray ball reflectance")
	_near(_albedo_lin("References/GrayCard18", s), 0.18, 0.002, "gray card reflectance")
	_near(_albedo_lin("References/White90", s), 0.90, 0.003, "white ball reflectance")
	_near(_albedo_lin("References/Black03", s), 0.03, 0.002, "black ball reflectance")
	for n in ["References/Gray18", "References/GrayCard18", "References/White90", "References/Black03"]:
		var m: StandardMaterial3D = s.get_node(n).material_override
		_ok(m.metallic == 0.0 and m.roughness == 1.0, n + " is matte dielectric")
		_ok(m.albedo_texture == null, n + " has no texture")
	var c: StandardMaterial3D = s.get_node("References/Chrome").material_override
	_ok(c.metallic == 1.0 and c.roughness == 0.0 and c.albedo_color == Color(1, 1, 1), "chrome ball: metallic 1, roughness 0, white")
	for n in ["Primitives/Sphere", "Primitives/Cube", "Primitives/Cylinder", "Primitives/Torus", "Primitives/Plane"]:
		var m: StandardMaterial3D = s.get_node(n).material_override
		_ok(m.resource_name == "clay", n + " uses the neutral clay material")


func _chart(s: Node3D) -> void:
	var patches := s.get_node("ColorChart").find_children("Patch*", "MeshInstance3D", false, false)
	_ok(patches.size() == 24, "colour chart has 24 patches")
	for i in mini(patches.size(), Builder.CHART.size()):
		var want: Array = Builder.CHART[i]
		var m: StandardMaterial3D = patches[i].material_override
		var got := m.albedo_color
		_ok(got.r8 == want[1] and got.g8 == want[2] and got.b8 == want[3],
			"patch %d (%s) is sRGB %d,%d,%d (is %d,%d,%d)" % [i + 1, want[0], want[1], want[2], want[3], got.r8, got.g8, got.b8])
	# Row-major, left to right and top to bottom as seen from the cameras (+Z).
	if patches.size() == 24:
		_ok(patches[0].global_position.x < patches[5].global_position.x and patches[0].global_position.y > patches[18].global_position.y,
			"patch 1 (dark skin) is top left, 19 (white) bottom left")


func _cameras(s: Node3D) -> void:
	var names: PackedStringArray = []
	for c in s.cameras():
		names.append(c.name)
	for want in ["Overview", "Hero", "References", "Chart", "Mannequin", "Primitives", "Grazing", "TopOrtho"]:
		_ok(want in names, "camera " + want)


func _preset(p: Node3D, name: String) -> void:
	var we: WorldEnvironment = p.get_node_or_null("WorldEnvironment")
	_ok(we != null, name + ": has a WorldEnvironment")
	if we == null:
		return
	var e := we.environment
	var a := we.camera_attributes as CameraAttributesPractical
	_ok(a != null and not a.auto_exposure_enabled, name + ": auto exposure off")
	_ok(a != null and a.exposure_multiplier == 1.0 and a.exposure_sensitivity == 100.0, name + ": fixed exposure (x1, ISO 100)")
	_ok(e.tonemap_mode == Environment.TONE_MAPPER_AGX and e.tonemap_exposure == 1.0, name + ": AgX tone mapping at exposure 1")
	for f in ["glow_enabled", "ssao_enabled", "ssil_enabled", "ssr_enabled", "sdfgi_enabled", "fog_enabled", "volumetric_fog_enabled", "adjustment_enabled"]:
		_ok(not e.get(f), "%s: %s is off (baseline; A/B test optional effects one at a time)" % [name, f])
	_ok(not p.find_children("*", "Light3D", true, false).is_empty(), name + ": has lights")
