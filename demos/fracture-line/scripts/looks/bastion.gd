## The Bastion, the forged hard-light minigun (content/guns/bastion.glb):
##   Spin:    the six-lens rotor spins up before the first burst; the cage stays fixed.
##   Fire:    each lens flashes in turn.
##   Release: the flashes stop at once and the rotor coasts down.
##   Heat and charge read separately: the cage's bands glow hotter the longer you fire, and the
##   strip on the side power pack shows the charge left.
##   Reload:  the power pack comes out sideways, a fresh one goes in and its strip fills.
extends "res://scripts/looks/forged_gun.gd"

const PATH := "res://content/guns/bastion.glb"
const TOP_SPEED := 32.0     # rotor, radians a second at full spin
const HEAT_PER_SHOT := 0.025     # 24 shots a second: full heat in about 3 s of firing
const COOL := 0.3           # heat lost a second

var _rotor: Node3D
var _lens: Array[StandardMaterial3D] = []
var _flash: Array[float] = []
var _heat_mat: StandardMaterial3D
var _pack: Node3D
var _pack_home := Vector3.ZERO
var _strip: Node3D
var _strip_mat: StandardMaterial3D
var _speed := 0.0
var _seq := 0
var _heat := 0.0
var _fill := 1.0


static func available() -> bool:
	return ResourceLoader.exists(PATH)


func build(audio_ref) -> Vector3:
	audio = audio_ref
	load_model(PATH)
	view = Vector3(0.04, -0.03, -0.3)
	_rotor = node("rotor")
	for k in 6:
		_lens.append(own("lens_%d" % k))
		_flash.append(0.0)
	_heat_mat = own("cage", "heat")
	_heat_mat.emission_enabled = true
	_heat_mat.emission = Color("ff7a3a")      # set here: an unlit glow colour does not survive export
	_pack = node("pack")
	_pack_home = _pack.position
	_strip = node("charge")
	_strip_mat = own("charge")
	return marker("muzzle")


func on_fire() -> void:
	_seq = (_seq + 1) % 6
	_flash[_seq] = 1.0
	_heat = minf(_heat + HEAT_PER_SHOT, 1.0)


func update(dt: float, st: Dictionary) -> void:
	var r: float = st.reload
	# spin: driven up with the gun's own spin-up; let go and it coasts down slowly
	if bool(st.trigger) and r < 0.0:
		_speed = maxf(_speed, float(st.spin) * TOP_SPEED)
	else:
		_speed *= exp(-dt / 1.1)
	_rotor.rotation.z += _speed * dt
	for k in 6:
		_flash[k] = maxf(_flash[k] - dt * 30.0, 0.0)
		_lens[k].emission_energy_multiplier = 1.1 + _flash[k] * 9.0
	# heat on the cage, on its own
	_heat = maxf(_heat - COOL * dt, 0.0)
	_heat_mat.emission_energy_multiplier = pow(_heat, 1.5) * 8.0
	# charge on the power pack
	var frac := float(st.ammo) / float(st.mag)
	var out := 0.0
	_pack.visible = true
	if r >= 0.0:
		frac = 0.0
		if r < 0.25:
			beat("out", "reload")
			out = span(r, 0.05, 0.25)
		elif r < 0.45:
			_pack.visible = false
			out = 1.0
		elif r < 0.65:
			out = 1.0 - span(r, 0.45, 0.65)
		else:
			beat("seat", "seat")
			beat("fill", "charge", -6.0)
			frac = span(r, 0.65, 1.0)
	_pack.position = _pack_home + Vector3(-0.1, 0.0, 0.0) * out
	_fill = frac
	_strip.scale = Vector3(1.0, 1.0, maxf(_fill, 0.001))
	set_glow(_strip_mat, 3.0 if _fill > 0.001 else 0.0)
