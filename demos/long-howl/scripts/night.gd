# Long Howl: one night in a fracturing district of the Sentinel Verse.
#
# People are hiding in their homes. Mia raises hard-light gates (click), howls the
# hidden out of the houses near her (Space) and cuts the Hive down with her Beacon
# lance (right click or F). Anyone the Hive catches rises as Hive. At dawn, everyone
# who made it through a gate is saved.
#
# The crowds (people and Hive) are Current Native's CrowdSim; the Apex thinks with a
# Current Kit behaviour tree; the best night is kept with Current Kit's SaveFile.
extends Node2D

const W := 80
const H := 45
const T := 16.0
const NIGHT_SECONDS := 150.0
const MAX_GATES := 3
const MAX_HIVE := 2600
const HOWL_RADIUS := 150.0
const HOWL_COOLDOWN := 4.5
const LANCE_LENGTH := 380.0
const LANCE_COOLDOWN := 0.3
const GATE_COOLDOWN := 2.0
const GATE_HP := 520.0
const MIA_SPEED := 175.0
const MIA_HP := 180.0
const APEX_AT := 55.0

const C_STREET := Color("#0b1017")
const C_BLOCK := Color("#151d28")
const C_DARK_HOUSE := Color("#10161f")
const C_LIGHT := Color("#ffcf6e")
const C_HIVE := Color("#b36cff")
const C_SENTINEL := Color("#4da3ff")
const C_GLOW := Color("#9fd4ff")

## The seed for the next night; 0 picks one at random.
static var next_seed := 0

@onready var crowd: CrowdSim = $Crowd
@onready var mia: Node2D = $Mia
@onready var apex: Apex = $Apex

var night_seed := 0
var rng := RandomNumberGenerator.new()
var blocked := PackedByteArray()
var houses: Array[Dictionary] = []
var gates: Array[Dictionary] = []
var fractures: Array[Dictionary] = []
var k_civ := -1
var k_grunt := -1
var k_runner := -1

var t := 0.0
var over := false
var result := {}
var saved := 0
var lost := 0
var kills := 0
var released := 0
var apex_down := false
var mia_hp := MIA_HP
var howl_cd := 0.0
var lance_cd := 0.0
var aim := Vector2.RIGHT
var gate_cd := 0.0
var gate_serial := 0
var standing_gates: int:  # for playtest checks
	get: return gates.size()
var goal_cell := -1
var goal_cd := 0.0
var next_fracture := 22.0
var rings: Array[Dictionary] = []
var beams: Array[Dictionary] = []
var records := SaveFile.new("user://long_howl.json", 1)
var record := {}


func _ready() -> void:
	night_seed = next_seed if next_seed > 0 else randi_range(1, 99999)
	next_seed = 0
	rng.seed = night_seed
	records.defaults = func() -> Dictionary: return {"best_saved": 0, "best_seed": 0, "nights": 0}
	record = records.load()
	_build_city()
	_setup_crowd()
	mia.position = _cell_center(Vector2i(W / 2, H / 2))
	for i in 3:
		_open_fracture()
	apex.night = self


# ---------------------------------------------------------------- the city

func _build_city() -> void:
	blocked.resize(W * H)
	blocked.fill(0)
	var bx := 2
	while bx < W:
		var by := 4  # rows 0-3 stay open street under the HUD
		while by < H:
			var r := Rect2i(bx, by, mini(8, W - bx), mini(7, H - by))
			var centre := r.has_point(Vector2i(W / 2, H / 2))
			if r.size.x >= 3 and r.size.y >= 3 and not centre and rng.randf() > 0.1:
				_split_block(r)
			by += 9
		bx += 10
	for h in houses:
		h.door = _find_door(h.rect)


func _split_block(r: Rect2i) -> void:
	if r.size.x >= 7 and rng.randf() < 0.6:
		var left := rng.randi_range(3, r.size.x - 4)
		_add_building(Rect2i(r.position, Vector2i(left, r.size.y)))
		_add_building(Rect2i(r.position + Vector2i(left + 1, 0), Vector2i(r.size.x - left - 1, r.size.y)))
	else:
		_add_building(r)


func _add_building(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			blocked[y * W + x] = 1
	if rng.randf() < 0.78:
		var area := r.get_area()
		houses.append({
			"rect": r, "people": rng.randi_range(area / 3, area * 2 / 3) + 6,
			"hp": 60.0 + area * 2.0, "max_hp": 60.0 + area * 2.0, "broken": false,
			"door": Vector2i.ZERO, "handle": 1000 + houses.size(),
		})


func _find_door(r: Rect2i) -> Vector2i:
	var options: Array[Vector2i] = []
	for x in range(r.position.x, r.end.x):
		options.append(Vector2i(x, r.end.y))
		options.append(Vector2i(x, r.position.y - 1))
	for y in range(r.position.y, r.end.y):
		options.append(Vector2i(r.position.x - 1, y))
		options.append(Vector2i(r.end.x, y))
	var open := options.filter(func(c: Vector2i) -> bool: return _open(c))
	return open[rng.randi_range(0, open.size() - 1)] if not open.is_empty() else r.position


func _open(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < W and c.y < H and blocked[c.y * W + c.x] == 0


func _cell_of(p: Vector2) -> Vector2i:
	return Vector2i(int(p.x / T), int(p.y / T))


func _cell_center(c: Vector2i) -> Vector2:
	return Vector2((c.x + 0.5) * T, (c.y + 0.5) * T)


func _house_rect(h: Dictionary) -> Rect2:
	var r: Rect2i = h.rect
	return Rect2(Vector2(r.position) * T, Vector2(r.size) * T)


# ---------------------------------------------------------------- the crowds

func _setup_crowd() -> void:
	crowd.configure(W, H, T, night_seed)
	crowd.set_terrain(blocked)
	k_civ = crowd.add_kind({"name": "people", "civilian": true, "speed": 2.7, "radius": 0.28,
		"flee_radius": 3.5, "flee_speed": 1.45, "color": C_LIGHT})
	k_grunt = crowd.add_kind({"name": "hive", "speed": 2.1, "radius": 0.33, "hunt_civilians": 7.0,
		"civ_seek": 5.0, "struct_seek": 2.5, "aggro_melee": 5.0, "color": C_HIVE})
	k_runner = crowd.add_kind({"name": "runner", "speed": 3.3, "radius": 0.27, "hunt_civilians": 11.0,
		"civ_seek": 7.0, "struct_seek": 1.5, "aggro_melee": 4.0, "color": Color("#e48cff")})
	_retarget()


## Where the Hive is heading: the gates if any stand, otherwise Mia herself.
func _retarget() -> void:
	var cells := PackedInt32Array()
	var rect := Rect2()
	if gates.is_empty():
		var c := _cell_of(mia.position)
		cells.append(c.y * W + c.x)
		goal_cell = cells[0]
		rect = Rect2(mia.position, Vector2.ZERO)
	else:
		for g in gates:
			cells.append(g.cell.y * W + g.cell.x)
		rect = _gate_rect(gates[0])
		goal_cell = -1
	crowd.set_goal(cells, rect)
	var shelters := PackedInt32Array()
	for g in gates:
		shelters.append(g.cell.y * W + g.cell.x)
	crowd.set_shelters(shelters)
	crowd.rebuild_field()


func _gate_rect(g: Dictionary) -> Rect2:
	return Rect2(Vector2(g.cell) * T, Vector2(T, T)).grow(2.0)


func _push_targets() -> void:
	var handles := PackedInt64Array()
	var kinds := PackedByteArray()
	var rects := PackedFloat32Array()
	var radii := PackedFloat32Array()
	if mia_hp > 0:
		handles.append(1)
		kinds.append(0)
		rects.append_array([mia.position.x, mia.position.y, 0.0, 0.0])
		radii.append(9.0)
	for h in houses:
		if h.broken or h.people <= 0:
			continue
		var r := _house_rect(h)
		handles.append(h.handle)
		kinds.append(2)
		rects.append_array([r.position.x, r.position.y, r.size.x, r.size.y])
		radii.append(0.0)
	for g in gates:
		var r := _gate_rect(g)
		handles.append(g.handle)
		kinds.append(2)
		rects.append_array([r.position.x, r.position.y, r.size.x, r.size.y])
		radii.append(4.0)
	crowd.set_targets(handles, kinds, rects, radii)


func _open_fracture() -> void:
	for attempt in 200:
		var c := Vector2i(rng.randi_range(1, W - 2), rng.randi_range(5, H - 3))  # clear of the HUD
		var p := _cell_center(c)
		if _open(c) and p.distance_to(mia.position) > 320.0:
			fractures.append({"pos": p, "next": rng.randf_range(0.5, 2.5), "born": t})
			rings.append({"pos": p, "t0": t, "r": 60.0, "color": C_HIVE})
			return


func _update_fractures(delta: float) -> void:
	if t >= next_fracture and fractures.size() < 7:
		_open_fracture()
		next_fracture += 22.0
	var every := 3.8 - minf(t / 60.0, 1.5)
	for f in fractures:
		f.next -= delta
		if f.next > 0:
			continue
		f.next = every
		var n := 2 + int(t / 18.0)
		for i in n:
			if crowd.count() >= MAX_HIVE:
				return
			var p: Vector2 = f.pos + Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6))
			if t > 30.0 and rng.randf() < 0.3:
				crowd.spawn(k_runner, p, 12.0, 4.0, 0.6, false)
			else:
				crowd.spawn(k_grunt, p, 26.0 + t * 0.08, 6.0, 0.9, false)


# ---------------------------------------------------------------- Mia

func _update_mia(delta: float) -> void:
	var dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var step := dir * MIA_SPEED * delta
	var p := mia.position
	if _open(_cell_of(p + Vector2(step.x, 0))):
		p.x += step.x
	if _open(_cell_of(p + Vector2(0, step.y))):
		p.y += step.y
	mia.position = p.clamp(Vector2(4, 4), Vector2(W * T - 4, H * T - 4))
	mia_hp = minf(MIA_HP, mia_hp + 5.0 * delta)
	if Input.is_action_just_pressed("howl"):
		howl()
	if Input.is_action_pressed("lance"):
		lance(get_global_mouse_position())
	if Input.is_action_just_pressed("gate"):
		raise_gate(get_global_mouse_position())


## Howls the hidden out of every house near Mia. Returns how many came out.
func howl() -> int:
	if howl_cd > 0.0 or over:
		return 0
	howl_cd = HOWL_COOLDOWN
	var n := 0
	for h in houses:
		if h.broken or h.people <= 0:
			continue
		var door := _cell_center(h.door)
		if door.distance_to(mia.position) > HOWL_RADIUS:
			continue
		for i in h.people:
			crowd.spawn(k_civ, door + Vector2(rng.randf_range(-5, 5), rng.randf_range(-5, 5)), 10.0, 0.0, 1.0, false)
		n += h.people
		h.people = 0
	released += n
	crowd.push_radius(mia.position, HOWL_RADIUS * 0.6, 26.0)
	crowd.slow_radius(mia.position, HOWL_RADIUS, 2.0)
	rings.append({"pos": mia.position, "t0": t, "r": HOWL_RADIUS, "color": C_GLOW})
	return n


## Fires the Beacon lance toward a point. Returns how many Hive it hit.
func lance(at: Vector2) -> int:
	if lance_cd > 0.0 or over:
		return 0
	lance_cd = LANCE_COOLDOWN
	if at.distance_to(mia.position) > 1.0:
		aim = (at - mia.position).normalized()
	var end := mia.position + aim * LANCE_LENGTH
	var hits: Dictionary = crowd.query_segment(mia.position, end, 5.0, 14)
	for id in hits.ids:
		crowd.damage(id, 34.0)
	if apex.alive and Geometry2D.get_closest_point_to_segment(apex.position, mia.position, end).distance_to(apex.position) < 26.0:  # point-blank counts
		apex.hurt(40.0)
	beams.append({"from": mia.position, "to": end, "t0": t})
	return hits.ids.size()


## Auto-aim (a gamepad assist, and what playtests use): lance the Apex if it is in
## reach, otherwise the nearest Hive body. Returns how many Hive it hit.
func lance_nearest() -> int:
	if apex.alive and apex.position.distance_to(mia.position) < LANCE_LENGTH:
		return lance(apex.position)
	var id: int = crowd.nearest(mia.position, LANCE_LENGTH)
	return lance(crowd.get_agent_position(id)) if id >= 0 else 0


## Raises a hard-light gate on an open street cell. The oldest fades if three stand.
func raise_gate(at: Vector2) -> bool:
	var c := _cell_of(at)
	if gate_cd > 0.0 or over or not _open(c):
		return false
	for g in gates:
		if g.cell == c:
			return false
	gate_cd = GATE_COOLDOWN
	if gates.size() >= MAX_GATES:
		gates.pop_front()
	gate_serial += 1
	gates.append({"cell": c, "hp": GATE_HP, "handle": 2000 + gate_serial, "flash": 0.0})
	rings.append({"pos": _cell_center(c), "t0": t, "r": 40.0, "color": C_SENTINEL})
	_retarget()
	return true


## Starts a fresh night on a fixed seed (playtests use this for repeatable runs).
func restart(seed: int) -> void:
	next_seed = seed
	get_tree().reload_current_scene.call_deferred()


func hurt_mia(amount: float) -> void:
	mia_hp -= amount


# ---------------------------------------------------------------- the loop

func _process(delta: float) -> void:
	if Input.is_action_just_pressed("restart"):
		get_tree().reload_current_scene()
		return
	if over:
		queue_redraw()
		return
	t += delta
	howl_cd = maxf(0.0, howl_cd - delta)
	lance_cd = maxf(0.0, lance_cd - delta)
	gate_cd = maxf(0.0, gate_cd - delta)
	_update_mia(delta)
	_update_fractures(delta)
	goal_cd -= delta
	if gates.is_empty() and goal_cd <= 0.0:
		goal_cd = 0.25
		var c := _cell_of(mia.position)
		if c.y * W + c.x != goal_cell:
			_retarget()
	if t >= APEX_AT and not apex.alive and not apex_down and not apex.woke:
		apex.awaken(fractures[-1].pos)
	_push_targets()
	crowd.advance(delta)
	_apply_attacks()
	_count_deaths()
	_count_saved()
	if mia_hp <= 0.0:
		_end("Mia fell")
	elif t >= NIGHT_SECONDS:
		_end("Dawn")
	queue_redraw()


func _apply_attacks() -> void:
	var a: Dictionary = crowd.take_attacks()
	var gates_changed := false
	for i in a.agent.size():
		if a.on_agent[i] == 1:
			continue
		var handle: int = a.target[i]
		var dmg: float = a.damage[i]
		if handle == 1:
			mia_hp -= dmg * 0.5  # a Sentinel's hard-light skin turns half of every blow
		elif handle >= 2000 or handle == 0:
			var g := _gate_for(handle, a.to[i])
			if not g.is_empty():
				g.hp -= dmg
				gates_changed = gates_changed or g.hp <= 0.0
		elif handle >= 1000:
			var h: Dictionary = houses[handle - 1000]
			h.hp -= dmg
			if h.hp <= 0.0 and not h.broken:
				break_house(h)
	if gates_changed:
		gates = gates.filter(func(g: Dictionary) -> bool: return g.hp > 0.0)
		_retarget()


func _gate_for(handle: int, near: Vector2) -> Dictionary:
	var best := {}
	var best_d := INF
	for g in gates:
		if g.handle == handle:
			return g
		var d := _cell_center(g.cell).distance_to(near)
		if handle == 0 and d < best_d:
			best_d = d
			best = g
	return best


## A house the Hive breaks into: everyone still hiding there rises as Hive.
func break_house(h: Dictionary) -> void:
	h.broken = true
	var door := _cell_center(h.door)
	for i in int(h.people * 0.6):
		crowd.spawn(k_grunt, door + Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6)), 26.0, 6.0, 0.9, true)
	lost += h.people
	h.people = 0
	rings.append({"pos": door, "t0": t, "r": 70.0, "color": C_HIVE})


func _count_deaths() -> void:
	var d: Dictionary = crowd.take_deaths()
	for i in d.id.size():
		if d.kind[i] == k_civ:
			lost += 1
			if crowd.count() < MAX_HIVE:
				crowd.spawn(k_grunt, d.pos[i], 26.0, 6.0, 0.9, true)  # the caught rise as Hive
		else:
			kills += 1


func _count_saved() -> void:
	var s: Dictionary = crowd.take_saved()
	saved += s.id.size()
	for i in s.id.size():
		for g in gates:
			if _cell_center(g.cell).distance_to(s.pos[i]) < T * 1.5:
				g.flash = 1.0


func hiding() -> int:
	var n := 0
	for h in houses:
		if not h.broken:
			n += h.people
	return n


func _end(why: String) -> void:
	over = true
	crowd.frozen = true
	var best := saved > int(record.best_saved)
	record.nights = int(record.nights) + 1
	if best:
		record.best_saved = saved
		record.best_seed = night_seed
	records.store(record)
	result = {"why": why, "saved": saved, "lost": lost, "hiding": hiding(), "kills": kills,
		"apex_down": apex_down, "best": best, "seed": night_seed}


## A snapshot for tests and for Current AI's live inspection.
func state() -> Dictionary:
	return {"t": snappedf(t, 0.01), "saved": saved, "lost": lost, "released": released, "hiding": hiding(),
		"hive": crowd.count(), "gates": gates.size(), "mia_hp": snappedf(mia_hp, 0.1), "over": over,
		"apex": apex.alive, "seed": night_seed, "checksum": crowd.get_checksum()}


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	draw_rect(Rect2(0, 0, W * T, H * T), C_STREET)
	for y in H:
		for x in W:
			if blocked[y * W + x] == 1:
				draw_rect(Rect2(x * T, y * T, T, T), C_BLOCK)
	for h in houses:
		var r := _house_rect(h).grow(-2.0)
		if h.broken:
			draw_rect(r, Color(C_HIVE, 0.16))
			draw_rect(r, Color(C_HIVE, 0.5), false, 1.0)
			continue
		draw_rect(r, C_DARK_HOUSE)
		var lit := clampf(float(h.people) / 40.0, 0.0, 1.0)
		if h.people > 0:
			var windows := 2 + int(lit * 6)
			for i in windows:
				var wx := r.position.x + 4 + fmod(i * 11.0, maxf(r.size.x - 8, 1))
				var wy := r.position.y + 4 + floorf(i * 11.0 / maxf(r.size.x - 8, 1)) * 9
				if wy < r.end.y - 4:
					draw_rect(Rect2(wx, wy, 4, 4), Color(C_LIGHT, 0.35 + 0.5 * lit))
		if h.hp < h.max_hp:
			draw_rect(Rect2(r.position.x, r.end.y - 2, r.size.x * h.hp / h.max_hp, 2), Color(C_HIVE, 0.9))
	for f in fractures:
		var pulse := 0.5 + 0.5 * sin(t * 3.0 + f.pos.x)
		draw_circle(f.pos, 10.0 + 3.0 * pulse, Color(C_HIVE, 0.25))
		draw_arc(f.pos, 13.0 + 3.0 * pulse, 0, TAU, 24, C_HIVE, 2.0)
	for g in gates:
		var c := _cell_center(g.cell)
		g.flash = maxf(0.0, g.flash - 0.05)
		draw_circle(c, 14.0, Color(C_SENTINEL, 0.15 + 0.3 * g.flash))
		draw_arc(c, 10.0, PI, TAU, 16, C_GLOW, 3.0)
		draw_line(c + Vector2(-10, 0), c + Vector2(-10, 7), C_GLOW, 3.0)
		draw_line(c + Vector2(10, 0), c + Vector2(10, 7), C_GLOW, 3.0)
		draw_arc(c, 16.0, -PI / 2, -PI / 2 + TAU * g.hp / GATE_HP, 24, C_SENTINEL, 2.0)
	if not over and howl_cd <= 0.0:
		draw_arc(mia.position, HOWL_RADIUS, 0, TAU, 64, Color(C_GLOW, 0.12), 1.0)
	for r in rings.duplicate():
		var k: float = (t - r.t0) / 0.6
		if k >= 1.0:
			rings.erase(r)
			continue
		draw_arc(r.pos, r.r * (0.3 + 0.7 * k), 0, TAU, 48, Color(r.color, 1.0 - k), 3.0)
	for b in beams.duplicate():
		var k: float = (t - b.t0) / 0.18
		if k >= 1.0:
			beams.erase(b)
			continue
		draw_line(b.from, b.to, Color(C_GLOW, 1.0 - k), 4.0 * (1.0 - k) + 1.0)
		draw_line(b.from, b.to, Color(1, 1, 1, 1.0 - k), 1.0)
