## Colours and the UI theme, shared by the HUD and the menus.
extends RefCounted

const BLUE := Color("3d8bff")
const CYAN := Color("6fd8ff")
const HIVE := Color("b36cff")
const INK := Color("e8eef8")
const DIM := Color("8a97ad")
const BAD := Color("ff5a6e")
const GOOD := Color("7dff8a")
const GLASS := Color("c9a6ff")
const PANEL := Color(0.04, 0.05, 0.08, 0.92)


static func box(bg: Color, border := Color(0, 0, 0, 0), radius := 6, bw := 0, pad := 10.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad * 0.6
	s.content_margin_bottom = pad * 0.6
	return s


static func make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 17
	t.set_color("font_color", "Label", INK)
	t.set_color("font_color", "Button", INK)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(0.55, 0.6, 0.7, 0.6))
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_stylebox("normal", "Button", box(Color(0.1, 0.13, 0.2, 0.95), Color(0.24, 0.36, 0.6, 0.7), 6, 1, 14))
	t.set_stylebox("hover", "Button", box(Color(0.14, 0.24, 0.42, 0.98), BLUE, 6, 1, 14))
	t.set_stylebox("pressed", "Button", box(Color(0.2, 0.4, 0.75, 1.0), CYAN, 6, 1, 14))
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), CYAN, 6, 2, 14))
	t.set_stylebox("disabled", "Button", box(Color(0.08, 0.09, 0.12, 0.8), Color(0.2, 0.22, 0.28, 0.6), 6, 1, 14))
	t.set_stylebox("panel", "PanelContainer", box(PANEL, Color(0.24, 0.36, 0.6, 0.5), 10, 1, 22))
	t.set_stylebox("panel", "TabContainer", box(Color(0.06, 0.08, 0.12, 0.6), Color(0, 0, 0, 0), 6, 0, 16))
	t.set_stylebox("tab_selected", "TabContainer", box(Color(0.16, 0.3, 0.55, 1.0), CYAN, 6, 1, 16))
	t.set_stylebox("tab_unselected", "TabContainer", box(Color(0.08, 0.1, 0.16, 0.95), Color(0, 0, 0, 0), 6, 0, 16))
	t.set_stylebox("tab_hovered", "TabContainer", box(Color(0.12, 0.2, 0.36, 1.0), Color(0, 0, 0, 0), 6, 0, 16))
	t.set_color("font_selected_color", "TabContainer", Color.WHITE)
	t.set_color("font_unselected_color", "TabContainer", DIM)
	t.set_color("font_hovered_color", "TabContainer", INK)
	t.set_font_size("font_size", "TabContainer", 18)
	t.set_stylebox("slider", "HSlider", box(Color(0.14, 0.17, 0.25), Color(0, 0, 0, 0), 3, 0, 0))
	t.set_stylebox("grabber_area", "HSlider", box(BLUE, Color(0, 0, 0, 0), 3, 0, 0))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(CYAN, Color(0, 0, 0, 0), 3, 0, 0))
	for s in ["slider", "grabber_area", "grabber_area_highlight"]:
		var sb: StyleBoxFlat = t.get_stylebox(s, "HSlider")
		sb.content_margin_top = 3
		sb.content_margin_bottom = 3
	t.set_icon("grabber", "HSlider", _dot(9, Color.WHITE))
	t.set_icon("grabber_highlight", "HSlider", _dot(10, CYAN))
	t.set_stylebox("normal", "OptionButton", t.get_stylebox("normal", "Button"))
	t.set_stylebox("hover", "OptionButton", t.get_stylebox("hover", "Button"))
	t.set_stylebox("pressed", "OptionButton", t.get_stylebox("pressed", "Button"))
	t.set_stylebox("focus", "OptionButton", t.get_stylebox("focus", "Button"))
	t.set_color("font_color", "OptionButton", INK)
	t.set_color("font_color", "CheckButton", INK)
	t.set_color("font_hover_color", "CheckButton", Color.WHITE)
	t.set_color("font_pressed_color", "CheckButton", Color.WHITE)
	t.set_stylebox("panel", "PopupMenu", box(Color(0.06, 0.08, 0.13, 0.98), BLUE, 6, 1, 8))
	t.set_stylebox("hover", "PopupMenu", box(Color(0.16, 0.3, 0.55), Color(0, 0, 0, 0), 4, 0, 8))
	t.set_color("font_color", "PopupMenu", INK)
	t.set_stylebox("panel", "Panel", box(PANEL, Color(0, 0, 0, 0), 8, 0))
	t.set_stylebox("scroll", "VScrollBar", box(Color(0.1, 0.12, 0.18), Color(0, 0, 0, 0), 4, 0, 4))
	t.set_stylebox("grabber", "VScrollBar", box(Color(0.25, 0.35, 0.55), Color(0, 0, 0, 0), 4, 0, 4))
	t.set_stylebox("grabber_highlight", "VScrollBar", box(BLUE, Color(0, 0, 0, 0), 4, 0, 4))
	return t


static func _dot(r: int, c: Color) -> ImageTexture:
	var img := Image.create(r * 2, r * 2, false, Image.FORMAT_RGBA8)
	for y in r * 2:
		for x in r * 2:
			var d := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			img.set_pixel(x, y, Color(c, clampf(r - d, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)


static func label(text: String, size := 17, color := INK, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


static func outlined(l: Label, w := 5) -> Label:
	l.add_theme_constant_override("outline_size", w)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	return l


static func fmt(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out
