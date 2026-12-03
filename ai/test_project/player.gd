extends CharacterBody2D

signal jumped

const SPEED := 250.0
const JUMP := -400.0
var gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y += gravity * delta
	if Input.is_action_just_pressed("jump"):
		velocity.y = JUMP
		print("PLAYER_JUMPED")
		jumped.emit()
	move_and_slide()
