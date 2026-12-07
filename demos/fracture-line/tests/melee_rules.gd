## The Riftward and the dodge roll, checked in the real game: damage per move, the finisher's
## cleave, stamina costs and refusal, Bulwark plates (front blocks, flank and a lifted plate open
## the seam, double stagger), the roll's distance and evade windows, Phase Cut after a perfect
## dodge (its refund), and Seam Breaker's mark.
##   godot --path demos/fracture-line -s tests/melee_rules.gd
extends SceneTree

const Campaign := preload("res://scripts/campaign.gd")

var game
var p
var bad := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(what: String, ok: bool, got = null) -> void:
	print("  [%s] %s%s" % ["PASS" if ok else "FAIL", what, "" if got == null else ": " + str(got)])
	bad += 0 if ok else 1


func _wait(sec: float) -> void:
	var t := 0.0
	while t < sec:
		await physics_frame
		t += 1.0 / Engine.physics_ticks_per_second


## An enemy `dist` metres in front of the player, standing still (its own AI off), facing `face`
## radians away from the player (0: facing the player).
func _enemy(kind: String, dist: float, side := 0.0, face := 0.0):
	var fwd: Vector3 = -p.global_basis.z
	fwd.y = 0.0
	var right := fwd.cross(Vector3.UP).normalized()
	game._spawn(kind, p.global_position + fwd.normalized() * dist + right * side)
	var e = game.enemies[-1]
	e._rise = 0.0
	e.look.set_rise(0.0)
	e.set_physics_process(false)
	var to: Vector3 = p.global_position - e.global_position
	e.rotation.y = atan2(to.x, to.z) + face
	return e


func _clear() -> void:
	for e in game.enemies.duplicate():
		game.enemies.erase(e)
		e.queue_free()
	await physics_frame


func _swing(kind: String) -> void:
	if kind == "heavy":
		p.sword.press_heavy()
	else:
		p.sword.press_light()
	await _wait(1.0)


func _run() -> void:
	var scene: Node = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await process_frame
	game = scene
	game.start_level(0)
	game._countdown = -1.0          # no waves: this test places its own Hive
	p = game.player
	await _wait(0.3)
	_check("the Riftward is there", p.sword != null)
	p.toggle_sword()
	await _wait(0.5)
	_check("drawn: blade formed, gun down", p.sword.deploy >= 1.0 and not p.arsenal.visible, p.sword.deploy)

	print("light combo")
	var g = _enemy("bulwark", 1.6, 0.0, PI)       # a Bulwark facing away: a big target with no plates in the way
	var hp0: float = g.hp
	p.sword.press_light()
	_check("a light costs 6 stamina", is_equal_approx(p.stamina, 94.0), p.stamina)
	await _wait(1.0)
	_check("swing 1 deals 34", is_equal_approx(hp0 - g.hp, 34.0), hp0 - g.hp)
	p.sword._combo_t = 1.0
	hp0 = g.hp
	await _swing("light")
	_check("swing 2 deals 38", is_equal_approx(hp0 - g.hp, 38.0), hp0 - g.hp)
	p.sword._combo_t = 1.0
	hp0 = g.hp
	await _swing("light")
	_check("swing 3 (finisher) deals 52", is_equal_approx(hp0 - g.hp, 52.0), hp0 - g.hp)
	await _clear()

	print("finisher cleave")
	var brood: Array = []
	for k in 4:
		brood.append(_enemy("grunt", 1.5 + k * 0.15, -1.2 + k * 0.8))
	p.sword.combo = 2
	p.sword._combo_t = 1.0
	await _swing("light")
	var hurt := 0
	for b in brood:
		if not b.alive or b.hp < b.max_hp:
			hurt += 1
	_check("the finisher cleaves up to 3 targets", hurt == 3, hurt)
	await _clear()
	p.sword.combo = 0
	p.sword._combo_t = 0.0

	print("stamina")
	p.stamina = 100.0
	g = _enemy("bulwark", 1.6, 0.0, PI)
	p.sword.press_heavy()
	_check("a heavy costs 24", is_equal_approx(p.stamina, 76.0), p.stamina)
	await _wait(1.0)
	p.stamina = 5.0
	hp0 = g.hp
	await _swing("light")
	_check("not enough stamina: no swing", g.hp == hp0 and p.stamina < 6.0 + 25.0 * 1.0, p.stamina)
	p._since_spend = 0.0
	p.stamina = 50.0
	await _wait(0.5)
	_check("no regen inside 0.75 s", is_equal_approx(p.stamina, 50.0), p.stamina)
	await _wait(1.25)
	_check("then 25 per second (1.0 s of regen: 75)", absf(p.stamina - 75.0) < 2.0, p.stamina)
	await _clear()

	print("Bulwark plates")
	p.stamina = 100.0
	g = _enemy("bulwark", 1.7)
	hp0 = g.hp
	await _swing("heavy")
	_check("front plates block a heavy", g.hp == hp0, hp0 - g.hp)
	g.rotation.y += PI / 2.0       # turned: its flank to the player
	p.stamina = 100.0
	await _swing("heavy")
	_check("a heavy into the flank deals 92", is_equal_approx(hp0 - g.hp, 92.0), hp0 - g.hp)
	_check("and staggers twice as long (1.2 s)", g._stagger > 0.6, g._stagger)
	g.rotation.y -= PI / 2.0       # facing again, but lifting a plate to strike
	g._windup = 0.5
	g._stagger = 0.0
	p.stamina = 100.0
	hp0 = g.hp
	p.sword.press_heavy()
	await _wait(0.6)
	_check("a lifted plate opens the seam", g.hp < hp0 and g._windup < 0.0, hp0 - g.hp)
	await _wait(0.5)
	await _clear()

	print("dodge roll")
	p.stamina = 100.0
	await _wait(0.4)
	var start: Vector3 = p.global_position
	p.roll()
	_check("a roll costs 22", is_equal_approx(p.stamina, 78.0), p.stamina)
	await _wait(0.04)
	_check("no evade before 0.08 s", not p.try_evade())
	await _wait(0.07)
	_check("evade at 0.08-0.16 s is perfect", p.try_evade() and p.perfects == 1 and p.sword.phase_window > 0.3, p._roll_t)
	await _wait(0.2)
	_check("no evade after 0.28 s", not p.try_evade(), p._roll_t)
	await _wait(0.4)
	var moved := Vector2(p.global_position.x - start.x, p.global_position.z - start.z).length()
	_check("travels 3.0 m (backward with no input)", absf(moved - 3.0) < 0.25 and not p.rolling(), moved)
	p.roll()
	_check("0.25 s cooldown after recovery", not p.rolling())
	await _wait(0.3)

	print("Phase Cut and Seam Breaker")
	game.campaign.gear["seam_breaker"] = 1
	p.global_position = game.level.player_start     # open ground behind again
	await _wait(0.8)                                # (the start point is above the ground: land first)
	g = _enemy("bulwark", 1.9, 0.0, PI)
	p.stamina = 60.0
	p.roll()
	await _wait(0.1)
	p.try_evade()
	var before: float = p.stamina
	hp0 = g.hp
	var p0: Vector3 = p.global_position
	p.sword.press_light()
	_check("a light inside the window is a Phase Cut", p.sword.move == "phase" and not p.rolling(), p.sword.move)
	await _wait(0.6)
	_check("Phase Cut deals 76", is_equal_approx(hp0 - g.hp, 76.0), hp0 - g.hp)
	_check("costs 8, refunds 12 on its first hit", p.stamina >= before - 8.0 + 12.0 - 0.01, p.stamina - before)
	var lunge := Vector2(p.global_position.x - p0.x, p.global_position.z - p0.z).length()
	_check("lunges forward, up to 0.8 m", lunge > 0.05 and lunge <= 0.85, lunge)
	_check("Seam Breaker marks it for 3 s", g.seam_mark > 2.0, g.seam_mark)
	p.stamina = 100.0
	hp0 = g.hp
	await _swing("heavy")
	_check("the next heavy deals +25% and spends the mark", is_equal_approx(hp0 - g.hp, 92.0 * 1.25) and g.seam_mark == 0.0, hp0 - g.hp)
	await _clear()

	print("sword XP")
	var xp0: int = game.campaign.xp.get(Campaign.MELEE_ID, 0)
	g = _enemy("broodling", 1.4)
	p.stamina = 100.0
	await _swing("light")
	_check("a sword kill gives the Riftward XP", int(game.campaign.xp.get(Campaign.MELEE_ID, 0)) > xp0)
	p.toggle_sword()
	await _wait(0.4)
	_check("stowed: the gun is back", p.arsenal.visible and not p.sword.drawn)
	print("melee rules: %d failed" % bad)
	quit(1 if bad > 0 else 0)
