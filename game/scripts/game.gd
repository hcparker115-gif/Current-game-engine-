# Ashen Court: hold the courtyard through six waves of the risen dead.
# Builds the courtyard, the hero, the camera, the wave director and the HUD; runs the title, pause and
# end screens; and the autoplay test mode:
#   godot --path demos/ashen-court -- --autoplay [--seed N] [--shots DIR] [--out FILE] [--time-limit S]
extends Node3D

enum Mode { TITLE, PLAY, PAUSE, END }

const TEXT := Hud.TEXT
const DIM := Hud.DIM
const FOCUS := Hud.FOCUS
const PANEL := Hud.PANEL

var mode := Mode.TITLE
var courtyard: Courtyard
var hero: Hero
var rig: CameraRig
var director: Director
var hud: Hud
var bot: Bot
var menu_layer: CanvasLayer
var _menu: Control
var _shake := 0.0
var _hitstop := 0.0

# autoplay
var args := {}
var _elapsed := 0.0
var _shot_times := [3.0, 12.0, 25.0, 45.0, 70.0]
var _log := []
var _frame_ms: Array[float] = []


func _ready() -> void:
	_parse_args()
	process_mode = Node.PROCESS_MODE_ALWAYS     # menus and the pause key work while the world is paused
	courtyard = Courtyard.new()
	courtyard.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(courtyard)
	courtyard.build()
	menu_layer = CanvasLayer.new()
	menu_layer.layer = 10
	menu_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(menu_layer)
	if args.has("autoplay"):
		seed(int(args.get("seed", "7")))
		_start_run()
	else:
		_title()


func _parse_args() -> void:
	var a := OS.get_cmdline_user_args()
	var i := 0
	while i < a.size():
		var k: String = a[i].trim_prefix("--")
		if i + 1 < a.size() and not a[i + 1].begins_with("--"):
			args[k] = a[i + 1]
			i += 2
		else:
			args[k] = true
			i += 1


# ------------------------------------------------------------------ run

func _start_run() -> void:
	_clear_run()
	hero = Hero.new()
	hero.name = "Hero"
	courtyard.add_child(hero)
	hero.global_position = Vector3(0, 0.1, 2.0)
	rig = CameraRig.new()
	rig.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(rig)
	rig.setup(hero)
	director = Director.new()
	director.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(director)
	if args.has("autoplay"):
		bot = Bot.new()
		bot.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(bot)
		bot.setup(hero, rig, int(args.get("seed", "7")))
		hero.controller = bot
		rig.input_enabled = false
	else:
		hero.controller = rig
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	hud = Hud.new()
	add_child(hud)
	hud.setup(hero, rig, director)
	hero.hit_landed.connect(_on_hit_landed)
	hero.health_changed.connect(func(v, _m):
		if v < _last_hp:
			_shake = 0.18
		_last_hp = v)
	hero.parried.connect(func(_a): hud.banner("Parry", "", 0.8); _hitstop = 0.06)
	hero.died.connect(_on_hero_died)
	director.all_cleared.connect(_on_victory)
	director.start(courtyard, hero)
	_last_hp = hero.health
	_set_mode(Mode.PLAY)


var _last_hp := 0.0


func _clear_run() -> void:
	for n in [hero, rig, director, hud, bot]:
		if is_instance_valid(n):
			n.queue_free()
	for e in get_tree().get_nodes_in_group("enemies"):
		e.queue_free()
	for c in courtyard.get_children():
		if c is Enemy:
			c.queue_free()
	hero = null
	bot = null


func _on_hit_landed(_t: Node3D, damage: float) -> void:
	# Overlay: hit pause up to 60 ms and a small shake; never a flash.
	_hitstop = 0.06 if damage >= 30.0 else 0.035
	_shake = maxf(_shake, 0.08)


func _process(delta: float) -> void:
	if mode != Mode.PLAY:
		Engine.time_scale = 1.0
	if mode == Mode.PLAY:
		if _hitstop > 0.0:
			_hitstop -= delta / maxf(Engine.time_scale, 0.01)      # real seconds
			Engine.time_scale = 0.05 if _hitstop > 0.0 else 1.0
		if is_instance_valid(rig) and rig.cam:
			_shake = maxf(0.0, _shake - delta)
			var s := _shake * 0.25
			rig.cam.h_offset = randf_range(-s, s)
			rig.cam.v_offset = randf_range(-s, s)
	if args.has("autoplay"):
		_autoplay_step(delta)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and not args.has("autoplay"):
		if mode == Mode.PLAY:
			_pause()
		elif mode == Mode.PAUSE:
			_resume()
	if mode == Mode.PLAY and event is InputEventMouseButton and event.pressed \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _set_mode(m: Mode) -> void:
	mode = m
	get_tree().paused = m == Mode.PAUSE
	Engine.time_scale = 1.0


func _on_hero_died() -> void:
	director.stop()
	_end(false)


func _on_victory() -> void:
	_end(true)


# ------------------------------------------------------------------ screens

func _panel(title: String, sub: String) -> VBoxContainer:
	if is_instance_valid(_menu):
		_menu.queue_free()
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_layer.add_child(root)
	_menu = root
	# Mild vignette, menus only (overlay effects rule).
	var vig := TextureRect.new()
	vig.set_anchors_preset(Control.PRESET_FULL_RECT)
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var g := GradientTexture2D.new()
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(1.1, 1.1)
	var grad := Gradient.new()
	grad.set_color(0, Color(0, 0, 0, 0.15))
	grad.set_color(1, Color(0, 0, 0, 0.7))
	g.gradient = grad
	vig.texture = g
	vig.stretch_mode = TextureRect.STRETCH_SCALE
	root.add_child(vig)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-220, -170)
	box.custom_minimum_size = Vector2(440, 0)
	box.add_theme_constant_override("separation", 12)
	root.add_child(box)
	var t := Label.new()
	t.text = title
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_override("font", Hud.FONT_BOLD)
	t.add_theme_font_size_override("font_size", 56)
	t.add_theme_color_override("font_color", FOCUS)
	box.add_child(t)
	var s := Label.new()
	s.text = sub
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s.autowrap_mode = TextServer.AUTOWRAP_WORD
	s.add_theme_font_override("font", Hud.FONT)
	s.add_theme_font_size_override("font_size", 17)
	s.add_theme_color_override("font_color", TEXT)
	box.add_child(s)
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 14
	box.add_child(spacer)
	return box


func _button(box: VBoxContainer, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 46)
	b.add_theme_font_override("font", Hud.FONT_BOLD)
	b.add_theme_font_size_override("font_size", 19)
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", FOCUS)
	b.add_theme_color_override("font_focus_color", FOCUS)
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL
	sb.border_color = Color(DIM, 0.5)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	b.add_theme_stylebox_override("normal", sb)
	var sh := sb.duplicate()
	sh.border_color = FOCUS
	b.add_theme_stylebox_override("hover", sh)
	b.add_theme_stylebox_override("focus", sh)
	b.add_theme_stylebox_override("pressed", sh)
	b.pressed.connect(cb)
	box.add_child(b)
	if box.get_child_count() == 4:
		b.grab_focus.call_deferred()
	return b


func _title() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# A slow orbit over the empty courtyard behind the title.
	var cam := Camera3D.new()
	cam.name = "TitleCam"
	add_child(cam)
	cam.look_at_from_position(Vector3(-11, 6.5, 11), Vector3(0, 0.5, 0), Vector3.UP)
	cam.current = true
	mode = Mode.TITLE
	var box := _panel("Ashen Court", "The dead rise at dusk. Hold the courtyard through six waves.")
	_button(box, "Begin", func():
		cam.queue_free()
		_menu.queue_free()
		_start_run())
	_button(box, "Controls", _controls)
	_button(box, "Quit", func(): get_tree().quit())


func _controls() -> void:
	var box := _panel("Controls", "Mouse and keyboard  ·  gamepad")
	var rows := [
		["Move", "WASD  ·  left stick"], ["Camera", "mouse  ·  right stick"],
		["Light attack (combo)", "left click  ·  X"], ["Heavy attack", "right click  ·  Y"],
		["Block  (raise it just before a blow to parry)", "Q  ·  LB"], ["Dodge roll", "Space  ·  B"],
		["Sprint", "Shift  ·  L3"], ["Lock on", "middle click or Tab  ·  R3"],
		["Drink a flask", "R  ·  D-pad up"], ["Pause", "Esc  ·  Start"],
	]
	for r in rows:
		var l := Label.new()
		l.text = "%s    —    %s" % r
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_override("font", Hud.FONT)
		l.add_theme_font_size_override("font_size", 15)
		l.add_theme_color_override("font_color", TEXT)
		box.add_child(l)
	_button(box, "Back", func():
		if mode == Mode.PAUSE:
			_pause()
		else:
			_menu.queue_free()
			for c in get_children():
				if c.name == "TitleCam":
					c.queue_free()
			_title())


func _pause() -> void:
	_set_mode(Mode.PAUSE)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var box := _panel("Paused", "Wave %d of %d  ·  score %d" % [director.wave, Moves.WAVES.size(), director.score])
	_button(box, "Resume", _resume)
	_button(box, "Controls", _controls)
	_button(box, "Restart", func():
		_menu.queue_free()
		_start_run())
	_button(box, "Quit to title", func():
		_menu.queue_free()
		_clear_run()
		_set_mode(Mode.TITLE)
		_title())


func _resume() -> void:
	if is_instance_valid(_menu):
		_menu.queue_free()
	_set_mode(Mode.PLAY)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _end(won: bool) -> void:
	_set_mode(Mode.END)
	if args.has("autoplay"):
		_finish(won)
		return
	await get_tree().create_timer(2.0).timeout
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var sub := "Score %d  ·  %d of the dead returned to the ground" % [director.score, director.kills]
	var box := _panel("The court holds" if won else "You fell", sub)
	_button(box, "Fight again", func():
		_menu.queue_free()
		_start_run())
	_button(box, "Quit to title", func():
		_menu.queue_free()
		_clear_run()
		_title())


# ------------------------------------------------------------------ autoplay

func _autoplay_step(delta: float) -> void:
	_elapsed += delta
	_frame_ms.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	if args.has("shots") and not _shot_times.is_empty() and _elapsed >= _shot_times[0]:
		_shot_times.pop_front()
		_save_shot("t%03d" % int(_elapsed))
	if int(_elapsed * 2.0) != int((_elapsed - delta) * 2.0) and is_instance_valid(hero) and int(_elapsed) % 5 == 0 \
			and fmod(_elapsed, 5.0) < delta * 2.0:
		var line := "t=%5.1f wave=%d alive=%d hp=%.0f st=%.0f flasks=%d kills=%d" % [
			_elapsed, director.wave, director.alive, hero.health, hero.stamina, hero.flasks, director.kills]
		print(line)
		_log.append(line)
		if args.has("verbose"):
			print("   hero %s at %s lock=%s" % [Hero.S.keys()[hero.state], hero.global_position.snapped(Vector3.ONE * 0.1),
				rig.lock_target.name if is_instance_valid(rig.lock_target) else "-"])
			for e in get_tree().get_nodes_in_group("enemies"):
				print("   %s %s %s hp=%.0f at %s d=%.1f" % [e.name, e.kind, Enemy.S.keys()[e.state], e.health,
					e.global_position.snapped(Vector3.ONE * 0.1), e.global_position.distance_to(hero.global_position)])
	if _elapsed > float(args.get("time-limit", "600")) and mode == Mode.PLAY:
		print("AUTOPLAY time limit reached")
		_finish(false, "time_limit")


func _save_shot(name: String) -> void:
	var dir: String = args.shots
	DirAccess.make_dir_recursive_absolute(dir)
	get_viewport().get_texture().get_image().save_png(dir.path_join(name + ".png"))


func _finish(won: bool, reason := "") -> void:
	if args.has("shots"):
		_save_shot("end")
	var ms := _frame_ms.duplicate()
	ms.sort()
	var result := {
		"result": "victory" if won else (reason if reason != "" else "death"),
		"waves_reached": director.wave, "waves_total": Moves.WAVES.size(),
		"kills": director.kills, "score": director.score, "seconds": snappedf(_elapsed, 0.1),
		"hero_health": hero.health, "flasks_left": hero.flasks, "bot": bot.stats, "blows": hero.outcomes,
		"cpu_frame_ms_p50": snappedf(ms[ms.size() / 2], 0.01) if ms.size() > 0 else 0.0,
		"cpu_frame_ms_p99": snappedf(ms[int(ms.size() * 0.99)], 0.01) if ms.size() > 0 else 0.0,
	}
	print("AUTOPLAY RESULT ", JSON.stringify(result))
	if args.has("out"):
		var f := FileAccess.open(String(args.out), FileAccess.WRITE)
		f.store_string(JSON.stringify(result, "  "))
	get_tree().quit(0)
