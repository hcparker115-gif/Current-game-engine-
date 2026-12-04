## The Swift, the forged rapid-pulse SMG (content/guns/swift.glb):
##   Fire:   the front lens gives short, discrete flashes; the segmented side strip tracks the
##           charge left.
##   Reload: the strip goes dark as the battery slides clear of the body to the side, then the
##           new pack seats and the strip lights from rear to front.
extends "res://scripts/looks/forged_gun.gd"

const PATH := "res://content/guns/swift.glb"
const SEGS := 5

var _lens: StandardMaterial3D
var _segs: Array[StandardMaterial3D] = []
var _flare: Array[float] = []
var _battery: Node3D
var _home := Vector3.ZERO
var _trigger: Node3D
var _flash := 0.0


static func available() -> bool:
	return ResourceLoader.exists(PATH)


func build(audio_ref) -> Vector3:
	audio = audio_ref
	load_model(PATH)
	_lens = own("lens", "lens")
	for k in SEGS:
		_segs.append(own("seg_%d" % k))
		_flare.append(0.0)
	_battery = node("battery")
	_home = _battery.position
	_trigger = node("trigger")
	return marker("muzzle")


func on_fire() -> void:
	_flash = 1.0


func update(dt: float, st: Dictionary) -> void:
	var r: float = st.reload
	_trigger.rotation.x = -0.4 * minf(float(st.kick) * 2.0, 1.0)
	var lit := ceili(float(st.ammo) / float(st.mag) * SEGS - 0.001)
	var out := 0.0
	_battery.visible = true
	if r >= 0.0:
		lit = 0
		if r < 0.25:
			beat("out", "reload")
			out = span(r, 0.05, 0.25)
		elif r < 0.45:
			_battery.visible = false
			out = 1.0
		elif r < 0.7:
			out = 1.0 - span(r, 0.45, 0.7)
		else:
			beat("seat", "seat")
			beat("charge", "charge", -6.0)
			lit = mini(int((r - 0.7) / 0.25 * SEGS) + 1, SEGS)
			for k in lit:
				if not _beats.has("seg%d" % k):
					_beats["seg%d" % k] = true
					_flare[k] = 1.0
	_battery.position = _home + Vector3(-0.09, 0.0, 0.0) * out
	for k in SEGS:
		_flare[k] = maxf(_flare[k] - dt * 5.0, 0.0)
		set_glow(_segs[k], (2.4 if k < lit else 0.0) + _flare[k] * 6.0)
	# discrete flashes: on hard for a frame or two, then straight off
	_flash = maxf(_flash - dt * 22.0, 0.0)
	_lens.emission_energy_multiplier = 2.5 + (9.0 if _flash > 0.4 else 0.0)
