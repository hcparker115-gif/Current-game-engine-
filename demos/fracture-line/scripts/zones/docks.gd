## Greendale River Dock (the River Dock sheets): Greendale's river trade landing below the damaged
## stone bridge. Wooden wharves, a grounded barge and mist over cold grey water, with warm
## warehouse lamps.
##
## The kit from the sheet, on a 4 m module (functions here, sizes as on the sheet):
##   01 pier_module      W4 D4, deck 2.0 m over the water on timber piles
##   02 river_wall       W4 D1 H3.5 dressed stone, mooring rings
##   03 dock_stairs      W4 run 3 rise to the quay
##   04 warehouse        W16 D6 H8.5 in 4 m bays: stone ground storey, jettied timber frame above
##   05 mooring_pile     0.6 m bundle of piles lashed with rope
##   06 barge            L24 W6 H5.5, grounded, a walkable deck (the flank)
##   07 cargo            bundles, crates, barrels (cover)
##   08 bridge           12 m spans, raised deck at 5 m (the high ground)
##
## Layout (north is -Z): the warehouse approach along the north-west, the exposed quay in the
## middle, the river and the grounded barge along the south, the raised bridge remnant across an
## inlet in the north-east, and the dry bank climbing to the inland exit in the east.
## Heights: quay 0, waterline shingle -1.6, river -2.0, bridge deck 5.
extends "res://scripts/zones/kit.gd"

const SHORE := -1.6
const RIVER := -2.0
const DECK := 5.0
const WARM := Color("ffb35c")


func build(level: Node3D) -> void:
	L = level
	_rng.seed = 11
	var base := piece(Vector3.ZERO)
	var cobbles := surf(GROUND, Color(0.85, 0.92, 1.05))
	# the quay: wet cobbles from the warehouses to the river wall, and the ground east of it
	box(base, Vector3(-7, -1.5, -7.25), Vector3(54, 3, 22.5), cobbles)               # x -34..20, z -18.5..4
	box(base, Vector3(-13.5, -1.5, -21.75), Vector3(41, 3, 6.5), cobbles)            # x -34..7, z -25..-18.5
	box(base, Vector3(-7, -1.5, 5.0), Vector3(54, 3, 2), surf(BLOCKS))               # river wall top course, z 4..6
	box(base, Vector3(27, -1.5, -8.25), Vector3(14, 3, 20.5), surf(GRASS))           # x 20..34, z -18.5..2
	box(base, Vector3(30.5, -1.5, -21.75), Vector3(7, 3, 6.5), surf(GRASS))          # x 27..34, z -25..-18.5
	box(base, Vector3(-7, 0.06, 5.75), Vector3(54, 0.12, 0.5), surf(BLOCKS, Color(0.8, 0.8, 0.82)), false)   # coping
	# the waterline: shingle and mud under the wall, the river beyond
	box(base, Vector3(0, SHORE - 1.0, 8.0), Vector3(68, 2, 4), surf(MUD))              # z 6..10
	# shelving into the water: solid, so the shingle stays one walkable strip past the dock stairs' side
	# walls (they leave only z 8.9..10 of the box above, which the bake's agent radius closed off and
	# stranded enemies west of the stairs)
	box(base, Vector3(0, SHORE - 1.12, 10.6), Vector3(68, 2, 1.4), surf(MUD))
	var water := surf(WATER)
	box(base, Vector3(0, RIVER - 0.5, 50.0), Vector3(240, 1, 80), water, false)
	box(base, Vector3(-80, RIVER - 0.5, 0.0), Vector3(90, 1, 60), water, false)
	box(base, Vector3(0, RIVER - 3.0, 30.0), Vector3(240, 1, 40), surf(MUD), false)   # river bed under the water
	for x in range(-32, 22, 4):
		river_wall(Vector3(x + 2.0, 0, 6.0), 0.0, x % 8 == 0)
	# the river is out of bounds: the barge's hull, and walls nobody sees
	barrier(Vector3(-32.75, -1.0, 11.0), Vector3(4.5, 8, 0.6))    # x -35..-30.5
	barrier(Vector3(-13.75, -1.0, 11.0), Vector3(15.5, 8, 0.6))   # x -21.5..-6
	barrier(Vector3(27.0, -1.0, 11.0), Vector3(16, 8, 0.6))       # x 19..35
	barrier(Vector3(6.5, -1.0, 17.6), Vector3(27, 8, 0.6))        # behind the barge
	barrier(Vector3(-6.3, -1.0, 14.3), Vector3(0.6, 8, 7))
	barrier(Vector3(19.3, -1.0, 14.3), Vector3(0.6, 8, 7))
	barrier(Vector3(-34.5, 2, 0), Vector3(1, 12, 60))
	barrier(Vector3(34.5, 2, 0), Vector3(1, 12, 60))
	barrier(Vector3(0, 2, -25.5), Vector3(70, 12, 1))

	# 04 — the warehouse approach: two frontages along the north-west, the way in from the west
	warehouse(Vector3(-26, 0, -21.5), 16.0, 7.0)
	warehouse(Vector3(-12, 0, -21.5), 12.0, 7.0, true)
	L.player_start = Vector3(-31.0, 1.0, -9.0)
	var approach := piece(Vector3.ZERO)
	for at in [Vector3(-31.5, 0, -16.0), Vector3(-21.0, 0, -16.6), Vector3(-9.0, 0, -16.4)]:
		cargo(approach, at, _rng.randf_range(-0.3, 0.3))
	for at in [Vector3(-28.6, 0, -16.8), Vector3(-28.0, 0, -16.4), Vector3(-16.5, 0, -16.8), Vector3(-5.5, 0, -16.6)]:
		barrel(approach, at)
	crate_stack_w(approach, Vector3(-25.0, 0, -8.5), 0.3)
	crate_stack_w(approach, Vector3(-30.5, 0, -2.5), -0.2)
	bundle(approach, Vector3(-18.5, 0, -4.0), Vector3(2.4, 1.3, 1.6), 0.15)
	lamp_post(Vector3(-29.0, 0, -5.0))
	lamp_post(Vector3(-17.0, 0, -12.0))

	# 01 — a timber pier out over the water in the west, on a stone foot over the shingle
	box(base, Vector3(-26.0, SHORE / 2.0, 8.3), Vector3(8, -SHORE, 4.6), surf(BLOCKS))
	for z in [12.6, 16.6]:
		pier_module(Vector3(-28.0, 0, z))
		pier_module(Vector3(-24.0, 0, z))
	barrier(Vector3(-26.0, 1.0, 18.9), Vector3(8.6, 2.0, 0.4))
	barrier(Vector3(-30.3, 1.0, 14.5), Vector3(0.4, 2.0, 8.6))
	barrier(Vector3(-21.7, 1.0, 14.5), Vector3(0.4, 2.0, 8.6))
	for at in [Vector3(-30.4, 0, 18.8), Vector3(-21.6, 0, 18.8), Vector3(-30.4, 0, 12.0), Vector3(-21.6, 0, 13.4)]:
		mooring_pile(at, 3.0)
	cargo(piece(Vector3.ZERO), Vector3(-27.0, 0, 15.5), 0.6)
	barrel(base, Vector3(-23.0, 0, 17.6))
	rope_coil(base, Vector3(-24.5, 0, 12.0))
	lamp_post(Vector3(-22.3, 0, 11.0))

	# 03 — dock stairs from the quay down to the waterline, west of the barge and at the east end
	dock_stairs(Vector3(-9.5, SHORE, 0.0))
	dock_stairs(Vector3(11.0, SHORE, 0.0))

	# 06 — the grounded barge: the flank along the water, boarded by gangplanks off the shingle
	barge(Vector3(6.5, 0, 14.0))

	# the exposed quay: open cobbles, bollards on the wall, scattered cargo for cover
	var quay := piece(Vector3.ZERO)
	for x in [-30.0, -20.0, -9.0, -1.0, 7.0, 13.0, 19.0]:
		bollard(quay, Vector3(x, 0, 4.9))
	for at in [Vector3(-10.0, 0, -4.0), Vector3(1.0, 0, -9.0), Vector3(8.0, 0, -1.5), Vector3(-3.0, 0, 1.5), Vector3(14.0, 0, -7.0)]:
		cargo(quay, at, _rng.randf_range(-0.6, 0.6))
	crate_stack_w(quay, Vector3(-4.0, 0, -13.0), 1.1)
	crate_stack_w(quay, Vector3(16.5, 0, 0.0), 0.4)
	bundle(quay, Vector3(5.0, 0, -15.5), Vector3(2.2, 1.2, 1.5), -0.2)
	bundle(quay, Vector3(-15.5, 0, 2.5), Vector3(2.0, 1.1, 1.4), 0.5)
	rope_coil(quay, Vector3(-6.5, 0, 4.2))
	rope_coil(quay, Vector3(10.5, 0, 4.0))
	for at in [Vector3(-6.0, 0, -9.0), Vector3(4.0, 0, 3.2), Vector3(15.0, 0, -13.0)]:
		lamp_post(at)

	# 08 — the bridge remnant: two spans over the inlet in the north-east, stairs at both ends
	bridge()

	# the dry bank: rough grass climbing from the waterline to the inland exit in the east
	var bank := piece(Vector3.ZERO)
	ramp(bank, Vector3(27.0, SHORE, 10.2), 14.0, 8.2, -SHORE, surf(GRASS), null, true)
	box(bank, Vector3(27.0, SHORE - 0.5, 6.1), Vector3(14, 1, 8.2), surf(MUD), true)
	for r in [[Vector3(22.0, SHORE, 9.0), Vector3(1.6, 1.0, 1.3)], [Vector3(32.5, -0.6, 4.5), Vector3(2.2, 1.4, 1.8)],
			[Vector3(21.5, 0, -2.0), Vector3(1.4, 1.1, 1.2)], [Vector3(22.5, 0, -9.0), Vector3(2.6, 1.8, 2.0)]]:
		rock(bank, r[0], r[1], surf(STONE, Color(0.7, 0.72, 0.75)), _rng.randf() * TAU, true, _rng.randi_range(0, 99))
	box(bank, Vector3(32.4, 0.02, -6.0), Vector3(2.2, 0.04, 17.0), surf(MUD), false)   # the track inland
	dead_tree(bank, Vector3(31.5, 0, 1.0))
	for z in range(-22, 0, 3):
		box(bank, Vector3(25.4, 0.6, z), Vector3(0.14, 1.2, 0.14), surf(WOOD))
		box(bank, Vector3(25.4, 0.9, z + 1.5), Vector3(0.08, 0.08, 3.0), surf(WOOD, Color(0.8, 0.75, 0.7)), false)
	# the inland exit: a stile in the far fence, the track running on up the hill
	var exit := piece(Vector3(33.4, 0, -14.0))
	for sz in [-1.0, 1.0]:
		box(exit, Vector3(0, 1.0, sz * 1.6), Vector3(0.25, 2.0, 0.25), surf(WOOD))
	box(exit, Vector3(0, 1.0, 0), Vector3(0.1, 0.1, 3.2), surf(WOOD), false)
	box(exit, Vector3(0, 0.5, 0), Vector3(0.1, 0.1, 3.2), surf(WOOD), false)
	lantern(exit, Vector3(0, 2.3, -1.6))
	box(base, Vector3(40.0, 0.5, -14.0), Vector3(12, 1, 3.4), surf(MUD), false, Vector3(0, 0, 0.16))

	# the Hive comes up out of the waterline and the inland edge (placement is the game's, not the sheet's)
	L.spawns.assign([Vector3(12.0, 0, -9.0), Vector3(4.0, -0.3, 13.0), Vector3(32.5, 0, -21.0), Vector3(-9.0, SHORE, 8.0),
		Vector3(17.0, DECK, -21.5)])
	_atmosphere()
	_backdrop()
	L.set_meta("lights", lights)


# ------------------------------------------------------------------ the kit

## 01 Pier module: a 4 x 4 m timber deck at quay height on piles standing in the water.
func pier_module(pos: Vector3) -> Node3D:
	var p := piece(pos)
	box(p, Vector3(0, -0.15, 0), Vector3(4.0, 0.3, 4.0), surf(WOOD, Color(0.9, 0.85, 0.8), true))
	for sx in [-1.0, 1.0]:
		box(p, Vector3(sx * 1.9, -0.45, 0), Vector3(0.25, 0.3, 4.0), surf(WOOD, Color(0.6, 0.55, 0.5)), false)
		for sz in [-1.0, 1.0]:
			cyl(p, Vector3(sx * 1.8, (RIVER - 1.5) / 2.0 - 0.3, sz * 1.6), 0.18, -RIVER + 2.2, surf(WOOD, Color(0.55, 0.5, 0.45)), false)
	# cross bracing between the piles
	for sz in [-1.0, 1.0]:
		box(p, Vector3(0, -1.3, sz * 1.6), Vector3(4.2, 0.12, 0.1), surf(WOOD, Color(0.55, 0.5, 0.45)), false, Vector3(0, 0, 0.32))
	return p


## 02 River wall: 4 m of dressed stone from the quay down into the water, a ring every other bay.
func river_wall(pos: Vector3, rot_y := 0.0, ring := false) -> Node3D:
	var p := piece(pos, rot_y)
	box(p, Vector3(0, (RIVER - 1.0) / 2.0, -0.4), Vector3(4.02, -RIVER + 1.0, 0.8), surf(BLOCKS), false)
	if ring:
		var tm := TorusMesh.new()
		tm.inner_radius = 0.1
		tm.outer_radius = 0.16
		var mi := MeshInstance3D.new()
		mi.mesh = tm
		mi.material_override = surf(IRON)
		mi.position = Vector3(0, -0.6, 0.05)
		mi.rotation.x = PI / 2.0
		p.add_child(mi)
		box(p, Vector3(0, -0.45, 0.04), Vector3(0.12, 0.12, 0.1), surf(IRON), false)
	return p


## 03 Dock stairs: stone steps down the face of the river wall, from the quay edge to the
## waterline, `pos` at the foot; they climb toward -X, a cheek wall on the river side.
func dock_stairs(pos: Vector3) -> Node3D:
	var p := piece(pos + Vector3(0, 0, 7.25), PI / 2.0)
	ramp(p, Vector3.ZERO, 2.5, 5.0, -SHORE, surf(BLOCKS), surf(BLOCKS, Color(0.8, 0.8, 0.82)))
	box(p, Vector3(-1.45, -SHORE / 2.0 + 0.2, -2.5), Vector3(0.4, -SHORE + 0.4, 5.0), surf(BLOCKS), true)
	return p


## 04 Warehouse frontage: a stone ground storey with doors and lit windows, a jettied timber-framed
## upper storey with plaster infill, a slate roof with gables, an awning and a red banner.
func warehouse(c: Vector3, w: float, d: float, chimney := false) -> Node3D:
	var p := piece(c)
	var g := 3.6
	var u := 3.2
	var front := d / 2.0
	box(p, Vector3(0, g / 2.0, 0), Vector3(w, g, d), surf(BLOCKS))
	box(p, Vector3(0, g + u / 2.0, 0.2), Vector3(w + 0.2, u, d + 0.4), surf(PLASTER))
	var dark := surf(WOOD, Color(0.55, 0.45, 0.38))
	var beam := surf(WOOD, Color(0.55, 0.45, 0.38), true)
	box(p, Vector3(0, g + 0.12, front + 0.3), Vector3(w + 0.4, 0.3, 0.3), beam, false)
	box(p, Vector3(0, g + u - 0.1, front + 0.42), Vector3(w + 0.3, 0.22, 0.12), beam, false)
	var bays := int(w / 4.0)
	for i in bays + 1:
		var x := -w / 2.0 + w * i / bays
		box(p, Vector3(clampf(x, -w / 2.0 + 0.12, w / 2.0 - 0.12), g + u / 2.0, front + 0.44), Vector3(0.24, u, 0.1), dark, false)
	for i in bays:
		var x := -w / 2.0 + 4.0 * (i + 0.5)
		# upper storey: a lit window between braces
		var win := glow(WARM, 1.2 if (i + int(c.x)) % 3 != 0 else 0.25)
		box(p, Vector3(x, g + u * 0.55, front + 0.41), Vector3(1.4, 1.2, 0.06), win, false)
		box(p, Vector3(x, g + u * 0.55, front + 0.45), Vector3(0.07, 1.2, 0.05), dark, false)
		box(p, Vector3(x, g + u * 0.55, front + 0.45), Vector3(1.4, 0.07, 0.05), dark, false)
		box(p, Vector3(x, g + u * 0.55 - 0.66, front + 0.46), Vector3(1.6, 0.12, 0.08), dark, false)
		for sx in [-1.0, 1.0]:
			box(p, Vector3(x + sx * 1.35, g + u * 0.5, front + 0.45), Vector3(0.12, u * 1.05, 0.07), dark, false, Vector3(0, 0, sx * 0.5))
		# ground storey: alternate a great door and a window
		if i % 2 == 0:
			var door_m := glow(WARM, 0.45)
			box(p, Vector3(x, 1.4, front + 0.02), Vector3(2.4, 2.8, 0.06), door_m, false)
			door(p, Vector3(x - 1.1, 1.4, front + 0.3), 1.2, 2.8, false)
			box(p, Vector3(x, 2.95, front + 0.12), Vector3(3.0, 0.3, 0.3), beam, false)
			for sx in [-1.0, 1.0]:
				box(p, Vector3(x + sx * 1.35, 1.5, front + 0.1), Vector3(0.3, 3.0, 0.25), surf(BLOCKS, Color(0.85, 0.85, 0.85)), false)
			light(p, Vector3(x + 0.5, 2.0, front + 1.2), WARM, 1.2, 7.0)
			box(p, Vector3(x, 0.12, front + 0.6), Vector3(3.0, 0.24, 1.0), surf(BLOCKS, Color(0.8, 0.8, 0.82)), false)
		else:
			box(p, Vector3(x, 1.9, front + 0.02), Vector3(1.6, 1.3, 0.06), glow(WARM, 1.4), false)
			box(p, Vector3(x, 1.9, front + 0.06), Vector3(0.08, 1.3, 0.05), dark, false)
			box(p, Vector3(x, 1.2, front + 0.12), Vector3(1.9, 0.14, 0.24), surf(BLOCKS, Color(0.85, 0.85, 0.85)), false)
			lantern(p, Vector3(x + 1.6, 2.7, front + 0.35), i == 1)
	roof(p, Vector3(0, g + u, 0.2), w + 0.9, d + 0.4, 2.4, true)
	if chimney:
		box(p, Vector3(w / 2.0 - 2.0, g + u + 2.5, -1.0), Vector3(1.0, 3.0, 1.0), surf(BRICK))
		puffs(p, Vector3(w / 2.0 - 2.0, g + u + 4.2, -1.0), Color(0.25, 0.27, 0.3, 0.35), 10, Vector3(0.3, 0.1, 0.3), 1.2, 6.0, 1.6)
	# an awning over the first door, and the order's banner hung from the upper storey
	var aw := Vector3(-w / 2.0 + 2.0, 3.25, front + 1.1)
	box(p, aw, Vector3(3.2, 0.06, 1.8), surf(CANVAS, Color(0.6, 0.25, 0.22)), false, Vector3(0.3, 0, 0))
	for sx in [-1.0, 1.0]:
		box(p, aw + Vector3(sx * 1.5, -1.6, 0.8), Vector3(0.1, 3.0, 0.1), surf(WOOD), false)
	banner(p, Vector3(w / 2.0 - 4.0 if w > 12.0 else 0.0, g + u * 0.45, front + 0.62), 2.6, RED_BANNER)
	return p


## 05 Mooring pile: three timber piles lashed with rope, standing out of the water.
func mooring_pile(pos: Vector3, h: float) -> Node3D:
	var p := piece(pos)
	var foot := RIVER - 0.5
	var wood := surf(WOOD, Color(0.6, 0.55, 0.48))
	for k in 3:
		var a := TAU * k / 3.0
		var hh := h + 0.4 * k - foot - 0.6
		cyl(p, Vector3(sin(a) * 0.17, foot + hh / 2.0, cos(a) * 0.17), 0.15, hh, wood, k == 0, Vector3.ZERO, 8)
	var rope: StandardMaterial3D = L.mat("rope", Color("6b5634"), Color.BLACK, 0.0, 0.95)
	for y in [h - 0.9, h - 0.6]:
		cyl(p, Vector3(0, y, 0), 0.36, 0.14, rope, false, Vector3.ZERO, 10)
	return p


## 06 The grounded barge: a timber hull bound in iron, a deck of cargo under tarps, a stern cabin.
## Its deck is walkable at -0.3, its rails keep you off the water, and two gangplanks reach the
## shingle on its landward side.
func barge(c: Vector3) -> Node3D:
	var p := piece(c, 0.0)
	var L2 := 24.0
	var B := 6.0
	var deck := -0.3
	var hull := surf(WOOD, Color(0.6, 0.48, 0.4), true)
	var iron := surf(IRON)
	# the hull: a body with raked ends, iron bands and a rust stain at the waterline
	box(p, Vector3(0, (deck + RIVER - 1.0) / 2.0, 0), Vector3(L2 - 4.0, deck - RIVER + 1.0, B), hull)
	for sx in [-1.0, 1.0]:
		var end := Node3D.new()
		end.position = Vector3(sx * (L2 / 2.0 - 2.0), 0, 0)
		p.add_child(end)
		for k in 4:
			var t := (k + 0.5) / 4.0
			box(end, Vector3(sx * (t * 2.0), (deck + RIVER - 1.0) / 2.0 + t * 0.5, 0), Vector3(1.0, deck - RIVER + 1.0 + t, B * (1.0 - 0.55 * t * t)), hull, k < 2)
	for x in range(-10, 11, 4):
		box(p, Vector3(x, (deck + RIVER) / 2.0, B / 2.0 + 0.02), Vector3(0.18, deck - RIVER, 0.06), iron, false)
		box(p, Vector3(x, (deck + RIVER) / 2.0, -B / 2.0 - 0.02), Vector3(0.18, deck - RIVER, 0.06), iron, false)
	box(p, Vector3(0, RIVER + 0.15, B / 2.0 + 0.03), Vector3(L2 - 4.0, 0.3, 0.04), L.mat("rust", Color("3a1e10"), Color.BLACK, 0.0, 0.9), false)
	box(p, Vector3(0, deck - 0.02, 0), Vector3(L2 - 2.6, 0.06, B - 0.3), surf(WOOD, Color(0.75, 0.68, 0.6)), false)
	# bulwark rails all round, with gaps for the gangplanks on the landward (-Z) side
	var rail := surf(WOOD, Color(0.7, 0.6, 0.52), true)
	box(p, Vector3(0, deck + 0.5, B / 2.0 - 0.1), Vector3(L2 - 3.2, 1.0, 0.2), rail)
	box(p, Vector3(-L2 / 2.0 + 1.6, deck + 0.5, 0), Vector3(0.2, 1.0, B - 1.6), rail)
	box(p, Vector3(L2 / 2.0 - 1.6, deck + 0.5, 0), Vector3(0.2, 1.0, B - 1.6), rail)
	for seg in [[-8.1, 4.6], [1.35, 10.3], [9.45, 1.9]]:
		box(p, Vector3(seg[0], deck + 0.5, -B / 2.0 + 0.1), Vector3(seg[1], 1.0, 0.2), rail)
	# gangplanks down to the shingle at x -4.5 and +7.5 (barge space); the gaps are 2 m wide
	for gx in [-4.8, 7.5]:
		var gp := Node3D.new()
		gp.position = Vector3(gx, 0, -B / 2.0)
		gp.rotation.y = PI
		p.add_child(gp)
		ramp(gp, Vector3(0, SHORE, 2.4), 1.6, 2.4, deck - SHORE, surf(WOOD, Color(0.8, 0.72, 0.65), true), null, true)
	# the cargo deck: bundles under a red tarp, crates, barrels, a stub mast with its chain
	bundle(p, Vector3(-6.5, deck, 0.6), Vector3(3.6, 1.6, 2.6), 0.0, Color(0.55, 0.16, 0.14))
	bundle(p, Vector3(2.5, deck, 1.0), Vector3(3.0, 1.4, 2.4), 0.05, Color(0.55, 0.16, 0.14))
	crate(p, Vector3(-1.8, deck, 1.6), 1.1, 0.2)
	crate(p, Vector3(-1.8, deck + 1.1, 1.5), 0.8, -0.1)
	crate(p, Vector3(5.6, deck, -1.4), 1.0, 0.4)
	for at in [Vector3(-9.5, deck, 1.8), Vector3(-9.0, deck, 1.0), Vector3(4.8, deck, 1.9)]:
		barrel(p, at)
	cyl(p, Vector3(-0.2, deck + 2.5, 2.2), 0.18, 5.0, surf(WOOD), true, Vector3.ZERO, 8)
	box(p, Vector3(-0.2, deck + 3.9, 2.2), Vector3(3.2, 0.14, 0.14), surf(WOOD), false)
	# the stern cabin, lamp lit
	var cab := Vector3(L2 / 2.0 - 4.2, deck, 1.0)
	box(p, cab + Vector3(0, 1.2, 0), Vector3(3.0, 2.4, 3.4), surf(WOOD, Color(0.75, 0.66, 0.58)))
	roof(p, cab + Vector3(0, 2.4, 0), 3.4, 3.4, 0.5)
	box(p, cab + Vector3(-1.52, 1.4, 0.6), Vector3(0.05, 0.6, 0.8), glow(WARM, 1.6), false)
	lantern(p, cab + Vector3(-1.75, 2.2, -1.3))
	# the banner of the order down the hull, toward the river
	banner(p, Vector3(-2.0, RIVER + 1.3, B / 2.0 + 0.12), 1.4, RED_BANNER)
	# mooring chains to piles on the shingle
	for at in [Vector3(-L2 / 2.0 + 1.0, deck + 0.2, -B / 2.0), Vector3(L2 / 2.0 - 1.0, deck + 0.2, -B / 2.0)]:
		var pile: Vector3 = c + at + Vector3(signf(at.x) * 1.5, 0, -1.4)
		mooring_pile(Vector3(pile.x, 0, pile.z), 0.3)
		chain(p, at, Vector3(signf(at.x) * (L2 / 2.0 + 0.5), SHORE + 0.9, -B / 2.0 - 1.4), 0.24)
	return p


## 07 Cargo: canvas bundles roped to pallets, with a crate or two.
func bundle(p: Node3D, pos: Vector3, size: Vector3, rot_y := 0.0, cloth := Color(0.85, 0.78, 0.66)) -> void:
	var n := box(p, pos + Vector3(0, size.y / 2.0, 0), size, surf(CANVAS, cloth), true, Vector3(0, rot_y, 0))
	var rope: StandardMaterial3D = L.mat("rope", Color("6b5634"), Color.BLACK, 0.0, 0.95)
	for k in [-0.3, 0.3]:
		box(n, Vector3(k * size.x, 0, 0), Vector3(0.07, size.y + 0.04, size.z + 0.04), rope, false)
	box(n, Vector3(0, 0, 0), Vector3(size.x + 0.04, size.y + 0.04, 0.07), rope, false)
	box(n, Vector3(0, -size.y / 2.0 + 0.07, 0), Vector3(size.x + 0.1, 0.14, size.z + 0.1), surf(WOOD), false)


func cargo(p: Node3D, pos: Vector3, rot_y := 0.0) -> void:
	var n := piece_in(p, pos, rot_y)
	bundle(n, Vector3(-0.7, 0, 0), Vector3(1.5, 1.2, 1.3), 0.05)
	bundle(n, Vector3(-0.6, 1.2, 0.05), Vector3(1.2, 0.8, 1.1), -0.1, Color(0.7, 0.62, 0.5))
	crate(n, Vector3(0.75, 0, 0.1), 1.0, 0.1)
	barrel(n, Vector3(1.4, 0, -0.9))


func crate_stack_w(p: Node3D, pos: Vector3, rot_y := 0.0) -> void:
	var n := piece_in(p, pos, rot_y)
	crate(n, Vector3(-0.55, 0, 0), 1.0)
	crate(n, Vector3(0.55, 0, 0.1), 0.95, 0.08)
	crate(n, Vector3(-0.3, 1.0, 0.05), 0.8, -0.12)
	box(n, Vector3(0.1, 1.9, 0.0), Vector3(2.4, 0.05, 1.5), surf(CANVAS, Color(0.5, 0.48, 0.45)), false, Vector3(0, 0, -0.35))


func rope_coil(p: Node3D, pos: Vector3) -> void:
	var rope: StandardMaterial3D = L.mat("rope", Color("6b5634"), Color.BLACK, 0.0, 0.95)
	for k in 3:
		var tm := TorusMesh.new()
		tm.inner_radius = 0.22 - k * 0.03
		tm.outer_radius = 0.36 - k * 0.03
		var mi := MeshInstance3D.new()
		mi.mesh = tm
		mi.material_override = rope
		mi.position = pos + Vector3(0, 0.06 + k * 0.1, 0)
		p.add_child(mi)


func bollard(p: Node3D, pos: Vector3) -> void:
	cyl(p, pos + Vector3(0, 0.4, 0), 0.22, 0.8, surf(IRON), true, Vector3.ZERO, 10, 0.17)
	cyl(p, pos + Vector3(0, 0.84, 0), 0.27, 0.12, surf(IRON), false, Vector3.ZERO, 10)


## A cast-iron lamp post on a stone foot, lit warm.
func lamp_post(pos: Vector3) -> void:
	var p := piece(pos)
	box(p, Vector3(0, 0.3, 0), Vector3(0.6, 0.6, 0.6), surf(BLOCKS))
	cyl(p, Vector3(0, 2.1, 0), 0.08, 3.2, surf(IRON), true, Vector3.ZERO, 8, 0.06)
	cyl(p, Vector3(0, 0.75, 0), 0.14, 0.3, surf(IRON), false, Vector3.ZERO, 8)
	lantern(p, Vector3(0, 3.95, 0))
	box(p, Vector3(0, 4.25, 0), Vector3(0.36, 0.08, 0.36), surf(IRON), false)


## 08 The bridge remnant: a stone deck at 5 m on two 9 m arches over the inlet, a broken parapet
## with the Hive's glass growing out of the break, stairs up from the quay in the west and down to
## the dry bank in the east.
func bridge() -> void:
	var p := piece(Vector3.ZERO)
	var zc := -21.6
	var dw := 5.0
	var stone := surf(BLOCKS)
	# the inlet under it, walled off from the quay
	box(p, Vector3(17.0, RIVER - 0.5, -25.25), Vector3(20, 1, 13.5), surf(WATER), false)
	box(p, Vector3(17.0, -1.5, -25.0), Vector3(20, 3, 0.2), surf(BLOCKS), false)
	# quay edge along the inlet: a parapet and a wall nobody can climb
	box(p, Vector3(17.0, 0.45, -18.75), Vector3(20.0, 0.9, 0.5), stone)
	box(p, Vector3(17.0, -1.5, -18.95), Vector3(20.0, 3.0, 0.1), stone, false)
	barrier(Vector3(17.0, 2.5, -18.75), Vector3(20.0, 4.0, 0.5))
	# abutments and the middle pier
	for a in [[5.5, 3.0], [17.0, 2.0], [29.0, 4.0]]:
		var x: float = a[0]
		var w: float = a[1]
		box(p, Vector3(x, (DECK + RIVER - 1.0) / 2.0, zc), Vector3(w, DECK - RIVER + 1.0, dw), stone)
		box(p, Vector3(x, 0.3, zc + dw / 2.0 + 0.3), Vector3(w + 0.6, 1.0, 0.6), stone, false)   # cutwater
	# the arch rings: voussoirs around a semicircle, spandrel fill above
	for span in [[7.0, 16.0], [18.0, 27.0]]:
		var cx: float = (span[0] + span[1]) / 2.0
		var r: float = (span[1] - span[0]) / 2.0
		for k in 13:
			var a := PI * k / 12.0
			var at := Vector3(cx + cos(a) * (r + 0.3), 0.2 + sin(a) * (r * 0.75 + 0.3), zc)
			box(p, at, Vector3(0.62, 0.95, dw + 0.15), surf(BLOCKS, Color(0.85, 0.85, 0.88)), false, Vector3(0, 0, a - PI / 2.0))
		for side in [-1.0, 1.0]:
			for k in 6:
				var x0: float = span[0] + (k + 0.5) * (span[1] - span[0]) / 6.0
				var dx := absf(x0 - cx) / r
				var y_arch := 0.2 + sqrt(maxf(0.0, 1.0 - dx * dx)) * (r * 0.75 + 0.6)
				box(p, Vector3(x0, (y_arch + DECK - 1.0) / 2.0 + 0.4, zc + side * (dw / 2.0 - 0.3)), Vector3((span[1] - span[0]) / 6.0 + 0.02, DECK - y_arch - 0.2, 0.6), stone, false)
	# the deck, its parapets, broken over the second span
	box(p, Vector3(17.25, DECK - 0.5, zc), Vector3(24.5, 1.0, dw), stone)
	box(p, Vector3(17.25, DECK - 0.45, zc + dw / 2.0 + 0.05), Vector3(24.6, 0.3, 0.2), surf(BLOCKS, Color(0.8, 0.8, 0.82)), false)
	box(p, Vector3(17.25, DECK + 0.55, zc - dw / 2.0 + 0.3), Vector3(24.5, 1.1, 0.6), stone)
	box(p, Vector3(10.0, DECK + 0.55, zc + dw / 2.0 - 0.3), Vector3(10.0, 1.1, 0.6), stone)
	box(p, Vector3(18.5, DECK + 0.3, zc + dw / 2.0 - 0.3), Vector3(5.0, 0.6, 0.6), stone)
	box(p, Vector3(27.0, DECK + 0.55, zc + dw / 2.0 - 0.3), Vector3(4.0, 1.1, 0.6), stone)
	barrier(Vector3(23.0, DECK + 1.2, zc + dw / 2.0 - 0.3), Vector3(4.0, 2.4, 0.6))
	barrier(Vector3(18.5, DECK + 1.2, zc + dw / 2.0 - 0.3), Vector3(5.0, 2.4, 0.6))
	for r in 5:
		rock(p, Vector3(21.5 + r * 0.7, DECK, zc + dw / 2.0 - 0.6), Vector3(0.7, 0.5, 0.6), stone, r * 1.3, false, r)
		rock(p, Vector3(20.5 + r * 1.2, RIVER - 0.2, zc + dw / 2.0 + 1.0 + r * 0.3), Vector3(1.1, 0.8, 0.9), stone, r * 0.7, false, r + 9)
	# the Hive's glass, grown through the break
	var glass := surf(GLASS)
	cluster(p, Vector3(23.2, DECK + 0.4, zc + dw / 2.0 - 0.4), 2.6, glass, 7, 3, false, 0.6)
	cluster(p, Vector3(24.0, 1.2, zc + dw / 2.0 + 0.1), 2.0, glass, 5, 8, false)
	light(p, Vector3(23.2, DECK + 1.6, zc + dw / 2.0 + 0.6), HIVE, 2.2, 9.0)
	box(p, Vector3(23.5, DECK - 0.6, zc + dw / 2.0 + 0.02), Vector3(3.0, 1.6, 0.05), glow(HIVE, 2.5), false, Vector3(0, 0, 0.5))
	banner(p, Vector3(12.0, DECK - 1.6, zc + dw / 2.0 + 0.1), 2.6, RED_BANNER)
	for x in [8.0, 28.0]:
		lantern(p, Vector3(x, DECK + 1.6, zc - dw / 2.0 + 0.4))
		box(p, Vector3(x, DECK + 1.25, zc - dw / 2.0 + 0.4), Vector3(0.08, 0.6, 0.08), surf(IRON), false)
	# west stairs: up from the quay along the back wall, rising east onto the abutment
	var ws := piece(Vector3(-4.0, 0, zc - 0.6), -PI / 2.0)
	ramp(ws, Vector3.ZERO, 3.4, 8.0, DECK, surf(BLOCKS), surf(BLOCKS, Color(0.8, 0.8, 0.82)))
	box(ws, Vector3(-1.9, DECK / 2.0 + 0.3, -4.0), Vector3(0.4, DECK + 0.6, 8.0), stone, true)
	box(p, Vector3(4.0 - 0.0, DECK - 0.5, zc - 0.6), Vector3(1.0, 1.0, 3.4), stone)
	# east stairs: down from the far abutment to the dry bank, south along the inland track
	var es := piece(Vector3(28.5, 0, -7.5), 0.0)
	ramp(es, Vector3.ZERO, 3.4, 11.5, DECK, surf(BLOCKS), surf(BLOCKS, Color(0.8, 0.8, 0.82)))
	for sx in [-1.0, 1.0]:
		box(es, Vector3(sx * 1.9, DECK / 2.0 + 0.3, -5.75), Vector3(0.4, DECK + 0.6, 11.5), stone, true)
	box(p, Vector3(28.5, DECK / 2.0 - 0.01, -19.05), Vector3(3.4, DECK, 0.1), stone, false)


func dead_tree(p: Node3D, pos: Vector3) -> void:
	var bark: StandardMaterial3D = L.mat("bark", Color("2a241e"), Color.BLACK, 0.0, 1.0)
	cyl(p, pos + Vector3(0, 2.5, 0), 0.4, 5.0, bark, true, Vector3(0, 0, 0.08), 7, 0.22)
	for b in [[Vector3(0.3, 4.0, 0), Vector3(0, 0, -0.9), 3.0], [Vector3(-0.2, 3.4, 0.2), Vector3(0.4, 0, 0.8), 2.6],
			[Vector3(0.1, 4.8, -0.2), Vector3(-0.6, 0, 0.3), 2.2], [Vector3(0.5, 5.2, 0.3), Vector3(0.5, 0, -0.5), 1.6]]:
		var dir := Basis.from_euler(b[1]) * Vector3.UP
		cyl(p, pos + b[0] + dir * float(b[2]) / 2.0, 0.14, b[2], bark, false, b[1], 6, 0.04)


# ------------------------------------------------------------------ light and distance

func _atmosphere() -> void:
	sky(Color("141b26"), Color("4c5563"), Color("333a45"), Vector3(0.45, 0.12, -1.0), Color("9aa0b0"), 0.8, Color("0b0e12"))
	L.sun.light_color = Color("a8b4c8")
	L.sun.light_energy = 0.45
	L.env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	L.env.ambient_light_color = Color("2c3442")
	L.env.ambient_light_energy = 0.8
	L.env.fog_light_color = Color("4a525d")
	L.env.fog_density = 0.009
	L.env.fog_sky_affect = 0.35
	L.env.fog_height = -0.4
	L.env.fog_height_density = 0.12
	L.env.glow_intensity = 0.9
	L.env.glow_bloom = 0.06
	# mist over the river, drifting against the hull
	mist(Vector3(0, RIVER + 0.35, 30.0), Vector2(160, 40), Color(0.6, 0.64, 0.68), 0.55)
	mist(Vector3(0, RIVER + 1.1, 40.0), Vector2(160, 50), Color(0.55, 0.6, 0.65), 0.4)
	mist(Vector3(17.0, RIVER + 0.5, -27.0), Vector2(22, 10), Color(0.6, 0.64, 0.68), 0.5)


## Across the river: the rest of the old bridge, the town on the far bank with its windows lit,
## the hills, and the Sentinel spire on the ridge with the Hive's light in it.
func _backdrop() -> void:
	var far := piece(Vector3.ZERO)
	var stone := surf(BLOCKS, Color(0.7, 0.72, 0.78))
	for k in 5:
		var z := 26.0 + k * 14.0
		box(far, Vector3(52.0, 1.0, z), Vector3(4.0, 8.0, 3.5), stone, false)
		for j in 9:
			var a := PI * j / 8.0
			box(far, Vector3(52.0, 4.6 + sin(a) * 4.5, z + 7.0 + cos(a) * 5.0), Vector3(4.2, 0.9, 1.0), stone, false, Vector3(-a + PI / 2.0, 0, 0))
	box(far, Vector3(52.0, 9.6, 54.0), Vector3(4.6, 1.2, 60.0), stone, false)
	var house: StandardMaterial3D = L.mat("farhouse", Color("161a22"), Color.BLACK, 0.0, 1.0)
	var roofm: StandardMaterial3D = L.mat("farroof", Color("0e1116"), Color.BLACK, 0.0, 1.0)
	for i in 40:
		var x := -90.0 + i * 4.6 + _rng.randf_range(-1, 1)
		var z := 95.0 + _rng.randf_range(-6, 14) + absf(x) * 0.12
		var h := _rng.randf_range(4, 9)
		var w := _rng.randf_range(3.5, 6.0)
		box(far, Vector3(x, h / 2.0 - 1.0, z), Vector3(w, h, 5), house, false)
		prism(far, Vector3(x, h - 1.0 + 1.3, z), Vector3(w + 0.4, 2.6, 5.2), roofm)
		if _rng.randf() < 0.55:
			box(far, Vector3(x + _rng.randf_range(-1, 1), h * 0.55, z - 2.55), Vector3(0.7, 0.8, 0.05), glow(WARM, 3.0), false)
	var hill: StandardMaterial3D = L.mat("hill", Color("0b0e14"), Color.BLACK, 0.0, 1.0)
	for i in 12:
		var a := TAU * i / 12.0
		var r := 150.0 + _rng.randf_range(-10, 30)
		var m := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 45.0
		sm.height = _rng.randf_range(30, 60)
		m.mesh = sm
		m.material_override = hill
		m.position = Vector3(sin(a) * r, -4.0, cos(a) * r)
		m.scale = Vector3(1.6, 1, 1)
		far.add_child(m)
	# the Sentinel spire on the far ridge, north-east, cracked with violet
	var spire := piece_in(far, Vector3(70, 14, -150))
	for k in 7:
		var h := 30.0 + (k % 3) * 14.0 - absf(k - 3) * 6.0
		var w := 4.0 - absf(k - 3) * 0.5
		box(spire, Vector3((k - 3) * 5.0, h / 2.0, absf(k - 3) * 2.0), Vector3(w, h, w), L.mat("spirestone", Color("1a1824"), Color.BLACK, 0.0, 1.0), false)
		prism(spire, Vector3((k - 3) * 5.0, h + w, absf(k - 3) * 2.0), Vector3(w, w * 2.0, w), L.mat("spirestone", Color("1a1824")))
	box(spire, Vector3(0, 40, -2.6), Vector3(1.2, 40, 0.2), glow(HIVE, 4.0), false, Vector3(0, 0, 0.1))
	fin(spire, Vector3(0, 0, -4), 64.0, 6.0, 4.0, Vector3(0, 0, -0.08), glow(Color("8f4dd6"), 2.5), 1, false)
