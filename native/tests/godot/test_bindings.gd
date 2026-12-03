# Behaviour tests for Current Native's bindings, run inside a real Godot.
# Prints "BINDINGS OK" and exits 0 when every check passes.
#
#   godot --headless --path native/tests/godot -s test_bindings.gd
extends SceneTree

var checks := 0
var failed := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		printerr("FAIL ", what)


func _init() -> void:
	_deterministic_math()
	_golden_trace()
	print("%d checks, %d failed" % [checks, failed])
	print("BINDINGS OK" if failed == 0 else "BINDINGS FAILED")
	quit(1 if failed else 0)


func _deterministic_math() -> void:
	var D = DeterministicMath
	# Values JavaScript (V8) prints for the same calls.
	check(D.sin(1.0) == 0.8414709848078965, "sin(1) matches V8")
	check(D.cos(1.0) == 0.5403023058681398, "cos(1) matches V8")
	check(D.atan2(1.0, -1.0) == 2.356194490192345, "atan2 matches V8")
	check(D.exp(1.0) == 2.718281828459045, "exp(1) is Math.E")
	check(D.log(10.0) == 2.302585092994046, "log(10) matches V8")
	check(D.hypot(3.0, 4.0) == 5.0, "hypot")
	check(D.hash01(1, 2, 3) == D.hash01(1, 2, 3) and D.hash01(1, 2, 3) != D.hash01(1, 2, 4), "hash01 is a pure function")
	var h: float = D.hash01(123)
	check(h >= 0.0 and h < 1.0, "hash01 is in [0, 1)")


func _golden_trace() -> void:
	var state := {"units": [Vector2(1, 2), Vector2(3, 4)], "hp": PackedFloat32Array([10.0, 7.5]), "turn": 3}
	check(GoldenTrace.hash(state) == GoldenTrace.hash(state.duplicate(true)), "equal values hash equally")
	check(GoldenTrace.hash(1) != GoldenTrace.hash(1.0), "int and float hash differently")
	check(GoldenTrace.hash(NAN) == GoldenTrace.hash(-NAN), "every NaN hashes the same")
	check(GoldenTrace.hash([1, [2, 3]]) != GoldenTrace.hash([[1, 2], 3]), "nesting matters")

	var a := _run(0)
	check(a.get_checkpoint_count() == 5, "five checkpoints recorded")
	var path := "user://golden_test.txt"
	check(a.save(path) == OK, "saved")
	var same := _run(0).compare_file(path)
	check(same.ok and same.matched == 5 and same.expected == 5, "an identical run matches")
	var off := _run(3).compare_file(path)
	check(not off.ok and off.matched == 3, "a change at step 30 is found at checkpoint 4")
	check(String(off.message).contains("last match: 20 world"), "the report names the last matching checkpoint")
	var missing := _run(0).compare_file("user://does_not_exist.txt")
	check(not missing.ok and String(missing.message).contains("record one"), "a missing golden file is explained")
	var bad := a.compare_text("not a trace")
	check(not bad.ok and String(bad.message).contains("malformed"), "a malformed golden file is explained")
	var t := GoldenTrace.new()
	check(t.put(1).put("x") == t, "put() chains")
	t.clear()
	check(t.get_checkpoint_count() == 0 and t.get_text() == "", "clear() empties the trace")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# A toy simulation: five steps, one checkpoint each. `bump` changes the state at
# checkpoint index `bump` (0 means never).
func _run(bump: int) -> GoldenTrace:
	var t := GoldenTrace.new()
	var pos := Vector2.ZERO
	for i in 5:
		pos += Vector2(DeterministicMath.cos(i), DeterministicMath.sin(i))
		if bump > 0 and i == bump:
			pos.x += 0.001
		t.put(pos).put(i)
		t.checkpoint(i * 10, "world", "x=%.2f" % pos.x)
	return t
