## A node with children, run in order. See [BTSequence], [BTSelector] and [BTParallel].
@tool
@abstract
class_name BTComposite
extends BTNode

@export var children: Array[BTNode] = []


func get_child_nodes() -> Array[BTNode]:
	return children


func _check() -> PackedStringArray:
	return PackedStringArray(["has no children"]) if children.is_empty() else PackedStringArray()
