## The Breacher, the forged hard-light shotgun (content/guns/breacher.glb):
##   Fire:   one charge throws a short, wide fan of pulses; the fixed lens flashes from its centre
##           outward, then one of the cassette's six indicators goes dark.
##   Reload: the cassette drops clear of the housing and the replacement seats with a single cyan
##           flash.
extends "res://scripts/looks/forged_gun.gd"

const PATH := "res://content/guns/breacher.glb"
const LENS := 2.2

var _lens: ShaderMaterial
var _ind: Array[StandardMaterial3D] = []
var _cassette: Node3D
var _home := Vector3.ZERO
var _trigger: Node3D
var _flash_t := -1.0        # time since the shot, while the lens flash runs
var _seat := 0.0            # the seating flash


static func available() -> bool:
	return ResourceLoader.exists(PATH)


func build(audio_ref) -> Vector3:
	audio = audio_ref
	load_model(PATH)
	view = Vector3(0.0, 0.0, -0.16)
	_lens = glass("lens", 0, LENS, 0.85)
	for k in 6:
		_ind.append(own("ind_%d" % k))
	_cassette = node("cassette")
	_home = _cassette.position
	_trigger = node("trigger")
	return marker("muzzle")


func on_fire() -> void:
	_flash_t = 0.0


func update(dt: float, st: Dictionary) -> void:
	var r: float = st.reload
	_trigger.rotation.x = -0.4 * float(st.kick)
	# indicators: one per sixth of the cassette, the last lit one goes dark as a charge is spent
	var lit := ceili(float(st.ammo) / float(st.mag) * 6.0 - 0.001)
	var drop := 0.0
	_cassette.visible = true
	if r >= 0.0:
		if r < 0.3:
			beat("out", "reload")
			drop = span(r, 0.0, 0.3)
			drop *= drop                        # falls, speeding up
		elif r < 0.5:
			_cassette.visible = false
			lit = 0
		elif r < 0.8:
			drop = 1.0 - span(r, 0.5, 0.8)
			lit = 0
		else:
			if not _beats.has("seat"):
				_seat = 1.0
			beat("seat", "seat")
			lit = 6
	_cassette.position = _home + Vector3(0.0, -0.17, 0.0) * drop
	_seat = maxf(_seat - dt * 3.0, 0.0)
	for k in 6:
		set_glow(_ind[k], (2.6 if k < lit else 0.0) + _seat * 8.0)
	# lens: a ring of light runs out from the centre, then fades
	var wave_e := 0.0
	if _flash_t >= 0.0:
		_flash_t += dt
		_lens.set_shader_parameter("wave", _flash_t / 0.12)
		wave_e = 12.0 * clampf(1.0 - _flash_t / 0.2, 0.0, 1.0)
		if _flash_t > 0.2:
			_flash_t = -1.0
	_lens.set_shader_parameter("wave_energy", wave_e)
	_lens.set_shader_parameter("wave_width", 0.18)
	_lens.set_shader_parameter("energy", LENS * (0.35 if r >= 0.0 and r < 0.8 else 1.0) + _seat * 6.0)
