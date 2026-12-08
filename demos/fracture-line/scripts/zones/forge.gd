## Cinder Forge (the Cinder Forge sheets): a ruined medieval industrial forge in the Sentinel
## Verse. A monumental brick furnace and ironworks overrun by the Hive: hot slag and soot against
## cold, invasive violet veins.
##
## The kit from the sheet, on a 4 m grid (functions here):
##   A furnace          arched brick furnace, multi-span core, crenellated towers, banners
##   B furnace_door     4 m arched timber-and-iron door
##   C catwalk          4 m x 2 m iron catwalk at 4.5 m, tileable, railed
##   D iron_stairs      2 m wide, rises 4.5 m
##   E quench_trough    4 m stone trough of steaming water, tileable
##   F crucible_trolley 2.5 m iron cart of molten slag on its rails
##   G slag_channel     4 m stone channel of creeping slag, tileable
##   H basalt floor     wet basalt flags (the surface shader)
##
## Layout (north is -Z): the cooling yard (entry) in the west, the furnace hall in the middle with
## the furnace on its north wall, the upper catwalk across the furnace front, the maintenance
## gallery running east above an arcade, and the quench court (exit) in the east. A flank runs
## along the south of the hall. The furnace pulses: its glow builds before each heat surge.
extends "res://scripts/zones/kit.gd"

const Pulse := preload("res://scripts/zones/forge_pulse.gd")
const FIRE := Color("ff7a2a")
const UP := 4.5          # catwalk and gallery deck height

var pulse: Node


func build(level: Node3D) -> void:
	L = level
	_rng.seed = 23
	pulse = Pulse.new()
	L.add_child(pulse)
	var base := piece(Vector3.ZERO)
	var flags := surf(BASALT)
	var veined := surf(BASALT, Color.WHITE, false, 0.7)
	box(base, Vector3(0, -0.5, 0), Vector3(72, 1, 48), flags)
	box(base, Vector3(-24, 0.005, -8), Vector3(14, 0.01, 18), veined, false)   # the Hive in the yard flags
	box(base, Vector3(24, 0.005, 16), Vector3(16, 0.01, 10), veined, false)
	var brick := surf(BRICK)
	var vbrick := surf(BRICK, Color.WHITE, false, 0.75)

	# the perimeter: tall sooted brick, ruined along the top, blind arches, the Hive in the cracks
	arch_wall(Vector3(-34, 0, -22), Vector3(34, 0, -22), 9.0, 1.2, [[10.0, 4.0, 6.0, true], [58.0, 4.0, 6.0, true]], vbrick, 2.5)
	arch_wall(Vector3(-34, 0, 22), Vector3(34, 0, 22), 8.0, 1.2, [[8.0, 4.0, 5.5, true], [20.0, 4.0, 5.5, true], [48.0, 4.0, 5.5, true], [60.0, 4.0, 5.5, true]], brick, 3.0)
	arch_wall(Vector3(-34, 0, 22), Vector3(-34, 0, -22), 8.0, 1.2, [[20.0, 4.0, 5.0, false], [8.0, 3.5, 5.0, true], [34.0, 3.5, 5.0, true]], vbrick, 2.0)
	arch_wall(Vector3(34, 0, -22), Vector3(34, 0, 22), 8.0, 1.2, [[26.0, 4.0, 5.5, false], [36.0, 3.5, 5.0, true]], brick, 2.0)
	# the way in (west) and the exit (east) are barred; the exit glows beyond its portcullis
	portcullis(Vector3(-34, 0, 2), -PI / 2.0, 4.0, 5.0, false)
	portcullis(Vector3(34, 0, 4), PI / 2.0, 4.0, 5.5, true)
	L.player_start = Vector3(-31.0, 1.0, 2.0)

	# the hall's side walls: wide arches through to the yard and the court, open to the south flank
	arch_wall(Vector3(-14, 0, -22), Vector3(-14, 0, 9), 8.0, 1.0, [[17.0, 7.0, 6.5, false], [6.0, 3.5, 5.0, true], [27.0, 3.0, 4.5, true]], vbrick, 1.0)
	arch_wall(Vector3(14, 0, -9.5), Vector3(14, 0, 9), 7.0, 1.0, [[9.5, 7.0, 6.0, false]], brick, 0.8)
	for x in [-14.0, 14.0]:
		box(base, Vector3(x, 4.0, 9.3), Vector3(1.6, 8.0, 1.6), brick)        # end piers

	# A — the furnace on the hall's north wall, and its hazard in front
	furnace(Vector3(0, 0, -18.5))

	# G — the slag channel from the furnace mouth south through the hall, crossed by two grates
	for z in range(-14, 22, 4):
		slag_channel(Vector3(0, 0, z + 2.0), z + 2 == -4 or z + 2 == 12)
	for zc in [-4.0, 12.0]:
		grate_bridge(Vector3(0, 0, zc))

	# C/D — the upper catwalk across the furnace front, stairs up from the west of the hall
	for x in range(-12, 14, 4):
		catwalk(Vector3(x + 0.5, UP, -10.75), 0.0, x == -12, x == -12)
	iron_stairs(Vector3(-11.5, 0, -0.2), 0.0, 9.3)
	gantry()

	# the maintenance gallery: east from the catwalk above an arcade, stairs down into the court
	gallery()

	# E — the quench court: troughs of steaming water, a spout off the east wall, cover
	quench_trough(Vector3(19.0, 0, 5.5))
	quench_trough(Vector3(23.0, 0, 5.5))
	for z in [11.0, 15.0]:
		quench_trough(Vector3(30.6, 0, z), PI / 2.0)
	spout(Vector3(33.4, 0, 13.0))
	var court := piece(Vector3.ZERO)
	for at in [Vector3(20.0, 0, 9.0), Vector3(25.5, 0, 17.0), Vector3(18.0, 0, 15.5)]:
		forge_block(court, at, _rng.randf_range(-0.4, 0.4))
	for at in [Vector3(26.5, 0, 7.5), Vector3(19.5, 0, -5.0)]:
		pillar(court, at, 7.0)
	crate(court, Vector3(31.5, 0, -6.0), 1.2, 0.2)
	crate(court, Vector3(31.3, 1.2, -6.1), 0.9, -0.1)
	barrel(court, Vector3(30.0, 0, -7.0))

	# F — the cooling yard: rails, a crucible trolley, slag crates, stone piles
	var yard := piece(Vector3.ZERO)
	rails(yard, Vector3(-24.5, 0, -20.0), Vector3(-24.5, 0, 19.0))
	crucible_trolley(Vector3(-24.5, 0, -6.5))
	crucible_trolley(Vector3(-24.5, 0, 13.0), 0.0, false)
	for at in [Vector3(-29.5, 0, -14.0), Vector3(-19.0, 0, 8.0), Vector3(-18.5, 0, -17.0)]:
		slag_crate(yard, at, _rng.randf_range(-0.3, 0.3))
	for at in [Vector3(-30.0, 0, 11.5), Vector3(-18.0, 0, -4.5)]:
		forge_block(yard, at, _rng.randf_range(-0.5, 0.5))
	for k in 6:
		var at := Vector3(-30.5 + _rng.randf_range(-1.5, 1.5), 0, -6.0 + k * 0.7 + _rng.randf_range(-0.4, 0.4))
		rock(yard, at, Vector3(1.4, 0.9, 1.2) * _rng.randf_range(0.6, 1.1), surf(BASALT, Color(1.2, 1.2, 1.2)), _rng.randf() * TAU, k < 3, k)
	for at in [Vector3(-31.5, 0, 17.5), Vector3(-17.5, 0, 17.0), Vector3(-31.5, 0, -19.0)]:
		brazier(yard, at)

	# the furnace hall floor: forge blocks, anvils, pillars, a second trolley at the channel
	var hall := piece(Vector3.ZERO)
	for at in [Vector3(-7.0, 0, 3.0), Vector3(6.5, 0, 6.0), Vector3(-6.0, 0, 15.0), Vector3(8.0, 0, 16.5), Vector3(7.0, 0, -4.0)]:
		forge_block(hall, at, _rng.randf_range(-0.4, 0.4))
	for at in [Vector3(-6.0, 0, -6.5), Vector3(6.0, 0, -6.5)]:
		pillar(hall, at, UP)
	crucible_trolley(Vector3(-3.4, 0, 8.0), PI / 2.0)
	crate(hall, Vector3(11.5, 0, 0.5), 1.1, 0.3)
	barrel(hall, Vector3(12.0, 0, 2.0))

	# the south flank: rubble and low walls along the south wall
	var flank := piece(Vector3.ZERO)
	for x in [-20.0, -9.0, 19.0]:
		box(flank, Vector3(x, 0.55, 17.0), Vector3(3.5, 1.1, 0.8), surf(BRICK, Color(0.85, 0.85, 0.85)))
	for k in 8:
		rock(flank, Vector3(-30 + k * 8.0 + _rng.randf_range(-1, 1), 0, 20.2 + _rng.randf_range(-0.6, 0.4)), Vector3(1.0, 0.6, 0.9) * _rng.randf_range(0.7, 1.3), brick, _rng.randf() * TAU, false, k)

	# torches along the walls, warm against the violet
	for t in [[Vector3(-33.2, 3.4, -10.0), PI / 2.0], [Vector3(-33.2, 3.4, 12.0), PI / 2.0], [Vector3(-14.7, 3.4, -16.0), -PI / 2.0],
			[Vector3(-14.7, 3.4, 5.0), -PI / 2.0], [Vector3(-13.3, 3.4, -16.0), PI / 2.0], [Vector3(-13.3, 3.4, 4.5), PI / 2.0],
			[Vector3(13.3, 3.4, 6.0), -PI / 2.0], [Vector3(-8.0, 3.4, 21.2), PI], [Vector3(8.0, 3.4, 21.2), PI],
			[Vector3(-24.0, 3.4, 21.2), PI], [Vector3(24.0, 3.4, 21.2), PI], [Vector3(33.2, 3.4, -4.0), -PI / 2.0],
			[Vector3(-24.0, 3.4, -21.2), 0.0], [Vector3(14.7, 3.4, 6.0), PI / 2.0]]:
		torch(t[0], t[1])

	# the Hive comes up through the floor (placement is the game's, not the sheet's)
	L.spawns.assign([Vector3(-25.0, 0, -15.0), Vector3(-3.5, 0, 18.0), Vector3(24.0, 0, 13.0), Vector3(22.0, UP, -11.0),
		Vector3(5.0, 0, 1.0)])
	_atmosphere()
	_backdrop()
	L.set_meta("lights", lights)


# ------------------------------------------------------------------ walls

## A wall from `a` to `b` on the ground, `h` high and `t` thick, with arches: each opening is
## [distance from a to its centre, width, height of the crown, blind]. A blind arch is a recess
## with its ring of stone; an open one goes through. `ruin` breaks the top into a ragged line.
func arch_wall(a: Vector3, b: Vector3, h: float, t: float, openings: Array, m: Material, ruin := 0.0) -> Node3D:
	var d := b - a
	var len := d.length()
	var p := piece((a + b) / 2.0, atan2(-d.z, d.x))
	var ring := surf(BLOCKS, Color(0.8, 0.78, 0.76))
	var dark: StandardMaterial3D = L.mat("recess", Color("0d0b0b"), Color.BLACK, 0.0, 1.0)
	var cuts := []
	for o in openings:
		if not o[3]:
			cuts.append(o)
	cuts.sort_custom(func(x, y): return x[0] < y[0])
	var cursor := 0.0
	for o in cuts:
		var c: float = o[0]
		var w: float = o[1]
		var crown: float = o[2]
		if c - w / 2.0 > cursor:
			box(p, Vector3((cursor + c - w / 2.0) / 2.0 - len / 2.0, h / 2.0, 0), Vector3(c - w / 2.0 - cursor, h, t), m)
		box(p, Vector3(c - len / 2.0, (crown + h) / 2.0, 0), Vector3(w, h - crown, t), m)
		# the spandrels inside the arch's square, then the ring
		var r := w / 2.0
		var spring := crown - r
		for k in 4:
			var y0 := spring + r * k / 4.0
			var half := r * sqrt(1.0 - pow((k + 0.5) / 4.0, 2.0))
			for sx in [-1.0, 1.0]:
				var x0: float = c - len / 2.0 + sx * (half + (r - half) / 2.0)
				box(p, Vector3(x0, y0 + r / 8.0, 0), Vector3(r - half + 0.02, r / 4.0, t), m, false)
		_ring(p, Vector3(c - len / 2.0, spring, 0), r, t + 0.12, ring)
		cursor = c + w / 2.0
	if cursor < len:
		box(p, Vector3((cursor + len) / 2.0 - len / 2.0, h / 2.0, 0), Vector3(len - cursor, h, t), m)
	for o in openings:
		if not o[3]:
			continue
		var c: float = o[0]
		var w: float = o[1]
		var crown: float = o[2]
		for sz in [-1.0, 1.0]:
			box(p, Vector3(c - len / 2.0, (crown - w / 2.0) / 2.0 + 0.3, sz * (t / 2.0 + 0.01)), Vector3(w - 0.2, crown - w / 2.0 - 0.6, 0.04), dark, false)
			_ring(p, Vector3(c - len / 2.0, crown - w / 2.0, sz * (t / 2.0 + 0.03)), w / 2.0, 0.12, ring)
			var disc := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = w / 2.0 - 0.15
			cm.bottom_radius = w / 2.0 - 0.15
			cm.height = 0.04
			disc.mesh = cm
			disc.material_override = dark
			disc.rotation.x = PI / 2.0
			disc.position = Vector3(c - len / 2.0, crown - w / 2.0, sz * (t / 2.0 + 0.012))
			p.add_child(disc)
	# the coping, ragged where the wall has fallen
	if ruin > 0.0:
		var x := -len / 2.0
		while x < len / 2.0:
			var seg := _rng.randf_range(0.8, 2.2)
			var up := _rng.randf_range(-0.4, 1.0) * ruin
			if up > 0.1:
				box(p, Vector3(x + seg / 2.0, h + up / 2.0, _rng.randf_range(-0.1, 0.1)), Vector3(seg, up, t * _rng.randf_range(0.6, 1.0)), m, false)
			x += seg
	else:
		box(p, Vector3(0, h + 0.1, 0), Vector3(len, 0.2, t + 0.2), ring, false)
	return p


## A ring of voussoirs round a semicircle centred at `c` (in the wall's plane), `r` across.
func _ring(p: Node3D, c: Vector3, r: float, depth: float, m: Material) -> void:
	var n := maxi(7, int(r * 4.0))
	for k in n:
		var a := PI * (k + 0.5) / n
		box(p, c + Vector3(cos(a) * (r + 0.2), sin(a) * (r + 0.2), 0), Vector3(PI * r / n * 1.05, 0.45, depth), m, false, Vector3(0, 0, a - PI / 2.0))
	box(p, c + Vector3(0, r + 0.25, 0), Vector3(0.5, 0.6, depth + 0.05), m, false)


## An iron portcullis in an arch: bars over a dark way, or over light (the exit).
func portcullis(at: Vector3, rot_y: float, w: float, crown: float, lit: bool) -> void:
	var p := piece(at, rot_y)
	var iron := surf(IRON)
	var back: Material = glow(Color("c9a8ff"), 2.2) if lit else L.mat("recess", Color("0d0b0b"))
	box(p, Vector3(0, crown / 2.0 - 0.3, 0.3), Vector3(w, crown - 0.6, 0.05), back, false)
	for k in int(w / 0.35):
		box(p, Vector3(-w / 2.0 + 0.2 + k * 0.35, crown / 2.0 - 0.4, 0), Vector3(0.07, crown - 0.8, 0.07), iron, false)
	for y in [0.6, 1.8, 3.0, 4.2]:
		if y < crown - 0.8:
			box(p, Vector3(0, y, 0), Vector3(w, 0.1, 0.09), iron, false)
	barrier(at, Vector3(1.4, 10, w + 0.4) if absf(rot_y) > 0.1 else Vector3(w + 0.4, 10, 1.4))
	if lit:
		light(p, Vector3(0, 2.5, 1.2), Color("b89aff"), 2.0, 9.0)
		puffs(p, Vector3(0, 0.6, 0.8), Color(0.75, 0.7, 0.85, 0.3), 10, Vector3(1.5, 0.2, 0.3), 0.6, 5.0, 2.0)


# ------------------------------------------------------------------ the kit

## A — the arched brick furnace: a brick core with a stone-ringed mouth full of fire behind iron
## grate bars, crenellated towers either side with the order's banners, chimneys smoking above.
func furnace(c: Vector3) -> void:
	var p := piece(c)
	var brick := surf(BRICK)
	var ring := surf(BLOCKS, Color(0.75, 0.72, 0.7))
	var iron := surf(IRON)
	var w := 14.0
	var d := 7.0
	var h := 10.0
	# the core, with the mouth cut in its face
	box(p, Vector3(0, h / 2.0, -0.5), Vector3(w, h, d - 1.0), brick)
	var mouth_w := 7.0
	var spring := 3.4
	for sx in [-1.0, 1.0]:
		box(p, Vector3(sx * (w / 2.0 + mouth_w / 2.0) / 2.0, h / 2.0, d / 2.0 - 0.5), Vector3((w - mouth_w) / 2.0, h, 1.0), brick)
	box(p, Vector3(0, (spring + mouth_w / 2.0 + h) / 2.0 + 0.3, d / 2.0 - 0.5), Vector3(mouth_w, h - spring - mouth_w / 2.0 - 0.6, 1.0), brick)
	_ring(p, Vector3(0, spring, d / 2.0 - 0.3), mouth_w / 2.0, 1.5, ring)
	for k in 4:
		var y0 := spring + mouth_w / 2.0 * k / 4.0
		var half := mouth_w / 2.0 * sqrt(1.0 - pow((k + 0.5) / 4.0, 2.0))
		for sx in [-1.0, 1.0]:
			box(p, Vector3(sx * (half + (mouth_w / 2.0 - half) / 2.0), y0 + mouth_w / 16.0, d / 2.0 - 0.5), Vector3(mouth_w / 2.0 - half + 0.02, mouth_w / 8.0, 1.0), brick, false)
	# the fire: a slag bed and a glowing back, behind the grate
	var hot := surf(SLAG)
	pulse.shaders.append(hot)
	box(p, Vector3(0, 0.3, d / 2.0 - 1.5), Vector3(mouth_w - 0.4, 0.6, 2.0), hot, false)
	var fire := glow(FIRE, 6.0)
	pulse.add_glow(fire)
	box(p, Vector3(0, spring, d / 2.0 - 2.2), Vector3(mouth_w - 0.2, spring * 2.0 + 1.0, 0.1), fire, false)
	for k in 12:
		box(p, Vector3(-mouth_w / 2.0 + 0.5 + k * (mouth_w - 1.0) / 11.0, spring + 0.6, d / 2.0 - 0.6), Vector3(0.12, spring * 2.0 + 0.6, 0.12), iron, false)
	for y in [1.2, 2.6, 4.0, 5.4]:
		box(p, Vector3(0, y, d / 2.0 - 0.62), Vector3(mouth_w - 0.6, 0.12, 0.14), iron, false)
	box(p, Vector3(0, 0.4, d / 2.0 + 0.1), Vector3(mouth_w + 0.6, 0.8, 0.6), ring)          # the hearth sill
	barrier(c + Vector3(0, 3, d / 2.0 - 0.5), Vector3(mouth_w, 6, 1.0))
	var mouth_light := OmniLight3D.new()
	mouth_light.position = Vector3(0, 2.4, d / 2.0 + 1.5)
	mouth_light.light_color = FIRE
	mouth_light.light_energy = 6.0
	mouth_light.omni_range = 24.0
	mouth_light.omni_attenuation = 1.2
	p.add_child(mouth_light)
	pulse.add_light(mouth_light)
	lights += 1
	# towers either side, crenellated, with banners and small arched doors at their feet
	for sx in [-1.0, 1.0]:
		var tx: float = sx * (w / 2.0 + 1.4)
		box(p, Vector3(tx, (h + 2.0) / 2.0, 0), Vector3(2.8, h + 2.0, d), brick)
		for k in 3:
			box(p, Vector3(tx - 0.9 + k * 0.9, h + 2.4, d / 2.0 - 0.3), Vector3(0.6, 0.8, 0.6), brick, false)
			box(p, Vector3(tx - 0.9 + k * 0.9, h + 2.4, -d / 2.0 + 0.3), Vector3(0.6, 0.8, 0.6), brick, false)
		box(p, Vector3(tx, h + 1.95, 0), Vector3(3.0, 0.15, d + 0.2), ring, false)
		banner(p, Vector3(tx, 6.6, d / 2.0 + 0.06), 3.6, RED_BANNER)
		furnace_door(p, Vector3(tx, 0, d / 2.0 + 0.02), 1.6, 2.6)
	# crenellations along the core, chimneys smoking
	for k in 9:
		box(p, Vector3(-w / 2.0 + 0.8 + k * (w - 1.6) / 8.0, h + 0.4, d / 2.0 - 0.6), Vector3(0.8, 0.8, 0.8), brick, false)
	for sx in [-1.0, 1.0]:
		box(p, Vector3(sx * 3.0, h + 3.0, -2.0), Vector3(1.6, 6.0, 1.6), brick, false)
		puffs(p, Vector3(sx * 3.0, h + 6.4, -2.0), Color(0.18, 0.15, 0.16, 0.5), 14, Vector3(0.5, 0.1, 0.5), 1.6, 7.0, 2.6)
	puffs(p, Vector3(0, 1.0, d / 2.0 + 1.0), Color(1.0, 0.6, 0.25, 0.9), 26, Vector3(3.0, 0.2, 1.0), 1.6, 3.0, 0.08, 3.0)
	# the hazard in front: a pulsing arc of warning on the flags, as on the sheet
	var warn := glow(Color("ff3a1a"), 1.2)
	pulse.add_glow(warn)
	var r := 7.0
	for k in 22:
		var a := PI * (k + 0.5) / 22.0
		box(p, Vector3(cos(a) * r, 0.03, d / 2.0 + sin(a) * r), Vector3(0.7, 0.04, 0.16), warn, false, Vector3(0, -a + PI / 2.0, 0))
	for k in 3:
		box(p, Vector3(0, 0.02, d / 2.0 + 1.2 + k * 0.4), Vector3(mouth_w + 2.0 - k * 1.5, 0.02, 0.4), L.mat("scorch", Color("0b0807"), Color.BLACK, 0.0, 1.0), false)


## B — the furnace door: an arched timber-and-iron door, set in a stone surround.
func furnace_door(p: Node3D, at: Vector3, w: float, h: float) -> void:
	var ring := surf(BLOCKS, Color(0.75, 0.72, 0.7))
	box(p, at + Vector3(0, (h - w / 2.0) / 2.0, 0), Vector3(w, h - w / 2.0, 0.1), surf(WOOD, Color(0.6, 0.5, 0.42)), false)
	var top := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = w / 2.0
	cm.bottom_radius = w / 2.0
	cm.height = 0.1
	top.mesh = cm
	top.material_override = surf(WOOD, Color(0.6, 0.5, 0.42))
	top.rotation.x = PI / 2.0
	top.position = at + Vector3(0, h - w / 2.0, 0)
	p.add_child(top)
	for y in [0.5, h - w / 2.0 - 0.3]:
		box(p, at + Vector3(0, y, 0.07), Vector3(w, 0.12, 0.04), surf(IRON), false)
	box(p, at + Vector3(0.4, (h - w / 2.0) / 2.0, 0.08), Vector3(0.1, 0.1, 0.06), surf(IRON), false)
	_ring(p, at + Vector3(0, h - w / 2.0, 0.05), w / 2.0, 0.2, ring)
	for sx in [-1.0, 1.0]:
		box(p, at + Vector3(sx * (w / 2.0 + 0.2), (h - w / 2.0) / 2.0, 0.05), Vector3(0.4, h - w / 2.0, 0.2), ring, false)


## C — iron catwalk: a 4 x 2.5 m grate deck at `UP` on posts, railed both sides, cross braced.
func catwalk(at: Vector3, rot_y := 0.0, west_end := false, open_south := false) -> void:
	var p := piece(at, rot_y)
	var iron := surf(IRON)
	box(p, Vector3(0, -0.1, 0), Vector3(4.02, 0.2, 2.5), surf(GRATE))
	for sz in [-1.0, 1.0]:
		box(p, Vector3(0, -0.25, sz * 1.25), Vector3(4.02, 0.3, 0.12), iron, false)
		cyl(p, Vector3(-1.6, -UP / 2.0, sz * 1.1), 0.12, UP, iron, true, Vector3.ZERO, 8)
		if open_south and sz > 0.0:
			continue
		box(p, Vector3(0, 1.05, sz * 1.2), Vector3(4.02, 0.08, 0.08), iron, false)
		box(p, Vector3(0, 0.55, sz * 1.2), Vector3(4.02, 0.05, 0.05), iron, false)
		collider(p, Vector3(0, 0.55, sz * 1.2), Vector3(4.0, 1.1, 0.06))
		for x in [-2.0, 0.0, 2.0]:
			box(p, Vector3(x, 0.55, sz * 1.2), Vector3(0.08, 1.1, 0.08), iron, false)
	box(p, Vector3(-1.6, -UP / 2.0, 0), Vector3(0.08, UP * 1.05, 0.08), iron, false, Vector3(0.6, 0, 0))
	if west_end:
		box(p, Vector3(-2.0, 0.55, 0), Vector3(0.06, 1.1, 2.4), iron)


## D — iron stairs: 2.2 m wide treads of grate on iron stringers, railed, rising `rise` toward -Z.
func iron_stairs(at: Vector3, rot_y: float, run: float, rise := UP) -> void:
	var p := piece(at, rot_y)
	ramp(p, Vector3.ZERO, 2.2, run, rise, L.mat("void", Color("070606"), Color.BLACK, 0.0, 1.0), surf(GRATE))
	var ang := atan2(rise, run)
	var iron := surf(IRON)
	for sx in [-1.0, 1.0]:
		box(p, Vector3(sx * 1.15, rise / 2.0, -run / 2.0), Vector3(0.14, 0.4, sqrt(run * run + rise * rise)), iron, false, Vector3(ang, 0, 0))
		box(p, Vector3(sx * 1.15, rise / 2.0 + 1.0, -run / 2.0), Vector3(0.07, 0.07, sqrt(run * run + rise * rise)), iron, false, Vector3(ang, 0, 0))
		# The rail's collider, tilted to the slope, poked 0.23 m past the foot of the stairs as a thin
		# blade at knee height, and enemies cutting the corner off the stairs hooked their bodies
		# over its end (soak tests). It now starts 0.3 m up the slope, and a newel post from the
		# floor closes the end, so a body meets a full-height post and slides off it.
		var along := Vector3(0, sin(ang), -cos(ang)) * 0.3
		collider(p, Vector3(sx * 1.15, rise / 2.0 + 0.55, -run / 2.0) + along, Vector3(0.06, 1.1, sqrt(run * run + rise * rise) - 0.6), Vector3(ang, 0, 0))
		box(p, Vector3(sx * 1.15, 0.75, -0.2), Vector3(0.1, 1.5, 0.1), iron)
		for k in 4:
			var u := (k + 0.5) / 4.0
			box(p, Vector3(sx * 1.15, rise * u + 0.5, -run * u), Vector3(0.06, 1.0, 0.06), iron, false)


## The gantry over the furnace hall: iron trusses on brick piers, chain hoists, and a crucible
## hanging over the catwalk, alight.
func gantry() -> void:
	var p := piece(Vector3.ZERO)
	var iron := surf(IRON)
	var y := 10.5
	for x in [-12.5, 12.5]:
		box(p, Vector3(x, y / 2.0, -4.0), Vector3(1.2, y, 1.2), surf(BRICK))
	for z in [-4.6, -3.4]:
		box(p, Vector3(0, y, z), Vector3(26.0, 0.5, 0.25), iron, false)
		box(p, Vector3(0, y - 1.4, z), Vector3(26.0, 0.25, 0.2), iron, false)
		for k in 13:
			var x := -12.0 + k * 2.0
			box(p, Vector3(x + 1.0, y - 0.7, z), Vector3(0.12, 1.6, 0.12), iron, false, Vector3(0, 0, 0.9 if k % 2 == 0 else -0.9))
	box(p, Vector3(0, y + 0.3, -4.0), Vector3(26.0, 0.12, 1.4), iron, false)
	# the trolley on the gantry, its chains, and the bucket
	box(p, Vector3(1.5, y - 1.7, -4.0), Vector3(1.6, 0.5, 1.6), iron, false)
	for sx in [-0.4, 0.4]:
		chain(p, Vector3(1.5 + sx, y - 2.0, -4.0), Vector3(1.5 + sx * 2.0, 6.2, -4.0))
	chain(p, Vector3(-6.0, y - 1.6, -3.4), Vector3(-6.0, 5.4, -3.4))
	chain(p, Vector3(7.5, y - 1.6, -4.6), Vector3(7.5, 6.6, -4.6))
	var b := piece_in(p, Vector3(1.5, 5.0, -4.0))
	cyl(b, Vector3(0, 0.6, 0), 1.0, 1.3, surf(IRON, Color(0.8, 0.75, 0.7)), false, Vector3.ZERO, 14, 1.25)
	cyl(b, Vector3(0, 1.27, 0), 1.1, 0.06, surf(SLAG), false, Vector3.ZERO, 14)   # 5 cm proud of the rim
	box(b, Vector3(0, 1.3, 0), Vector3(2.7, 0.12, 0.12), iron, false)
	light(b, Vector3(0, 1.8, 0), FIRE, 2.2, 10.0)
	puffs(b, Vector3(0, 1.5, 0), Color(1.0, 0.55, 0.2, 0.9), 12, Vector3(0.7, 0.1, 0.7), 1.4, 2.5, 0.07, 3.0)


## The maintenance gallery: a brick-walled passage at `UP` running east from the catwalk to x 28,
## over an open arcade, then iron stairs down into the quench court.
func gallery() -> void:
	var p := piece(Vector3.ZERO)
	var brick := surf(BRICK)
	var vbrick := surf(BRICK, Color.WHITE, false, 0.45)
	var z0 := -12.0
	var z1 := -9.5
	var x0 := 13.0
	var x1 := 29.5
	var zc := (z0 + z1) / 2.0
	# the block behind it: the maintenance house, up to the north wall
	box(p, Vector3(24.0, 4.5, -17.25), Vector3(20.0, 9.0, 9.5), vbrick)
	for k in 4:
		if k % 2 == 0:
			furnace_door(p, Vector3(16.5 + k * 4.5, 0, -12.48), 1.4, 2.4)
		else:
			box(p, Vector3(16.5 + k * 4.5, 2.0, -12.45), Vector3(1.0, 1.2, 0.06), glow(FIRE, 1.2), false)
	# the deck, on piers, with the arcade under it. It runs back to the house wall (z -12.5): a 0.5 m
	# slot between them caught enemies pushed off the walkable edge (soak tests).
	box(p, Vector3((x0 + x1) / 2.0, UP - 0.2, (z1 - 12.5) / 2.0), Vector3(x1 - x0, 0.4, z1 + 12.5), surf(BASALT, Color(1.1, 1.1, 1.1)))
	for x in range(15, 30, 4):
		box(p, Vector3(x, (UP - 0.4) / 2.0, z1 - 0.4), Vector3(0.8, UP - 0.4, 0.8), brick)
	for x in range(15, 28, 4):
		_ring(p, Vector3(x + 2.0, UP - 2.4, z1 - 0.4), 1.6, 0.8, surf(BLOCKS, Color(0.75, 0.72, 0.7)))
	# the passage: a parapet with tall openings to the court, posts, a slate roof
	box(p, Vector3(20.75, UP + 0.55, z1 - 0.15), Vector3(12.5, 1.1, 0.3), brick)
	for x in range(15, 27, 2):
		box(p, Vector3(x, UP + 1.8, z1 - 0.15), Vector3(0.45, 3.6, 0.35), brick, false)
	box(p, Vector3((x0 + x1) / 2.0, UP + 3.75, zc), Vector3(x1 - x0, 0.3, z1 - z0 + 0.6), brick, false)
	box(p, Vector3((x0 + x1) / 2.0, UP + 4.0, zc + 0.2), Vector3(x1 - x0 + 0.4, 0.15, z1 - z0 + 1.2), surf(SLATE), false, Vector3(-0.15, 0, 0))
	box(p, Vector3(x1 + 0.2, UP + 1.6, zc - 0.3), Vector3(0.4, 3.2, 1.8), brick)
	for x in [18.0, 26.0]:
		lantern(p, Vector3(x, UP + 2.6, z0 + 0.4))
	# iron stairs down from the east end into the court
	iron_stairs(Vector3(28.3, 0, 0.0), 0.0, 9.5)


## E — quench trough: a 4 m stone trough of cold water, steaming, iron banded.
func quench_trough(at: Vector3, rot_y := 0.0) -> void:
	var p := piece(at, rot_y)
	var stone := surf(BLOCKS, Color(0.8, 0.8, 0.85))
	box(p, Vector3(0, 0.15, 0), Vector3(4.0, 0.3, 2.4), stone)
	for sz in [-1.0, 1.0]:
		box(p, Vector3(0, 0.6, sz * 1.0), Vector3(4.0, 1.2, 0.4), stone)
	box(p, Vector3(0, 0.6, 0), Vector3(4.0, 1.2, 1.6), stone, true)
	box(p, Vector3(0, 0.95, 0), Vector3(4.02, 0.05, 1.6), surf(WATER), false)
	for x in [-1.4, 1.4]:
		box(p, Vector3(x, 0.6, 0), Vector3(0.12, 1.25, 2.45), surf(IRON), false)
	puffs(p, Vector3(0, 1.2, 0), Color(0.5, 0.45, 0.5, 0.14), 8, Vector3(1.6, 0.1, 0.6), 0.8, 4.0, 1.8)


## A spout off the east wall, pouring into the trough below it, steaming.
func spout(at: Vector3) -> void:
	var p := piece(at)
	box(p, Vector3(0, 4.6, 0), Vector3(1.2, 0.5, 0.8), surf(BLOCKS, Color(0.75, 0.72, 0.7)), false)
	box(p, Vector3(-0.9, 4.5, 0), Vector3(1.2, 0.25, 0.5), surf(IRON), false)
	var fall: StandardMaterial3D = L.mat("waterfall", Color(0.55, 0.6, 0.65), Color(0.25, 0.3, 0.35), 0.4, 0.05, 0.2)
	box(p, Vector3(-1.45, 2.7, 0), Vector3(0.15, 3.6, 0.45), fall, false)
	puffs(p, Vector3(-2.0, 1.2, 0), Color(0.55, 0.52, 0.58, 0.16), 14, Vector3(0.6, 0.2, 1.4), 1.0, 4.0, 2.2)


## F — crucible trolley: an iron cart on four wheels carrying a bucket of molten slag.
func crucible_trolley(at: Vector3, rot_y := 0.0, hot := true) -> void:
	var p := piece(at, rot_y)
	var iron := surf(IRON)
	box(p, Vector3(0, 0.75, 0), Vector3(1.6, 0.25, 2.4), iron)
	box(p, Vector3(0, 0.5, 0), Vector3(1.4, 0.9, 2.4), iron, true)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			cyl(p, Vector3(sx * 0.8, 0.35, sz * 0.8), 0.35, 0.14, iron, false, Vector3(0, 0, PI / 2.0), 12)
	cyl(p, Vector3(0, 1.55, 0), 0.75, 1.3, surf(IRON, Color(0.75, 0.68, 0.62)), false, Vector3.ZERO, 14, 0.95)
	box(p, Vector3(0, 1.9, 0), Vector3(2.1, 0.12, 0.12), iron, false)
	if hot:
		cyl(p, Vector3(0, 2.23, 0), 0.88, 0.06, surf(SLAG, Color(1.0, 0.99, 0.99)), false, Vector3.ZERO, 14)
		light(p, Vector3(0, 2.8, 0), FIRE, 1.6, 7.0)
		puffs(p, Vector3(0, 2.4, 0), Color(1.0, 0.55, 0.2, 0.9), 8, Vector3(0.5, 0.1, 0.5), 1.2, 2.0, 0.06, 3.0)
	else:
		cyl(p, Vector3(0, 2.18, 0), 0.88, 0.06, L.mat("cold slag", Color("1a1412"), Color.BLACK, 0.0, 0.9), false, Vector3.ZERO, 14)


func rails(p: Node3D, a: Vector3, b: Vector3) -> void:
	var len := a.distance_to(b)
	var c := (a + b) / 2.0
	for sx in [-0.6, 0.6]:
		box(p, c + Vector3(sx, 0.05, 0), Vector3(0.1, 0.1, len), surf(IRON), false)
	var z := 0.0
	while z < len:
		box(p, a + Vector3(0, 0.03, z), Vector3(1.8, 0.06, 0.25), surf(WOOD, Color(0.4, 0.35, 0.3)), false)
		z += 0.8


## G — slag channel: 4 m of stone-lined channel with slag creeping down it, curbed both sides
## (open where a grate crosses).
func slag_channel(at: Vector3, crossing := false) -> void:
	var p := piece(at)
	var stone := surf(BLOCKS, Color(0.6, 0.58, 0.58))
	var hot := surf(SLAG)
	# the slag surface sits 0.18 m above the floor, clear of it (level with it, the two z-fight)
	box(p, Vector3(0, 0.12, 0), Vector3(1.4, 0.12, 4.02), hot, false)
	for sx in [-1.0, 1.0]:
		if crossing:
			box(p, Vector3(sx * 0.9, 0.3, -1.6), Vector3(0.4, 0.6, 0.8), stone)
			box(p, Vector3(sx * 0.9, 0.3, 1.6), Vector3(0.4, 0.6, 0.8), stone)
		else:
			box(p, Vector3(sx * 0.9, 0.3, 0), Vector3(0.4, 0.6, 4.02), stone)
	if not crossing:
		barrier(at + Vector3(0, 0.8, 0), Vector3(1.4, 1.6, 4.0))
	if int(at.z) % 8 == 0:
		light(p, Vector3(0, 0.6, 0), FIRE, 0.9, 4.5)


func grate_bridge(at: Vector3) -> void:
	var p := piece(at)
	box(p, Vector3(0, 0.22, 0), Vector3(2.4, 0.06, 2.4), surf(GRATE))   # above the slag
	# Its edge stands 0.19-0.25 m off the floor: the navigation mesh calls that walkable,
	# but an enemy capsule meets it as a wall (soak tests left whole waves pressed against
	# it). A 1 m ramp, invisible, at each end the paths come from.
	for sx in [-1.0, 1.0]:
		collider(p, Vector3(sx * 1.7, 0.095, 0), Vector3(1.04, 0.06, 2.4), Vector3(0, 0, -sx * atan2(0.25, 1.0)))


## Forge block: a squared stone with an anvil on it (cover).
func forge_block(p: Node3D, at: Vector3, rot_y := 0.0) -> void:
	var n := piece_in(p, at, rot_y)
	box(n, Vector3(0, 0.55, 0), Vector3(1.8, 1.1, 1.3), surf(BLOCKS, Color(0.7, 0.68, 0.68)))
	box(n, Vector3(0, 1.2, 0), Vector3(0.9, 0.2, 0.35), surf(IRON), false)
	box(n, Vector3(0, 1.4, 0), Vector3(1.1, 0.2, 0.4), surf(IRON), false)
	prism(n, Vector3(0.75, 1.4, 0), Vector3(0.4, 0.2, 0.38), surf(IRON), Vector3(0, 0, -PI / 2.0))


func slag_crate(p: Node3D, at: Vector3, rot_y := 0.0) -> void:
	var n := piece_in(p, at, rot_y)
	box(n, Vector3(0, 0.5, 0), Vector3(1.4, 1.0, 1.4), surf(IRON, Color(0.8, 0.75, 0.7)))
	box(n, Vector3(0, 1.04, 0), Vector3(1.2, 0.04, 1.2), surf(SLAG, Color(0.98, 1.0, 1.0)), false)
	for k in 3:
		rock(n, Vector3(_rng.randf_range(-0.4, 0.4), 0.95, _rng.randf_range(-0.4, 0.4)), Vector3(0.4, 0.3, 0.35), L.mat("cold slag", Color("1a1412")), _rng.randf() * TAU, false, k)


func pillar(p: Node3D, at: Vector3, h: float) -> void:
	box(p, at + Vector3(0, h / 2.0, 0), Vector3(1.2, h, 1.2), surf(BRICK))
	box(p, at + Vector3(0, 0.3, 0), Vector3(1.5, 0.6, 1.5), surf(BLOCKS, Color(0.7, 0.68, 0.68)), false)
	box(p, at + Vector3(0, h - 0.15, 0), Vector3(1.5, 0.3, 1.5), surf(BLOCKS, Color(0.7, 0.68, 0.68)), false)


## A wall torch: an iron bracket holding a caged flame, facing +Z of its rotation.
func torch(at: Vector3, rot_y: float) -> void:
	var p := piece(at, rot_y)
	var iron := surf(IRON)
	box(p, Vector3(0, -0.3, 0.2), Vector3(0.08, 0.08, 0.45), iron, false)
	box(p, Vector3(0, -0.15, 0.05), Vector3(0.18, 0.5, 0.06), iron, false)
	cyl(p, Vector3(0, 0, 0.42), 0.16, 0.3, iron, false, Vector3.ZERO, 8, 0.2)
	box(p, Vector3(0, 0.16, 0.42), Vector3(0.14, 0.2, 0.14), glow(FIRE, 6.0), false)
	light(p, Vector3(0, 0.4, 0.8), Color("ff8c3a"), 1.8, 10.0)
	puffs(p, Vector3(0, 0.25, 0.42), Color(1.0, 0.55, 0.2, 0.9), 5, Vector3(0.08, 0.03, 0.08), 1.0, 1.2, 0.05, 3.0)


func brazier(p: Node3D, at: Vector3) -> void:
	cyl(p, at + Vector3(0, 0.6, 0), 0.12, 1.2, surf(IRON), true, Vector3.ZERO, 8)
	cyl(p, at + Vector3(0, 1.3, 0), 0.5, 0.35, surf(IRON), false, Vector3.ZERO, 10, 0.6)
	cyl(p, at + Vector3(0, 1.5, 0), 0.5, 0.04, surf(SLAG, Color(1.0, 1.0, 0.99)), false, Vector3.ZERO, 10)
	light(p, at + Vector3(0, 2.0, 0), FIRE, 1.6, 8.0)
	puffs(p, at + Vector3(0, 1.6, 0), Color(1.0, 0.55, 0.2, 0.9), 8, Vector3(0.3, 0.05, 0.3), 1.4, 1.8, 0.06, 3.0)


# ------------------------------------------------------------------ light and distance

func _atmosphere() -> void:
	sky(Color("100818"), Color("3c2444"), Color("2a1a30"), Vector3(-0.35, 0.22, -1.0), Color("9a6ab8"), 0.7, Color("0a060c"))
	L.sun.light_color = Color("9a80c8")
	L.sun.light_energy = 0.35
	L.env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	L.env.ambient_light_color = Color("3a2a2c")
	L.env.ambient_light_energy = 0.95
	L.env.fog_light_color = Color("3a2234")
	L.env.fog_density = 0.01
	L.env.fog_sky_affect = 0.3
	L.env.glow_intensity = 1.0
	L.env.glow_bloom = 0.1
	puffs(L, Vector3(0, 12.0, -10.0), Color(0.16, 0.12, 0.16, 0.25), 18, Vector3(30, 2, 10), 0.3, 12.0, 8.0)


## Beyond the walls: ruined arcades and towers on every side, cracked with violet light.
func _backdrop() -> void:
	var far := piece(Vector3.ZERO)
	var stone: StandardMaterial3D = L.mat("ruin", Color("1a1418"), Color.BLACK, 0.0, 1.0)
	var vein := glow(HIVE, 3.0)
	for i in 26:
		var a := TAU * i / 26.0 + _rng.randf_range(-0.05, 0.05)
		var r := _rng.randf_range(55, 85)
		var h := _rng.randf_range(12, 34)
		var w := _rng.randf_range(4, 9)
		var n := piece_in(far, Vector3(sin(a) * r, 0, cos(a) * r), a)
		box(n, Vector3(0, h / 2.0, 0), Vector3(w, h, w * 0.8), stone, false)
		if i % 3 == 0:
			for k in 3:
				box(n, Vector3(-w / 2.0 + w * (k + 0.5) / 3.0, h + 1.0, 0), Vector3(w / 4.0, 2.0, w * 0.8), stone, false)
		else:
			prism(n, Vector3(0, h + w * 0.6, 0), Vector3(w, w * 1.2, w * 0.8), stone)
		if i % 2 == 0:
			box(n, Vector3(_rng.randf_range(-1, 1), h * 0.6, w * 0.41), Vector3(0.3, h * 0.6, 0.05), vein, false, Vector3(0, 0, _rng.randf_range(-0.4, 0.4)))
		# arcades between the towers
		if i % 2 == 1:
			for k in 3:
				var ax := w / 2.0 + 3.0 + k * 6.0
				box(n, Vector3(ax, 5.0, 0), Vector3(1.4, 10.0, 2.0), stone, false)
				_ring(n, Vector3(ax + 3.0, 7.0, 0), 2.3, 2.0, stone)
			box(n, Vector3(w / 2.0 + 9.0, 10.5, 0), Vector3(19.0, 1.4, 2.0), stone, false)
	# a Hive spire rising behind the furnace
	fin(far, Vector3(-18, 0, -90), 60.0, 8.0, 5.0, Vector3(0, 0.4, -0.12), glow(Color("8f4dd6"), 2.0), 2, false)
	fin(far, Vector3(-10, 0, -96), 42.0, 6.0, 4.0, Vector3(0, -0.3, 0.1), glow(Color("8f4dd6"), 2.0), 5, false)
