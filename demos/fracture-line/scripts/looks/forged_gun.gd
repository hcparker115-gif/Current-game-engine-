## Shared plumbing for the forged guns (content/guns/*.glb, built by tools/forge). Each gun's
## script extends this and shows the gun's state on the model; ammo, rate, reload time and damage
## stay in campaign.gd and weapons.gd, so a look never changes the fight.
##
## weapons.gd calls, on the gun in hand:
##   build(audio) -> muzzle position        once, when the model is made
##   on_fire()                              every shot (every beam tick for a beam)
##   on_reload_start()                      when a reload begins
##   update(dt, st)                         every frame; st holds ammo, mag, reload (0..1, or -1),
##                                          kick, trigger, spin, beam (0 off .. 1 on), charging
extends Node3D

const CYAN := Color("38dcff")
const WAVE := preload("res://scripts/looks/glass_wave.gdshader")

var audio
var model: Node3D
## Where the model sits in the hand, relative to the classic gun it replaces: long guns move forward
## so their working parts (lens, rotor, crystal) stay in view instead of the stock.
var view := Vector3.ZERO
var _beats := {}


func load_model(path: String) -> void:
	model = (load(path) as PackedScene).instantiate()
	add_child(model)
	for n in model.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func node(n: String) -> Node3D:
	return model.find_child(n, true, false) as Node3D


## Gives the mesh its own copy of the surface material named mat_name (every surface if empty),
## so the gun can change it without touching the shared resource. Returns the (last) copy.
func own(n: String, mat_name := "") -> StandardMaterial3D:
	var mi := node(n) as MeshInstance3D
	var found: StandardMaterial3D
	for s in mi.mesh.get_surface_count():
		var m := mi.mesh.surface_get_material(s)
		if m and (mat_name == "" or m.resource_name == mat_name):
			var c := (m as StandardMaterial3D).duplicate() as StandardMaterial3D
			mi.set_surface_override_material(s, c)
			found = c
	return found


## Replaces a glass part's material with the glowing-glass shader. mode 0: lights from the centre
## out; mode 1: along the part, rear (0) to front (1).
func glass(n: String, mode: int, energy: float, alpha := 0.85) -> ShaderMaterial:
	var mi := node(n) as MeshInstance3D
	var src := mi.mesh.surface_get_material(0) as StandardMaterial3D
	var box := mi.mesh.get_aabb()
	var m := ShaderMaterial.new()
	m.shader = WAVE
	m.set_shader_parameter("albedo", Color(src.albedo_color, alpha))
	m.set_shader_parameter("glow", src.emission)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("centre", box.get_center())
	m.set_shader_parameter("half_size", box.size / 2.0)
	m.set_shader_parameter("mode", mode)
	for s in mi.mesh.get_surface_count():
		mi.set_surface_override_material(s, m)
	return m


## A marker's position in this node's space (the muzzle, a socket).
func marker(n: String) -> Vector3:
	var nd := node(n)
	var t := Transform3D.IDENTITY
	while nd and nd != self:
		t = nd.transform * t
		nd = nd.get_parent() as Node3D
	return t.origin


## An additive ring of light (the Relay Six's firing ring, the Javelin's collar).
func make_ring(inner: float, outer: float, at: Vector3) -> MeshInstance3D:
	var r := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = inner
	tm.outer_radius = outer
	tm.rings = 24
	tm.ring_segments = 6
	r.mesh = tm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = CYAN
	r.material_override = m
	r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	r.rotation.x = PI / 2.0
	r.position = at
	r.visible = false
	add_child(r)
	return r


## Plays a reload beat's sound once per reload.
func beat(key: String, sound: String, db := -3.0) -> void:
	if not _beats.has(key):
		_beats[key] = true
		audio.play(sound, 1.0, db)


func on_reload_start() -> void:
	_beats = {}


## How far through a span of the reload we are, 0..1 (smoothed).
static func span(r: float, a: float, b: float) -> float:
	return smoothstep(a, b, r)


func set_glow(m: StandardMaterial3D, e: float) -> void:
	m.emission_energy_multiplier = e
	m.albedo_color = CYAN if e > 0.05 else Color(0.06, 0.08, 0.1)
