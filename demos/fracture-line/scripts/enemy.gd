## One Hive body: broodling, grunt, runner, spitter, bulwark or the Apex.
## Walks the navigation mesh to the player, attacks, takes hits, dies.
extends CharacterBody3D

const Campaign := preload("res://scripts/campaign.gd")
const Looks := preload("res://scripts/looks/registry.gd")

signal died(enemy, headshot: bool)
signal attack_hit(enemy, dmg: float)
signal spit(enemy, from: Vector3, to: Vector3)
signal roared(enemy)

var kind := "grunt"
var def: Dictionary
var hp := 1.0
var max_hp := 1.0
var dmg := 1.0
var speed := 1.0
var head_y := 1.5
var game                     # set by the game: player, enemies, nav map
var nav_map: RID             # the navigation map baked for this enemy's size (level.gd nav_map_for)
var alive := true

var _path: PackedVector3Array = []
var _path_i := 0
var _repath := 0.0
var _attack_cd := 0.0
var _windup := -1.0
var _spit_wind := -1.0
const SPIT_WINDUP := 0.5
var _spit_cd := 2.0
var _rise := 0.7
var _flash := 0.0
var _stagger := 0.0
var _knock := Vector3.ZERO
var _t := 0.0
var _zig := 0.0
var _charge := 0.0
var _charge_cd := 6.0
var _roar_cd := 12.0
var _windup_total := 0.35
var look: Node3D             # what it looks like (scripts/looks); nothing here depends on it
var seam_mark := 0.0         # Seam Breaker: time left on a Phase Cut's mark
var _mark_light: OmniLight3D
# stuck watchdog: an enemy that wants to move but has not for a while re-paths, then is
# moved to a spawn point (a wave must never hang on one body wedged where nobody can reach)
var _probe_t := 0.0
var _probe_pos := Vector3.INF
var stuck_t := 0.0
const STUCK_REPATH := 4.0
const STUCK_RESPAWN := 10.0


## Capsule [radius, height] of an enemy kind. level.gd bakes navigation for these sizes.
static func body_size(k: String) -> Vector2:
	var s: float = Campaign.ENEMIES[k].size
	var r := 0.42 * s
	if k == "broodling":
		return Vector2(r, 0.84 * s + 0.3)
	return Vector2(r, maxf(1.8 * s, r * 2.0))


func setup(k: String, difficulty: Dictionary, game_ref) -> void:
	kind = k
	def = Campaign.ENEMIES[k]
	game = game_ref
	max_hp = float(def.hp) * float(difficulty.hp)
	hp = max_hp
	dmg = float(def.dmg) * float(difficulty.dmg)
	speed = float(def.speed) * randf_range(0.9, 1.1)
	_zig = randf() * TAU
	collision_layer = 4
	collision_mask = 1
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	var body := body_size(k)
	cap.radius = body.x
	cap.height = body.y
	nav_map = game_ref.level.nav_map_for(k) if game_ref and game_ref.level else RID()
	cs.shape = cap
	cs.position.y = cap.height / 2.0
	add_child(cs)
	head_y = cap.height * 0.8   # the head sits on top of the capsule
	var style: String = game_ref.settings.data.video.get("enemy_models", "forged") if game_ref else "classic"
	look = Looks.make(k, def, style)
	add_child(look)


# ------------------------------------------------------------------ behaviour

func _physics_process(dt: float) -> void:
	if not alive or game == null:
		return
	_t += dt
	_flash = maxf(_flash - dt, 0.0)
	look.set_flash(_flash > 0.0)
	if seam_mark > 0.0:
		seam_mark = maxf(seam_mark - dt, 0.0)
		_show_mark(seam_mark > 0.0)
	if _rise > 0.0:
		# climbing out of the fracture
		_rise -= dt
		look.set_rise(_rise / 0.7)
		if _rise <= 0.0:
			look.set_rise(0.0)
		return
	var player: Node3D = game.player
	var to_player: Vector3 = player.global_position - global_position
	to_player.y = 0.0
	var dist := to_player.length()
	_attack_cd = maxf(_attack_cd - dt, 0.0)
	_stagger = maxf(_stagger - dt, 0.0)
	var move := Vector3.ZERO
	var spd := speed * (0.35 if _stagger > 0.0 else 1.0)
	if kind == "apex":
		spd = _apex(dt, dist, to_player, spd)
	if _windup >= 0.0:
		_windup -= dt
		if _windup < 0.0:
			if dist <= float(def.reach) + 0.6 and game.player_alive():
				attack_hit.emit(self, dmg)
			_attack_cd = 1.1 if kind != "apex" else 1.6
	elif def.has("ranged"):
		move = _spitter(dt, dist, to_player)
	elif dist <= float(def.reach) and _attack_cd <= 0.0 and game.player_alive():
		_windup = 0.35 if kind != "bulwark" else 0.55
		_windup_total = _windup
	elif dist > float(def.reach) * 0.8:
		move = _steer(to_player, dist)
	if _charge > 0.0:
		move = to_player.normalized()
	# keep out of each other's way
	var sep := Vector3.ZERO
	for o in game.enemies:
		if o == self:
			continue
		var d: Vector3 = global_position - o.global_position
		d.y = 0.0
		var r: float = (float(def.size) + float(o.def.size)) * 0.45
		var l := d.length()
		if l < r and l > 0.001:
			sep += d / l * (r - l) / r
	var v := (move * spd + sep * 3.0) + _knock
	_knock = _knock.move_toward(Vector3.ZERO, dt * 18.0)
	velocity.x = v.x
	velocity.z = v.z
	velocity.y = velocity.y - 20.0 * dt if not is_on_floor() else -0.5
	move_and_slide()
	_step_up(Vector3(v.x, 0.0, v.z))
	_unwedge(Vector3(v.x, 0.0, v.z), dt)
	if global_position.y < -5.0:
		global_position = game.level.spawns[0] + Vector3(0, 0.5, 0)
	_watch_stuck(dt, move, dist)
	# face the player, animate
	if to_player.length() > 0.1:
		# a Bulwark turns slowly behind its plates, so getting round it opens its flank
		var turn := 2.2 if kind == "bulwark" else 10.0
		rotation.y = lerp_angle(rotation.y, atan2(to_player.x, to_player.z), minf(dt * turn, 1.0))
	look.animate(dt, Vector2(velocity.x, velocity.z).length(), _windup if _spit_wind < 0.0 else _spit_wind, _windup_total)


func _steer(to_player: Vector3, dist: float) -> Vector3:
	_repath -= get_physics_process_delta_time()
	var target: Vector3 = game.player.global_position
	if dist < 5.0 and game.clear_line(global_position + Vector3(0, 0.5, 0), target):
		_path = []
		var d := to_player.normalized()
		if kind == "runner":
			d = d.rotated(Vector3.UP, sin(_t * 3.0 + _zig) * 0.5)
		return d
	if _repath <= 0.0 or (_path_i >= _path.size() and not _holding):
		_repath = randf_range(0.35, 0.6)
		_path = NavigationServer3D.map_get_path(nav_map, global_position, target, true)
		_path_i = 1
	# Move on to the next corner only this close to the current one. The mesh keeps paths 0.5 m
	# from walls (0.75 m for a Bulwark's), only a little more than the bodies need: turning 0.6 m
	# early cut wall ends close enough to catch a grunt's shoulder (soak tests, the dock stairs).
	while _path_i < _path.size() and Vector2(_path[_path_i].x - global_position.x, _path[_path_i].z - global_position.z).length() < WAYPOINT_REACHED:
		_path_i += 1
	_holding = false
	if _path_i < _path.size():
		var d := _path[_path_i] - global_position
		d.y = 0.0
		var n := d.normalized()
		if kind == "runner" and dist > 6.0:
			n = n.rotated(Vector3.UP, sin(_t * 3.0 + _zig) * 0.45)
		return n
	# The path is used up. If it ended next to the player, close in; if the player is somewhere
	# this body's mesh doesn't reach (a perch, or a gap only smaller Hive fit), hold here rather
	# than press into whatever is in between: that read as stuck and got it respawned.
	_holding = not _path.is_empty() and Vector2(_path[-1].x - target.x, _path[-1].z - target.z).length() > HOLD_GAP
	return Vector3.ZERO if _holding else to_player.normalized()


func _spitter(dt: float, dist: float, to_player: Vector3) -> Vector3:
	_spit_cd -= dt
	var eye := global_position + Vector3(0, head_y, 0)
	var sees: bool = game.clear_line(eye, game.player.global_position + Vector3(0, 1.2, 0))
	if _spit_wind >= 0.0:
		# braced windup: the look plays its attack clip; the glob leaves as the jaw opens
		_spit_wind -= dt
		if _spit_wind < 0.0 and game.player_alive():
			spit.emit(self, eye + to_player.normalized() * 0.6, game.player.global_position + Vector3(0, 1.0, 0))
		return Vector3.ZERO
	if sees and dist < float(def.reach) and _spit_cd <= 0.0 and game.player_alive():
		_spit_cd = randf_range(2.0, 2.8)
		_spit_wind = SPIT_WINDUP
		_windup_total = SPIT_WINDUP
	if not sees or dist > float(def.reach) * 0.9:
		return _steer(to_player, dist)
	if dist < 8.0:
		return -to_player.normalized()
	return to_player.normalized().rotated(Vector3.UP, PI / 2.0) * 0.5 * signf(sin(_t * 0.5 + _zig))


func _apex(dt: float, dist: float, to_player: Vector3, spd: float) -> float:
	_charge_cd -= dt
	_roar_cd -= dt
	if _charge > 0.0:
		_charge -= dt
		if dist < float(def.reach) and _attack_cd <= 0.0:
			attack_hit.emit(self, dmg * 1.3)
			_attack_cd = 1.6
			_charge = 0.0
		return spd * 3.2
	if _charge_cd <= 0.0 and dist > 7.0 and dist < 24.0:
		_charge_cd = randf_range(6.0, 9.0)
		_charge = 1.3
		roared.emit(self)
	if _roar_cd <= 0.0:
		_roar_cd = randf_range(14.0, 18.0)
		roared.emit(self)
		game.summon_brood(global_position, 6)
	return spd


## The navigation mesh is baked to climb just under MAX_STEP (level.gd: agent_max_climb); a capsule
## alone climbs only ~0.15 m, so paths over kerbs, grate edges and rock lips ended against
## them. Blocked on the floor with room above and ground within MAX_STEP ahead: step up.
const MAX_STEP := 0.5

func _step_up(want: Vector3) -> void:
	if is_on_floor() and is_on_wall() and want.length() >= 0.1:
		_try_step(want)


## Raise by MAX_STEP, move 0.2 m along `want`, and come down on what is there. False when there is
## no head room, it is still blocked when raised (a wall, not a step), or nothing is within a step
## below (a drop, left to the path).
func _try_step(want: Vector3) -> bool:
	var xf := global_transform
	var ahead := want.normalized() * 0.2
	if test_move(xf, Vector3(0, MAX_STEP, 0)):
		return false
	var up := xf.translated(Vector3(0, MAX_STEP, 0))
	if test_move(up, ahead):
		return false
	var over := up.translated(ahead)
	var hit := KinematicCollision3D.new()
	if test_move(over, Vector3(0, -MAX_STEP, 0), hit):
		global_position = over.origin + hit.get_travel()
		return true
	return false


## move_and_slide can hold a body that wants to move: a large capsule pressed into the crease of a
## sloped rock (the face reads as floor, so _step_up never runs), or balanced on an edge right at
## floor_max_angle (no collision at all, yet no motion), or any body on the seam between two floor
## boxes, where a sideways move hits the floor itself with no travel. Soak tests left enemies parked
## like this until the watchdog moved them. After a quarter second of trying, step over it, or lift
## off the floor by a few centimetres and slip along, or, if it is inside something, surface.
var _wedged_t := 0.0

func _unwedge(want: Vector3, dt: float) -> void:
	var real := get_real_velocity()
	real.y = 0.0
	if want.length() < 0.5 or real.length() > want.length() * 0.15:
		_wedged_t = 0.0
		return
	_wedged_t += dt
	if _wedged_t < 0.25:
		return
	_wedged_t = 0.0
	if _try_step(want):
		return
	var lift := Vector3(0, 0.06, 0)
	var ahead := want.normalized() * 0.15
	if test_move(global_transform, lift) and test_move(global_transform, ahead) and test_move(global_transform, -ahead):
		_surface()
		return
	if not test_move(global_transform, lift):
		global_position += lift
	move_and_collide(ahead)


## A body that is blocked every way, up included, is inside the level's geometry, which
## move_and_slide does not always push it out of: a runner zigzagging at full speed into a rock
## on the Wasteland slope ended up inside it and stayed there. Put it back on the nearest point of
## its navigation mesh, at the first height there with room for it.
func _surface() -> void:
	var p := NavigationServer3D.map_get_closest_point(nav_map, global_position)
	if p.distance_to(global_position) > 2.0:
		return
	for i in 6:
		var xf := Transform3D(global_basis, p + Vector3(0, 0.05 + 0.1 * i, 0))
		if not test_move(xf, Vector3(0, 0.06, 0)) and not test_move(xf, Vector3(0.1, 0, 0)) and not test_move(xf, Vector3(-0.1, 0, 0)):
			global_position = xf.origin
			velocity.y = 0.0
			return


## How close to a path corner counts as reached (see _steer).
const WAYPOINT_REACHED := 0.3

## How far from the player its path may end before an enemy holds at the end instead of pressing on.
const HOLD_GAP := 1.5
var _holding := false        # at the end of its path, the player out of its reach (re-paths on the timer)

## How far short of the arena's main area the best path may end before the enemy counts as stranded.
const STRANDED_GAP := 1.0
var stranded_t := 0.0


func _watch_stuck(dt: float, move: Vector3, dist: float) -> void:
	_probe_t += dt
	if _probe_t < 1.0:
		return
	_probe_t = 0.0
	var moved := _probe_pos == Vector3.INF or global_position.distance_to(_probe_pos) > 0.3
	_probe_pos = global_position
	# Stranded: it fell into a pocket the navigation mesh doesn't join to the rest of the level,
	# so no path reaches the arena's main area (where the player starts). A spitter there keeps
	# shooting, so it never counts as stuck below. Measured against the start, not the player:
	# a player on a perch the mesh doesn't reach must not strand every enemy at once.
	if not moved and dist > float(def.reach) + 1.0:
		var home := NavigationServer3D.map_get_closest_point(nav_map, game.level.player_start)
		var p := NavigationServer3D.map_get_path(nav_map, global_position, home, true)
		var end_gap := INF if p.is_empty() else p[-1].distance_to(home)
		stranded_t = stranded_t + 1.0 if end_gap > STRANDED_GAP else 0.0
		if stranded_t >= STUCK_RESPAWN:
			stranded_t = 0.0
			stuck_t = 0.0
			_probe_pos = Vector3.INF
			game.unstick(self, "stranded")
			return
	else:
		stranded_t = 0.0
	# not stuck: it moved, it does not want to move, or it is fighting
	var engaged := _windup >= 0.0 or _spit_wind >= 0.0 or dist <= float(def.reach) + 1.0
	if moved or move == Vector3.ZERO or engaged or _stagger > 0.0:
		stuck_t = 0.0
		return
	stuck_t += 1.0
	if stuck_t == STUCK_REPATH:
		_path = []
		_repath = 0.0
	elif stuck_t >= STUCK_RESPAWN:
		stuck_t = 0.0
		_probe_pos = Vector3.INF
		game.unstick(self)


## stagger < 0: the usual flinch from a shot. stagger >= 0 (the sword): that long a stagger, and a
## real one (0.3 s or more) breaks off an attack being wound up.
func hurt(amount: float, at: Vector3, headshot: bool, knock := Vector3.ZERO, stagger := -1.0) -> void:
	if not alive or _rise > 0.25:
		return
	hp -= amount
	_flash = 0.06
	if stagger >= 0.0:
		_stagger = maxf(_stagger, stagger)
		if stagger >= 0.3:
			_windup = -1.0
			_spit_wind = -1.0
			_attack_cd = maxf(_attack_cd, 0.3)
	elif kind != "bulwark" and kind != "apex":
		_stagger = 0.12
	_knock += knock * (0.25 if kind in ["bulwark", "apex"] else 1.0)
	if hp <= 0.0:
		alive = false
		died.emit(self, headshot)


## Start the defeat. The body stops blocking shots and movement at once; returns how long the
## look needs before the node can be freed.
func defeat() -> float:
	collision_layer = 0
	collision_mask = 0
	set_physics_process(false)
	return look.die()


## A Bulwark's front plates turn a blade aside, unless the plate is lifted to strike (its windup)
## or the blow comes from the flank or behind.
func plates_block(from: Vector3) -> bool:
	if kind != "bulwark" or _windup >= 0.0:
		return false
	var to := from - global_position
	to.y = 0.0
	var fwd := global_basis.z
	fwd.y = 0.0
	return to.length() > 0.01 and rad_to_deg(fwd.normalized().angle_to(to.normalized())) < 60.0


## An armour seam is exposed: a Bulwark hit where its plates are not in the way.
func seam_exposed(from: Vector3) -> bool:
	return kind == "bulwark" and not plates_block(from)


func _show_mark(on: bool) -> void:
	if _mark_light == null:
		_mark_light = OmniLight3D.new()
		_mark_light.light_color = Color("38dcff")
		_mark_light.light_energy = 2.5
		_mark_light.omni_range = 2.5 * float(def.size)
		_mark_light.position.y = head_y * 0.6
		add_child(_mark_light)
	_mark_light.visible = on
	_mark_light.light_energy = 2.0 + sin(_t * 18.0) * 1.0


func is_headshot(at: Vector3) -> bool:
	return kind != "broodling" and at.y - global_position.y >= head_y
