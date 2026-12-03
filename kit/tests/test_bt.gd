# Behaviour-tree runtime tests: every node kind, aborts, reactivity, seeded
# randomness, the player's fixed ticks, sharing one tree, and saving a tree.
# Run (after copying ../addons here): godot --headless --path kit/tests -s test_bt.gd
extends SceneTree

var fails := 0
var checks := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("  FAIL " + what)


class Agent:
	extends RefCounted
	var log: Array[String] = []
	var results := {}  # method -> status to return
	var aborted: Array[String] = []

	func act(n: String) -> int:
		log.append(n)
		return results.get(n, BTNode.SUCCESS)

	func sees(flag: bool) -> bool:
		log.append("sees")
		return flag

	func stop(n: String) -> void:
		aborted.append(n)

	func with_ctx(ctx: BTContext, n: String) -> int:
		log.append("%s@%d" % [n, ctx.tick_count])
		return BTNode.SUCCESS


func a(n: String) -> BTAction:
	return BT.action(&"act", [n], false, &"stop")


func ctx_for(agent: Agent, seed := 0) -> BTContext:
	return BTContext.new(agent, seed)


func run(tree: BTNode, c: BTContext, ticks: int, dt := 0.1) -> int:
	var s := -1
	for i in ticks:
		c.delta = dt
		c.time += dt
		c.tick_count += 1
		s = tree.tick(c)
	return s


var _ran := false


# The first frame: the scene tree is live, so nodes get _ready.
func _process(_delta: float) -> bool:
	if _ran:
		return false
	_ran = true
	_composites()
	_reactive()
	_parallel()
	_decorators()
	_leaves()
	_random()
	_player()
	_sharing_and_saving()
	_validation()
	print("%d checks, %d failed" % [checks, fails])
	print("BT OK" if fails == 0 else "BT FAILED")
	quit(1 if fails else 0)
	return false


func _composites() -> void:
	var ag := Agent.new()
	var c := ctx_for(ag)
	var seq := BT.sequence([a("1"), a("2"), a("3")])
	check(run(seq, c, 1) == BT.SUCCESS and ag.log == ["1", "2", "3"], "sequence runs all in order")
	ag.log.clear()
	ag.results = {"2": BT.FAILURE}
	check(run(seq, c, 1) == BT.FAILURE and ag.log == ["1", "2"], "sequence stops at a failure")
	ag.log.clear()
	ag.results = {"2": BT.RUNNING}
	check(run(seq, c, 1) == BT.RUNNING, "sequence running")
	ag.log.clear()
	ag.results = {}
	check(run(seq, c, 1) == BT.SUCCESS and ag.log == ["2", "3"], "non-reactive sequence resumes at the running child")
	ag.log.clear()
	var sel := BT.selector([a("1"), a("2"), a("3")])
	ag.results = {"1": BT.FAILURE}
	check(run(sel, c, 1) == BT.SUCCESS and ag.log == ["1", "2"], "selector stops at the first success")
	ag.log.clear()
	ag.results = {"1": BT.FAILURE, "2": BT.FAILURE, "3": BT.FAILURE}
	check(run(sel, c, 1) == BT.FAILURE and ag.log == ["1", "2", "3"], "selector fails when all fail")
	check(run(BT.sequence([]), c, 1) == BT.SUCCESS and run(BT.selector([]), c, 1) == BT.FAILURE, "empty composites")


func _reactive() -> void:
	var ag := Agent.new()
	var c := ctx_for(ag)
	var see := {"v": true}
	var guard := BT.when(func(_x): return see.v, "can_see")
	var chase := a("chase")
	var tree := BT.selector([BT.sequence([guard, chase], true), a("patrol")])
	ag.results = {"chase": BT.RUNNING}
	check(run(tree, c, 2) == BT.RUNNING and chase.is_running(c), "guarded chase runs")
	see.v = false
	check(run(tree, c, 1) == BT.SUCCESS and ag.log.back() == "patrol", "guard fails: falls through to patrol")
	check(ag.aborted == ["chase"] and not chase.is_running(c), "running chase was aborted")
	# Reactive selector: a higher-priority branch interrupts a lower one.
	ag.log.clear()
	ag.aborted.clear()
	var alarm := {"v": false}
	var flee := a("flee")
	var work := a("work")
	ag.results = {"work": BT.RUNNING, "flee": BT.RUNNING}
	var tree2 := BT.selector([BT.sequence([BT.when(func(_x): return alarm.v), flee]), work], true)
	run(tree2, c, 3)
	check(work.is_running(c) and ag.log.count("work") == 3, "work runs while no alarm")
	alarm.v = true
	run(tree2, c, 1)
	check(flee.is_running(c) and ag.aborted == ["work"], "alarm interrupts work")
	# Non-reactive selector would keep working.
	ag.aborted.clear()
	var c2 := ctx_for(ag)
	alarm.v = false
	var tree3 := BT.selector([BT.sequence([BT.when(func(_x): return alarm.v), flee]), work])
	run(tree3, c2, 2)
	alarm.v = true
	run(tree3, c2, 1)
	check(work.is_running(c2) and ag.aborted.is_empty(), "non-reactive selector keeps its running child")


func _parallel() -> void:
	var ag := Agent.new()
	var c := ctx_for(ag)
	var p := BT.parallel([a("move"), a("shoot")])
	ag.results = {"move": BT.RUNNING, "shoot": BT.SUCCESS}
	check(run(p, c, 1) == BT.RUNNING, "parallel waits for all")
	ag.log.clear()
	check(run(p, c, 1) == BT.RUNNING and ag.log == ["move"], "finished children are not re-run")
	ag.results = {"move": BT.SUCCESS}
	check(run(p, c, 1) == BT.SUCCESS, "parallel succeeds when all have")
	ag.results = {"move": BT.RUNNING, "shoot": BT.FAILURE}
	ag.aborted.clear()
	check(run(p, c, 1) == BT.FAILURE and ag.aborted == ["move"], "one failure fails and aborts the rest")
	var any := BT.parallel([a("x"), a("y")], 1, 0)
	ag.results = {"x": BT.RUNNING, "y": BT.SUCCESS}
	ag.aborted.clear()
	check(run(any, c, 1) == BT.SUCCESS and ag.aborted == ["x"], "success_count 1")
	ag.results = {"x": BT.FAILURE, "y": BT.FAILURE}
	check(run(any, c, 1) == BT.FAILURE, "failure_count 0 means all")


func _decorators() -> void:
	var ag := Agent.new()
	var c := ctx_for(ag)
	ag.results = {"f": BT.FAILURE, "r": BT.RUNNING}
	check(run(BT.invert(a("f")), c, 1) == BT.SUCCESS and run(BT.invert(a("s")), c, 1) == BT.FAILURE, "inverter")
	check(run(BT.invert(a("r")), c, 1) == BT.RUNNING, "inverter passes running")
	check(run(BT.always(a("f")), c, 1) == BT.SUCCESS and run(BT.always(a("s"), BT.FAILURE), c, 1) == BT.FAILURE, "always")
	ag.log.clear()
	var rep := BT.repeat(a("s"), 3)
	check(run(rep, c, 2) == BT.RUNNING and run(rep, c, 1) == BT.SUCCESS and ag.log.size() == 3, "repeat 3 times, one per tick")
	check(run(BT.repeat(a("f"), 3), c, 1) == BT.FAILURE, "repeat stops on failure")
	check(run(BT.repeat(a("f"), 2, true), c, 2) == BT.SUCCESS, "repeat ignore_failure")
	ag.log.clear()
	var cd := BT.cooldown(a("fire"), 0.5)
	var fired := 0
	for i in 20:  # 2 s at 0.1 s ticks
		if run(cd, c, 1) == BT.SUCCESS:
			fired += 1
	check(fired == 4 and ag.log.size() == 4, "cooldown 0.5 s fires 4 times in 2 s (%d)" % fired)
	var c3 := ctx_for(ag)
	ag.aborted.clear()
	var lim := BT.time_limit(a("r"), 0.35)
	check(run(lim, c3, 3) == BT.RUNNING and run(lim, c3, 1) == BT.FAILURE, "time limit fails after 0.35 s")
	check(ag.aborted == ["r"], "time limit aborts the child")


func _leaves() -> void:
	var ag := Agent.new()
	var c := ctx_for(ag)
	var w := BT.wait(0.3)
	check(run(w, c, 2) == BT.RUNNING and run(w, c, 1) == BT.SUCCESS, "wait 0.3 s = 3 ticks of 0.1")
	c.blackboard = {"hp": 40, "name": "x", "flag": false}
	check(run(BT.check(&"hp", "<", 50), c, 1) == BT.SUCCESS and run(BT.check(&"hp", ">=", 50.0), c, 1) == BT.FAILURE, "check numbers")
	check(run(BT.check(&"hp", "==", 40.0), c, 1) == BT.SUCCESS, "check int == float")
	check(run(BT.check(&"name", "==", "x"), c, 1) == BT.SUCCESS and run(BT.check(&"name", "!=", "y"), c, 1) == BT.SUCCESS, "check strings")
	check(run(BT.check(&"nope", "missing"), c, 1) == BT.SUCCESS and run(BT.check(&"nope", "<", 3), c, 1) == BT.FAILURE, "missing key")
	check(run(BT.check(&"flag", "truthy"), c, 1) == BT.FAILURE and run(BT.check(&"flag", "exists"), c, 1) == BT.SUCCESS, "truthy / exists")
	run(BT.sequence([BT.set_value(&"target", 7), BT.erase(&"hp")]), c, 1)
	check(c.blackboard.get("target") == 7 and not c.blackboard.has("hp"), "set and erase")
	check(run(BT.condition(&"sees", [true]), c, 1) == BT.SUCCESS and run(BT.condition(&"sees", [false]), c, 1) == BT.FAILURE, "condition")
	ag.log.clear()
	run(BT.action(&"with_ctx", ["k"], true), c, 1)
	check(ag.log == ["k@%d" % c.tick_count], "pass_context")
	check(run(BT.run(func(_x): return null), c, 1) == BT.SUCCESS, "null result is success")
	check(run(BT.action(&"no_such_method"), c, 1) == BT.FAILURE, "missing method fails (with an error)")
	check(run(BT.when(func(_x): return BT.RUNNING), c, 1) == BT.FAILURE, "a running condition is a failure")


func _random() -> void:
	# The same seed gives the same choices; a different seed eventually differs.
	var picks := func(seed: int) -> Array:
		var ag := Agent.new()
		var c := ctx_for(ag, seed)
		var tree := BT.selector([a("a"), a("b"), a("c"), a("d")], false, true)
		ag.results = {"a": BT.FAILURE, "b": BT.FAILURE, "c": BT.FAILURE, "d": BT.FAILURE}
		for i in 20:
			run(tree, c, 1)
		return ag.log
	var one: Array = picks.call(7)
	check(one == picks.call(7), "random_order is reproducible with a seed")
	check(one != picks.call(8), "and differs between seeds")
	check(one.size() == 80, "every child still runs once per pass")
	var waits := func(seed: int) -> int:
		var c := ctx_for(Agent.new(), seed)
		return run(BT.repeat(BT.wait(0.1, 1.0)), c, 200)
	check(waits.call(3) == waits.call(3), "random wait reproducible")


func _player() -> void:
	var ag := Node.new()
	ag.set_script(preload("res://agent_node.gd"))
	var p := BTPlayer.new()
	p.tree = BT.sequence([BT.action(&"step"), BT.wait(0.5)])
	p.ticks_per_second = 10.0
	ag.add_child(p)
	root.add_child(ag)  # _ready: agent = parent
	var done: Array[int] = []
	p.finished.connect(func(s): done.append(s))
	check(p.advance(0.05) == 0 and p.advance(0.05) == 1, "fixed ticks: two half-steps make one tick")
	check(p.advance(1.0) == 4, "catch-up capped at max_ticks_per_frame")
	p.advance(0.35)
	check(done.size() >= 1 and done[0] == BT.SUCCESS, "finished signal")
	check(ag.steps >= 2, "loop restarts the tree (%d steps)" % ag.steps)
	var text := p.describe()
	check(text.contains("BTSequence") and text.contains("BTWait") and text.contains("@"), "describe lists nodes with ticks:\n" + text)
	p.loop = false
	p.reset()
	var n := 0
	while p.active and n < 100:
		p.advance(0.1)
		n += 1
	check(not p.active and n == 5, "without loop the player stops after one run (%d ticks)" % n)
	# The same game time in different frame sizes gives the same decisions on
	# the same ticks.
	var trace := func(frames: Array) -> Array:
		var marks := []
		var q := BTPlayer.new()
		q.tree = BT.repeat(BT.sequence([BT.wait(0.2, 0.5), BT.run(func(x): marks.append(x.tick_count))]))
		q.seed = 11
		q.agent = NodePath()
		q.max_ticks_per_frame = 64
		root.add_child(q)
		for f in frames:
			q.advance(f)
		q.free()
		return marks
	var even := []
	var uneven := []
	for i in 60:
		even.append(0.05)
	for i in 30:
		uneven.append(0.03 if i % 2 == 0 else 0.17)
	var t1: Array = trace.call(even)
	var t2: Array = trace.call(uneven)
	var n1 := mini(t1.size(), t2.size())
	check(n1 >= 5 and t1.slice(0, n1) == t2.slice(0, n1), "same game time, different frame sizes: same decisions on the same ticks %s %s" % [t1, t2])
	ag.free()


func _sharing_and_saving() -> void:
	# One tree resource, two agents with their own state.
	var tree := BT.sequence([a("go"), BT.wait(0.2)])
	var a1 := Agent.new()
	var a2 := Agent.new()
	var c1 := ctx_for(a1)
	var c2 := ctx_for(a2)
	run(tree, c1, 1)
	check(tree.is_running(c1) and not tree.is_running(c2), "state is per agent")
	run(tree, c2, 2)
	check(not tree.is_running(c2) and tree.is_running(c1), "agents progress independently")
	# A tree of resources saves and loads.
	var saved := BT.selector([BT.sequence([BT.check(&"hp", "<", 30), BT.action(&"act", ["heal"])], true), BT.cooldown(BT.action(&"act", ["shoot"]), 1.0)])
	var path := "user://bt_test.tres"
	check(ResourceSaver.save(saved, path) == OK, "tree saves as .tres")
	var loaded: BTNode = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	var ag := Agent.new()
	var c := ctx_for(ag)
	c.blackboard.hp = 10
	run(loaded, c, 1)
	c.blackboard.hp = 90
	run(loaded, c, 1)
	check(ag.log == ["heal", "shoot"], "loaded tree runs: %s" % [ag.log])
	check(loaded.validate().is_empty(), "loaded tree validates")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _validation() -> void:
	var bad := BT.sequence([BTAction.new(), BTInverter.new(), BT.check(&"", "==")])
	var errs := bad.validate()
	check(errs.size() == 3, "validate finds a method-less action, a child-less decorator and a key-less check: %s" % [errs])
	var loop := BTSequence.new()
	loop.children.append(loop)
	check(loop.validate().size() >= 1, "validate finds a cycle")
	loop.children.clear()  # break the cycle so the resource is freed
