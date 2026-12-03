## Calls [member method] on the agent and succeeds if it returns
## [code]true[/code], fails otherwise. Never runs for more than one tick.
@tool
class_name BTCondition
extends BTAction


func _tick(ctx: BTContext) -> int:
	if method == &"":
		return FAILURE
	var r: Variant = _call(ctx, method)
	match typeof(r):
		TYPE_INT:
			return SUCCESS if r == SUCCESS else FAILURE
		TYPE_BOOL:
			return SUCCESS if r else FAILURE
	push_error("%s: %s returned %s; a condition returns a bool" % [name(), method, type_string(typeof(r))])
	return FAILURE


func _check() -> PackedStringArray:
	return PackedStringArray(["has no method"]) if method == &"" else PackedStringArray()
