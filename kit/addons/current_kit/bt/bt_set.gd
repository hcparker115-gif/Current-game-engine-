## Writes [member value] to a blackboard entry (or removes it), then succeeds.
@tool
class_name BTSet
extends BTNode

@export var key: StringName
@export var value: Variant
@export var erase := false


func _tick(ctx: BTContext) -> int:
	if erase:
		ctx.blackboard.erase(key)
	else:
		ctx.blackboard[key] = value
	return SUCCESS


func _check() -> PackedStringArray:
	return PackedStringArray(["has no key"]) if key == &"" else PackedStringArray()
