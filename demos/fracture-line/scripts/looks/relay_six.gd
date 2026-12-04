## The Relay Six, the forged service revolver (content/guns/relay_six.glb), and its four states:
##   Ready:  one of the drum's six cells feeds the floating focus crystal; that cell glows brightest.
##   Fire:   the crystal shapes one charge into a hard-light bolt; a thin cyan ring flashes
##           between the emitter prongs.
##   Cycle:  the spent cell goes dark and the drum snaps one-sixth of a turn to the next cell,
##           with a click.
##   Reload: the sealed drum swings out and a charged one goes in; its six windows light up one
##           by one, then a pulse runs through the crystal.
## Purely a look: ammo, fire rate and reload time come from weapons.gd and campaign.gd.
extends "res://scripts/looks/forged_gun.gd"

const PATH := "res://content/guns/relay_six.glb"
const CELLS := 6
const ACTIVE := 6.0       # emission of the cell feeding the crystal
const CHARGED := 1.4
const SPENT := 0.0

var _drum: Node3D
var _drum_home := Vector3.ZERO
var _hammer: Node3D
var _trigger: Node3D
var _cells: Array[StandardMaterial3D] = []
var _flare: Array[float] = []          # a brief flash as a window lights during the reload
var _crystal: StandardMaterial3D
var _ring: MeshInstance3D
var _ring_mat: StandardMaterial3D
var _ring_t := 0.0
var _active := 0                       # which cell is lined up with the crystal
var _angle := 0.0                      # drum angle, sprung toward the target
var _angle_v := 0.0
var _cycle_in := -1.0                  # time until the drum turns after a shot
var _clicked := true
var _pulse := 0.0


static func available() -> bool:
	return ResourceLoader.exists(PATH)


func build(audio_ref) -> Vector3:
	audio = audio_ref
	load_model(PATH)
	_drum = node("cylinder")
	_drum_home = _drum.position
	_hammer = node("hammer")
	_trigger = node("trigger")
	for k in CELLS:
		_cells.append(own("cell_%d" % k))
		_flare.append(0.0)
	_crystal = own("frame", "crystal")
	# the firing ring sits at the marker between the prongs, facing down the barrel
	_ring = make_ring(0.025, 0.035, marker("ring"))
	_ring_mat = _ring.material_override
	return marker("muzzle")


## Fire: the ring flashes now; the spent cell goes dark and the drum turns a moment later.
func on_fire() -> void:
	_ring_t = 0.13
	_ring.visible = true
	_pulse = maxf(_pulse, 0.35)
	_cycle_in = 0.05


func update(dt: float, st: Dictionary) -> void:
	var ammo: int = st.ammo
	var reload: float = st.reload
	var kick: float = st.kick
	# cycle: one-sixth of a turn, sprung so it snaps and settles; click when it lands
	if _cycle_in >= 0.0:
		_cycle_in -= dt
		if _cycle_in < 0.0:
			_active = (_active + 1) % CELLS
			_clicked = false
	var target := -_active * TAU / CELLS
	target = _angle + wrapf(target - _angle, -PI, PI)
	_angle_v += ((target - _angle) * 1400.0 - _angle_v * 42.0) * dt
	_angle += _angle_v * dt
	if not _clicked and absf(target - _angle) < 0.05:
		_clicked = true
		audio.play("drum", randf_range(0.95, 1.05), -4.0)
	_drum.rotation.z = _angle
	_hammer.rotation.x = 0.55 * kick
	_trigger.rotation.x = -0.4 * kick
	# fire ring
	_ring_t -= dt
	_ring.visible = _ring_t > 0.0
	if _ring.visible:
		var f := 1.0 - _ring_t / 0.13
		_ring.scale = Vector3.ONE * lerpf(0.8, 1.35, f)
		_ring_mat.albedo_color = Color(CYAN * 1.6, 1.0 - f * f)
	# reload: drum out, sealed drum in, windows light one by one, then the crystal pulse
	var lit := mini(ammo, CELLS)
	var drum_out := 0.0
	if reload >= 0.0:
		if reload < 0.3:
			drum_out = smoothstep(0.0, 0.3, reload)
			lit = mini(ammo, CELLS)
		elif reload < 0.45:
			drum_out = 1.0 - smoothstep(0.3, 0.45, reload)
			lit = 0
			beat("seal", "reload")
		elif reload < 0.8:
			lit = mini(int((reload - 0.45) / 0.35 * CELLS) + 1, CELLS)
			beat("charge", "charge")
		else:
			lit = CELLS
			beat("pulse", "crystal")
			_pulse = maxf(_pulse, 1.0 - (reload - 0.8) / 0.2 * 0.2)
		for k in CELLS:
			var o := posmod(k - _active, CELLS)
			if o < lit and not _beats.has("cell%d" % o):
				_beats["cell%d" % o] = true
				_flare[k] = 1.0
	_drum.position = _drum_home + Vector3(-0.075, -0.03, 0.0) * drum_out   # swings out toward the player
	# cells: the one at the crystal is brightest, charged ones glow, spent ones are dark
	for k in CELLS:
		var o := posmod(k - _active, CELLS)
		var e := SPENT
		if o < lit:
			e = ACTIVE if o == 0 and reload < 0.0 else CHARGED
		_flare[k] = maxf(_flare[k] - dt * 4.0, 0.0)
		e += _flare[k] * 6.0
		_cells[k].emission_energy_multiplier = e
		_cells[k].albedo_color = CYAN if e > 0.05 else Color(0.06, 0.08, 0.1)
	if _crystal:
		_pulse = maxf(_pulse - dt * 2.5, 0.0)
		_crystal.emission_energy_multiplier = (3.0 if lit > 0 else 0.6) + _pulse * 10.0

