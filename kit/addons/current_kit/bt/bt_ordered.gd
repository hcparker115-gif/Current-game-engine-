## Shared logic of [BTSequence] and [BTSelector]: run children one at a time
## until one returns [member stop_on]; otherwise give the other result.
@tool
@abstract
class_name BTOrdered
extends BTComposite

## Re-run earlier children every tick instead of resuming at the running one.
## If an earlier child now stops the run (a condition no longer holds, a
## higher-priority branch now applies), the running child is aborted. Use it
## for guards: [code]reactive sequence[[can_see_enemy, chase]][/code].
@export var reactive := false
## Visit the children in a random order, shuffled at the start of each run
## with the agent's seeded [member BTContext.rng].
@export var random_order := false

var stop_on := FAILURE


func _enter(ctx: BTContext) -> void:
	var m := ctx.mem(self)
	m.at = 0
	m.order = null
	if random_order:
		var order := range(children.size())
		for i in range(order.size() - 1, 0, -1):  # Fisher-Yates
			var j := ctx.rng.randi_range(0, i)
			var t: int = order[i]
			order[i] = order[j]
			order[j] = t
		m.order = order


func _tick(ctx: BTContext) -> int:
	var m := ctx.mem(self)
	var was: int = m.at
	var order: Variant = m.order
	var pass_result := SUCCESS + FAILURE - stop_on
	var n := children.size()
	for k in range(0 if reactive else was, n):
		var c: BTNode = children[order[k]] if order != null else children[k]
		var s := c.tick(ctx)
		if s == pass_result:
			continue  # this child passed; on to the next
		if k != was:
			# A different child decided: stop the one that was running.
			(children[order[was]] if order != null else children[was]).abort(ctx)
		m.at = k
		return s
	if was < n:
		(children[order[was]] if order != null else children[was]).abort(ctx)
	return pass_result


func _abort(ctx: BTContext) -> void:
	pass  # running children are aborted by BTNode.abort
