## Runs its child again each time it finishes, one run per tick at most.
## Succeeds after [member times] runs (0: never; repeat forever). If the child
## fails, fails too, unless [member ignore_failure].
@tool
class_name BTRepeat
extends BTDecorator

@export_range(0, 1000000) var times := 0
@export var ignore_failure := false


func _enter(ctx: BTContext) -> void:
	ctx.mem(self).n = 0


func _tick(ctx: BTContext) -> int:
	var s := _tick_child(ctx)
	if s == RUNNING:
		return RUNNING
	if s == FAILURE and not ignore_failure:
		return FAILURE
	var m := ctx.mem(self)
	m.n += 1
	if times > 0 and m.n >= times:
		return SUCCESS
	return RUNNING
