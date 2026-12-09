# The risen dead. One script for all three types (skeleton, ghoul, brute); numbers from Moves.ENEMIES.
# Paths on the courtyard navmesh, keeps its distance while others attack (at most Moves.MAX_ATTACKERS
# swing at once), telegraphs every blow with a wind-up, staggers when its poise breaks and can be parried.
class_name Enemy
extends CharacterBody3D

signal killed(enemy: Enemy)

enum S { RISE, CHASE, WAIT, WINDUP, STRIKE, RECOVER, STAGGER, DEAD }

const GRAVITY := 18.0
const POISE_WINDOW := 2.5          # damage older than this no longer counts toward a stagger

var kind := "skeleton"
var spec: Dictionary
var health := 1.0
var state := S.CHASE
var state_time := 0.0
var target: Hero
var rising := false               # claws up out of the ground first (set before adding)
var director: Node                  # grants attack tokens: request_token(e) -> bool, release_token(e)

var _poise_damage := 0.0
var _poise_age := 0.0
var _has_token := false
var _agent: NavigationAgent3D
var _repath := 0.0
var _circle_dir := 1.0
var _struck := false
var _dead_time := 0.0
var body: Node3D
var arm: Node3D
var _flash := 0.0
var _sight := false
var _sight_check := 0.0


func setup(k: String, hero: Hero, dir: Node) -> void:
	kind = k
	spec = Moves.ENEMIES[k]
	health = spec.health
	target = hero
	director = dir
	_circle_dir = 1.0 if randf() < 0.5 else -1.0


func _ready() -> void:
	add_to_group("enemies")
	collision_layer = 4
	collision_mask = 1 | 2 | 4       # world, the hero, each other (not the gate barriers)
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = spec.radius
	cap.height = spec.height
	shape.shape = cap
	shape.position.y = spec.height * 0.5
	add_child(shape)
	_agent = NavigationAgent3D.new()
	_agent.radius = spec.radius
	_agent.height = spec.height
	_agent.path_desired_distance = 0.6
	_agent.target_desired_distance = 0.8
	add_child(_agent)
	_build_standin()
	if rising:
		_set_state(S.RISE)
		body.position.y = -spec.height


const RISE_TIME := 1.6


func alive() -> bool:
	return state != S.DEAD


func radius() -> float:
	return spec.radius


# ------------------------------------------------------------------ stand-ins

func _build_standin() -> void:
	# Stand-ins until the forged creatures are approved. Approved materials only, each labelled for what
	# it stands in for: limestone for bone, canvas for grave cloth, soil for the ghoul's earthen skin,
	# brushed steel for blades.
	body = Node3D.new()
	add_child(body)
	if Settings.looks == "proposed" and Rig.available(kind):
		# The forged creature (proposed, awaiting approval).
		rig = Rig.new()
		body.add_child(rig)
		rig.build(kind)
		arm = Node3D.new()
		body.add_child(arm)
		return
	var h: float = spec.height
	var r: float = spec.radius
	var mat_body: Material
	match kind:
		"skeleton": mat_body = Art.plain_material("limestone", "weathered", Color(0.95, 0.9, 0.8))
		"ghoul": mat_body = Art.plain_material("dry_soil", "weathered", Color(0.75, 0.72, 0.7))
		_: mat_body = Art.plain_material("woven_canvas", "weathered", Color(0.5, 0.45, 0.4))
	var torso := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = r * (0.6 if kind == "skeleton" else 0.85)
	cap.height = h * 0.8
	torso.mesh = cap
	torso.position.y = h * 0.45
	torso.material_override = mat_body
	if kind == "ghoul":
		torso.rotation.x = -0.45              # hunched, low to the ground
	body.add_child(torso)
	var head := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = r * (0.5 if kind != "brute" else 0.45)
	sph.height = sph.radius * 2.0
	head.mesh = sph
	head.position = Vector3(0, h * (0.9 if kind != "ghoul" else 0.72), -0.25 if kind == "ghoul" else 0.0)
	head.material_override = Art.plain_material("limestone", "weathered", Color(0.95, 0.9, 0.8))
	body.add_child(head)
	arm = Node3D.new()
	arm.position = Vector3(r * 0.9, h * 0.7, 0.0)
	body.add_child(arm)
	if Settings.looks == "proposed" and kind != "ghoul":
		# Forged weapons (proposed): the skeleton's old nicked sword, rust-darkened; the brute's
		# headstone maul. Ghouls fight with their claws.
		var w: Node3D
		if kind == "skeleton":
			w = Art.forged_prop("res://forge/weapons/skeleton_sword.glb", "weathered", Color(0.78, 0.66, 0.55))
		else:
			w = Art.forged_prop("res://forge/weapons/brute_maul.glb", "weathered")
		arm.add_child(w)
		return
	var weapon := MeshInstance3D.new()
	var bm := BoxMesh.new()
	match kind:
		"skeleton": bm.size = Vector3(0.05, 0.02, 0.85)    # rusted sword
		"ghoul": bm.size = Vector3(0.08, 0.08, 0.5)        # claws
		_: bm.size = Vector3(0.12, 0.12, 1.2)              # grave-maul haft
	weapon.mesh = bm
	weapon.position.z = -bm.size.z * 0.5
	weapon.material_override = (Art.plain_material("brushed_steel", "weathered") if kind == "skeleton"
		else Art.plain_material("oak", "weathered") if kind == "brute"
		else Art.plain_material("limestone", "weathered", Color(0.8, 0.75, 0.65)))
	arm.add_child(weapon)
	if kind == "brute":
		var headm := MeshInstance3D.new()
		var hb := BoxMesh.new()
		hb.size = Vector3(0.35, 0.3, 0.3)
		headm.mesh = hb
		headm.position.z = -1.2
		headm.material_override = Art.plain_material("limestone", "weathered", Color(0.7, 0.68, 0.62))
		arm.add_child(headm)


# ------------------------------------------------------------------ behaviour

func _physics_process(delta: float) -> void:
	state_time += delta
	_poise_age += delta
	if _poise_age > POISE_WINDOW:
		_poise_damage = 0.0
	_flash = maxf(0.0, _flash - delta)
	if state == S.DEAD:
		_dead_time += delta
		if rig:
			rig.play("death", 0.08)
		else:
			body.rotation.x = lerpf(body.rotation.x, -PI * 0.5, minf(1.0, delta * 6.0))
			body.position.y = lerpf(body.position.y, 0.2, minf(1.0, delta * 6.0))
		if _dead_time > 4.0:
			body.position.y -= delta * 0.4            # sinks into the ground
		if _dead_time > 6.0:
			queue_free()
		return
	if not is_instance_valid(target):
		return
	var to := target.global_position - global_position
	to.y = 0.0
	var dist := to.length()
	var a: Dictionary = spec.attack
	var hero_down := target.state == Hero.S.DEAD
	_sight_check -= delta
	if _sight_check <= 0.0:
		_sight_check = 0.2
		_sight = _clear_line()
	match state:
		S.RISE:
			velocity.x = 0.0
			velocity.z = 0.0
			_face(to, delta, 3.0)
			var k := clampf(state_time / RISE_TIME, 0.0, 1.0)
			body.position.y = -spec.height * (1.0 - k * k * (3.0 - 2.0 * k))
			body.rotation.z = 0.0 if rig else 0.12 * sin(state_time * 9.0) * (1.0 - k)
			if state_time >= RISE_TIME:
				body.position.y = 0.0
				body.rotation.z = 0.0
				_set_state(S.CHASE)
		S.CHASE, S.WAIT:
			var engage: float = a.reach + 0.4
			if hero_down:
				_steer(Vector3.ZERO, delta, 0.0)
			elif not _sight:
				# A wall between us (outside the courtyard, or behind a crate): path round it.
				state = S.CHASE
				_steer(_path_dir(delta), delta, spec.speed, Vector3.ZERO)
			elif dist <= engage and _get_token():
				_set_state(S.WINDUP)
			elif dist <= engage + 1.6:
				# Too many attackers: hold at the edge and circle the hero.
				state = S.WAIT
				var side := to.normalized().cross(Vector3.UP) * _circle_dir
				var keep := -to.normalized() * (0.6 if dist < engage + 0.6 else -0.2)
				_steer((side + keep).normalized(), delta, spec.speed * 0.45, to)
			else:
				state = S.CHASE
				_steer(_path_dir(delta), delta, spec.speed, to)
		S.WINDUP:
			_face(to, delta, 6.0)
			velocity.x = 0.0
			velocity.z = 0.0
			if state_time >= a.windup:
				_set_state(S.STRIKE)
				_struck = false
		S.STRIKE:
			var f := Combat.facing_from_yaw(body.rotation.y)
			var sp: float = a.lunge / a.active
			velocity.x = f.x * sp
			velocity.z = f.z * sp
			if not _struck:
				_struck = true
				if Combat.in_swing(global_position, f, target.global_position, 0.38, a.reach, a.arc):
					target.take_hit(a.damage, self)
			if state_time >= a.active and state == S.STRIKE:
				_set_state(S.RECOVER)
		S.RECOVER:
			velocity.x = 0.0
			velocity.z = 0.0
			if state_time >= a.recovery:
				_release_token()
				_set_state(S.CHASE)
		S.STAGGER:
			velocity.x = move_toward(velocity.x, 0.0, 0.4)
			velocity.z = move_toward(velocity.z, 0.0, 0.4)
			if state_time >= spec.stagger:
				_set_state(S.CHASE)
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	_pose()


func _set_state(s: S) -> void:
	state = s
	state_time = 0.0


## True when nothing solid (walls, crates) lies between this enemy's chest and the hero's.
func _clear_line() -> bool:
	var from := global_position + Vector3.UP * 1.0
	var to := target.global_position + Vector3.UP * 1.0
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _path_dir(delta: float) -> Vector3:
	_repath -= delta
	if _repath <= 0.0:
		_repath = 0.25
		_agent.target_position = target.global_position
	if _agent.is_navigation_finished():
		var d := target.global_position - global_position
		d.y = 0.0
		return d.normalized()
	var next := _agent.get_next_path_position() - global_position
	next.y = 0.0
	return next.normalized() if next.length() > 0.01 else Vector3.ZERO


func _steer(dir: Vector3, delta: float, speed: float, face := Vector3.ZERO) -> void:
	# Separation keeps the crowd from stacking on one spot.
	var push := Vector3.ZERO
	for e in get_tree().get_nodes_in_group("enemies"):
		if e == self or not e.alive():
			continue
		var d: Vector3 = global_position - e.global_position
		d.y = 0.0
		var min_d: float = spec.radius + e.radius() + 0.35
		var l := d.length()
		if l < min_d and l > 0.001:
			push += d / l * (min_d - l) / min_d
	var v := dir * speed + push * 2.5
	velocity.x = lerpf(velocity.x, v.x, minf(1.0, delta * 8.0))
	velocity.z = lerpf(velocity.z, v.z, minf(1.0, delta * 8.0))
	_face(face if face.length() > 0.01 else velocity, delta, 8.0)


func _face(dir: Vector3, delta: float, rate: float) -> void:
	if Vector2(dir.x, dir.z).length() < 0.05:
		return
	body.rotation.y = lerp_angle(body.rotation.y, atan2(-dir.x, -dir.z), minf(1.0, delta * rate))


func _get_token() -> bool:
	if _has_token:
		return true
	_has_token = director == null or director.request_token(self)
	return _has_token


func _release_token() -> void:
	if _has_token and director:
		director.release_token(self)
	_has_token = false


# ------------------------------------------------------------------ taking blows

func take_hit(damage: float, poise: float, _from: Node3D) -> void:
	if state == S.DEAD:
		return
	health -= damage
	_flash = 0.12
	_poise_damage += poise
	_poise_age = 0.0
	if health <= 0.0:
		_die()
		return
	if _poise_damage >= spec.poise:
		_poise_damage = 0.0
		_stagger()


## The hero parried this enemy's blow: it reels, open to a riposte.
func parried_by(_hero: Node3D) -> void:
	if state != S.DEAD:
		_stagger(1.6)


func _stagger(mult := 1.0) -> void:
	_release_token()
	_set_state(S.STAGGER)
	state_time = -spec.stagger * (mult - 1.0)
	var away := global_position - target.global_position
	away.y = 0.0
	away = away.normalized() * 2.0
	velocity.x = away.x
	velocity.z = away.z


func _die() -> void:
	_release_token()
	_set_state(S.DEAD)
	collision_layer = 0
	collision_mask = 1
	remove_from_group("enemies")
	killed.emit(self)


var rig: Rig
var _last_state_time := 0.0
const WALK_METRES := {"skeleton": 1.5, "ghoul": 2.4, "brute": 1.6}   # ground per walk cycle


func _animate() -> void:
	var fresh := state_time < _last_state_time
	_last_state_time = state_time
	match state:
		S.RISE: rig.play("rise" if rig.ap.has_animation("rise") else "idle", 0.0)
		S.WINDUP: rig.play("attack", 0.08, 1.0, fresh)
		S.STRIKE, S.RECOVER: pass                        # the attack clip carries on
		S.STAGGER: rig.play("stagger", 0.04, 1.0, fresh)
		_:
			var v := Vector2(velocity.x, velocity.z).length()
			if v > 0.3:
				rig.play("walk", 0.2, clampf(v / WALK_METRES[kind], 0.5, 3.0))
			else:
				rig.play("idle", 0.25)
	body.scale = Vector3.ONE * (1.04 if _flash > 0.0 else 1.0)


func _pose() -> void:
	if rig:
		_animate()
		return
	# Wind-up raises the weapon; the strike brings it down; a stagger throws the arm back.
	var a: Dictionary = spec.attack
	var raise := 0.0
	match state:
		S.WINDUP: raise = lerpf(0.0, 1.9, clampf(state_time / a.windup, 0.0, 1.0))
		S.STRIKE: raise = lerpf(1.9, -0.6, clampf(state_time / a.active, 0.0, 1.0))
		S.RECOVER: raise = lerpf(-0.6, 0.0, clampf(state_time / a.recovery, 0.0, 1.0))
		S.STAGGER: raise = 1.0
	arm.rotation.x = raise
	if state != S.RISE:
		body.rotation.z = 0.25 * sin(state_time * 20.0) if state == S.STAGGER else 0.0
	body.scale = Vector3.ONE * (1.04 if _flash > 0.0 else 1.0)
