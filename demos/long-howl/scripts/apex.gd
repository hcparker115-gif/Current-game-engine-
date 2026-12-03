# The Apex: a Hive body carrying every strain, torn free of a fracture mid-night.
# It thinks with a Current Kit behaviour tree (the BTPlayer child "Brain"):
#   1. Mia close?   charge her (every 5 s at most)
#   2. otherwise    roar, calling a pack of runners (every 11 s at most)
#   3. wounded?     hunt down whoever hurt it (for 4 s after each wound)
#   4. otherwise    stalk the fullest house still standing and smash it open
# The tree only decides; _physics_process moves the body. Too big for the streets,
# it strides straight over the rooftops.
class_name Apex
extends Node2D

const SPEED := 62.0
const CHARGE_SPEED := 430.0
const MAX_HP := 700.0

var night: Node2D
var hp := MAX_HP
var alive := false
var woke := false
var charge_left := 0.0
var charge_dir := Vector2.ZERO
var charge_hit := false
var goal := Vector2.ZERO
var prey: Dictionary = {}
var hurt_flash := 0.0
var hurt_at := -100.0

@onready var brain: BTPlayer = $Brain


func _ready() -> void:
	visible = false
	brain.active = false
	brain.tree = BT.selector([
		BT.sequence([BT.condition(&"mia_near", [150.0]), BT.cooldown(BT.action(&"charge"), 5.0)]),
		BT.cooldown(BT.action(&"roar"), 11.0),
		BT.sequence([BT.condition(&"wounded", [4.0]), BT.action(&"hunt")]),
		BT.action(&"stalk"),
	])


func awaken(at: Vector2) -> void:
	position = at
	goal = at
	alive = true
	woke = true
	visible = true
	brain.active = true
	night.rings.append({"pos": at, "t0": night.t, "r": 120.0, "color": night.C_HIVE})


func hurt(amount: float) -> void:
	if not alive:
		return
	hp -= amount
	hurt_flash = 1.0
	hurt_at = night.t
	if hp <= 0.0:
		alive = false
		visible = false
		brain.active = false
		night.apex_down = true
		night.rings.append({"pos": position, "t0": night.t, "r": 160.0, "color": Color.WHITE})


# ---------------------------------------------------------------- the tree's leaves

func mia_near(radius: float) -> bool:
	return night.mia_hp > 0.0 and position.distance_to(night.mia.position) < radius


func charge() -> int:
	if charge_left <= 0.0 and charge_dir == Vector2.ZERO:
		var to_mia: Vector2 = night.mia.position - position
		charge_dir = to_mia.normalized() if to_mia.length() > 1.0 else Vector2.from_angle(night.t)
		charge_left = 0.5
		charge_hit = false
	if charge_left > 0.0:
		return BTNode.RUNNING
	charge_dir = Vector2.ZERO
	return BTNode.SUCCESS


func wounded(seconds: float) -> bool:
	return night.t - hurt_at < seconds and night.mia_hp > 0.0


func hunt() -> bool:
	# Close in, but circle at arm's length between charges rather than stand on her.
	var away: Vector2 = position - night.mia.position
	goal = night.mia.position + (away.normalized() if away.length() > 1.0 else Vector2.UP) * 90.0
	return true


func roar() -> void:
	night.rings.append({"pos": position, "t0": night.t, "r": 110.0, "color": night.C_HIVE})
	for i in 18:
		var p := position + Vector2.from_angle(TAU * i / 18.0) * 30.0
		if night.crowd.count() < night.MAX_HIVE:
			night.crowd.spawn(night.k_runner, p, 12.0, 4.0, 0.6, true)


func stalk() -> bool:
	if prey.is_empty() or prey.broken or prey.people <= 0:
		prey = {}
		var most := 0
		for h in night.houses:
			if not h.broken and h.people > most:
				most = h.people
				prey = h
	if prey.is_empty():
		goal = night.mia.position
		return true
	var r: Rect2 = night._house_rect(prey)
	goal = r.get_center()
	if r.grow(14.0).has_point(position):
		prey.hp -= 9.0  # about 90 a second at the tree's 10 ticks per second
		if prey.hp <= 0.0 and not prey.broken:
			night.break_house(prey)
	return true


# ---------------------------------------------------------------- body

func _physics_process(delta: float) -> void:
	if not alive or night.over:
		return
	hurt_flash = maxf(0.0, hurt_flash - delta * 4.0)
	if charge_left > 0.0:
		charge_left -= delta
		position += charge_dir * CHARGE_SPEED * delta
		if not charge_hit and position.distance_to(night.mia.position) < 24.0:
			charge_hit = true
			night.hurt_mia(30.0)
	else:
		position = position.move_toward(goal, SPEED * delta)
	position = position.clamp(Vector2(8, 8), Vector2(night.W * night.T - 8, night.H * night.T - 8))
	queue_redraw()


func _draw() -> void:
	var c := Color("#ff5fc8").lerp(Color.WHITE, hurt_flash)
	var spikes := PackedVector2Array()
	for i in 14:
		var r := 22.0 if i % 2 == 0 else 13.0
		spikes.append(Vector2.from_angle(TAU * i / 14.0 + night.t * 0.6) * r)
	draw_colored_polygon(spikes, Color(c, 0.85))
	draw_circle(Vector2.ZERO, 7.0, Color("#2a0d24"))
	draw_arc(Vector2.ZERO, 28.0, -PI / 2, -PI / 2 + TAU * hp / MAX_HP, 32, c, 2.0)
