## Crystal Wasteland (the Crystal Wasteland sheets): collapsed terrain overtaken by obsidian
## memory-glass. Stony black dust flats, huge tilted crystal fins, restrained violet fissures,
## faint embedded faces, and abandoned rural road fragments. The Memory Spire on the horizon.
##
## The kit from the sheet (functions here, sizes as on the sheet):
##   01 shard_fin       L8 W3 H12 tilted memory-glass blade, sometimes with a face in it
##   02 crystal_cover   L4 W2 H2.2 low glass cluster
##   03 basalt_slabs    L6 W4 H3 layered slabs
##   04 road_fragment   L6 W4 H0.6 broken asphalt with its painted lines
##   05 fissure_rim     L5 W2.5 H1.6 a rock lip round a glowing crack
##   06 fractured_arch  L9 W3.5 H6 a broken rock arch, glass grown through it, a face in its side
##   07 dust ground     the terrain itself (black dust on the flats, layered basalt on the slopes)
##   08 growth          L2.5 H1.2 bright violet cluster
##
## Layout (north is -Z): the broken road comes in from the west, Shard Canyon runs north-east
## between the fins, the central basin is sunk in the middle, the raised shelf stands over it
## from the north, and the exit arch is in the east. The flank loops round the basin's south.
## Heights: road 0, basin -2.6, shelf 3.5, exit plateau 0.5. The ground is one sculpted mesh.
extends "res://scripts/zones/kit.gd"

const SHELF := 3.5
const VIOLET := Color("9a5cff")

var noise := FastNoiseLite.new()


func build(level: Node3D) -> void:
	L = level
	_rng.seed = 31
	noise.seed = 5
	noise.frequency = 0.07
	terrain()
	var glass := surf(GLASS)
	var base := piece(Vector3.ZERO)

	# 04 — the broken road in from the west, its fence and the old wayside cross
	var road := [Vector3(-44.0, 0, 4.0), Vector3(-38.0, 0, 3.2), Vector3(-32.0, 0, 1.6), Vector3(-27.0, 0, 0.6)]
	for i in road.size():
		var a: Vector3 = road[i]
		var d: Vector3 = (road[mini(i + 1, road.size() - 1)] - road[maxi(i - 1, 0)]).normalized()
		road_fragment(ground(a), atan2(-d.z, d.x), i, i == road.size() - 1)
	for k in 7:
		var x := -43.0 + k * 2.6
		if k == 3 or k == 5:
			continue
		var at := ground(Vector3(x, 0, 6.6 - k * 0.35))
		box(base, at + Vector3(0, 0.6, 0), Vector3(0.18, 1.2, 0.18), surf(WOOD, Color(0.7, 0.66, 0.62)), true, Vector3(0, 0, _rng.randf_range(-0.15, 0.15)))
		if k < 6 and k != 2:
			box(base, at + Vector3(1.3, 0.85, -0.15), Vector3(2.6, 0.16, 0.1), surf(WOOD, Color(0.7, 0.66, 0.62), true), false, Vector3(0, 0.12, _rng.randf_range(-0.1, 0.1)))
	var cross := piece(ground(Vector3(-35.5, 0, -1.8)))
	box(cross, Vector3(0, 2.6, 0), Vector3(0.28, 5.2, 0.28), surf(WOOD, Color(0.6, 0.55, 0.5)), true, Vector3(0, 0, 0.06))
	box(cross, Vector3(0.1, 4.1, 0), Vector3(2.2, 0.24, 0.24), surf(WOOD, Color(0.6, 0.55, 0.5)), false, Vector3(0, 0, 0.06))
	banner(cross, Vector3(0.9, 3.0, 0.2), 2.4, RED_BANNER, Vector3(0, 0, 0.08))
	L.player_start = ground(Vector3(-39.0, 0, 3.4)) + Vector3(0, 1.0, 0)

	# 01 — the tall fins: the canyon's walls, the basin's rim, and the skyline at the edges
	for f in [
			[Vector3(-30.0, 0, -7.0), 12.0, 3.4, Vector3(0.0, 0.5, -0.32), true],
			[Vector3(-21.5, 0, -12.0), 13.5, 3.8, Vector3(0.1, 0.9, -0.3), true],
			[Vector3(-13.0, 0, -15.5), 11.0, 3.0, Vector3(-0.1, 1.4, -0.22), false],
			[Vector3(-26.0, 0, 6.5), 11.0, 3.2, Vector3(0.0, -0.4, 0.3), false],
			[Vector3(-17.5, 0, 3.5), 9.0, 2.8, Vector3(0.0, -1.2, 0.28), true],
			[Vector3(-11.0, 0, 15.5), 10.0, 3.0, Vector3(0.0, 2.6, 0.25), false],
			[Vector3(24.5, 0, 12.5), 12.0, 3.4, Vector3(0.0, 2.2, -0.3), true],
			[Vector3(-37.0, 0, -18.0), 14.0, 4.0, Vector3(0.0, 0.3, -0.2), false],
			[Vector3(2.0, 0, -28.0), 15.0, 4.2, Vector3(0.0, 0.1, 0.2), true],
			[Vector3(30.0, 0, -24.0), 13.0, 3.6, Vector3(0.0, -0.5, 0.25), false],
			[Vector3(38.0, 0, 15.0), 12.0, 3.4, Vector3(0.0, 2.8, -0.2), false],
			[Vector3(-38.0, 0, 19.0), 12.0, 3.4, Vector3(0.0, -0.8, 0.25), false],
			[Vector3(9.0, 0, 27.5), 13.0, 3.8, Vector3(0.0, 0.2, -0.22), true],
			[Vector3(-22.0, 0, 26.0), 11.0, 3.2, Vector3(0.0, -0.2, -0.25), false],
			[Vector3(16.0, 0, -11.5), 9.0, 2.6, Vector3(0.0, 1.8, 0.26), false]]:
		shard_fin(ground(f[0]) + Vector3(0, -0.3, 0), f[1], f[2], f[3], f[4])

	# 02 / 08 — low crystal cover across the basin, the shelf and the flank; bright growth by the fissures
	for c in [Vector3(0.0, 0, 1.0), Vector3(9.0, 0, 8.0), Vector3(-4.0, 0, 8.5), Vector3(10.5, 0, -3.5), Vector3(4.0, 0, -19.5),
			Vector3(14.0, 0, -20.0), Vector3(-9.0, 0, 22.0), Vector3(13.0, 0, 21.5), Vector3(-24.0, 0, -2.5), Vector3(28.5, 0, -7.0)]:
		crystal_cover(ground(c), _rng.randf() * TAU)
	for g in [Vector3(2.5, 0, 12.0), Vector3(-13.5, 0, -6.0), Vector3(18.5, 0, -4.5), Vector3(34.0, 0, -8.0), Vector3(33.5, 0, 4.0),
			Vector3(-30.0, 0, 9.0)]:
		growth(ground(g))

	# 03 — layered basalt slabs: cover in the basin, the flank and the exit plateau
	for s in [Vector3(6.0, 0, -6.5), Vector3(14.5, 0, 3.5), Vector3(-7.0, 0, 3.0), Vector3(0.5, 0, 21.0), Vector3(21.0, 0, 20.0),
			Vector3(30.0, 0, 4.5), Vector3(-30.0, 0, 15.0), Vector3(22.0, 0, -15.5)]:
		basalt_slabs(ground(s), _rng.randf() * TAU)

	# 05 — fissure rims: glowing cracks across the basin floor and along the shelf's foot
	fissure_rim(Vector3(-5.0, 0, 11.0), Vector3(9.0, 0, 13.0))
	fissure_rim(Vector3(12.0, 0, -9.0), Vector3(19.0, 0, -2.0))
	fissure_rim(Vector3(-15.0, 0, -4.0), Vector3(-10.0, 0, -9.0))

	# the stairs up the shelf: slab steps up the west ramp, a lip along the shelf edge
	for k in 9:
		var z := -7.5 - k * 0.95
		var at := ground(Vector3(-5.5, 0, z))
		box(base, at + Vector3(0, -0.15, 0), Vector3(3.6, 0.36, 0.9), surf(BASALT, Color(1.1, 1.1, 1.1)), false, Vector3(0.0, 0, 0))
	for k in 8:
		var x := 21.0 + k * 1.1
		var at := ground(Vector3(x, 0, -17.0))
		box(base, at + Vector3(0, -0.15, 0), Vector3(0.95, 0.36, 3.8), surf(BASALT, Color(1.1, 1.1, 1.1)), false)
	for k in 10:
		rock(base, ground(Vector3(-3.0 + k * 2.4, 0, -14.6)) + Vector3(0, -0.5, 0), Vector3(2.2, 1.4, 1.2), surf(TERRAIN, Color(0.55, 0.54, 0.58)), _rng.randf() * TAU, true, k, 0.2)

	# 06 — the fractured arch in the east: the way out
	fractured_arch(Vector3(36.5, 0.5, -2.0))

	# the Hive comes up through the fissures (placement is the game's, not the sheet's)
	var pts: Array[Vector3] = []
	for p in [Vector3(4.0, 0, -6.0 + 9.0), Vector3(11.0, 0, -23.0), Vector3(30.0, 0, -1.5), Vector3(-2.0, 0, 22.0), Vector3(-25.0, 0, -3.0 - 5.0)]:
		pts.append(ground(p))
	L.spawns.assign(pts)
	_atmosphere()
	_backdrop()
	L.set_meta("lights", lights)


# ------------------------------------------------------------------ the ground

func _seg(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _box(p: Vector2, half: Vector2) -> float:
	var q := p.abs() - half
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0)


## Raise `h` toward `top` where `mask` is 1, leaving it alone where the mask is 0.
func _lift(h: float, top: float, mask: float) -> float:
	return lerpf(h, maxf(h, top), clampf(mask, 0.0, 1.0))


func _mound(h: float, p: Vector2, c: Vector2, r: float, top: float) -> float:
	var d := p.distance_to(c) + noise.get_noise_2d(p.x * 3.0, p.y * 3.0) * 1.2
	return _lift(h, top, 1.0 - smoothstep(r * 0.45, r, d))


## The ground's height at (x, z): every route, slope and wall of the zone is shaped here.
func height(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var h := noise.get_noise_2d(x, z) * 0.45
	# the central basin
	var db := Vector2(x - 3.0, (z - 3.0) * 1.15).length()
	h -= 2.6 * (1.0 - smoothstep(9.0, 15.5, db))
	# the canyon floor dips between the fins
	h -= 0.8 * (1.0 - smoothstep(2.0, 6.0, _seg(p, Vector2(-32, 1), Vector2(-14, -7))))
	# the road is laid level
	h = lerpf(0.0, h, smoothstep(2.5, 5.0, _seg(p, Vector2(-46, 4), Vector2(-27, 0.6))))
	# ridges either side of the canyon
	h = _mound(h, p, Vector2(-22, 11), 8.0, 6.0)
	h = _mound(h, p, Vector2(-22, -22), 9.0, 8.0)
	# the basin's south rim: a low ridge with two gaps through to the flank
	var a := atan2(z - 3.0, x - 3.0)
	if a > 0.2 and a < 2.95:
		var band := 1.0 - smoothstep(1.0, 2.2, absf(db - 17.5))
		var gate := minf(smoothstep(0.08, 0.2, absf(a - 1.0)), smoothstep(0.08, 0.2, absf(a - 2.2)))
		h = _lift(h, 2.4, band * gate)
	# the raised shelf, cliffed toward the basin
	h = _lift(h, SHELF, 1.0 - smoothstep(0.0, 1.4, _box(p - Vector2(7, -22.5), Vector2(14, 7.5))))
	# the ramp up to it from the basin (west) and down from it to the exit plateau (east)
	if z > -16.5 and z < -5.5:
		var t := clampf((-7.0 - z) / 8.5, 0.0, 1.0)
		var s := 1.0 - smoothstep(1.9, 2.9, absf(x + 5.5))
		h = maxf(h, lerpf(-6.0, -0.4 + (SHELF + 0.4) * t, s))
	if x > 19.0 and x < 31.0:
		var t := clampf((x - 21.0) / 8.5, 0.0, 1.0)
		var s := 1.0 - smoothstep(1.9, 2.9, absf(z + 17.0))
		h = maxf(h, lerpf(-6.0, SHELF - (SHELF - 0.5) * t, s))
	# the exit plateau
	h = _lift(h, 0.5, 1.0 - smoothstep(0.0, 2.5, _box(p - Vector2(32, -2), Vector2(6, 8))))
	# cliffs at the edges, broken where the road comes in and where the way runs on past the arch
	var e := minf(41.0 - absf(x), 31.0 - absf(z))
	if x < -35.0 and absf(z - 3.5) < 3.0:
		e = 31.0 - absf(z)
	if x > 35.0 and absf(z + 2.0) < 4.5:
		e = 31.0 - absf(z)
	h = _lift(h, 15.0 + noise.get_noise_2d(x * 2.0, z * 2.0) * 2.0, 1.0 - smoothstep(0.0, 6.5, e))
	return h


func ground(at: Vector3) -> Vector3:
	return Vector3(at.x, height(at.x, at.z), at.z)


## 07 — the dust ground: one mesh over the whole zone, with a matching trimesh collider.
func terrain() -> void:
	var step := 0.75
	var nx := int(96.0 / step)
	var nz := int(68.0 / step)
	var x0 := -48.0
	var z0 := -34.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in nz + 1:
		for i in nx + 1:
			var x := x0 + i * step
			var z := z0 + j * step
			st.add_vertex(Vector3(x, height(x, z), z))
	for j in nz:
		for i in nx:
			var k := j * (nx + 1) + i
			st.add_index(k)
			st.add_index(k + 1)
			st.add_index(k + nx + 1)
			st.add_index(k + 1)
			st.add_index(k + nx + 2)
			st.add_index(k + nx + 1)
	st.generate_normals()
	var mesh := st.commit()
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(mesh.get_faces())
	cs.shape = shape
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = surf(TERRAIN, Color(0.5, 0.49, 0.54), false, 0.35)
	body.add_child(mi)
	L.region.add_child(body)
	# keep everyone in: the cliffs are steep, but not everywhere
	barrier(Vector3(-46.0, 4, 0), Vector3(1, 30, 70))
	barrier(Vector3(46.0, 4, 0), Vector3(1, 30, 70))
	barrier(Vector3(0, 4, -33.0), Vector3(94, 30, 1))
	barrier(Vector3(0, 4, 33.0), Vector3(94, 30, 1))
	barrier(Vector3(-42.5, 4, 3.5), Vector3(1, 30, 8))
	barrier(Vector3(39.5, 4, -2.0), Vector3(1, 30, 10))


# ------------------------------------------------------------------ the kit

## 01 Shard fin: a tall memory-glass blade, its foot in a skirt of broken rock and small glass.
func shard_fin(at: Vector3, h: float, w: float, rot: Vector3, with_face := false) -> void:
	var p := piece(at)
	var n := fin(p, Vector3.ZERO, h, w, w * 0.42, rot, surf(GLASS), int(at.x * 7.0 + at.z), true, 5)
	if with_face:
		# the face looks out of the blade's broad side, a third of the way up
		face(n, Vector3(w * 0.12, h * 0.32, w * 0.2), w * 0.6, Vector3(0, 0, -0.05))
	for k in 5:
		var a := TAU * k / 5.0 + _rng.randf()
		rock(p, Vector3(cos(a), 0, sin(a)) * w * 0.55 + Vector3(0, -0.2, 0), Vector3(1.2, 0.7, 1.0) * _rng.randf_range(0.6, 1.2), surf(TERRAIN, Color(0.55, 0.54, 0.58)), _rng.randf() * TAU, false, k)
	cluster(p, Vector3(w * 0.5, 0, w * 0.3), 1.4, surf(GLASS), 4, int(at.z), false)


## 02 Low crystal cover: a fan of glass about chest high, with its own faint glow.
func crystal_cover(at: Vector3, rot_y: float) -> void:
	var p := piece(at, rot_y)
	cluster(p, Vector3(-0.8, -0.2, 0), 2.4, surf(GLASS), 6, int(at.x * 3.0), true)
	cluster(p, Vector3(1.0, -0.2, 0.2), 1.6, surf(GLASS), 4, int(at.z * 3.0), true)
	for k in 4:
		rock(p, Vector3(_rng.randf_range(-1.8, 1.8), -0.1, _rng.randf_range(-0.9, 0.9)), Vector3(0.6, 0.4, 0.5), surf(TERRAIN, Color(0.55, 0.54, 0.58)), _rng.randf() * TAU, false, k)


## 08 Violet growth: a bright cluster that lights the dust round it.
func growth(at: Vector3) -> void:
	var p := piece(at)
	cluster(p, Vector3.ZERO, 1.3, glow(VIOLET, 2.2), 7, int(at.x + at.z * 5.0), false)
	light(p, Vector3(0, 1.2, 0), VIOLET, 2.0, 7.0)


## 03 Layered basalt slabs: three or four flat slabs stacked off true, cover to the chest.
func basalt_slabs(at: Vector3, rot_y: float) -> void:
	var p := piece(at, rot_y)
	var y := -0.3
	var size := Vector3(5.5, 0.9, 3.6)
	for k in 4:
		var off := Vector3(_rng.randf_range(-0.5, 0.5), 0, _rng.randf_range(-0.3, 0.3))
		rock(p, Vector3(0, y, 0) + off, size, surf(TERRAIN, Color(0.55, 0.54, 0.58)), _rng.randf_range(-0.2, 0.2), k < 2, k * 3 + int(at.x), 0.25)
		y += size.y * 0.72
		size *= Vector3(0.78, 0.9, 0.8)


## 04 Road fragment: a 6 x 4 m slab of broken asphalt, tilted where it settled, the centre line
## in faded yellow and the edge lines in white.
func road_fragment(at: Vector3, rot_y: float, seed: int, broken_end := false) -> void:
	var p := piece(at + Vector3(0, 0.05, 0), rot_y)
	var tilt := Vector3(_rng.randf_range(-0.03, 0.03), 0, _rng.randf_range(-0.04, 0.04))
	var slab := box(p, Vector3(0, -0.2, 0), Vector3(6.2, 0.45, 4.2), surf(ASPHALT), true, tilt)
	var yellow: StandardMaterial3D = L.mat("roadline", Color("b59a4a"), Color.BLACK, 0.0, 0.8)
	var white: StandardMaterial3D = L.mat("roadedge", Color("8e8c86"), Color.BLACK, 0.0, 0.8)
	for k in 3:
		if not (broken_end and k == 2):
			box(slab, Vector3(-2.2 + k * 2.2, 0.23, 0), Vector3(1.2, 0.01, 0.14), yellow, false)
	for sz in [-1.0, 1.0]:
		box(slab, Vector3(0, 0.23, sz * 1.8), Vector3(6.0, 0.01, 0.1), white, false)
	# chunks broken off the edges
	for k in 3:
		rock(p, Vector3(_rng.randf_range(-3.0, 3.0), -0.15, 2.3 * (1.0 if k % 2 == 0 else -1.0)), Vector3(1.0, 0.4, 0.8), surf(ASPHALT), _rng.randf() * TAU, false, seed * 5 + k, 0.2)
	if broken_end:
		for k in 4:
			rock(p, Vector3(3.4 + k * 0.6, -0.2, _rng.randf_range(-1.5, 1.5)), Vector3(1.2, 0.45, 1.0), surf(ASPHALT), _rng.randf() * TAU, false, seed * 7 + k, 0.15)


## 05 Fissure rim: a glowing crack in the ground from `a` to `b`, lipped with broken rock.
func fissure_rim(a: Vector3, b: Vector3) -> void:
	var d := b - a
	var len := d.length()
	var rot := atan2(-d.z, d.x)
	var n := 6
	for k in n:
		var u := (k + 0.5) / n
		var at := ground(a + d * u + Vector3(-d.z, 0, d.x).normalized() * sin(u * 9.0) * 0.4)
		var seg := piece(at, rot + sin(u * 7.0) * 0.25)
		box(seg, Vector3(0, -0.04, 0), Vector3(len / n * 1.15, 0.1, 0.32), glow(VIOLET, 3.0), false)
		for sz in [-1.0, 1.0]:
			rock(seg, Vector3(_rng.randf_range(-0.4, 0.4), -0.3, sz * 0.75), Vector3(len / n * 0.9, 0.9, 0.7), surf(TERRAIN, Color(0.55, 0.54, 0.58)), _rng.randf_range(-0.3, 0.3), k % 2 == 0, k * 2 + int(sz))
	light(piece(ground((a + b) / 2.0)), Vector3(0, 0.7, 0), VIOLET, 1.8, 8.0)


## 06 Fractured arch: a ring of broken rock over the way out, glass grown through its crown and
## down one leg, a face pressed into its side, violet light hanging in it.
func fractured_arch(at: Vector3) -> void:
	var p := piece(at, PI / 2.0)        # spans along world Z, opening faces west/east
	var r := 4.0
	var n := 13
	for k in n:
		var a := PI * k / (n - 1)
		if k == 7:
			continue                        # the break in the crown
		var c := Vector3(cos(a) * r, sin(a) * r * 1.25 + 0.2, 0)
		rock(p, c - Vector3(0, 0.9, 0), Vector3(1.9, 1.9, 3.0) * _rng.randf_range(0.85, 1.1), surf(TERRAIN, Color(0.55, 0.54, 0.58)), _rng.randf() * TAU, k < 3 or k > n - 4, k + 40)
	for sx in [-1.0, 1.0]:
		rock(p, Vector3(sx * r, -0.4, 0), Vector3(2.6, 2.4, 3.4), surf(TERRAIN, Color(0.55, 0.54, 0.58)), 0.3, true, int(sx) + 60)
	var glass := surf(GLASS)
	cluster(p, Vector3(-0.9, r * 1.25, 0), 2.4, glass, 6, 4, false)
	cluster(p, Vector3(r + 0.6, 0.5, 0.4), 2.2, glass, 5, 9, false)
	fin(p, Vector3(r * 0.5, r * 1.1, 0), 4.0, 1.1, 0.6, Vector3(0, 0, -0.9), glass, 3, false)
	face(p, Vector3(-r - 0.3, 2.4, -1.55), 2.0, Vector3(0, PI + 0.25, 0))   # toward the approach (west)
	# violet light hanging in the arch, and a haze through it
	var veil: StandardMaterial3D = L.mat("veil", Color(0.55, 0.3, 0.9), Color(0.55, 0.3, 0.9), 1.2, 0.5)
	veil.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	veil.albedo_color.a = 0.18
	veil.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	box(p, Vector3(0, 2.6, 0), Vector3(r * 1.7, 5.0, 0.05), veil, false)
	light(p, Vector3(0, 2.6, 0.8), VIOLET, 3.0, 12.0)
	puffs(p, Vector3(0, 0.6, 0), Color(0.7, 0.5, 1.0, 0.25), 12, Vector3(3.0, 0.3, 0.6), 0.4, 5.0, 1.6)
	# the way runs on, out of reach
	box(piece(Vector3.ZERO), Vector3(43.0, 0.3, -2.0), Vector3(10, 0.6, 5), surf(ASPHALT), false, Vector3(0, 0, -0.05))


# ------------------------------------------------------------------ light and distance

func _atmosphere() -> void:
	sky(Color("23232e"), Color("7c7684"), Color("4a4654"), Vector3(1.0, 0.32, -0.35), Color("fff0dc"), 0.68, Color("16141a"))
	L.sun.light_color = Color("e8e0d8")
	L.sun.light_energy = 0.85
	L.env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	L.env.ambient_light_color = Color("4a4658")
	L.env.ambient_light_energy = 0.7
	L.env.fog_light_color = Color("5e5868")
	L.env.fog_density = 0.007
	L.env.fog_sky_affect = 0.25
	L.env.glow_intensity = 0.9
	L.env.glow_bloom = 0.06
	# shafts of light breaking through toward the spire
	var ray: StandardMaterial3D = L.mat("sunray", Color(1.0, 0.95, 0.85), Color.BLACK, 0.0, 1.0)
	ray.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ray.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ray.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	ray.albedo_color = Color(1.0, 0.95, 0.85, 0.025)
	ray.cull_mode = BaseMaterial3D.CULL_DISABLED
	var far := piece(Vector3.ZERO)
	for k in 5:
		var at := Vector3(110.0 + k * 6.0, 40.0, -40.0 + k * 9.0)
		box(far, at, Vector3(4.0 + k, 120.0, 0.1), ray, false, Vector3(0, 1.2, -0.55 - k * 0.06))


## Beyond the cliffs: tilted fins in ranks to the horizon, broken arches, and the Memory Spire in
## the east with its light.
func _backdrop() -> void:
	var far := piece(Vector3.ZERO)
	var glass := surf(GLASS)
	var dark: StandardMaterial3D = L.mat("farcliff", Color("1c1a22"), Color.BLACK, 0.0, 1.0)
	for i in 34:
		var a := TAU * i / 34.0 + _rng.randf_range(-0.06, 0.06)
		var r := _rng.randf_range(60, 110)
		var h := _rng.randf_range(16, 38)
		fin(far, Vector3(sin(a) * r, -2, cos(a) * r), h, h * 0.28, h * 0.12, Vector3(_rng.randf_range(-0.35, 0.35), _rng.randf() * TAU, _rng.randf_range(-0.35, 0.35)), glass, i, false, 5)
	for i in 10:
		var a := TAU * i / 10.0 + 0.3
		var m := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 50.0
		sm.height = _rng.randf_range(30, 50)
		m.mesh = sm
		m.material_override = dark
		m.position = Vector3(sin(a) * 160.0, -6.0, cos(a) * 160.0)
		m.scale = Vector3(1.8, 1, 1)
		m.rotation.y = a
		far.add_child(m)
	# the Memory Spire: a crown of glass spires on a mount, east, beyond the arch
	var spire := piece_in(far, Vector3(150, -4, -18))
	rock(spire, Vector3.ZERO, Vector3(60, 22, 50), dark, 0.0, false, 3)
	var bright := glow(Color("8f4dd6"), 2.2)
	for k in 11:
		var off := Vector3(_rng.randf_range(-14, 14), 18, _rng.randf_range(-12, 12))
		var h := 70.0 - off.length() * 2.2 + _rng.randf_range(-6, 6)
		fin(spire, off, h, 7.0, 4.0, Vector3(_rng.randf_range(-0.12, 0.12), _rng.randf() * TAU, _rng.randf_range(-0.12, 0.12)), glass if k % 3 else bright, k + 20, false, 6)
	fin(spire, Vector3(0, 18, 0), 95.0, 10.0, 6.0, Vector3(0, 0.4, 0), bright, 77, false, 6)
	var sl := OmniLight3D.new()
	sl.light_color = VIOLET
	sl.light_energy = 4.0
	sl.omni_range = 80.0
	sl.position = Vector3(0, 60, 0)
	spire.add_child(sl)
	# a broken arch on the far rim, north-east
	var arch := piece_in(far, Vector3(70, 0, -70), 0.6)
	for k in 9:
		var a := PI * k / 8.0
		if k == 5:
			continue
		rock(arch, Vector3(cos(a) * 12.0, sin(a) * 14.0, 0), Vector3(5, 5, 6), dark, k * 0.7, false, k + 80)
