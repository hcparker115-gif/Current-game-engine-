# A plain autoplay fighter for tests: the same controller interface as the camera rig, so it drives the
# hero through exactly the code the player uses. It locks on, reads wind-ups and answers them with a
# block (some become parries), a dodge or a counter, and swings when it has the stamina.
class_name Bot
extends Node

var hero: Hero
var rig: CameraRig
var rng := RandomNumberGenerator.new()
var _held := {}
var _pressed := {}
var _move := Vector3.ZERO
var _think := 0.0
var _combo := 0
var _react := 0.25

var stats := {"lights": 0, "heavies": 0, "dodges": 0, "blocks": 0, "heals": 0}


func setup(h: Hero, r: CameraRig, seed_value: int) -> void:
	hero = h
	rig = r
	rng.seed = seed_value
	process_physics_priority = -10       # decide before the hero moves


func move_vector() -> Vector3:
	return _move


func pressed(a: String) -> bool:
	return _held.get(a, false)


func just_pressed(a: String) -> bool:
	return _pressed.get(a, false)


func _tap(a: String) -> void:
	_pressed[a] = true


func _physics_process(delta: float) -> void:
	_pressed.clear()
	if hero.state == Hero.S.DEAD:
		_move = Vector3.ZERO
		return
	# Only the dead already inside the walls; the rest are still finding a gate.
	var lim := Courtyard.HALF - 0.3
	var enemies: Array = []
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.alive() and absf(e.global_position.x) < lim and absf(e.global_position.z) < lim:
			enemies.append(e)
	if enemies.is_empty():
		_held.clear()
		_move = (Vector3.ZERO - hero.global_position)
		_move.y = 0.0
		_move = _move.normalized() * 0.5 if _move.length() > 1.5 else Vector3.ZERO
		return
	# Lock the nearest.
	enemies.sort_custom(func(a, b): return a.global_position.distance_to(hero.global_position) < b.global_position.distance_to(hero.global_position))
	var near: Enemy = enemies[0]
	if rig.lock_target != near:
		rig.lock_target = near
	var to := near.global_position - hero.global_position
	to.y = 0.0
	var dist := to.length()
	var dir := to.normalized() if dist > 0.01 else Vector3.FORWARD
	# Threats: any enemy winding up close by.
	var threat: Enemy = null
	for e in get_tree().get_nodes_in_group("enemies"):   # every enemy, even one still in a doorway
		if (e.state == Enemy.S.WINDUP or e.state == Enemy.S.STRIKE) \
				and e.global_position.distance_to(hero.global_position) < e.spec.attack.reach + 1.2:
			threat = e
			break
	_think -= delta
	if hero.state != Hero.S.FREE:
		# Mid-swing: continue the combo while the target is in reach and stamina lasts.
		if hero.state == Hero.S.ATTACK and hero.state_time >= hero._attack.windup and _combo > 0 and dist < 2.4 \
				and hero.stamina > 20.0 and threat == null:
			_tap("light_attack")
			_combo -= 1
		return
	var was_blocking := pressed("block")
	_held["block"] = false
	if hero.health < 50.0 and hero.flasks > 0 and threat == null and dist > 1.2:
		_tap("heal")
		stats.heals += 1
		return
	if threat != null:
		var left: float = threat.spec.attack.windup - threat.state_time if threat.state == Enemy.S.WINDUP else 0.0
		if was_blocking:
			_held["block"] = true          # committed: hold the guard until the blow has landed
			_move = Vector3.ZERO
			return
		if left < _react:
			_react = rng.randf_range(0.08, 0.4)   # how early it reacts next time: early = block, late = parry
			var roll := rng.randf()
			if roll < 0.45 and hero.stamina > 25.0 and left < 0.2:   # roll late, so the blow meets the i-frames
				_tap("dodge")
				_move = (dir.cross(Vector3.UP) * (1.0 if rng.randf() < 0.5 else -1.0) - dir * 0.3).normalized()
				stats.dodges += 1
				return
			_held["block"] = true
			stats.blocks += 1
			_move = Vector3.ZERO
			return
	if hero.riposte_ready > 0.0 and dist < 2.4:
		_tap("light_attack")
		return
	# Don't swing into a wind-up that lands before this swing's active phase would.
	var beaten := false
	for e in enemies:
		if e.state == Enemy.S.WINDUP and e.global_position.distance_to(hero.global_position) < e.spec.attack.reach + 1.2 \
				and e.spec.attack.windup - e.state_time < Moves.ATTACKS.light1.windup + 0.05:
			beaten = true
	if dist < 2.1 and hero.stamina > 20.0 and not beaten:
		if rng.randf() < 0.2 and hero.stamina > 50.0:
			_tap("heavy_attack")
			stats.heavies += 1
		else:
			_tap("light_attack")
			_combo = rng.randi_range(0, 2)
			stats.lights += 1
		return
	if hero.stamina < 20.0:
		# Back off to recover; the shield stays down (blocking slows stamina regeneration).
		_move = (-dir + dir.cross(Vector3.UP) * 0.6).normalized() * 0.8
		return
	_move = dir if dist > 1.6 else Vector3.ZERO
