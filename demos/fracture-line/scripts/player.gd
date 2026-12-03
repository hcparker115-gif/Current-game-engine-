## The Sentinel: first-person movement, looking, health, the hard-light pulse,
## and the guns in hand (weapons.gd). Reads input through the rebindable actions.
extends CharacterBody3D

const Weapons := preload("res://scripts/weapons.gd")

signal damaged(amount: float, from: Vector3)
signal died
signal pulsed(at: Vector3)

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
		_fire_pressed = true
	elif ev.is_action_pressed("reload"):
		arsenal.start_reload()
	elif ev.is_action_pressed("pulse"):
		pulse()
	elif ev.is_action_pressed("next_weapon"):
		arsenal.cycle(1)
	elif ev.is_action_pressed("prev_weapon"):
		arsenal.cycle(-1)
	elif ev.is_action_pressed("aim") and settings.data.controls.toggle_aim:
		_aim_toggled = not _aim_toggled
	else:
		for i in 6:
			if ev.is_action_pressed("weapon_%d" % (i + 1)):
				arsenal.switch_to(i)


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
		trigger = bot_fire
		var to := bot_look - camera.global_position
		if to.length() > 0.1:
			var yaw := atan2(-to.x, -to.z)
			rotation.y = lerp_angle(rotation.y, yaw, minf(dt * 12.0, 1.0))
			_pitch = lerpf(_pitch, atan2(to.y, Vector2(to.x, to.z).length()), minf(dt * 12.0, 1.0))
	elif Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		want_sprint = Input.is_action_pressed("sprint")
		trigger = Input.is_action_pressed("fire")
		aiming = _aim_toggled if settings.data.controls.toggle_aim else Input.is_action_pressed("aim")
		jump = Input.is_action_just_pressed("jump")
	var basis_y := Basis(Vector3.UP, rotation.y)
	var dir := basis_y * Vector3(input.x, 0, input.y)
	sprinting = want_sprint and input.y < -0.1 and not trigger and arsenal.aim < 0.2
	var spd := (SPRINT if sprinting else WALK) * (float(arsenal.current_stats().get("slow", 1.0)) if arsenal.spin > 0.0 or trigger else 1.0)
	var target := dir * spd
	var accel := 60.0 if is_on_floor() else 12.0
	velocity.x = move_toward(velocity.x, target.x, accel * dt)
	velocity.z = move_toward(velocity.z, target.z, accel * dt)
	if is_on_floor():
		if jump:
			velocity.y = JUMP
	else:
		velocity.y -= GRAVITY * dt
	move_and_slide()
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
	# shooting
	var shot: Dictionary = arsenal.tick(dt, trigger, _fire_pressed or (bot and trigger), aiming, moving, not is_on_floor())
	_fire_pressed = false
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
