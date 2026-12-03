@tool
extends RefCounted
## The playtest tool: run a whole scripted play session in one call and get
## one report. Scenarios can be saved as JSON in the project and re-run, so a
## playtest an AI wrote once becomes a regression test anyone can repeat.

const Paths := preload("res://addons/current_ai/core/paths.gd")
const RunTools := preload("res://addons/current_ai/tools/run_tools.gd")

const STEP_KINDS := ["input", "wait", "get", "set", "call", "watch", "check", "until", "screenshot", "perf"]

var ctx
var _run


func _init(context) -> void:
	ctx = context
	_run = RunTools.new(context)


func tools() -> Array[Dictionary]:
	return [{
		"name": "playtest",
		"description": "Run a scripted playtest: launch the game, run `steps` in order, and return one report (pass/fail per step, every error and warning the game logged, screenshots, perf). Each step is an object with ONE of these keys, plus an optional \"label\": input (events, as in `game`), wait {ms, physics_frames}, get {node, properties}, set {node, values, time_scale}, call {node, method, args}, watch {node, properties, ms, every_ms}, check {node, property, op, value} (fails the playtest if false), until {node, property, op, value, timeout_ms} (fails on timeout), screenshot {max_width}, perf {ms, max_p95_ms} (fails if p95 frame time is over budget). Ops: == != < <= > >= contains exists missing. Save a scenario with `save_as` (res://...json) and re-run it later with `file`.",
		"inputSchema": {"type": "object", "properties": {
			"steps": {"type": "array", "items": {"type": "object"}, "description": "the scenario (or use `file`)"},
			"file": {"type": "string", "description": "res:// path of a saved scenario (JSON with `steps` and optional `scene`)"},
			"save_as": {"type": "string", "description": "also save this scenario to a res:// .json path"},
			"scene": {"type": "string", "description": "'main' (default), 'current', or a res:// .tscn path"},
			"fail_on_errors": {"type": "boolean", "description": "fail if the game logs an error or script error (default true)"},
			"continue_on_failure": {"type": "boolean", "description": "run the remaining steps after a failure (default false)"},
			"max_screenshots": {"type": "integer", "description": "screenshots returned as images (default 3; the rest are counted)"},
			"keep_running": {"type": "boolean", "description": "leave the game running afterwards for `game` calls (default false)"},
		}, "additionalProperties": false},
		"handler": playtest,
	}]


func playtest(args: Dictionary) -> Dictionary:
	var scenario := {}
	if args.has("file"):
		var sp := Paths.sanitize(args.file, ["json"])
		if not sp.ok:
			return {"error": sp.error}
		if not FileAccess.file_exists(sp.path):
			return {"error": "no scenario at %s" % sp.path}
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(sp.path))
		if not (parsed is Dictionary) or not (parsed.get("steps") is Array):
			return {"error": "%s is not a scenario: expected JSON with a `steps` array" % sp.path}
		scenario = parsed
	if args.has("steps"):
		scenario["steps"] = args.steps
	if args.has("scene"):
		scenario["scene"] = args.scene
	var steps: Array = scenario.get("steps", [])
	if steps.is_empty():
		return {"error": "give `steps` or a scenario `file`"}
	for i in steps.size():
		var bad := _step_problem(steps[i])
		if bad != "":
			return {"error": "step %d: %s" % [i + 1, bad]}

	var out := {}
	if args.has("save_as"):
		var sp := Paths.sanitize(args.save_as, ["json"])
		if not sp.ok:
			return {"error": sp.error}
		var cerr: String = ctx.checkpoint(sp.path)
		if cerr != "":
			return {"error": cerr}
		Paths.ensure_dir(sp.path)
		var f := FileAccess.open(sp.path, FileAccess.WRITE)
		if f == null:
			return {"error": "could not write %s" % sp.path}
		f.store_string(JSON.stringify({"scene": scenario.get("scene", "main"), "steps": steps}, "  "))
		f.close()
		out["saved_as"] = sp.path

	var started := Time.get_ticks_msec()
	var launch: Dictionary = await _run.run({"scene": scenario.get("scene", "main")})
	if not launch.get("runtime_connected", false):
		out.merge({"passed": false, "error": launch.get("error", "the game did not start"), "launch": launch})
		return out
	var cursor: int = launch.log_cursor
	var report: Array = []
	var images: Array = []
	var shots := 0
	var max_shots := clampi(int(args.get("max_screenshots", 3)), 0, 10)
	var failed_at := -1
	var cont := bool(args.get("continue_on_failure", false))
	for i in steps.size():
		var step: Dictionary = steps[i]
		var kind := _kind(step)
		var r: Dictionary = await _do(kind, step[kind])
		var entry := {"step": i + 1, "kind": kind}
		if step.has("label"):
			entry["label"] = step.label
		var ok := not r.has("error")
		match kind:
			"check", "until":
				ok = ok and bool(r.get("ok", false))
			"perf":
				var budget = step.perf.get("max_p95_ms") if step.perf is Dictionary else null
				if ok and budget != null:
					ok = float(r.get("frame_ms", {}).get("p95", INF)) <= float(budget)
					if not ok:
						r["budget_failed"] = "p95 frame time %.2f ms is over the %.2f ms budget" % [r.frame_ms.p95, float(budget)]
			"screenshot":
				if r.has("_image_png_base64"):
					shots += 1
					if images.size() < max_shots:
						images.append(r._image_png_base64)
					r.erase("_image_png_base64")
					r["note"] = "image %d attached" % images.size() if images.size() == shots else "over max_screenshots, not attached"
		entry["ok"] = ok
		entry["result"] = r
		report.append(entry)
		if not ok and failed_at < 0:
			failed_at = i + 1
			if not cont:
				break

	var logged: Dictionary = ctx.logs.query(cursor, ["error", "script_error", "warning"], "game", 200)
	var errors: Array = logged.entries.filter(func(e): return e.level != "warning")
	var warnings: Array = logged.entries.filter(func(e): return e.level == "warning")
	if not bool(args.get("keep_running", false)):
		await _run.stop({})
	var fail_on_errors := bool(args.get("fail_on_errors", true))
	var passed := failed_at < 0 and not (fail_on_errors and not errors.is_empty())
	out.merge({
		"passed": passed,
		"summary": _summary(passed, failed_at, report, errors, steps.size()),
		"duration_ms": Time.get_ticks_msec() - started,
		"steps": report,
		"errors": errors,
		"warnings": warnings,
		"screenshots": shots,
	})
	if failed_at > 0:
		out["failed_step"] = failed_at
	if not images.is_empty():
		out["_images_png_base64"] = images
	ctx.journal.record("playtest", "%s, %d steps" % ["passed" if passed else "FAILED", steps.size()])
	return out


static func _kind(step: Dictionary) -> String:
	for k in step:
		if k in STEP_KINDS:
			return k
	return ""


static func _step_problem(step: Variant) -> String:
	if not (step is Dictionary):
		return "each step must be an object"
	var kinds: Array = step.keys().filter(func(k): return k in STEP_KINDS)
	var other: Array = step.keys().filter(func(k): return k not in STEP_KINDS and k != "label")
	if kinds.size() != 1:
		return "needs exactly one of %s (got %s)" % [", ".join(STEP_KINDS), ", ".join(step.keys()) if not step.is_empty() else "nothing"]
	if not other.is_empty():
		return "unknown key(s) %s" % ", ".join(other)
	var body = step[kinds[0]]
	if kinds[0] == "input":
		if not (body is Array or body is Dictionary):
			return "input takes a list of events"
	elif not (body is Dictionary):
		return "%s takes an object" % kinds[0]
	return ""


func _do(kind: String, body: Variant) -> Dictionary:
	var a := {}
	if kind == "input":
		a = {"events": body if body is Array else [body]}
	else:
		a = (body as Dictionary).duplicate()
	if kind == "perf":
		a.erase("max_p95_ms")
	a["action"] = kind
	return await _run.game(a)


static func _summary(passed: bool, failed_at: int, report: Array, errors: Array, total: int) -> String:
	if passed:
		return "PASSED: %d steps" % total
	var why := []
	if failed_at > 0:
		var e: Dictionary = report[failed_at - 1]
		var r: Dictionary = e.result
		var what: String = str(r.get("error", r.get("budget_failed", "")))
		if what == "" and r.has("actual"):
			what = "actual value %s" % JSON.stringify(r.actual)
		why.append("step %d (%s%s) failed: %s" % [failed_at, e.kind, (" '%s'" % e.label) if e.has("label") else "", what])
	if not errors.is_empty():
		why.append("the game logged %d error(s), first: %s" % [errors.size(), errors[0].get("message", "")])
	return "FAILED: " + "; ".join(why)
