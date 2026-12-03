## Fails, aborting its child, if the child is still running after
## [member seconds] of tree time.
@tool
class_name BTTimeLimit
extends BTDecorator

@export_range(0.0, 3600.0, 0.01, "suffix:s") var seconds := 5.0


func _enter(ctx: BTContext) -> void:
	ctx.mem(self).until = ctx.start_time() + seconds


func _tick(ctx: BTContext) -> int:
	var s := _tick_child(ctx)
	if s == RUNNING and ctx.reached(ctx.mem(self).until):
		child.abort(ctx)
		return FAILURE
	return s
