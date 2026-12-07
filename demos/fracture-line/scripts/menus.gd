## Every menu: title, level select, armoury, settings (audio, video, controls
## with rebinding, gameplay), pause, how to play and the end-of-level report.
extends CanvasLayer

const Style := preload("res://scripts/style.gd")
const Campaign := preload("res://scripts/campaign.gd")
const Settings := preload("res://scripts/settings.gd")

signal play_level(index: int)
signal new_campaign
signal next_wave
signal resume
signal restart
signal quit_to_menu
signal quit_game
signal setting_changed(section: String, key: String)
signal loadout_changed

var game
var settings
var audio
var screen := ""
var in_game := false          # menus opened from a running level
var _root: Control
var _dim: ColorRect
var _page: Control
var _stack: Array[String] = []
var _capturing := ""          # action waiting for a key
var _settings_tab := 0
var result := {}              # filled by the game before showing "result"


func setup(g) -> void:
	game = g
	settings = g.settings
	audio = g.audio
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = Style.make_theme()
	add_child(_root)
	_dim = ColorRect.new()
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.color = Color(0.01, 0.01, 0.03, 0.72)
	_root.add_child(_dim)


func is_open() -> bool:
	return screen != ""


func close() -> void:
	screen = ""
	_stack.clear()
	_capturing = ""
	if _page:
		_page.queue_free()
		_page = null
	_root.visible = false


func show_screen(name: String, push := false) -> void:
	if push and screen != "":
		_stack.append(screen)
	screen = name
	_root.visible = true
	_dim.visible = in_game or name not in ["main"]
	_dim.color.a = 0.55 if not in_game else 0.72
	if _page:
		_page.queue_free()
	_page = Control.new()
	_page.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_page)
	match name:
		"main": _main()
		"levels": _levels()
		"armoury": _armoury()
		"settings": _settings()
		"pause": _pause()
		"result": _result()
		"howto": _howto()
		"confirm_new": _confirm("Start a new campaign?", "Your glass, weapons and gear will be wiped.", "Start over",
			func(): new_campaign.emit())
		"confirm_quit": _confirm("Quit to desktop?", "Your progress is saved after every wave.", "Quit",
			func(): quit_game.emit())
	_focus_first(_page)


func back() -> void:
	if _capturing != "":
		_capturing = ""
		show_screen("settings")
		return
	if screen == "settings":
		settings.save_file()
	if not _stack.is_empty():
		show_screen(_stack.pop_back())
	elif screen == "pause":
		resume.emit()
	elif screen in ["levels", "howto", "confirm_new", "confirm_quit"]:
		show_screen("main")


func _input(ev: InputEvent) -> void:
	if screen == "":
		return
	if _capturing != "":
		var code := ""
		if ev is InputEventKey and ev.pressed and not ev.echo:
			if (ev as InputEventKey).keycode == KEY_ESCAPE:
				_capturing = ""
				audio.ui("deny")
				show_screen("settings")
				get_viewport().set_input_as_handled()
				return
			code = Settings.code_from(ev)
		elif ev is InputEventMouseButton and ev.pressed:
			code = Settings.code_from(ev)
		if code != "":
			settings.rebind(_capturing, code)
			settings.save_file()
			_capturing = ""
			audio.ui("buy")
			show_screen("settings")
			get_viewport().set_input_as_handled()
		return
	if ev.is_action_pressed("ui_cancel") and screen not in ["main", "result"]:
		audio.ui("click")
		back()
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ building blocks

func _button(text: String, cb: Callable, min_w := 280.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 46)
	b.add_theme_font_size_override("font_size", 19)
	b.mouse_entered.connect(func(): if not b.disabled: audio.ui("hover"))
	b.pressed.connect(func():
		audio.ui("click")
		cb.call())
	return b


func _panel(parent: Control, w: float, h: float) -> VBoxContainer:
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(c)
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(w, h)
	c.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	return v


func _title(parent: Control, text: String, sub := "") -> void:
	parent.add_child(Style.label(text, 34, Style.INK))
	if sub != "":
		var s := Style.label(sub, 16, Style.DIM)
		s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		parent.add_child(s)


func _focus_first(n: Node) -> void:
	for c in n.get_children():
		if c is Button and not c.disabled and c.visible:
			c.call_deferred("grab_focus")
			return
		_focus_first(c)
		if get_viewport().gui_get_focus_owner() != null:
			return


func _spacer(h := 8.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = h
	return c


# ------------------------------------------------------------------ title

func _main() -> void:
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	m.add_theme_constant_override("margin_left", 90)
	m.add_theme_constant_override("margin_top", 80)
	m.add_theme_constant_override("margin_bottom", 50)
	_page.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	m.add_child(v)
	var t := Style.outlined(Style.label("FRACTURE LINE", 76, Style.INK), 10)
	v.add_child(t)
	v.add_child(Style.outlined(Style.label("A Sentinel Verse horde shooter", 22, Style.CYAN)))
	v.add_child(_spacer(26))
	var c = game.campaign
	if game.has_progress():
		var cont := _button("Continue", func(): show_screen("levels", true))
		v.add_child(cont)
		v.add_child(_button("New campaign", func(): show_screen("confirm_new", true)))
	else:
		v.add_child(_button("Start campaign", func(): new_campaign.emit()))
	v.add_child(_button("Armoury", func(): show_screen("armoury", true)))
	v.add_child(_button("Settings", func(): show_screen("settings", true)))
	v.add_child(_button("How to play", func(): show_screen("howto", true)))
	v.add_child(_button("Quit", func(): show_screen("confirm_quit", true)))
	for b in v.get_children():
		if b is Button:
			b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			b.custom_minimum_size.x = 320
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(fill)
	var info := "◆ %s glass   ·   %d Hive cleared   ·   %d of 4 fractures sealed" % [Style.fmt(c.glass), c.kills, c.completed.size()] \
		if game.has_progress() else "The Hive is pouring out of the fractures. Hold the line."
	v.add_child(Style.outlined(Style.label(info, 16, Style.GLASS)))
	v.add_child(Style.outlined(Style.label("Built with The Current on Godot %s" % Engine.get_version_info().string.split(" ")[0], 13, Style.DIM)))


func _howto() -> void:
	var v := _panel(_page, 760, 0)
	_title(v, "How to play")
	var text := Style.label("", 16, Style.INK)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size.x = 700
	text.text = """Each fracture pours out the Hive in waves. Survive every wave to seal it and open the next arena.

Kills earn glass. Between waves the armoury opens: buy the next gun on the ladder (revolver → Breacher → Swift SMG → Longwatch rifle → Javelin beam → Bastion minigun), upgrade guns up to Mk IV, or buy gear. Every kill also gives XP to the gun that made it: guns level up to Lv 10, getting stronger each time.

%s %s %s %s move  ·  %s sprint  ·  %s jump
%s fire  ·  %s aim  ·  %s reload  ·  %s hard-light pulse (knocks back everything close)
1–6 or the mouse wheel switch guns  ·  Esc pauses
%s draws the Riftward: %s light combo (the third swing cleaves)  ·  %s heavy cleave  ·  %s dodge roll
Dodge a strike at the last moment for a PERFECT, then attack at once for a Phase Cut. Bulwark plates turn the blade: hit it as it lifts a plate to strike, or get round its flank.

Aim for the head: every gun does extra damage there. Broodlings come in swarms, runners zig-zag, spitters hang back and shoot, bulwarks soak bullets. In the Crystal Wasteland, something bigger is waiting.

Health comes back if you avoid damage for a few seconds. Glowing drops: green heals, blue refills ammo.""" % [
		_k("move_forward"), _k("move_left"), _k("move_back"), _k("move_right"), _k("sprint"), _k("jump"),
		_k("fire"), _k("aim"), _k("reload"), _k("pulse"), _k("melee"), _k("fire"), _k("aim"), _k("dodge")]
	v.add_child(text)
	v.add_child(_button("Back", back))


func _k(action: String) -> String:
	var codes: Array = settings.bindings.get(action, [])
	return Settings.code_name(str(codes[0])) if not codes.is_empty() else "?"


func _confirm(q: String, detail: String, yes: String, cb: Callable) -> void:
	var v := _panel(_page, 520, 0)
	_title(v, q, detail)
	v.add_child(_spacer())
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	v.add_child(h)
	h.add_child(_button("Cancel", back, 200))
	h.add_child(_button(yes, cb, 200))


# ------------------------------------------------------------------ level select

func _levels() -> void:
	var c = game.campaign
	var v := _panel(_page, 1100, 0)
	var top := HBoxContainer.new()
	v.add_child(top)
	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(tv)
	_title(tv, "Choose a fracture", "Difficulty: %s (change it in Settings → Gameplay)" % Campaign.DIFFICULTY[settings.data.gameplay.difficulty].name)
	top.add_child(Style.label("◆ %s glass" % Style.fmt(c.glass), 22, Style.GLASS))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	v.add_child(grid)
	for i in Campaign.LEVELS.size():
		var L: Dictionary = Campaign.LEVELS[i]
		var card := PanelContainer.new()
		var locked: bool = i > c.unlocked_level
		var done: bool = c.completed.has(L.id)
		card.add_theme_stylebox_override("panel", Style.box(Color(0.07, 0.09, 0.14, 0.95), (L.lamp as Color) if not locked else Color(0.2, 0.2, 0.25), 8, 1, 16))
		card.custom_minimum_size = Vector2(520, 170)
		grid.add_child(card)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 6)
		card.add_child(cv)
		var name_row := HBoxContainer.new()
		cv.add_child(name_row)
		var nl := Style.label("%d. %s" % [i + 1, L.name], 22, Style.INK if not locked else Style.DIM)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_row.add_child(nl)
		name_row.add_child(Style.label("SEALED" if done else ("LOCKED" if locked else "OPEN"), 14,
			Style.GOOD if done else (Style.DIM if locked else Style.HIVE)))
		var b := Style.label(L.blurb if not locked else "Seal the previous fracture to reach this one.", 14, Style.DIM)
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size.x = 480
		cv.add_child(b)
		var best: int = c.best.get(L.id, 0)
		var info := "%d waves%s%s" % [L.waves, "  ·  boss on wave %d" % L.boss_wave if L.has("boss_wave") else "",
			"  ·  best: wave %d" % best if best > 0 and not done else ""]
		cv.add_child(Style.label(info, 14, Style.CYAN))
		var go := _button("Deploy" if not locked else "Locked", func(): play_level.emit(i), 160)
		go.disabled = locked
		go.size_flags_horizontal = Control.SIZE_SHRINK_END
		cv.add_child(go)
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 12)
	v.add_child(bottom)
	bottom.add_child(_button("Back", back, 200))
	bottom.add_child(_button("Armoury", func(): show_screen("armoury", true), 200))


# ------------------------------------------------------------------ armoury

func _armoury() -> void:
	var c = game.campaign
	var v := _panel(_page, 1160, 0)
	var top := HBoxContainer.new()
	v.add_child(top)
	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(tv)
	var between: bool = game.state == game.State.ARMOURY
	var sub := "Wave %d cleared. Spend your glass, then deploy for the next one." % game.wave if between \
		else "Every gun must be bought in order. Upgrades go up to Mk IV."
	_title(tv, "Armoury", sub)
	top.add_child(Style.label("◆ %s glass" % Style.fmt(c.glass), 24, Style.GLASS))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 18)
	v.add_child(cols)
	var wl := VBoxContainer.new()
	wl.add_theme_constant_override("separation", 6)
	wl.custom_minimum_size.x = 700
	cols.add_child(wl)
	wl.add_child(Style.label("WEAPONS", 14, Style.DIM))
	for w in Campaign.WEAPONS:
		wl.add_child(_weapon_row(w))
	var gl := VBoxContainer.new()
	gl.add_theme_constant_override("separation", 6)
	gl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(gl)
	gl.add_child(Style.label("GEAR", 14, Style.DIM))
	for g in Campaign.GEAR:
		gl.add_child(_gear_row(g))
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 12)
	v.add_child(bottom)
	if between:
		var nw := _button("Deploy: wave %d  ▶" % (game.wave + 1), func(): next_wave.emit(), 300)
		bottom.add_child(nw)
		bottom.add_child(_button("Settings", func(): show_screen("settings", true), 180))
		bottom.add_child(_button("Quit to menu", func(): quit_to_menu.emit(), 180))
		nw.call_deferred("grab_focus")
	else:
		bottom.add_child(_button("Back", back, 200))


func _row_box(owned: bool) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Style.box(Color(0.07, 0.1, 0.16, 0.95) if owned else Color(0.06, 0.07, 0.1, 0.9),
		Color(0.24, 0.36, 0.6, 0.5) if owned else Color(0, 0, 0, 0), 6, 1, 12))
	return p


func _weapon_row(w: Dictionary) -> Control:
	var c = game.campaign
	var id: String = w.id
	var owned: bool = c.owned.has(id)
	var p := _row_box(owned)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	p.add_child(h)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 0)
	h.add_child(v)
	var s: Dictionary = c.stats(id) if owned else w
	var name := "%s  %s" % [w.name, "%s  ·  Lv %d" % [Campaign.tier_name(int(s.get("tier", 0))), int(s.level)] if owned else ""]
	v.add_child(Style.label(name, 18, Style.INK if owned else Style.DIM))
	var pellets := "%d×" % int(s.pellets) if int(s.pellets) > 1 else ""
	var res := "∞" if int(s.reserve) < 0 else str(s.reserve)
	var line := "%s%d dmg  ·  %.1f/s  ·  %d + %s rounds  ·  reload %.1fs%s" % [pellets, roundi(float(s.dmg)), float(s.rate),
		int(s.mag), res, float(s.reload), "  ·  pierces" if s.get("pierce", false) else ""]
	if s.get("beam", false):   # a held beam: show it per second, and the mag as seconds of beam
		line = "%d dmg/s beam  ·  %.1fs of charge + %s  ·  reload %.1fs  ·  pierces" % [roundi(float(s.dmg) * float(s.rate)),
			float(s.mag) / float(s.rate), "∞" if int(s.reserve) < 0 else "%.0fs" % (float(s.reserve) / float(s.rate)), float(s.reload)]
	v.add_child(Style.label(line, 13, Style.CYAN if owned else Color(Style.DIM, 0.7)))
	var d := Style.label(w.desc, 13, Style.DIM)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size.x = 460
	v.add_child(d)
	var b: Button
	if not owned:
		var prev_owned: bool = Campaign.weapon_index(id) == 0 or c.owned.has(Campaign.WEAPONS[Campaign.weapon_index(id) - 1].id)
		b = _button("Buy  ◆ %s" % Style.fmt(c.buy_cost(id)) if prev_owned else "Locked", func():
			if c.buy(id):
				audio.ui("buy")
				loadout_changed.emit()
				show_screen(screen)
			else:
				audio.ui("deny"), 180)
		b.disabled = not c.can_buy(id)
	elif int(c.owned[id]) < Campaign.MAX_TIER:
		b = _button("→ %s  ◆ %s" % [Campaign.tier_name(int(c.owned[id]) + 1), Style.fmt(c.upgrade_cost(id))], func():
			if c.upgrade(id):
				audio.ui("buy")
				loadout_changed.emit()
				show_screen(screen)
			else:
				audio.ui("deny"), 180)
		b.disabled = c.glass < c.upgrade_cost(id)
	else:
		b = _button("Fully upgraded", func(): pass, 180)
		b.disabled = true
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", 16)
	h.add_child(b)
	return p


func _gear_row(g: Dictionary) -> Control:
	var c = game.campaign
	var id: String = g.id
	var lvl: int = c.gear.get(id, 0)
	var p := _row_box(lvl > 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	p.add_child(v)
	var pips := ""
	for i in int(g.max):
		pips += "■" if i < lvl else "□"
	v.add_child(Style.label("%s  %s" % [g.name, pips], 17, Style.INK))
	var d := Style.label(g.desc, 13, Style.DIM)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size.x = 300
	v.add_child(d)
	var b: Button
	if lvl < int(g.max):
		b = _button("Buy  ◆ %s" % Style.fmt(c.gear_cost(id)), func():
			if c.buy_gear(id):
				audio.ui("buy")
				loadout_changed.emit()
				show_screen(screen)
			else:
				audio.ui("deny"), 160)
		b.disabled = c.glass < c.gear_cost(id)
	else:
		b = _button("Maxed", func(): pass, 160)
		b.disabled = true
	b.add_theme_font_size_override("font_size", 15)
	b.custom_minimum_size.y = 36
	b.size_flags_horizontal = Control.SIZE_SHRINK_END
	v.add_child(b)
	return p


# ------------------------------------------------------------------ pause and result

func _pause() -> void:
	var v := _panel(_page, 420, 0)
	_title(v, "Paused", "%s  ·  wave %d of %d" % [game.level_def().name, game.wave, game.level_def().waves])
	v.add_child(_spacer(4))
	v.add_child(_button("Resume", func(): resume.emit()))
	v.add_child(_button("Settings", func(): show_screen("settings", true)))
	v.add_child(_button("How to play", func(): show_screen("howto", true)))
	v.add_child(_button("Restart level", func(): restart.emit()))
	v.add_child(_button("Quit to menu", func(): quit_to_menu.emit()))
	v.add_child(_button("Quit to desktop", func(): show_screen("confirm_quit", true)))


func _result() -> void:
	var won: bool = result.get("won", false)
	var v := _panel(_page, 560, 0)
	var L: Dictionary = game.level_def()
	_title(v, ("%s sealed" % L.name) if won else "You fell",
		"The fracture closes. The Hive has one less way in." if won else "The Hive takes the %s. Spend your glass and go back in." % L.name)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 40)
	v.add_child(grid)
	for row in [["Waves survived", "%d of %d" % [result.get("waves", 0), L.waves]], ["Hive cleared", str(result.get("kills", 0))],
			["Headshots", str(result.get("heads", 0))], ["Accuracy", "%d%%" % result.get("accuracy", 0)],
			["Glass earned", "◆ %s" % Style.fmt(result.get("glass", 0))], ["Time", result.get("time", "")]]:
		grid.add_child(Style.label(row[0], 17, Style.DIM))
		grid.add_child(Style.label(row[1], 17, Style.INK))
	if won and result.get("unlocked", "") != "":
		v.add_child(Style.label("New fracture open: %s" % result.unlocked, 17, Style.HIVE))
	if won and result.get("finale", false):
		var f := Style.label("Every fracture in the city is sealed. The Sentinels hold the line. (Try Veteran difficulty.)", 17, Style.GOOD)
		f.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(f)
	v.add_child(_spacer(4))
	var idx: int = game.level_index
	if won and idx + 1 < Campaign.LEVELS.size():
		v.add_child(_button("Next fracture: %s" % Campaign.LEVELS[idx + 1].name, func(): play_level.emit(idx + 1)))
	v.add_child(_button("Retry %s" % L.name if not won else "Play again", func(): play_level.emit(idx)))
	v.add_child(_button("Armoury", func(): show_screen("armoury", true)))
	v.add_child(_button("Main menu", func(): quit_to_menu.emit()))


# ------------------------------------------------------------------ settings

func _settings() -> void:
	var v := _panel(_page, 900, 600)
	_title(v, "Settings")
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs.custom_minimum_size.y = 460
	v.add_child(tabs)
	tabs.add_child(_audio_tab())
	tabs.add_child(_video_tab())
	tabs.add_child(_controls_tab())
	tabs.add_child(_gameplay_tab())
	tabs.current_tab = _settings_tab
	tabs.tab_changed.connect(func(i):
		_settings_tab = i
		audio.ui("click"))
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 12)
	v.add_child(bottom)
	bottom.add_child(_button("Back", back, 200))
	bottom.add_child(_button("Reset this tab", func():
		var section: String = ["audio", "video", "controls", "gameplay"][_settings_tab]
		settings.reset_section(section)
		if section == "controls":
			settings.reset_section("bindings")
		for k in settings.data[section]:
			setting_changed.emit(section, k)
		settings.save_file()
		show_screen("settings"), 220))


func _tab(name: String) -> VBoxContainer:
	var s := ScrollContainer.new()
	s.name = name
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_theme_constant_override("margin_right", 16)
	s.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	m.add_child(v)
	return v


func _row(parent: Control, text: String, ctl: Control) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	var l := Style.label(text, 17, Style.INK)
	l.custom_minimum_size.x = 280
	h.add_child(l)
	ctl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(ctl)
	parent.add_child(h)


func _put(section: String, key: String, value: Variant) -> void:
	settings.set_value(section, key, value)
	setting_changed.emit(section, key)


func _slider(section: String, key: String, lo: float, hi: float, step: float, fmt := "%d%%") -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = float(settings.data[section][key])
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size.y = 24
	var l := Style.label(fmt % s.value, 16, Style.CYAN, HORIZONTAL_ALIGNMENT_RIGHT)
	l.custom_minimum_size.x = 70
	s.value_changed.connect(func(x: float):
		l.text = fmt % x
		_put(section, key, x)
		if section == "audio" and key != "music":
			audio.play("hit" if key != "ui" else "click", 1.0, -4.0))
	s.drag_ended.connect(func(_c): settings.save_file())
	h.add_child(s)
	h.add_child(l)
	return h


func _check(section: String, key: String) -> CheckButton:
	var c := CheckButton.new()
	c.button_pressed = bool(settings.data[section][key])
	c.text = "On" if c.button_pressed else "Off"
	c.toggled.connect(func(on: bool):
		c.text = "On" if on else "Off"
		audio.ui("click")
		_put(section, key, on)
		settings.save_file())
	return c


func _options(section: String, key: String, values: Array, names: Array) -> OptionButton:
	var o := OptionButton.new()
	for i in values.size():
		o.add_item(str(names[i]), i)
	o.selected = maxi(values.find(settings.data[section][key]), 0)
	o.item_selected.connect(func(i: int):
		audio.ui("click")
		_put(section, key, values[i])
		settings.save_file())
	return o


func _audio_tab() -> Control:
	var v := _tab("Audio")
	_row(v, "Master volume", _slider("audio", "master", 0, 100, 1))
	_row(v, "Music", _slider("audio", "music", 0, 100, 1))
	_row(v, "Sound effects", _slider("audio", "sfx", 0, 100, 1))
	_row(v, "Interface sounds", _slider("audio", "ui", 0, 100, 1))
	v.add_child(Style.label("Set a slider to 0 to mute that channel.", 14, Style.DIM))
	return v.get_parent().get_parent()


func _video_tab() -> Control:
	var v := _tab("Video")
	_row(v, "Window", _options("video", "window", Settings.WINDOW_MODES.keys(), Settings.WINDOW_MODES.values()))
	_row(v, "Resolution (windowed)", _options("video", "resolution", Settings.RESOLUTIONS, Settings.RESOLUTIONS))
	_row(v, "V-sync", _check("video", "vsync"))
	var caps: Array = Settings.FPS_CAPS.map(func(x): return "Unlimited" if x == 0 else "%d fps" % x)
	_row(v, "Frame rate limit", _options("video", "max_fps", Settings.FPS_CAPS, caps))
	_row(v, "Render scale", _slider("video", "render_scale", 50, 100, 5))
	_row(v, "Anti-aliasing", _options("video", "aa", Settings.AA_MODES.keys(), Settings.AA_MODES.values()))
	_row(v, "Shadows", _options("video", "shadows", Settings.SHADOW_MODES.keys(), Settings.SHADOW_MODES.values()))
	_row(v, "Enemy models", _options("video", "enemy_models", Settings.ENEMY_MODELS.keys(), Settings.ENEMY_MODELS.values()))
	_row(v, "Gun models", _options("video", "gun_models", Settings.GUN_MODELS.keys(), Settings.GUN_MODELS.values()))
	_row(v, "Brightness", _slider("video", "brightness", 60, 160, 5))
	_row(v, "Field of view", _slider("video", "fov", 60, 110, 1, "%d°"))
	_row(v, "Show FPS counter", _check("video", "show_fps"))
	v.add_child(Style.label("Render scale below 100%% uses AMD FSR on the Forward+ renderer.", 14, Style.DIM))
	return v.get_parent().get_parent()


func _controls_tab() -> Control:
	var v := _tab("Controls")
	_row(v, "Mouse sensitivity", _slider("controls", "sensitivity", 0.1, 4.0, 0.05, "%.2f"))
	_row(v, "Aiming sensitivity", _slider("controls", "aim_sensitivity", 0.2, 1.5, 0.05, "×%.2f"))
	_row(v, "Invert vertical look", _check("controls", "invert_y"))
	_row(v, "Toggle aim (instead of hold)", _check("controls", "toggle_aim"))
	v.add_child(_spacer(4))
	v.add_child(Style.label("KEY BINDINGS  ·  click a binding, then press a key or mouse button (Esc cancels)", 14, Style.DIM))
	for a in Settings.ACTIONS:
		var action: String = a[0]
		var codes: Array = settings.bindings.get(action, [])
		var label := Settings.code_name(str(codes[0])) if not codes.is_empty() else "unbound"
		if _capturing == action:
			label = "press a key…"
		var b := _button(label, func():
			_capturing = action
			show_screen("settings"), 220)
		b.custom_minimum_size.y = 34
		b.add_theme_font_size_override("font_size", 16)
		if codes.is_empty():
			b.add_theme_color_override("font_color", Style.BAD)
		_row(v, a[1], b)
	return v.get_parent().get_parent()


func _gameplay_tab() -> Control:
	var v := _tab("Gameplay")
	var diffs: Array = Campaign.DIFFICULTY.keys()
	var dn: Array = diffs.map(func(k): return Campaign.DIFFICULTY[k].name)
	_row(v, "Difficulty", _options("gameplay", "difficulty", diffs, dn))
	v.add_child(Style.label("Recruit: weaker, fewer Hive.  Veteran: tougher, hits harder, more of them. Takes effect on the next deploy.", 14, Style.DIM))
	_row(v, "Head bob", _check("gameplay", "head_bob"))
	_row(v, "Reduce motion (no camera dip on a dodge)", _check("gameplay", "reduce_motion"))
	_row(v, "Screen shake", _slider("gameplay", "shake", 0, 150, 5))
	var cols: Array = Settings.CROSSHAIRS.keys()
	_row(v, "Crosshair colour", _options("gameplay", "crosshair", cols, cols.map(func(k): return str(k).capitalize())))
	_row(v, "Crosshair size", _slider("gameplay", "crosshair_size", 50, 200, 5))
	return v.get_parent().get_parent()
