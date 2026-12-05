## Greendale Supply Depot (the Night Supply Depot sheets): a converted farm freight yard at night.
## Timber barns on stone plinths, wagon bays, supply crates and tarp racks, amber lantern pools
## under a moonlit sky.
##
## The eight kit pieces from the sheet are functions here, on a 1 m grid with 6 m / 3 m wall and
## bay increments:
##   01 stone_plinth  02 timber_bay  03 wagon      04 canvas_rack
##   05 lantern_post  06 crate_stack 07 barn_wall  08 loft_ladder
## Every piece is a Node3D under the level's navigation region: solid parts get box colliders
## (and so shape the navigation mesh), trim is mesh only. Surfaces come from zone_surface.gdshader; the shared helpers are in kit.gd.
##
## Layout (north is -Z): arrival shelter in the south-west corner, the main wagon gate in the
## middle of the south wall, the open loading yard in the centre, the side barn passage along the
## west barn, barns along the north with the rear dispatch door between them, and the hayloft barn
## in the north-east with stairs from the yard.
extends "res://scripts/zones/kit.gd"

# ------------------------------------------------------------------ the kit (01-08)

## 01 Stone plinth: L4.0 x H1.5 x D0.5 by default; base, low wall, foundation.
func stone_plinth(pos: Vector3, rot_y := 0.0, len := 4.0, h := 1.5, d := 0.5) -> Node3D:
	var p := piece(pos, rot_y)
	box(p, Vector3(0, h / 2.0, 0), Vector3(len, h, d), surf(STONE))
	box(p, Vector3(0, h + 0.06, 0), Vector3(len + 0.08, 0.12, d + 0.12), surf(STONE, Color(0.8, 0.8, 0.82)), false)
	return p


## 02 Timber bay: L6.0 x H4.5 x D4.0; an open post-and-beam bay with a slate roof.
func timber_bay(pos: Vector3, rot_y := 0.0, w := 6.0, d := 4.0, h := 4.5) -> Node3D:
	var p := piece(pos, rot_y)
	var wood := surf(WOOD)
	var beam := surf(WOOD, Color(0.85, 0.8, 0.75), true)
	var eave := h - 1.1
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var c := Vector3(sx * (w / 2.0 - 0.2), 0, sz * (d / 2.0 - 0.2))
			box(p, c + Vector3(0, 0.2, 0), Vector3(0.5, 0.4, 0.5), surf(STONE))
			box(p, c + Vector3(0, 0.4 + (eave - 0.4) / 2.0, 0), Vector3(0.26, eave - 0.4, 0.26), wood)
			# knee braces
			box(p, c + Vector3(-sx * 0.45, eave - 0.45, 0), Vector3(0.14, 1.1, 0.14), wood, false, Vector3(0, 0, sx * 0.785))
	for sz in [-1.0, 1.0]:
		box(p, Vector3(0, eave + 0.12, sz * (d / 2.0 - 0.2)), Vector3(w, 0.26, 0.28), beam, false)
	for sx in [-1.0, 1.0]:
		box(p, Vector3(sx * (w / 2.0 - 0.2), eave + 0.12, 0), Vector3(0.28, 0.26, d), beam, false)
	roof(p, Vector3(0, eave + 0.25, 0), w + 0.8, d, 1.1)
	return p


## 03 Wagon: L4.5 x H2.2 x D1.8 with the shaft; freight and cover.
func wagon(pos: Vector3, rot_y := 0.0, load := "sacks") -> Node3D:
	var p := piece(pos, rot_y)
	var wood := surf(WOOD, Color(0.95, 0.85, 0.75), true)
	var iron := surf(IRON)
	# one collider for the whole body and wheels
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(3.1, 1.6, 1.9)
	cs.shape = sh
	cs.position = Vector3(0, 0.8, 0)
	b.add_child(cs)
	p.add_child(b)
	box(p, Vector3(0, 0.95, 0), Vector3(3.0, 0.14, 1.5), wood, false)
	for sz in [-1.0, 1.0]:
		box(p, Vector3(0, 1.28, sz * 0.72), Vector3(3.0, 0.5, 0.07), wood, false)
		for x in [-1.4, -0.45, 0.45, 1.4]:
			box(p, Vector3(x, 1.3, sz * 0.76), Vector3(0.09, 0.62, 0.06), surf(WOOD), false)
	for sx in [-1.0, 1.0]:
		box(p, Vector3(sx * 1.48, 1.28, 0), Vector3(0.07, 0.5, 1.5), wood, false)
	box(p, Vector3(0, 0.78, 0), Vector3(2.8, 0.18, 0.22), surf(WOOD), false)
	for wx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var r := 0.6 if wx > 0 else 0.52
			var c := Vector3(wx * 1.05, r, sz * 0.88)
			cyl(p, c, r, 0.09, iron, false, Vector3(PI / 2.0, 0, 0), 16)
			cyl(p, c, r - 0.06, 0.1, L.mat("hole", Color(0.02, 0.02, 0.02)), false, Vector3(PI / 2.0, 0, 0), 16)
			cyl(p, c, 0.11, 0.2, surf(WOOD), false, Vector3(PI / 2.0, 0, 0), 8)
			for k in 6:
				box(p, c, Vector3(0.05, (r - 0.05) * 2.0, 0.05), surf(WOOD), false, Vector3(0, 0, PI * k / 6.0))
	# shaft
	box(p, Vector3(2.2, 0.55, 0), Vector3(1.6, 0.1, 0.1), surf(WOOD), false, Vector3(0, 0, -0.3))
	box(p, Vector3(2.95, 0.33, 0), Vector3(0.1, 0.1, 0.8), surf(WOOD), false)
	if load == "sacks":
		var canvas := surf(CANVAS)
		for i in 5:
			var s := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.4
			sm.height = 0.55
			s.mesh = sm
			s.material_override = canvas
			s.position = Vector3(-1.0 + i * 0.5, 1.3 + (i % 2) * 0.15, -0.25 + 0.5 * (i % 2))
			s.scale = Vector3(1.2, 1, 0.9)
			p.add_child(s)
		box(p, Vector3(0.2, 1.55, 0), Vector3(1.8, 0.08, 1.4), surf(CANVAS, Color(0.8, 0.75, 0.7)), false, Vector3(0, 0, 0.06))
	elif load == "crates":
		crate(p, Vector3(-0.7, 1.02, 0), 0.9, 0.1)
		crate(p, Vector3(0.4, 1.02, 0.1), 0.8, -0.2)
		box(p, Vector3(1.1, 1.3, -0.2), Vector3(0.6, 0.5, 0.6), surf(HAY), false)
	else:
		box(p, Vector3(0, 1.45, 0), Vector3(2.6, 0.7, 1.3), surf(HAY), false)
	return p


## 04 Canvas rack: L3.5 x H2.4 x D2.0; a tarp on poles over stacked supplies.
func canvas_rack(pos: Vector3, rot_y := 0.0, w := 3.5, d := 2.0, h := 2.4) -> Node3D:
	var p := piece(pos, rot_y)
	var wood := surf(WOOD)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			box(p, Vector3(sx * w / 2.0, (h + (0.3 if sz < 0 else 0.0)) / 2.0, sz * d / 2.0), Vector3(0.12, h + (0.3 if sz < 0 else 0.0), 0.12), wood)
		box(p, Vector3(sx * w / 2.0, h, 0), Vector3(0.1, 0.1, d), wood, false, Vector3(-0.15, 0, 0))
	box(p, Vector3(0, h + 0.3, -d / 2.0), Vector3(w, 0.1, 0.1), wood, false)
	box(p, Vector3(0, h, d / 2.0), Vector3(w, 0.1, 0.1), wood, false)
	var canvas := surf(CANVAS)
	# a sagging tarp in three strips, and a torn flap down the front
	for i in 3:
		var u := (i - 1.0) / 1.5
		box(p, Vector3(0, h + 0.18 - (0.12 if i == 1 else 0.0), u * d / 2.5), Vector3(w + 0.3, 0.04, d / 2.6), canvas, false, Vector3(-0.15, 0, 0))
	for k in 4:
		box(p, Vector3(-w / 2.0 + 0.4 + k * (w - 0.8) / 3.0, h - 0.25, d / 2.0 + 0.05), Vector3(0.7, 0.55 - 0.1 * (k % 2), 0.03), canvas, false, Vector3(0.05, 0, 0.04 * (k - 1.5)))
	crate(p, Vector3(-0.9, 0, -0.2), 0.9, 0.05)
	crate(p, Vector3(-0.9, 0.9, -0.2), 0.7, 0.3)
	barrel(p, Vector3(0.4, 0, -0.3))
	barrel(p, Vector3(1.15, 0, 0.1))
	return p


## 05 Lantern post: H3.5, arm 1.2; light and navigation.
func lantern_post(pos: Vector3, rot_y := 0.0) -> Node3D:
	var p := piece(pos, rot_y)
	var wood := surf(WOOD)
	box(p, Vector3(0, 0.25, 0), Vector3(0.55, 0.5, 0.55), surf(STONE))
	box(p, Vector3(0, 0.5 + 1.5, 0), Vector3(0.2, 3.0, 0.2), wood)
	box(p, Vector3(0.55, 3.35, 0), Vector3(1.3, 0.14, 0.14), wood, false)
	box(p, Vector3(0.32, 3.0, 0), Vector3(0.1, 0.8, 0.1), wood, false, Vector3(0, 0, 0.785))
	box(p, Vector3(1.1, 3.15, 0), Vector3(0.03, 0.3, 0.03), surf(IRON), false)
	lantern(p, Vector3(1.1, 2.75, 0))
	return p


## 06 Crate stack: L2.5 x H1.8 x D1.5; supply and cover.
func crate_stack(pos: Vector3, rot_y := 0.0, tall := true) -> Node3D:
	var p := piece(pos, rot_y)
	crate(p, Vector3(-0.55, 0, 0), 1.0, 0.0)
	crate(p, Vector3(0.55, 0, 0.1), 0.95, 0.08)
	if tall:
		crate(p, Vector3(-0.3, 1.0, 0.05), 0.8, -0.12)
	barrel(p, Vector3(1.0, 0, -0.85))
	var s := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.3
	sm.height = 0.45
	s.mesh = sm
	s.material_override = surf(CANVAS)
	s.position = Vector3(-1.2, 0.22, 0.55)
	p.add_child(s)
	return p


## 07 Barn wall: L6.0 x H4.5 x D0.3; a fieldstone plinth under timber boards, framed and braced.
func barn_wall(pos: Vector3, rot_y := 0.0, len := 6.0, h := 4.5, solid := true, window := false, plinth := 1.2) -> Node3D:
	var p := piece(pos, rot_y)
	if solid:
		var b := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(len, h, 0.45)
		cs.shape = sh
		cs.position = Vector3(0, h / 2.0, 0)
		b.add_child(cs)
		p.add_child(b)
	box(p, Vector3(0, plinth / 2.0, 0), Vector3(len, plinth, 0.45), surf(STONE), false)
	box(p, Vector3(0, plinth + 0.05, 0), Vector3(len, 0.1, 0.5), surf(STONE, Color(0.8, 0.8, 0.82)), false)
	box(p, Vector3(0, plinth + (h - plinth) / 2.0, 0), Vector3(len, h - plinth, 0.3), surf(WOOD), false)
	var frame := surf(WOOD, Color(0.7, 0.62, 0.55), true)
	box(p, Vector3(0, h - 0.12, 0.17), Vector3(len, 0.24, 0.08), frame, false)
	box(p, Vector3(0, plinth + 0.2, 0.17), Vector3(len, 0.2, 0.08), frame, false)
	var bays := maxi(1, int(round(len / 3.0)))
	for i in bays + 1:
		var x := -len / 2.0 + len * i / bays
		box(p, Vector3(clampf(x, -len / 2.0 + 0.1, len / 2.0 - 0.1), plinth + (h - plinth) / 2.0, 0.17), Vector3(0.2, h - plinth, 0.08), frame, false)
	var span := len / bays
	var hh := h - plinth - 0.4
	for i in bays:
		var x := -len / 2.0 + span * (i + 0.5)
		if window and i == bays / 2:
			box(p, Vector3(x, plinth + hh * 0.55, 0.12), Vector3(1.0, 1.0, 0.1), glow(AMBER, 1.4), false)
			box(p, Vector3(x, plinth + hh * 0.55, 0.19), Vector3(0.08, 1.0, 0.06), frame, false)
			box(p, Vector3(x, plinth + hh * 0.55, 0.19), Vector3(1.0, 0.08, 0.06), frame, false)
			box(p, Vector3(x, plinth + hh * 0.55, 0.17), Vector3(1.25, 1.25, 0.05), frame, false)
			continue
		var a := atan2(hh, span) * (1.0 if i % 2 == 0 else -1.0)
		box(p, Vector3(x, plinth + 0.3 + hh / 2.0, 0.17), Vector3(sqrt(span * span + hh * hh) * 0.92, 0.16, 0.07), frame, false, Vector3(0, 0, a))
	return p


## 08 Loft ladder: L0.8 x H3.5 x D0.2; hayloft access (dressing; the stairs carry the route).
func loft_ladder(pos: Vector3, rot_y := 0.0, h := 3.5, lean := 0.2) -> Node3D:
	var p := piece(pos, rot_y)
	var wood := surf(WOOD)
	var n := Node3D.new()
	n.rotation.x = -lean
	p.add_child(n)
	for sx in [-1.0, 1.0]:
		box(n, Vector3(sx * 0.35, h / 2.0, 0), Vector3(0.08, h, 0.1), wood, false)
	var k := 0.3
	while k < h - 0.1:
		box(n, Vector3(0, k, 0), Vector3(0.7, 0.05, 0.06), wood, false)
		k += 0.32
	return p


# ------------------------------------------------------------------ buildings from the kit

## A closed barn: barn walls on all four sides, a slate roof and timber gables. `w` runs along
## the ridge (local X), `d` across it. One collider for the whole body.
func barn(c: Vector3, w: float, d: float, h: float, rot_y := 0.0, front_door := true, stone := false) -> Node3D:
	var p := piece(c, rot_y)
	box(p, Vector3(0, h / 2.0, 0), Vector3(w, h, d), surf(WOOD), true)
	for side in [[Vector3(0, 0, d / 2.0), 0.0, w], [Vector3(0, 0, -d / 2.0), PI, w], [Vector3(w / 2.0, 0, 0), PI / 2.0, d], [Vector3(-w / 2.0, 0, 0), -PI / 2.0, d]]:
		barn_wall(c + Vector3(side[0]).rotated(Vector3.UP, rot_y), rot_y + float(side[1]), float(side[2]) + 0.02, h, false,
			_rng.randf() < 0.5, h - 0.4 if stone else 1.2)
	roof(p, Vector3(0, h, 0), w + 0.8, d, minf(d * 0.32, 3.2), true)
	if front_door:
		door(p, Vector3(0, 1.6, d / 2.0 + 0.3), 3.0, 3.2, false)
		lantern(p, Vector3(2.1, 3.6, d / 2.0 + 0.45))
	return p


# ------------------------------------------------------------------ the zone

func build(level: Node3D) -> void:
	L = level
	_rng.seed = 7
	var W := 30.0     # half width (x)
	var D := 32.0     # half depth (z); north is -Z
	# the yard floor and the outer fieldstone wall
	box(piece(Vector3.ZERO), Vector3(0, -0.5, 0), Vector3(W * 2 + 8, 1, D * 2 + 8), surf(GROUND))
	for seg in [[Vector3(0, 0, -D), W * 2 + 1, 0.0], [Vector3(-W, 0, 0), D * 2, PI / 2.0], [Vector3(W, 0, 0), D * 2, PI / 2.0],
			[Vector3(-(W + 4.0) / 2.0 - 0.0, 0, D), W - 4.0, 0.0], [Vector3((W + 4.0) / 2.0, 0, D), W - 4.0, 0.0]]:
		stone_plinth(seg[0], seg[2], seg[1], 3.2, 1.0)

	# 1 — the main wagon gate, middle of the south wall (closed behind the player)
	var gate := piece(Vector3(0, 0, D))
	for sx in [-1.0, 1.0]:
		box(gate, Vector3(sx * 4.6, 2.4, 0), Vector3(1.4, 4.8, 1.4), surf(STONE))
		box(gate, Vector3(sx * 4.6, 4.9, 0), Vector3(1.6, 0.2, 1.6), surf(STONE, Color(0.8, 0.8, 0.82)), false)
		lantern(gate, Vector3(sx * 4.6, 4.0, -0.95))
		box(gate, Vector3(sx * 4.6, 4.3, -0.8), Vector3(0.08, 0.08, 0.4), surf(IRON), false)
		door(gate, Vector3(sx * 1.95, 1.9, -0.1), 3.9, 3.8)
	box(gate, Vector3(0, 5.3, 0), Vector3(10.8, 0.4, 0.5), surf(WOOD, Color(0.8, 0.75, 0.7), true), false)
	roof(gate, Vector3(0, 5.5, 0), 11.4, 1.6, 0.6)
	banner(gate, Vector3(-4.6, 2.6, -0.73), 2.2)

	# arrival: a sheltered timber bay in the south-west corner, low walls toward the yard
	timber_bay(Vector3(-24.5, 0, 27.0), 0.0, 9.0, 8.0, 4.6)
	stone_plinth(Vector3(-25.0, 0, 22.6), 0.0, 6.0, 1.1, 0.5)
	stone_plinth(Vector3(-19.6, 0, 27.4), PI / 2.0, 4.0, 1.1, 0.5)
	crate_stack(Vector3(-27.6, 0, 29.6), PI / 2.0)
	barrel(piece(Vector3.ZERO), Vector3(-21.2, 0, 30.4))
	barrel(piece(Vector3.ZERO), Vector3(-22.0, 0, 30.6))
	L.player_start = Vector3(-23.5, 1.0, 27.5)

	# 3 — the side barn passage: a lean-to along the west barn, behind low walls
	barn(Vector3(-25.0, 0, 2.0), 30.0, 10.0, 5.0, PI / 2.0, false)
	var lean := piece(Vector3(-18.0, 0, 2.0))
	for z in [-12.0, -6.0, 0.0, 6.0, 12.0]:
		box(lean, Vector3(1.6, 0.2, z), Vector3(0.45, 0.4, 0.45), surf(STONE))
		box(lean, Vector3(1.6, 1.9, z), Vector3(0.24, 3.0, 0.24), surf(WOOD))
	box(lean, Vector3(1.6, 3.45, 0), Vector3(0.26, 0.24, 25.0), surf(WOOD, Color(0.85, 0.8, 0.75), true), false)
	box(lean, Vector3(-0.1, 4.0, 0), Vector3(4.4, 0.14, 26.0), surf(SLATE), false, Vector3(0, 0, -0.3))
	for z in [-9.0, 3.0]:
		box(lean, Vector3(1.6, 0.55, z), Vector3(0.45, 1.1, 5.4), surf(STONE))
	box(lean, Vector3(1.6, 0.55, 11.0), Vector3(0.45, 1.1, 2.4), surf(STONE))
	lantern(lean, Vector3(0.2, 3.0, -4.5))
	lantern(lean, Vector3(0.2, 3.0, 8.5))
	for z in [-11.0, -2.5, 6.0, 13.5]:
		barrel(lean, Vector3(-1.4, 0, z))
	crate_stack(Vector3(-18.6, 0, -3.5), PI / 2.0, false)
	hay_bale(lean, Vector3(-1.2, 0, 10.0), 0.3)

	# barns along the north, with the rear dispatch door between them
	barn(Vector3(-20.0, 0, -25.0), 16.0, 12.0, 5.5, 0.0, true)
	barn(Vector3(-5.0, 0, -26.5), 9.0, 9.0, 5.0, 0.0, true)
	stone_plinth(Vector3(-10.0, 0, -31.0), 0.0, 3.0, 3.2, 1.0)
	crate_stack(Vector3(-10.0, 0, -29.6), 0.0)
	# 5 — the rear dispatch door: a stone dispatch house with great timber doors
	var disp := barn(Vector3(7.0, 0, -27.5), 10.0, 8.0, 6.2, 0.0, false, true)
	door(disp, Vector3(0, 2.0, 4.3), 4.2, 4.0)
	box(disp, Vector3(0, 4.2, 4.3), Vector3(4.8, 0.3, 0.4), surf(WOOD, Color(0.8, 0.75, 0.7), true), false)
	for sx in [-1.0, 1.0]:
		box(disp, Vector3(sx * 2.4, 2.1, 4.3), Vector3(0.5, 4.2, 0.5), surf(STONE, Color(0.85, 0.85, 0.85)))
		lantern(disp, Vector3(sx * 3.1, 3.4, 4.6))
	banner(disp, Vector3(0, 5.3, 4.12), 1.4)
	canvas_rack(Vector3(16.0, 0, -28.5), 0.0)
	crate_stack(Vector3(16.5, 0, -25.0), 0.2)

	# 4 — the hayloft barn: a closed ground floor, an open loft at 3.6 m facing the yard
	var LOFT := 3.6
	var hl := piece(Vector3(23.0, 0, -13.0))
	var bw := 14.0
	var bd := 18.0
	box(hl, Vector3(0, LOFT / 2.0, 0), Vector3(bw, LOFT, bd), surf(WOOD), true)
	barn_wall(Vector3(16.0, 0, -13.0), -PI / 2.0, bd, LOFT, false, true, 1.6)
	barn_wall(Vector3(23.0, 0, -4.0), 0.0, bw, LOFT, false, false, 1.6)
	box(hl, Vector3(0, LOFT + 0.05, 0), Vector3(bw + 0.1, 0.1, bd + 0.1), surf(WOOD, Color(0.9, 0.85, 0.8), true), false)
	# loft walls on three sides, a gap in the south wall for the stairs
	box(hl, Vector3(bw / 2.0 - 0.15, LOFT + 1.6, 0), Vector3(0.3, 3.2, bd), surf(WOOD))
	box(hl, Vector3(0, LOFT + 1.6, -bd / 2.0 + 0.15), Vector3(bw, 3.2, 0.3), surf(WOOD))
	box(hl, Vector3(-2.75, LOFT + 1.6, bd / 2.0 - 0.15), Vector3(8.5, 3.2, 0.3), surf(WOOD))
	box(hl, Vector3(4.5, LOFT + 2.8, bd / 2.0 - 0.15), Vector3(5.0, 0.8, 0.3), surf(WOOD), false)
	# the open front: posts, a railing, and a balcony out over the yard
	for z in [-9.0, -4.5, 0.0, 4.5, 9.0]:
		box(hl, Vector3(-bw / 2.0 - 1.4, LOFT / 2.0, z * 0.95), Vector3(0.26, LOFT, 0.26), surf(WOOD))
		box(hl, Vector3(-bw / 2.0, LOFT + 1.6, z * 0.98), Vector3(0.26, 3.2, 0.26), surf(WOOD))
	box(hl, Vector3(-bw / 2.0 - 0.75, LOFT - 0.1, 0), Vector3(1.6, 0.2, bd), surf(WOOD, Color(0.9, 0.85, 0.8), true))
	box(hl, Vector3(-bw / 2.0 - 1.45, LOFT + 0.55, 0), Vector3(0.1, 0.9, bd - 0.2), surf(WOOD), true)
	box(hl, Vector3(-bw / 2.0 - 1.45, LOFT + 1.0, 0), Vector3(0.14, 0.12, bd), surf(WOOD, Color(0.85, 0.8, 0.75), true), false)
	for z in range(-8, 9, 2):
		box(hl, Vector3(-bw / 2.0 - 1.45, LOFT + 0.5, z), Vector3(0.08, 0.9, 0.08), surf(WOOD), false)
	var rr := Node3D.new()     # the roof's ridge runs north-south, over the balcony too
	rr.rotation.y = PI / 2.0
	hl.add_child(rr)
	roof(rr, Vector3(0, LOFT + 3.2, -0.75), bd + 0.8, bw + 1.5, 2.6, true)
	# hay on the loft, and a lantern in its rafters
	for at in [Vector3(-3.0, LOFT, -6.0), Vector3(-2.0, LOFT, -6.6), Vector3(-3.5, LOFT, 3.0), Vector3(1.5, LOFT, -2.0),
			Vector3(3.5, LOFT, 6.0), Vector3(2.0, LOFT, 6.7)]:
		hay_bale(hl, at, _rng.randf_range(-0.3, 0.3))
	box(hl, Vector3(-2.5, LOFT + 0.9, 3.0), Vector3(1.1, 0.6, 0.6), surf(HAY), true, Vector3(0, 0.4, 0))
	lantern(hl, Vector3(-1.0, LOFT + 2.6, 0.0))
	# under the balcony: hay and a ladder up the front
	for at in [Vector3(15.0, 0, -18.0), Vector3(15.0, 0, -8.5)]:
		hay_bale(piece(Vector3.ZERO), at, 1.4)
	loft_ladder(Vector3(14.0, 0, -11.5), -PI / 2.0, 3.9, 0.22)
	# stairs from the yard: a stone plinth and treads up along the barn's south side
	var st := piece(Vector3(27.5, 0, 7.0))
	ramp(st, Vector3.ZERO, 4.0, 11.0, LOFT, surf(STONE))
	box(st, Vector3(-2.15, LOFT / 2.0 + 0.6, -5.5), Vector3(0.1, 0.9, 11.0), surf(WOOD), false, Vector3(atan2(LOFT, 11.0), 0, 0))
	box(st, Vector3(-2.15, 0.6, -0.3), Vector3(0.2, 1.2, 0.2), surf(WOOD))

	# east side: tarp racks along the wall
	canvas_rack(Vector3(27.2, 0, 13.0), -PI / 2.0)
	canvas_rack(Vector3(27.2, 0, 20.0), -PI / 2.0)
	crate_stack(Vector3(27.6, 0, 24.0), -PI / 2.0)
	timber_bay(Vector3(24.0, 0, 28.6), 0.0, 6.0, 4.0, 4.0)
	wagon(Vector3(23.0, 0, 28.4), 0.0, "hay")

	# 2 — the central loading yard: open ground with cover islands
	crate_stack(Vector3(-8.0, 0, 11.0), 0.25)
	crate_stack(Vector3(5.0, 0, 4.0), -0.4)
	crate_stack(Vector3(-9.5, 0, -7.0), 0.1)
	crate_stack(Vector3(11.5, 0, -6.5), 0.6)
	crate_stack(Vector3(2.0, 0, 21.0), 0.0, false)
	crate_stack(Vector3(-3.5, 0, -2.0), 1.2, false)
	wagon(Vector3(-1.0, 0, -15.5), 0.35, "sacks")
	wagon(Vector3(11.5, 0, 13.5), -1.25, "crates")
	wagon(Vector3(-13.0, 0, 20.5), 1.4, "sacks")
	canvas_rack(Vector3(-6.0, 0, 26.5), 0.0)
	canvas_rack(Vector3(9.0, 0, 26.8), 0.0)
	hay_bale(piece(Vector3.ZERO), Vector3(7.5, 0, -12.5), 0.4)
	hay_bale(piece(Vector3.ZERO), Vector3(-12.5, 0, 4.0), 1.2)
	for p in [[Vector3(-11.5, 0, 1.0), 0.0], [Vector3(-2.5, 0, 15.0), PI], [Vector3(8.5, 0, -1.5), 0.0], [Vector3(18.5, 0, 5.0), PI],
			[Vector3(1.0, 0, -20.5), 0.0], [Vector3(-12.5, 0, 25.0), 0.0], [Vector3(15.5, 0, 24.0), PI], [Vector3(-14.5, 0, -16.5), 0.0]]:
		lantern_post(p[0], p[1])

	# the Hive comes up through fractures in the yard's edges (placement is the game's, not the sheet's)
	L.spawns.assign([Vector3(-24.0, 0, -15.0), Vector3(3.5, 0, -20.5), Vector3(22.0, 0, 9.0), Vector3(-6.0, 0, 18.0), Vector3(11.0, 0, -19.5)])
	_backdrop()
	L.set_meta("lights", lights)


## Beyond the walls: dark hills, a treeline, the moon, and a fracture spire on the far ridge.
func _backdrop() -> void:
	var far := Node3D.new()
	L.add_child(far)
	var hill: StandardMaterial3D = L.mat("hill", Color("0b0e16"), Color.BLACK, 0.0, 1.0)
	var tree: StandardMaterial3D = L.mat("tree", Color("0a120f"), Color.BLACK, 0.0, 1.0)
	for i in 14:
		var a := TAU * i / 14.0
		var r := 120.0 + _rng.randf_range(-15, 25)
		var h := _rng.randf_range(10, 28)
		var m := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 40.0
		sm.height = h * 2.0
		m.mesh = sm
		m.material_override = hill
		m.position = Vector3(sin(a) * r, -2.0, cos(a) * r)
		m.scale = Vector3(1.6, 1, 1)
		m.rotation.y = a
		far.add_child(m)
	for i in 90:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(40, 70)
		var h := _rng.randf_range(6, 13)
		var m := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0
		cm.bottom_radius = h * 0.28
		cm.height = h
		cm.radial_segments = 6
		cm.rings = 1
		m.mesh = cm
		m.material_override = tree
		m.position = Vector3(sin(a) * r, h / 2.0 - 0.5, cos(a) * r)
		far.add_child(m)
	var moon := MeshInstance3D.new()
	var mm := SphereMesh.new()
	mm.radius = 9.0
	mm.height = 18.0
	moon.mesh = mm
	moon.material_override = L.mat("moon", Color("dfe6ff"), Color("dfe6ff"), 2.2, 1.0, 0.0)
	moon.position = Vector3(70, 75, -190)
	far.add_child(moon)
	var spire := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(5, 30, 5)
	spire.mesh = pm
	spire.material_override = L.mat("spire", Color("8f4dd6"), Color("b36cff"), 3.5, 0.2)
	spire.position = Vector3(-35, 22, -125)
	far.add_child(spire)
	for k in 4:
		var s := spire.duplicate() as MeshInstance3D
		s.scale = Vector3(0.4, 0.5, 0.4)
		s.position = Vector3(-35 + (k - 1.5) * 6.0, 12, -123 + k)
		s.rotation.z = (k - 1.5) * 0.25
		far.add_child(s)
