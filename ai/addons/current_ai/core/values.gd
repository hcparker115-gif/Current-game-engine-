@tool
extends RefCounted
## Converts between JSON values (what the AI sends) and Godot Variants, strictly.
## Every conversion either succeeds exactly or returns an error explaining why —
## we never silently coerce a Color into black or a Vector2 into zero.


## Godot Variant -> JSON-friendly value.
static func to_json(v: Variant, depth: int = 0) -> Variant:
	if depth > 6:
		return "<…>"
	match typeof(v):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_STRING:
			return v
		TYPE_FLOAT:
			if is_nan(v) or is_inf(v):
				return str(v)
			return v
		TYPE_STRING_NAME, TYPE_NODE_PATH:
			return str(v)
		TYPE_ARRAY:
			var out := []
			for i in mini(v.size(), 200):
				out.append(to_json(v[i], depth + 1))
			if v.size() > 200:
				out.append("<%d more>" % (v.size() - 200))
			return out
		TYPE_DICTIONARY:
			var d := {}
			for k in v:
				d[str(k)] = to_json(v[k], depth + 1)
			return d
		TYPE_OBJECT:
			if v == null or not is_instance_valid(v):
				return null
			if v is Node:
				return "<Node %s>" % (v.get_path() if v.is_inside_tree() else v.name)
			if v is Resource:
				if v.resource_path != "" and not v.resource_path.contains("::"):
					return v.resource_path
				return "<%s (embedded)>" % v.get_class()
			return "<%s>" % v.get_class()
		TYPE_PACKED_BYTE_ARRAY:
			return "<PackedByteArray size=%d>" % v.size()
		_:
			if typeof(v) >= TYPE_PACKED_BYTE_ARRAY:
				var arr: Array = Array(v)
				return to_json(arr, depth + 1)
			# Vector2, Color, Transform3D, Rect2, ... -> Godot literal, unambiguous and round-trippable.
			return var_to_str(v)


## JSON value -> Variant of the requested type. Returns {ok, value, error}.
## `type` is a Variant.Type; `class_hint` is the class name for object properties.
static func from_json(v: Variant, type: int, class_hint: String = "") -> Dictionary:
	if type == TYPE_NIL:
		# Untyped (e.g. untyped script var): accept literals in strings, else raw JSON.
		if v is String and _looks_like_literal(v):
			var parsed: Variant = str_to_var(v)
			if parsed != null:
				return _ok(parsed)
		return _ok(_json_number_fix(v))

	match type:
		TYPE_BOOL:
			if v is bool:
				return _ok(v)
			return _err("expected a boolean (true/false), got %s" % _describe(v))
		TYPE_INT:
			if (v is float and is_equal_approx(v, roundf(v))) or v is int:
				return _ok(int(v))
			if v is String and v.is_valid_int():
				return _ok(v.to_int())
			return _err("expected an integer, got %s" % _describe(v))
		TYPE_FLOAT:
			if v is float or v is int:
				return _ok(float(v))
			if v is String and v.is_valid_float():
				return _ok(v.to_float())
			return _err("expected a number, got %s" % _describe(v))
		TYPE_STRING:
			if v is String:
				return _ok(v)
			return _err("expected a string, got %s" % _describe(v))
		TYPE_STRING_NAME:
			if v is String:
				return _ok(StringName(v))
			return _err("expected a string, got %s" % _describe(v))
		TYPE_NODE_PATH:
			if v is String:
				return _ok(NodePath(v))
			return _err("expected a node path string, got %s" % _describe(v))
		TYPE_COLOR:
			return _color(v)
		TYPE_OBJECT:
			return _object(v, class_hint)

	# Math/compound types: accept Godot literals ("Vector2(1, 2)"), arrays ([1, 2]) or {x:,y:} dicts.
	if v is String:
		var parsed2: Variant = str_to_var(v)
		if parsed2 != null and typeof(parsed2) == type:
			return _ok(parsed2)
		if parsed2 != null:
			var conv: Variant = type_convert(parsed2, type)
			if typeof(conv) == type and _vector_like(type):
				return _ok(conv)
		return _err("could not parse %s as %s. Use a Godot literal like %s" % [JSON.stringify(v), type_string(type), _example(type)])
	if v is Array and _vector_like(type):
		var n := _component_count(type)
		if v.size() != n:
			return _err("%s needs %d numbers, got %d" % [type_string(type), n, v.size()])
		for c in v:
			if not (c is float or c is int):
				return _err("%s components must be numbers" % type_string(type))
		return _ok(_make_vector(type, v))
	if v is Dictionary and _vector_like(type):
		var keys := ["x", "y", "z", "w"].slice(0, _component_count(type))
		var comps := []
		for k in keys:
			if not v.has(k):
				return _err("%s dict needs keys %s" % [type_string(type), keys])
			comps.append(v[k])
		return _ok(_make_vector(type, comps))
	if v is Array and (type == TYPE_ARRAY or type >= TYPE_PACKED_BYTE_ARRAY):
		var conv2: Variant = type_convert(v.map(_json_number_fix), type)
		return _ok(conv2)
	if v is Dictionary and type == TYPE_DICTIONARY:
		return _ok(v)
	return _err("expected %s (e.g. %s), got %s" % [type_string(type), _example(type), _describe(v)])


## Compare what we wrote with what the engine actually stored.
static func same(a: Variant, b: Variant) -> bool:
	if typeof(a) == TYPE_FLOAT and typeof(b) == TYPE_FLOAT:
		return is_equal_approx(a, b)
	if typeof(a) != typeof(b):
		return false
	match typeof(a):
		TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4, TYPE_COLOR, TYPE_QUATERNION, TYPE_RECT2, \
		TYPE_TRANSFORM2D, TYPE_TRANSFORM3D, TYPE_BASIS, TYPE_PLANE, TYPE_AABB:
			return a.is_equal_approx(b)
	return a == b


static func _color(v: Variant) -> Dictionary:
	if v is String:
		var s: String = v.strip_edges()
		if s.begins_with("Color("):
			var p: Variant = str_to_var(s)
			if p is Color:
				return _ok(p)
		var sentinel := Color(0.123, 0.456, 0.789, 0.321)
		var c := Color.from_string(s, sentinel)
		if c != sentinel:
			return _ok(c)
		return _err("unknown color %s. Use \"#rrggbb\", a name like \"red\", or Color(r, g, b, a)" % JSON.stringify(v))
	if v is Array and (v.size() == 3 or v.size() == 4):
		var a: float = v[3] if v.size() == 4 else 1.0
		return _ok(Color(v[0], v[1], v[2], a))
	if v is Dictionary and v.has("r") and v.has("g") and v.has("b"):
		return _ok(Color(v.r, v.g, v.b, v.get("a", 1.0)))
	return _err("expected a color (\"#ff8800\", \"red\", [r,g,b,a] in 0..1), got %s" % _describe(v))


static func _object(v: Variant, class_hint: String) -> Dictionary:
	if v == null:
		return _ok(null)
	if v is String:
		var s: String = v
		if s.begins_with("res://") or s.begins_with("uid://"):
			if not ResourceLoader.exists(s):
				return _err("resource not found: %s" % s)
			var res := load(s)
			if res == null:
				return _err("failed to load resource: %s" % s)
			if class_hint != "" and ClassDB.class_exists(class_hint) and not res.is_class(class_hint):
				return _err("%s is a %s, but this property needs a %s" % [s, res.get_class(), class_hint])
			return _ok(res)
		if s.begins_with("new:"):
			var cls := s.substr(4)
			if not ClassDB.class_exists(cls) or not ClassDB.can_instantiate(cls) or not ClassDB.is_parent_class(cls, "Resource"):
				return _err("cannot create resource '%s'. Use a concrete Resource class, e.g. new:RectangleShape2D" % cls)
			if class_hint != "" and ClassDB.class_exists(class_hint) and not ClassDB.is_parent_class(cls, class_hint):
				return _err("%s is not a %s" % [cls, class_hint])
			return _ok(ClassDB.instantiate(cls))
	return _err("object properties take a resource path (\"res://...\"), \"new:ClassName\" to create one, or null")


static func _looks_like_literal(s: String) -> bool:
	var re := RegEx.create_from_string("^[A-Z][A-Za-z0-9]*\\(")
	return re.search(s) != null


static func _json_number_fix(v: Variant) -> Variant:
	if v is float and is_equal_approx(v, roundf(v)) and absf(v) < 9.0e15:
		return int(v)
	return v


static func _vector_like(t: int) -> bool:
	return t in [TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_VECTOR3, TYPE_VECTOR3I, TYPE_VECTOR4, TYPE_VECTOR4I]


static func _component_count(t: int) -> int:
	match t:
		TYPE_VECTOR2, TYPE_VECTOR2I: return 2
		TYPE_VECTOR3, TYPE_VECTOR3I: return 3
	return 4


static func _make_vector(t: int, c: Array) -> Variant:
	match t:
		TYPE_VECTOR2: return Vector2(c[0], c[1])
		TYPE_VECTOR2I: return Vector2i(int(c[0]), int(c[1]))
		TYPE_VECTOR3: return Vector3(c[0], c[1], c[2])
		TYPE_VECTOR3I: return Vector3i(int(c[0]), int(c[1]), int(c[2]))
		TYPE_VECTOR4: return Vector4(c[0], c[1], c[2], c[3])
	return Vector4i(int(c[0]), int(c[1]), int(c[2]), int(c[3]))


static func _example(t: int) -> String:
	match t:
		TYPE_VECTOR2: return "\"Vector2(100, 50)\" or [100, 50]"
		TYPE_VECTOR3: return "\"Vector3(0, 1, 0)\" or [0, 1, 0]"
		TYPE_RECT2: return "\"Rect2(0, 0, 64, 64)\""
		TYPE_TRANSFORM2D: return "\"Transform2D(1, 0, 0, 1, 0, 0)\""
		TYPE_TRANSFORM3D: return "\"Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0)\""
	return "\"%s(...)\"" % type_string(t)


static func _describe(v: Variant) -> String:
	return "%s %s" % [type_string(typeof(v)), JSON.stringify(v).left(60)]


static func _ok(v: Variant) -> Dictionary:
	return {"ok": true, "value": v}


static func _err(msg: String) -> Dictionary:
	return {"ok": false, "error": msg}
