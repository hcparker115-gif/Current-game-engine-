## The Riftward: the hard-light sword in hand (content/guns/riftward.glb), its moves and its hits.
##   Light combo: three swings (34 / 38 / 52); the finisher cleaves up to three targets.
##   Heavy cleave: a 0.55 s windup, then 92 damage; double stagger on an exposed armour seam.
##   Phase Cut: light attack within 0.35 s of a perfect dodge; a short lunge and 76 damage.
## Stowed, it is the hilt alone; drawn, the blade forms out of the guard, violet to cyan.
## Every number is in campaign.gd (MELEE); the player (player.gd) owns stamina and the dodge.
extends Node3D

const Campaign := preload("res://scripts/campaign.gd")
const PATH := "res://content/guns/riftward.glb"
const WAVE := preload("res://scripts/looks/glass_wave.gdshader")
const CYAN := Color("38dcff")
const VIOLET := Color("9a5cff")

## Hand poses, in camera space: [grip position, which way the blade points, which way its flat
## faces (the emblem side)]. A swing is [anticipation, end] as [position, blade]: it runs
## rest -> anticipation -> end -> rest, turning about the plane it cuts through.
const REST := [Vector3(0.3, -0.36, -0.55), Vector3(-0.32, 0.85, -0.42), Vector3(0.35, 0.15, 1.0)]
const STOWED := [Vector3(0.34, -0.66, -0.36), Vector3(0.15, 0.55, -0.6), Vector3(1.0, 0.0, 0.3)]
const SWINGS := {
	"light0": [[Vector3(0.46, -0.16, -0.42), Vector3(1.0, 0.3, -0.45)], [Vector3(-0.36, -0.3, -0.5), Vector3(-1.0, -0.05, -0.5)]],
	"light1": [[Vector3(-0.42, -0.18, -0.44), Vector3(-1.0, 0.35, -0.45)], [Vector3(0.38, -0.34, -0.5), Vector3(1.0, -0.1, -0.5)]],
	"light2": [[Vector3(0.34, 0.14, -0.34), Vector3(0.45, 1.0, 0.3)], [Vector3(-0.2, -0.26, -0.55), Vector3(-0.9, -0.38, -0.35)]],
	"heavy": [[Vector3(0.24, 0.2, -0.2), Vector3(0.1, 1.0, 0.65)], [Vector3(0.12, -0.26, -0.55), Vector3(-0.45, -0.55, -0.6)]],
	"phase": [[Vector3(0.3, -0.3, -0.4), Vector3(0.3, 0.4, -1.0)], [Vector3(0.12, -0.22, -0.7), Vector3(-0.45, 0.3, -0.85)]],
}
const SCALE := 0.85


## The grip's rotation for a blade direction and the direction its flat faces (model: blade -Z,
## flat faces +X).
static func _q(blade: Vector3, face: Vector3) -> Quaternion:
	var z := -blade.normalized()
	var x := (face - z * face.dot(z)).normalized()
	return Basis(x, z.cross(x), z).get_rotation_quaternion()


## A swing's two rotations: both share the flat's normal, the swing plane's normal.
static func _swing_q(sw: Array) -> Array:
	var a: Vector3 = (sw[0][1] as Vector3).normalized()
	var e: Vector3 = (sw[1][1] as Vector3).normalized()
	var n := a.cross(e)
	if n.length() < 0.2:
		n = Vector3.UP          # a thrust: the flat stays level
	return [_q(a, n), _q(e, n)]


var player
var campaign
var game
var audio
var model: Node3D
var hand: Node3D
var blade: Node3D
var _blade_mat: ShaderMaterial
var _glows: Array[StandardMaterial3D] = []
var _light: OmniLight3D

var drawn := false
var deploy := 0.0              # 0 stowed .. 1 blade fully formed
var move := ""                 # the move in progress ("light0".."light2", "heavy", "phase"), or ""
var _t := 0.0                  # time into the move
var _mv: Dictionary = {}
var _struck := false
var combo := 0                 # the next light swing in the combo
var _combo_t := 0.0            # time left to continue the combo
var _buffer := ""              # an attack pressed during a swing or a roll, run when free
var phase_window := 0.0        # time left to start a Phase Cut (set by a perfect dodge)
var _lunge := 0.0              # metres of Phase Cut lunge left
var _refund_ready := false     # the Phase Cut's first hit refunds stamina, once per roll
var _flare := 0.0
var _pose_pos := Vector3.ZERO
var _pose_rot := Quaternion.IDENTITY
var hits := 0                  # every blade hit, for the autoplay log


static func available() -> bool:
	return ResourceLoader.exists(PATH)


func setup(p, c, g, a) -> void:
	player = p
	campaign = c
	game = g
	audio = a
	hand = Node3D.new()
	add_child(hand)
	model = (load(PATH) as PackedScene).instantiate()
	hand.add_child(model)
	for n in model.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	blade = model.find_child("blade", true, false) as Node3D
	# the blade's glass gets the glowing-glass shader so it can form from the guard to the tip
	var mi := blade as MeshInstance3D
	var box := mi.mesh.get_aabb()
	_blade_mat = ShaderMaterial.new()
	_blade_mat.shader = WAVE
	_blade_mat.set_shader_parameter("albedo", Color(0.22, 0.9, 1.0, 0.6))
	_blade_mat.set_shader_parameter("glow", CYAN)
	_blade_mat.set_shader_parameter("energy", 2.4)
	_blade_mat.set_shader_parameter("centre", box.get_center())
	_blade_mat.set_shader_parameter("half_size", box.size / 2.0)
	_blade_mat.set_shader_parameter("mode", 1)
	for s in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(s) as StandardMaterial3D
		if src and src.resource_name == "core":
			var cm := src.duplicate() as StandardMaterial3D
			mi.set_surface_override_material(s, cm)
			_glows.append(cm)
		else:
			mi.set_surface_override_material(s, _blade_mat)
	_light = OmniLight3D.new()
	_light.light_color = CYAN
	_light.omni_range = 2.2
	_light.light_energy = 0.0
	_light.position = Vector3(0, 0, -0.5)
	blade.add_child(_light)
	_pose_pos = STOWED[0]
	_pose_rot = _q(STOWED[1], STOWED[2])
	hand.scale = Vector3.ONE * SCALE
	visible = false


## Draw: the hilt comes up and the blade forms, violet at the guard turning cyan.
func draw() -> void:
	if drawn:
		return
	drawn = true
	visible = true
	deploy = 0.0
	audio.play("deploy", 1.0, -3.0)


func stow() -> void:
	if not drawn:
		return
	drawn = false
	move = ""
	_buffer = ""
	combo = 0
	audio.play("stow", 1.0, -6.0)


func ready_to_swing() -> bool:
	return drawn and deploy >= 0.75 and move == ""


func busy() -> bool:
	return move != ""


## A light-attack press. Returns true if it was taken (run now or buffered).
func press_light() -> bool:
	if not drawn:
		return false
	if phase_window > 0.0 and deploy >= 0.75:
		return _start("phase")
	if move != "" or player.rolling():
		_buffer = "light"      # run when the swing or roll ends (a roll only buffers its last 0.15 s)
		return player.roll_can_buffer() or move != ""
	return _start("light")


func press_heavy() -> bool:
	if not drawn:
		return false
	if move != "" or player.rolling():
		_buffer = "heavy"
		return true
	return _start("heavy")


## A dodge cancels whatever the sword was doing (the move's stamina is already spent).
func cancel() -> void:
	move = ""
	_lunge = 0.0


func _start(kind: String) -> bool:
	if not ready_to_swing() and kind != "phase":
		return false
	var mv: Dictionary
	var name := kind
	if kind == "light":
		if _combo_t <= 0.0:
			combo = 0
		mv = campaign.melee_move("light", combo)
		name = "light%d" % combo
	else:
		mv = campaign.melee_move(kind)
	# stamina is checked when the move runs, not when it was pressed
	if not player.spend(float(mv.cost)):
		audio.play("empty", 0.6, -4.0)
		return false
	if kind == "light":
		combo = (combo + 1) % 3
	if kind == "phase":
		phase_window = 0.0
		_lunge = float(mv.lunge)
		player.end_roll()
		combo = 0
		audio.play("phase", 1.0, -2.0)
	if kind == "heavy":
		mv.hit = float(mv.windup)
		combo = 0
		audio.play("windup", 1.0, -6.0)
	move = name
	_mv = mv
	_t = 0.0
	_struck = false
	return true


func tick(dt: float) -> void:
	phase_window = maxf(phase_window - dt, 0.0)
	_combo_t = maxf(_combo_t - dt, 0.0)
	_flare = maxf(_flare - dt * 4.0, 0.0)
	deploy = move_toward(deploy, 1.0 if drawn else 0.0, dt / (float(Campaign.MELEE.deploy) if drawn else 0.18))
	if not drawn and deploy <= 0.0:
		visible = false
	if move != "":
		_t += dt
		if _lunge > 0.0:
			var step := minf(_lunge, dt * 6.0)
			_lunge -= step
			if not player.lunge(step):
				_lunge = 0.0        # stopped on something
		if not _struck and _t >= float(_mv.hit):
			_struck = true
			_strike()
		if _t >= float(_mv.time):
			if move.begins_with("light"):
				_combo_t = float(Campaign.MELEE.combo_window)
			move = ""
			_lunge = 0.0
	if move == "" and _buffer != "" and not player.rolling():
		var b := _buffer
		_buffer = ""
		if b == "light":
			press_light()
		else:
			press_heavy()
	_animate(dt)


## Resolve the swing against the Hive in front of the player.
func _strike() -> void:
	var mv := _mv
	var kind := "light" if move.begins_with("light") else move
	audio.play("swing" if kind != "heavy" else "cleave", randf_range(0.95, 1.08) * (0.85 if kind == "heavy" else 1.0), -2.0)
	_flare = 1.0
	var cam: Camera3D = player.camera
	var fwd := -cam.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var me: Vector3 = player.global_position
	var eye := me + Vector3(0, 1.2, 0)
	var found: Array = []
	for e in game.enemies:
		if not e.alive or e._rise > 0.25:
			continue
		var to: Vector3 = e.global_position - me
		var dy := absf(to.y)
		to.y = 0.0
		var r: float = 0.42 * float(e.def.size)
		var d := maxf(to.length() - r, 0.0)
		if d > float(mv.reach) or dy > 2.4:
			continue
		if to.length() > 0.05:
			var widen := rad_to_deg(atan2(r, maxf(to.length(), 0.1)))
			if rad_to_deg(fwd.angle_to(to.normalized())) > float(mv.cone) + widen:
				continue
		if not game.clear_line(eye, e.global_position + Vector3(0, minf(e.head_y * 0.5, 1.2), 0)):
			continue
		found.append([d, e])
	found.sort_custom(func(a, b): return a[0] < b[0])
	var n := 0
	for f in found:
		if n >= int(mv.targets):
			break
		var result: String = game.melee_hit(f[1], mv, kind, kind == "phase" and n == 0)
		n += 1
		if result != "blocked":
			hits += 1
			if kind == "phase" and _refund_ready:
				_refund_ready = false
				player.refund(float(mv.refund))


## A perfect dodge opens the Phase Cut window; the refund is available once per roll.
func on_perfect_dodge() -> void:
	phase_window = float(Campaign.MELEE.phase.window)
	_refund_ready = true


func _animate(dt: float) -> void:
	var pos: Vector3 = REST[0]
	var rot := _q(REST[1], REST[2])
	if move != "" and SWINGS.has(move):
		var sw: Array = SWINGS[move]
		var a_pos: Vector3 = sw[0][0]
		var qs := _swing_q(sw)
		var a_rot: Quaternion = qs[0]
		var e_pos: Vector3 = sw[1][0]
		var e_rot: Quaternion = qs[1]
		var hit := float(_mv.hit)
		var sweep := 0.09 if move != "heavy" else 0.12
		var t0 := maxf(hit - sweep * 0.6, 0.0)
		if _t < t0:
			var k := smoothstep(0.0, 1.0, _t / maxf(t0, 0.001))
			pos = pos.lerp(a_pos, k)
			rot = rot.slerp(a_rot, k)
		elif _t < hit + sweep * 0.4:
			var k := clampf((_t - t0) / sweep, 0.0, 1.0)
			k = 1.0 - pow(1.0 - k, 3.0)
			pos = a_pos.lerp(e_pos, k)
			rot = a_rot.slerp(e_rot, k)
		else:
			var k := smoothstep(0.0, 1.0, (_t - hit - sweep * 0.4) / maxf(float(_mv.time) - hit - sweep * 0.4, 0.001))
			pos = e_pos.lerp(REST[0], k)
			rot = e_rot.slerp(rot, k)
	if deploy < 1.0:
		var k := smoothstep(0.0, 1.0, deploy)
		pos = Vector3(STOWED[0]).lerp(pos, k)
		rot = _q(STOWED[1], STOWED[2]).slerp(rot, k)
	# swings follow their poses directly; the rest pose eases, so a combo flows into the next swing
	var follow := 1.0 if move != "" else minf(dt * 14.0, 1.0)
	_pose_pos = _pose_pos.lerp(pos, follow)
	_pose_rot = _pose_rot.slerp(rot, follow)
	hand.position = _pose_pos + Vector3(0, -0.04 * player.moving * sin(Time.get_ticks_msec() / 110.0), 0)
	hand.quaternion = _pose_rot
	# the blade grows out of the guard; its colour runs violet -> cyan as it forms
	var f := clampf((deploy - 0.1) / 0.9, 0.0, 1.0)
	blade.scale = Vector3(1.0, 1.0, maxf(f, 0.001))
	blade.visible = f > 0.0
	var col := VIOLET.lerp(CYAN, smoothstep(0.35, 1.0, f))
	var heat := 1.0 + _flare * 1.4 + (0.6 if phase_window > 0.0 else 0.0)
	_blade_mat.set_shader_parameter("glow", col)
	_blade_mat.set_shader_parameter("energy", 2.4 * heat)
	for g in _glows:
		g.emission = col.lerp(Color.WHITE, 0.6)
		g.emission_energy_multiplier = 6.0 * heat
	_light.light_color = col
	_light.light_energy = 0.9 * f * heat
