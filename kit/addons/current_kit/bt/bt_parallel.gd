## Ticks every child each tick, in order, until enough have succeeded or
## failed. Then the children still running are aborted. "Do these at once":
## move while shooting, or watch a timer while working.
@tool
class_name BTParallel
extends BTComposite

## How many children must succeed for this node to succeed. 0 means all.
@export_range(0, 64) var success_count := 0
## How many children must fail for this node to fail. 0 means all.
@export_range(0, 64) var failure_count := 1


func _enter(ctx: BTContext) -> void:
	ctx.mem(self).done = {}


func _tick(ctx: BTContext) -> int:
	var done: Dictionary = ctx.mem(self).done
	var need_s := success_count if success_count > 0 else children.size()
	var need_f := failure_count if failure_count > 0 else children.size()
	var ok := 0
	var bad := 0
	for i in children.size():
		var s: int = done.get(i, RUNNING)
		if s == RUNNING:
			s = children[i].tick(ctx)
			if s != RUNNING:
				done[i] = s
		ok += int(s == SUCCESS)
		bad += int(s == FAILURE)
	var result := RUNNING
	if bad >= need_f:
		result = FAILURE
	elif ok >= need_s:
		result = SUCCESS
	elif ok + bad == children.size():
		result = FAILURE  # everyone finished without meeting either count
	if result != RUNNING:
		for c in children:
			c.abort(ctx)
	return result
