## Builds one arena from primitives: floor, walls, cover, lights, the fractures
## the Hive comes out of, and a navigation mesh baked from it all.
extends Node3D

const Campaign := preload("res://scripts/campaign.gd")

const HIVE := Color("b36cff")
const VIOLET := Color("8f4dd6")

var spawns: Array[Vector3] = []
var player_start := Vector3(0, 1, 0)
var region: NavigationRegion3D
var env: Environment
var sun: DirectionalLight3D
var def: Dictionary
var _rng := RandomNumberGenerator.new()
var _mats := {}


func build(index: int, shadows: bool) -> void:
	def = Campaign.LEVELS[index]
	_rng.seed = 1234 + index
	region = NavigationRegion3D.new()
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.agent_radius = 0.5
	nm.agent_height = 2.0
	nm.agent_max_climb = 0.5
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	region.navigation_mesh = nm
	add_child(region)
	_environment(shadows)
	match str(def.id):
		"yard":
			_yard()
		"docks":
			_docks()
		"foundry":
			_foundry()
		"heart":
			_heart()
	for s in spawns:
		_fracture_mark(s)
	region.bake_navigation_mesh(false)


# ------------------------------------------------------------------ helpers

func mat(key: String, albedo: Color, emission := Color.BLACK, energy := 0.0, rough := 0.8, metal := 0.1) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.roughness = rough
	m.metallic = metal
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = energy
	if albedo.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mats[key] = m
	return m


## A solid block: a mesh and a collider, part of the navigation geometry.
func block(pos: Vector3, size: Vector3, m: Material, rot_y := 0.0) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.position = pos
	b.rotation.y = rot_y
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	b.add_child(mi)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	region.add_child(b)
	return b


func pillar(pos: Vector3, r: float, h: float, m: Material, sides := 12) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.position = pos + Vector3(0, h / 2.0, 0)
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = sides
	mi.mesh = cm
	mi.material_override = m
	b.add_child(mi)
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = r
	sh.height = h
	cs.shape = sh
	b.add_child(cs)
	region.add_child(b)
	return b


## Decoration only: no collider, not walkable geometry.
func deco(pos: Vector3, size: Vector3, m: Material, rot_y := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	mi.rotation.y = rot_y
	add_child(mi)
	return mi


func lamp(pos: Vector3, color: Color, energy := 2.0, range_m := 14.0) -> void:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = color
	l.light_energy = energy
	l.omni_range = range_m
	l.omni_attenuation = 1.2
	add_child(l)
	deco(pos + Vector3(0, 0.15, 0), Vector3(0.5, 0.18, 0.5), mat("lamp" + color.to_html(), color, color, 4.0))


func floor_and_walls(w: float, d: float, floor_m: Material, wall_m: Material, wall_h := 6.0) -> void:
	block(Vector3(0, -0.5, 0), Vector3(w + 4, 1, d + 4), floor_m)
	block(Vector3(0, wall_h / 2.0, -d / 2.0 - 0.5), Vector3(w + 2, wall_h, 1), wall_m)
	block(Vector3(0, wall_h / 2.0, d / 2.0 + 0.5), Vector3(w + 2, wall_h, 1), wall_m)
	block(Vector3(-w / 2.0 - 0.5, wall_h / 2.0, 0), Vector3(1, wall_h, d + 2), wall_m)
	block(Vector3(w / 2.0 + 0.5, wall_h / 2.0, 0), Vector3(1, wall_h, d + 2), wall_m)
	# a strip of hard-light along the top of every wall
	var strip := mat("strip", Color("3d8bff"), Color("3d8bff"), 2.5)
	for z in [-d / 2.0, d / 2.0]:
		deco(Vector3(0, wall_h + 0.05, z), Vector3(w, 0.1, 0.3), strip)
	for x in [-w / 2.0, w / 2.0]:
		deco(Vector3(x, wall_h + 0.05, 0), Vector3(0.3, 0.1, d), strip)


func crate(pos: Vector3, s := 1.2) -> void:
	block(pos + Vector3(0, s / 2.0, 0), Vector3(s, s, s), mat("crate", Color("5a4a3a"), Color.BLACK, 0.0, 0.9), _rng.randf() * 0.4)


func _environment(shadows: bool) -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = def.sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(def.sky).lightened(0.35)
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.8
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.0
	env.fog_enabled = true
	env.fog_light_color = def.fog
	env.fog_density = 0.018
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.light_color = Color("b8c4ff")
	sun.light_energy = 0.9
	sun.shadow_enabled = shadows
	sun.directional_shadow_max_distance = 70.0
	add_child(sun)


func _fracture_mark(p: Vector3) -> void:
	var crack := mat("crack", HIVE, HIVE, 4.5)
	for i in 6:
		var a := TAU * i / 6.0 + _rng.randf_range(-0.3, 0.3)
		var len := _rng.randf_range(1.0, 2.4)
		var c := deco(p + Vector3(sin(a) * len / 2.0, 0.02, cos(a) * len / 2.0), Vector3(0.12, 0.03, len), crack, a)
		c.rotation.y = a
	var pool := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.2
	cm.height = 0.05
	cm.radial_segments = 7
	pool.mesh = cm
	pool.material_override = mat("pool", Color("0a0610"), VIOLET, 0.6, 0.1, 0.8)
	pool.position = p + Vector3(0, 0.03, 0)
	add_child(pool)
	var l := OmniLight3D.new()
	l.position = p + Vector3(0, 0.8, 0)
	l.light_color = VIOLET
	l.light_energy = 2.2
	l.omni_range = 7.0
	add_child(l)
	var motes := CPUParticles3D.new()
	var mm := BoxMesh.new()
	mm.size = Vector3(0.06, 0.06, 0.06)
	motes.mesh = mm
	motes.material_override = crack
	motes.amount = 16
	motes.lifetime = 2.5
	motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	motes.emission_sphere_radius = 1.0
	motes.direction = Vector3.UP
	motes.spread = 15.0
	motes.gravity = Vector3(0, 0.6, 0)
	motes.initial_velocity_min = 0.3
	motes.initial_velocity_max = 0.9
	motes.position = p + Vector3(0, 0.1, 0)
	add_child(motes)


# ------------------------------------------------------------------ the four arenas

func _yard() -> void:
	floor_and_walls(64, 64, mat("gravel", Color("2b2a2e")), mat("brick", Color("3a2c2a")))
	var rail := mat("rail", Color("5a5f68"), Color.BLACK, 0.0, 0.4, 0.8)
	var sleeper := mat("sleeper", Color("2a2018"))
	for x in [-14.0, -11.6, 11.6, 14.0]:
		deco(Vector3(x, 0.06, 0), Vector3(0.12, 0.12, 62), rail)
	for z in range(-30, 31, 2):
		deco(Vector3(-12.8, 0.02, z), Vector3(3.4, 0.05, 0.3), sleeper)
		deco(Vector3(12.8, 0.02, z), Vector3(3.4, 0.05, 0.3), sleeper)
	var cont := [mat("cont1", Color("7a2e22")), mat("cont2", Color("24506e")), mat("cont3", Color("5e6a2a"))]
	for p in [Vector3(-12.8, 1.3, -14), Vector3(12.8, 1.3, 10), Vector3(-12.8, 1.3, 16), Vector3(12.8, 1.3, -18),
			Vector3(-22, 1.3, 2), Vector3(22, 1.3, -4)]:
		block(p, Vector3(2.5, 2.6, 6.5) if absf(p.x) < 20 else Vector3(6.5, 2.6, 2.5), cont[_rng.randi() % 3])
	block(Vector3(12.8, 3.9, 10), Vector3(2.5, 2.6, 6.5), cont[0])   # a stacked one
	# the signal box in the middle, raised on legs
	var stone := mat("stone", Color("45403e"))
	block(Vector3(0, 2.0, 0), Vector3(5, 4, 5), stone)
	deco(Vector3(0, 4.6, 0), Vector3(6, 1.2, 6), mat("roof", Color("22252b")))
	deco(Vector3(0, 3.0, 2.51), Vector3(3.5, 1.0, 0.05), mat("win", Color("ffcf85"), Color("ffb060"), 2.0))
	for p in [Vector3(-6, 0, -6), Vector3(6, 0, -7), Vector3(-7, 0, 7), Vector3(7, 0, 6), Vector3(-20, 0, -20),
			Vector3(20, 0, 20), Vector3(-4, 0, 18), Vector3(5, 0, -20), Vector3(-24, 0, 12), Vector3(24, 0, -14)]:
		crate(p)
		if _rng.randf() < 0.5:
			crate(p + Vector3(1.3, 0, 0.2))
	for p in [Vector3(-26, 6.2, -26), Vector3(26, 6.2, -26), Vector3(-26, 6.2, 26), Vector3(26, 6.2, 26), Vector3(0, 6.2, -31), Vector3(0, 6.2, 31)]:
		lamp(p, def.lamp, 2.2, 22.0)
	spawns = [Vector3(-27, 0, -27), Vector3(27, 0, -27), Vector3(-27, 0, 0), Vector3(27, 0, 4), Vector3(0, 0, -27)]
	player_start = Vector3(0, 1, 22)


func _docks() -> void:
	var planks := mat("planks", Color("4a3c30"), Color.BLACK, 0.0, 0.85)
	floor_and_walls(64, 48, planks, mat("seawall", Color("2c3440")))
	for z in range(-23, 24, 2):
		deco(Vector3(0, 0.005, z), Vector3(64, 0.01, 0.06), mat("seam", Color("2a2018")))
	# the water beyond the north edge: the Hive climbs out of it
	var water := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(200, 60)
	water.mesh = pm
	water.material_override = mat("water", Color(0.05, 0.12, 0.2, 1.0), Color("1a3a5a"), 0.4, 0.05, 0.3)
	water.position = Vector3(0, -1.2, -55)
	add_child(water)
	var steel := mat("crane", Color("b08a2a"), Color.BLACK, 0.0, 0.5, 0.6)
	for x in [-18.0, 18.0]:
		block(Vector3(x - 2, 6, -16), Vector3(0.8, 12, 0.8), steel)
		block(Vector3(x + 2, 6, -16), Vector3(0.8, 12, 0.8), steel)
		deco(Vector3(x, 12.4, -18), Vector3(5, 0.8, 12), steel)
	for p in [Vector3(-8, 0, -6), Vector3(8, 0, -4), Vector3(0, 0, 6), Vector3(-20, 0, 6), Vector3(20, 0, 8),
			Vector3(-12, 0, 14), Vector3(13, 0, 15), Vector3(-26, 0, -6), Vector3(26, 0, -10)]:
		crate(p, 1.4)
		crate(p + Vector3(0, 1.4, 0), 1.2)
	var bollard := mat("bollard", Color("1e2128"), Color.BLACK, 0.0, 0.4, 0.7)
	for x in range(-28, 29, 7):
		pillar(Vector3(x, 0, -21), 0.35, 0.9, bollard)
	block(Vector3(0, 1.5, -10), Vector3(10, 3, 2.5), mat("shed", Color("38424e")))   # a ticket shed
	for p in [Vector3(-26, 6.2, -20), Vector3(26, 6.2, -20), Vector3(-26, 6.2, 20), Vector3(26, 6.2, 20), Vector3(0, 6.2, 23)]:
		lamp(p, def.lamp, 2.2, 22.0)
	spawns = [Vector3(-22, 0, -21), Vector3(-6, 0, -21), Vector3(10, 0, -21), Vector3(24, 0, -21), Vector3(-28, 0, 18)]
	player_start = Vector3(0, 1, 18)


func _foundry() -> void:
	floor_and_walls(56, 56, mat("plate", Color("2d3038"), Color.BLACK, 0.0, 0.6, 0.6), mat("fwall", Color("2a2422")), 9.0)
	var col := mat("column", Color("3e4250"), Color.BLACK, 0.0, 0.5, 0.6)
	for x in [-15.0, -5.0, 5.0, 15.0]:
		for z in [-15.0, -5.0, 5.0, 15.0]:
			block(Vector3(x, 4.5, z), Vector3(1.4, 9, 1.4), col)
	var furnace := mat("furnace", Color("2a2220"))
	var fire := mat("fire", Color("ff8a40"), Color("ff6a20"), 4.0)
	for p in [Vector3(-24, 0, -10), Vector3(-24, 0, 10), Vector3(24, 0, -10), Vector3(24, 0, 10)]:
		block(p + Vector3(0, 2, 0), Vector3(4, 4, 4), furnace)
		deco(p + Vector3(-signf(p.x) * 2.01, 1.4, 0), Vector3(0.05, 1.2, 2.4), fire)
		var l := OmniLight3D.new()
		l.position = p + Vector3(-signf(p.x) * 3.0, 1.5, 0)
		l.light_color = Color("ff7a30")
		l.light_energy = 2.5
		l.omni_range = 10.0
		add_child(l)
	for p in [Vector3(0, 0, 0), Vector3(-10, 0, 10), Vector3(10, 0, -10), Vector3(-10, 0, -10), Vector3(10, 0, 10)]:
		crate(p + Vector3(_rng.randf_range(-1.5, 1.5), 0, _rng.randf_range(-1.5, 1.5)), 1.3)
	# a dead glass shard from Shardworks, gone dark
	var shard := pillar(Vector3(0, 0, -22), 1.4, 5.0, mat("deadshard", Color(0.15, 0.06, 0.22), VIOLET, 0.5, 0.1, 0.3), 6)
	shard.rotation.z = 0.1
	for p in [Vector3(-20, 8.8, -20), Vector3(20, 8.8, -20), Vector3(-20, 8.8, 20), Vector3(20, 8.8, 20), Vector3(0, 8.8, 0)]:
		lamp(p, def.lamp, 2.0, 20.0)
	spawns = [Vector3(-25, 0, -25), Vector3(25, 0, -25), Vector3(-10, 0, -25), Vector3(10, 0, -25), Vector3(25, 0, 25), Vector3(-25, 0, 25)]
	player_start = Vector3(0, 1, 20)


func _heart() -> void:
	floor_and_walls(60, 60, mat("blackglass", Color("15101c"), Color.BLACK, 0.0, 0.2, 0.6), mat("hwall", Color("221a2c")), 7.0)
	# the great shard at the centre
	var shard_m := mat("bigshard", Color(0.2, 0.08, 0.3), VIOLET, 1.4, 0.1, 0.3)
	pillar(Vector3(0, 0, 0), 2.6, 11.0, shard_m, 6)
	for i in 5:
		var a := TAU * i / 5.0
		var s := pillar(Vector3(sin(a) * 4.0, 0, cos(a) * 4.0), 0.9, 4.5 + _rng.randf() * 2.0, shard_m, 6)
		s.rotation.x = cos(a) * 0.25
		s.rotation.z = -sin(a) * 0.25
	var l := OmniLight3D.new()
	l.position = Vector3(0, 6, 0)
	l.light_color = HIVE
	l.light_energy = 3.0
	l.omni_range = 26.0
	add_child(l)
	# broken Sentinel pillars in a ring, for cover
	var stone := mat("hstone", Color("4a4452"))
	for i in 10:
		var a := TAU * i / 10.0 + 0.3
		var h := _rng.randf_range(1.2, 4.5)
		block(Vector3(sin(a) * 15.0, h / 2.0, cos(a) * 15.0), Vector3(1.6, h, 1.6), stone, a)
	for p in [Vector3(-22, 0, -8), Vector3(22, 0, 8), Vector3(-8, 0, 22), Vector3(8, 0, -22)]:
		crate(p, 1.4)
	for p in [Vector3(-28, 6.9, -28), Vector3(28, 6.9, -28), Vector3(-28, 6.9, 28), Vector3(28, 6.9, 28)]:
		lamp(p, Color("9fd0ff"), 2.0, 22.0)
	spawns = [Vector3(-26, 0, -26), Vector3(26, 0, -26), Vector3(-26, 0, 26), Vector3(26, 0, 26), Vector3(0, 0, -27), Vector3(-27, 0, 0)]
	player_start = Vector3(0, 1, 24)
