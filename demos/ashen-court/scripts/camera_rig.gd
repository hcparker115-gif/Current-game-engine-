# Third-person orbit camera from the style overlay: about 4.5 m behind and 0.6 m over the right shoulder,
# a spring arm so walls never come between the camera and the hero, and lock-on that keeps the target
# framed. Also the player's controller: turns stick and keys into a world-space move vector relative to
# the camera.
class_name CameraRig
extends Node3D

const DISTANCE := 4.5
const SHOULDER := 0.85
const PIVOT_HEIGHT := 1.75
const PITCH_MIN := -55.0
const PITCH_MAX := 35.0
const STICK_SPEED := 160.0          # degrees per second at full deflection
const LOCK_RANGE := 14.0

var hero: Hero
var cam: Camera3D
var arm: SpringArm3D
var yaw := 0.0
var pitch := -14.0
var lock_target: Node3D
var input_enabled := true



func setup(h: Hero) -> void:
	hero = h
	arm = SpringArm3D.new()
	arm.spring_length = DISTANCE
	arm.margin = 0.2
	arm.collision_mask = 1
	var sph := SphereShape3D.new()
	sph.radius = 0.25
	arm.shape = sph
	arm.add_excluded_object(h.get_rid())
	add_child(arm)
	cam = Camera3D.new()
	cam.fov = 62.0
	cam.near = 0.1
	cam.far = 200.0
	arm.add_child(cam)
	cam.current = true
	global_position = h.global_position + Vector3.UP * PIVOT_HEIGHT


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and lock_target == null:
		yaw -= deg_to_rad(event.relative.x * Settings.mouse_sensitivity)
		var dy: float = event.relative.y * Settings.mouse_sensitivity * (-1.0 if Settings.invert_y else 1.0)
		pitch = clampf(pitch - dy, PITCH_MIN, PITCH_MAX)


func _process(delta: float) -> void:
	if not is_instance_valid(hero):
		return
	if input_enabled:
		var look := Input.get_vector("look_left", "look_right", "look_up", "look_down")
		if lock_target == null:
			yaw -= deg_to_rad(look.x * STICK_SPEED * delta)
			pitch = clampf(pitch - look.y * STICK_SPEED * 0.6 * delta * (-1.0 if Settings.invert_y else 1.0),
				PITCH_MIN, PITCH_MAX)
		if Input.is_action_just_pressed("lock_on"):
			toggle_lock()
	if lock_target != null and (not is_instance_valid(lock_target) or not lock_target.alive()
			or lock_target.global_position.distance_to(hero.global_position) > LOCK_RANGE * 1.3):
		lock_target = _find_target()      # the locked enemy fell: move on to the next
	hero.lock_target = lock_target
	if lock_target != null:
		var to := lock_target.global_position - hero.global_position
		var want := atan2(-to.x, -to.z)
		yaw = lerp_angle(yaw, want, minf(1.0, delta * 8.0))
		pitch = lerpf(pitch, -20.0, minf(1.0, delta * 4.0))   # look down past the hero's shoulder at the target
	var target := hero.global_position + Vector3.UP * PIVOT_HEIGHT
	global_position = global_position.lerp(target, minf(1.0, delta * 14.0))
	rotation = Vector3(deg_to_rad(pitch), yaw, 0.0)
	arm.position = Vector3(SHOULDER, 0.0, 0.0)


func toggle_lock() -> void:
	lock_target = null if lock_target != null else _find_target()


func _find_target() -> Node3D:
	# The living enemy nearest the centre of view, within range.
	var best: Node3D = null
	var best_score := INF
	var fwd := Combat.facing_from_yaw(yaw)
	for e in get_tree().get_nodes_in_group("enemies"):
		if not e.alive():
			continue
		var d: Vector3 = e.global_position - hero.global_position
		d.y = 0.0
		var dist := d.length()
		if dist > LOCK_RANGE:
			continue
		var ang := fwd.angle_to(d.normalized()) if dist > 0.01 else 0.0
		var score := ang * 6.0 + dist
		if score < best_score:
			best_score = score
			best = e
	return best


# ------------------------------------------------------------------ controller interface (player input)

func move_vector() -> Vector3:
	if not input_enabled:
		return Vector3.ZERO
	var v := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var world := Vector3(v.x, 0.0, v.y).rotated(Vector3.UP, yaw)
	return world.limit_length(1.0)


func pressed(action: String) -> bool:
	return input_enabled and Input.is_action_pressed(action)


func just_pressed(action: String) -> bool:
	return input_enabled and Input.is_action_just_pressed(action)
