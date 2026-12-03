# Times behaviour-tree ticks: 1,000 agents sharing one soldier-like tree.
# godot --headless --path kit/tests -s bench_bt.gd
extends SceneTree


class Soldier:
	extends RefCounted
	var hp := 100.0
	var ammo := 30
	var t := 0

	func low_hp() -> bool:
		return hp < 30.0

	func sees_enemy() -> bool:
		t += 1
		return t % 7 < 4

	func shoot() -> int:
		ammo -= 1
		if ammo <= 0:
			ammo = 30
		return BTNode.SUCCESS

	func move() -> int:
		return BTNode.RUNNING if t % 3 else BTNode.SUCCESS

	func take_cover() -> int:
		hp += 5.0
		return BTNode.SUCCESS


func _process(_d: float) -> bool:
	var tree := BT.selector([
		BT.sequence([BT.condition(&"low_hp"), BT.action(&"take_cover")], true),
		BT.sequence([BT.condition(&"sees_enemy"), BT.cooldown(BT.action(&"shoot"), 0.3)], true),
		BT.sequence([BT.check(&"waypoint", "exists"), BT.action(&"move"), BT.wait(0.5, 0.5)]),
		BT.set_value(&"waypoint", 1),
	], true)
	var ctxs: Array[BTContext] = []
	for i in 1000:
		ctxs.append(BTContext.new(Soldier.new(), i))
	var ticks := 100
	var t0 := Time.get_ticks_usec()
	for k in ticks:
		for c in ctxs:
			c.delta = 0.1
			c.time += 0.1
			c.tick_count += 1
			tree.tick(c)
	var us := float(Time.get_ticks_usec() - t0) / ticks
	print("BENCH 1000 agents: %.2f ms per tick of all agents (%.1f us per agent)" % [us / 1000.0, us / 1000.0])
	quit()
	return false
