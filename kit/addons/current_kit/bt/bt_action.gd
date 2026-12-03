## Calls [member method] on the agent each tick and uses what it returns:
## [constant BTNode.SUCCESS], [constant BTNode.FAILURE] or
## [constant BTNode.RUNNING]; [code]true[/code] / [code]false[/code] for
## success / failure; nothing ([code]null[/code]) for success.
## [codeblock]
## func move_to_cover(ctx: BTContext) -> int:   # with pass_context on
##     if position.distance_to(cover) < 4.0:
##         return BTNode.SUCCESS
##     velocity = position.direction_to(cover) * speed
##     return BTNode.RUNNING
## [/codeblock]
## Extend this class instead to write an action as its own node.
@tool
class_name BTAction
extends BTNode

## The agent's method to call.
@export var method: StringName
## Extra arguments, after the context when [member pass_context] is on.
@export var args: Array = []
## Pass the [BTContext] as the first argument.
@export var pass_context := false
## Called on the agent (with the same arguments) when a running action is
## aborted, to stop whatever it started.
@export var abort_method: StringName


func _tick(ctx: BTContext) -> int:
	if method == &"":
		return SUCCESS  # a subclass that overrides _tick does not get here
	return _result(_call(ctx, method))


func _abort(ctx: BTContext) -> void:
	if abort_method != &"":
		_call(ctx, abort_method)


func _call(ctx: BTContext, m: StringName) -> Variant:
	var a := ctx.agent
	if a == null or not a.has_method(m):
		push_error("%s: the agent has no method %s" % [name(), m])
		return FAILURE
	if args.is_empty():
		return a.call(m, ctx) if pass_context else a.call(m)
	return a.callv(m, ([ctx] + args) if pass_context else args)


func _result(r: Variant) -> int:
	match typeof(r):
		TYPE_NIL:
			return SUCCESS
		TYPE_BOOL:
			return SUCCESS if r else FAILURE
		TYPE_INT:
			return r
	push_error("%s: %s returned %s; expected a status, a bool or nothing" % [name(), method, type_string(typeof(r))])
	return FAILURE


func _check() -> PackedStringArray:
	if method == &"" and get_script() == preload("bt_action.gd"):
		return PackedStringArray(["has no method"])
	return PackedStringArray()
