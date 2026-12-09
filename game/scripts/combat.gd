# Shared swing geometry: who a swing reaches. Hits are resolved once, at the start of the active phase,
# against an arc in front of the attacker (deterministic and cheap; the timings carry the feel).
class_name Combat
extends RefCounted


## True when `target_pos` lies within `reach` (plus the target's radius) and inside the arc centred on
## `facing` (a horizontal unit vector).
static func in_swing(origin: Vector3, facing: Vector3, target_pos: Vector3, target_radius: float,
		reach: float, arc_deg: float) -> bool:
	var d := target_pos - origin
	d.y = 0.0
	var dist := d.length()
	if dist > reach + target_radius:
		return false
	if dist < 0.05:
		return true
	return rad_to_deg(facing.angle_to(d / dist)) <= arc_deg * 0.5


## Horizontal unit vector from yaw (radians); yaw 0 faces -Z, as Godot's forward.
static func facing_from_yaw(yaw: float) -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


static func yaw_toward(from: Vector3, to: Vector3) -> float:
	var d := to - from
	return atan2(-d.x, -d.z)
