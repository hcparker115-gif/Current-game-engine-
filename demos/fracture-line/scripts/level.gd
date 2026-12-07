## Builds one arena: its zone (scripts/zones/), the light and fog, the fractures the Hive comes
## out of, and a navigation mesh baked from it all.
extends Node3D

const Campaign := preload("res://scripts/campaign.gd")
const Depot := preload("res://scripts/zones/depot.gd")
const Docks := preload("res://scripts/zones/docks.gd")
const Forge := preload("res://scripts/zones/forge.gd")
const Wasteland := preload("res://scripts/zones/wasteland.gd")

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
	# Climb stays under the enemies' 0.5 m step-up (enemy.gd MAX_STEP). Heights are stored in
	# cell_height steps, so at 0.25 m a 0.5 m climb let lips up to ~0.7 m through: Current AI's
	# navigation_steps check found 45 (tests/nav_steps.gd). The project's
	# navigation/3d/default_cell_height must match cell_height.
	nm.agent_max_climb = 0.45
	nm.cell_size = 0.25
	nm.cell_height = 0.05
	region.navigation_mesh = nm
	add_child(region)
	_environment(shadows)
	match str(def.id):
		"depot":
			Depot.new().build(self)
			_night()
		"docks":
			Docks.new().build(self)
		"foundry":
			Forge.new().build(self)
		"heart":
			Wasteland.new().build(self)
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


## Moonlight for the depot: a cool, low key light from the moon's side, a dark blue ambient, thin
## blue fog, so the amber lantern pools carry the yard.
func _night() -> void:
	sun.light_color = Color("9fb2ff")
	sun.light_energy = 0.5
	sun.look_at_from_position(Vector3(70, 75, -190).normalized() * 10.0, Vector3.ZERO, Vector3.UP)
	env.ambient_light_color = Color("1c2440")
	env.ambient_light_energy = 0.7
	env.fog_density = 0.012
	env.glow_intensity = 0.9
	env.glow_bloom = 0.08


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
