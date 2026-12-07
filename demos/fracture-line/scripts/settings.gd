## Player settings: audio, video, controls (with key rebinding) and gameplay.
## Stored in user://settings.cfg, applied on change and at start-up.
class_name FLSettings
extends RefCounted

const PATH := "user://settings.cfg"

const ACTIONS := [
	["move_forward", "Move forward", ["key:87"]],      # W
	["move_back", "Move back", ["key:83"]],            # S
	["move_left", "Move left", ["key:65"]],            # A
	["move_right", "Move right", ["key:68"]],          # D
	["jump", "Jump", ["key:32"]],                      # Space
	["sprint", "Sprint", ["key:4194325"]],             # Shift
	["fire", "Fire", ["mouse:1"]],
	["aim", "Aim down sights", ["mouse:2"]],
	["reload", "Reload", ["key:82"]],                  # R
	["pulse", "Hard-light pulse", ["key:81"]],         # Q
	["dodge", "Dodge roll", ["key:4194326"]],          # Ctrl
	["melee", "Draw / stow the Riftward", ["key:86"]], # V
	["next_weapon", "Next weapon", ["mouse:5"]],       # wheel down
	["prev_weapon", "Previous weapon", ["mouse:4"]],   # wheel up
	["weapon_1", "Weapon 1", ["key:49"]],
	["weapon_2", "Weapon 2", ["key:50"]],
	["weapon_3", "Weapon 3", ["key:51"]],
	["weapon_4", "Weapon 4", ["key:52"]],
	["weapon_5", "Weapon 5", ["key:53"]],
	["weapon_6", "Weapon 6", ["key:54"]],
]

const DEFAULTS := {
	"audio": {"master": 80.0, "music": 60.0, "sfx": 85.0, "ui": 70.0},
	"video": {"window": "windowed", "resolution": "1280x720", "vsync": true, "max_fps": 0, "render_scale": 100.0,
		"aa": "msaa2", "shadows": "high", "brightness": 100.0, "fov": 85.0, "show_fps": false, "enemy_models": "forged", "gun_models": "forged"},
	"controls": {"sensitivity": 1.0, "aim_sensitivity": 0.6, "invert_y": false, "toggle_aim": false},
	"gameplay": {"difficulty": "sentinel", "head_bob": true, "shake": 100.0, "crosshair": "cyan", "crosshair_size": 100.0,
		"reduce_motion": false},
}

const WINDOW_MODES := {"windowed": "Windowed", "borderless": "Borderless fullscreen", "fullscreen": "Exclusive fullscreen"}
const RESOLUTIONS := ["1280x720", "1600x900", "1920x1080", "2560x1440"]
const FPS_CAPS := [0, 30, 60, 120, 144, 240]
const AA_MODES := {"off": "Off", "fxaa": "FXAA", "msaa2": "MSAA 2x", "msaa4": "MSAA 4x"}
const SHADOW_MODES := {"off": "Off", "low": "Low", "high": "High"}
const ENEMY_MODELS := {"forged": "Forged (where available)", "classic": "Classic"}
const GUN_MODELS := {"forged": "Forged (where available)", "classic": "Classic"}
const CROSSHAIRS := {"cyan": Color("6fd8ff"), "white": Color.WHITE, "green": Color("7dff8a"), "yellow": Color("ffe066"), "red": Color("ff5a6e")}

var data := {}
var bindings := {}   # action -> Array of "key:N" / "mouse:N"
var _game_env: Environment   # set by the game so brightness can apply


func _init() -> void:
	data = DEFAULTS.duplicate(true)
	for a in ACTIONS:
		bindings[a[0]] = (a[2] as Array).duplicate()


func get_value(section: String, key: String) -> Variant:
	return data[section][key]


func set_value(section: String, key: String, v: Variant) -> void:
	data[section][key] = v
	apply_one(section, key)


func load_file() -> void:
	var cf := ConfigFile.new()
	if cf.load(PATH) == OK:
		for section in DEFAULTS:
			for key in DEFAULTS[section]:
				var dv = DEFAULTS[section][key]
				var v = cf.get_value(section, key, dv)
				if typeof(v) == typeof(dv) or (dv is float and v is int):
					data[section][key] = float(v) if dv is float else v
		for a in ACTIONS:
			var b = cf.get_value("bindings", a[0], null)
			if b is Array and not b.is_empty():
				bindings[a[0]] = b
	apply_bindings()
	apply_all()


func save_file() -> void:
	var cf := ConfigFile.new()
	for section in data:
		for key in data[section]:
			cf.set_value(section, key, data[section][key])
	for a in bindings:
		cf.set_value("bindings", a, bindings[a])
	cf.save(PATH)


func reset_section(section: String) -> void:
	if section == "bindings":
		for a in ACTIONS:
			bindings[a[0]] = (a[2] as Array).duplicate()
		apply_bindings()
		return
	data[section] = DEFAULTS[section].duplicate(true)
	apply_all()


# ------------------------------------------------------------------ audio

static func setup_buses() -> void:
	for name in ["Music", "SFX", "UI"]:
		if AudioServer.get_bus_index(name) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, name)
			AudioServer.set_bus_send(i, "Master")


static func _set_bus(name: String, percent: float) -> void:
	var i := AudioServer.get_bus_index(name)
	if i < 0:
		return
	AudioServer.set_bus_mute(i, percent <= 0.0)
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(percent, 0.01) / 100.0))


# ------------------------------------------------------------------ apply

func apply_all() -> void:
	for section in data:
		for key in data[section]:
			apply_one(section, key)


func apply_one(section: String, key: String) -> void:
	var v = data[section][key]
	match section + "/" + key:
		"audio/master":
			_set_bus("Master", v)
		"audio/music":
			_set_bus("Music", v)
		"audio/sfx":
			_set_bus("SFX", v)
		"audio/ui":
			_set_bus("UI", v)
		"video/window":
			_apply_window()
		"video/resolution":
			_apply_window()
		"video/vsync":
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if v else DisplayServer.VSYNC_DISABLED)
		"video/max_fps":
			Engine.max_fps = int(v)
		"video/render_scale":
			var vp := Engine.get_main_loop().root as Viewport
			var s := clampf(float(v) / 100.0, 0.5, 1.0)
			vp.scaling_3d_scale = s
			var fsr := s < 1.0 and RenderingServer.get_current_rendering_method() == "forward_plus"
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if fsr else Viewport.SCALING_3D_MODE_BILINEAR
		"video/aa":
			var vp := Engine.get_main_loop().root as Viewport
			vp.msaa_3d = {"msaa2": Viewport.MSAA_2X, "msaa4": Viewport.MSAA_4X}.get(v, Viewport.MSAA_DISABLED)
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if v == "fxaa" else Viewport.SCREEN_SPACE_AA_DISABLED
		"video/shadows":
			RenderingServer.directional_shadow_atlas_set_size(4096 if v == "high" else 1024, true)
		"video/brightness":
			apply_brightness()


func apply_brightness() -> void:
	if _game_env:
		_game_env.adjustment_enabled = true
		_game_env.adjustment_brightness = float(data.video.brightness) / 100.0


func shadows_on() -> bool:
	return data.video.shadows != "off"


func _apply_window() -> void:
	if DisplayServer.get_name() == "headless":
		return
	match str(data.video.window):
		"fullscreen":
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		"borderless":
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		_:
			if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			var parts := str(data.video.resolution).split("x")
			var size := Vector2i(int(parts[0]), int(parts[1]))
			var screen := DisplayServer.screen_get_usable_rect().size
			size = Vector2i(mini(size.x, screen.x), mini(size.y, screen.y))
			DisplayServer.window_set_size(size)
			DisplayServer.window_set_position(DisplayServer.screen_get_usable_rect().position + (screen - size) / 2)


# ------------------------------------------------------------------ bindings

static func event_from(code: String) -> InputEvent:
	var p := code.split(":")
	if p.size() != 2:
		return null
	if p[0] == "key":
		var k := InputEventKey.new()
		k.physical_keycode = int(p[1]) as Key
		return k
	var m := InputEventMouseButton.new()
	m.button_index = int(p[1]) as MouseButton
	return m


static func code_from(ev: InputEvent) -> String:
	if ev is InputEventKey:
		var k: InputEventKey = ev
		return "key:%d" % (k.physical_keycode if k.physical_keycode != 0 else k.keycode)
	if ev is InputEventMouseButton:
		return "mouse:%d" % (ev as InputEventMouseButton).button_index
	return ""


static func code_name(code: String) -> String:
	var p := code.split(":")
	if p.size() != 2:
		return "?"
	if p[0] == "key":
		return OS.get_keycode_string(int(p[1]))
	return {1: "Left mouse", 2: "Right mouse", 3: "Middle mouse", 4: "Wheel up", 5: "Wheel down",
		8: "Mouse 4", 9: "Mouse 5"}.get(int(p[1]), "Mouse %s" % p[1])


func apply_bindings() -> void:
	for a in ACTIONS:
		var name: String = a[0]
		if not InputMap.has_action(name):
			InputMap.add_action(name, 0.2)
		InputMap.action_erase_events(name)
		for code in bindings[name]:
			var ev := event_from(str(code))
			if ev:
				InputMap.action_add_event(name, ev)


## Bind `code` to `action`, taking it off any other action that had it.
func rebind(action: String, code: String) -> void:
	for a in bindings:
		if a != action:
			bindings[a] = (bindings[a] as Array).filter(func(c): return c != code)
	bindings[action] = [code]
	apply_bindings()
