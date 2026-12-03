# The Current: engine showcase.
#
# A river of agents flows from the left edge to the beacon on the right. All
# movement, flow-field pathing, separation, wall-breaking and drawing run in
# Current Native's CrowdSim (C++, compiled to WebAssembly on the web). This
# script only owns the map, the tools and the HUD.
extends Node2D

const W := 128
const H := 72
const T := 10.0
const GOAL := Rect2i(121, 31, 4, 10)          # cells
const SOURCE := Rect2(10.0, 20.0, 30.0, 680.0) # pixels: where agents re-enter
const WALL_HP := 140.0
const POPS := [1000, 2500, 5000, 10000]
const TOOLS := ["Wall", "Rock", "Erase", "Blast"]
const TOOL_HELP := [
	"Wall: breakable. The current pushes against it and chews through.",
	"Rock: solid. The flow field re-routes around it instantly.",
	"Erase: clear walls and rock.",
	"Blast: scatter and destroy agents; they re-enter upstream.",
]

const INK := Color("0b1016")
const ROCK := Color("27313d")
const ROCK_EDGE := Color("3a4757")
const WALL := Color("f2b347")
const BEACON := Color("7fe0ff")
const TEXT := Color("e7ecf2")
const MUTED := Color("9aa7b6")
const ACCENT := Color("3dbbe0")

var crowd: Node2D
var terrain := PackedByteArray()
var wall_hp := PackedFloat32Array()
var walls := PackedInt64Array()
var dist := PackedInt32Array()
var map_img: Image
var map_tex: ImageTexture
var field_img: Image
var field_tex: ImageTexture
var map_dirty := true
var nav_dirty := true
var show_field := false
var paused := false
var tool := 0
var population := 2500
var map_seed := 7
var kinds: Array[int] = []
var blasts: Array = []   # [pos, age]
var painting := 0        # 0 none, 1 paint, -1 erase
var last_cell := Vector2i(-1, -1)
var rng := RandomNumberGenerator.new()

var fps_avg := 60.0
var sim_avg := 0.0
var draw_avg := 0.0
var steps_avg := 1.0
var stat_timer := 0.0

var ui: CanvasLayer
var stats: RichTextLabel
var tool_buttons: Array[Button] = []
var pop_buttons: Array[Button] = []
var field_button: Button
var pause_button: Button
var help: Label
var overlay: Node2D


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if not ClassDB.class_exists("CrowdSim"):
		_fatal("Current Native did not load: CrowdSim is missing.")
		return
	crowd = ClassDB.instantiate("CrowdSim")
	crowd.name = "Crowd"
	add_child(crowd)
	crowd.max_steps = 3
	crowd.threaded = not OS.has_feature("nothreads")  # threaded web builds run on workers too
	overlay = Node2D.new()
	overlay.z_index = 2
	overlay.draw.connect(_draw_overlay)
	add_child(overlay)
	_build_ui()
	_new_map()
	# Dev hook: `-- --shot=path.png [--frames=N] [--field] [--tool=N]` saves a screenshot and quits.
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			_shot(a.substr(7))
		elif a == "--field":
			_toggle_field()


func _shot(path: String) -> void:
	var frames := 300
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--frames="):
			frames = int(a.substr(9))
	for i in frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	printerr("shot saved: agents=%d sim=%.2fms fps=%d checksum=%x" % [crowd.count(), sim_avg, roundi(fps_avg), int(crowd.get_checksum())])
	get_tree().quit()


# ------------------------------------------------------------------ map

func _new_map() -> void:
	rng.seed = map_seed
	crowd.configure(W, H, T, map_seed)
	kinds.clear()
	kinds.append(crowd.add_kind({"name": "drift", "speed": 3.0, "radius": 0.42, "color": Color("2b6cc4"), "bar_min_hp": 1e9}))
	kinds.append(crowd.add_kind({"name": "stream", "speed": 4.8, "radius": 0.32, "color": Color("37b4d8"), "bar_min_hp": 1e9}))
	kinds.append(crowd.add_kind({"name": "spark", "speed": 7.2, "radius": 0.26, "color": Color("f2b347"), "bar_min_hp": 1e9}))
	terrain.resize(W * H)
	terrain.fill(0)
	wall_hp.resize(W * H)
	wall_hp.fill(0.0)
	walls.resize(W * H)
	walls.fill(0)
	var noise := FastNoiseLite.new()
	noise.seed = map_seed
	noise.frequency = 0.045
	noise.fractal_octaves = 3
	for y in H:
		for x in W:
			if x < 10 or x > W - 14:
				continue
			var n := noise.get_noise_2d(x, y * 1.35)
			if n > 0.30:
				terrain[y * W + x] = 1
	# A loose dam of walls in the middle so the wall-breaking shows straight away.
	for y in range(8, H - 8):
		if (y / 6) % 3 != 1:
			_set_wall(Vector2i(78, y), true)
	crowd.set_terrain(terrain)
	var goal := PackedInt32Array()
	for y in range(GOAL.position.y, GOAL.end.y):
		for x in range(GOAL.position.x, GOAL.end.x):
			goal.append(y * W + x)
	crowd.set_goal(goal, Rect2(Vector2(GOAL.position) * T, Vector2(GOAL.size) * T))
	crowd.recycle_rect = SOURCE
	crowd.set_targets(PackedInt64Array(), PackedByteArray(), PackedFloat32Array(), PackedFloat32Array())
	crowd.clear()
	map_img = Image.create(W, H, false, Image.FORMAT_RGBA8)
	field_img = Image.create(W, H, false, Image.FORMAT_RGBA8)
	map_tex = null
	field_tex = null
	nav_dirty = true
	map_dirty = true
	_rebuild_nav()
	_fill(population, true)


func _idx(c: Vector2i) -> int:
	return c.y * W + c.x


func _protected(c: Vector2i) -> bool:
	return c.x < 5 or GOAL.grow(1).has_point(c)


func _set_wall(c: Vector2i, on: bool) -> void:
	var i := _idx(c)
	wall_hp[i] = WALL_HP if on else 0.0
	walls[i] = i + 1 if on else 0


func _rebuild_nav() -> void:
	crowd.set_terrain(terrain)
	crowd.set_walls(walls)
	crowd.rebuild_field()
	dist = crowd.get_field()
	nav_dirty = false
	map_dirty = true
	_bake_field()


func _bake_field() -> void:
	var top := 1
	for d in dist:
		if d < (1 << 29) and d > top:
			top = d
	for y in H:
		for x in W:
			var d: int = dist[y * W + x]
			if d >= (1 << 29):
				field_img.set_pixel(x, y, Color(0, 0, 0, 0))
			else:
				var t := float(d) / top
				var c := Color("0e3a6b").lerp(Color("3dd6ff"), 1.0 - t)
				c.a = 0.55
				field_img.set_pixel(x, y, c)
	if field_tex == null:
		field_tex = ImageTexture.create_from_image(field_img)
	else:
		field_tex.update(field_img)


func _bake_map() -> void:
	for y in H:
		for x in W:
			var i := y * W + x
			if terrain[i] == 1:
				var edge := false
				for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var n: Vector2i = Vector2i(x, y) + o
					if n.x >= 0 and n.y >= 0 and n.x < W and n.y < H and terrain[_idx(n)] == 0:
						edge = true
				map_img.set_pixel(x, y, ROCK_EDGE if edge else ROCK)
			elif wall_hp[i] > 0.0:
				var k := clampf(wall_hp[i] / WALL_HP, 0.0, 1.0)
				map_img.set_pixel(x, y, Color("6b3b1c").lerp(WALL, k))
			else:
				map_img.set_pixel(x, y, Color(0, 0, 0, 0))
	if map_tex == null:
		map_tex = ImageTexture.create_from_image(map_img)
	else:
		map_tex.update(map_img)
	map_dirty = false
	queue_redraw()


# ------------------------------------------------------------------ crowd

func _spawn_at(p: Vector2) -> void:
	var r := rng.randf()
	var k: int = kinds[0] if r < 0.5 else (kinds[1] if r < 0.88 else kinds[2])
	crowd.spawn(k, p, 20.0, 4.0, 0.8, false)


func _reachable_cell() -> Vector2i:
	for _i in 30:
		var c := Vector2i(rng.randi_range(1, W - 16), rng.randi_range(1, H - 2))
		var d: int = dist[_idx(c)]
		if terrain[_idx(c)] == 0 and walls[_idx(c)] == 0 and d < (1 << 29):
			return c
	return Vector2i(2, rng.randi_range(2, H - 3))


## Keep the crowd at the chosen size: top up at the source, or retire extras.
func _fill(target: int, anywhere: bool) -> void:
	var n: int = crowd.count()
	if n < target:
		var add := target - n if anywhere else mini(target - n, 250)
		for _i in add:
			if anywhere:
				var c := _reachable_cell()
				_spawn_at((Vector2(c) + Vector2(rng.randf(), rng.randf())) * T)
			else:
				_spawn_at(SOURCE.position + Vector2(rng.randf() * SOURCE.size.x, rng.randf() * SOURCE.size.y))
	elif n > target + 20:
		var ids: PackedInt64Array = crowd.query_radius(Vector2(W, H) * T * 0.5, W * T)
		for i in mini(n - target, ids.size()):
			crowd.damage(ids[i], 1e9)


func _process(delta: float) -> void:
	if crowd == null:
		return
	if nav_dirty:
		_rebuild_nav()
	var steps := 0
	if not paused:
		steps = crowd.advance(delta)
		var a: Dictionary = crowd.take_attacks()
		var targets: PackedInt64Array = a.target
		var dmg: PackedFloat32Array = a.damage
		for i in targets.size():
			var h := targets[i]
			if h <= 0:
				continue
			var c := int(h - 1)
			if wall_hp[c] > 0.0:
				wall_hp[c] -= dmg[i]
				map_dirty = true
				if wall_hp[c] <= 0.0:
					_set_wall(Vector2i(c % W, c / W), false)
					nav_dirty = true
		crowd.take_deaths()
		_fill(population, false)
	if map_dirty:
		_bake_map()
	for b in blasts:
		b[1] += delta
	blasts = blasts.filter(func(b): return b[1] < 0.6)
	overlay.queue_redraw()
	# Smoothed stats.
	var k := clampf(delta * 3.0, 0.0, 1.0)
	fps_avg = lerpf(fps_avg, 1.0 / maxf(delta, 0.001), k)
	if steps > 0:
		sim_avg = lerpf(sim_avg, crowd.sim_ms / steps, k)
		steps_avg = lerpf(steps_avg, steps, k)
	draw_avg = lerpf(draw_avg, crowd.render_ms, k)
	stat_timer -= delta
	if stat_timer <= 0.0:
		stat_timer = 0.25
		_update_stats()


# ------------------------------------------------------------------ input

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				painting = -1 if mb.button_index == MOUSE_BUTTON_RIGHT else 1
				last_cell = Vector2i(-1, -1)
				_apply(get_global_mouse_position())
			else:
				painting = 0
	elif e is InputEventMouseMotion and painting != 0:
		_apply(get_global_mouse_position())
	elif e is InputEventKey and e.pressed and not e.echo:
		var key := (e as InputEventKey).keycode
		if key >= KEY_1 and key <= KEY_4:
			_set_tool(key - KEY_1)
		elif key == KEY_F:
			_toggle_field()
		elif key == KEY_SPACE:
			_toggle_pause()
		elif key == KEY_R:
			_reset()


func _apply(p: Vector2) -> void:
	var c := Vector2i(floori(p.x / T), floori(p.y / T))
	if c.x < 0 or c.y < 0 or c.x >= W or c.y >= H:
		return
	var t := 2 if painting < 0 else tool
	if t == 3:
		if painting > 0 and c != last_cell:
			crowd.damage_radius(p, 5.0 * T, 1e9)
			crowd.push_radius(p, 12.0 * T, 3.0 * T)
			blasts.append([p, 0.0])
		last_cell = c
		painting = 0   # one blast per click
		return
	if c == last_cell:
		return
	last_cell = c
	for oy in range(-1, 2):
		for ox in range(-1, 2):
			var n := c + Vector2i(ox, oy)
			if n.x < 0 or n.y < 0 or n.x >= W or n.y >= H or _protected(n):
				continue
			var i := _idx(n)
			match t:
				0:
					if terrain[i] == 0:
						_set_wall(n, true)
				1:
					terrain[i] = 1
					_set_wall(n, false)
				2:
					terrain[i] = 0
					_set_wall(n, false)
	nav_dirty = true


# ------------------------------------------------------------------ drawing

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(W, H) * T), INK)
	if show_field and field_tex:
		draw_texture_rect(field_tex, Rect2(Vector2.ZERO, Vector2(W, H) * T), false)
	# Source strip.
	draw_rect(Rect2(Vector2.ZERO, Vector2(5 * T, H * T)), Color(ACCENT, 0.06))
	if map_tex:
		draw_texture_rect(map_tex, Rect2(Vector2.ZERO, Vector2(W, H) * T), false)
	# Beacon.
	var g := Rect2(Vector2(GOAL.position) * T, Vector2(GOAL.size) * T)
	draw_rect(g.grow(6), Color(BEACON, 0.10))
	draw_rect(g, Color(BEACON, 0.25))
	draw_rect(g, BEACON, false, 2.0)


func _draw_overlay() -> void:
	var t := Time.get_ticks_msec() / 1000.0
	var g := Rect2(Vector2(GOAL.position) * T, Vector2(GOAL.size) * T)
	var pulse := 0.5 + 0.5 * sin(t * 3.0)
	overlay.draw_rect(g.grow(4 + pulse * 6), Color(BEACON, 0.25 * (1.0 - pulse)), false, 2.0)
	for b in blasts:
		var age: float = b[1]
		overlay.draw_arc(b[0], 5.0 * T + age * 160.0, 0, TAU, 48, Color(WALL, 1.0 - age / 0.6), 3.0)
	var m := get_global_mouse_position()
	if Rect2(Vector2.ZERO, Vector2(W, H) * T).has_point(m) and not _over_ui():
		if tool == 3:
			overlay.draw_arc(m, 5.0 * T, 0, TAU, 40, Color(WALL, 0.6), 1.5)
		else:
			var c := Vector2(floori(m.x / T) - 1, floori(m.y / T) - 1) * T
			overlay.draw_rect(Rect2(c, Vector2(3, 3) * T), Color(TEXT, 0.5), false, 1.0)


func _over_ui() -> bool:
	var hovered := get_viewport().gui_get_hovered_control()
	return hovered != null


# ------------------------------------------------------------------ UI

func _theme() -> Theme:
	var th := Theme.new()
	var regular := load("res://fonts/Inter-Regular.otf") as FontFile
	var bold := load("res://fonts/Inter-Bold.otf") as FontFile
	th.default_font = regular
	th.default_font_size = 14
	th.set_font("bold_font", "RichTextLabel", bold)
	th.set_color("font_color", "Label", TEXT)
	th.set_color("default_color", "RichTextLabel", TEXT)
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.07, 0.09, 0.12, 0.92)
	panel.border_color = Color("2f3946")
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(6)
	panel.set_content_margin_all(14)
	th.set_stylebox("panel", "PanelContainer", panel)
	for state in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(4)
		sb.set_content_margin_all(6)
		sb.content_margin_left = 10
		sb.content_margin_right = 10
		sb.set_border_width_all(1)
		match state:
			"normal", "disabled":
				sb.bg_color = Color("151a22")
				sb.border_color = Color("2f3946")
			"hover":
				sb.bg_color = Color("1c2430")
				sb.border_color = Color("4a5a6e")
			"pressed", "hover_pressed":
				sb.bg_color = Color("12384a")
				sb.border_color = ACCENT
			"focus":
				sb.draw_center = false
				sb.border_color = Color(ACCENT, 0.7)
		th.set_stylebox(state, "Button", sb)
	th.set_color("font_color", "Button", TEXT)
	th.set_color("font_pressed_color", "Button", Color("bff0ff"))
	th.set_color("font_hover_pressed_color", "Button", Color("bff0ff"))
	th.set_font_size("font_size", "Button", 13)
	return th


func _label(text: String, color: Color, size: int, bold := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", size)
	if bold:
		l.add_theme_font_override("font", load("res://fonts/Inter-Bold.otf"))
	return l


func _row(title: String, labels: Array, on_press: Callable, store: Array[Button]) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.add_child(_label(title, MUTED, 11, true))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var group := ButtonGroup.new()
	for i in labels.size():
		var b := Button.new()
		b.text = labels[i]
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(on_press.bind(i))
		row.add_child(b)
		store.append(b)
	box.add_child(row)
	return box


func _build_ui() -> void:
	ui = CanvasLayer.new()
	add_child(ui)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = _theme()
	ui.add_child(root)

	var panel := PanelContainer.new()
	panel.position = Vector2(14, 14)
	panel.custom_minimum_size.x = 300
	root.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	var head := VBoxContainer.new()
	head.add_theme_constant_override("separation", 2)
	head.add_child(_label("THE CURRENT", TEXT, 26, true))
	head.add_child(_label("Engine showcase · Current Native CrowdSim", ACCENT, 12, true))
	v.add_child(head)

	stats = RichTextLabel.new()
	stats.bbcode_enabled = true
	stats.fit_content = true
	stats.scroll_active = false
	stats.custom_minimum_size = Vector2(272, 0)
	stats.add_theme_font_size_override("normal_font_size", 13)
	stats.add_theme_font_size_override("bold_font_size", 13)
	stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(stats)

	v.add_child(_row("TOOL  (1–4, right-drag erases)", TOOLS, _set_tool, tool_buttons))
	var pops: Array = []
	for p in POPS:
		pops.append("%sk" % str(p / 1000.0).trim_suffix(".0"))
	v.add_child(_row("CROWD SIZE", pops, _set_pop, pop_buttons))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	field_button = Button.new()
	field_button.text = "Flow field (F)"
	field_button.toggle_mode = true
	field_button.focus_mode = Control.FOCUS_NONE
	field_button.pressed.connect(_toggle_field)
	row.add_child(field_button)
	pause_button = Button.new()
	pause_button.text = "Pause (Space)"
	pause_button.toggle_mode = true
	pause_button.focus_mode = Control.FOCUS_NONE
	pause_button.pressed.connect(_toggle_pause)
	row.add_child(pause_button)
	var reset := Button.new()
	reset.text = "New map (R)"
	reset.focus_mode = Control.FOCUS_NONE
	reset.pressed.connect(_reset)
	row.add_child(reset)
	v.add_child(row)

	help = _label("", MUTED, 12)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.custom_minimum_size.x = 272
	v.add_child(help)

	tool_buttons[tool].button_pressed = true
	pop_buttons[POPS.find(population)].button_pressed = true
	_set_tool(tool)


func _update_stats() -> void:
	var platform := "native, threaded"
	if OS.has_feature("web"):
		platform = "WebAssembly, 1 thread" if OS.has_feature("nothreads") else "WebAssembly, %d threads" % OS.get_processor_count()
	stats.text = "[color=#9aa7b6]Agents[/color]  [b]%s[/b]\n[color=#9aa7b6]Sim per step[/color]  [b]%.2f ms[/b]  [color=#9aa7b6](60 steps/s)[/color]\n[color=#9aa7b6]Crowd draw[/color]  [b]%.2f ms[/b]  [color=#9aa7b6]· 3 draw calls[/color]\n[color=#9aa7b6]Frame rate[/color]  [b]%d fps[/b]\n[color=#9aa7b6]Running on[/color]  [b]%s[/b]\n[color=#9aa7b6]State checksum[/color]  [b]%08x[/b]" % [
		_fmt(crowd.count()), sim_avg, draw_avg, roundi(fps_avg), platform, int(crowd.get_checksum()) & 0xffffffff]


func _fmt(n: int) -> String:
	var s := str(n)
	return s if n < 1000 else "%s,%s" % [s.substr(0, s.length() - 3), s.substr(s.length() - 3)]


func _set_tool(i: int) -> void:
	tool = i
	tool_buttons[i].button_pressed = true
	help.text = TOOL_HELP[i] + "  Agents re-enter on the left after reaching the beacon."


func _set_pop(i: int) -> void:
	population = POPS[i]
	pop_buttons[i].button_pressed = true


func _toggle_field() -> void:
	show_field = not show_field
	field_button.button_pressed = show_field
	queue_redraw()


func _toggle_pause() -> void:
	paused = not paused
	pause_button.button_pressed = paused


func _reset() -> void:
	map_seed += 1
	_new_map()


func _fatal(msg: String) -> void:
	push_error(msg)
	var l := Label.new()
	l.text = msg
	l.position = Vector2(40, 40)
	add_child(l)
