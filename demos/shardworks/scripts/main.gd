## Shardworks: wires the economy (rules), the world (3D), the HUD and the sound
## together, handles input, and keeps the save.
##
## For testing: run with `-- --autoplay=SECONDS [--speed=N] [--shots=DIR]` and a bot
## plays through the real input path (clicks at screen positions), takes
## screenshots, prints a summary and quits. Autoplay never touches the real save.
extends Node3D

const Economy := preload("res://scripts/economy.gd")
const World := preload("res://scripts/world.gd")
const Hud := preload("res://scripts/hud.gd")
const Sfx := preload("res://scripts/sfx.gd")
const SAVE_PATH := "user://shardworks.json"

var e: Economy
var world: World
var hud: Hud
var sfx: Sfx
var save: SaveFile
var _save_timer := 0.0
var _dragging := false

var _auto := 0.0              # autoplay seconds (0 = a person is playing)
var _auto_shots := ""
var _auto_start := 0.0         # autoplay only: glass to start with
var _auto_next_shot := 0.0
var _auto_click := 0.0
var _auto_log := {"clicks": 0, "picked": {}, "errors": 0}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autoplay="):
			_auto = float(a.substr(11))
		elif a.begins_with("--speed="):
			Engine.time_scale = float(a.substr(8))
		elif a.begins_with("--shots="):
			_auto_shots = a.substr(8)
		elif a.begins_with("--start-glass="):
			_auto_start = float(a.substr(14))
	e = Economy.new(7 if _auto > 0.0 else 0)
	world = World.new()
	add_child(world)
	sfx = Sfx.new()
	add_child(sfx)
	hud = Hud.new()
	add_child(hud)
	hud.setup(e)
	e.toast.connect(hud.toast)
	e.event.connect(_on_event)
	hud.buy.connect(func(id, n): _buy(id, n))
	hud.buy_turret.connect(func(): _deny_unless(e.buy_turret()))
	hud.buy_upgrade.connect(func(id): _deny_unless(e.buy_upgrade(id)))
	hud.accept_contract.connect(func(): e.accept_contract())
	hud.seal.connect(func(): e.seal(); _store())
	hud.reset.connect(_reset)
	hud.mute_toggled.connect(func(m): sfx.muted = m)
	get_tree().set_auto_accept_quit(false)
	save = SaveFile.new(SAVE_PATH if _auto == 0.0 else "user://autoplay.json", Economy.SAVE_VERSION)
	if _auto > 0.0:
		save.erase()
	_load()
	if _auto > 0.0 and _auto_start > 0.0:
		e.earn(_auto_start)


func _load() -> void:
	var data := save.load()
	if save.status == SaveFile.Status.NEW or data.is_empty() or not data.has("glass"):
		hud.toast("A fracture has opened under the foundry floor. Its glass is yours to cut.", "big")
		return
	var away := e.from_save(data)
	if float(away.earned) >= 1.0:
		hud.tell("Welcome back to the foundry.\n\nYou were away %s. Your machines kept cutting at half speed: +%s glass." % [
			Economy.fmt_time(away.away), Economy.fmt(away.earned)])


func _store() -> void:
	if _auto == 0.0:
		save.store(e.to_save())


func _reset() -> void:
	save.erase()
	e = Economy.new()
	e.toast.connect(hud.toast)
	e.event.connect(_on_event)
	hud.e = e
	hud.menu.visible = false
	hud.toast("A fresh fracture. A fresh foundry.", "big")
	_store()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_store()
		get_tree().quit()


func _process(delta: float) -> void:
	var dt := minf(delta, 0.1)
	if not hud.is_blocking():
		e.step(dt)
	world.sync(e, dt)
	hud.refresh(dt)
	_save_timer += delta
	if _save_timer > 15.0:
		_save_timer = 0.0
		_store()
	if _auto > 0.0:
		_autoplay(dt)


# ------------------------------------------------------------------ input

func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and not ev.echo:
		if ev.keycode == KEY_ESCAPE:
			hud.toggle_menu()
		elif ev.keycode == KEY_SPACE and not hud.is_blocking():
			_click_at(world.screen_of(Vector3(0, 2.4, 0.8)))
		return
	if hud.is_blocking():
		return
	if ev is InputEventMouseButton:
		if ev.button_index == MOUSE_BUTTON_LEFT and ev.pressed:
			_click_at(ev.position)
		elif ev.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = ev.pressed
		elif ev.button_index == MOUSE_BUTTON_WHEEL_UP and ev.pressed:
			world.zoom(0.92)
		elif ev.button_index == MOUSE_BUTTON_WHEEL_DOWN and ev.pressed:
			world.zoom(1.08)
	elif ev is InputEventMouseMotion and _dragging:
		world.orbit(ev.relative.x, ev.relative.y)


func _click_at(pos: Vector2) -> String:
	var hit := world.pick(pos)
	var kind: String = hit.get("kind", "")
	match kind:
		"shard":
			var r := e.click_shard()
			world.shard_hit(r.crit)
			var at: Vector3 = hit.pos + Vector3(0, 0.6, 0)
			if r.crit:
				world.float_number("CLEAN CUT  +" + Economy.fmt(r.value), at, World.CYAN.lerp(Color.WHITE, 0.4), true)
				sfx.play("crit")
			else:
				world.float_number("+" + Economy.fmt(r.value), at)
				sfx.play("click", 1.0 + e.combo * 0.025, -4.0)
		"crawler":
			e.hit_crawler(int(hit.id))
		"flare":
			e.click_flare()
		"pad":
			var id: String = hit.id
			if e.cracked[id] > 0:
				var done := e.click_repair(id)
				if not done:
					sfx.play("repair", 1.0 + e.repair[id] * 0.06)
					world.float_number("%d/%d" % [e.repair[id], e.repair_need()], hit.pos + Vector3(0, 1.0, 0), Color("ff6b8e"))
			else:
				_buy(id, 1)
	return kind


func _buy(id: String, n: int) -> void:
	_deny_unless(e.buy(id, n))


func _deny_unless(ok: bool) -> void:
	if not ok:
		sfx.play("deny")


func _on_event(name: String, d: Dictionary) -> void:
	if _auto > 0.0 and name in ["surge", "cracked", "flare_up"]:
		_auto_next_shot = minf(_auto_next_shot, e.time + (4.0 if name == "surge" else 0.3))
	match name:
		"buy":
			world.pop_pad(d.id)
			sfx.play("buy", 1.0 + minf(d.count, 50) * 0.004)
		"turret", "upgrade":
			sfx.play("upgrade")
		"hit":
			sfx.play("hit")
		"kill":
			var p: Vector2 = d.pos
			world.burst(Vector3(p.x, 0.5, p.y))
			world.float_number("+" + Economy.fmt(d.reward), Vector3(p.x, 1.2, p.y), Color("d9a8ff"))
			sfx.play("kill")
		"cracked":
			var pp := Economy.pad_pos(d.id)
			world.burst(Vector3(pp.x, 1.2, pp.y))
			world._shake = 0.6
			sfx.play("crack")
		"repaired":
			sfx.play("fixed")
		"surge_warning":
			sfx.play("alarm", 1.0, -6.0)
		"spawn":
			sfx.play("spawn", 1.0, -10.0)
		"turret_fire":
			world.turret_fire(d.turret, d.pos)
			sfx.play("zap", 1.0, -8.0)
		"flare_up":
			sfx.play("flare_up", 1.0, -4.0)
		"flare":
			sfx.play("flare")
			if d.get("kind", "") == "lucky":
				world.float_number("+" + Economy.fmt(d.value), d.pos + Vector3(0, 0.6, 0), Color("ffd060"), true)
		"contract_offer":
			sfx.play("flare_up", 0.8, -8.0)
		"contract_done":
			sfx.play("contract")
		"contract_failed":
			sfx.play("fail")
		"seal":
			sfx.play("seal")
			world._shake = 1.5


# ------------------------------------------------------------------ autoplay (tests)

func _autoplay(dt: float) -> void:
	if hud.popup.visible:
		hud.popup.visible = false
	_auto_click -= dt
	if _auto_click <= 0.0:
		_auto_click = 1.0 / 6.0
		var target := Vector3(0, 2.4, 0.8)
		if not e.flare.is_empty():
			target = world._flare_node.global_position
		elif not e.crawlers.is_empty():
			var c: Dictionary = e.crawlers[0]
			target = Vector3(c.pos.x, 0.4, c.pos.y)
		else:
			for m in Economy.MACHINES:
				if e.cracked[m.id] > 0:
					var p := Economy.pad_pos(m.id)
					target = Vector3(p.x, 1.2, p.y)
					break
		var kind := _click_at(world.screen_of(target))
		_auto_log.clicks += 1
		_auto_log.picked[kind] = _auto_log.picked.get(kind, 0) + 1
		if e.contract.get("state", "") == "offered":
			hud.accept_contract.emit()
	# shop through the HUD's own signals
	for u in Economy.UPGRADES:
		if e.upgrade_visible(u) and e.glass >= float(u.cost):
			hud.buy_upgrade.emit(u.id)
	if e.turrets < mini(e.stats.surges, 4) and e.glass >= e.turret_cost():
		hud.buy_turret.emit()
	var best := ""
	var best_v := 0.0
	for m in Economy.MACHINES:
		if e.unlocked(m.id):
			var v: float = float(m.rate) * e.machine_mult(m.id) / e.cost(m.id)
			if v > best_v:
				best_v = v
				best = m.id
	if best != "" and e.glass >= e.cost(best):
		hud.buy.emit(best, 1)
	if e.can_seal() and e.seals == 0 and e.time > _auto * 0.7:
		hud.seal.emit()
	var t: float = e.time
	if _auto_shots != "" and t >= _auto_next_shot:
		_auto_next_shot += maxf(_auto / 12.0, 5.0)
		await RenderingServer.frame_post_draw
		DirAccess.make_dir_recursive_absolute(_auto_shots)
		get_viewport().get_texture().get_image().save_png(_auto_shots.path_join("t%05d.png" % int(t)))
	if t >= _auto:
		print("AUTOPLAY %s" % JSON.stringify({"time": t, "glass_per_s": e.base_gps(), "lifetime": e.lifetime,
			"machines": e.counts, "turrets": e.turrets, "upgrades": e.upgrades.keys(), "stats": e.stats,
			"clicks": _auto_log.clicks, "picked": _auto_log.picked, "seals": e.seals, "fps": Engine.get_frames_per_second()}))
		_auto = 0.0
		get_tree().quit()
