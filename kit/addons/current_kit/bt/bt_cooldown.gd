## After its child finishes, fails straight away for [member seconds] of tree
## time instead of running it. "At most once every N seconds."
@tool
class_name BTCooldown
extends BTDecorator

@export_range(0.0, 3600.0, 0.01, "suffix:s") var seconds := 1.0


func _tick(ctx: BTContext) -> int:
	var p := ctx.persistent(self)
	if ctx.start_time() + 1e-9 < p.get("ready_at", -INF):
		return FAILURE
	var s := _tick_child(ctx)
	if s != RUNNING:
		p.ready_at = ctx.start_time() + seconds
	return s
