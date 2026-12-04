## The Javelin, the forged beam emitter (content/guns/javelin.glb):
##   Charge:  the floating crystal brightens first, then a cyan collar forms ahead of the prongs.
##   Beam:    once the collar closes the beam stays on (weapons.gd draws it from the socket) and the
##            pod's charge strip drains continuously.
##   Release: the beam cuts out first, then the collar collapses back toward the emitter.
##   Reload:  the pod drops out and a fresh one goes in; its strip fills.
extends "res://scripts/looks/forged_gun.gd"

const PATH := "res://content/guns/javelin.glb"

var _crystal_node: Node3D
var _crystal_home := Vector3.ZERO
var _crystal: StandardMaterial3D
var _strip: Node3D
var _strip_mat: StandardMaterial3D
var _pod: Node3D
var _pod_home := Vector3.ZERO
var _trigger: Node3D
var _collar: MeshInstance3D
var _collar_inner: MeshInstance3D
var _collar_mat: StandardMaterial3D
var _inner_mat: StandardMaterial3D
var _socket := Vector3.ZERO
var _collar_at := Vector3.ZERO
var _form := 0.0            # 0 no collar .. 1 closed
var _fill := 1.0            # the strip, smoothed
var _t := 0.0


static func available() -> bool:
	return ResourceLoader.exists(PATH)


func build(audio_ref) -> Vector3:
	audio = audio_ref
	load_model(PATH)
	view = Vector3(0.0, 0.0, -0.12)
	_crystal_node = node("crystal")
	_crystal_home = _crystal_node.position
	_crystal = own("crystal", "crystal")
	_strip = node("charge")
	_strip_mat = own("charge")
	_pod = node("pod")
	_pod_home = _pod.position
	_trigger = node("trigger")
	_socket = marker("socket")
	_collar_at = marker("collar")
	_collar = make_ring(0.05, 0.058, _socket)
	_collar_mat = _collar.material_override
	_collar_inner = make_ring(0.032, 0.036, _socket)
	_inner_mat = _collar_inner.material_override
	return _socket


func on_fire() -> void:
	pass


func update(dt: float, st: Dictionary) -> void:
	_t += dt
	var r: float = st.reload
	var charging: float = st.charging
	var beam: bool = st.beam
	_trigger.rotation.x = -0.4 if bool(st.trigger) else 0.0
	# the crystal brightens first; the collar starts to form in the second half of the charge
	var want := 1.0 if beam else clampf((charging - 0.4) / 0.6, 0.0, 1.0)
	if want >= _form:
		_form = want
	else:
		_form = maxf(_form - dt / 0.22, 0.0)     # released: collapses back toward the emitter
	var glow := 3.0 + charging * 9.0 + (7.0 + sin(_t * 60.0) * 1.5 if beam else 0.0)
	_crystal.emission_energy_multiplier = glow
	_crystal_node.position = _crystal_home + Vector3(0.0, sin(_t * 2.2) * 0.002, 0.0)
	_crystal_node.rotate_z(dt * (0.8 + charging * 6.0 + (10.0 if beam else 0.0)))
	for pair in [[_collar, _collar_mat, 1.0], [_collar_inner, _inner_mat, -1.6]]:
		var ring: MeshInstance3D = pair[0]
		ring.visible = _form > 0.01
		ring.position = _socket.lerp(_collar_at, _form)
		ring.scale = Vector3.ONE * lerpf(0.25, 1.0, _form)
		ring.rotation.z += dt * float(pair[2]) * (2.0 + _form * 6.0)
		(pair[1] as StandardMaterial3D).albedo_color = Color(CYAN * (1.4 if beam else 1.0), _form * (1.0 if beam else 0.75))
	# the pod's strip drains with the charge left; on a reload the pod swaps and the strip refills
	var frac := float(st.ammo) / float(st.mag)
	var drop := 0.0
	_pod.visible = true
	if r >= 0.0:
		frac = 0.0
		if r < 0.3:
			beat("out", "reload")
			drop = span(r, 0.0, 0.3)
		elif r < 0.45:
			_pod.visible = false
			drop = 1.0
		elif r < 0.7:
			drop = 1.0 - span(r, 0.45, 0.7)
		else:
			beat("seat", "seat")
			beat("fill", "charge", -6.0)
			frac = span(r, 0.7, 1.0)
	_pod.position = _pod_home + Vector3(0.0, -0.12, 0.0) * drop
	_fill = move_toward(_fill, frac, dt * 4.0) if r >= 0.0 else frac
	_strip.scale = Vector3(1.0, 1.0, maxf(_fill, 0.001))
	set_glow(_strip_mat, 3.0 if _fill > 0.001 else 0.0)
