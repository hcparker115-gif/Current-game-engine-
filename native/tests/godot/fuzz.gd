# Binding fuzz test for Current Native.
#
# Calls every method of every Current Native class thousands of times with
# hostile arguments (wrong types, wrong array sizes, NaN, infinities, huge and
# negative numbers) in random order. Bad input must produce an engine error,
# never a crash. Prints "FUZZ OK" and exits 0 when it survives.
#
#   godot --headless --path native/tests/godot -s fuzz.gd [-- --rounds=N --seed=S]
extends SceneTree

const CLASSES := ["CrowdSim", "DeterministicMath", "GoldenTrace", "FlowField", "SpatialQuery", "ProjectileSim"]
# Methods that legitimately take a long time with a large state are still called,
# just with bounded sizes; nothing is skipped.
var rng := RandomNumberGenerator.new()
var calls := 0


func _init() -> void:
	var rounds := 4000
	var fuzz_seed := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--rounds="):
			rounds = int(a.substr(9))
		elif a.begins_with("--seed="):
			fuzz_seed = int(a.substr(7))
	rng.seed = fuzz_seed
	for cls in CLASSES:
		if not ClassDB.class_exists(cls):
			printerr("FUZZ FAIL: class %s is not registered (did the extension load?)" % cls)
			quit(2)
			return
		var methods: Array = []
		for m in ClassDB.class_get_method_list(cls, true):
			if not String(m.name).begins_with("_"):
				methods.append(m)
		printerr("fuzzing %s: %d methods, %d rounds, seed %d" % [cls, methods.size(), rounds, fuzz_seed])
		for life in 4:
			var obj: Object = ClassDB.instantiate(cls)
			if obj is Node:
				root.add_child(obj)   # rendering paths only run inside the tree
			_setup(obj, life)
			for r in rounds:
				var m: Dictionary = methods[rng.randi() % methods.size()]
				var args: Array = []
				var n: int = m.args.size()
				# Sometimes the wrong number of arguments, too.
				if rng.randf() < 0.05:
					n = maxi(0, n + rng.randi_range(-1, 1))
				for i in n:
					var t: int = m.args[i].type if i < m.args.size() else TYPE_NIL
					args.append(_value(t))
				if m.name == "save" and not args.is_empty():
					# A path the fuzz made up would be written wherever Godot was started from.
					args[0] = ["", "user://no/such/dir/t", "user://fuzz_%s.trace" % str(args[0]).md5_text().left(1)][rng.randi() % 3]
				obj.callv(m.name, args)
				calls += 1
			if obj is Node:
				obj.queue_free()
			elif not obj is RefCounted:
				obj.free()
			await process_frame
	printerr("FUZZ OK: %d calls survived" % calls)
	quit(0)


## A plausible world first, so deep code paths are reached, not just input checks.
func _setup(o: Object, life: int) -> void:
	if o is SpatialQuery:
		_fill_targets(o, 300 * (life + 1))
		return
	if o is ProjectileSim:
		var t := SpatialQuery.new()
		_fill_targets(t, 200)
		o.targets = t
		o.world = root.world_3d
		o.world_collision_mask = 1 if life % 2 == 0 else 0
		for i in 300:
			o.spawn(Vector3(rng.randf_range(-40, 40), 1, rng.randf_range(-40, 40)), Vector3(rng.randf_range(-60, 60), rng.randf_range(-5, 5), rng.randf_range(-60, 60)),
				1.0, 0.05, 2.0, 0xFFFFFFFF, i % 200 + 1, i % 3, i, float(i % 2))
		return
	if not o.has_method("configure"):
		return
	var w := 24 + life * 8
	var h := 16 + life * 4
	if o is FlowField:
		o.configure(Vector2i(w, h), 8.0)
		var b := PackedByteArray()
		b.resize(w * h)
		for i in b.size():
			b[i] = 1 if rng.randf() < 0.2 else 0
		o.set_blocked(b)
		o.set_goals([Vector2i(w - 2, h / 2), Vector2i(1, 1)])
		o.rebuild()
		return
	o.configure(w, h, 8.0, life + 1)
	o.add_kind({"name": "a", "speed": 2.0, "radius": 0.3})
	o.add_kind({"name": "b", "speed": 4.0, "radius": 0.25, "range": 3.0})
	var goal := PackedInt32Array([w * (h / 2) + w - 2])
	o.set_goal(goal, Rect2((w - 2) * 8, (h / 2) * 8, 8, 8))
	o.rebuild_field()
	for i in 200:
		o.spawn(i % 2, Vector2(rng.randf() * w * 8, rng.randf() * h * 8), 10.0, 2.0, 0.5, i % 7 == 0)


func _fill_targets(q: SpatialQuery, n: int) -> void:
	for i in n:
		q.set_item(i + 1, Vector3(rng.randf_range(-40, 40), rng.randf_range(0, 2), rng.randf_range(-40, 40)), rng.randf_range(0.1, 1.5), 1 << (i % 3))


func _num() -> float:
	match rng.randi() % 12:
		0: return NAN
		1: return INF
		2: return -INF
		3: return 0.0
		4: return -1.0
		5: return 1e30
		6: return -1e30
		7: return float(rng.randi_range(-5, 5))
		_: return rng.randf_range(-50.0, 300.0)


func _int() -> int:
	match rng.randi() % 10:
		0: return -1
		1: return 0
		2: return 0x7fffffffffffffff
		3: return -0x7fffffffffffffff
		4: return 0xffffffff
		5: return rng.randi_range(1 << 20, 1 << 30)   # absurd sizes must be refused, not allocated
		_: return rng.randi_range(-3, 400)


func _array_len() -> int:
	match rng.randi() % 6:
		0: return 0
		1: return 1
		2: return rng.randi_range(2, 64)
		_: return rng.randi_range(0, 4096)


func _value(t: int) -> Variant:
	# One call in eight gets a value of the wrong type entirely.
	if rng.randf() < 0.125:
		t = [TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_VECTOR2, TYPE_DICTIONARY, TYPE_ARRAY, TYPE_OBJECT][rng.randi() % 9]
	match t:
		TYPE_NIL: return null
		TYPE_BOOL: return rng.randf() < 0.5
		TYPE_INT: return _int()
		TYPE_FLOAT: return _num()
		TYPE_STRING: return ["", "x", "\u0000", "🙂".repeat(50)][rng.randi() % 4]
		TYPE_VECTOR2: return Vector2(_num(), _num())
		TYPE_VECTOR3: return Vector3(_num(), _num(), _num()) if rng.randf() < 0.5 else Vector3(rng.randf_range(-50, 50), rng.randf_range(-2, 3), rng.randf_range(-50, 50))
		TYPE_AABB: return AABB(Vector3(_num(), _num(), _num()), Vector3(_num(), _num(), _num()))
		TYPE_VECTOR2I: return Vector2i(_int() if rng.randf() < 0.3 else rng.randi_range(-3, 80), _int() if rng.randf() < 0.3 else rng.randi_range(-3, 60))
		TYPE_RECT2: return Rect2(_num(), _num(), _num(), _num())
		TYPE_COLOR: return Color(_num(), _num(), _num(), _num())
		TYPE_DICTIONARY:
			var d := {}
			for k in ["name", "speed", "radius", "range", "hunt_civilians", "struct_seek", "aggro_melee", "aggro_ranged", "civ_seek", "color", "outline", "bar_min_hp"]:
				if rng.randf() < 0.5:
					d[k] = [_num(), _int(), "s", null, Color.RED][rng.randi() % 5]
			return d
		TYPE_ARRAY:
			if rng.randf() < 0.5:
				return [_num(), null, "x"]
			var cells: Array[Vector2i] = []
			for i in rng.randi_range(0, 40):
				cells.append(_value(TYPE_VECTOR2I) if rng.randf() < 0.9 else Vector2i(-1, 99999))
			return cells
		TYPE_OBJECT:
			match rng.randi() % 6:
				0: return null
				1: return root
				2: return SpatialQuery.new()
				3: return root.world_3d
				4:
					var mm := MultiMesh.new()
					mm.transform_format = MultiMesh.TRANSFORM_3D
					mm.use_colors = rng.randf() < 0.5
					return mm
				_:
					var mm2 := MultiMesh.new()
					mm2.transform_format = MultiMesh.TRANSFORM_2D
					return mm2
		TYPE_PACKED_BYTE_ARRAY:
			var a := PackedByteArray()
			a.resize(_array_len())
			for i in a.size():
				a[i] = rng.randi() % 256
			return a
		TYPE_PACKED_INT32_ARRAY:
			var a := PackedInt32Array()
			for i in _array_len():
				a.append(_int() & 0xffffffff if rng.randf() < 0.3 else rng.randi_range(-10, 5000))
			return a
		TYPE_PACKED_INT64_ARRAY:
			var a := PackedInt64Array()
			for i in _array_len():
				a.append(_int())
			return a
		TYPE_PACKED_FLOAT32_ARRAY:
			var a := PackedFloat32Array()
			for i in _array_len():
				a.append(_num())
			return a
		TYPE_PACKED_VECTOR3_ARRAY:
			var a := PackedVector3Array()
			for i in _array_len():
				a.append(Vector3(_num(), _num(), _num()))
			return a
		TYPE_PACKED_VECTOR2_ARRAY:
			var a := PackedVector2Array()
			for i in _array_len():
				a.append(Vector2(_num(), _num()))
			return a
	return null
