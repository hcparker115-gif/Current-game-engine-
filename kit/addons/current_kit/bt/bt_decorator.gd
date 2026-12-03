## A node with one child whose result or timing it changes.
@tool
@abstract
class_name BTDecorator
extends BTNode

@export var child: BTNode


func get_child_nodes() -> Array[BTNode]:
	return [child] if child != null else []


func _check() -> PackedStringArray:
	return PackedStringArray(["has no child"]) if child == null else PackedStringArray()


func _tick_child(ctx: BTContext) -> int:
	if child == null:
		return FAILURE
	return child.tick(ctx)
