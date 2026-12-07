## Runs Current AI's navigation_steps check on each level as the game builds it: does the
## baked navigation mesh send enemies over a lip taller than they can step up (enemy.gd MAX_STEP)?
## Needs the Current AI add-on in the project, which the game itself doesn't ship:
##   cp -R ../../ai/addons/current_ai addons/current_ai
##   godot --headless --path . -s tests/nav_steps.gd -- [step=0.5] [level, default all]
## Prints "NAV STEPS <n> findings"; nightly CI fails on anything but 0.
extends SceneTree

const Level := preload("res://scripts/level.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not ResourceLoader.exists("res://addons/current_ai/core/checks.gd"):
		printerr("copy ai/addons/current_ai into this project first (see the top of this file)")
		quit(2)
		return
	var Checks = load("res://addons/current_ai/core/checks.gd")
	var args := OS.get_cmdline_user_args()
	var step := float(args[0]) if args.size() > 0 else 0.5
	var levels := [int(args[1])] if args.size() > 1 else [0, 1, 2, 3]
	var total := 0
	for i in levels:
		var level: Node3D = Level.new()
		root.add_child(level)
		level.build(i, false)
		for f in 3:
			await physics_frame
		var prof: Dictionary = Checks.merge_profile({"agent": {"step": step}}).profile
		var t := Time.get_ticks_msec()
		var r: Dictionary = Checks.new(level, prof).run(level, ["navigation_steps"])
		print("level %d: %s, %d findings, %d ms" % [i, r.result, r.findings.size(), Time.get_ticks_msec() - t])
		for f in r.findings:
			print("   ", f.message)
		total += r.findings.size()
		level.queue_free()
		await process_frame
	print("NAV STEPS %d findings" % total)
	quit()
