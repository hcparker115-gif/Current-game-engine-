## Swaps its child's success and failure. "Not".
@tool
class_name BTInverter
extends BTDecorator


func _tick(ctx: BTContext) -> int:
	var s := _tick_child(ctx)
	return s if s == RUNNING else SUCCESS + FAILURE - s
