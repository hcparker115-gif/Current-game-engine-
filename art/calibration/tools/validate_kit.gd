# Validates the AD-009 kit as Godot imports it, plus the weathered-blend shader and the kit board:
#
#   xvfb-run -a godot --path art/calibration -s tools/validate_kit.gd
#
# Run with a renderer (not --headless) so the shader is really compiled. Writes
# kit/godot_report.json; every check names the asset it belongs to (a piece, "axis_marker",
# "weathered_blend" or "board") so art/tools/record_board_tests.py can copy the results into each
# record. Never writes a manifest (Godot's JSON would turn integers into floats).
extends SceneTree

const KIT := "res://kit/"
const SHADER := "res://shaders/weathered_blend/weathered_blend.gdshader"
const TOL := 0.0015   # metres; bevels are inside the bounds, float export noise is not

var checks: Array = []
var recipe: Dictionary


func check(asset: String, name: String, ok: bool, detail := "") -> void:
	checks.append({"asset": asset, "check": name + ((": " + detail) if detail != "" else ""), "pass": ok})
	if not ok:
		printerr("  FAIL %s: %s %s" % [asset, name, detail])


func _initialize() -> void:
	recipe = JSON.parse_string(FileAccess.get_file_as_string(KIT + "recipe.json"))
	for piece: String in recipe.pieces:
		_piece(piece)
	_marker()
	_shader()
	_board()
	var failed := checks.filter(func(c): return not c.pass).size()
	var rep := {"tool": "art/calibration/tools/validate_kit.gd", "godot": Engine.get_version_info().string,
		"renderer": RenderingServer.get_video_adapter_name(), "checks": checks}
	var f := FileAccess.open(KIT + "godot_report.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(rep, "  ") + "\n")
	f.close()
	if failed:
		printerr("KIT VALIDATE FAIL: %d of %d checks failed" % [failed, checks.size()])
		quit(1)
	else:
		print("KIT VALIDATE OK: %d checks" % checks.size())
		quit()


func _sha(path: String) -> String:
	return FileAccess.get_sha256(path)


func _bounds(root: Node3D, kind: String) -> AABB:
	var out := AABB()
	var first := true
	for n in root.find_children("*", kind, true, false):
		var vi := n as VisualInstance3D
		var xf := _xf_to(root, vi)
		var box: AABB = xf * vi.get_aabb()
		out = box if first else out.merge(box)
		first = false
	return out


func _xf_to(root: Node3D, n: Node3D) -> Transform3D:
	var xf := Transform3D()
	var cur: Node = n
	while cur != root and cur is Node3D:
		xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


## Expected bounds from the recipe's dimensions and pivot convention.
func _expected(piece: String, d: Array) -> AABB:
	match piece:
		"wall_2m":
			return AABB(Vector3(0, 0, -d[2] / 2.0), Vector3(d[0], d[1], d[2]))
		"doorway_2m":
			return AABB(Vector3(0, 0, -d[2] / 2.0), Vector3(d[0], d[1], d[2]))
		"floor_2m":
			return AABB(Vector3(0, -d[1], 0), Vector3(d[0], d[1], d[2]))
		"crate_0_6m":
			return AABB(Vector3(-d[0] / 2.0, 0, -d[2] / 2.0), Vector3(d[0], d[1], d[2]))
		"pipe_2m":
			return AABB(Vector3(0, -d[1] / 2.0, -d[2] / 2.0), Vector3(d[0], d[1], d[2]))
	return AABB()


func _piece(piece: String) -> void:
	var man: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(KIT + "%s/manifest.json" % piece))
	var glb := KIT + "%s/%s.glb" % [piece, piece]
	var variant: Dictionary = man.variants[0]
	check(piece, "glb matches its record", _sha(glb) == variant.sha256, _sha(glb).left(12))
	var mask_rec: Dictionary = man.physical.maps[0]
	check(piece, "wear mask matches its record", _sha(KIT + "%s/wear_mask.png" % piece) == mask_rec.sha256)
	if not ResourceLoader.exists(glb):
		check(piece, "imports", false, "not imported")
		return
	var root: Node3D = load(glb).instantiate()
	var meshes := root.find_children("*", "MeshInstance3D", true, false)
	check(piece, "imports as a scene with meshes", meshes.size() > 0, "%d mesh instances" % meshes.size())
	# bounds against the recipe (render meshes only)
	var b := _bounds(root, "MeshInstance3D")
	var want := _expected(piece, recipe.pieces[piece].dimensions_m)
	var err := maxf((b.position - want.position).abs()[(b.position - want.position).abs().max_axis_index()],
		(b.end - want.end).abs()[(b.end - want.end).abs().max_axis_index()])
	check(piece, "bounds and pivot match the recipe", err <= TOL, "max error %.4f m, got %s..%s" % [err, b.position, b.end])
	# surfaces: material names, UV2, tangents, LODs
	var mats := {}
	var uv2 := true
	var tangents := true
	var lods := 0
	var tris := 0
	for mi: MeshInstance3D in meshes:
		var mesh := mi.mesh as ArrayMesh
		for s in mesh.get_surface_count():
			var fmt := mesh.surface_get_format(s)
			uv2 = uv2 and (fmt & Mesh.ARRAY_FORMAT_TEX_UV2) != 0
			tangents = tangents and (fmt & Mesh.ARRAY_FORMAT_TANGENT) != 0
			var m := mesh.surface_get_material(s)
			mats[m.resource_name if m else "<none>"] = true
			tris += mesh.surface_get_array_index_len(s) / 3
		var info := RenderingServer.mesh_get_surface(mesh.get_rid(), 0)
		lods = maxi(lods, (info.get("lods", []) as Array).size())
	var got: Array = mats.keys()
	got.sort()
	var want_mats: Array = recipe.pieces[piece].materials.duplicate()
	want_mats.sort()
	check(piece, "surfaces use the recipe's materials", got == want_mats,
		"%s, recipe %s" % [", ".join(got), ", ".join(want_mats)])
	check(piece, "UV2 (wear mask) on every surface", uv2)
	check(piece, "tangents on every surface", tangents)
	check(piece, "LODs generated", lods > 0 or tris < 400, "%d LOD levels, %d triangles" % [lods, tris])
	# collision: -convcolonly gives static bodies with convex shapes
	var bodies := root.find_children("*", "StaticBody3D", true, false)
	var shapes := root.find_children("*", "CollisionShape3D", true, false)
	var convex := shapes.filter(func(c): return (c as CollisionShape3D).shape is ConvexPolygonShape3D)
	check(piece, "convex collision", bodies.size() > 0 and convex.size() == shapes.size() and shapes.size() > 0,
		"%d bodies, %d shapes (%d convex)" % [bodies.size(), shapes.size(), convex.size()])
	var cb := AABB()
	var first := true
	for c: CollisionShape3D in shapes:
		var pts := (c.shape as ConvexPolygonShape3D).points
		var xf := _xf_to(root, c)
		for p in pts:
			var wp: Vector3 = xf * p
			if first:
				cb = AABB(wp, Vector3.ZERO)
				first = false
			else:
				cb = cb.expand(wp)
	var cerr := maxf((cb.position - b.position).abs()[(cb.position - b.position).abs().max_axis_index()],
		(cb.end - b.end).abs()[(cb.end - b.end).abs().max_axis_index()])
	check(piece, "collision fits the render mesh", cerr <= 0.02, "max offset %.4f m" % cerr)
	# wear mask import
	var tex: Texture2D = load(KIT + "%s/wear_mask.png" % piece)
	check(piece, "wear mask imports with mipmaps", tex != null and tex.get_image().has_mipmaps(),
		"%dx%d" % [tex.get_width(), tex.get_height()] if tex else "missing")
	root.free()


func _marker() -> void:
	var root: Node3D = load(KIT + "axis_marker.glb").instantiate()
	var b := _bounds(root, "MeshInstance3D")
	check("axis_marker", "points +X 1.0, +Y 0.6, +Z (front) 0.3",
		absf(b.end.x - 1.0) < 0.02 and absf(b.end.y - 0.6) < 0.02 and absf(b.end.z - 0.3) < 0.02,
		"ends at %s" % b.end)
	root.free()


func _shader() -> void:
	var sh: Shader = load(SHADER)
	check("weathered_blend", "loads", sh != null)
	if sh == null:
		return
	var names := sh.get_shader_uniform_list().map(func(u): return u.name)
	var want := ["clean_albedo", "clean_orm", "clean_normal", "weathered_albedo", "weathered_orm",
		"weathered_normal", "wear_mask", "uv_scale", "wear_weights", "wear_amount", "grime_color",
		"grime_roughness", "grime_weights", "grime_strength", "use_ao", "anisotropy_ratio"]
	var missing := want.filter(func(n): return not n in names)
	check("weathered_blend", "compiles with every uniform", missing.is_empty() and not names.is_empty(),
		"%d uniforms%s" % [names.size(), (", missing " + ", ".join(missing)) if missing else ""])
	check("weathered_blend", "renderer is real (not headless dummy)",
		RenderingServer.get_video_adapter_name() != "", RenderingServer.get_video_adapter_name())


func _board() -> void:
	if not ResourceLoader.exists(KIT + "board.tscn"):
		check("board", "exists", false)
		return
	var b: Node = load(KIT + "board.tscn").instantiate()
	var surfaces := 0
	var shaded := 0
	for mi: MeshInstance3D in b.get_node("Vignettes").find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			surfaces += 1
			var o := mi.get_surface_override_material(s) as ShaderMaterial
			if o and o.shader and o.shader.resource_path == SHADER:
				shaded += 1
	check("board", "every vignette surface uses the weathered blend", surfaces > 0 and shaded == surfaces,
		"%d of %d surfaces" % [shaded, surfaces])
	var cams: Array = b.get_node("Cameras").get_children().map(func(c): return c.name)
	check("board", "has the AD-009 review cameras", cams.size() >= 11, ", ".join(cams))
	b.free()
