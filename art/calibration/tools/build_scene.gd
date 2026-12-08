# Builds the AD-001 calibration environment: calibration.tscn and presets/*.tscn.
#
#   godot --headless --path art/calibration -s tools/build_scene.gd [-- --out=DIR]
#
# The scene is a recipe, not hand-placed: every size, colour and light below is a number in
# this file, so a review reads one place and a rebuild gives the same files byte for byte
# (every sub-resource has a fixed id; tools/validate.gd rebuilds into a temporary folder and
# compares). Units are metres, Y is up, the cameras look down -Z at the set.
#
# Colours are sRGB-encoded, as StandardMaterial3D.albedo_color expects; Godot decodes them
# to linear for shading. Reflectances quoted as "linear" are converted with
# Color.linear_to_srgb(), so the 18% gray card is 0.18 in the linear shading space.
extends SceneTree

const GRID_TEX := "res://textures/grid_5m.png"
const GRID_TEX_PX := 1024      # one 5 m tile: about 205 texels per metre
const GRID_LINE_W := 0.012     # 12 mm lines every metre
const GRID_MAJOR_W := 0.03     # 30 mm lines every 5 m
const FLOOR_SIZE := 24.0
const RULER_H := 2.0
const RULER_BAND := 0.1

# ColorChecker Classic, 24 patches, 8-bit sRGB (D65), as published by BabelColor
# (averaged measurements of post-2014 charts). Row by row from dark skin to black.
# They are reference albedos for a virtual chart, not a measured physical one.
const CHART := [
	["dark skin", 115, 82, 68], ["light skin", 194, 150, 130], ["blue sky", 98, 122, 157],
	["foliage", 87, 108, 67], ["blue flower", 133, 128, 177], ["bluish green", 103, 189, 170],
	["orange", 214, 126, 44], ["purplish blue", 80, 91, 166], ["moderate red", 193, 90, 99],
	["purple", 94, 60, 108], ["yellow green", 157, 188, 64], ["orange yellow", 224, 163, 46],
	["blue", 56, 61, 150], ["green", 70, 148, 73], ["red", 175, 54, 60],
	["yellow", 231, 199, 31], ["magenta", 187, 86, 149], ["cyan", 8, 133, 161],
	["white 9.5", 243, 243, 242], ["neutral 8", 200, 200, 200], ["neutral 6.5", 160, 160, 160],
	["neutral 5", 122, 122, 121], ["neutral 3.5", 85, 85, 85], ["black 2", 52, 52, 52],
]
const CHART_PATCH := 0.1
const CHART_GAP := 0.015
const CHART_CENTER := Vector3(2.5, 1.25, 0.0)

var out_dir := "res://"
var top: Node3D
var mats := {}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
			if not out_dir.ends_with("/"):
				out_dir += "/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir + "presets"))
	if not _grid_texture():
		quit(1)
		return
	_materials()
	_build_scene()
	for p in ["neutral_daylight", "studio", "low_light", "outdoor"]:
		_save(call("_preset_" + p), out_dir + "presets/%s.tscn" % p)
	if out_dir == "res://":
		# Scene files differ in layout between Godot versions; tools/validate.gd compares a
		# rebuild byte for byte only on the version that wrote them.
		var v := Engine.get_version_info()
		var f := FileAccess.open("res://tools/BUILT_WITH", FileAccess.WRITE)
		f.store_line("%d.%d" % [v.major, v.minor])
		f.close()
		_refresh_manifest()
	print("BUILD OK -> %s" % out_dir)
	quit()


# --- grid texture ----------------------------------------------------------------------
# The floor grid is a texture, not line meshes: thin geometry aliases into dashes at grazing
# angles, a mipmapped, anisotropically filtered texture does not. The image is a 5 m tile
# (white, with dark lines every metre and heavier ones on the tile edge), generated here with
# coverage antialiasing, so the PNG is reproducible. Its .import file is kept beside it with
# mipmaps on and lossless compression.

func _grid_texture() -> bool:
	var path := GRID_TEX
	var abs_png := ProjectSettings.globalize_path(path)
	var img := Image.create_empty(GRID_TEX_PX, GRID_TEX_PX, false, Image.FORMAT_RGB8)
	var px_m := 5.0 / GRID_TEX_PX
	var line_lin := 0.05 / 0.18   # line reflectance relative to the 18% floor
	var row := PackedFloat32Array()
	row.resize(GRID_TEX_PX)
	for i in GRID_TEX_PX:
		var m := (i + 0.5) * px_m                       # metres from the tile edge
		var d_minor := absf(m - roundf(m))
		var d_major := minf(m, 5.0 - m)
		var cov := maxf(clampf((GRID_LINE_W * 0.5 - d_minor) / px_m + 0.5, 0.0, 1.0),
			clampf((GRID_MAJOR_W * 0.5 - d_major) / px_m + 0.5, 0.0, 1.0))
		row[i] = cov
	for y in GRID_TEX_PX:
		for x in GRID_TEX_PX:
			var cov := maxf(row[x], row[y])
			var v := Color(1, 1, 1).lerp(Color(line_lin, line_lin, line_lin), cov).linear_to_srgb()
			img.set_pixel(x, y, v)
	DirAccess.make_dir_recursive_absolute(abs_png.get_base_dir())
	if out_dir == "res://":
		img.save_png(abs_png)
	else:   # a rebuild elsewhere (tools/validate.gd) writes its own copy to compare
		var copy := ProjectSettings.globalize_path(out_dir + "textures/grid_5m.png")
		DirAccess.make_dir_recursive_absolute(copy.get_base_dir())
		img.save_png(copy)
	if not ResourceLoader.exists(path) or load(path) == null:
		printerr("BUILD: wrote %s; import it (godot --headless --path . --import), then build again" % path)
		return false
	return true


# --- materials -------------------------------------------------------------------------

func _mat(id: String, srgb: Color, roughness: float, metallic := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = id
	m.resource_scene_unique_id = id
	m.albedo_color = srgb
	m.roughness = roughness
	m.metallic = metallic
	mats[id] = m
	return m


func _lin(v: float) -> Color:
	return Color(v, v, v).linear_to_srgb()


func _materials() -> void:
	# Matte by default (AD-001): the floor and set dressing must not add reflections of their own.
	var floor_mat := _mat("floor_matte", _lin(0.18), 1.0)
	floor_mat.albedo_texture = load(GRID_TEX)
	floor_mat.uv1_triplanar = true
	floor_mat.uv1_world_triplanar = true
	floor_mat.uv1_scale = Vector3.ONE / 5.0   # one tile per 5 m, a major line through the origin
	floor_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mat("ruler_white", _lin(0.80), 0.9)
	_mat("ruler_black", _lin(0.03), 0.9)
	_mat("mannequin", _lin(0.35), 0.6)
	_mat("mannequin_joint", _lin(0.20), 0.6)
	_mat("clay", _lin(0.21), 0.5)          # primitives: neutral mid gray, mid roughness
	_mat("gray_18", _lin(0.18), 1.0)       # the 18% reference
	_mat("white_90", _lin(0.90), 1.0)
	_mat("black_03", _lin(0.03), 1.0)
	_mat("chrome", Color(1, 1, 1), 0.0, 1.0)
	_mat("stand", _lin(0.05), 0.8)
	_mat("chart_board", Color8(26, 26, 26), 0.9)
	_mat("axis_x", Color8(200, 40, 40), 0.8)
	_mat("axis_z", Color8(40, 70, 200), 0.8)
	for i in CHART.size():
		var c: Array = CHART[i]
		_mat("chart_%02d" % (i + 1), Color8(c[1], c[2], c[3]), 0.9)


# --- scene -----------------------------------------------------------------------------

func _add(parent: Node, n: Node, name: String) -> Node:
	n.name = name
	parent.add_child(n)
	n.owner = top
	return n


func _box(parent: Node, name: String, size: Vector3, pos: Vector3, mat: String, id: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _shared(id, func(): var b := BoxMesh.new(); b.size = size; return b)
	mi.material_override = mats[mat]
	mi.position = pos
	return _add(parent, mi, name)


## A mesh resource shared by several nodes, created once per id.
var _meshes := {}
func _shared(id: String, make: Callable) -> Mesh:
	if not _meshes.has(id):
		var m: Mesh = make.call()
		m.resource_scene_unique_id = id
		_meshes[id] = m
	return _meshes[id]


func _mesh_node(parent: Node, name: String, mesh: Mesh, xf: Transform3D, mat: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mats[mat]
	mi.transform = xf
	return _add(parent, mi, name)


func _build_scene() -> void:
	top = Node3D.new()
	top.name = "Calibration"
	top.set_script(load("res://calibration.gd"))
	var lighting := Node3D.new()
	_add(top, lighting, "Lighting")
	_floor_and_grid()
	_ruler()
	_mannequin()
	_primitives()
	_references()
	_chart()
	_cameras()
	_save(top, out_dir + "calibration.tscn")


func _floor_and_grid() -> void:
	var set_node := _add(top, Node3D.new(), "Floor")
	var plane := PlaneMesh.new()
	plane.size = Vector2(FLOOR_SIZE, FLOOR_SIZE)
	plane.resource_scene_unique_id = "floor_plane"
	_mesh_node(set_node, "Floor", plane, Transform3D(), "floor_matte")
	# Asymmetric axis marker at the origin (AD-009): +X red, +Z blue, so a flipped import shows.
	var axes := _add(set_node, Node3D.new(), "AxisMarker")
	_box(axes, "PlusX", Vector3(0.5, 0.01, 0.04), Vector3(0.25, 0.004, 0), "axis_x", "axis_x_bar")
	_box(axes, "PlusZ", Vector3(0.04, 0.01, 0.3), Vector3(0, 0.004, 0.15), "axis_z", "axis_z_bar")


func _ruler() -> void:
	# A 2 m post in 10 cm bands, white at the bottom, numbered every 50 cm.
	var r := _add(top, Node3D.new(), "Ruler")
	r.position = Vector3(-3.0, 0, 0)
	var band := _shared("ruler_band", func(): var b := BoxMesh.new(); b.size = Vector3(0.06, RULER_BAND, 0.06); return b)
	var n := int(round(RULER_H / RULER_BAND))
	for i in n:
		_mesh_node(r, "Band%02d" % i, band, Transform3D(Basis(), Vector3(0, (i + 0.5) * RULER_BAND, 0)),
			"ruler_white" if i % 2 == 0 else "ruler_black")
	for k in 5:
		var l := Label3D.new()
		l.text = "%.1f m" % (k * 0.5)
		l.font_size = 40
		l.pixel_size = 0.0025
		l.outline_size = 0
		l.modulate = Color(0.05, 0.05, 0.05)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM   # the text sits just above its mark
		l.shaded = true
		l.position = Vector3(0.06, k * 0.5, 0.031)
		_add(r, l, "Mark%d" % k)


func _limb(parent: Node, name: String, a: Vector3, b: Vector3, radius: float, mat := "mannequin") -> void:
	var d := b - a
	var len := d.length()
	var id := "limb_%d_%d" % [int(round(radius * 1000)), int(round(len * 1000))]
	var cap := _shared(id, func(): var c := CapsuleMesh.new(); c.radius = radius; c.height = len + radius * 2.0; c.radial_segments = 24; c.rings = 6; return c)
	var basis := Basis(Quaternion(Vector3.UP, d.normalized()))
	_mesh_node(parent, name, cap, Transform3D(basis, (a + b) * 0.5), mat)


func _ball(parent: Node, name: String, at: Vector3, radius: float, mat: String, scale := Vector3.ONE) -> void:
	var id := "ball_%d" % int(round(radius * 1000))
	var s := _shared(id, func(): var m := SphereMesh.new(); m.radius = radius; m.height = radius * 2.0; m.radial_segments = 32; m.rings = 16; return m)
	_mesh_node(parent, name, s, Transform3D(Basis.from_scale(scale), at), mat)


func _mannequin() -> void:
	# A neutral 1.80 m figure in an A-pose, facing +Z (the cameras). Proportions about
	# 7.5 heads; it is a scale and lighting reference, not a character.
	var m := _add(top, Node3D.new(), "Mannequin")
	m.position = Vector3(-1.5, 0, 0)
	_ball(m, "Head", Vector3(0, 1.685, 0), 0.115, "mannequin", Vector3(0.9, 1.0, 1.0))
	_limb(m, "Neck", Vector3(0, 1.5, 0), Vector3(0, 1.58, 0), 0.05)
	_ball(m, "Chest", Vector3(0, 1.33, 0), 0.2, "mannequin", Vector3(0.95, 1.05, 0.62))
	_ball(m, "Abdomen", Vector3(0, 1.1, 0), 0.15, "mannequin", Vector3(1.0, 1.0, 0.7))
	_ball(m, "Pelvis", Vector3(0, 0.95, 0), 0.165, "mannequin", Vector3(1.0, 0.62, 0.72))
	for side in [-1, 1]:
		var s := "L" if side > 0 else "R"
		var sh := Vector3(0.2 * side, 1.44, 0)
		var el := sh + Vector3(0.09 * side, -0.29, 0)
		var wr := el + Vector3(0.07 * side, -0.26, 0.02)
		_ball(m, s + "Shoulder", sh, 0.06, "mannequin_joint")
		_limb(m, s + "UpperArm", sh, el, 0.048)
		_ball(m, s + "Elbow", el, 0.042, "mannequin_joint")
		_limb(m, s + "Forearm", el, wr, 0.04)
		_ball(m, s + "Hand", wr + Vector3(0.01 * side, -0.07, 0), 0.05, "mannequin", Vector3(0.6, 1.4, 0.9))
		var hip := Vector3(0.1 * side, 0.9, 0)
		var knee := Vector3(0.11 * side, 0.5, 0.01)
		var ankle := Vector3(0.11 * side, 0.085, 0)
		_limb(m, s + "Thigh", hip, knee, 0.07)
		_ball(m, s + "Knee", knee, 0.055, "mannequin_joint")
		_limb(m, s + "Shin", knee, ankle, 0.05)
		_box(m, s + "Foot", Vector3(0.09, 0.07, 0.25), Vector3(0.11 * side, 0.035, 0.06), "mannequin", "foot")


func _primitives() -> void:
	# The five primitives at 1 m, on the floor in a row behind the set.
	var p := _add(top, Node3D.new(), "Primitives")
	p.position = Vector3(0, 0, -2.5)
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 64
	sphere.rings = 32
	sphere.resource_scene_unique_id = "prim_sphere"
	_mesh_node(p, "Sphere", sphere, Transform3D(Basis(), Vector3(-3.0, 0.5, 0)), "clay")
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE
	cube.resource_scene_unique_id = "prim_cube"
	_mesh_node(p, "Cube", cube, Transform3D(Basis(), Vector3(-1.5, 0.5, 0)), "clay")
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.5
	cyl.bottom_radius = 0.5
	cyl.height = 1.0
	cyl.radial_segments = 64
	cyl.resource_scene_unique_id = "prim_cylinder"
	_mesh_node(p, "Cylinder", cyl, Transform3D(Basis(), Vector3(0.0, 0.5, 0)), "clay")
	var torus := TorusMesh.new()
	torus.inner_radius = 0.3
	torus.outer_radius = 0.5
	torus.rings = 64
	torus.ring_segments = 32
	torus.resource_scene_unique_id = "prim_torus"
	# Standing on edge, facing the cameras, so its inner and outer curves both show.
	_mesh_node(p, "Torus", torus, Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(1.5, 0.5, 0)), "clay")
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE
	plane.resource_scene_unique_id = "prim_plane"
	# A 1 m card standing upright, facing +Z.
	_mesh_node(p, "Plane", plane, Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(3.0, 0.5, 0)), "clay")


func _references() -> void:
	# Gray (18%), white (90%), black (3%) and chrome balls on stands at chest height, and an
	# 18% gray card facing the cameras for exposure readings.
	var r := _add(top, Node3D.new(), "References")
	r.position = Vector3(0.4, 0, 0)
	var stand := _shared("ref_stand", func(): var c := CylinderMesh.new(); c.top_radius = 0.015; c.bottom_radius = 0.015; c.height = 1.1; c.radial_segments = 12; return c)
	var balls := [["Gray18", "gray_18"], ["White90", "white_90"], ["Black03", "black_03"], ["Chrome", "chrome"]]
	for i in balls.size():
		var x := (i - 1.5) * 0.45
		_mesh_node(r, balls[i][0] + "Stand", stand, Transform3D(Basis(), Vector3(x, 0.55, 0)), "stand")
		_ball(r, balls[i][0], Vector3(x, 1.25, 0), 0.15, balls[i][1])
	var card := QuadMesh.new()
	card.size = Vector2(0.3, 0.4)
	card.resource_scene_unique_id = "gray_card"
	_mesh_node(r, "GrayCard18", card, Transform3D(Basis(), Vector3(0, 0.6, 0.3)), "gray_18")
	_mesh_node(r, "GrayCardStand", _shared("card_stand", func(): var c := CylinderMesh.new(); c.top_radius = 0.012; c.bottom_radius = 0.012; c.height = 0.4; c.radial_segments = 12; return c),
		Transform3D(Basis(), Vector3(0, 0.2, 0.3)), "stand")


func _chart() -> void:
	var c := _add(top, Node3D.new(), "ColorChart")
	c.position = CHART_CENTER
	var pitch := CHART_PATCH + CHART_GAP
	var w := 6 * pitch + CHART_GAP
	var h := 4 * pitch + CHART_GAP
	_box(c, "Board", Vector3(w, h, 0.01), Vector3(0, 0, -0.006), "chart_board", "chart_board_mesh")
	var quad := _shared("chart_patch", func(): var q := QuadMesh.new(); q.size = Vector2(CHART_PATCH, CHART_PATCH); return q)
	for i in CHART.size():
		var col := i % 6
		var row := i / 6
		var at := Vector3((col - 2.5) * pitch, (1.5 - row) * pitch, 0.0)
		_mesh_node(c, "Patch%02d" % (i + 1), quad, Transform3D(Basis(), at), "chart_%02d" % (i + 1))
	_mesh_node(c, "Stand", _shared("chart_stand", func(): var s := CylinderMesh.new(); s.top_radius = 0.02; s.bottom_radius = 0.02; s.height = CHART_CENTER.y - h / 2; s.radial_segments = 12; return s),
		Transform3D(Basis(), Vector3(0, -(CHART_CENTER.y + h / 2) / 2, -0.02)), "stand")


func _cam(name: String, from: Vector3, to: Vector3, fov := 40.0, ortho := 0.0) -> void:
	var cam := Camera3D.new()
	cam.transform = Transform3D(Basis(), from).looking_at(to, Vector3.UP if absf((to - from).normalized().y) < 0.99 else Vector3.FORWARD)
	cam.fov = fov
	cam.near = 0.05
	cam.far = 200.0
	if ortho > 0.0:
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = ortho
	_add(top.get_node("Cameras"), cam, name)


func _cameras() -> void:
	_add(top, Node3D.new(), "Cameras")
	_cam("Overview", Vector3(0, 3.0, 9.5), Vector3(0, 0.7, -0.5), 45.0)
	_cam("Hero", Vector3(0, 1.45, 5.2), Vector3(0, 1.0, 0), 40.0)
	_cam("References", Vector3(0.4, 1.2, 2.2), Vector3(0.4, 1.0, 0), 35.0)
	_cam("Chart", CHART_CENTER + Vector3(0, 0, 1.3), CHART_CENTER, 30.0)
	_cam("Mannequin", Vector3(-1.5, 1.0, 3.4), Vector3(-1.5, 0.95, 0), 40.0)
	_cam("Primitives", Vector3(0, 1.6, 4.0), Vector3(0, 0.5, -2.5), 50.0)
	_cam("Grazing", Vector3(-6.0, 0.35, 2.5), Vector3(2.0, 0.3, -2.5), 40.0)
	_cam("TopOrtho", Vector3(0, 20, -1.0), Vector3(0, 0, -1.0), 40.0, 8.0)   # 8 m tall, 14 m wide


# --- lighting presets -------------------------------------------------------------------
# Every preset uses the same fixed exposure and tone mapping, so captures across presets and
# across runs compare like for like. Auto exposure, glow, SSAO, SSIL, SSR, SDFGI, fog and
# colour adjustment are off: the baseline is direct light plus sky/ambient. Optional features
# are A/B tests on top of this (AD-007), one at a time.

func _env(id: String) -> Environment:
	var e := Environment.new()
	e.resource_scene_unique_id = id
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.tonemap_exposure = 1.0
	e.glow_enabled = false
	e.ssao_enabled = false
	e.ssil_enabled = false
	e.ssr_enabled = false
	e.sdfgi_enabled = false
	e.fog_enabled = false
	e.volumetric_fog_enabled = false
	e.adjustment_enabled = false
	e.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	return e


func _preset_root(name: String, env: Environment) -> Node3D:
	top = Node3D.new()
	top.name = name
	var we := WorldEnvironment.new()
	we.environment = env
	var attrs := CameraAttributesPractical.new()
	attrs.resource_scene_unique_id = "fixed_exposure"
	attrs.auto_exposure_enabled = false
	attrs.exposure_multiplier = 1.0
	attrs.exposure_sensitivity = 100.0
	attrs.dof_blur_far_enabled = false
	attrs.dof_blur_near_enabled = false
	we.camera_attributes = attrs
	_add(top, we, "WorldEnvironment")
	return top


func _sun(name: String, elevation_deg: float, azimuth_deg: float, color: Color, energy: float, angle := 0.5) -> DirectionalLight3D:
	# Azimuth 0 = light coming from +Z (behind the cameras), 90 = from +X.
	var l := DirectionalLight3D.new()
	var dir := Vector3(sin(deg_to_rad(azimuth_deg)), 0, cos(deg_to_rad(azimuth_deg))) * cos(deg_to_rad(elevation_deg))
	dir.y = sin(deg_to_rad(elevation_deg))
	l.transform = Transform3D(Basis(), Vector3.ZERO).looking_at(-dir, Vector3.UP)
	l.light_color = color
	l.light_energy = energy
	l.light_angular_distance = angle
	l.shadow_enabled = true
	l.directional_shadow_max_distance = 30.0
	return _add(top, l, name)


func _sky(id: String, top: Color, horizon: Color, ground: Color, energy := 1.0) -> Sky:
	var m := ProceduralSkyMaterial.new()
	m.resource_scene_unique_id = id + "_material"
	m.sky_top_color = top
	m.sky_horizon_color = horizon
	m.ground_bottom_color = ground
	m.ground_horizon_color = horizon
	m.sky_energy_multiplier = energy
	m.ground_energy_multiplier = energy
	m.sun_angle_max = 30.0
	var s := Sky.new()
	s.resource_scene_unique_id = id
	s.sky_material = m
	return s


func _preset_neutral_daylight() -> Node3D:
	# Neutral white sun at 45 degrees from front-left, under a colourless sky. The baseline for
	# material comparisons: nothing in the light tints the result.
	var e := _env("env_neutral_daylight")
	e.background_mode = Environment.BG_SKY
	e.sky = _sky("sky_neutral", _lin(0.5), _lin(0.6), _lin(0.18), 1.0)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 1.0
	_preset_root("NeutralDaylight", e)
	_sun("Sun", 45.0, -35.0, Color(1, 1, 1), 1.6)
	return top


func _preset_studio() -> Node3D:
	# Three-point studio on a dark backdrop: a key from front-left, a quarter-strength fill from
	# front-right, a rim from behind. Only the key casts shadows.
	var e := _env("env_studio")
	e.background_mode = Environment.BG_COLOR
	e.background_color = _lin(0.01)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = _lin(0.5)
	e.ambient_light_energy = 0.15
	_preset_root("Studio", e)
	var lights := [
		["Key", Vector3(-3.5, 3.5, 4.5), 9.0, true],
		["Fill", Vector3(4.5, 2.0, 4.5), 2.25, false],
		["Rim", Vector3(1.5, 3.5, -4.5), 6.0, false],
	]
	for d in lights:
		var l := SpotLight3D.new()
		l.transform = Transform3D(Basis(), d[1]).looking_at(Vector3(0, 1.0, 0), Vector3.UP)
		l.light_color = Color(1, 1, 1)
		l.light_energy = d[2]
		l.spot_range = 14.0
		l.spot_angle = 40.0
		l.spot_angle_attenuation = 0.5
		l.shadow_enabled = d[3]
		_add(top, l, d[0])
	return top


func _preset_low_light() -> Node3D:
	# Dusk: a dim cool sky and moon, and one warm practical lamp beside the mannequin. Same
	# exposure as the others on purpose: this preset tests what a dark scene really shows.
	var e := _env("env_low_light")
	e.background_mode = Environment.BG_SKY
	e.sky = _sky("sky_dusk", Color(0.05, 0.07, 0.12), Color(0.09, 0.1, 0.14), Color(0.02, 0.02, 0.025), 1.0)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 1.0
	_preset_root("LowLight", e)
	_sun("Moon", 35.0, 40.0, Color(0.75, 0.82, 1.0), 0.08, 0.5)
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(-1.0, 1.8, 0.8)
	lamp.light_color = Color(1.0, 0.72, 0.45)   # about 2700 K
	lamp.light_energy = 1.2
	lamp.omni_range = 6.0
	lamp.omni_attenuation = 2.0
	lamp.shadow_enabled = true
	_add(top, lamp, "Practical")
	var bulb := MeshInstance3D.new()
	var bm := SphereMesh.new()
	bm.radius = 0.04
	bm.height = 0.08
	bm.resource_scene_unique_id = "bulb"
	var bmat := StandardMaterial3D.new()
	bmat.resource_scene_unique_id = "bulb_emission"
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.albedo_color = Color(1.0, 0.85, 0.65)
	bm.material = bmat
	bulb.mesh = bm
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add(lamp, bulb, "Bulb")
	return top


func _preset_outdoor() -> Node3D:
	# A clear afternoon: a slightly warm sun 30 degrees up from front-right under a physical sky.
	var e := _env("env_outdoor")
	e.background_mode = Environment.BG_SKY
	var m := PhysicalSkyMaterial.new()
	m.resource_scene_unique_id = "sky_physical_material"
	m.energy_multiplier = 2.0
	var s := Sky.new()
	s.resource_scene_unique_id = "sky_physical"
	s.sky_material = m
	e.sky = s
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 1.0
	_preset_root("Outdoor", e)
	_sun("Sun", 30.0, 50.0, Color(1.0, 0.95, 0.88), 1.6, 0.5)
	return top


func _save(node: Node, path: String) -> void:
	var ps := PackedScene.new()
	var err := ps.pack(node)
	assert(err == OK, "pack %s: %s" % [path, err])
	err = ResourceSaver.save(ps, path)
	assert(err == OK, "save %s: %s" % [path, err])
	node.free()


## Keeps manifest.json's hashes in step with the files it describes (tools/validate.gd checks).
func _refresh_manifest() -> void:
	var m: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://manifest.json"))
	m.source.sha256 = FileAccess.get_sha256("res://calibration.tscn")
	m.source.recipe_sha256 = FileAccess.get_sha256("res://tools/build_scene.gd")
	for map: Dictionary in m.physical.maps:
		map.sha256 = FileAccess.get_sha256("res://" + String(map.uri).trim_prefix("art/calibration/"))
	var f := FileAccess.open("res://manifest.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(m, "  ", false) + "\n")
	f.close()
