## The player's guns: the models in hand, ammo, firing, spread, recoil,
## reloading and switching. Hits are resolved by the game (fire_ray).
extends Node3D

const Campaign := preload("res://scripts/campaign.gd")
## The forged models (content/guns), by weapon id. Settings → Video → Gun models picks these or the
## classic built-in ones; the stats are the same either way.
const FORGED := {
	"revolver": preload("res://scripts/looks/relay_six.gd"),
	"breacher": preload("res://scripts/looks/breacher.gd"),
	"storm": preload("res://scripts/looks/swift.gd"),
	"rifle": preload("res://scripts/looks/longwatch.gd"),
	"lance": preload("res://scripts/looks/javelin.gd"),
	"minigun": preload("res://scripts/looks/bastion.gd"),
}
const HARD_LIGHT := Color("38dcff")
const CYAN := Color("6fd8ff")
const BLUE := Color("3d8bff")

var campaign
var game
var audio
var order: Array[String] = []        # owned weapons, in ladder order
var cur := 0
var stats := {}                      # id -> stats at the current tier
var ammo := {}                       # id -> rounds in the magazine
var reserve := {}                    # id -> spare rounds (-1 = endless)
var models := {}                     # id -> Node3D
var muzzles := {}                    # id -> Node3D
var _cool := 0.0
var _reload := 0.0                   # time left on a reload
var _reload_len := 1.0
var _swap := 0.0
var bloom := 0.0
var spin := 0.0                      # minigun spin-up, 0..1
var _spin_sound := 0.0
var _kick := 0.0
var _flash: OmniLight3D
var _flash_mesh: MeshInstance3D
var _flash_t := 0.0
var _tracers: Array[MeshInstance3D] = []
var _tracer_i := 0
var _t := 0.0
var _sway := Vector2.ZERO
var aim := 0.0                       # 0 hip, 1 aimed
var shots_fired := 0
var forged := {}                     # id -> the forged model's script node, for guns that use one
var _trigger := false
var _charge := 0.0                   # beam guns: 0..1 of the charge-up while the trigger is held
var beaming := false                 # a beam gun's beam is on
var _beam_end := Vector3.ZERO
var _hum := 0.0
var _beam: MeshInstance3D


func setup(c, g, a) -> void:
	campaign = c
	game = g
	audio = a
	_flash = OmniLight3D.new()
	_flash.light_color = Color("ffd9a0")
	_flash.omni_range = 6.0
	_flash.light_energy = 0.0
	add_child(_flash)
	_flash_mesh = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.22, 0.22)
	_flash_mesh.mesh = q
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.albedo_color = Color(1.0, 0.85, 0.55, 1.0)
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_mesh.material_override = fm
	_flash_mesh.visible = false
	add_child(_flash_mesh)
	var tm := CylinderMesh.new()
	tm.top_radius = 0.012
	tm.bottom_radius = 0.012
	tm.height = 1.0
	tm.radial_segments = 4
	for i in 24:
		var t := MeshInstance3D.new()
		t.mesh = tm
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(1.0, 0.9, 0.6, 0.8)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		t.material_override = m
		t.visible = false
		t.top_level = true
		add_child(t)
		_tracers.append(t)
	# a beam gun's beam: one stretched cylinder, drawn from the muzzle to whatever it last hit
	_beam = MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.02
	bm.bottom_radius = 0.02
	bm.height = 1.0
	bm.radial_segments = 8
	_beam.mesh = bm
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	bmat.albedo_color = Color(0.5, 0.95, 1.0, 0.9)
	_beam.material_override = bmat
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.top_level = true
	_beam.visible = false
	add_child(_beam)
	refresh_loadout(true)


## After the armoury: rebuild stats and models for everything owned. Refill if asked.
func refresh_loadout(refill: bool) -> void:
	var keep: String = order[cur] if cur < order.size() else "revolver"
	order.clear()
	for w in Campaign.WEAPONS:
		if campaign.owned.has(w.id):
			order.append(w.id)
	for id in order:
		var old_tier: int = stats[id].tier if stats.has(id) else -1
		stats[id] = campaign.stats(id)
		if not models.has(id):
			var m := _build_model(id)
			m.visible = false
			add_child(m)
			models[id] = m
		if refill or old_tier != stats[id].tier or not ammo.has(id):
			ammo[id] = stats[id].mag
			reserve[id] = stats[id].reserve
	cur = maxi(order.find(keep), 0)
	for id in models:
		models[id].visible = id == order[cur]


func current() -> String:
	return order[cur]


func current_stats() -> Dictionary:
	return stats[order[cur]]


func reloading() -> float:
	return 0.0 if _reload <= 0.0 else 1.0 - _reload / _reload_len


func switch_to(i: int) -> void:
	if i < 0 or i >= order.size() or i == cur:
		return
	cur = i
	_reload = 0.0
	_swap = 0.3
	spin = 0.0
	_charge = 0.0
	beaming = false
	for id in models:
		models[id].visible = id == order[cur]
	audio.play("swap")


func cycle(step: int) -> void:
	switch_to(posmod(cur + step, order.size()))


func start_reload() -> void:
	var id := current()
	var s: Dictionary = stats[id]
	if _reload > 0.0 or ammo[id] >= int(s.mag) or reserve[id] == 0:
		return
	_reload_len = float(s.reload) if not s.get("per_shell", false) else float(s.reload)
	_reload = _reload_len
	beaming = false
	_charge = 0.0
	if forged.has(id):
		forged[id].on_reload_start()      # forged guns play their own reload beats
	else:
		audio.play("reload" if not s.get("per_shell", false) else "shell")


## One frame of shooting. `trigger` is held, `pressed` is this frame's press.
func tick(dt: float, trigger: bool, pressed: bool, aiming: bool, moving: float, airborne: bool) -> Dictionary:
	_t += dt
	var id := current()
	var s: Dictionary = stats[id]
	_cool = maxf(_cool - dt, 0.0)
	_swap = maxf(_swap - dt, 0.0)
	bloom = maxf(bloom - dt * 3.0, 0.0)
	aim = move_toward(aim, 1.0 if aiming and _reload <= 0.0 else 0.0, dt * 7.0)
	var out := {"fired": false, "kick": 0.0}
	# reloading
	if _reload > 0.0:
		if s.get("per_shell", false) and pressed and ammo[id] > 0:
			_reload = 0.0                     # a shotgun can stop loading to fire
		else:
			_reload -= dt
			if _reload <= 0.0:
				if s.get("per_shell", false):
					ammo[id] += 1
					if reserve[id] > 0:
						reserve[id] -= 1
					if ammo[id] < int(s.mag) and reserve[id] != 0:
						_reload = _reload_len
						audio.play("shell")
				else:
					var need: int = int(s.mag) - ammo[id]
					var take: int = need if reserve[id] < 0 else mini(need, reserve[id])
					ammo[id] += take
					if reserve[id] > 0:
						reserve[id] -= take
	# the minigun has to spin up
	if s.has("spin"):
		spin = move_toward(spin, 1.0 if trigger and _reload <= 0.0 else 0.0, dt / float(s.spin))
		_spin_sound -= dt
		if spin > 0.05 and _spin_sound <= 0.0 and trigger:
			_spin_sound = 0.6
			if spin < 0.95:
				audio.play("spin", 0.8 + spin * 0.5, -6.0)
	_trigger = trigger
	var want: bool = trigger if s.auto else pressed
	# a beam gun charges while the trigger is held, then keeps its beam on until let go or empty
	if s.get("beam", false):
		var holding: bool = trigger and _reload <= 0.0 and _swap <= 0.0 and ammo[id] > 0
		if holding:
			if _charge == 0.0:
				audio.play("collar", 1.0, -4.0)
			_charge = minf(_charge + dt / float(s.charge), 1.0)
		else:
			_charge = 0.0
		var was := beaming
		beaming = holding and _charge >= 1.0
		if beaming and not was:
			audio.play("lance", 1.1, -2.0)
		_hum -= dt
		if beaming and _hum <= 0.0:
			_hum = 0.22
			audio.play("beam", randf_range(0.97, 1.03), -8.0)
		want = beaming or (trigger and ammo[id] <= 0)
	if want and _reload <= 0.0 and _swap <= 0.0 and _cool <= 0.0 and (not s.has("spin") or spin >= 1.0):
		if ammo[id] <= 0:
			if pressed:
				audio.play("empty")
			if reserve[id] != 0:
				start_reload()
			_cool = 0.25
		else:
			_fire(s, moving, airborne)
			out.fired = true
			out.kick = float(s.kick) * (0.5 if aim > 0.5 else 1.0)
			if ammo[id] == 0 and reserve[id] != 0:
				start_reload()
	_animate(dt, moving)
	return out


func spread_deg(moving: float, airborne: bool) -> float:
	var s: Dictionary = stats[current()]
	var sp: float = float(s.spread) * (1.0 + moving * 0.7 + (1.2 if airborne else 0.0)) + bloom
	return sp * lerpf(1.0, 0.35 if int(s.pellets) == 1 else 0.7, aim)


func _fire(s: Dictionary, moving: float, airborne: bool) -> void:
	var id := current()
	ammo[id] -= 1
	shots_fired += 1
	_cool = 1.0 / float(s.rate)
	var cam: Camera3D = get_viewport().get_camera_3d()
	var origin := cam.global_position
	var fwd := -cam.global_basis.z
	var sp := deg_to_rad(spread_deg(moving, airborne))
	var muzzle: Vector3 = muzzles[id].global_position
	var n := int(s.pellets)
	for p in n:
		var dir := fwd
		if s.get("fan", false):
			# a flat fan: pellets spaced across the width, a little jitter, barely any height
			var a := (float(p) + 0.5) / float(n) * 2.0 - 1.0 + randf_range(-0.08, 0.08)
			dir = (fwd + cam.global_basis.x * tan(sp * 1.3 * a) + cam.global_basis.y * tan(sp * randf_range(-0.15, 0.15))).normalized()
		elif sp > 0.0:
			var a := randf() * TAU
			var r := sqrt(randf()) * sp
			dir = (fwd + cam.global_basis.x * cos(a) * tan(r) + cam.global_basis.y * sin(a) * tan(r)).normalized()
		var hit: Vector3 = game.fire_ray(origin, dir, float(s.dmg), float(s.head), s.get("pierce", false))
		if s.get("beam", false):
			_beam_end = hit
		elif p < 3 or randf() < 0.3:
			_tracer(muzzle, hit, s.get("pierce", false), forged.has(id))
	bloom = minf(bloom + float(s.spread) * 0.35 + 0.15, 4.0)
	_kick = 0.3 if s.get("beam", false) else 1.0
	_flash_t = 0.05
	_flash.global_position = muzzle
	_flash_mesh.global_position = muzzle
	var hard_light: bool = forged.has(id)
	_flash.light_color = CYAN if s.get("pierce", false) or hard_light else Color("ffd9a0")
	(_flash_mesh.material_override as StandardMaterial3D).albedo_color = Color(0.6, 0.95, 1.0) if hard_light else Color(1.0, 0.85, 0.55)
	_flash_mesh.visible = not s.get("beam", false)
	if hard_light:
		forged[id].on_fire()
	if s.get("beam", false):
		_flash_t = 0.0                    # the beam is its own light
	elif id == "revolver" and hard_light:
		audio.play("relay", randf_range(0.97, 1.03))
	else:
		audio.play(id, 1.0 if id != "minigun" else randf_range(0.95, 1.08), -2.0 if id in ["storm", "minigun"] else 0.0)


func _tracer(from: Vector3, to: Vector3, beam: bool, hard_light := false) -> void:
	var t := _tracers[_tracer_i]
	_tracer_i = (_tracer_i + 1) % _tracers.size()
	var len := from.distance_to(to)
	if len < 0.5:
		return
	t.global_position = (from + to) / 2.0
	t.look_at(to, Vector3.UP if absf((to - from).normalized().y) < 0.99 else Vector3.RIGHT)
	t.rotate_object_local(Vector3.RIGHT, PI / 2.0)
	var w := 4.0 if beam else (0.6 if hard_light else 1.0)   # hard light draws a thin, straight trace
	t.scale = Vector3(w, len, w)
	var m: StandardMaterial3D = t.material_override
	m.albedo_color = Color(0.55, 0.85, 1.0, 0.95) if beam else (Color(HARD_LIGHT, 0.85) if hard_light else Color(1.0, 0.9, 0.6, 0.7))
	t.visible = true
	t.set_meta("age", 0.0)
	t.set_meta("life", 0.18 if beam else 0.05)


func _animate(dt: float, moving: float) -> void:
	_kick = move_toward(_kick, 0.0, dt * 9.0)
	_flash_t -= dt
	_flash.light_energy = 3.0 if _flash_t > 0.0 else (1.5 if beaming else 0.0)
	if beaming:
		_flash.global_position = muzzles[current()].global_position
	_flash_mesh.visible = _flash_t > 0.0 and not beaming
	if _flash_mesh.visible:
		_flash_mesh.rotation.z = randf() * TAU
	for t in _tracers:
		if t.visible:
			var age: float = t.get_meta("age") + dt
			t.set_meta("age", age)
			var life: float = t.get_meta("life")
			var m: StandardMaterial3D = t.material_override
			m.albedo_color.a = clampf(1.0 - age / life, 0.0, 1.0) * 0.9
			if age > life:
				t.visible = false
	var m: Node3D = models[current()]
	var hip := Vector3(0.26, -0.24, -0.5)
	var ads := Vector3(0.0, -0.16, -0.38)
	var bob: Vector3 = Vector3(sin(_t * 9.0) * 0.012, absf(cos(_t * 9.0)) * 0.012, 0) * moving * float(game.head_bob_scale())
	var dip := Vector3(0, -0.25, 0) * (sin(clampf(reloading(), 0.0, 1.0) * PI) if _reload > 0.0 else 0.0)
	var swap_off := Vector3(0, -0.35, 0) * (_swap / 0.3)
	m.position = hip.lerp(ads, aim) + bob + dip + swap_off + Vector3(0, 0, 0.06 * _kick) + Vector3(-_sway.x, _sway.y, 0) * 0.002
	m.rotation = Vector3(0.12 * _kick + (0.6 * sin(reloading() * PI) if _reload > 0.0 else 0.0), 0, 0)
	_sway = _sway.lerp(Vector2.ZERO, dt * 8.0)
	_beam.visible = beaming
	if beaming:
		var from: Vector3 = muzzles[current()].global_position
		var len := from.distance_to(_beam_end)
		if len > 0.05:
			_beam.global_position = (from + _beam_end) / 2.0
			_beam.look_at(_beam_end, Vector3.UP if absf((_beam_end - from).normalized().y) < 0.99 else Vector3.RIGHT)
			_beam.rotate_object_local(Vector3.RIGHT, PI / 2.0)
			var w := 1.0 + sin(_t * 70.0) * 0.15
			_beam.scale = Vector3(w, len, w)
	if forged.has(current()):
		var s: Dictionary = stats[current()]
		forged[current()].update(dt, {"ammo": int(ammo[current()]), "mag": int(s.mag), "rate": float(s.rate),
			"reload": reloading() if _reload > 0.0 else -1.0, "kick": _kick, "trigger": _trigger, "spin": spin,
			"beam": beaming, "charging": _charge})
	elif current() == "minigun":
		var barrels: Node3D = m.get_node("Barrels")
		barrels.rotate_z(dt * spin * 40.0)


func sway(rel: Vector2) -> void:
	_sway += rel.limit_length(30.0) * 0.2


func refill_all() -> void:
	for id in order:
		ammo[id] = stats[id].mag
		reserve[id] = stats[id].reserve


func add_ammo(frac: float) -> void:
	for id in order:
		if int(stats[id].reserve) > 0:
			reserve[id] = mini(reserve[id] + int(ceil(int(stats[id].reserve) * frac)), int(stats[id].reserve))


# ------------------------------------------------------------------ models

func _mat(c: Color, glow := 0.0, metal := 0.7, rough := 0.35) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metal
	m.roughness = rough
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	return m


func _part(parent: Node3D, size: Vector3, pos: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = m
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _tube(parent: Node3D, r: float, len: float, pos: Vector3, m: Material, sides := 10) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = len
	c.radial_segments = sides
	mi.mesh = c
	mi.material_override = m
	mi.position = pos
	mi.rotation.x = PI / 2.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _build_model(id: String) -> Node3D:
	var root := Node3D.new()
	var gun := _mat(Color("2c3038"))
	var steel := _mat(Color("8a93a3"), 0.0, 0.9, 0.25)
	var grip := _mat(Color("3a2a20"), 0.0, 0.1, 0.8)
	var glow := _mat(CYAN, 3.0)
	var blue := _mat(BLUE, 2.0)
	var muzzle := Node3D.new()
	root.add_child(muzzle)
	match id:
		_ when str(game.settings.data.video.get("gun_models", "forged")) == "forged" and FORGED.has(id) and FORGED[id].available():
			var g: Node3D = FORGED[id].new()
			root.add_child(g)
			muzzle.position = g.build(audio) + g.view
			g.position = g.view
			forged[id] = g
		"revolver":
			_tube(root, 0.022, 0.26, Vector3(0, 0.03, -0.2), steel)
			_tube(root, 0.045, 0.08, Vector3(0, 0.02, -0.04), gun, 6)
			_part(root, Vector3(0.05, 0.06, 0.14), Vector3(0, 0.03, 0.03), gun)
			var g := _part(root, Vector3(0.045, 0.13, 0.05), Vector3(0, -0.05, 0.09), grip)
			g.rotation.x = -0.35
			_part(root, Vector3(0.01, 0.012, 0.2), Vector3(0, 0.065, -0.17), glow)
			muzzle.position = Vector3(0, 0.03, -0.34)
		"breacher":
			_tube(root, 0.028, 0.6, Vector3(0, 0.03, -0.28), steel)
			_tube(root, 0.024, 0.45, Vector3(0, -0.02, -0.25), gun)
			_part(root, Vector3(0.06, 0.05, 0.1), Vector3(0, -0.02, -0.28), grip)   # pump
			_part(root, Vector3(0.065, 0.08, 0.22), Vector3(0, 0.01, 0.05), gun)
			var st := _part(root, Vector3(0.05, 0.09, 0.26), Vector3(0, -0.03, 0.26), grip)
			st.rotation.x = 0.15
			_part(root, Vector3(0.012, 0.012, 0.3), Vector3(0.036, 0.04, -0.1), blue)
			muzzle.position = Vector3(0, 0.03, -0.6)
		"storm":
			_part(root, Vector3(0.06, 0.08, 0.32), Vector3(0, 0.02, -0.05), gun)
			_tube(root, 0.018, 0.16, Vector3(0, 0.03, -0.28), steel)
			_part(root, Vector3(0.04, 0.16, 0.05), Vector3(0, -0.09, -0.06), gun)       # magazine
			var g := _part(root, Vector3(0.045, 0.1, 0.05), Vector3(0, -0.06, 0.07), grip)
			g.rotation.x = -0.3
			_part(root, Vector3(0.062, 0.012, 0.2), Vector3(0, 0.065, -0.05), glow)
			muzzle.position = Vector3(0, 0.03, -0.37)
		"rifle":
			_part(root, Vector3(0.06, 0.09, 0.5), Vector3(0, 0.02, -0.1), gun)
			_tube(root, 0.016, 0.3, Vector3(0, 0.03, -0.48), steel)
			_part(root, Vector3(0.04, 0.14, 0.06), Vector3(0, -0.09, -0.08), gun)
			_part(root, Vector3(0.05, 0.09, 0.22), Vector3(0, -0.01, 0.24), gun)
			var g := _part(root, Vector3(0.045, 0.1, 0.05), Vector3(0, -0.07, 0.07), grip)
			g.rotation.x = -0.3
			_tube(root, 0.025, 0.16, Vector3(0, 0.1, -0.08), steel)                     # scope
			_part(root, Vector3(0.008, 0.008, 0.02), Vector3(0, 0.1, -0.17), glow)
			_part(root, Vector3(0.062, 0.01, 0.4), Vector3(0, 0.068, -0.1), blue)
			muzzle.position = Vector3(0, 0.03, -0.64)
		"lance":
			_part(root, Vector3(0.08, 0.1, 0.55), Vector3(0, 0.02, -0.15), _mat(Color("d8dee8"), 0.0, 0.6, 0.2))
			for k in 4:
				_tube(root, 0.045, 0.03, Vector3(0, 0.02, -0.08 - k * 0.1), glow, 12)
			_tube(root, 0.02, 0.2, Vector3(0, 0.02, -0.5), blue)
			var g := _part(root, Vector3(0.045, 0.1, 0.05), Vector3(0, -0.07, 0.07), grip)
			g.rotation.x = -0.3
			var l := OmniLight3D.new()
			l.light_color = CYAN
			l.light_energy = 0.6
			l.omni_range = 0.8
			l.position = Vector3(0, 0.05, -0.2)
			root.add_child(l)
			muzzle.position = Vector3(0, 0.02, -0.62)
		"minigun":
			var barrels := Node3D.new()
			barrels.name = "Barrels"
			barrels.position = Vector3(0, 0.0, -0.3)
			root.add_child(barrels)
			for k in 6:
				var a := TAU * k / 6.0
				_tube(barrels, 0.013, 0.5, Vector3(cos(a) * 0.04, sin(a) * 0.04, 0), steel, 6)
			_tube(barrels, 0.05, 0.04, Vector3(0, 0, -0.2), gun, 12)
			_tube(root, 0.075, 0.24, Vector3(0, 0, 0.02), gun, 12)
			_part(root, Vector3(0.12, 0.12, 0.14), Vector3(0.07, -0.08, 0.05), _mat(Color("4a3a24"), 0.0, 0.3, 0.6))   # ammo box
			_part(root, Vector3(0.03, 0.03, 0.2), Vector3(0, 0.09, 0.0), glow)
			var hd := _part(root, Vector3(0.04, 0.12, 0.05), Vector3(0, 0.12, 0.08), grip)
			hd.rotation.x = 0.2
			muzzle.position = Vector3(0, 0.0, -0.58)
			root.scale = Vector3(1.15, 1.15, 1.15)
	muzzles[id] = muzzle
	return root
