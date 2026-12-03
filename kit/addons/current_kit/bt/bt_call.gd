## A leaf that runs a [Callable] with the [BTContext]: the code-only form of
## [BTAction], made by [method BT.run] and [method BT.when]. Its return value
## is read as [BTAction] reads one. A tree using it can't be saved as a file.
@tool
class_name BTCall
extends BTAction

var fn: Callable
## A condition: a RUNNING result counts as failure.
var condition := false


func _tick(ctx: BTContext) -> int:
	if not fn.is_valid():
		push_error("%s: the callable is not valid" % name())
		return FAILURE
	var s := _result(fn.call(ctx))
	return FAILURE if condition and s == RUNNING else s


func _check() -> PackedStringArray:
	return PackedStringArray(["has no callable"]) if not fn.is_valid() else PackedStringArray()
