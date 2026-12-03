## One Hive body: broodling, grunt, runner, spitter, bulwark or the Apex.
## Walks the navigation mesh to the player, attacks, takes hits, dies.
extends CharacterBody3D

const Campaign := preload("res://scripts/campaign.gd")
const HIVE := Color("b36cff")

signal died(enemy, headshot: bool)
signal attack_hit(enemy, dmg: float)
signal spit(enemy, from: Vector3, to: Vector3)
signal roared(enemy)

var kind := "grunt"
var def: Dictionary
var hp := 1.0
var max_hp := 1.0
var dmg := 1.0
var speed := 1.0
var head_y := 1.5
var game                     # set by the game: player, enemies, nav map
var alive := true

var _path: PackedVector3Array = []
var _path_i := 0
var _repath := 0.0
var _attack_cd := 0.0
var _windup := -1.0
var _spit_cd := 2.0
var _rise := 0.7
var _flash := 0.0
var _stagger := 0.0
var _knock := Vector3.ZERO
var _t := 0.0
var _zig := 0.0
var _charge := 0.0
var _charge_cd := 6.0
var _roar_cd := 12.0
var _body: Node3D
var _parts: Array[MeshInstance3D] = []
var _legs: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _flash_mat: StandardMaterial3D


func setup(k: String, difficulty: Dictionary, game_ref) -> void:
	kind = k
	def = Campaign.ENEMIES[k]
	game = game_ref
	max_hp = float(def.hp) * float(difficulty.hp)
	hp = max_hp
	dmg = float(def.dmg) * float(difficulty.dmg)
	speed = float(def.speed) * randf_range(0.9, 1.1)
	_zig = randf() * TAU
	collision_layer = 4
	collision_mask = 1
	var s: float = def.size
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.42 * s
	cap.height = maxf(1.8 * s, cap.radius * 2.0)
	if k == "broodling":
		cap.height = 0.84 * s * 1.0 + 0.3
	cs.shape = cap
	cs.position.y = cap.height / 2.0
	add_child(cs)
	head_y = cap.height * 0.8   # the head sits on top of the capsule
	_build_model(s)


# ------------------------------------------------------------------ looks

func _m(c: Color, glow := 0.0, e := Color.BLACK) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = 0.3
	m.roughness = 0.15
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = e if e != Color.BLACK else c
		m.emission_energy_multiplier = glow
	return m


func _mesh(mesh: Mesh, m: Material, pos: Vector3, parent: Node3D, scale_v := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.scale = scale_v
	parent.add_child(mi)
	_parts.append(mi)
	return mi


func _sphere(r: float) -> SphereMesh:
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 12
	sm.rings = 6
	return sm


func _box(v: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = v
	return b


func _spike(h: float, r: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = 0.0
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 4
	return c


func _build_model(s: float) -> void:
	_body = Node3D.new()
	_body.scale = Vector3(s, s, s)
	add_child(_body)
	var col: Color = def.color
	var skin := _m(col, 0.5, Color("8f4dd6"))
	var spike := _m(HIVE, 4.0)
	var eye := _m(Color("ffb0ff"), 6.0, Color("ff7ae0"))
	var dark := _m(col.darkened(0.4))
	if kind == "broodling":
		_mesh(_sphere(0.35), skin, Vector3(0, 0.3, 0), _body, Vector3(1.1, 0.7, 1.5))
		for i in 3:
			var sp := _mesh(_spike(0.5, 0.1), spike, Vector3(0, 0.55, -0.25 + i * 0.22), _body)
			sp.rotation_degrees.x = -30
		_mesh(_sphere(0.06), eye, Vector3(-0.12, 0.38, 0.48), _body)
		_mesh(_sphere(0.06), eye, Vector3(0.12, 0.38, 0.48), _body)
		for side in [-1, 1]:
			for k in 3:
				var leg := Node3D.new()
				leg.position = Vector3(side * 0.3, 0.25, -0.2 + k * 0.22)
				_body.add_child(leg)
				var lm := _mesh(_box(Vector3(0.45, 0.05, 0.05)), dark, Vector3(side * 0.2, -0.1, 0), leg)
				lm.rotation_degrees.z = side * -25
				_legs.append(leg)
		return
	# upright Hive: legs, torso, arms, head
	for side in [-1, 1]:
		var leg := Node3D.new()
		leg.position = Vector3(side * 0.22, 0.85, 0)
		_body.add_child(leg)
		_mesh(_box(Vector3(0.2, 0.85, 0.22)), dark, Vector3(0, -0.42, 0), leg)
		_legs.append(leg)
	var torso := _mesh(_sphere(0.42), skin, Vector3(0, 1.2, 0), _body, Vector3(1.0, 1.15, 0.75))
	_mesh(_sphere(0.24), skin, Vector3(0, 1.72, 0.08), _body)
	_mesh(_sphere(0.05), eye, Vector3(-0.09, 1.76, 0.29), _body)
	_mesh(_sphere(0.05), eye, Vector3(0.09, 1.76, 0.29), _body)
	for i in 4:
		var sp := _mesh(_spike(0.55, 0.09), spike, Vector3(randf_range(-0.25, 0.25), 1.45, -0.25), _body)
		sp.rotation_degrees = Vector3(-35 - i * 8, 0, randf_range(-25, 25))
	for side in [-1, 1]:
		var arm := Node3D.new()
		arm.position = Vector3(side * 0.48, 1.45, 0)
		_body.add_child(arm)
		_mesh(_box(Vector3(0.14, 0.8, 0.14)), dark, Vector3(0, -0.4, 0.05), arm)
		var claw := _mesh(_spike(0.4, 0.08), spike, Vector3(0, -0.9, 0.1), arm)
		claw.rotation_degrees.x = 180
		_arms.append(arm)
	match kind:
		"runner":
			torso.scale = Vector3(0.8, 1.1, 0.7)
		"spitter":
			_mesh(_sphere(0.38), _m(Color("d08cff"), 3.0), Vector3(0, 1.35, -0.42), _body, Vector3(1, 1.2, 1))
		"bulwark":
			var plate := _m(Color("2a1838"), 1.0, Color("5b3a7a"))
			for k in 3:
				var p := _mesh(_box(Vector3(0.9, 0.35, 0.12)), plate, Vector3(0, 0.95 + k * 0.32, 0.38), _body)
				p.rotation_degrees.x = -8
		"apex":
			for i in 8:
				var a := TAU * i / 8.0
				var sp := _mesh(_spike(0.9, 0.12), spike, Vector3(sin(a) * 0.3, 1.95, cos(a) * 0.3), _body)
				sp.rotation = Vector3(cos(a) * 0.6, 0, -sin(a) * 0.6)
			var l := OmniLight3D.new()
			l.light_color = HIVE
			l.light_energy = 2.0
			l.omni_range = 6.0
			l.position = Vector3(0, 1.5, 0.6)
			_body.add_child(l)
	_flash_mat = _m(Color.WHITE, 3.0)


# ------------------------------------------------------------------ behaviour

func _physics_process(dt: float) -> void:
	if not alive or game == null:
		return
	_t += dt
	_flash = maxf(_flash - dt, 0.0)
	for p in _parts:
		p.material_overlay = _flash_mat if _flash > 0.0 else null
	if _rise > 0.0:
		# climbing out of the fracture
		_rise -= dt
		_body.position.y = -1.6 * clampf(_rise / 0.7, 0.0, 1.0) * def.size
		return
	var player: Node3D = game.player
	var to_player: Vector3 = player.global_position - global_position
	to_player.y = 0.0
	var dist := to_player.length()
	_attack_cd = maxf(_attack_cd - dt, 0.0)
	_stagger = maxf(_stagger - dt, 0.0)
	var move := Vector3.ZERO
	var spd := speed * (0.35 if _stagger > 0.0 else 1.0)
	if kind == "apex":
		spd = _apex(dt, dist, to_player, spd)
	if _windup >= 0.0:
		_windup -= dt
		if _windup < 0.0:
			if dist <= float(def.reach) + 0.6 and game.player_alive():
				attack_hit.emit(self, dmg)
			_attack_cd = 1.1 if kind != "apex" else 1.6
	elif def.has("ranged"):
		move = _spitter(dt, dist, to_player)
	elif dist <= float(def.reach) and _attack_cd <= 0.0 and game.player_alive():
		_windup = 0.35 if kind != "bulwark" else 0.55
	elif dist > float(def.reach) * 0.8:
		move = _steer(to_player, dist)
	if _charge > 0.0:
		move = to_player.normalized()
	# keep out of each other's way
	var sep := Vector3.ZERO
	for o in game.enemies:
		if o == self:
			continue
		var d: Vector3 = global_position - o.global_position
		d.y = 0.0
		var r: float = (float(def.size) + float(o.def.size)) * 0.45
		var l := d.length()
		if l < r and l > 0.001:
			sep += d / l * (r - l) / r
	var v := (move * spd + sep * 3.0) + _knock
	_knock = _knock.move_toward(Vector3.ZERO, dt * 18.0)
	velocity.x = v.x
	velocity.z = v.z
	velocity.y = velocity.y - 20.0 * dt if not is_on_floor() else -0.5
	move_and_slide()
	if global_position.y < -5.0:
		global_position = game.level.spawns[0] + Vector3(0, 0.5, 0)
	# face the player, animate
	if to_player.length() > 0.1:
		rotation.y = lerp_angle(rotation.y, atan2(to_player.x, to_player.z), minf(dt * 10.0, 1.0))
	var stride := Vector2(velocity.x, velocity.z).length()
	var ph := _t * (8.0 + stride * 1.2)
	for i in _legs.size():
		_legs[i].rotation.x = sin(ph + i * PI) * clampf(stride * 0.12, 0.0, 0.7)
	for i in _arms.size():
		var swing := sin(ph + i * PI + PI) * clampf(stride * 0.1, 0.0, 0.5)
		if _windup >= 0.0:
			swing = -2.2 + (0.35 - _windup) * 3.0
		_arms[i].rotation.x = swing
	if kind == "broodling":
		_body.position.y = absf(sin(ph)) * 0.06


func _steer(to_player: Vector3, dist: float) -> Vector3:
	_repath -= get_physics_process_delta_time()
	var target: Vector3 = game.player.global_position
	if dist < 5.0 and game.clear_line(global_position + Vector3(0, 0.5, 0), target):
		_path = []
		var d := to_player.normalized()
		if kind == "runner":
			d = d.rotated(Vector3.UP, sin(_t * 3.0 + _zig) * 0.5)
		return d
	if _repath <= 0.0 or _path_i >= _path.size():
		_repath = randf_range(0.35, 0.6)
		_path = NavigationServer3D.map_get_path(game.nav_map, global_position, target, true)
		_path_i = 1
	while _path_i < _path.size() and Vector2(_path[_path_i].x - global_position.x, _path[_path_i].z - global_position.z).length() < 0.6:
		_path_i += 1
	if _path_i < _path.size():
		var d := _path[_path_i] - global_position
		d.y = 0.0
		var n := d.normalized()
		if kind == "runner" and dist > 6.0:
			n = n.rotated(Vector3.UP, sin(_t * 3.0 + _zig) * 0.45)
		return n
	return to_player.normalized()


func _spitter(dt: float, dist: float, to_player: Vector3) -> Vector3:
	_spit_cd -= dt
	var eye := global_position + Vector3(0, head_y, 0)
	var sees: bool = game.clear_line(eye, game.player.global_position + Vector3(0, 1.2, 0))
	if sees and dist < float(def.reach) and _spit_cd <= 0.0 and game.player_alive():
		_spit_cd = randf_range(2.0, 2.8)
		spit.emit(self, eye + to_player.normalized() * 0.6, game.player.global_position + Vector3(0, 1.0, 0))
	if not sees or dist > float(def.reach) * 0.9:
		return _steer(to_player, dist)
	if dist < 8.0:
		return -to_player.normalized()
	return to_player.normalized().rotated(Vector3.UP, PI / 2.0) * 0.5 * signf(sin(_t * 0.5 + _zig))


func _apex(dt: float, dist: float, to_player: Vector3, spd: float) -> float:
	_charge_cd -= dt
	_roar_cd -= dt
	if _charge > 0.0:
		_charge -= dt
		if dist < float(def.reach) and _attack_cd <= 0.0:
			attack_hit.emit(self, dmg * 1.3)
			_attack_cd = 1.6
			_charge = 0.0
		return spd * 3.2
	if _charge_cd <= 0.0 and dist > 7.0 and dist < 24.0:
		_charge_cd = randf_range(6.0, 9.0)
		_charge = 1.3
		roared.emit(self)
	if _roar_cd <= 0.0:
		_roar_cd = randf_range(14.0, 18.0)
		roared.emit(self)
		game.summon_brood(global_position, 6)
	return spd


func hurt(amount: float, at: Vector3, headshot: bool, knock := Vector3.ZERO) -> void:
	if not alive or _rise > 0.25:
		return
	hp -= amount
	_flash = 0.06
	if kind != "bulwark" and kind != "apex":
		_stagger = 0.12
	_knock += knock * (0.25 if kind in ["bulwark", "apex"] else 1.0)
	if hp <= 0.0:
		alive = false
		died.emit(self, headshot)


func is_headshot(at: Vector3) -> bool:
	return kind != "broodling" and at.y - global_position.y >= head_y
