## The look of one enemy: everything you see, nothing the game rules depend on.
## Gameplay (hitbox, head height, speed, damage, timings) stays in enemy.gd and campaign.gd, so
## a look can be swapped (classic primitives, a forged model, later an art profile) without
## changing how the fight plays. Subclasses override the four hooks below.
extends Node3D

var kind := ""
var size := 1.0


## Build the visuals. def is the enemy's row in Campaign.ENEMIES.
func build(_kind: String, _def: Dictionary) -> void:
	pass


## Climbing out of a fracture: 1 = still underground, 0 = fully up.
func set_rise(f: float) -> void:
	position.y = -1.6 * clampf(f, 0.0, 1.0) * size


## Called every physics frame. stride: ground speed in m/s. windup: seconds left before the
## attack lands (-1 when not attacking); windup_total: the full wind-up time for this enemy.
func animate(_dt: float, _stride: float, _windup: float, _windup_total: float) -> void:
	pass


## Hit flash on/off.
func set_flash(_on: bool) -> void:
	pass


## Start the defeat; return how many seconds until the body can be removed.
func die() -> float:
	return 0.0
