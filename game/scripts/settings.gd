# Options (saved to user://settings.cfg) and the input map, defined here so keyboard, mouse and gamepad
# bindings live in one readable place.
extends Node

const PATH := "user://settings.cfg"
const TIERS := ["Performance", "High"]

var mouse_sensitivity := 0.25      # degrees per pixel
var invert_y := false
var master_volume := 0.8
var tier := "High"
var fullscreen := false
## "proposed": forged models awaiting the owner's approval; "stand-in": primitive shapes.
var looks := "proposed"
## Whose foliage the proposed looks plant: "gpt" (GPT's REQUEST-004 entry, chosen by the owner on
## 2026-12-09) or "claude" (the pilot, TC-GEO-000007..11). --foliage sets it per run; not saved.
var foliage := "gpt"
## Which proposed hero: "warden" (GPT's textured Courtyard Warden, content/combatants/hero.glb) or
## "forged" (the forged, skinned hero, forge/characters/hero.glb). Enemies always use the forged rigs.
## Not saved; --hero-model sets it per run.
var hero_model := "warden"

const ACTIONS := {
	"move_forward": [KEY_W, JOY_AXIS_LEFT_Y, -1.0],
	"move_back": [KEY_S, JOY_AXIS_LEFT_Y, 1.0],
	"move_left": [KEY_A, JOY_AXIS_LEFT_X, -1.0],
	"move_right": [KEY_D, JOY_AXIS_LEFT_X, 1.0],
	"look_left": [null, JOY_AXIS_RIGHT_X, -1.0],
	"look_right": [null, JOY_AXIS_RIGHT_X, 1.0],
	"look_up": [null, JOY_AXIS_RIGHT_Y, -1.0],
	"look_down": [null, JOY_AXIS_RIGHT_Y, 1.0],
}
const BUTTONS := {
	"light_attack": [MOUSE_BUTTON_LEFT, null, JOY_BUTTON_X],
	"heavy_attack": [MOUSE_BUTTON_RIGHT, null, JOY_BUTTON_Y],
	"block": [null, KEY_Q, JOY_BUTTON_LEFT_SHOULDER],
	"dodge": [null, KEY_SPACE, JOY_BUTTON_B],
	"sprint": [null, KEY_SHIFT, JOY_BUTTON_LEFT_STICK],
	"lock_on": [MOUSE_BUTTON_MIDDLE, KEY_TAB, JOY_BUTTON_RIGHT_STICK],
	"heal": [null, KEY_R, JOY_BUTTON_DPAD_UP],
	"pause": [null, KEY_ESCAPE, JOY_BUTTON_START],
}


func _ready() -> void:
	_input_map()
	load_settings()
	apply()


func _input_map() -> void:
	for a: String in ACTIONS:
		var spec: Array = ACTIONS[a]
		InputMap.add_action(a, 0.2)
		if spec[0] != null:
			var k := InputEventKey.new()
			k.physical_keycode = spec[0]
			InputMap.action_add_event(a, k)
		var j := InputEventJoypadMotion.new()
		j.axis = spec[1]
		j.axis_value = spec[2]
		InputMap.action_add_event(a, j)
	for a: String in BUTTONS:
		var spec: Array = BUTTONS[a]
		InputMap.add_action(a, 0.5)
		if spec[0] != null:
			var m := InputEventMouseButton.new()
			m.button_index = spec[0]
			InputMap.action_add_event(a, m)
		if spec[1] != null:
			var k := InputEventKey.new()
			k.physical_keycode = spec[1]
			InputMap.action_add_event(a, k)
		var b := InputEventJoypadButton.new()
		b.button_index = spec[2]
		InputMap.action_add_event(a, b)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	mouse_sensitivity = clampf(cfg.get_value("input", "mouse_sensitivity", mouse_sensitivity), 0.05, 1.0)
	invert_y = cfg.get_value("input", "invert_y", invert_y)
	master_volume = clampf(cfg.get_value("audio", "master_volume", master_volume), 0.0, 1.0)
	var t: String = cfg.get_value("video", "tier", tier)
	tier = t if t in TIERS else tier
	fullscreen = cfg.get_value("video", "fullscreen", fullscreen)
	var lk: String = cfg.get_value("video", "looks", looks)
	looks = lk if lk in ["proposed", "stand-in"] else looks


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("input", "mouse_sensitivity", mouse_sensitivity)
	cfg.set_value("input", "invert_y", invert_y)
	cfg.set_value("audio", "master_volume", master_volume)
	cfg.set_value("video", "tier", tier)
	cfg.set_value("video", "fullscreen", fullscreen)
	cfg.set_value("video", "looks", looks)
	cfg.save(PATH)


func apply() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master_volume, 0.0001)))
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
	# Performance tier: fewer shadow cascades and no MSAA (AD-007 tiers keep palette and silhouettes)
	var vp := get_tree().root
	vp.msaa_3d = Viewport.MSAA_DISABLED if tier == "Performance" else Viewport.MSAA_2X
	RenderingServer.directional_shadow_atlas_set_size(2048 if tier == "Performance" else 4096, true)
