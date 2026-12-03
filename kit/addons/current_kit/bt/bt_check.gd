## Compares a blackboard entry with [member value]. Succeeds when the
## comparison holds. A missing key fails every comparison except
## [code]missing[/code].
@tool
class_name BTCheck
extends BTNode

@export var key: StringName
@export_enum("==", "!=", "<", "<=", ">", ">=", "exists", "missing", "truthy") var op := "=="
@export var value: Variant


func _tick(ctx: BTContext) -> int:
	var bb := ctx.blackboard
	if op == "missing":
		return FAILURE if bb.has(key) else SUCCESS
	if not bb.has(key):
		return FAILURE
	var v: Variant = bb[key]
	var ok := false
	match op:
		"exists": ok = true
		"truthy": ok = bool(v) if typeof(v) != TYPE_OBJECT else is_instance_valid(v)
		"==": ok = _same(v, value)
		"!=": ok = not _same(v, value)
		_:
			if not (typeof(v) in [TYPE_INT, TYPE_FLOAT] and typeof(value) in [TYPE_INT, TYPE_FLOAT]):
				push_error("%s: %s %s needs numbers, got %s and %s" % [name(), key, op, type_string(typeof(v)), type_string(typeof(value))])
				return FAILURE
			match op:
				"<": ok = v < value
				"<=": ok = v <= value
				">": ok = v > value
				">=": ok = v >= value
	return SUCCESS if ok else FAILURE


static func _same(a: Variant, b: Variant) -> bool:
	if typeof(a) in [TYPE_INT, TYPE_FLOAT] and typeof(b) in [TYPE_INT, TYPE_FLOAT]:
		return a == b
	return typeof(a) == typeof(b) and a == b


func _check() -> PackedStringArray:
	return PackedStringArray(["has no key"]) if key == &"" else PackedStringArray()
