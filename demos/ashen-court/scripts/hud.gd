# In-game display, in the overlay's UI palette: health and stamina bars, flasks, wave, score, the
# lock-on marker and short banners. No full-screen flashes (overlay effects rule): damage shows on the
# health bar itself.
class_name Hud
extends CanvasLayer

const TEXT := Color("#EDE6D6")
const DIM := Color("#9C9384")
const HEALTH := Color("#A8362B")
const STAMINA := Color("#C9A548")
const FOCUS := Color("#E8D9A8")
const PANEL := Color("#15120EE0")
const FONT := preload("res://fonts/Inter-Regular.otf")
const FONT_BOLD := preload("res://fonts/Inter-Bold.otf")

var hero: Hero
var rig: CameraRig
var director: Director
var _canvas: Control
var _wave: Label
var _score: Label
var _banner: Label
var _sub: Label
var _banner_t := 0.0
var _hp_shown := 1.0           # trailing bar: shows recent damage
var _hp := 1.0
var _st := 1.0
var _hurt_t := 0.0


func setup(h: Hero, r: CameraRig, d: Director) -> void:
	hero = h
	rig = r
	director = d
	layer = 5
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw)
	add_child(_canvas)
	_wave = _label("", 22, TEXT, Control.PRESET_CENTER_TOP, Vector2(-300, 18), 600, HORIZONTAL_ALIGNMENT_CENTER)
	_score = _label("", 18, DIM, Control.PRESET_TOP_RIGHT, Vector2(-330, 20), 300, HORIZONTAL_ALIGNMENT_RIGHT)
	_banner = _label("", 44, FOCUS, Control.PRESET_CENTER, Vector2(-500, -170), 1000, HORIZONTAL_ALIGNMENT_CENTER, true)
	_sub = _label("", 18, TEXT, Control.PRESET_CENTER, Vector2(-500, -112), 1000, HORIZONTAL_ALIGNMENT_CENTER)
	h.health_changed.connect(func(v, m):
		if v / m < _hp:
			_hurt_t = 0.25
		_hp = v / m)
	h.stamina_changed.connect(func(v, m): _st = v / m)
	d.wave_started.connect(func(n, total):
		banner("Wave %d" % n, "of %d" % total))
	d.wave_cleared.connect(func(n):
		if n < Moves.WAVES.size():
			banner("Wave cleared", "A flask is restored"))


func _label(text: String, size: int, color: Color, preset: int, offset: Vector2, width: float,
		align := HORIZONTAL_ALIGNMENT_LEFT, bold := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", FONT_BOLD if bold else FONT)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 5)
	l.horizontal_alignment = align
	l.set_anchors_preset(preset)
	l.position += offset
	l.size.x = width
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.add_child(l)
	return l


func banner(title: String, sub := "", time := 2.5) -> void:
	_banner.text = title
	_sub.text = sub
	_banner_t = time


func _process(delta: float) -> void:
	_banner_t -= delta
	var a := clampf(_banner_t / 0.5, 0.0, 1.0)
	_banner.modulate.a = a
	_sub.modulate.a = a
	_hurt_t = maxf(0.0, _hurt_t - delta)
	if _hurt_t <= 0.0:
		_hp_shown = move_toward(_hp_shown, _hp, delta * 0.5)
	_hp_shown = maxf(_hp_shown, _hp)
	if director:
		_wave.text = ("Wave %d / %d   ·   %d left" % [director.wave, Moves.WAVES.size(), director.alive]) if director.wave > 0 else ""
		_score.text = "Score %d" % director.score
	_canvas.queue_redraw()


func _draw() -> void:
	if not is_instance_valid(hero):
		return
	var vp := _canvas.size
	var x := 40.0
	var y := vp.y - 96.0
	# health: dark trough, recent-damage trail, current health
	var w := 360.0
	_canvas.draw_rect(Rect2(x - 4, y - 4, w + 8, 46), PANEL)
	_canvas.draw_rect(Rect2(x, y, w, 16), Color(0.1, 0.08, 0.07))
	_canvas.draw_rect(Rect2(x, y, w * _hp_shown, 16), Color(0.85, 0.75, 0.6, 0.6))
	var hc := HEALTH.lightened(0.35) if _hurt_t > 0.0 else HEALTH
	_canvas.draw_rect(Rect2(x, y, w * _hp, 16), hc)
	# stamina
	_canvas.draw_rect(Rect2(x, y + 24, w * 0.8, 10), Color(0.1, 0.08, 0.07))
	var sc := STAMINA if _st > 0.2 else STAMINA.darkened(0.4)
	_canvas.draw_rect(Rect2(x, y + 24, w * 0.8 * _st, 10), sc)
	# flasks
	for i in Moves.HERO.flasks:
		var c := Vector2(x + 12 + i * 26, y - 22)
		var full := i < hero.flasks
		_canvas.draw_circle(c, 9.0, HEALTH if full else Color(0.2, 0.17, 0.14, 0.8))
		_canvas.draw_arc(c, 9.0, 0, TAU, 20, FOCUS if full else DIM, 1.5)
	if hero.riposte_ready > 0.0:
		_canvas.draw_string(FONT_BOLD, Vector2(x + 100, y - 16), "Riposte!", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, FOCUS)
	# lock-on marker and the target's health
	var t: Enemy = rig.lock_target as Enemy if rig and is_instance_valid(rig.lock_target) else null
	if t != null and rig.cam:
		var p: Vector3 = t.global_position + Vector3.UP * (t.spec.height * 0.6)
		if not rig.cam.is_position_behind(p):
			var s := rig.cam.unproject_position(p)
			_canvas.draw_arc(s, 10.0, 0, TAU, 24, FOCUS, 2.0)
			_canvas.draw_circle(s, 2.5, FOCUS)
			var bw := 90.0
			var frac := clampf(t.health / t.spec.health, 0.0, 1.0)
			_canvas.draw_rect(Rect2(s.x - bw * 0.5, s.y - 34, bw, 6), Color(0.1, 0.08, 0.07, 0.8))
			_canvas.draw_rect(Rect2(s.x - bw * 0.5, s.y - 34, bw * frac, 6), HEALTH)
			_canvas.draw_string(FONT, Vector2(s.x - 100, s.y - 42), t.spec.name, HORIZONTAL_ALIGNMENT_CENTER, 200, 14, TEXT)
