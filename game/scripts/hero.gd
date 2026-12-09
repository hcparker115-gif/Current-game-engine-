# The hero: movement, a three-hit light combo, a heavy blow, a dodge roll with invulnerability frames,
# a shield that blocks and parries, a riposte after a parry, stamina and healing flasks.
# Reads its intentions from `controller` (the player's input, or the autoplay bot), never from Input
# directly, so tests drive the same code the player does.
class_name Hero
extends CharacterBody3D

signal health_changed(value: float, max_value: float)
signal stamina_changed(value: float, max_value: float)
signal flasks_changed(count: int)
signal hit_landed(target: Node3D, damage: float)
signal parried(attacker: Node3D)
signal died

enum S { FREE, ATTACK, DODGE, HURT, HEAL, DEAD }

const H := Moves.HERO
const GRAVITY := 18.0

var controller: Object            # move_vector() -> Vector3 (world, length <= 1), pressed(a), just_pressed(a)
var health: float = H.health
var stamina: float = H.stamina
var flasks: int = H.flasks
var state := S.FREE
var state_time := 0.0
var yaw := 0.0                    # body facing
var blocking := false
var block_time := 0.0
var lock_target: Node3D           # set by the camera rig
var riposte_ready := 0.0          # seconds left to riposte after a parry
var outcomes := {"hit": 0, "blocked": 0, "parried": 0, "dodged": 0}   # for tests and balance

var _attack: Dictionary = {}
var _attack_name := ""
var _attack_hit := false
var _queued := ""
var _dodge_dir := Vector3.ZERO
var _since_spend := 10.0
var _invulnerable := 0.0
var _healed := false

var body: Node3D                  # visual root (stand-in now); turned to `yaw`
var weapon_pivot: Node3D          # swings with attacks
var shield: Node3D


func _ready() -> void:
	add_to_group("hero")
	collision_layer = 2
	collision_mask = 1 | 4 | 8    # world, the dead, gate barriers
	floor_snap_length = 0.3
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.38
	cap.height = 1.8
	shape.shape = cap
	shape.position.y = 0.9
	add_child(shape)
	_build_standin()


func _build_standin() -> void:
	# Stand-in until the forged hero is approved: approved materials on primitive shapes, proportions
	# from the style overlay (1.8 m, broad shoulders, sword ~1 m, round shield ~0.6 m).
	body = Node3D.new()
	add_child(body)
	if Settings.looks == "proposed" and Settings.hero_model == "warden" and ResourceLoader.exists(WARDEN):
		# GPT's Courtyard Warden (proposed): rigid textured parts, its sword and shield on pivots that
		# the stand-in posing below swings, and legs that stride with the ground speed.
		warden = CombatantModel.new()
		body.add_child(warden)
		warden.assemble("hero")
		weapon_pivot = warden.weapon
		shield = warden.shield_anchor
		return
	if Settings.looks == "proposed" and Rig.available("hero"):
		# The forged hero (proposed, awaiting approval), sword and shield in hand.
		rig = Rig.new()
		body.add_child(rig)
		rig.build("hero")
		weapon_pivot = Node3D.new()
		body.add_child(weapon_pivot)
		shield = Node3D.new()
		body.add_child(shield)
		return
	var torso := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.3
	cap.height = 1.5
	torso.mesh = cap
	torso.position.y = 0.8
	torso.material_override = Art.plain_material("woven_canvas", "weathered", Color(0.55, 0.42, 0.3))
	body.add_child(torso)
	var head := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.15
	sph.height = 0.3
	head.mesh = sph
	head.position.y = 1.65
	head.material_override = Art.plain_material("brushed_steel", "weathered")
	body.add_child(head)
	weapon_pivot = Node3D.new()
	weapon_pivot.position = Vector3(0.32, 1.15, 0.0)
	body.add_child(weapon_pivot)
	if Settings.looks == "proposed":
		# Forged weapons (proposed, awaiting approval) on the approved steel and oak.
		weapon_pivot.add_child(Art.forged_prop("res://forge/weapons/hero_sword.glb"))
		shield = Node3D.new()
		var sh := Art.forged_prop("res://forge/weapons/hero_shield.glb", "weathered")
		sh.rotation_degrees = Vector3(0, 0, 90)          # grip bar upright in the fist
		sh.position.z = -0.045                            # hand at the grip, face forward
		shield.add_child(sh)
		shield.position = Vector3(-0.36, 1.05, -0.12)
		body.add_child(shield)
		return
	var blade := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.06, 0.02, 0.95)
	blade.mesh = bm
	blade.position = Vector3(0.0, 0.0, -0.6)
	blade.material_override = Art.plain_material("brushed_steel", "clean")
	weapon_pivot.add_child(blade)
	var grip := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(0.04, 0.04, 0.2)
	grip.mesh = gm
	grip.position = Vector3(0.0, 0.0, -0.05)
	grip.material_override = Art.plain_material("oak", "weathered")
	weapon_pivot.add_child(grip)
	shield = MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.top_radius = 0.3
	sm.bottom_radius = 0.3
	sm.height = 0.05
	(shield as MeshInstance3D).mesh = sm
	(shield as MeshInstance3D).material_override = Art.plain_material("oak", "weathered")
	shield.position = Vector3(-0.36, 1.05, -0.1)
	shield.rotation_degrees = Vector3(90, 0, 70)
	body.add_child(shield)


# ------------------------------------------------------------------ per frame

func _physics_process(delta: float) -> void:
	state_time += delta
	_since_spend += delta
	_invulnerable = maxf(0.0, _invulnerable - delta)
	riposte_ready = maxf(0.0, riposte_ready - delta)
	if state == S.DEAD:
		velocity.x = 0.0
		velocity.z = 0.0
		if rig:
			rig.play("death", 0.1)
		else:
			_pose()                                # the stand-in or the warden tips over
		_fall(delta)
		move_and_slide()
		return
	var move: Vector3 = controller.move_vector() if controller else Vector3.ZERO
	match state:
		S.FREE: _free(delta, move)
		S.ATTACK: _attacking(delta)
		S.DODGE: _dodging(delta)
		S.HURT: _hurting(delta)
		S.HEAL: _healing(delta)
	_regen(delta)
	_fall(delta)
	move_and_slide()
	body.rotation.y = lerp_angle(body.rotation.y, yaw, minf(1.0, delta * 20.0))
	_pose()


func _fall(delta: float) -> void:
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta


func _free(delta: float, move: Vector3) -> void:
	var want_block: bool = controller != null and controller.pressed("block") and stamina > 0.0
	if want_block and not blocking:
		block_time = 0.0
	blocking = want_block
	if blocking:
		block_time += delta
	if controller and _try_actions(move):
		return
	var speed: float = H.walk if blocking else H.run
	if controller and controller.pressed("sprint") and not blocking and move.length() > 0.2 and stamina > 1.0:
		speed = H.run * 1.35
		_spend(H.sprint_cost * delta)
	velocity.x = move.x * speed
	velocity.z = move.z * speed
	if is_instance_valid(lock_target):
		_turn_to(Combat.yaw_toward(global_position, lock_target.global_position), delta)
	elif move.length() > 0.1:
		_turn_to(atan2(-move.x, -move.z), delta)


func _try_actions(move: Vector3) -> bool:
	if controller.just_pressed("dodge") and stamina >= 1.0:
		_start_dodge(move)
		return true
	if controller.just_pressed("light_attack") and stamina >= 1.0:
		_start_attack("riposte" if riposte_ready > 0.0 else "light1", move)
		return true
	if controller.just_pressed("heavy_attack") and stamina >= 1.0:
		_start_attack("riposte" if riposte_ready > 0.0 else "heavy", move)
		return true
	if controller.just_pressed("heal") and flasks > 0 and health < H.health:
		_set_state(S.HEAL)
		_healed = false
		velocity.x = 0.0
		velocity.z = 0.0
		return true
	return false


func _turn_to(target_yaw: float, delta: float) -> void:
	var diff := wrapf(target_yaw - yaw, -PI, PI)
	var step: float = H.turn_rate * delta
	yaw += clampf(diff, -step, step)


func _set_state(s: S) -> void:
	state = s
	state_time = 0.0
	blocking = false


# ------------------------------------------------------------------ attacks

func _start_attack(name: String, move: Vector3) -> void:
	_attack_name = name
	_attack = Moves.ATTACKS[name]
	_attack_hit = false
	_queued = ""
	if name == "riposte":
		riposte_ready = 0.0
	_spend(_attack.stamina)
	# Aim: the lock-on target, else the stick, else straight on.
	if is_instance_valid(lock_target):
		yaw = Combat.yaw_toward(global_position, lock_target.global_position)
	elif move.length() > 0.2:
		yaw = atan2(-move.x, -move.z)
	_set_state(S.ATTACK)


func _attacking(delta: float) -> void:
	var a := _attack
	var t := state_time
	var active_start: float = a.windup
	var active_end: float = a.windup + a.active
	var total: float = active_end + a.recovery
	# Lunge forward through the wind-up and active phases.
	var f := Combat.facing_from_yaw(yaw)
	var lunge_speed := 0.0
	if t < active_end:
		lunge_speed = a.lunge / active_end
	velocity.x = f.x * lunge_speed
	velocity.z = f.z * lunge_speed
	if t >= active_start and not _attack_hit:
		_attack_hit = true
		_resolve_hits()
	if t >= active_start and controller:
		if controller.just_pressed("light_attack") and a.next != "":
			_queued = a.next
		elif controller.just_pressed("dodge"):
			_queued = "dodge"
	if t >= active_end + a.cancel and _queued != "":
		var q := _queued
		_queued = ""
		var move: Vector3 = controller.move_vector()
		if q == "dodge":
			if stamina >= 1.0:
				_start_dodge(move)
				return
		elif stamina >= 1.0:
			_start_attack(q, move)
			return
	if t >= total:
		_set_state(S.FREE)


func _resolve_hits() -> void:
	var a := _attack
	var f := Combat.facing_from_yaw(yaw)
	for e in get_tree().get_nodes_in_group("enemies"):
		if not e.alive():
			continue
		if Combat.in_swing(global_position, f, e.global_position, e.radius(), a.reach, a.arc):
			e.take_hit(a.damage, a.poise, self)
			hit_landed.emit(e, a.damage)


# ------------------------------------------------------------------ dodge, hurt, heal

func _start_dodge(move: Vector3) -> void:
	_spend(Moves.DODGE.stamina)
	if move.length() > 0.2:
		_dodge_dir = Vector3(move.x, 0.0, move.z).normalized()
	else:
		_dodge_dir = -Combat.facing_from_yaw(yaw)   # backstep
	if move.length() > 0.2 and not is_instance_valid(lock_target):
		yaw = atan2(-_dodge_dir.x, -_dodge_dir.z)
	_set_state(S.DODGE)


func _dodging(_delta: float) -> void:
	var d := Moves.DODGE
	var t: float = state_time / d.time
	# Fast out, easing to a stop.
	var speed: float = d.distance / d.time * 2.0 * (1.0 - t)
	velocity.x = _dodge_dir.x * speed
	velocity.z = _dodge_dir.z * speed
	if state_time >= d.time:
		_set_state(S.FREE)


func invulnerable() -> bool:
	if state == S.DEAD or _invulnerable > 0.0:
		return true
	if state == S.DODGE:
		var w: Array = Moves.DODGE.iframes
		return state_time >= w[0] and state_time <= w[1]
	return false


func _hurting(_delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 0.5)
	velocity.z = move_toward(velocity.z, 0.0, 0.5)
	if state_time >= H.hurt_stun:
		_set_state(S.FREE)


func _healing(_delta: float) -> void:
	velocity.x = 0.0
	velocity.z = 0.0
	if not _healed and state_time >= H.flask_time * 0.6:
		_healed = true
		flasks -= 1
		health = minf(H.health, health + H.flask_heal)
		health_changed.emit(health, H.health)
		flasks_changed.emit(flasks)
	if state_time >= H.flask_time:
		_set_state(S.FREE)


func restore_flask() -> void:
	flasks = mini(H.flasks, flasks + 1)
	flasks_changed.emit(flasks)


## An enemy's blow arrives. Returns "dodged", "parried", "blocked", "hit" or "ignored".
func take_hit(damage: float, attacker: Node3D) -> String:
	var was: String = S.keys()[state]
	var r := _take_hit(damage, attacker)
	if outcomes.has(r):
		outcomes[r] += 1
	if r == "hit":
		outcomes["hit_while_" + was.to_lower()] = outcomes.get("hit_while_" + was.to_lower(), 0) + 1
	return r


func _take_hit(damage: float, attacker: Node3D) -> String:
	if state == S.DEAD:
		return "ignored"
	if invulnerable():
		return "dodged"
	var from := Combat.yaw_toward(global_position, attacker.global_position)
	var facing_it: bool = absf(wrapf(from - yaw, -PI, PI)) <= deg_to_rad(H.block_arc * 0.5)
	if blocking and facing_it:
		if block_time <= H.parry_window:
			riposte_ready = 1.2
			parried.emit(attacker)
			if attacker.has_method("parried_by"):
				attacker.parried_by(self)
			return "parried"
		var cost: float = damage * H.block_stamina_per_damage
		if stamina >= cost:
			_spend(cost)
			_damage(damage * (1.0 - H.block_reduction))
			return "blocked"
		_spend(stamina)             # guard broken: the rest goes through
		_damage(damage * 0.5)
		_hurt()
		return "hit"
	_damage(damage)
	_hurt()
	return "hit"


func _damage(amount: float) -> void:
	health = maxf(0.0, health - amount)
	health_changed.emit(health, H.health)
	if health <= 0.0:
		_set_state(S.DEAD)
		died.emit()


func _hurt() -> void:
	if state == S.DEAD:
		return
	_set_state(S.HURT)
	_invulnerable = H.invulnerable_after_hurt


func _spend(amount: float) -> void:
	if amount <= 0.0:
		return
	stamina = maxf(0.0, stamina - amount)
	_since_spend = 0.0
	stamina_changed.emit(stamina, H.stamina)


func _regen(delta: float) -> void:
	if _since_spend < H.stamina_delay or stamina >= H.stamina:
		return
	var rate: float = H.stamina_regen * (0.35 if blocking else 1.0)
	stamina = minf(H.stamina, stamina + rate * delta)
	stamina_changed.emit(stamina, H.stamina)


# ------------------------------------------------------------------ stand-in posing

var rig: Rig
const CombatantModel := preload("res://scripts/combatant_model.gd")
const WARDEN := "res://content/combatants/hero.glb"
var warden: CombatantModel
var _last_state_time := 0.0
const RUN_METRES := 2.6           # ground one run cycle covers at clip speed


func _animate() -> void:
	var fresh := state_time < _last_state_time      # this state (or attack) just began
	_last_state_time = state_time
	match state:
		S.ATTACK: rig.play(_attack_name, 0.05, 1.0, fresh)
		S.DODGE: rig.play("roll", 0.04, 1.0, fresh)
		S.HURT: rig.play("hurt", 0.03, 1.0, fresh)
		S.HEAL: rig.play("heal", 0.1, 1.0, fresh)
		S.DEAD: rig.play("death", 0.1)
		_:
			var v := Vector2(velocity.x, velocity.z).length()
			if blocking:
				rig.play("block", 0.08)
			elif v > 0.5:
				rig.play("run", 0.15, clampf(v / RUN_METRES, 0.7, 2.8))
			else:
				rig.play("idle", 0.2)


func _pose() -> void:
	if rig:
		_animate()
		return
	# The stand-in shows the timing: the sword draws back in the wind-up, sweeps in the active phase and
	# settles in recovery; the shield comes forward when raised; the body tips into a roll.
	var swing := 0.0
	if state == S.ATTACK:
		var a := _attack
		var t := state_time
		var heavy := _attack_name == "heavy" or _attack_name == "light3"
		var back := 1.2 if heavy else 0.8
		if t < a.windup:
			swing = lerpf(0.0, back, t / a.windup)
		elif t < a.windup + a.active:
			swing = lerpf(back, -1.4, (t - a.windup) / a.active)
		else:
			swing = lerpf(-1.4, 0.0, clampf((t - a.windup - a.active) / a.recovery, 0.0, 1.0))
	weapon_pivot.rotation.y = swing
	weapon_pivot.rotation.x = -0.35 if state == S.ATTACK else 0.4
	if warden:
		warden.step(Vector2(velocity.x, velocity.z).length(), get_physics_process_delta_time())
		shield.position = warden.shield_rest + (Vector3(0.07, 0.09, -0.10) if blocking else Vector3.ZERO)
	else:
		shield.position.z = -0.35 if blocking else -0.1
		shield.position.x = -0.15 if blocking else -0.36
	if state == S.DODGE:
		body.rotation.x = -TAU * clampf(state_time / Moves.DODGE.time, 0.0, 1.0)
		body.position.y = -0.4 * sin(PI * clampf(state_time / Moves.DODGE.time, 0.0, 1.0))
	elif state == S.DEAD:
		body.rotation.x = lerpf(body.rotation.x, PI * 0.5, 0.08)
		body.position.y = 0.2
	else:
		body.rotation.x = 0.0
		body.position.y = 0.0
