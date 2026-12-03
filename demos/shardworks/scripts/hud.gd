## Everything on screen that isn't the 3D world: counters, the foundry shop,
## contracts, toasts, the menu. Built in code. Reads the economy; sends the
## player's choices back as signals.
extends CanvasLayer

const Economy := preload("res://scripts/economy.gd")

signal buy(id: String, n: int)
signal buy_turret
signal buy_upgrade(id: String)
signal accept_contract
signal seal
signal reset
signal mute_toggled(muted: bool)

const CYAN := Color("6fd8ff")
const BLUE := Color("3d8bff")
const VIOLET := Color("b36cff")
const GOLD := Color("ffd060")
const RED := Color("ff6b8e")
const MUTED := Color(0.62, 0.66, 0.75)

var bold: Font = load("res://fonts/Inter-Bold.otf")
var e   # the economy, set in setup

var root: Control
var glass_label: Label
var rate_label: Label
var combo_bar: ProgressBar
var combo_label: Label
var buffs: VBoxContainer
var toasts: VBoxContainer
var rows := {}           # key -> {button, name, sub, cost, rate, kind, id}
var mode := 1            # buy x1, x10, or 0 = max
var mode_buttons := {}
var medal_label: Label
var contract_panel: PanelContainer
var contract_title: Label
var contract_text: Label
var contract_bar: ProgressBar
var contract_button: Button
var seal_button: Button
var hint: Label
var menu: Control
var stats_label: Label
var mute_button: Button
var popup: Control
var popup_text: Label
var popup_ok: Button
var popup_cancel: Button
var _popup_action := Callable()
var _row_timer := 0.0
var _t := 0.0


func setup(economy) -> void:
	e = economy
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = _theme()
	add_child(root)
	_build_counter()
	_build_shop()
	_build_contract()
	_build_centre()
	_build_menu()
	_build_popup()


# ------------------------------------------------------------------ look

func _panel_style(alpha := 0.86, border := Color(CYAN, 0.25)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.04, 0.05, 0.08, alpha)
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(8)
	s.set_content_margin_all(12)
	return s


func _theme() -> Theme:
	var t := Theme.new()
	t.default_font = load("res://fonts/Inter-Regular.otf")
	t.default_font_size = 15
	t.set_stylebox("panel", "PanelContainer", _panel_style())
	var b := func(bg: Color, border: Color) -> StyleBoxFlat:
		var s := StyleBoxFlat.new()
		s.bg_color = bg
		s.border_color = border
		s.set_border_width_all(1)
		s.set_corner_radius_all(6)
		s.content_margin_left = 10
		s.content_margin_right = 10
		s.content_margin_top = 6
		s.content_margin_bottom = 6
		return s
	t.set_stylebox("normal", "Button", b.call(Color(0.09, 0.11, 0.16, 0.95), Color(CYAN, 0.25)))
	t.set_stylebox("hover", "Button", b.call(Color(0.12, 0.16, 0.24, 0.98), Color(CYAN, 0.7)))
	t.set_stylebox("pressed", "Button", b.call(Color(0.16, 0.22, 0.34, 1.0), CYAN))
	t.set_stylebox("disabled", "Button", b.call(Color(0.07, 0.08, 0.11, 0.9), Color(1, 1, 1, 0.06)))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", Color(0.9, 0.94, 1.0))
	t.set_color("font_disabled_color", "Button", Color(0.5, 0.53, 0.6))
	t.set_color("font_color", "Label", Color(0.9, 0.93, 1.0))
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.08)
	bg.set_corner_radius_all(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = CYAN
	fill.set_corner_radius_all(3)
	t.set_stylebox("background", "ProgressBar", bg)
	t.set_stylebox("fill", "ProgressBar", fill)
	t.set_constant("outline_size", "Label", 0)
	return t


func _label(text := "", size := 15, color := Color(0.9, 0.93, 1.0), is_bold := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if is_bold:
		l.add_theme_font_override("font", bold)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


# ------------------------------------------------------------------ parts

func _build_counter() -> void:
	var p := PanelContainer.new()
	p.position = Vector2(16, 16)
	p.custom_minimum_size = Vector2(300, 0)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	p.add_child(v)
	v.add_child(_label("HARD-LIGHT GLASS", 12, MUTED, true))
	glass_label = _label("0", 40, Color.WHITE, true)
	v.add_child(glass_label)
	rate_label = _label("", 15, CYAN)
	v.add_child(rate_label)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	v.add_child(h)
	combo_bar = ProgressBar.new()
	combo_bar.show_percentage = false
	combo_bar.custom_minimum_size = Vector2(170, 6)
	combo_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	combo_bar.max_value = 20
	combo_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(combo_bar)
	combo_label = _label("", 13, MUTED)
	h.add_child(combo_label)


func _build_shop() -> void:
	var p := PanelContainer.new()
	p.anchor_left = 1.0
	p.anchor_right = 1.0
	p.anchor_bottom = 1.0
	p.offset_left = -396
	p.offset_right = -16
	p.offset_top = 16
	p.offset_bottom = -16
	root.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_child(_label("THE FOUNDRY", 18, Color.WHITE, true))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(spacer)
	for m in [1, 10, 0]:
		var b := Button.new()
		b.text = "x%d" % m if m > 0 else "max"
		b.toggle_mode = true
		b.button_pressed = m == 1
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 13)
		b.pressed.connect(_set_mode.bind(m))
		head.add_child(b)
		mode_buttons[m] = b
	medal_label = _label("", 13, GOLD)
	v.add_child(medal_label)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)
	list.add_child(_label("MACHINES", 12, MUTED, true))
	for m in Economy.MACHINES:
		_row(list, "m:" + m.id, "machine", m.id)
	list.add_child(_label("DEFENCE", 12, MUTED, true))
	_row(list, "turret", "turret", "")
	var up_head := _label("UPGRADES", 12, MUTED, true)
	up_head.name = "UpHead"
	list.add_child(up_head)
	for u in Economy.UPGRADES:
		_row(list, "u:" + u.id, "upgrade", u.id)
	rows["_uphead"] = {"button": up_head}


func _row(list: VBoxContainer, key: String, kind: String, id: String) -> void:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 58)
	b.focus_mode = Control.FOCUS_NONE
	b.clip_contents = true
	list.add_child(b)
	var h := HBoxContainer.new()
	h.set_anchors_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 10
	h.offset_right = -10
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(h)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_theme_constant_override("separation", 0)
	h.add_child(left)
	var name := _label("", 15, Color.WHITE, true)
	left.add_child(name)
	var sub := _label("", 12, MUTED)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.custom_minimum_size = Vector2(200, 0)
	left.add_child(sub)
	var right := VBoxContainer.new()
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.add_theme_constant_override("separation", 0)
	h.add_child(right)
	var cost := _label("", 15, CYAN, true)
	cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(cost)
	var rate := _label("", 12, MUTED)
	rate.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(rate)
	b.pressed.connect(_on_row.bind(kind, id))
	rows[key] = {"button": b, "name": name, "sub": sub, "cost": cost, "rate": rate, "kind": kind, "id": id}


func _build_contract() -> void:
	contract_panel = PanelContainer.new()
	contract_panel.anchor_top = 1.0
	contract_panel.anchor_bottom = 1.0
	contract_panel.offset_left = 16
	contract_panel.offset_right = 356
	contract_panel.offset_bottom = -16
	contract_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	contract_panel.add_theme_stylebox_override("panel", _panel_style(0.9, Color(GOLD, 0.5)))
	contract_panel.visible = false
	root.add_child(contract_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	contract_panel.add_child(v)
	v.add_child(_label("SENTINEL CONTRACT", 11, GOLD, true))
	contract_title = _label("", 17, Color.WHITE, true)
	v.add_child(contract_title)
	contract_text = _label("", 13, Color(0.8, 0.84, 0.92))
	contract_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	contract_text.custom_minimum_size = Vector2(310, 0)
	v.add_child(contract_text)
	contract_bar = ProgressBar.new()
	contract_bar.show_percentage = false
	contract_bar.custom_minimum_size = Vector2(0, 8)
	contract_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := StyleBoxFlat.new()
	fill.bg_color = GOLD
	fill.set_corner_radius_all(3)
	contract_bar.add_theme_stylebox_override("fill", fill)
	v.add_child(contract_bar)
	contract_button = Button.new()
	contract_button.focus_mode = Control.FOCUS_NONE
	contract_button.pressed.connect(func(): accept_contract.emit())
	v.add_child(contract_button)


func _build_centre() -> void:
	var top := VBoxContainer.new()
	top.anchor_left = 0.5
	top.anchor_right = 0.5
	top.offset_left = -330
	top.offset_right = 130
	top.offset_top = 16
	top.alignment = BoxContainer.ALIGNMENT_BEGIN
	top.add_theme_constant_override("separation", 6)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top)
	buffs = VBoxContainer.new()
	buffs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(buffs)
	toasts = VBoxContainer.new()
	toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toasts.add_theme_constant_override("separation", 4)
	top.add_child(toasts)
	hint = _label("", 20, Color.WHITE, true)
	hint.anchor_left = 0.5
	hint.anchor_right = 0.5
	hint.anchor_top = 1.0
	hint.anchor_bottom = 1.0
	hint.offset_left = -270   # between the contract card and the shop
	hint.offset_right = 230
	hint.offset_top = -86
	hint.offset_bottom = -26
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	hint.add_theme_constant_override("outline_size", 8)
	root.add_child(hint)
	seal_button = Button.new()
	seal_button.anchor_left = 0.5
	seal_button.anchor_right = 0.5
	seal_button.anchor_top = 1.0
	seal_button.anchor_bottom = 1.0
	seal_button.offset_left = -250
	seal_button.offset_right = 210
	seal_button.offset_top = -142
	seal_button.offset_bottom = -96
	seal_button.add_theme_font_override("font", bold)
	seal_button.add_theme_font_size_override("font_size", 16)
	seal_button.add_theme_color_override("font_color", GOLD)
	seal_button.focus_mode = Control.FOCUS_NONE
	seal_button.visible = false
	seal_button.pressed.connect(_ask_seal)
	root.add_child(seal_button)


func _build_menu() -> void:
	menu = ColorRect.new()
	(menu as ColorRect).color = Color(0, 0, 0, 0.6)
	menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu.visible = false
	root.add_child(menu)
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu.add_child(c)
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(420, 0)
	c.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	v.add_child(_label("SHARDWORKS", 26, Color.WHITE, true))
	stats_label = _label("", 14, Color(0.8, 0.84, 0.92))
	v.add_child(stats_label)
	var help := _label("Click the shard to cut glass. Click a glowing pad, or a row in the foundry list, to buy.\nClick broodlings to smash them before they crack your machines; click a cracked machine to repair it.\nGold flares are worth catching. Right-drag to look around, wheel to zoom. Space also cuts.", 13, MUTED)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.custom_minimum_size = Vector2(390, 0)
	v.add_child(help)
	var resume := Button.new()
	resume.text = "Back to the foundry"
	resume.pressed.connect(func(): menu.visible = false)
	v.add_child(resume)
	mute_button = Button.new()
	mute_button.text = "Sound: on"
	mute_button.pressed.connect(func():
		var m := mute_button.text.ends_with("on")
		mute_button.text = "Sound: off" if m else "Sound: on"
		mute_toggled.emit(m))
	v.add_child(mute_button)
	var wipe := Button.new()
	wipe.text = "Start over (erase progress)"
	wipe.pressed.connect(func(): ask("Erase everything, commendations included, and start a new foundry?", "Erase", func(): reset.emit()))
	v.add_child(wipe)
	var quit := Button.new()
	quit.text = "Save and quit"
	quit.pressed.connect(func(): get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST))
	v.add_child(quit)


func _build_popup() -> void:
	popup = ColorRect.new()
	(popup as ColorRect).color = Color(0, 0, 0, 0.55)
	popup.set_anchors_preset(Control.PRESET_FULL_RECT)
	popup.visible = false
	root.add_child(popup)
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	popup.add_child(c)
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(440, 0)
	p.add_theme_stylebox_override("panel", _panel_style(0.95, Color(GOLD, 0.6)))
	c.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	p.add_child(v)
	popup_text = _label("", 16, Color.WHITE)
	popup_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	popup_text.custom_minimum_size = Vector2(410, 0)
	v.add_child(popup_text)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_END
	h.add_theme_constant_override("separation", 8)
	v.add_child(h)
	popup_cancel = Button.new()
	popup_cancel.text = "Not yet"
	popup_cancel.pressed.connect(func(): popup.visible = false)
	h.add_child(popup_cancel)
	popup_ok = Button.new()
	popup_ok.pressed.connect(func():
		popup.visible = false
		if _popup_action.is_valid():
			_popup_action.call())
	h.add_child(popup_ok)


# ------------------------------------------------------------------ actions

func _set_mode(m: int) -> void:
	mode = m
	for k in mode_buttons:
		mode_buttons[k].button_pressed = k == m
	_row_timer = 0.0


func _buy_count(id: String) -> int:
	if mode == 0:
		return maxi(e.affordable(id), 1)
	return mode


func _on_row(kind: String, id: String) -> void:
	match kind:
		"machine":
			buy.emit(id, _buy_count(id))
		"turret":
			buy_turret.emit()
		"upgrade":
			buy_upgrade.emit(id)
	_row_timer = 0.0


func _ask_seal() -> void:
	ask("Seal the fracture?\n\nYour machines, turrets, upgrades and glass go into the seal. You keep your commendations, and gain %d more: every machine and every click works %d%% better, for good.\n\nThe fracture will open again. It always does." % [e.seal_gain(), 10 * (e.commendations + e.seal_gain())],
		"Seal it", func(): seal.emit())


func ask(text: String, ok: String, action: Callable) -> void:
	popup_text.text = text
	popup_ok.text = ok
	popup_cancel.visible = true
	_popup_action = action
	popup.visible = true


func tell(text: String) -> void:
	popup_text.text = text
	popup_ok.text = "Back to work"
	popup_cancel.visible = false
	_popup_action = Callable()
	popup.visible = true


func toggle_menu() -> void:
	if popup.visible:
		popup.visible = false
		return
	menu.visible = not menu.visible


func is_blocking() -> bool:
	return menu.visible or popup.visible


func toast(text: String, kind := "info") -> void:
	var p := PanelContainer.new()
	var border: Color = {"good": CYAN, "bad": RED, "big": GOLD}.get(kind, Color(1, 1, 1, 0.3))
	var st := _panel_style(0.88, Color(border, 0.7))
	st.set_content_margin_all(8)
	p.add_theme_stylebox_override("panel", st)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := _label(text, 15 if kind != "big" else 17, Color.WHITE, kind == "big")
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(440, 0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	p.set_meta("age", 0.0)
	toasts.add_child(p)
	while toasts.get_child_count() > 4:
		var old := toasts.get_child(0)
		toasts.remove_child(old)
		old.queue_free()


# ------------------------------------------------------------------ per frame

func refresh(dt: float) -> void:
	_t += dt
	glass_label.text = Economy.fmt(e.glass)
	rate_label.text = "%s glass/s   ·   %s per click" % [Economy.fmt(e.gps()), Economy.fmt(e.click_value())]
	combo_bar.value = e.combo
	combo_label.text = "combo x%.2f" % (1.0 + e.combo * 0.05) if e.combo > 0 else "click fast to build a combo"
	_refresh_buffs()
	for c in toasts.get_children():
		var age: float = c.get_meta("age") + dt
		c.set_meta("age", age)
		c.modulate.a = clampf(5.0 - age, 0.0, 1.0)
		if age > 5.0:
			c.queue_free()
	_refresh_contract()
	seal_button.visible = e.can_seal()
	if seal_button.visible:
		seal_button.text = "Seal the fracture  (+%d commendations)" % e.seal_gain()
		seal_button.modulate.a = 0.85 + 0.15 * sin(_t * 4.0)
	_refresh_hint()
	if menu.visible:
		stats_label.text = "Glass this run: %s\nGlass all time: %s\nCommendations: %d (+%d%%), fractures sealed: %d\nClicks: %d, clean cuts: %d, best combo: %d\nBroodlings smashed: %d, surges: %d\nContracts done: %d, flares caught: %d\nTime at the foundry: %s" % [
			Economy.fmt(e.lifetime), Economy.fmt(e.all_time), e.commendations, 10 * e.commendations, e.seals,
			e.stats.clicks, e.stats.crits, e.stats.best_combo, e.stats.kills, e.stats.surges,
			e.stats.contracts, e.stats.flares, Economy.fmt_time(e.play_time)]
	_row_timer -= dt
	if _row_timer <= 0.0:
		_row_timer = 0.1
		_refresh_rows()


func _refresh_buffs() -> void:
	var lines: Array[Array] = []
	if e.frenzy > 0.0:
		lines.append(["BEACON FRENZY  x7  ·  %ds" % ceili(e.frenzy), GOLD])
	if e.rush > 0.0:
		lines.append(["COMMISSION RUSH  x2  ·  %ds" % ceili(e.rush), CYAN])
	if e.surge_left > 0 or not e.crawlers.is_empty():
		lines.append(["SURGE  ·  %s" % _brood(e.surge_left + e.crawlers.size()), RED])
	elif e.surge_warn:
		lines.append(["THE FRACTURE IS STIRRING", RED])
	while buffs.get_child_count() < lines.size():
		var l := _label("", 18, Color.WHITE, true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		l.add_theme_constant_override("outline_size", 8)
		buffs.add_child(l)
	for i in buffs.get_child_count():
		var l: Label = buffs.get_child(i)
		l.visible = i < lines.size()
		if l.visible:
			l.text = lines[i][0]
			l.add_theme_color_override("font_color", lines[i][1])


static func _brood(n: int) -> String:
	return "1 broodling" if n == 1 else "%d broodlings" % n


func _refresh_contract() -> void:
	var st: String = e.contract.get("state", "")
	contract_panel.visible = st != ""
	if st == "":
		return
	var c: Dictionary = e.contract
	contract_title.text = c.title
	contract_text.text = c.text
	if st == "offered":
		contract_button.visible = true
		contract_button.text = "Take the contract  (%ds)" % ceili(c.offer)
		contract_bar.visible = false
	else:
		contract_button.visible = false
		contract_bar.visible = true
		if c.kind == "hold":
			contract_bar.max_value = 1.0
			contract_bar.value = 1.0
			contract_text.text = "Don't let a single machine crack. %s left." % _brood(e.surge_left + e.crawlers.size())
		else:
			contract_bar.max_value = c.goal
			contract_bar.value = c.progress
			contract_text.text = "%s / %s   ·   %ds left" % [Economy.fmt(c.progress), Economy.fmt(c.goal), ceili(c.ttl)]


func _refresh_hint() -> void:
	var text := ""
	if e.stats.clicks < 12 and e.lifetime < 15.0:
		text = "Click the shard to cut glass"
	elif e.owned_total() == 0:
		text = "Buy a Hand cutter: click its glowing pad, or the list on the right"
	elif e.surge_left > 0 or not e.crawlers.is_empty():
		var any := false
		for m in Economy.MACHINES:
			if e.cracked[m.id] > 0:
				any = true
		text = "Click the broodlings to smash them" + ("  ·  click cracked machines to repair them" if any else "")
	else:
		for m in Economy.MACHINES:
			if e.cracked[m.id] > 0:
				text = "Click the cracked %s to repair it" % Economy.machine(m.id).name
				break
	hint.text = text
	hint.modulate.a = 0.75 + 0.25 * sin(_t * 3.0)


func _refresh_rows() -> void:
	medal_label.visible = e.commendations > 0
	medal_label.text = "★ %d commendations  ·  everything +%d%%" % [e.commendations, 10 * e.commendations]
	var any_up := false
	for key in rows:
		var r: Dictionary = rows[key]
		if not r.has("kind"):
			continue
		var b: Button = r.button
		match r.kind:
			"machine":
				var id: String = r.id
				var m := Economy.machine(id)
				b.visible = e.unlocked(id)
				if not b.visible:
					continue
				var n := _buy_count(id)
				var c: float = e.cost(id, n)
				var owned: int = e.counts[id]
				r.name.text = "%s%s" % [m.name, "  ·  %d" % owned if owned > 0 else ""]
				r.sub.text = m.desc if owned == 0 else "%s glass/s from these%s" % [Economy.fmt(e.machine_rate(id) * e.prestige_mult()), "  ·  %d cracked" % e.cracked[id] if e.cracked[id] > 0 else ""]
				r.cost.text = ("x%d  " % n if n > 1 else "") + Economy.fmt(c)
				r.rate.text = "+%s/s each" % Economy.fmt(float(m.rate) * e.machine_mult(id) * e.prestige_mult())
				_afford(b, r, e.glass >= c)
			"turret":
				var full: bool = e.turrets >= Economy.TURRET_PADS.size()
				b.visible = e.stats.surges > 0 or e.owned_total() >= 3
				r.name.text = "Beacon turret%s" % ("  ·  %d/4" % e.turrets if e.turrets > 0 else "")
				r.sub.text = "Shoots broodlings near it with a Beacon beam."
				r.cost.text = "built" if full else Economy.fmt(e.turret_cost())
				r.rate.text = "defence"
				_afford(b, r, not full and e.glass >= e.turret_cost())
			"upgrade":
				var u: Dictionary = {}
				for x in Economy.UPGRADES:
					if x.id == r.id:
						u = x
				b.visible = e.upgrade_visible(u)
				if b.visible:
					any_up = true
					r.name.text = u.name
					r.sub.text = u.desc
					r.cost.text = Economy.fmt(u.cost)
					r.rate.text = "upgrade"
					_afford(b, r, e.glass >= float(u.cost))
	rows["_uphead"].button.visible = any_up


func _afford(b: Button, r: Dictionary, ok: bool) -> void:
	b.modulate = Color.WHITE if ok else Color(1, 1, 1, 0.55)
	r.cost.add_theme_color_override("font_color", CYAN if ok else Color(0.6, 0.62, 0.7))
