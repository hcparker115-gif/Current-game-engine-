## Fracture Line: the game. Owns the campaign, settings, sound, HUD and menus;
## loads arenas, runs the waves, resolves shots, and keeps the save.
##
## For testing: `-- --autoplay=SECONDS [--level=N] [--speed=N] [--shots=DIR]
## [--god] [--glass=N] [--menus]` lets a bot play through the real game (it aims,
## shoots, strafes, pulses and shops between waves), takes screenshots, prints a
## summary and quits. Autoplay never touches the real save.
extends Node3D

const Campaign := preload("res://scripts/campaign.gd")
const Settings := preload("res://scripts/settings.gd")
const Audio := preload("res://scripts/audio.gd")
const Level := preload("res://scripts/level.gd")
const Enemy := preload("res://scripts/enemy.gd")
const Player := preload("res://scripts/player.gd")
const Hud := preload("res://scripts/hud.gd")
const Menus := preload("res://scripts/menus.gd")
const Style := preload("res://scripts/style.gd")
const SAVE_PATH := "user://fractureline.json"
const MAX_ALIVE := 40

enum State { MENU, PLAYING, ARMOURY, PAUSED, RESULT }

var campaign: Campaign
var settings: Settings
var audio: Audio
var hud: Hud
var menus: Menus
var save: SaveFile
var state := State.MENU
var level: Level
var player: Player
var enemies: Array = []
var nav_map: RID
var level_index := 0
var wave := 0
var _world: Node3D
var _menu_cam: Camera3D
var _menu_t := 0.0
var _queue: Array[String] = []
var _spawn_t := 0.0
var _countdown := -1.0
var _wave_live := false
var _after := -1.0              # seconds until _after_cb runs
var _after_cb: Callable
var _bolts: Array = []          # {node, vel, life, dmg}
var _drops: Array = []          # {node, kind, life}
var _run := {}
var _first_deploy := true

# autoplay
var _auto := 0.0
var _auto_t := 0.0
var _auto_shots := ""
var _auto_next_shot := 0.0
var _auto_god := false
var _auto_menus := false
var _auto_level := 0
var _auto_glass := 0
var _auto_log := {"dmg": {}, "waves": 0, "levels_won": 0, "deaths": 0, "bought": [], "shots": 0, "unstuck": 0, "softlocks": 0}
var _auto_quiet := 0.0       # seconds with enemies alive and none killed
const AUTO_SOFTLOCK := 60.0  # that long and the run reports a soft-lock
var _auto_strafe := 1.0
var _auto_melee := false     # --melee: the bot fights with the Riftward and dodges
var _auto_swing_cd := 0.0
var _auto_shots_fast := false
var _auto_strafe_t := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autoplay="):
			_auto = float(a.substr(11))
		elif a.begins_with("--speed="):
			Engine.time_scale = float(a.substr(8))
		elif a.begins_with("--shots="):
			_auto_shots = a.substr(8)
		elif a.begins_with("--level="):
			_auto_level = int(a.substr(8))
		elif a.begins_with("--glass="):
			_auto_glass = int(a.substr(8))
		elif a == "--fast-shots":
			_auto_shots_fast = true
		elif a == "--god":
			_auto_god = true
		elif a == "--menus":
			_auto_menus = true
		elif a == "--melee":
			_auto_melee = true
	Settings.setup_buses()
	settings = Settings.new()
	settings.load_file()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--looks="):   # autoplay comparisons: forged or classic enemy models
			settings.data.video.enemy_models = a.substr(8)
			settings.data.video.gun_models = a.substr(8)
	audio = Audio.new()
	audio.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(audio)
	campaign = Campaign.new()
	save = SaveFile.new(SAVE_PATH if _auto == 0.0 else "user://autoplay.json", Campaign.SAVE_VERSION)
	if _auto > 0.0:
		save.erase()
	else:
		var data := save.load()
		if not data.is_empty() and data.has("glass"):
			campaign.from_save(data)
	if _auto > 0.0:
		campaign.glass = _auto_glass
		campaign.unlocked_level = Campaign.LEVELS.size() - 1
	hud = Hud.new()
	add_child(hud)
	hud.setup(self, settings)
	menus = Menus.new()
	add_child(menus)
	menus.setup(self)
	menus.play_level.connect(start_level)
	menus.new_campaign.connect(_new_campaign)
	menus.next_wave.connect(_continue_from_armoury)
	menus.resume.connect(_resume)
	menus.restart.connect(func(): start_level(level_index))
	menus.quit_to_menu.connect(_to_menu)
	menus.quit_game.connect(_quit)
	menus.setting_changed.connect(_on_setting)
	menus.loadout_changed.connect(_on_loadout)
	get_tree().set_auto_accept_quit(false)
	_to_menu()
	if _auto > 0.0:
		_autoplay_start.call_deferred()


func has_progress() -> bool:
	return campaign.kills > 0 or campaign.glass > 0 or campaign.owned.size() > 1


func level_def() -> Dictionary:
	return Campaign.LEVELS[level_index]


func head_bob_scale() -> float:
	return 1.0 if settings.data.gameplay.head_bob else 0.0


func player_alive() -> bool:
	return player != null and player.alive


# ------------------------------------------------------------------ flow

func _store() -> void:
	if _auto == 0.0:
		save.store(campaign.to_save())


func _unload() -> void:
	get_tree().paused = false
	if _world:
		_world.free()
	_world = null
	level = null
	player = null
	enemies.clear()
	_bolts.clear()
	_drops.clear()
	_queue.clear()
	_menu_cam = null
	_after = -1.0
	_wave_live = false
	_countdown = -1.0
	hud.boss_hp = -1.0


func _load_level(i: int) -> void:
	_unload()
	level_index = i
	_world = Node3D.new()
	_world.name = "World"
	_world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_world)
	level = Level.new()
	_world.add_child(level)
	level.build(i, settings.shadows_on())
	nav_map = level.region.get_navigation_map()
	settings._game_env = level.env
	settings.apply_brightness()


func _to_menu() -> void:
	_store()
	state = State.MENU
	_load_level(clampi(campaign.unlocked_level, 0, Campaign.LEVELS.size() - 1))
	_menu_cam = Camera3D.new()
	_menu_cam.fov = 60.0
	_world.add_child(_menu_cam)
	_menu_cam.current = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	menus.in_game = false
	menus.show_screen("main")
	audio.play_music("menu")


func _new_campaign() -> void:
	campaign = Campaign.new()
	_store()
	start_level(0)


func start_level(i: int) -> void:
	menus.close()
	_load_level(i)
	state = State.PLAYING
	player = Player.new()
	_world.add_child(player)
	player.setup(self, settings, audio, campaign)
	player.global_position = level.player_start
	player.damaged.connect(_on_player_hurt)
	player.died.connect(_on_player_died)
	player.pulsed.connect(_on_pulse)
	player.perfect_dodge.connect(_on_perfect_dodge)
	player.bot = _auto > 0.0
	wave = 0
	_run = {"kills": 0, "heads": 0, "shots": 0, "hits": 0, "earned": 0, "time": 0.0}
	_countdown = 4.0
	_capture()
	var L := level_def()
	hud.banner(str(L.name).to_upper(), "%s  ·  %d waves" % [L.blurb, L.waves], 4.0)
	if _first_deploy:
		hud.hint("%s%s%s%s move  ·  %s sprint  ·  %s reload  ·  %s pulse  ·  1–6 guns  ·  %s Riftward  ·  %s dodge  ·  Esc pause" % [
			_key("move_forward"), _key("move_left"), _key("move_back"), _key("move_right"), _key("sprint"), _key("reload"), _key("pulse"),
			_key("melee"), _key("dodge")], 10.0)
		_first_deploy = false
	audio.play_music("combat")


func _key(action: String) -> String:
	var codes: Array = settings.bindings.get(action, [])
	return Settings.code_name(str(codes[0])) if not codes.is_empty() else "?"


func _capture() -> void:
	if _auto == 0.0 and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _begin_wave() -> void:
	wave += 1
	_queue = Campaign.wave_plan(level_index, wave, settings.data.gameplay.difficulty, randi() % 100000 if _auto == 0.0 else 7)
	_spawn_t = 0.5
	_wave_live = true
	var L := level_def()
	var boss := L.has("boss_wave") and wave == int(L.boss_wave)
	hud.banner("WAVE %d" % wave, "The Apex is coming." if boss else "%d Hive incoming" % _queue.size(), 2.4)
	audio.play("wave_start", 1.0, -2.0)
	if boss:
		audio.play("roar", 0.8, 2.0)
	_auto_shot("wave%d" % wave)


func _wave_cleared() -> void:
	_wave_live = false
	var bonus := int(40 * wave * (1.0 + level_index * 0.5))
	campaign.glass += bonus
	_run.earned += bonus
	player.arsenal.refill_all()
	player.heal(player.max_hp * 0.5)
	var L := level_def()
	campaign.best[L.id] = maxi(int(campaign.best.get(L.id, 0)), wave)
	_auto_log.waves += 1
	if _auto > 0.0:
		print("[autoplay] %s wave %d cleared at %ds: glass %d, hp %d/%d, gun %s, kills %d" % [L.id, wave, int(_auto_t), campaign.glass,
			int(player.hp), int(player.max_hp), player.arsenal.current(), campaign.kills])
	_store()
	audio.play("wave_clear")
	if wave >= int(L.waves):
		hud.banner("FRACTURE SEALED", "+%d glass" % bonus, 3.5)
		_later(2.5, _level_won)
	else:
		hud.banner("WAVE %d CLEARED" % wave, "+%d glass  ·  ammo refilled" % bonus, 2.5)
		_later(2.2, _open_armoury)


func _open_armoury() -> void:
	if state != State.PLAYING:
		return
	state = State.ARMOURY
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	menus.in_game = true
	menus.show_screen("armoury")
	audio.play_music("menu")
	_auto_shot("armoury%d" % wave)
	if _auto > 0.0:
		_auto_shop()
		_later(0.3, _continue_from_armoury, true)


func _continue_from_armoury() -> void:
	menus.close()
	get_tree().paused = false
	state = State.PLAYING
	_capture()
	_countdown = 3.0
	audio.play_music("combat")


func _on_loadout() -> void:
	if player == null:
		return
	player.arsenal.refresh_loadout(false)
	var old: float = player.max_hp
	player.max_hp = campaign.max_health()
	player.hp += player.max_hp - old
	player.pulse_max = campaign.pulse_cooldown()
	_store()


func _level_won() -> void:
	var L := level_def()
	campaign.completed[L.id] = true
	var unlocked := ""
	if level_index + 1 < Campaign.LEVELS.size() and campaign.unlocked_level <= level_index:
		campaign.unlocked_level = level_index + 1
		unlocked = Campaign.LEVELS[level_index + 1].name
	_auto_log.levels_won += 1
	audio.play("victory")
	_show_result(true, unlocked)


func _on_player_died() -> void:
	audio.play("defeat")
	hud.banner("YOU FELL", "", 2.5)
	_auto_log.deaths += 1
	if _auto > 0.0:
		print("[autoplay] died on %s wave %d at %ds (glass %d), damage taken %s, alive %d, fps %d" % [level_def().id, wave, int(_auto_t), campaign.glass, _auto_log.dmg, enemies.size(), Engine.get_frames_per_second()])
		_auto_shot("death")
	_later(2.5, func(): _show_result(false, ""))


func _show_result(won: bool, unlocked: String) -> void:
	_store()
	state = State.RESULT
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var t := int(_run.time)
	menus.result = {"won": won, "waves": wave if won else maxi(wave - 1, 0), "kills": _run.kills, "heads": _run.heads,
		"accuracy": int(100.0 * _run.hits / maxf(_run.shots, 1.0)), "glass": int(_run.earned),
		"time": "%d:%02d" % [t / 60, t % 60], "unlocked": unlocked,
		"finale": won and campaign.completed.size() == Campaign.LEVELS.size() and level_index == Campaign.LEVELS.size() - 1}
	menus.in_game = true
	menus.show_screen("result")
	audio.play_music("menu")
	_auto_shot("result-%s" % ("won" if won else "lost"))
	if _auto > 0.0:
		_later(0.5, _auto_next_level, true)


func _pause() -> void:
	if state != State.PLAYING or not player_alive():
		return
	state = State.PAUSED
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	menus.in_game = true
	menus.show_screen("pause")


func _resume() -> void:
	if state != State.PAUSED:
		return
	settings.save_file()
	menus.close()
	get_tree().paused = false
	state = State.PLAYING
	_capture()


func _quit() -> void:
	_store()
	settings.save_file()
	get_tree().quit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_quit()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT and _auto == 0.0:
		_pause()


func _later(t: float, cb: Callable, unpaused := false) -> void:
	if unpaused:
		get_tree().create_timer(t, true, false, true).timeout.connect(cb)
		return
	_after = t
	_after_cb = cb


func _on_setting(section: String, key: String) -> void:
	if section == "video" and key == "shadows" and level:
		level.sun.shadow_enabled = settings.shadows_on()


func _unhandled_input(ev: InputEvent) -> void:
	if ev.is_action_pressed("ui_cancel"):
		if state == State.PLAYING:
			_pause()
			get_viewport().set_input_as_handled()
	elif state == State.PLAYING and ev is InputEventMouseButton and ev.pressed \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_capture()


# ------------------------------------------------------------------ the frame

## The sword bot's dodge runs on the physics tick: a strike's last 0.1 s is shorter than a frame
## on a slow machine.
func _physics_process(_dt: float) -> void:
	if _auto <= 0.0 or not _auto_melee or player == null or not player.alive or state != State.PLAYING or player.rolling():
		return
	var me: Vector3 = player.global_position
	for e in enemies:
		if e._windup >= 0.09 and e._windup < 0.15 and me.distance_to(e.global_position) < float(e.def.reach) + 1.0 \
				and player.stamina >= float(Campaign.ROLL.cost) + 4.0:
			player.bot_dodge = true
			player.bot_move = Vector3.ZERO      # no input: roll backward
			return


func _process(delta: float) -> void:
	hud.refresh(delta)
	if state == State.MENU and _menu_cam:
		_menu_t += delta
		var a := _menu_t * 0.06
		_menu_cam.position = Vector3(sin(a) * 24.0, 8.0 + sin(_menu_t * 0.2), cos(a) * 24.0)
		_menu_cam.look_at(Vector3(0, 2, 0))
	if _auto > 0.0:
		_autoplay(delta)
	if get_tree().paused or state != State.PLAYING:
		return
	var dt := minf(delta, 0.1)
	_run.time += dt
	campaign.play_time += dt
	if _after >= 0.0:
		_after -= dt
		if _after < 0.0:
			_after_cb.call()
	if _countdown >= 0.0:
		_countdown -= dt
		if _countdown < 0.0:
			_begin_wave()
	if _wave_live and player_alive():
		_spawn_t -= dt
		if not _queue.is_empty() and _spawn_t <= 0.0 and enemies.size() < MAX_ALIVE:
			_spawn_t = lerpf(1.3, 0.3, minf((wave - 1) / 5.0, 1.0)) / (1.0 + level_index * 0.15)
			_spawn(_queue.pop_front())
		if _queue.is_empty() and enemies.is_empty():
			_wave_cleared()
	_bolts_step(dt)
	_drops_step(dt)
	var boss := -1.0
	for e in enemies:
		if e.kind == "apex":
			boss = e.hp / e.max_hp
	hud.boss_hp = boss


func wave_text() -> String:
	var L := level_def()
	if state == State.MENU:
		return ""
	if _countdown >= 0.0:
		return "%s  ·  wave %d in %d" % [str(L.name).to_upper(), wave + 1, ceili(_countdown)]
	return "%s  ·  WAVE %d / %d" % [str(L.name).to_upper(), wave, L.waves]


func left_text() -> String:
	if not _wave_live:
		return ""
	var n := _queue.size() + enemies.size()
	return "%d Hive left" % n


# ------------------------------------------------------------------ enemies

func _spawn(kind: String, at := Vector3.INF) -> void:
	var pos := at
	if pos == Vector3.INF:
		var pts: Array = level.spawns.duplicate()
		pts.sort_custom(func(a, b): return a.distance_to(player.global_position) > b.distance_to(player.global_position))
		pos = pts[randi() % mini(3, pts.size())]
		pos += Vector3(randf_range(-1.6, 1.6), 0, randf_range(-1.6, 1.6))
	var e := Enemy.new()
	e.setup(kind, Campaign.DIFFICULTY[settings.data.gameplay.difficulty], self)
	if e.nav_map != nav_map:
		# A large enemy starts on its own, narrower mesh, not in a gap only small ones fit.
		pos = NavigationServer3D.map_get_closest_point(e.nav_map, pos)
	_world.add_child(e)
	e.global_position = pos + Vector3(0, 0.1, 0)
	e.rotation.y = randf() * TAU
	enemies.append(e)
	e.died.connect(_on_enemy_died)
	e.attack_hit.connect(_on_attack_hit)
	e.spit.connect(_on_spit)
	e.roared.connect(func(en): audio.play_at("roar", en.global_position, 1.0, 6.0); player.shake(0.5))
	if randf() < 0.25 or kind in ["bulwark", "apex"]:
		audio.play_at("growl" if kind != "runner" else "screech", pos, randf_range(0.8, 1.2) / maxf(float(e.def.size), 0.6), 0.0)


func _on_attack_hit(en, d: float) -> void:
	if not player_alive():
		return
	if player.try_evade():
		audio.play("whiff", randf_range(0.9, 1.1), -4.0)
		return
	if _auto > 0.0:
		_auto_log.dmg[en.kind] = float(_auto_log.dmg.get(en.kind, 0.0)) + d
	player.hurt(0.0 if _auto_god else d, en.global_position)
	audio.play("hurt")


func summon_brood(pos: Vector3, n: int) -> void:
	# Each broodling lands on the navigation mesh, on the caller's side of any wall: a ring
	# point inside a crate or behind a wall left a broodling nobody could reach (soak tests).
	var from := NavigationServer3D.map_get_closest_point(nav_map, pos)
	for i in n:
		var a := TAU * i / n
		var at := NavigationServer3D.map_get_closest_point(nav_map, pos + Vector3(cos(a), 0, sin(a)) * 2.5)
		if not clear_line(from + Vector3(0, 0.5, 0), at + Vector3(0, 0.5, 0)):
			at = from
		_spawn("broodling", at)


## A stuck enemy (enemy.gd's watchdog) goes back to the spawn point farthest from the
## player, so the wave can still end.
func unstick(e, why := "stuck") -> void:
	var pts: Array = level.spawns.duplicate()
	pts.sort_custom(func(a, b): return a.distance_to(player.global_position) > b.distance_to(player.global_position))
	var to: Vector3 = NavigationServer3D.map_get_closest_point(e.nav_map, pts[0])
	if _auto > 0.0:
		_auto_log.unstuck = int(_auto_log.get("unstuck", 0)) + 1
		print("[autoplay] unstuck %s (%s) at %s -> %s, player at %s" % [e.kind, why, e.global_position.snapped(Vector3.ONE * 0.1), to.snapped(Vector3.ONE * 0.1), player.global_position.snapped(Vector3.ONE * 0.1)])
	e.global_position = to + Vector3(0, 0.1, 0)
	e.velocity = Vector3.ZERO


func _on_enemy_died(e, headshot: bool) -> void:
	enemies.erase(e)
	_auto_quiet = 0.0
	var g := int(float(e.def.glass) * (1.0 + level_index * 0.25) * (1.5 if headshot else 1.0))
	campaign.glass += g
	_run.earned += g
	campaign.kills += 1
	_run.kills += 1
	var gun: String = player.held_weapon()
	var up: int = campaign.add_xp(gun, int(e.def.glass))
	if up > 0:
		player.arsenal.refresh_loadout(false)
		var gun_name: String = Campaign.MELEE.name if gun == Campaign.MELEE_ID else str(Campaign.weapon(gun).name)
		hud.banner("%s  LEVEL %d" % [gun_name.to_upper(), up], "+5% damage  ·  faster fire and reload  ·  bigger magazine", 2.2)
		audio.play("wave_clear", 1.25, -3.0)
		if _auto > 0.0:
			print("[autoplay] %s reached Lv %d at %ds" % [gun, up, int(_auto_t)])
	if headshot:
		_run.heads += 1
	audio.play_at("kill", e.global_position, randf_range(0.9, 1.1))
	if e.kind != "broodling" or headshot:
		hud.feed("+%d  %s%s" % [g, e.def.name, "  · headshot" if headshot else ""], Style.GLASS if not headshot else Color("ffd23f"))
	_burst(e.global_position + Vector3(0, float(e.def.size) * 0.8, 0), e.def.color, 24 if e.kind != "apex" else 120, float(e.def.size))
	var r := randf()
	if e.kind in ["bulwark", "apex"] or r < 0.06:
		_drop(e.global_position, "health")
	elif r < 0.13:
		_drop(e.global_position, "ammo")
	if e.kind == "apex":
		player.shake(1.0)
		for o in enemies.duplicate():
			o.hurt(99999.0, o.global_position, false)
	var tw: Tween = e.create_tween()
	tw.tween_interval(e.defeat())
	tw.tween_callback(e.queue_free)


func _on_spit(_e, from: Vector3, to: Vector3) -> void:
	var m := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.2
	s.height = 0.4
	m.mesh = s
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("d48cff")
	m.material_override = mat
	var l := OmniLight3D.new()
	l.light_color = Color("b36cff")
	l.omni_range = 3.0
	l.light_energy = 1.5
	m.add_child(l)
	_world.add_child(m)
	m.global_position = from
	var dmg: float = float(Campaign.ENEMIES.spitter.dmg) * float(Campaign.DIFFICULTY[settings.data.gameplay.difficulty].dmg)
	_bolts.append({"node": m, "vel": (to - from).normalized() * 17.0, "life": 3.0, "dmg": dmg})
	audio.play_at("spit", from)


func _bolts_step(dt: float) -> void:
	var space := get_world_3d().direct_space_state
	for b in _bolts.duplicate():
		var n: Node3D = b.node
		var p0 := n.global_position
		var p1: Vector3 = p0 + b.vel * dt
		b.life -= dt
		var q := PhysicsRayQueryParameters3D.create(p0, p1, 1 | 2)
		var r := space.intersect_ray(q)
		if not r.is_empty() or b.life <= 0.0:
			if not r.is_empty() and r.collider == player and player_alive():
				if player.try_evade():
					# dodged: the glob flies on through
					n.global_position = p1 + b.vel.normalized() * 1.2
					continue
				player.hurt(0.0 if _auto_god else float(b.dmg), p0)
				audio.play("hurt")
			_burst(p1 if r.is_empty() else r.position, Color("b36cff"), 10, 0.5)
			audio.play_at("splash", p1)
			n.queue_free()
			_bolts.erase(b)
		else:
			n.global_position = p1


# ------------------------------------------------------------------ shooting

## One Riftward blow landing on one enemy (melee.gd picks the targets). kind: "light", "heavy" or
## "phase"; `first` is the Phase Cut's first target (the one Seam Breaker marks). Returns
## "blocked" (a Bulwark's plates), "hit" or "kill".
func melee_hit(e, mv: Dictionary, kind: String, first: bool) -> String:
	var from: Vector3 = player.global_position
	var at: Vector3 = e.global_position + Vector3(0, minf(e.head_y * 0.6, 1.4), 0)
	var dir: Vector3 = (e.global_position - from)
	dir.y = 0.0
	dir = dir.normalized()
	if e.plates_block(from):
		audio.play_at("clang", at, randf_range(0.9, 1.1), 2.0)
		_burst(at - dir * 0.6, Color("e8f4ff"), 14, 0.35)
		player.shake(0.25)
		if _auto > 0.0:
			_auto_log.blocked = int(_auto_log.get("blocked", 0)) + 1
		return "blocked"
	var dmg := float(mv.dmg)
	var stagger := float(mv.stagger)
	if e.kind == "bulwark":
		# armour: only a heavy on an exposed seam staggers it, and that one twice as long
		stagger = stagger * float(mv.seam_stagger) if kind == "heavy" and e.seam_exposed(from) else 0.0
	elif e.kind == "apex":
		stagger = 0.0
	if kind == "heavy" and e.seam_mark > 0.0:
		dmg *= 1.0 + float(Campaign.MELEE.seam_bonus)
		e.seam_mark = 0.0
		hud.feed("SEAM BROKEN  +25%", Color("38dcff"))
	var kill: bool = e.hp - dmg <= 0.0
	e.hurt(dmg, at, false, dir * (2.5 if kind == "heavy" else 1.2), stagger)
	if kind == "phase" and first and not kill and campaign.gear.get("seam_breaker", 0) > 0:
		e.seam_mark = float(Campaign.MELEE.seam_mark)
	hud.hit(false, kill)
	audio.play_at("slash", at, randf_range(0.92, 1.08) * (0.8 if kind == "heavy" else 1.0), 0.0)
	_burst(at, Color("6fe8ff"), 16 if kind != "heavy" else 26, 0.5)
	_run.hits += 1
	_run.shots += 1
	if kind == "heavy":
		player.shake(0.35)
	if _auto > 0.0:
		_auto_log[kind] = int(_auto_log.get(kind, 0)) + 1
	return "kill" if kill else "hit"


func _on_perfect_dodge() -> void:
	audio.play("perfect", 1.0, -2.0)
	hud.perfect()


## Called by the weapons for every bullet or pellet. Returns where it stopped.
func fire_ray(origin: Vector3, dir: Vector3, dmg: float, head_mult: float, pierce: bool) -> Vector3:
	var space := get_world_3d().direct_space_state
	var exclude: Array[RID] = [player.get_rid()]
	var end := origin + dir * 200.0
	var last := end
	var hit_any := false
	_run.shots += 1
	for i in (12 if pierce else 1):
		var q := PhysicsRayQueryParameters3D.create(origin, end, 1 | 4, exclude)
		var r := space.intersect_ray(q)
		if r.is_empty():
			break
		last = r.position
		var col: Object = r.collider
		if col is Enemy and col.alive:
			var head: bool = col.is_headshot(r.position)
			var amount := dmg * (head_mult if head else 1.0)
			var kill: bool = col.hp - amount <= 0.0
			col.hurt(amount, r.position, head, dir * minf(dmg * 0.06, 5.0))
			hud.hit(head, kill)
			if not kill:
				audio.play("headshot" if head else "hit", randf_range(0.95, 1.05), -4.0 if not head else 0.0)
			_burst(r.position, Color("c9a6ff") if head else Color("8f4dd6"), 6 if not head else 12, 0.4)
			hit_any = true
			if not pierce:
				break
			exclude.append(col.get_rid())
			origin = r.position
		else:
			_burst(r.position + r.normal * 0.05, Color(0.9, 0.8, 0.6), 4, 0.25)
			break
	if hit_any:
		_run.hits += 1
	return last


func clear_line(a: Vector3, b: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _on_pulse(at: Vector3) -> void:
	audio.play("pulse")
	for e in enemies.duplicate():
		var d: Vector3 = e.global_position - at
		d.y = 0.0
		if d.length() < 6.5:
			var f := 1.0 - d.length() / 6.5
			e.hurt(40.0 + 40.0 * f, e.global_position + Vector3.UP, false, d.normalized() * (10.0 + 10.0 * f) + Vector3.UP)
	var ring := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 1.0
	s.height = 2.0
	ring.mesh = s
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.43, 0.85, 1.0, 0.35)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	ring.material_override = m
	_world.add_child(ring)
	ring.global_position = at + Vector3(0, 1, 0)
	ring.scale = Vector3.ONE * 0.3
	var tw := ring.create_tween().set_parallel()
	tw.tween_property(ring, "scale", Vector3(6.5, 2.0, 6.5), 0.35).set_ease(Tween.EASE_OUT)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.4)
	tw.chain().tween_callback(ring.queue_free)


func _on_player_hurt(amount: float, from: Vector3) -> void:
	if amount <= 0.0:
		return
	var local := player.global_transform.basis.inverse() * (from - player.global_position)
	hud.hurt(amount, atan2(local.z, local.x))


# ------------------------------------------------------------------ effects and drops

func _burst(at: Vector3, color: Color, n: int, size: float) -> void:
	if _world == null:
		return
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = true
	p.amount = n
	p.lifetime = 0.5
	p.explosiveness = 1.0
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 2.0 * size + 1.0
	p.initial_velocity_max = 5.0 * size + 2.0
	p.gravity = Vector3(0, -12, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.2
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE * 0.09 * maxf(size, 0.5)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	mesh.material = m
	p.mesh = mesh
	_world.add_child(p)
	p.global_position = at
	p.finished.connect(p.queue_free)


func _drop(at: Vector3, kind: String) -> void:
	var n := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.28
	s.height = 0.56
	n.mesh = s
	var c := Color("7dff8a") if kind == "health" else Color("6fd8ff")
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = 3.0
	n.material_override = m
	var l := OmniLight3D.new()
	l.light_color = c
	l.omni_range = 3.5
	l.light_energy = 1.2
	n.add_child(l)
	_world.add_child(n)
	n.global_position = Vector3(at.x, 0.7, at.z)
	_drops.append({"node": n, "kind": kind, "life": 25.0})


func _drops_step(dt: float) -> void:
	if not player_alive():
		return
	for d in _drops.duplicate():
		var n: Node3D = d.node
		d.life -= dt
		n.position.y = 0.7 + sin(Time.get_ticks_msec() / 300.0 + n.position.x) * 0.12
		n.rotation.y += dt * 2.0
		var near := Vector2(n.global_position.x - player.global_position.x, n.global_position.z - player.global_position.z).length() < 1.7
		if near:
			if d.kind == "health":
				player.heal(35.0)
				audio.play("heal")
				hud.feed("+35 health", Style.GOOD)
			else:
				player.arsenal.add_ammo(0.35)
				audio.play("pickup")
				hud.feed("+ammo", Style.CYAN)
		if near or d.life <= 0.0:
			n.queue_free()
			_drops.erase(d)


# ------------------------------------------------------------------ autoplay

func _autoplay_start() -> void:
	print("[autoplay] %.0fs, level %d, god=%s, glass=%d" % [_auto, _auto_level, _auto_god, _auto_glass])
	if _auto_menus:
		for s in ["main", "settings:0", "settings:1", "settings:2", "settings:3", "levels", "armoury", "howto"]:
			var parts: PackedStringArray = s.split(":")
			if parts.size() > 1:
				menus._settings_tab = int(parts[1])
			menus.show_screen(parts[0])
			for i in 3:
				await get_tree().process_frame
			await _shot_now("menu-" + s.replace(":", ""))
	start_level(_auto_level)
	if _auto_glass > 0:
		_auto_shop()        # spend the starting glass before the first wave (--glass)


func _auto_shot(name: String) -> void:
	if _auto > 0.0 and _auto_shots != "":
		_shot_now(name)


func _shot_now(name: String) -> void:
	if _auto_shots == "":
		return
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(_auto_shots)
	var img := get_viewport().get_texture().get_image()
	img.save_png(_auto_shots.path_join("%03d-%s.png" % [_auto_log.shots, name]))
	_auto_log.shots += 1


func _auto_shop() -> void:
	var c := campaign
	var guard := 0
	while guard < 40:
		guard += 1
		var nxt := c.next_weapon()
		if nxt != "" and c.can_buy(nxt):
			c.buy(nxt)
			_auto_log.bought.append(nxt)
			continue
		var best: String = player.arsenal.order[-1]
		if nxt == "" and c.owned[best] < Campaign.MAX_TIER and c.glass >= c.upgrade_cost(best):
			c.upgrade(best)
			_auto_log.bought.append(best + "+")
			continue
		var bought := false
		for g in ["plating", "medic", "capacitor", "satchel"]:
			if c.gear.get(g, 0) < int(Campaign.gear_def(g).max) and c.glass >= c.gear_cost(g) + (c.buy_cost(nxt) if nxt != "" else 0):
				c.buy_gear(g)
				_auto_log.bought.append(g)
				bought = true
				break
		if not bought:
			break
	_on_loadout()
	player.arsenal.switch_to(player.arsenal.order.size() - 1)


func _auto_next_level() -> void:
	if not menus.result.get("won", false):
		start_level(level_index)
		_auto_shop()
	elif level_index + 1 < Campaign.LEVELS.size():
		start_level(level_index + 1)
	else:
		_auto_finish()


func _autoplay(delta: float) -> void:
	_auto_t += delta
	if _auto_shots != "" and _auto_t >= _auto_next_shot and state == State.PLAYING:
		_auto_next_shot = _auto_t + (4.0 if _auto_shots_fast else 20.0)
		_auto_shot("play")
	if _auto_t >= _auto:
		_auto_finish()
		return
	if player == null or not player.alive or state != State.PLAYING:
		return
	if enemies.is_empty():
		_auto_quiet = 0.0
	else:
		_auto_quiet += delta
		if _auto_quiet >= AUTO_SOFTLOCK:
			_auto_quiet = -1e9  # once per stall
			_auto_log.softlocks += 1
			var where := enemies.map(func(e): return "%s %s" % [e.kind, e.global_position.snapped(Vector3.ONE * 0.1)])
			print("[autoplay] SOFT-LOCK: %s wave %d, %d enemies alive and none killed for %ds: %s; player at %s" % [level_def().id, wave, enemies.size(), int(AUTO_SOFTLOCK), where, player.global_position.snapped(Vector3.ONE * 0.1)])
	if _auto_melee and player.sword:
		_autoplay_melee(delta)
		return
	# pick the closest Hive we can see and aim a little below the top of its head
	var eye := player.camera.global_position
	var target = null
	var best := 1e9
	for e in enemies:
		var aim_at: Vector3 = e.global_position + Vector3(0, e.head_y * 0.75, 0)
		var d := eye.distance_to(aim_at)
		if d < best and clear_line(eye, aim_at):
			best = d
			target = e
	var move := Vector3.ZERO
	var a = player.arsenal
	if target:
		var aim_at: Vector3 = target.global_position + Vector3(0, target.head_y * 0.75, 0)
		player.bot_look = aim_at
		var fwd := -player.camera.global_basis.z
		player.bot_fire = fwd.angle_to((aim_at - eye).normalized()) < deg_to_rad(4.0) and target._rise <= 0.2
		# back away from the crowd, strafing; drift back toward the middle near walls
		var crowd := Vector3.ZERO
		for e in enemies:
			var d: Vector3 = player.global_position - e.global_position
			d.y = 0.0
			if d.length() < 12.0:
				crowd += d.normalized() * (12.0 - d.length())
		var away := crowd.normalized() if crowd.length() > 0.1 else Vector3.ZERO
		var side: Vector3 = (target.global_position - player.global_position).cross(Vector3.UP).normalized() * _auto_strafe
		var home := -player.global_position
		home.y = 0.0
		move = away * 0.9 + side * 0.6 + (home.normalized() * 0.5 if home.length() > 14.0 else Vector3.ZERO)
	elif not enemies.is_empty() and _auto_quiet > 6.0:
		# nobody in sight for a while: go and find the nearest one, as a player would
		player.bot_fire = false
		move = _auto_hunt()
		player.bot_look = player.global_position + move * 5.0 + Vector3(0, 1.6, 0)
	else:
		player.bot_fire = false
		player.bot_look = Vector3(0, 1.6, 0) + (player.global_position - Vector3(0, 0, 0)) * 0.0
		var home := -player.global_position
		home.y = 0.0
		if home.length() > 4.0:
			move = home.normalized()
		if a.ammo[a.current()] < int(a.current_stats().mag):
			a.start_reload()
	_auto_strafe_t -= delta
	if _auto_strafe_t <= 0.0:
		_auto_strafe_t = randf_range(1.5, 3.5)
		_auto_strafe = -_auto_strafe
	var local: Vector3 = player.global_transform.basis.inverse() * move
	player.bot_move = Vector3(clampf(local.x, -1, 1), 0, clampf(local.z, -1, 1))
	var close := 0
	for e in enemies:
		if e.global_position.distance_to(player.global_position) < 5.0:
			close += 1
	if close >= 3 and player.pulse_cd <= 0.0:
		player.pulse()
	# out of ammo on the current gun: fall back to the revolver
	if a.ammo[a.current()] == 0 and a.reserve[a.current()] == 0 and a.cur != 0:
		a.switch_to(0)


## Direction along the navigation mesh toward the nearest living enemy.
func _auto_hunt() -> Vector3:
	var near = null
	for e in enemies:
		if near == null or e.global_position.distance_to(player.global_position) < near.global_position.distance_to(player.global_position):
			near = e
	var path := NavigationServer3D.map_get_path(nav_map, player.global_position, near.global_position, true)
	# The player is narrower than the mesh's 0.5 m agent and can stand where it does not reach (the
	# 0.9 m slot behind the barge cabin). The path then starts from the nearest point on the mesh;
	# go there first, or the bot walks from the slot straight at the corner in the way (soak test).
	if not path.is_empty():
		var on: Vector3 = path[0] - player.global_position
		on.y = 0.0
		if on.length() > 0.3:
			return on.normalized()
	for p in path:
		var d: Vector3 = p - player.global_position
		d.y = 0.0
		if d.length() > 0.8:
			return d.normalized()
	var d: Vector3 = near.global_position - player.global_position
	d.y = 0.0
	return d.normalized()


## The sword bot: close in on the nearest Hive, light combo, heavy on an open Bulwark, roll out of
## a strike that is about to land (a perfect dodge is then followed by a Phase Cut).
func _autoplay_melee(delta: float) -> void:
	var p = player
	if not p.sword_out():
		p.toggle_sword()
	var me: Vector3 = p.global_position
	var target = null
	var best := 1e9
	for e in enemies:
		if e._rise > 0.2:
			continue
		var d: float = me.distance_to(e.global_position)
		if d < best:
			best = d
			target = e
	var move := Vector3.ZERO
	_auto_swing_cd -= delta
	if target:
		p.bot_look = target.global_position + Vector3(0, minf(target.head_y * 0.6, 1.5), 0)
		var to: Vector3 = target.global_position - me
		to.y = 0.0
		var gap: float = to.length() - 0.42 * float(target.def.size)
		if gap > 1.8:
			move = to.normalized()
		elif gap < 0.9:
			move = -to.normalized() * 0.5
		else:
			move = to.cross(Vector3.UP).normalized() * _auto_strafe * 0.5
		var fwd: Vector3 = -p.camera.global_basis.z
		var facing: bool = fwd.angle_to((p.bot_look - p.camera.global_position).normalized()) < deg_to_rad(20.0)
		if p.sword.phase_window > 0.0:
			p.bot_light = true
		elif facing and gap < 2.2 and _auto_swing_cd <= 0.0 and not p.rolling():
			var open_bulwark: bool = target.kind == "bulwark" and not target.plates_block(me)
			if open_bulwark and p.stamina >= 30.0:
				p.bot_heavy = true
			elif target.kind != "bulwark" and p.stamina >= 30.0:
				p.bot_light = true
			_auto_swing_cd = 0.12
		if target.kind == "bulwark" and target.plates_block(me):
			move = to.cross(Vector3.UP).normalized() * _auto_strafe   # circle for its flank
	else:
		var home := -me
		home.y = 0.0
		if home.length() > 4.0:
			move = home.normalized()
	_auto_strafe_t -= delta
	if _auto_strafe_t <= 0.0:
		_auto_strafe_t = randf_range(1.5, 3.5)
		_auto_strafe = -_auto_strafe
	var local: Vector3 = p.global_transform.basis.inverse() * move
	p.bot_move = Vector3(clampf(local.x, -1, 1), 0, clampf(local.z, -1, 1))
	var close := 0
	for e in enemies:
		if e.global_position.distance_to(me) < 4.0:
			close += 1
	if close >= 4 and p.pulse_cd <= 0.0:
		p.pulse()


func _auto_finish() -> void:
	if _auto < 0.0:
		return
	_auto = -1.0
	var c := campaign
	print("[autoplay] done: level %d wave %d, waves cleared %d, levels won %d, deaths %d" % [level_index, wave, _auto_log.waves, _auto_log.levels_won, _auto_log.deaths])
	print("[autoplay] soft-locks %d, enemies unstuck %d" % [_auto_log.softlocks, _auto_log.unstuck])
	print("[autoplay] glass %d, kills %d, owned %s, gear %s" % [c.glass, c.kills, c.owned, c.gear])
	var lv := {}
	for id in c.owned:
		lv[id] = "Lv %d (%d xp)" % [c.level_of(id), int(c.xp.get(id, 0))]
	lv[Campaign.MELEE_ID] = "Lv %d (%d xp)" % [c.level_of(Campaign.MELEE_ID), int(c.xp.get(Campaign.MELEE_ID, 0))]
	print("[autoplay] weapon levels %s" % lv)
	if player and player.sword:
		print("[autoplay] sword: light %d, heavy %d, phase %d, blocked %d, blade hits %d; dodges evaded %d, perfect %d, stamina %d" % [
			int(_auto_log.get("light", 0)), int(_auto_log.get("heavy", 0)), int(_auto_log.get("phase", 0)), int(_auto_log.get("blocked", 0)),
			player.sword.hits, player.evades, player.perfects, int(player.stamina)])
	for e in enemies:
		print("[autoplay] still alive: %s at %s, rising %.2f, hp %d" % [e.kind, e.global_position.snapped(Vector3.ONE * 0.1), e._rise, e.hp])
	if not _queue.is_empty():
		print("[autoplay] still queued: %s" % [_queue])
	print("[autoplay] bought: %s" % [_auto_log.bought])
	print("[autoplay] fps %d, screenshots %d" % [Engine.get_frames_per_second(), _auto_log.shots])
	if _auto_shots != "":
		await _shot_now("final")
	get_tree().quit()
