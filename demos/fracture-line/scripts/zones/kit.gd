## Shared kit for the zones: one surface shader, and the building blocks every zone is made of
## (boxes, cylinders, ramps, lanterns, doors, banners, crates, roofs, rocks, glass fins, faces,
## mist, steam, chains, skies). Each zone script extends this and builds into the level's
## navigation region: solid parts get colliders, so they shape the navigation mesh.
extends RefCounted

const SURFACE := preload("res://scripts/zones/zone_surface.gdshader")
const AMBER := Color("ffae55")
const WOOD := 0
const STONE := 1
const SLATE := 2
const CANVAS := 3
const HAY := 4
const GROUND := 5
const IRON := 6
const LEATHER := 7
const BRICK := 8
const BASALT := 9
const SLAG := 10
const WATER := 11
const GLASS := 12
const DUST := 13
const ASPHALT := 14
const PLASTER := 15
const MUD := 16
const GRASS := 17
const GRATE := 18
const TERRAIN := 19
const BLOCKS := 20
const HIVE := Color("b36cff")
const RED_BANNER := Color("5a1418")

var L: Node3D        # the level (level.gd): region, mat(), spawns, player_start
var _rng := RandomNumberGenerator.new()
var _surf := {}
var lights := 0


func surf(kind: int, tint := Color.WHITE, across := false, veins := 0.0) -> ShaderMaterial:
	var key := "%d_%s_%s_%s" % [kind, tint.to_html(), across, veins]
	if not _surf.has(key):
		var m := ShaderMaterial.new()
		m.shader = SURFACE
		m.set_shader_parameter("kind", kind)
		m.set_shader_parameter("tint", tint)
		m.set_shader_parameter("across", across)
		m.set_shader_parameter("veins", veins)
		_surf[key] = m
	return _surf[key]


func glow(c: Color, e: float) -> StandardMaterial3D:
	return L.mat("glow" + c.to_html() + str(e), c, c, e, 0.3)


# ------------------------------------------------------------------ building blocks

func piece(pos: Vector3, rot_y := 0.0) -> Node3D:
	var p := Node3D.new()
	p.position = pos
	p.rotation.y = rot_y
	L.region.add_child(p)
	return p


## A box in the piece's space: a mesh, and a collider when solid.
func box(p: Node3D, pos: Vector3, size: Vector3, m: Material, solid := true, rot := Vector3.ZERO) -> Node3D:
	var n: Node3D
	if solid:
		var b := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		b.add_child(cs)
		n = b
	else:
		n = Node3D.new()
	n.position = pos
	n.rotation = rot
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	n.add_child(mi)
	p.add_child(n)
	return n


func cyl(p: Node3D, pos: Vector3, r: float, h: float, m: Material, solid := true, rot := Vector3.ZERO, sides := 12, r_top := -1.0) -> Node3D:
	var n: Node3D
	if solid:
		var b := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var sh := CylinderShape3D.new()
		sh.radius = r
		sh.height = h
		cs.shape = sh
		b.add_child(cs)
		n = b
	else:
		n = Node3D.new()
	n.position = pos
	n.rotation = rot
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r if r_top < 0.0 else r_top
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = sides
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = m
	n.add_child(mi)
	p.add_child(n)
	return n


func prism(p: Node3D, pos: Vector3, size: Vector3, m: Material, rot := Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = size
	mi.mesh = pm
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	p.add_child(mi)


## A solid ramp: rises `rise` over `run` along the piece's -Z, `w` wide; the collider is a wedge.
## Drawn as steps: `m` for the body, `tread` (timber by default) on top; `smooth` draws a plain slope.
func ramp(p: Node3D, pos: Vector3, w: float, run: float, rise: float, m: Material, tread: Material = null, smooth := false) -> void:
	var b := StaticBody3D.new()
	b.position = pos
	var cs := CollisionShape3D.new()
	var sh := ConvexPolygonShape3D.new()
	var hw := w / 2.0
	sh.points = PackedVector3Array([Vector3(-hw, 0, 0), Vector3(hw, 0, 0), Vector3(-hw, 0, -run), Vector3(hw, 0, -run),
		Vector3(-hw, rise, -run), Vector3(hw, rise, -run)])
	cs.shape = sh
	b.add_child(cs)
	p.add_child(b)
	if smooth:
		var ang := atan2(rise, run)
		box(b, Vector3(0, rise / 2.0 - 0.15, -run / 2.0), Vector3(w, 0.3, sqrt(run * run + rise * rise)), m, false, Vector3(ang, 0, 0))
		return
	if tread == null:
		tread = surf(WOOD, Color(0.9, 0.85, 0.8), true)
	# a plinth under treads
	var steps := int(round(rise / 0.3))
	for i in steps:
		var y0 := rise * i / steps
		var z0 := -run * i / steps
		var z1 := -run * (i + 1) / steps
		box(b, Vector3(0, (y0 + rise / steps) / 2.0, (z0 + z1) / 2.0), Vector3(w, y0 + rise / steps, run / steps), m, false)
		box(b, Vector3(0, y0 + rise / steps + 0.03, (z0 + z1) / 2.0), Vector3(w + 0.1, 0.06, run / steps + 0.06), tread, false)


func light(p: Node3D, pos: Vector3, c := AMBER, energy := 1.7, range_m := 9.0) -> void:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = c
	l.light_energy = energy
	l.omni_range = range_m
	l.omni_attenuation = 1.4
	l.shadow_enabled = false
	p.add_child(l)
	lights += 1


func lantern(p: Node3D, pos: Vector3, lit := true) -> void:
	var iron := surf(IRON)
	box(p, pos + Vector3(0, 0.25, 0), Vector3(0.3, 0.05, 0.3), iron, false)
	box(p, pos, Vector3(0.22, 0.4, 0.22), glow(AMBER, 5.0), false)
	box(p, pos + Vector3(0, -0.23, 0), Vector3(0.28, 0.05, 0.28), iron, false)
	for s in [Vector3(1, 0, 1), Vector3(-1, 0, 1), Vector3(1, 0, -1), Vector3(-1, 0, -1)]:
		box(p, pos + s * 0.12, Vector3(0.03, 0.45, 0.03), iron, false)
	if lit:
		light(p, pos + Vector3(0, -0.1, 0))


func door(p: Node3D, pos: Vector3, w: float, h: float, solid := true) -> void:
	box(p, pos, Vector3(w, h, 0.18), surf(WOOD, Color(0.85, 0.8, 0.75)), solid)
	var iron := surf(IRON)
	var a := atan2(h, w / 2.0)
	for sx in [-1.0, 1.0]:
		var c := pos + Vector3(sx * w / 4.0, 0, 0.11)
		box(p, c, Vector3(sqrt(w * w / 4.0 + h * h) * 0.95, 0.12, 0.05), surf(WOOD, Color(0.7, 0.65, 0.6), true), false, Vector3(0, 0, a * sx))
		box(p, c + Vector3(0, h * 0.35, 0.01), Vector3(w / 2.0 - 0.1, 0.12, 0.05), surf(WOOD, Color(0.7, 0.65, 0.6), true), false)
		box(p, c + Vector3(0, -h * 0.35, 0.01), Vector3(w / 2.0 - 0.1, 0.12, 0.05), surf(WOOD, Color(0.7, 0.65, 0.6), true), false)
		box(p, pos + Vector3(sx * (w / 2.0 - 0.15), h * 0.3, 0.12), Vector3(0.5, 0.08, 0.04), iron, false)
		box(p, pos + Vector3(sx * (w / 2.0 - 0.15), -h * 0.3, 0.12), Vector3(0.5, 0.08, 0.04), iron, false)
	box(p, pos + Vector3(0, 0, 0.12), Vector3(0.06, h, 0.04), surf(WOOD, Color(0.5, 0.45, 0.4)), false)


## The Sentinel sigil on a banner: Greendale's violet by default, the old order's red elsewhere.
func banner(p: Node3D, pos: Vector3, h := 2.4, cloth := Color("3b1d5c"), rot := Vector3.ZERO) -> void:
	if rot != Vector3.ZERO:
		var n := Node3D.new()
		n.position = pos
		n.rotation = rot
		p.add_child(n)
		p = n
		pos = Vector3.ZERO
	box(p, pos + Vector3(0, h / 2.0 + 0.05, 0), Vector3(1.4, 0.08, 0.08), surf(WOOD), false)
	var cm: StandardMaterial3D = L.mat("banner" + cloth.to_html(), cloth, cloth.lightened(0.15), 0.3, 0.9)
	box(p, pos, Vector3(1.1, h, 0.04), cm, false)
	prism(p, pos + Vector3(0, -h / 2.0 - 0.25, 0), Vector3(1.1, 0.5, 0.04), cm, Vector3(0, 0, PI))
	var gold: StandardMaterial3D = L.mat("sigil", Color("c9b07a"), Color("e0c080"), 0.6, 0.4, 0.6)
	box(p, pos + Vector3(0, 0.15, 0.03), Vector3(0.08, 0.9, 0.02), gold, false)
	for sx in [-1.0, 1.0]:
		box(p, pos + Vector3(sx * 0.14, 0.32, 0.03), Vector3(0.07, 0.42, 0.02), gold, false, Vector3(0, 0, -sx * 0.6))
		box(p, pos + Vector3(sx * 0.16, -0.02, 0.03), Vector3(0.07, 0.42, 0.02), gold, false, Vector3(0, 0, -sx * 0.6))


func hay_bale(p: Node3D, pos: Vector3, rot_y := 0.0) -> void:
	box(p, pos + Vector3(0, 0.3, 0), Vector3(1.1, 0.6, 0.6), surf(HAY), true, Vector3(0, rot_y, 0))


func barrel(p: Node3D, pos: Vector3) -> void:
	cyl(p, pos + Vector3(0, 0.45, 0), 0.34, 0.9, surf(WOOD, Color(0.9, 0.8, 0.7)), true, Vector3.ZERO, 12)
	for y in [0.15, 0.75]:
		cyl(p, pos + Vector3(0, y, 0), 0.355, 0.07, surf(IRON), false, Vector3.ZERO, 12)


func crate(p: Node3D, pos: Vector3, s: float, rot_y := 0.0) -> void:
	var n := box(p, pos + Vector3(0, s / 2.0, 0), Vector3(s, s, s), surf(WOOD, Color(1.0, 0.9, 0.78), true), true, Vector3(0, rot_y, 0))
	var trim := surf(WOOD, Color(0.62, 0.55, 0.5))
	for f in [Vector3(0, 0, 1), Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(-1, 0, 0)]:
		var along := Vector3(absf(f.z), 0, absf(f.x))
		var c: Vector3 = f * (s / 2.0 + 0.015)
		var sz: Vector3 = along * (s * 1.3) + Vector3(0, 0.1, 0) + f.abs() * 0.03
		var ang := atan2(1.0, 1.0)
		var rz := Vector3(0, 0, ang) if f.z != 0.0 else Vector3(ang, 0, 0)
		box(n, c, sz, trim, false, rz)
		for y in [-0.45, 0.45]:
			box(n, c + Vector3(0, y * s, 0), along * s + Vector3(0, 0.1, 0) + f.abs() * 0.03, trim, false)


## A gabled slate roof, ridge along the piece's X; `y` is the eave line.
func roof(p: Node3D, at: Vector3, length: float, depth: float, rise: float, gables := false) -> void:
	var run := depth / 2.0 + 0.5
	var ang := atan2(rise, depth / 2.0)
	var slope := run / cos(ang)
	var slate := surf(SLATE)
	for sz in [-1.0, 1.0]:
		var centre := at + Vector3(0, rise - tan(ang) * run / 2.0, sz * run / 2.0)
		box(p, centre, Vector3(length, 0.16, slope), slate, false, Vector3(sz * ang, 0, 0))
	box(p, at + Vector3(0, rise + 0.08, 0), Vector3(length + 0.05, 0.14, 0.3), surf(SLATE, Color(0.7, 0.7, 0.75)), false)
	if gables:
		for sx in [-1.0, 1.0]:
			prism(p, at + Vector3(sx * (length / 2.0 - 0.45), rise / 2.0, 0), Vector3(depth, rise, 0.25), surf(WOOD), Vector3(0, PI / 2.0, 0))




# ------------------------------------------------------------------ rock, glass and faces

func _hash(v: Vector3, s: int) -> float:
	return fposmod(sin(v.dot(Vector3(12.9898, 78.233, 37.719)) + s * 1.618) * 43758.5453, 1.0)


## Flat-shaded mesh and collider from a primitive's triangles, each vertex moved by `shape`.
## Shared corners move together, so the solid stays closed.
func _reshape(src: PrimitiveMesh, shape: Callable) -> Array:
	var arr := src.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var moved := {}
	var pts := PackedVector3Array()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in idx:
		var key := verts[i].snapped(Vector3.ONE * 0.001)
		if not moved.has(key):
			moved[key] = shape.call(key)
			pts.append(moved[key])
		st.add_vertex(moved[key])
	st.generate_normals()
	return [st.commit(), pts]


func _solid(p: Node3D, pos: Vector3, rot: Vector3, mesh: Mesh, pts: PackedVector3Array, m: Material, solid: bool) -> Node3D:
	var n: Node3D
	if solid:
		var b := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var sh := ConvexPolygonShape3D.new()
		sh.points = pts
		cs.shape = sh
		b.add_child(cs)
		n = b
	else:
		n = Node3D.new()
	n.position = pos
	n.rotation = rot
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	n.add_child(mi)
	p.add_child(n)
	return n


## A boulder or slab: a lumpy, faceted solid `size` across, sitting on `pos`.
func rock(p: Node3D, pos: Vector3, size: Vector3, m: Material, rot_y := 0.0, solid := true, seed := 0, flat_top := 0.0) -> Node3D:
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 7
	sm.rings = 4
	var out := _reshape(sm, func(v: Vector3) -> Vector3:
		var j := 0.78 + 0.4 * _hash(v, seed)
		var q := v * j
		q.y = minf(q.y, 0.5 - flat_top) if flat_top > 0.0 else q.y
		return Vector3(q.x * size.x, (q.y + 0.5) * size.y, q.z * size.z))
	return _solid(p, pos, Vector3(0, rot_y, 0), out[0], out[1], m, solid)


## A memory-glass fin: a tall faceted blade, its foot buried, its tip swept to +X. `w` is across
## its broad face (local X), `t` its thickness (local Z); `rot` tilts the whole blade.
func fin(p: Node3D, pos: Vector3, h: float, w: float, t: float, rot: Vector3, m: Material, seed := 0, solid := true, sides := 6) -> Node3D:
	var cm := CylinderMesh.new()
	cm.top_radius = 0.1
	cm.bottom_radius = 0.5
	cm.height = 1.0
	cm.radial_segments = sides
	cm.rings = 2
	var out := _reshape(cm, func(v: Vector3) -> Vector3:
		var u := v.y + 0.5                       # 0 at the foot, 1 at the tip
		var j := 0.82 + 0.3 * _hash(Vector3(v.x, 0, v.z), seed) + (0.12 * _hash(v, seed + 3) if u > 0.2 and u < 0.8 else 0.0)
		var y := -1.5 + u * (h + 1.5)
		return Vector3(v.x * 2.0 * j * w / 2.0 + pow(u, 1.6) * w * 0.45, y, v.z * 2.0 * j * t / 2.0))
	return _solid(p, pos, rot, out[0], out[1], m, solid)


## A crystal cluster: a fan of small fins out of a common root (low cover or violet growth).
func cluster(p: Node3D, pos: Vector3, size: float, m: Material, count := 6, seed := 0, solid := true, rot_y := 0.0) -> Node3D:
	var n := piece_in(p, pos, rot_y)
	for i in count:
		var a := TAU * i / count + _hash(Vector3(i, 1, 2), seed) * 0.8
		var tilt := 0.25 + 0.55 * _hash(Vector3(i, 3, 4), seed)
		var h := size * (0.45 + 0.6 * _hash(Vector3(i, 5, 6), seed)) * (1.4 if i == 0 else 1.0)
		var w := size * 0.32 * (0.7 + 0.5 * _hash(Vector3(i, 7, 8), seed))
		fin(n, Vector3(sin(a), 0, cos(a)) * size * 0.18, h, w, w * 0.75, Vector3(cos(a) * tilt, a, -sin(a) * tilt) if i > 0 else Vector3(0.1, a, 0), m, seed + i, solid and i < 3, 5)
	return n


func piece_in(p: Node3D, pos: Vector3, rot_y := 0.0) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	n.rotation.y = rot_y
	p.add_child(n)
	return n


const FACE := preload("res://scripts/zones/memory_face.gdshader")
var _face_mat: ShaderMaterial

## A faint face pressed out of the glass, looking along the node's +Z.
func face(p: Node3D, pos: Vector3, size: float, rot := Vector3.ZERO) -> MeshInstance3D:
	if _face_mat == null:
		_face_mat = ShaderMaterial.new()
		_face_mat.shader = FACE
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 64
	sm.rings = 32
	mi.mesh = sm
	mi.material_override = _face_mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = Vector3(0.72, 1.0, 0.42) * size
	p.add_child(mi)
	return mi


# ------------------------------------------------------------------ air, water, iron

## A box nobody sees: keeps the player and the Hive out of water and off edges.
func barrier(pos: Vector3, size: Vector3) -> void:
	var b := StaticBody3D.new()
	b.position = pos
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	L.region.add_child(b)


## A collider with no mesh, in a piece's space (rails, kick plates).
func collider(p: Node3D, pos: Vector3, size: Vector3, rot := Vector3.ZERO) -> void:
	var b := StaticBody3D.new()
	b.position = pos
	b.rotation = rot
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	p.add_child(b)


const MIST := preload("res://scripts/zones/mist.gdshader")

## A drifting layer of mist or smoke: a horizontal sheet `size` across at `pos`.
func mist(pos: Vector3, size: Vector2, col: Color, density := 0.5, rot := Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = size
	mi.mesh = pm
	var m := ShaderMaterial.new()
	m.shader = MIST
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("density", density)
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	L.add_child(mi)


var _puff_tex: GradientTexture2D

## Soft billboard puffs: steam, smoke or (glowing) embers.
func puffs(p: Node3D, pos: Vector3, col: Color, amount: int, extent: Vector3, rise: float, life: float, size: float, energy := 0.0) -> CPUParticles3D:
	if _puff_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		_puff_tex = GradientTexture2D.new()
		_puff_tex.gradient = g
		_puff_tex.fill = GradientTexture2D.FILL_RADIAL
		_puff_tex.fill_from = Vector2(0.5, 0.5)
		_puff_tex.fill_to = Vector2(0.5, 0.0)
		_puff_tex.width = 64
		_puff_tex.height = 64
	var c := CPUParticles3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	c.mesh = q
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _puff_tex
	m.albedo_color = Color(col.r, col.g, col.b, 1.0) * (1.0 + energy)
	m.albedo_color.a = 1.0
	m.no_depth_test = false
	c.material_override = m
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.amount = amount
	c.lifetime = life
	c.preprocess = life
	c.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	c.emission_box_extents = extent
	c.direction = Vector3.UP
	c.spread = 20.0
	c.gravity = Vector3(0, rise * 0.3, 0)
	c.initial_velocity_min = rise * 0.5
	c.initial_velocity_max = rise
	c.scale_amount_min = 0.6
	c.scale_amount_max = 1.4
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0))
	ramp.add_point(0.2, Color(1, 1, 1, col.a))
	ramp.set_color(ramp.get_point_count() - 1, Color(1, 1, 1, 0))
	c.color_ramp = ramp
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.5))
	grow.add_point(Vector2(1, 1.6))
	c.scale_amount_curve = grow
	c.position = pos
	p.add_child(c)
	return c


## A hanging chain from `a` to `b`, in alternating iron links.
func chain(p: Node3D, a: Vector3, b: Vector3, link := 0.22) -> void:
	var n := int((b - a).length() / (link * 0.8))
	var tm := TorusMesh.new()
	tm.inner_radius = link * 0.32
	tm.outer_radius = link * 0.5
	tm.rings = 8
	tm.ring_segments = 6
	var iron := surf(IRON)
	var dir := (b - a).normalized()
	var basis := Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.FORWARD)
	for i in n:
		var mi := MeshInstance3D.new()
		mi.mesh = tm
		mi.material_override = iron
		mi.position = a + dir * (i + 0.5) * link * 0.8
		mi.basis = basis * Basis(Vector3.FORWARD, PI / 2.0 * (i % 2)) * Basis(Vector3.RIGHT, PI / 2.0)
		mi.scale = Vector3(1, 1, 0.6) if i % 2 == 0 else Vector3(1, 1, 0.6)
		p.add_child(mi)


const SKY := preload("res://scripts/zones/zone_sky.gdshader")

## A clouded sky: `top` overhead, `horizon` at the skyline, a glow toward `sun_dir`.
func sky(top: Color, horizon: Color, clouds: Color, sun_dir: Vector3, sun_col: Color, cover := 0.6, ground := Color("0a0a0c")) -> void:
	var m := ShaderMaterial.new()
	m.shader = SKY
	m.set_shader_parameter("top", top)
	m.set_shader_parameter("horizon", horizon)
	m.set_shader_parameter("clouds", clouds)
	m.set_shader_parameter("sun_dir", sun_dir.normalized())
	m.set_shader_parameter("sun_col", sun_col)
	m.set_shader_parameter("cover", cover)
	m.set_shader_parameter("ground", ground)
	var s := Sky.new()
	s.sky_material = m
	L.env.background_mode = Environment.BG_SKY
	L.env.sky = s
	L.sun.look_at_from_position(sun_dir.normalized() * 10.0, Vector3.ZERO, Vector3.UP)
