## The Sentinel: first-person movement, looking, health, stamina, the dodge roll, the hard-light
## pulse, the guns in hand (weapons.gd) and the Riftward (melee.gd). Reads input through the
## rebindable actions.
extends CharacterBody3D

const Weapons := preload("res://scripts/weapons.gd")
const Arms := preload("res://scripts/looks/arms.gd")
const Melee := preload("res://scripts/melee.gd")
const Campaign := preload("res://scripts/campaign.gd")
const ROLL: Dictionary = Campaign.ROLL
const STAMINA: Dictionary = Campaign.STAMINA

signal damaged(amount: float, from: Vector3)
signal died
signal pulsed(at: Vector3)
signal perfect_dodge

const WALK := 6.0
const SPRINT := 9.0
const JUMP := 5.2
const GRAVITY := 16.0

var game
var settings
var audio
var head: Node3D
var camera: Camera3D
var arsenal: Weapons
var arms: Arms                   # the first-person arms (null if their model is missing)
var sword: Melee                 # null if the Riftward's model is missing
var stamina := 100.0
var stamina_max := 100.0
var _since_spend := 99.0
var _roll_t := -1.0              # time into the dodge roll, -1 when not rolling
var _roll_dir := Vector3.ZERO
var _roll_cd := 0.0
var _roll_perfect := false       # this roll has already made its perfect dodge
var _input := Vector2.ZERO
var stamina_flash := 0.0         # the HUD flashes the bar when a move is refused
var evades := 0                  # direct attacks dodged (autoplay log)
var perfects := 0
var hp := 100.0
var max_hp := 100.0
var alive := true
var pulse_cd := 0.0
var pulse_max := 18.0
var _since_hurt := 99.0
var _pitch := 0.0
var _recoil := 0.0
var _shake := 0.0
var _step := 0.0
var _was_floor := true
var _fire_pressed := false
var _aim_toggled := false
var sprinting := false
var moving := 0.0

# autoplay (tests): when bot is true these replace the player's input
var bot := false
var bot_move := Vector3.ZERO
var bot_fire := false
var bot_look := Vector3.ZERO
var bot_light := false           # one-shot presses, consumed each physics frame
var bot_heavy := false
var bot_dodge := false


func setup(g, s, a, campaign) -> void:
	game = g
	settings = s
	audio = a
	collision_layer = 2
	collision_mask = 1
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	cs.shape = cap
	cs.position.y = 0.9
	add_child(cs)
	head = Node3D.new()
	head.position.y = 1.6
	add_child(head)
	camera = Camera3D.new()
	camera.near = 0.03
	camera.far = 300.0
	camera.current = true
	head.add_child(camera)
	arsenal = Weapons.new()
	camera.add_child(arsenal)
	arsenal.setup(campaign, g, a)
	if Melee.available():
		sword = Melee.new()
		camera.add_child(sword)
		sword.setup(self, campaign, g, a)
	if Arms.available():
		arms = Arms.new()
		arms.player = self
		camera.add_child(arms)
	stamina_max = float(STAMINA.max)
	stamina = stamina_max
	max_hp = campaign.max_health()
	hp = max_hp
	pulse_max = campaign.pulse_cooldown()


func look(rel: Vector2, scale := 1.0) -> void:
	var c: Dictionary = settings.data.controls
	var sens := 0.0022 * float(c.sensitivity) * scale * lerpf(1.0, float(c.aim_sensitivity), arsenal.aim)
	rotation.y -= rel.x * sens
	_pitch = clampf(_pitch - rel.y * sens * (-1.0 if c.invert_y else 1.0), -1.45, 1.45)
	arsenal.sway(rel)


func _unhandled_input(ev: InputEvent) -> void:
	if not alive or bot or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if ev is InputEventMouseMotion:
		look((ev as InputEventMouseMotion).screen_relative)
	elif ev.is_action_pressed("fire"):
		if sword_out():
			sword.press_light()
		else:
			_fire_pressed = true
	elif ev.is_action_pressed("aim") and sword_out():
		sword.press_heavy()
	elif ev.is_action_pressed("dodge"):
		roll()
	elif ev.is_action_pressed("melee"):
		toggle_sword()
	elif ev.is_action_pressed("reload"):
		if not sword_out():
			arsenal.start_reload()
	elif ev.is_action_pressed("pulse"):
		pulse()
	elif ev.is_action_pressed("next_weapon"):
		if sword_out():
			toggle_sword()
		else:
			arsenal.cycle(1)
	elif ev.is_action_pressed("prev_weapon"):
		if sword_out():
			toggle_sword()
		else:
			arsenal.cycle(-1)
	elif ev.is_action_pressed("aim") and settings.data.controls.toggle_aim:
		_aim_toggled = not _aim_toggled
	else:
		for i in 6:
			if ev.is_action_pressed("weapon_%d" % (i + 1)):
				if sword_out():
					toggle_sword()
				arsenal.switch_to(i)


func sword_out() -> bool:
	return sword != null and sword.drawn


## Draw the Riftward (the gun goes down) or stow it (the gun comes back up).
func toggle_sword() -> void:
	if sword == null or not alive:
		return
	if sword.drawn:
		sword.stow()
		arsenal.visible = true
		arsenal._swap = 0.3
		audio.play("swap")
	else:
		arsenal.beaming = false
		arsenal._charge = 0.0
		arsenal.spin = 0.0
		_aim_toggled = false
		arsenal.visible = false
		sword.draw()


## What kills are credited to: the sword when it is out, else the gun in hand.
func held_weapon() -> String:
	return Campaign.MELEE_ID if sword_out() else arsenal.current()


# ------------------------------------------------------------------ stamina and the dodge roll

func spend(cost: float) -> bool:
	if stamina < cost:
		stamina_flash = 0.5
		return false
	stamina -= cost
	_since_spend = 0.0
	return true


func refund(amount: float) -> void:
	stamina = minf(stamina + amount, stamina_max)


func rolling() -> bool:
	return _roll_t >= 0.0


## An attack pressed in the last moments of a roll is kept and runs on recovery.
func roll_can_buffer() -> bool:
	return rolling() and float(ROLL.time) - _roll_t <= float(ROLL.buffer)


## One press rolls the way you are moving, or backward with no movement input. Grounded only.
func roll() -> void:
	if not alive or rolling() or _roll_cd > 0.0 or not is_on_floor():
		return
	if not spend(float(ROLL.cost)):
		audio.play("empty", 0.6, -4.0)
		return
	var basis_y := Basis(Vector3.UP, rotation.y)
	var dir := basis_y * Vector3(_input.x, 0, _input.y)
	if dir.length() < 0.2:
		dir = basis_y * Vector3(0, 0, 1)
	_roll_dir = dir.normalized()
	_roll_t = 0.0
	_roll_perfect = false
	collision_mask = 1 | 4           # a roll stops at enemy bodies, not only at walls
	if sword:
		sword.cancel()
	audio.play("roll", randf_range(0.95, 1.05), -3.0)


func end_roll() -> void:
	if not rolling():
		return
	_roll_t = -1.0
	_roll_cd = float(ROLL.cooldown)
	collision_mask = 1


## Asked by the game when a direct attack (a strike, a bolt) reaches the player. True if the roll
## evades it; one evaded in the perfect window opens the Phase Cut.
func try_evade() -> bool:
	if not rolling():
		return false
	var ev: Array = ROLL.evade
	if _roll_t < float(ev[0]) or _roll_t > float(ev[1]):
		return false
	evades += 1
	var pf: Array = ROLL.perfect
	if _roll_t <= float(pf[1]) and not _roll_perfect:
		_roll_perfect = true
		perfects += 1
		if sword:
			sword.on_perfect_dodge()
		perfect_dodge.emit()
	return true


## Whether there is walkable ground a step ahead (a roll stops before an unwalkable drop).
func _floor_ahead(dir: Vector3) -> bool:
	var from := global_position + dir * 0.6 + Vector3(0, 0.4, 0)
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -1.3, 0), 1, [get_rid()])
	var r := get_world_3d().direct_space_state.intersect_ray(q)
	return not r.is_empty() and (r.normal as Vector3).y > 0.6


## The Phase Cut's lunge: a step forward that stops on whatever it meets. False if it hit something.
func lunge(step: float) -> bool:
	var fwd := -global_basis.z
	fwd.y = 0.0
	if not _floor_ahead(fwd.normalized()):
		return false
	collision_mask = 1 | 4
	var hit := move_and_collide(fwd.normalized() * step)
	collision_mask = 1 if not rolling() else 1 | 4
	return hit == null


func _physics_process(dt: float) -> void:
	if not alive:
		camera.position = camera.position.lerp(Vector3(0, -1.2, 0), dt * 3.0)
		camera.rotation.z = lerpf(camera.rotation.z, 0.5, dt * 3.0)
		return
	var input := Vector2.ZERO
	var want_sprint := false
	var trigger := false
	var aiming := false
	var jump := false
	if bot:
		input = Vector2(bot_move.x, bot_move.z)
		trigger = bot_fire and not sword_out()
		_input = input
		if bot_dodge:
			roll()
		if sword_out():
			if bot_light:
				sword.press_light()
			if bot_heavy:
				sword.press_heavy()
		bot_light = false
		bot_heavy = false
		bot_dodge = false
		var to := bot_look - camera.global_position
		if to.length() > 0.1:
			var yaw := atan2(-to.x, -to.z)
			rotation.y = lerp_angle(rotation.y, yaw, minf(dt * 12.0, 1.0))
			_pitch = lerpf(_pitch, atan2(to.y, Vector2(to.x, to.z).length()), minf(dt * 12.0, 1.0))
	elif Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		want_sprint = Input.is_action_pressed("sprint")
		trigger = Input.is_action_pressed("fire") and not sword_out()
		aiming = (_aim_toggled if settings.data.controls.toggle_aim else Input.is_action_pressed("aim")) and not sword_out()
		jump = Input.is_action_just_pressed("jump")
	_input = input
	var basis_y := Basis(Vector3.UP, rotation.y)
	var dir := basis_y * Vector3(input.x, 0, input.y)
	sprinting = want_sprint and input.y < -0.1 and not trigger and arsenal.aim < 0.2 and not (sword_out() and sword.busy())
	var spd := (SPRINT if sprinting else WALK) * (float(arsenal.current_stats().get("slow", 1.0)) if arsenal.spin > 0.0 or trigger else 1.0)
	var target := dir * spd
	var accel := 60.0 if is_on_floor() else 12.0
	if sword_out() and sword.busy():
		target *= 0.45              # you can step while you swing, not run
	velocity.x = move_toward(velocity.x, target.x, accel * dt)
	velocity.z = move_toward(velocity.z, target.z, accel * dt)
	_roll_cd = maxf(_roll_cd - dt, 0.0)
	if rolling():
		# 3 m over 0.55 s, fastest at the start: v = 2d/T * (1 - t/T)
		_roll_t += dt
		var T := float(ROLL.time)
		if _roll_t >= T or not _floor_ahead(_roll_dir):
			end_roll()
			velocity.x = 0.0
			velocity.z = 0.0
		else:
			var v := 2.0 * float(ROLL.distance) / T * (1.0 - _roll_t / T)
			velocity.x = _roll_dir.x * v
			velocity.z = _roll_dir.z * v
		jump = false
	if is_on_floor():
		if jump:
			velocity.y = JUMP
	else:
		velocity.y -= GRAVITY * dt
	move_and_slide()
	if rolling():
		# stop at walls, props and Hive bodies rather than sliding along them
		for i in get_slide_collision_count():
			if get_slide_collision(i).get_normal().y < 0.6:
				end_roll()
				break
	if global_position.y < -10.0:
		global_position = game.level.player_start
	moving = clampf(Vector2(velocity.x, velocity.z).length() / WALK, 0.0, 1.5) if is_on_floor() else 0.0
	if is_on_floor() and not _was_floor:
		audio.play("land", 1.0, -6.0)
	_was_floor = is_on_floor()
	_step += dt * moving * (1.4 if sprinting else 1.0)
	if _step > 0.42:
		_step = 0.0
		audio.play("step", randf_range(0.9, 1.1), -12.0)
	# shooting (the gun is down while the sword is out or during a roll)
	var guns_free := not sword_out() and not rolling()
	var shot: Dictionary = arsenal.tick(dt, trigger and guns_free, (_fire_pressed or (bot and trigger)) and guns_free, aiming and guns_free, moving, not is_on_floor())
	_fire_pressed = false
	if sword:
		sword.tick(dt)
	# stamina comes back after a moment without spending
	_since_spend += dt
	stamina_flash = maxf(stamina_flash - dt, 0.0)
	if _since_spend >= float(STAMINA.delay):
		stamina = minf(stamina + float(STAMINA.regen) * dt, stamina_max)
	if shot.fired:
		_recoil += float(shot.kick) * 0.012
	_recoil = move_toward(_recoil, 0.0, dt * 0.35)
	var kick := minf(_recoil, 0.15)
	head.rotation.x = _pitch + kick
	if shot.fired and _recoil > 0.0:
		_pitch += float(shot.kick) * 0.004   # some of the kick stays
	# camera: bob, shake, field of view
	var bob_s: float = game.head_bob_scale()
	var t := Time.get_ticks_msec() / 1000.0
	camera.position = Vector3(sin(t * 9.0 * (1.3 if sprinting else 1.0)) * 0.03, absf(cos(t * 9.0 * (1.3 if sprinting else 1.0))) * 0.04, 0) * moving * bob_s
	if rolling() and not settings.data.gameplay.get("reduce_motion", false):
		# a brief dip; the horizon stays level (no roll of the camera)
		camera.position.y -= 0.22 * sin(PI * clampf(_roll_t / float(ROLL.time), 0.0, 1.0))
	_shake = maxf(_shake - dt * 2.5, 0.0)
	var sh := _shake * _shake * float(settings.data.gameplay.shake) / 100.0
	camera.rotation = Vector3(randf_range(-1, 1) * sh * 0.03, randf_range(-1, 1) * sh * 0.03, randf_range(-1, 1) * sh * 0.02)
	var fov: float = settings.data.video.fov
	camera.fov = lerpf(camera.fov, fov * lerpf(1.0, 0.72, arsenal.aim) + (6.0 if sprinting else 0.0), minf(dt * 10.0, 1.0))
	# health comes back after a while
	_since_hurt += dt
	var medic: int = game.campaign.gear.get("medic", 0)
	if _since_hurt > 4.0 / (1.0 + medic * 0.5) and hp < max_hp:
		hp = minf(hp + 6.0 * (1.0 + medic) * dt, max_hp)
	pulse_cd = maxf(pulse_cd - dt, 0.0)


func pulse() -> void:
	if pulse_cd > 0.0 or not alive:
		return
	pulse_cd = pulse_max
	_shake = 0.6
	pulsed.emit(global_position)


func hurt(amount: float, from: Vector3) -> void:
	if not alive:
		return
	hp -= amount
	_since_hurt = 0.0
	_shake = minf(_shake + amount / 25.0, 1.0)
	damaged.emit(amount, from)
	if hp <= 0.0:
		hp = 0.0
		alive = false
		died.emit()


func heal(amount: float) -> void:
	hp = minf(hp + amount, max_hp)


func shake(v: float) -> void:
	_shake = minf(_shake + v, 1.2)
