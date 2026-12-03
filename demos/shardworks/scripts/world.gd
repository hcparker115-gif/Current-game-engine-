## The foundry floor in 3D: the shard over the fracture, the machine pads, the
## broodlings, turrets, flares and every effect. It reads the economy each frame
## (sync) and answers "what is under the mouse" (pick). It holds no game rules.
extends Node3D

const Economy := preload("res://scripts/economy.gd")

const VIOLET := Color("8f4dd6")
const HIVE := Color("b36cff")
const BLUE := Color("3d8bff")
const CYAN := Color("6fd8ff")
const STEEL := Color("2a2f3a")
const DARK := Color("12141a")

var camera: Camera3D
var _cam_yaw := 0.0
var _cam_pitch := 44.0
var _cam_dist := 17.0
var _shake := 0.0
var _env: Environment

var shard: Node3D
var _shard_mat: StandardMaterial3D
var _shard_light: OmniLight3D
var _shard_bounce := 0.0
var _combo_glow := 0.0

var pads := {}         # machine id -> {root, ring_mat, model, label, count_label, crack_light, anim}
var turret_nodes: Array[Node3D] = []
var _turret_beams: Array[MeshInstance3D] = []
var _crawler_nodes := {}   # id -> Node3D
var _flare_node: Node3D
var _numbers: Array[Label3D] = []
var _number_i := 0
var _chips: Array[CPUParticles3D] = []
var _chip_i := 0
var _bursts: Array[CPUParticles3D] = []
var _burst_i := 0
var _pulses: Array[MeshInstance3D] = []
var _pulse_data: Array[Dictionary] = []
var _pulse_acc := {}
var _t := 0.0


func _ready() -> void:
	_build_environment()
	_build_floor()
	_build_fracture()
	_build_shard()
	for m in Economy.MACHINES:
		_build_pad(m.id)
	for i in Economy.TURRET_PADS.size():
		_build_turret(i)
	_build_flare()
	_build_effects()
	_build_camera()


# ------------------------------------------------------------------ building

static func mat(albedo: Color, emission := Color.BLACK, energy := 0.0, metallic := 0.2, rough := 0.6) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.metallic = metallic
	m.roughness = rough
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = energy
	if albedo.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


static func box(size: Vector3, m: Material, pos := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = m
	mi.position = pos
	return mi


static func cyl(top: float, bottom: float, h: float, m: Material, pos := Vector3.ZERO, sides := 24) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = sides
	c.rings = 1
	mi.mesh = c
	mi.material_override = m
	mi.position = pos
	return mi


static func ball(r: float, m: Material, pos := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 16
	s.rings = 8
	mi.mesh = s
	mi.material_override = m
	mi.position = pos
	return mi


static func ring(inner: float, outer: float, m: Material, pos := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = inner
	t.outer_radius = outer
	t.rings = 48
	t.ring_segments = 8
	mi.mesh = t
	mi.material_override = m
	mi.position = pos
	return mi


static func body_for(node: Node3D, shape: Shape3D, kind: String, id: Variant, offset := Vector3.ZERO) -> StaticBody3D:
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = offset
	b.add_child(cs)
	b.set_meta("kind", kind)
	b.set_meta("id", id)
	node.add_child(b)
	return b


func _build_environment() -> void:
	var we := WorldEnvironment.new()
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color("07080d")
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color("4a5577")
	_env.ambient_light_energy = 1.1
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.glow_enabled = true
	_env.glow_intensity = 0.9
	_env.glow_bloom = 0.08
	_env.glow_hdr_threshold = 0.9
	_env.fog_enabled = true
	_env.fog_light_color = Color("140c22")
	_env.fog_density = 0.012
	we.environment = _env
	add_child(we)
	var moon := DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-55, -35, 0)
	moon.light_color = Color("9fb4ff")
	moon.light_energy = 1.1
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 60.0
	add_child(moon)


func _build_floor() -> void:
	var floor_mat := mat(Color("262a35"), Color.BLACK, 0.0, 0.4, 0.7)
	add_child(box(Vector3(70, 0.4, 70), floor_mat, Vector3(0, -0.2, 0)))
	# plating seams
	var seam := mat(Color("0d0f14"))
	for i in range(-5, 6):
		add_child(box(Vector3(70, 0.02, 0.06), seam, Vector3(0, 0.005, i * 6.0)))
		add_child(box(Vector3(0.06, 0.02, 70), seam, Vector3(i * 6.0, 0.005, 0)))
	# the walkway the pads stand on, with a hard-light strip
	var walk := ring(Economy.PAD_RADIUS - 1.0, Economy.PAD_RADIUS + 1.0, mat(STEEL, Color.BLACK, 0.0, 0.6, 0.5))
	walk.scale = Vector3(1, 0.04, 1)
	walk.position.y = 0.02
	add_child(walk)
	var strip := ring(Economy.PAD_RADIUS + 0.95, Economy.PAD_RADIUS + 1.05, mat(BLUE, BLUE, 2.0))
	strip.scale = Vector3(1, 0.05, 1)
	strip.position.y = 0.05
	add_child(strip)
	# foundry pillars and lamps round the edge
	var pillar := mat(Color("22262f"), Color.BLACK, 0.0, 0.4, 0.6)
	var lamp := mat(Color("ffd9a0"), Color("ffb860"), 3.0)
	for i in 10:
		var a := TAU * i / 10.0 + 0.3
		var p := Vector3(sin(a) * 15.5, 0, cos(a) * 15.5)
		if p.z > -2.0:
			continue   # pillars only at the back: keep the view open
		add_child(box(Vector3(1.0, 9.0, 1.0), pillar, p + Vector3(0, 4.5, 0)))
		add_child(box(Vector3(0.5, 0.25, 0.5), lamp, p + Vector3(0, 6.5, 0) - p.normalized() * 0.6))
		var l := OmniLight3D.new()
		l.light_color = Color("ffb860")
		l.light_energy = 0.8
		l.omni_range = 7.0
		l.position = p + Vector3(0, 6.0, 0) - p.normalized() * 1.2
		add_child(l)
	# the city beyond the foundry, lit windows in the dark
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var tower := mat(Color("0e1016"))
	var win := mat(Color("ffcf85"), Color("ffc070"), 1.6)
	var win_b := mat(Color("9fd0ff"), Color("7fb8ff"), 1.6)
	for i in 34:
		var a := deg_to_rad(rng.randf_range(-120.0, 120.0)) + PI
		var r := rng.randf_range(30.0, 46.0)
		var h := rng.randf_range(6.0, 22.0)
		var w := rng.randf_range(3.0, 6.0)
		var p := Vector3(sin(a) * r, h / 2.0, cos(a) * r)
		var t := box(Vector3(w, h, w), tower, p)
		t.rotation.y = rng.randf() * PI
		add_child(t)
		for k in rng.randi_range(2, 6):
			var wp := Vector3(rng.randf_range(-w / 2.5, w / 2.5), rng.randf_range(-h / 2.5, h / 2.5), w / 2.0 + 0.01)
			t.add_child(box(Vector3(0.5, 0.35, 0.05), win if rng.randf() < 0.7 else win_b, wp))


func _build_fracture() -> void:
	# black glass pooled round the shard, and glowing cracks running out of it
	var pool := cyl(2.6, 2.9, 0.12, mat(Color("0a0610"), Color.BLACK, 0.0, 0.9, 0.08), Vector3(0, 0.06, 0), 7)
	add_child(pool)
	var crack := mat(HIVE, HIVE, 4.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 9:
		var a := TAU * i / 9.0 + rng.randf_range(-0.2, 0.2)
		var p := Vector2(sin(a), cos(a)) * 2.2
		var dir := a
		for seg in rng.randi_range(2, 4):
			var len := rng.randf_range(0.8, 1.8)
			dir += rng.randf_range(-0.5, 0.5)
			var d := Vector2(sin(dir), cos(dir))
			var mid := p + d * len / 2.0
			var c := box(Vector3(0.09 - seg * 0.015, 0.03, len), crack, Vector3(mid.x, 0.02, mid.y))
			c.rotation.y = dir
			add_child(c)
			p += d * len
	var glow := OmniLight3D.new()
	glow.light_color = VIOLET
	glow.light_energy = 2.5
	glow.omni_range = 7.0
	glow.position = Vector3(0, 0.6, 0)
	add_child(glow)


func _build_shard() -> void:
	shard = Node3D.new()
	add_child(shard)
	_shard_mat = mat(Color(0.12, 0.05, 0.2, 0.92), VIOLET, 1.2, 0.3, 0.05)
	_shard_mat.rim_enabled = true
	_shard_mat.rim = 0.6
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var main := cyl(0.0, 0.95, 4.4, _shard_mat, Vector3(0, 2.0, 0), 6)
	main.rotation_degrees = Vector3(4, 10, -6)
	shard.add_child(main)
	for i in 6:
		var a := TAU * i / 6.0 + 0.4
		var h := rng.randf_range(1.2, 2.6)
		var c := cyl(0.0, rng.randf_range(0.3, 0.55), h, _shard_mat, Vector3(sin(a) * 1.0, h * 0.38, cos(a) * 1.0), 6)
		c.rotation = Vector3(cos(a) * 0.45, rng.randf() * PI, -sin(a) * 0.45)
		shard.add_child(c)
	_shard_light = OmniLight3D.new()
	_shard_light.light_color = VIOLET
	_shard_light.light_energy = 1.5
	_shard_light.omni_range = 9.0
	_shard_light.position = Vector3(0, 3.0, 0)
	shard.add_child(_shard_light)
	var shape := CylinderShape3D.new()
	shape.radius = 1.5
	shape.height = 4.6
	body_for(shard, shape, "shard", "", Vector3(0, 2.3, 0))


func _build_pad(id: String) -> void:
	var p2 := Economy.pad_pos(id)
	var root := Node3D.new()
	root.position = Vector3(p2.x, 0, p2.y)
	add_child(root)
	root.look_at(Vector3(0, 0, 0) + Vector3(0, 0, 0.001), Vector3.UP)
	root.rotate_y(PI)   # models face the shard with +z
	root.add_child(cyl(1.35, 1.45, 0.2, mat(Color("1d212b"), Color.BLACK, 0.0, 0.7, 0.4), Vector3(0, 0.1, 0), 32))
	var ring_mat := mat(Color(0.3, 0.33, 0.4), Color(0.3, 0.33, 0.4), 0.4)
	var r := ring(1.25, 1.38, ring_mat, Vector3(0, 0.21, 0))
	r.scale = Vector3(1, 0.3, 1)
	root.add_child(r)
	var model := _make_model(id)
	model.visible = false
	root.add_child(model)
	var label := Label3D.new()
	label.text = Economy.machine(id).name
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 40
	label.outline_size = 10
	label.pixel_size = 0.008
	label.modulate = Color(0.8, 0.85, 1.0, 0.85)
	label.position = Vector3(0, 0.5, 1.75)   # on the shard side of the pad
	label.no_depth_test = true
	root.add_child(label)
	var count_label := Label3D.new()
	count_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	count_label.font_size = 56
	count_label.outline_size = 12
	count_label.pixel_size = 0.008
	count_label.modulate = CYAN
	count_label.position = Vector3(0, 3.3, 0)
	count_label.no_depth_test = true
	root.add_child(count_label)
	var crack_light := OmniLight3D.new()
	crack_light.light_color = Color("ff3d6e")
	crack_light.light_energy = 0.0
	crack_light.omni_range = 4.0
	crack_light.position = Vector3(0, 1.5, 0)
	root.add_child(crack_light)
	var shape := CylinderShape3D.new()
	shape.radius = 1.5
	shape.height = 3.0
	body_for(root, shape, "pad", id, Vector3(0, 1.5, 0))
	pads[id] = {"root": root, "ring_mat": ring_mat, "model": model, "label": label, "count_label": count_label,
		"crack_light": crack_light, "shown": 0, "pop": 0.0}


## One model per machine, built from primitives. Moving parts are tagged with
## metadata that _animate reads.
func _make_model(id: String) -> Node3D:
	var m := Node3D.new()
	var steel := mat(Color("7a8496"), Color.BLACK, 0.0, 0.7, 0.35)
	var dark := mat(Color("4a5160"), Color.BLACK, 0.0, 0.5, 0.5)
	var hard := mat(Color(0.5, 0.75, 1.0, 0.85), BLUE, 3.0)
	var glow_c := mat(CYAN, CYAN, 3.0)
	match id:
		"cutter":
			m.add_child(box(Vector3(1.7, 0.7, 0.9), dark, Vector3(0, 0.55, 0)))
			m.add_child(box(Vector3(1.0, 0.25, 0.6), mat(Color(0.25, 0.1, 0.4, 0.9), VIOLET, 0.8), Vector3(-0.2, 1.02, 0)))
			var saw := cyl(0.42, 0.42, 0.04, glow_c, Vector3(0.45, 1.15, 0), 20)
			saw.rotation_degrees = Vector3(90, 0, 0)
			saw.set_meta("spin", Vector3(0, 14, 0))
			m.add_child(saw)
		"drone":
			m.add_child(cyl(0.5, 0.7, 0.5, dark, Vector3(0, 0.45, 0)))
			m.add_child(ring(0.45, 0.55, glow_c, Vector3(0, 0.72, 0)))
			for i in 8:
				var d := Node3D.new()
				d.add_child(ball(0.2, steel))
				d.add_child(ball(0.08, glow_c, Vector3(0, 0, 0.18)))
				for k in 4:
					var a := TAU * k / 4.0 + PI / 4.0
					var rotor := cyl(0.13, 0.13, 0.02, mat(Color(0.6, 0.8, 1.0, 0.5)), Vector3(sin(a) * 0.28, 0.1, cos(a) * 0.28), 10)
					d.add_child(rotor)
				d.set_meta("drone", i)
				d.visible = false
				m.add_child(d)
		"kiln":
			m.add_child(cyl(0.85, 1.0, 1.9, dark, Vector3(0, 1.05, 0)))
			var band := cyl(0.87, 0.87, 0.35, mat(Color("ff9a3d"), Color("ff7a2d"), 3.0), Vector3(0, 1.2, 0))
			band.set_meta("pulse", 3.0)
			m.add_child(band)
			m.add_child(cyl(0.2, 0.25, 1.4, steel, Vector3(0.5, 2.5, -0.3)))
		"press":
			m.add_child(box(Vector3(0.25, 2.6, 0.25), steel, Vector3(-0.8, 1.3, 0)))
			m.add_child(box(Vector3(0.25, 2.6, 0.25), steel, Vector3(0.8, 1.3, 0)))
			m.add_child(box(Vector3(2.0, 0.3, 0.6), steel, Vector3(0, 2.6, 0)))
			m.add_child(box(Vector3(1.3, 0.25, 1.0), hard, Vector3(0, 0.35, 0)))
			var ram := box(Vector3(1.3, 0.5, 1.0), dark, Vector3(0, 1.8, 0))
			ram.set_meta("press", true)
			m.add_child(ram)
		"loom":
			m.add_child(box(Vector3(0.3, 3.0, 0.3), steel, Vector3(-1.0, 1.5, 0)))
			m.add_child(box(Vector3(0.3, 3.0, 0.3), steel, Vector3(1.0, 1.5, 0)))
			m.add_child(box(Vector3(2.4, 0.3, 0.4), steel, Vector3(0, 3.0, 0)))
			for i in 5:
				var th := box(Vector3(0.05, 2.6, 0.05), hard, Vector3(-0.8 + i * 0.4, 1.6, 0))
				th.set_meta("thread", i)
				m.add_child(th)
			var panel := box(Vector3(1.8, 1.0, 0.06), mat(Color(0.4, 0.7, 1.0, 0.45), BLUE, 1.5), Vector3(0, 0.9, 0.25))
			m.add_child(panel)
		"forge":
			m.add_child(box(Vector3(1.3, 3.4, 1.3), dark, Vector3(0, 1.7, 0)))
			m.add_child(box(Vector3(1.4, 0.3, 1.4), steel, Vector3(0, 3.45, 0)))
			var rg := ring(0.95, 1.1, glow_c, Vector3(0, 2.2, 0))
			rg.set_meta("spin", Vector3(1.2, 0.0, 0.6))
			m.add_child(rg)
			var beam := cyl(0.12, 0.12, 14.0, mat(Color(0.5, 0.8, 1.0, 0.35), BLUE, 2.5), Vector3(0, 10.6, 0), 8)
			beam.set_meta("pulse", 1.5)
			m.add_child(beam)
		"spire":
			var ob := cyl(0.0, 0.8, 5.5, mat(Color(0.3, 0.5, 0.9, 0.9), BLUE, 1.2, 0.4, 0.1), Vector3(0, 2.75, 0), 4)
			m.add_child(ob)
			for i in 4:
				var o := cyl(0.0, 0.22, 0.7, glow_c, Vector3.ZERO, 4)
				o.set_meta("orbit", i)
				m.add_child(o)
			var top := OmniLight3D.new()
			top.light_color = BLUE
			top.light_energy = 2.0
			top.omni_range = 6.0
			top.position = Vector3(0, 5.0, 0)
			m.add_child(top)
	return m


func _build_turret(i: int) -> void:
	var p: Vector2 = Economy.TURRET_PADS[i]
	var t := Node3D.new()
	t.position = Vector3(p.x, 0, p.y)
	t.visible = false
	add_child(t)
	t.add_child(cyl(0.55, 0.7, 0.4, mat(Color("1d212b"), Color.BLACK, 0.0, 0.7, 0.4), Vector3(0, 0.2, 0)))
	t.add_child(cyl(0.18, 0.25, 1.2, mat(Color("3a404d"), Color.BLACK, 0.0, 0.8, 0.35), Vector3(0, 1.0, 0)))
	var head := Node3D.new()
	head.position = Vector3(0, 1.7, 0)
	head.name = "Head"
	t.add_child(head)
	head.add_child(box(Vector3(0.6, 0.4, 0.7), mat(Color("2c313c"), Color.BLACK, 0.0, 0.8, 0.3)))
	var barrel := cyl(0.07, 0.09, 0.8, mat(CYAN, CYAN, 3.0), Vector3(0, 0, 0.6), 8)
	barrel.rotation_degrees = Vector3(90, 0, 0)
	head.add_child(barrel)
	turret_nodes.append(t)
	var beam := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.05
	bm.bottom_radius = 0.05
	bm.height = 1.0
	bm.radial_segments = 6
	beam.mesh = bm
	beam.material_override = mat(Color(0.6, 0.85, 1.0, 0.9), BLUE, 6.0)
	beam.visible = false
	add_child(beam)
	_turret_beams.append(beam)


func _build_flare() -> void:
	_flare_node = Node3D.new()
	_flare_node.visible = false
	add_child(_flare_node)
	var gold := mat(Color("ffe08a"), Color("ffd060"), 5.0)
	var up := cyl(0.0, 0.4, 0.6, gold, Vector3(0, 0.3, 0), 4)
	var down := cyl(0.4, 0.0, 0.6, gold, Vector3(0, -0.3, 0), 4)
	var gem := Node3D.new()
	gem.name = "Gem"
	gem.add_child(up)
	gem.add_child(down)
	_flare_node.add_child(gem)
	var halo := ring(0.6, 0.7, mat(Color(1, 0.9, 0.6, 0.7), Color("ffd060"), 3.0))
	halo.name = "Halo"
	_flare_node.add_child(halo)
	var l := OmniLight3D.new()
	l.light_color = Color("ffd060")
	l.light_energy = 2.5
	l.omni_range = 5.0
	_flare_node.add_child(l)
	var shape := SphereShape3D.new()
	shape.radius = 0.9
	body_for(_flare_node, shape, "flare", "")


func _build_effects() -> void:
	for i in 24:
		var lb := Label3D.new()
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lb.font_size = 64
		lb.outline_size = 14
		lb.pixel_size = 0.007
		lb.no_depth_test = true
		lb.visible = false
		var f: Font = load("res://fonts/Inter-Bold.otf")
		lb.font = f
		add_child(lb)
		_numbers.append(lb)
	var chip_mesh := BoxMesh.new()
	chip_mesh.size = Vector3(0.09, 0.09, 0.14)
	for i in 6:
		var p := _particles(chip_mesh, mat(CYAN, CYAN, 4.0), 14, 0.7)
		p.position = Vector3(0, 2.2, 0)
		_chips.append(p)
	var burst_mesh := BoxMesh.new()
	burst_mesh.size = Vector3(0.12, 0.12, 0.12)
	for i in 6:
		_bursts.append(_particles(burst_mesh, mat(Color("5b3a7a"), HIVE, 2.5), 22, 0.8))
	var pm := BoxMesh.new()
	pm.size = Vector3(0.14, 0.14, 0.14)
	var pmat := mat(CYAN, CYAN, 4.0)
	for i in 90:
		var mi := MeshInstance3D.new()
		mi.mesh = pm
		mi.material_override = pmat
		mi.visible = false
		add_child(mi)
		_pulses.append(mi)
		_pulse_data.append({})


func _particles(mesh: Mesh, m: Material, amount: int, life: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = mesh
	p.material_override = m
	p.amount = amount
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 1.0
	p.emitting = false
	p.direction = Vector3(0, 1, 0)
	p.spread = 80.0
	p.initial_velocity_min = 3.0
	p.initial_velocity_max = 6.5
	p.gravity = Vector3(0, -14, 0)
	p.angular_velocity_min = -720.0
	p.angular_velocity_max = 720.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	add_child(p)
	return p


func _build_camera() -> void:
	camera = Camera3D.new()
	camera.fov = 50.0
	camera.h_offset = 3.4   # the shop panel covers the right of the screen
	add_child(camera)
	_place_camera()


func _place_camera() -> void:
	var yaw := deg_to_rad(_cam_yaw + sin(_t * 0.07) * 2.0)
	var pitch := deg_to_rad(_cam_pitch)
	var at := Vector3(0, 1.2, 0.5)
	var off := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * _cam_dist
	var shake := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * _shake * 0.25
	camera.look_at_from_position(at + off + shake, at + shake)


func orbit(dx: float, dy: float) -> void:
	_cam_yaw -= dx * 0.25
	_cam_pitch = clampf(_cam_pitch + dy * 0.2, 20.0, 80.0)


func zoom(f: float) -> void:
	_cam_dist = clampf(_cam_dist * f, 11.0, 34.0)


# ------------------------------------------------------------------ queries

## What is under a screen position: {kind: shard|pad|crawler|flare, id} or {}.
func pick(screen: Vector2) -> Dictionary:
	var from := camera.project_ray_origin(screen)
	var to := from + camera.project_ray_normal(screen) * 200.0
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collide_with_areas = false
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return {}
	var c: Object = hit.collider
	if c.has_meta("kind"):
		return {"kind": c.get_meta("kind"), "id": c.get_meta("id"), "pos": hit.position}
	return {}


func screen_of(p: Vector3) -> Vector2:
	return camera.unproject_position(p)


# ------------------------------------------------------------------ effects

func float_number(text: String, at: Vector3, color := CYAN, big := false) -> void:
	var lb := _numbers[_number_i]
	_number_i = (_number_i + 1) % _numbers.size()
	lb.text = text
	lb.modulate = color
	lb.font_size = 76 if big else 60
	lb.position = at + Vector3(randf_range(-0.4, 0.4), 0, randf_range(-0.2, 0.2))
	lb.visible = true
	lb.set_meta("age", 0.0)


func shard_hit(crit: bool) -> void:
	_shard_bounce = 1.0
	var p := _chips[_chip_i]
	_chip_i = (_chip_i + 1) % _chips.size()
	p.position = Vector3(randf_range(-0.6, 0.6), randf_range(1.6, 3.2), randf_range(0.4, 0.9))
	p.restart()
	p.emitting = true
	if crit:
		_shake = 1.0


func burst(at: Vector3) -> void:
	var p := _bursts[_burst_i]
	_burst_i = (_burst_i + 1) % _bursts.size()
	p.position = at
	p.restart()
	p.emitting = true


func pop_pad(id: String) -> void:
	pads[id].pop = 1.0


func turret_fire(t: int, target: Vector2) -> void:
	var tn := turret_nodes[t]
	var from := tn.position + Vector3(0, 1.7, 0)
	var to := Vector3(target.x, 0.4, target.y)
	var head: Node3D = tn.get_node("Head")
	head.look_at(Vector3(to.x, from.y, to.z) + Vector3(0.001, 0, 0), Vector3.UP)
	head.rotate_y(PI)
	var beam := _turret_beams[t]
	var mid := (from + to) / 2.0
	var len := from.distance_to(to)
	beam.position = mid
	beam.look_at(to + Vector3(0.0001, 0, 0), Vector3.UP)
	beam.rotate_object_local(Vector3.RIGHT, PI / 2.0)
	beam.scale = Vector3(1, len, 1)
	beam.visible = true
	beam.set_meta("age", 0.0)


# ------------------------------------------------------------------ per frame

func sync(e, dt: float) -> void:
	_t += dt
	_shake = maxf(_shake - dt * 3.0, 0.0)
	_place_camera()
	# the shard: bounces on a click, glows from Hive violet to Sentinel blue with the combo
	_shard_bounce = maxf(_shard_bounce - dt * 6.0, 0.0)
	var sq := sin(_shard_bounce * PI) * 0.06
	shard.scale = Vector3(1.0 + sq, 1.0 - sq * 1.4, 1.0 + sq)
	shard.rotation.y += dt * 0.05
	_combo_glow = lerpf(_combo_glow, e.combo / 20.0, dt * 6.0)
	var glow_col := VIOLET.lerp(BLUE, _combo_glow)
	if e.frenzy > 0.0:
		glow_col = glow_col.lerp(Color("ffd060"), 0.5 + 0.3 * sin(_t * 8.0))
	_shard_mat.emission = glow_col
	_shard_mat.emission_energy_multiplier = 0.9 + _combo_glow * 1.1 + _shard_bounce * 0.8
	_shard_light.light_color = glow_col
	_shard_light.light_energy = 1.5 + _combo_glow * 2.0 + _shard_bounce
	_sync_pads(e, dt)
	_sync_crawlers(e, dt)
	_sync_turrets(e, dt)
	_sync_flare(e, dt)
	_sync_effects(e, dt)


func _sync_pads(e, dt: float) -> void:
	for m in Economy.MACHINES:
		var id: String = m.id
		var p: Dictionary = pads[id]
		var n: int = e.counts[id]
		var cracked: int = e.cracked[id]
		var model: Node3D = p.model
		var root: Node3D = p.root
		root.visible = e.unlocked(id) or n > 0
		if n > 0 and not model.visible:
			model.visible = true
			p.pop = 1.0
		elif n == 0 and model.visible:
			model.visible = false
		p.pop = maxf(p.pop - dt * 3.0, 0.0)
		var s := 1.0 + sin(p.pop * PI) * 0.18
		model.scale = Vector3(s, s, s)
		var lb: Label3D = p.count_label
		lb.text = "" if n == 0 else ("x%d" % n if cracked == 0 else "x%d  (%d cracked)" % [n, cracked])
		lb.modulate = CYAN if cracked == 0 else Color("ff6b8e")
		var ring_mat: StandardMaterial3D = p.ring_mat
		var col := Color(0.3, 0.33, 0.4)
		var energy := 0.4
		if cracked > 0:
			col = Color("ff3d6e")
			energy = 2.0 + 1.5 * sin(_t * 9.0)
		elif n > 0:
			col = BLUE
			energy = 2.0
		elif e.glass >= e.cost(id):
			col = CYAN
			energy = 1.5 + sin(_t * 4.0)
		ring_mat.emission = col
		ring_mat.albedo_color = col
		ring_mat.emission_energy_multiplier = energy
		var cl: OmniLight3D = p.crack_light
		cl.light_energy = (1.5 + sin(_t * 11.0)) if cracked > 0 else 0.0
		# a cracked machine sags and stops
		var working: bool = n > cracked
		model.rotation.z = lerpf(model.rotation.z, 0.0 if working or n == 0 else 0.12, dt * 4.0)
		if n > 0:
			_animate(model, id, n, working, dt)


func _animate(model: Node3D, id: String, n: int, working: bool, dt: float) -> void:
	var speed := 1.0 if working else 0.0
	for c in model.get_children():
		if c.has_meta("spin"):
			var v: Vector3 = c.get_meta("spin")
			c.rotate_object_local(Vector3.UP, v.y * dt * speed)
			c.rotation.x += v.x * dt * speed
			c.rotation.z += v.z * dt * speed
		if c.has_meta("pulse") and c is MeshInstance3D:
			var mm: StandardMaterial3D = c.material_override
			mm.emission_energy_multiplier = (float(c.get_meta("pulse")) * (0.7 + 0.3 * sin(_t * 3.0))) if working else 0.2
		if c.has_meta("press"):
			c.position.y = 1.8 - (absf(sin(_t * 2.2)) * 1.1 if working else 0.0)
		if c.has_meta("thread"):
			var i: int = c.get_meta("thread")
			c.position.x = -0.8 + i * 0.4 + sin(_t * 3.0 + i) * 0.15 * speed
		if c.has_meta("orbit"):
			var i: int = c.get_meta("orbit")
			var a := _t * 1.3 * speed + TAU * i / 4.0
			c.position = Vector3(sin(a) * 1.4, 3.0 + sin(_t * 2.0 + i) * 0.5, cos(a) * 1.4)
			c.rotation.y += dt * 3.0
		if c.has_meta("drone"):
			var i: int = c.get_meta("drone")
			c.visible = i < n
			if c.visible:
				# drones fly between the pad and the shard, each on its own loop
				var ph := _t * (0.5 + 0.07 * i) * speed + i * 1.7
				var reach := 1.5 + 2.2 * (0.5 + 0.5 * sin(ph))
				var side := sin(ph * 1.7 + i) * 1.4
				var h := 1.6 + 0.6 * sin(ph * 2.3 + i) if working else 0.7 + 0.1 * i
				c.position = Vector3(side, h, reach if working else 0.0)


func _sync_crawlers(e, dt: float) -> void:
	var alive := {}
	for c in e.crawlers:
		alive[c.id] = true
		var node: Node3D = _crawler_nodes.get(c.id)
		if node == null:
			node = _make_crawler(c.grunt)
			node.get_child(0).set_meta("id", c.id)
			_crawler_nodes[c.id] = node
			add_child(node)
			node.position = Vector3(c.pos.x, -0.6, c.pos.y)
		var target := Vector3(c.pos.x, 0.0, c.pos.y)
		var step := absf(sin(_t * 11.0 + c.id)) * 0.12
		node.position = node.position.lerp(target, minf(dt * 12.0, 1.0)) + Vector3(0, 0, 0)
		node.position.y = lerpf(node.position.y, 0.32 + step, dt * 8.0)
		var goal: Vector2 = Economy.pad_pos(c.target)
		var dir := Vector3(goal.x - c.pos.x, 0, goal.y - c.pos.y)
		if dir.length() > 0.01:
			node.rotation.y = lerp_angle(node.rotation.y, atan2(dir.x, dir.z), dt * 8.0)
		var flash: bool = c.hit > 0.0
		var body: MeshInstance3D = node.get_node("Body")
		body.material_overlay = _hit_mat() if flash else null
		var s: float = (1.5 if c.grunt else 1.0) * (0.85 + 0.15 * c.hp / c.max_hp)
		node.scale = Vector3(s, s, s)
	for id in _crawler_nodes.keys():
		if not alive.has(id):
			_crawler_nodes[id].queue_free()
			_crawler_nodes.erase(id)


var _hit_material: StandardMaterial3D
func _hit_mat() -> StandardMaterial3D:
	if _hit_material == null:
		_hit_material = mat(Color(1, 1, 1, 0.8), Color.WHITE, 4.0)
	return _hit_material


func _make_crawler(grunt: bool) -> Node3D:
	var n := Node3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.75   # bigger than the body: easy to click
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = shape
	b.add_child(cs)
	b.set_meta("kind", "crawler")
	n.add_child(b)
	var col := Color("3a2450") if grunt else Color("5b3a7a")
	var body := ball(0.35, mat(Color(col, 0.95), VIOLET, 1.6, 0.4, 0.1))
	body.name = "Body"
	body.scale = Vector3(1.1, 0.75, 1.5)
	n.add_child(body)
	var spike := mat(HIVE, HIVE, 5.0)
	for i in 3:
		var sp := cyl(0.0, 0.12, 0.55, spike, Vector3(0, 0.34, -0.25 + i * 0.22), 4)
		sp.rotation_degrees = Vector3(-30, 0, 0)
		n.add_child(sp)
	var eye := mat(Color("ffb0ff"), Color("ff7ae0"), 5.0)
	n.add_child(ball(0.06, eye, Vector3(-0.12, 0.08, 0.48)))
	n.add_child(ball(0.06, eye, Vector3(0.12, 0.08, 0.48)))
	for side in [-1, 1]:
		for k in 3:
			var leg := box(Vector3(0.45, 0.05, 0.05), mat(Color("2a1838")), Vector3(side * 0.42, -0.15, -0.2 + k * 0.22))
			leg.rotation_degrees = Vector3(0, 0, side * -25)
			n.add_child(leg)
	return n


func _sync_turrets(e, dt: float) -> void:
	for i in turret_nodes.size():
		var t := turret_nodes[i]
		if i < e.turrets and not t.visible:
			t.visible = true
			t.scale = Vector3(0.01, 0.01, 0.01)
		if t.visible:
			t.scale = t.scale.lerp(Vector3.ONE, minf(dt * 8.0, 1.0))
		t.visible = i < e.turrets
	for b in _turret_beams:
		if b.visible:
			var age: float = b.get_meta("age") + dt
			b.set_meta("age", age)
			var mm: StandardMaterial3D = b.material_override
			mm.albedo_color.a = clampf(1.0 - age / 0.15, 0.0, 1.0)
			if age > 0.15:
				b.visible = false


func _sync_flare(e, dt: float) -> void:
	if e.flare.is_empty():
		_flare_node.visible = false
		return
	_flare_node.visible = true
	var p: Vector3 = e.flare.pos
	_flare_node.position = p + Vector3(0, sin(_t * 2.5) * 0.25, 0)
	var gem: Node3D = _flare_node.get_node("Gem")
	gem.rotation.y += dt * 2.5
	var halo: Node3D = _flare_node.get_node("Halo")
	var hs := 1.0 + 0.25 * sin(_t * 5.0)
	halo.scale = Vector3(hs, hs, hs)
	halo.rotation.x = 0.4
	var ttl: float = e.flare.ttl
	_flare_node.scale = Vector3.ONE * (clampf(ttl / 1.5, 0.2, 1.0))


func _sync_effects(e, dt: float) -> void:
	for lb in _numbers:
		if lb.visible:
			var age: float = lb.get_meta("age") + dt
			lb.set_meta("age", age)
			lb.position.y += dt * 1.6
			lb.modulate.a = clampf(1.3 - age, 0.0, 1.0)
			if age > 1.3:
				lb.visible = false
	# glass pulses: cyan sparks flying from the shard to each working machine
	for m in Economy.MACHINES:
		var id: String = m.id
		var working: int = e.counts[id] - e.cracked[id]
		if working <= 0:
			continue
		var rate := minf(0.6 + log(1.0 + working) * 1.2, 5.0)
		_pulse_acc[id] = _pulse_acc.get(id, 0.0) + dt * rate
		while _pulse_acc[id] >= 1.0:
			_pulse_acc[id] -= 1.0
			_spawn_pulse(id)
	for i in _pulses.size():
		var d := _pulse_data[i]
		if d.is_empty():
			continue
		d.t += dt / 0.9
		var mi := _pulses[i]
		if d.t >= 1.0:
			mi.visible = false
			_pulse_data[i] = {}
			continue
		var a: Vector3 = d.a
		var b: Vector3 = d.b
		var pos := a.lerp(b, d.t)
		pos.y += sin(d.t * PI) * 1.8
		mi.position = pos
		mi.rotation += Vector3(dt * 5.0, dt * 7.0, 0)


func _spawn_pulse(id: String) -> void:
	for i in _pulses.size():
		if _pulse_data[i].is_empty():
			var p2 := Economy.pad_pos(id)
			var start := Vector3(randf_range(-0.6, 0.6), randf_range(1.0, 3.0), randf_range(-0.6, 0.6))
			_pulse_data[i] = {"a": start, "b": Vector3(p2.x, 1.0, p2.y), "t": 0.0}
			_pulses[i].visible = true
			_pulses[i].position = start
			return
