## The Longwatch, the forged line rifle (content/guns/longwatch.glb):
##   Ready:  charge travels down the suspended glass spine toward the square optic.
##   Fire:   one thin, straight hard-light trace (weapons.gd draws it); the spine dims from front
##           to rear, then fills again from the rear for the next shot.
##   Charge: three bars on the removable tile, each with its own glow, show the charge left.
##   Reload: the tile comes out sideways, a fresh one goes in, its bars light one by one, then the
##           spine fills.
extends "res://scripts/looks/forged_gun.gd"

const PATH := "res://content/guns/longwatch.glb"
const SPINE := 3.0

var _spine: ShaderMaterial
var _optic: StandardMaterial3D
var _bars: Array[StandardMaterial3D] = []
var _tile: Node3D
var _home := Vector3.ZERO
var _trigger: Node3D
var _since := 99.0          # time since the last shot
var _t := 0.0
var _optic_flash := 0.0


static func available() -> bool:
	return ResourceLoader.exists(PATH)


func build(audio_ref) -> Vector3:
	audio = audio_ref
	load_model(PATH)
	view = Vector3(0.0, 0.0, -0.12)
	_spine = glass("spine", 1, SPINE, 0.75)
	_optic = own("optic", "optic")
	for k in 3:
		_bars.append(own("bar_%d" % k))
	_tile = node("tile")
	_home = _tile.position
	_trigger = node("trigger")
	return marker("muzzle")


func on_fire() -> void:
	_since = 0.0
	_optic_flash = 1.0


func update(dt: float, st: Dictionary) -> void:
	_t += dt
	_since += dt
	var r: float = st.reload
	var cycle := 1.0 / float(st.rate)
	_trigger.rotation.x = -0.4 * minf(float(st.kick) * 2.0, 1.0)
	# spine: lit up to lit_hi (0 rear .. 1 front); a bright head of charge runs toward the optic
	var hi := 1.1
	var wave := fmod(_t * 1.4, 1.4) - 0.2
	var wave_e := 1.6
	var p := _since / cycle
	if p < 0.35:
		hi = 1.1 - span(p, 0.0, 0.35) * 1.2        # dims from the front back
		wave_e = 0.0
	elif p < 1.0:
		hi = -0.1 + span(p, 0.35, 1.0) * 1.2       # refills from the rear
		wave = hi
		wave_e = 3.0
	# charge bars: each is a third of the mag, dimming as its third is spent
	var frac := float(st.ammo) / float(st.mag)
	var bars := [clampf(frac * 3.0, 0.0, 1.0), clampf(frac * 3.0 - 1.0, 0.0, 1.0), clampf(frac * 3.0 - 2.0, 0.0, 1.0)]
	var out := 0.0
	_tile.visible = true
	if r >= 0.0:
		bars = [0.0, 0.0, 0.0]
		hi = -0.1
		wave_e = 0.0
		if r < 0.3:
			beat("out", "reload")
			out = span(r, 0.05, 0.3)
		elif r < 0.45:
			_tile.visible = false
			out = 1.0
		elif r < 0.65:
			out = 1.0 - span(r, 0.45, 0.65)
		else:
			beat("seat", "seat")
			for k in 3:
				bars[k] = span(r, 0.65 + k * 0.08, 0.7 + k * 0.08)
			if r > 0.85:
				beat("fill", "charge", -6.0)
				hi = -0.1 + span(r, 0.85, 1.0) * 1.2
				wave = hi
				wave_e = 4.0
	_tile.position = _home + Vector3(-0.07, 0.0, 0.0) * out
	for k in 3:
		set_glow(_bars[k], 3.0 * bars[k])
	_spine.set_shader_parameter("lit_hi", hi)
	_spine.set_shader_parameter("wave", wave)
	_spine.set_shader_parameter("wave_energy", wave_e)
	_optic_flash = maxf(_optic_flash - dt * 12.0, 0.0)
	_optic.emission_energy_multiplier = 1.6 + _optic_flash * 6.0
