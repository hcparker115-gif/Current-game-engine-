## Runs for [member seconds] of tree time, plus up to [member random_extra]
## seconds drawn from the agent's seeded random numbers, then succeeds.
@tool
class_name BTWait
extends BTNode

@export_range(0.0, 3600.0, 0.01, "suffix:s") var seconds := 1.0
@export_range(0.0, 3600.0, 0.01, "suffix:s") var random_extra := 0.0


func _enter(ctx: BTContext) -> void:
	var extra := ctx.rng.randf() * random_extra if random_extra > 0.0 else 0.0
	ctx.mem(self).until = ctx.start_time() + seconds + extra


func _tick(ctx: BTContext) -> int:
	return SUCCESS if ctx.reached(ctx.mem(self).until) else RUNNING
