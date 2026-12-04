## The original look: primitives built in code (spheres, boxes, spikes), with simple
## procedural limb swings. Used for every kind without a forged model, and for all kinds when
## Settings → Video → Enemy models is set to Classic.
extends "res://scripts/looks/look.gd"

const HIVE := Color("b36cff")

var def: Dictionary
var _body: Node3D
var _parts: Array[MeshInstance3D] = []
var _legs: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _flash_mat: StandardMaterial3D
var _t := 0.0


func _m(c: Color, glow := 0.0, e := Color.BLACK) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = 0.3
	m.roughness = 0.15
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = e if e != Color.BLACK else c
		m.emission_energy_multiplier = glow
	return m


func _mesh(mesh: Mesh, m: Material, pos: Vector3, parent: Node3D, scale_v := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.scale = scale_v
	parent.add_child(mi)
	_parts.append(mi)
	return mi


func _sphere(r: float) -> SphereMesh:
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 12
	sm.rings = 6
	return sm


func _box(v: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = v
	return b


func _spike(h: float, r: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = 0.0
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 4
	return c


func build(_kind: String, d: Dictionary) -> void:
	def = d
	var s: float = d.size
	_body = Node3D.new()
	_body.scale = Vector3(s, s, s)
	add_child(_body)
	var col: Color = def.color
	var skin := _m(col, 0.5, Color("8f4dd6"))
	var spike := _m(HIVE, 4.0)
	var eye := _m(Color("ffb0ff"), 6.0, Color("ff7ae0"))
	var dark := _m(col.darkened(0.4))
	if kind == "broodling":
		_mesh(_sphere(0.35), skin, Vector3(0, 0.3, 0), _body, Vector3(1.1, 0.7, 1.5))
		for i in 3:
			var sp := _mesh(_spike(0.5, 0.1), spike, Vector3(0, 0.55, -0.25 + i * 0.22), _body)
			sp.rotation_degrees.x = -30
		_mesh(_sphere(0.06), eye, Vector3(-0.12, 0.38, 0.48), _body)
		_mesh(_sphere(0.06), eye, Vector3(0.12, 0.38, 0.48), _body)
		for side in [-1, 1]:
			for k in 3:
				var leg := Node3D.new()
				leg.position = Vector3(side * 0.3, 0.25, -0.2 + k * 0.22)
				_body.add_child(leg)
				var lm := _mesh(_box(Vector3(0.45, 0.05, 0.05)), dark, Vector3(side * 0.2, -0.1, 0), leg)
				lm.rotation_degrees.z = side * -25
				_legs.append(leg)
		return
	# upright Hive: legs, torso, arms, head
	for side in [-1, 1]:
		var leg := Node3D.new()
		leg.position = Vector3(side * 0.22, 0.85, 0)
		_body.add_child(leg)
		_mesh(_box(Vector3(0.2, 0.85, 0.22)), dark, Vector3(0, -0.42, 0), leg)
		_legs.append(leg)
	var torso := _mesh(_sphere(0.42), skin, Vector3(0, 1.2, 0), _body, Vector3(1.0, 1.15, 0.75))
	_mesh(_sphere(0.24), skin, Vector3(0, 1.72, 0.08), _body)
	_mesh(_sphere(0.05), eye, Vector3(-0.09, 1.76, 0.29), _body)
	_mesh(_sphere(0.05), eye, Vector3(0.09, 1.76, 0.29), _body)
	for i in 4:
		var sp := _mesh(_spike(0.55, 0.09), spike, Vector3(randf_range(-0.25, 0.25), 1.45, -0.25), _body)
		sp.rotation_degrees = Vector3(-35 - i * 8, 0, randf_range(-25, 25))
	for side in [-1, 1]:
		var arm := Node3D.new()
		arm.position = Vector3(side * 0.48, 1.45, 0)
		_body.add_child(arm)
		_mesh(_box(Vector3(0.14, 0.8, 0.14)), dark, Vector3(0, -0.4, 0.05), arm)
		var claw := _mesh(_spike(0.4, 0.08), spike, Vector3(0, -0.9, 0.1), arm)
		claw.rotation_degrees.x = 180
		_arms.append(arm)
	match kind:
		"runner":
			torso.scale = Vector3(0.8, 1.1, 0.7)
		"spitter":
			_mesh(_sphere(0.38), _m(Color("d08cff"), 3.0), Vector3(0, 1.35, -0.42), _body, Vector3(1, 1.2, 1))
		"bulwark":
			var plate := _m(Color("2a1838"), 1.0, Color("5b3a7a"))
			for k in 3:
				var p := _mesh(_box(Vector3(0.9, 0.35, 0.12)), plate, Vector3(0, 0.95 + k * 0.32, 0.38), _body)
				p.rotation_degrees.x = -8
		"apex":
			for i in 8:
				var a := TAU * i / 8.0
				var sp := _mesh(_spike(0.9, 0.12), spike, Vector3(sin(a) * 0.3, 1.95, cos(a) * 0.3), _body)
				sp.rotation = Vector3(cos(a) * 0.6, 0, -sin(a) * 0.6)
			var l := OmniLight3D.new()
			l.light_color = HIVE
			l.light_energy = 2.0
			l.omni_range = 6.0
			l.position = Vector3(0, 1.5, 0.6)
			_body.add_child(l)
	_flash_mat = _m(Color.WHITE, 3.0)


func set_rise(f: float) -> void:
	_body.position.y = -1.6 * clampf(f, 0.0, 1.0) * size


func animate(dt: float, stride: float, windup: float, _windup_total: float) -> void:
	_t += dt
	var ph := _t * (8.0 + stride * 1.2)
	for i in _legs.size():
		_legs[i].rotation.x = sin(ph + i * PI) * clampf(stride * 0.12, 0.0, 0.7)
	for i in _arms.size():
		var swing := sin(ph + i * PI + PI) * clampf(stride * 0.1, 0.0, 0.5)
		if windup >= 0.0:
			swing = -2.2 + (0.35 - windup) * 3.0
		_arms[i].rotation.x = swing
	if kind == "broodling":
		_body.position.y = absf(sin(ph)) * 0.06


func set_flash(on: bool) -> void:
	for p in _parts:
		p.material_overlay = _flash_mat if on else null


func die() -> float:
	var tw := create_tween()
	tw.tween_property(self, "scale", Vector3(1.0, 0.05, 1.0), 0.35)
	return 0.35
