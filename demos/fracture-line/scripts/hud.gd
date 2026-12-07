## In-game heads-up display: crosshair and hit markers, health, pulse, ammo,
## the wave counter, glass, the Apex's health bar, banners and the damage vignette.
extends CanvasLayer

const Style := preload("res://scripts/style.gd")
const Campaign := preload("res://scripts/campaign.gd")

var game
var settings
var root: Control
var _canvas: Control
var _hp_label: Label
var _pulse_label: Label
var _weapon_label: Label
var _ammo_label: Label
var _reserve_label: Label
var _wave_label: Label
var _left_label: Label
var _glass_label: Label
var _fps_label: Label
var _banner: Label
var _sub_banner: Label
var _hint: Label
var _boss_name: Label
var _feed: VBoxContainer
var _vignette: TextureRect
var _banner_t := 0.0
var _hint_t := 0.0
var _hit_t := 0.0
var _hit_head := false
var _kill_t := 0.0
var _hurt := 0.0
var _hurt_dirs: Array = []   # [angle, time]
var _glass_shown := 0.0
var boss_hp := -1.0          # 0..1, below 0 hides the bar


func setup(g, s) -> void:
	game = g
	settings = s
	layer = 5
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = Style.make_theme()
	add_child(root)
	_vignette = TextureRect.new()
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.stretch_mode = TextureRect.STRETCH_SCALE
	var g2 := GradientTexture2D.new()
	g2.fill = GradientTexture2D.FILL_RADIAL
	g2.fill_from = Vector2(0.5, 0.5)
	g2.fill_to = Vector2(1.05, 1.05)
	var grad := Gradient.new()
	grad.set_color(0, Color(0.8, 0.0, 0.05, 0.0))
	grad.set_color(1, Color(0.8, 0.0, 0.05, 0.9))
	grad.add_point(0.55, Color(0.8, 0.0, 0.05, 0.0))
	g2.gradient = grad
	_vignette.texture = g2
	_vignette.modulate.a = 0.0
	root.add_child(_vignette)
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_canvas)
	root.add_child(_canvas)
	# bottom left: health and pulse
	_hp_label = _at(Style.outlined(Style.label("100", 30)), Vector2(40, -112), Control.PRESET_BOTTOM_LEFT)
	_pulse_label = _at(Style.outlined(Style.label("", 15, Style.CYAN)), Vector2(40, -44), Control.PRESET_BOTTOM_LEFT)
	# bottom right: weapon and ammo
	_weapon_label = _at(Style.outlined(Style.label("", 16, Style.DIM, HORIZONTAL_ALIGNMENT_RIGHT)), Vector2(-440, -132), Control.PRESET_BOTTOM_RIGHT)
	_weapon_label.size.x = 400
	_ammo_label = _at(Style.outlined(Style.label("6", 46, Style.INK, HORIZONTAL_ALIGNMENT_RIGHT)), Vector2(-440, -104), Control.PRESET_BOTTOM_RIGHT)
	_ammo_label.size.x = 300
	_reserve_label = _at(Style.outlined(Style.label("/ ∞", 22, Style.DIM)), Vector2(-132, -84), Control.PRESET_BOTTOM_RIGHT)
	# top: wave and enemies left
	_wave_label = _at(Style.outlined(Style.label("", 22, Style.INK, HORIZONTAL_ALIGNMENT_CENTER)), Vector2(-300, 18), Control.PRESET_CENTER_TOP)
	_wave_label.size.x = 600
	_left_label = _at(Style.outlined(Style.label("", 15, Style.HIVE, HORIZONTAL_ALIGNMENT_CENTER)), Vector2(-300, 50), Control.PRESET_CENTER_TOP)
	_left_label.size.x = 600
	_glass_label = _at(Style.outlined(Style.label("", 22, Style.GLASS, HORIZONTAL_ALIGNMENT_RIGHT)), Vector2(-340, 18), Control.PRESET_TOP_RIGHT)
	_glass_label.size.x = 310
	_fps_label = _at(Style.outlined(Style.label("", 14, Style.DIM)), Vector2(14, 10), Control.PRESET_TOP_LEFT)
	_boss_name = _at(Style.outlined(Style.label("THE APEX", 16, Style.HIVE, HORIZONTAL_ALIGNMENT_CENTER)), Vector2(-300, 76), Control.PRESET_CENTER_TOP)
	_boss_name.size.x = 600
	_boss_name.visible = false
	# centre: banners
	_banner = _at(Style.outlined(Style.label("", 54, Style.INK, HORIZONTAL_ALIGNMENT_CENTER), 8), Vector2(-500, -190), Control.PRESET_CENTER)
	_banner.size.x = 1000
	_sub_banner = _at(Style.outlined(Style.label("", 20, Style.CYAN, HORIZONTAL_ALIGNMENT_CENTER)), Vector2(-500, -120), Control.PRESET_CENTER)
	_sub_banner.size.x = 1000
	_hint = _at(Style.outlined(Style.label("", 16, Style.INK, HORIZONTAL_ALIGNMENT_CENTER)), Vector2(-500, -190), Control.PRESET_CENTER_BOTTOM)
	_hint.size.x = 1000
	_feed = VBoxContainer.new()
	_feed.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_feed.position = Vector2(-260, -40)
	_feed.size = Vector2(230, 200)
	_feed.alignment = BoxContainer.ALIGNMENT_BEGIN
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_feed)


func _at(c: Label, pos: Vector2, preset: int) -> Label:
	c.set_anchors_preset(preset)
	c.position = pos
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(c)
	return c


func banner(text: String, sub := "", time := 2.6) -> void:
	_banner.text = text
	_sub_banner.text = sub
	_banner_t = time


func hint(text: String, time := 8.0) -> void:
	_hint.text = text
	_hint_t = time


var _perfect_t := 0.0


## A perfect dodge: a cyan flash of the word, and the Phase Cut prompt while its window is open.
func perfect() -> void:
	_perfect_t = 0.6


func hit(headshot: bool, kill: bool) -> void:
	_hit_t = 0.14
	_hit_head = headshot
	if kill:
		_kill_t = 0.25


func hurt(amount: float, from_angle: float) -> void:
	_hurt = minf(_hurt + amount / 40.0, 1.0)
	_hurt_dirs.append([from_angle, 1.2])
	if _hurt_dirs.size() > 6:
		_hurt_dirs.pop_front()


func feed(text: String, color := Style.GLASS) -> void:
	var l := Style.outlined(Style.label(text, 15, color, HORIZONTAL_ALIGNMENT_RIGHT), 4)
	l.size_flags_horizontal = Control.SIZE_FILL
	_feed.add_child(l)
	var tw := l.create_tween()
	tw.tween_interval(2.2)
	tw.tween_property(l, "modulate:a", 0.0, 0.6)
	tw.tween_callback(l.queue_free)
	while _feed.get_child_count() > 6:
		var old := _feed.get_child(0)
		_feed.remove_child(old)
		old.queue_free()


func refresh(dt: float) -> void:
	var p = game.player
	if p == null:
		root.visible = false
		return
	root.visible = true
	var a = p.arsenal
	var s: Dictionary = a.current_stats()
	var id: String = a.current()
	_hp_label.text = "%d" % ceilf(p.hp)
	_hp_label.add_theme_color_override("font_color", Style.BAD if p.hp < p.max_hp * 0.3 else Style.INK)
	_pulse_label.text = "HARD-LIGHT PULSE  [%s]  READY" % _key("pulse") if p.pulse_cd <= 0.0 else "PULSE  %ds" % ceilf(p.pulse_cd)
	_pulse_label.add_theme_color_override("font_color", Style.CYAN if p.pulse_cd <= 0.0 else Style.DIM)
	_weapon_label.text = "%s  ·  %s  ·  Lv %d%s" % [s.name, Campaign.tier_name(int(s.tier)), int(s.level),
		"" if int(s.level) >= Campaign.MAX_LEVEL else "  (%d%%)" % int(game.campaign.level_progress(id) * 100.0)]
	_ammo_label.text = str(a.ammo[id])
	_ammo_label.add_theme_color_override("font_color", Style.BAD if a.ammo[id] <= int(s.mag) / 5 else Style.INK)
	var res: int = a.reserve[id]
	_reserve_label.text = "/ ∞" if res < 0 else "/ %d" % res
	if a.reloading() > 0.0:
		_reserve_label.text = "reloading"
	if p.sword_out():
		var sid := Campaign.MELEE_ID
		var lv: int = game.campaign.level_of(sid)
		_weapon_label.text = "%s  ·  Lv %d%s" % [Campaign.MELEE.name, lv,
			"" if lv >= Campaign.MAX_LEVEL else "  (%d%%)" % int(game.campaign.level_progress(sid) * 100.0)]
		_ammo_label.text = "PHASE CUT" if p.sword.phase_window > 0.0 else ("COMBO %d" % (p.sword.combo + 1) if p.sword._combo_t > 0.0 else "")
		_ammo_label.add_theme_color_override("font_color", Style.CYAN)
		_reserve_label.text = ""
	_perfect_t = maxf(_perfect_t - dt, 0.0)
	_glass_shown = lerpf(_glass_shown, float(game.campaign.glass), minf(dt * 8.0, 1.0))
	if absf(_glass_shown - game.campaign.glass) < 1.0:
		_glass_shown = game.campaign.glass
	_glass_label.text = "◆ %s glass" % Style.fmt(int(round(_glass_shown)))
	_wave_label.text = game.wave_text()
	_left_label.text = game.left_text()
	_fps_label.visible = settings.data.video.show_fps
	_fps_label.text = "%d fps" % Engine.get_frames_per_second()
	_boss_name.visible = boss_hp >= 0.0
	_banner_t -= dt
	_banner.modulate.a = clampf(_banner_t * 1.5, 0.0, 1.0)
	_sub_banner.modulate.a = _banner.modulate.a
	_hint_t -= dt
	_hint.modulate.a = clampf(_hint_t, 0.0, 1.0)
	_hit_t = maxf(_hit_t - dt, 0.0)
	_kill_t = maxf(_kill_t - dt, 0.0)
	_hurt = maxf(_hurt - dt * 0.8, 0.0)
	var low := 0.0
	if p.hp < p.max_hp * 0.3 and p.alive:
		low = 0.25 + 0.15 * sin(Time.get_ticks_msec() / 160.0)
	if not p.alive:
		low = 0.8
	_vignette.modulate.a = clampf(maxf(_hurt, low), 0.0, 1.0)
	for d in _hurt_dirs:
		d[1] -= dt
	_hurt_dirs = _hurt_dirs.filter(func(d): return d[1] > 0.0)
	_canvas.queue_redraw()


func _key(action: String) -> String:
	var codes: Array = settings.bindings.get(action, [])
	return settings.code_name(str(codes[0])) if not codes.is_empty() else "?"


func _draw_canvas() -> void:
	var p = game.player
	if p == null:
		return
	var vs := _canvas.size
	var c := vs / 2.0
	var a = p.arsenal
	var col: Color = settings.CROSSHAIRS.get(settings.data.gameplay.crosshair, Style.CYAN)
	var k := float(settings.data.gameplay.crosshair_size) / 100.0
	# crosshair gap follows the real spread
	var fov := deg_to_rad(p.camera.fov)
	var spread := deg_to_rad(a.spread_deg(p.moving, not p.is_on_floor()))
	var gap := clampf(tan(spread) / tan(fov / 2.0) * vs.y / 2.0, 3.0, 120.0) + 2.0
	if p.alive and a.aim < 0.6 and not p.sprinting:
		var len := 9.0 * k
		var w := 2.0 * k
		for dir in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]:
			var from: Vector2 = c + dir * gap
			_canvas.draw_line(from + Vector2(1, 1), from + dir * len + Vector2(1, 1), Color(0, 0, 0, 0.6), w)
			_canvas.draw_line(from, from + dir * len, col, w)
		_canvas.draw_circle(c, 1.5 * k, col)
	elif p.alive and a.aim >= 0.6:
		_canvas.draw_circle(c, 2.2 * k, col)
	if a.reloading() > 0.0:
		_canvas.draw_arc(c, 22.0, -PI / 2.0, -PI / 2.0 + TAU * a.reloading(), 40, Color(Style.CYAN, 0.8), 3.0)
	if a.spin > 0.0 and a.spin < 1.0:
		_canvas.draw_arc(c, 28.0, -PI / 2.0, -PI / 2.0 + TAU * a.spin, 40, Color(Style.HIVE, 0.8), 2.0)
	# hit marker
	if _hit_t > 0.0:
		var hc := Style.BAD if _kill_t > 0.0 else (Color("ffd23f") if _hit_head else Color.WHITE)
		var r := 8.0 + (0.14 - _hit_t) * 40.0
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var dd: Vector2 = d.normalized()
			_canvas.draw_line(c + dd * r, c + dd * (r + 8.0), hc, 2.5)
	# where the hits came from
	for d in _hurt_dirs:
		var ang: float = d[0]
		_canvas.draw_arc(c, 110.0, ang - 0.32, ang + 0.32, 20, Color(Style.BAD, clampf(float(d[1]), 0.0, 1.0) * 0.85), 7.0)
	# health and pulse bars
	var hp_frac: float = p.hp / p.max_hp
	var hb := Rect2(Vector2(40, vs.y - 68), Vector2(260, 12))
	_canvas.draw_rect(hb, Color(0, 0, 0, 0.55))
	_canvas.draw_rect(Rect2(hb.position, Vector2(hb.size.x * hp_frac, hb.size.y)), Style.BAD if hp_frac < 0.3 else Style.GOOD.lerp(Style.CYAN, 0.4))
	_canvas.draw_rect(hb, Color(1, 1, 1, 0.25), false, 1.0)
	# stamina, above health
	var sf: float = p.stamina / p.stamina_max
	var sb := Rect2(Vector2(40, vs.y - 78), Vector2(260, 5))
	_canvas.draw_rect(sb, Color(0, 0, 0, 0.55))
	var scol := Style.BAD if p.stamina_flash > 0.0 and fmod(p.stamina_flash, 0.16) < 0.08 else Color("f2d98a")
	_canvas.draw_rect(Rect2(sb.position, Vector2(sb.size.x * sf, sb.size.y)), scol)
	# the cost of a dodge, marked on the bar
	var rx: float = sb.position.x + sb.size.x * float(Campaign.ROLL.cost) / p.stamina_max
	_canvas.draw_line(Vector2(rx, sb.position.y - 1), Vector2(rx, sb.end.y + 1), Color(1, 1, 1, 0.35), 1.0)
	if _perfect_t > 0.0:
		var f := _canvas.get_theme_default_font()
		var txt := "PERFECT"
		var w := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 28).x
		_canvas.draw_string(f, c + Vector2(-w / 2.0, -46), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Color(Style.CYAN, clampf(_perfect_t * 2.5, 0.0, 1.0)))
	var pf: float = 1.0 - p.pulse_cd / p.pulse_max
	var pb := Rect2(Vector2(40, vs.y - 52), Vector2(260, 4))
	_canvas.draw_rect(pb, Color(0, 0, 0, 0.55))
	_canvas.draw_rect(Rect2(pb.position, Vector2(pb.size.x * pf, pb.size.y)), Style.CYAN if pf >= 1.0 else Style.BLUE)
	# weapon ladder: one pip per owned weapon
	var n: int = a.order.size()
	for i in n:
		var r2 := Rect2(Vector2(vs.x - 40 - (n - i) * 30, vs.y - 40), Vector2(24, 6))
		_canvas.draw_rect(r2, Style.CYAN if i == a.cur else Color(1, 1, 1, 0.25))
	_draw_stragglers(c, vs)
	# boss bar
	if boss_hp >= 0.0:
		var bb := Rect2(Vector2(c.x - 300, 104), Vector2(600, 10))
		_canvas.draw_rect(bb, Color(0, 0, 0, 0.6))
		_canvas.draw_rect(Rect2(bb.position, Vector2(600 * boss_hp, 10)), Style.HIVE)
		_canvas.draw_rect(bb, Color(1, 1, 1, 0.3), false, 1.0)


## The last few Hive of a wave: a marker over each one on screen, an arrow at the screen's edge
## for each one off it, so a wave never ends in a hunt for one hidden body.
func _draw_stragglers(c: Vector2, vs: Vector2) -> void:
	var left: Array = game.enemies
	if left.is_empty() or left.size() > 3 or not game._queue.is_empty():
		return
	var cam: Camera3D = game.player.camera
	var pulse := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 180.0)
	var col := Color(Style.HIVE, pulse)
	for e in left:
		if not is_instance_valid(e) or not e.alive:
			continue
		var at: Vector3 = e.global_position + Vector3(0, e.head_y + 0.5, 0)
		var behind := cam.is_position_behind(at)
		var sp := cam.unproject_position(at)
		var inset := Rect2(Vector2(48, 48), vs - Vector2(96, 96))
		if not behind and inset.has_point(sp):
			var d := 7.0
			_canvas.draw_colored_polygon(PackedVector2Array([sp + Vector2(0, -d), sp + Vector2(d, 0), sp + Vector2(0, d), sp + Vector2(-d, 0)]), col)
			continue
		# off screen (or behind): an arrow on the edge, pointing the way to turn
		var dir := (sp - c) * (-1.0 if behind else 1.0)
		if dir.length() < 1.0:
			dir = Vector2.DOWN
		dir = dir.normalized()
		var t := minf(absf(inset.size.x / 2.0 / dir.x) if dir.x != 0.0 else 1e9, absf(inset.size.y / 2.0 / dir.y) if dir.y != 0.0 else 1e9)
		var tip := c + dir * t
		var side := Vector2(-dir.y, dir.x)
		_canvas.draw_colored_polygon(PackedVector2Array([tip, tip - dir * 18.0 + side * 9.0, tip - dir * 18.0 - side * 9.0]), col)
