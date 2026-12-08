@tool
extends RefCounted
## `check`: run the scene checks in core/checks.gd and report. Experimental (Phase II).

const Checks := preload("res://addons/current_ai/core/checks.gd")
const Paths := preload("res://addons/current_ai/core/paths.gd")
const Names := preload("res://addons/current_ai/core/names.gd")
const DEFAULT_PROFILE_PATH := "res://current_ai_profile.json"
const MAX_LISTED := 100

var ctx


func _init(context) -> void:
	ctx = context


func tools() -> Array[Dictionary]:
	return [{
		"name": "check",
		"experimental": true,
		"description": "(Experimental) Check the edited 3D scene for problems: objects floating or sunk into the floor, surfaces cutting through each other, bad scale on physics bodies, implausible sizes, missing meshes/shapes/materials, triangle budgets and degenerate triangles, doorways too tight for the agent, navigation that walks agents over ledges taller than they can step (agent.step), agents wider or taller than the navigation mesh they path on was baked for (bodies with a NavigationAgent3D, and the profile's `agents`), colliders that don't match the mesh. Read-only. action=list shows every check with its evidence class (deterministic = measured; heuristic = a rule of thumb) and the effective profile. action=run runs `checks` (ids or tags; default all) on the objects under `node` and returns findings with severity, evidence class, what was measured and a suggested fix. Findings that differ only in the node (and the numbers measured) come as one group: `nodes`, or `items` of {node, message, measured}, with the shared message and fix once; `detail`=full lists every finding separately. Limitations are listed for the checks that passed (a pass is only as good as what the check can see). The profile (sizes, budgets, agent, groups, severities, exceptions) is read from `profile` or res://current_ai_profile.json, with `overrides` on top. `save_as` writes the report as JSON; `baseline` compares with a saved report and lists regressions (new findings) and fixed ones, so a saved report works as a regression test.",
		"inputSchema": {"type": "object", "properties": {
			"action": {"type": "string", "enum": ["list", "run"]},
			"checks": {"type": "array", "items": {"type": "string"}, "description": "check ids or tags; default all"},
			"node": {"type": "string", "description": "run: check the objects under this node (default '.')"},
			"profile": {"type": "string", "description": "res:// JSON profile (default res://current_ai_profile.json if it exists)"},
			"overrides": {"type": "object", "description": "profile keys to override for this call, e.g. {\"agent\": {\"radius\": 0.4}}"},
			"save_as": {"type": "string", "description": "run: write the full report to this res:// .json file"},
			"baseline": {"type": "string", "description": "run: a report saved earlier with save_as to compare against"},
			"detail": {"type": "string", "enum": ["grouped", "full"], "description": "run: grouped (default) merges findings that differ only in node and numbers; full lists each one, plus every check's limitations"},
		}, "required": ["action"], "additionalProperties": false},
		"annotations": {"readOnlyHint": false},
		"handler": check,
	}]


func check(args: Dictionary) -> Dictionary:
	var prof := _profile(args)
	if prof.has("error"):
		return prof
	var profile: Dictionary = prof.profile
	if args.action == "list":
		var out := []
		for id in Checks.CHECKS:
			var c: Dictionary = Checks.CHECKS[id]
			out.append({"check": id, "title": c.title, "evidence": c.evidence, "tags": c.tags,
				"severity": str(profile.severity.get(id, c.severity)), "about": c.about, "limitations": c.limits})
		return {"checks": out, "profile": profile, "profile_from": prof.from}
	if args.action != "run":
		return {"error": "unknown action '%s'" % args.action}
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"error": "no scene is open. Use scene_open or scene_create first."}
	if not root is Node3D:
		return {"error": "the edited scene's root is a %s, not a Node3D. `check` works on 3D scenes." % root.get_class()}
	var sel := Checks.select(args.get("checks", []))
	if sel.has("error"):
		return sel
	var np := str(args.get("node", "."))
	var scope := root.get_node_or_null(np) if np != "." else root
	if not scope is Node3D:
		return {"error": "node '%s' not found, or not a Node3D" % np}
	var report: Dictionary = Checks.new(root, profile).run(scope, sel.ids)
	report["profile_from"] = prof.from
	if args.has("baseline"):
		var cmp := _compare(report, str(args.baseline))
		if cmp.has("error"):
			return cmp
		report["baseline"] = cmp
		if not cmp.regressions.is_empty():
			report.result = "regressed"
	if args.has("save_as"):
		var sp := Paths.sanitize(str(args.save_as), ["json"])
		if not sp.ok:
			return {"error": sp.error}
		var cerr: String = ctx.checkpoint(sp.path)
		if cerr != "":
			return {"error": cerr}
		Paths.ensure_dir(sp.path)
		var saved := report.duplicate(true)
		saved.erase("baseline")
		var f := FileAccess.open(sp.path, FileAccess.WRITE)
		if f == null:
			return {"error": "cannot write %s: %s" % [sp.path, error_string(FileAccess.get_open_error())]}
		f.store_string(JSON.stringify(saved, "  "))
		f.close()
		report["saved_as"] = sp.path
	if str(args.get("detail", "grouped")) != "full":
		report.findings = _grouped(report.findings)
		var passed := {}
		for c in report.checks:
			if c.status != "findings":
				passed[c.check] = true
		report.limitations = report.limitations.filter(func(l: String): return passed.has(l.get_slice(":", 0)))
	if report.findings.size() > MAX_LISTED:
		report["findings_total"] = report.findings.size()
		report.findings = report.findings.slice(0, MAX_LISTED)
		report["note"] = "showing the first %d findings; save_as writes them all" % MAX_LISTED
	return report


## How many members a group lists before it says how many more there are (save_as has them all).
const GROUP_LISTED := 25
## Lists inside `measured` longer than this are cut, with "<key>_more" saying how many were left out.
const MEASURED_LISTED := 20


## Findings that differ only in the node they name (and the numbers measured) become one group:
## {check, severity, evidence, count, message, fix, nodes | items}. A finding alone stays as it was.
## `nodes` when message and measurements are the same for all; `items` [{node, measured}] when only
## the measurements differ; `items` [{node, message, measured}] when the wording differs too.
func _grouped(findings: Array) -> Array:
	var order := []
	var groups := {}
	var digits := RegEx.create_from_string("-?\\d+(\\.\\d+)?")
	for f: Dictionary in findings:
		var msg: String = f.message.trim_prefix(f.node + " ") if f.message.begins_with(f.node + " ") else f.message
		# A fix that names its node ("snap on Crate3") reads as "snap on each" for a group.
		var fix := _without_node(str(f.get("fix", "")), str(f.node))
		var key := "%s|%s|%s|%s" % [f.check, f.severity, fix, digits.sub(msg, "#", true)]
		if not groups.has(key):
			groups[key] = []
			order.append(key)
		groups[key].append([f, msg, fix])
	var out := []
	for key in order:
		var members: Array = groups[key]
		var first: Dictionary = members[0][0]
		if members.size() == 1:
			out.append(_trim_measured(first))
			continue
		var same_msg := members.all(func(m): return m[1] == members[0][1])
		var same_measured := members.all(func(m): return m[0].get("measured", {}) == first.get("measured", {}))
		var g := {"check": first.check, "severity": first.severity, "evidence": first.evidence, "count": members.size(),
			"message": "%d objects: %s" % [members.size(), members[0][1]] if same_msg
				else "%d findings that differ only in their numbers (each in items), e.g. %s" % [members.size(), first.message]}
		if first.has("fix"):
			g["fix"] = members[0][2]
		if same_msg and same_measured:
			var nodes := Names.compact(members.map(func(m): return m[0].node))
			g["nodes"] = nodes.slice(0, GROUP_LISTED)
			if nodes.size() > GROUP_LISTED:
				g["more"] = nodes.size() - GROUP_LISTED
			if not first.get("measured", {}).is_empty():
				g["measured"] = _trim_measured(first).measured
		else:
			g["items"] = members.slice(0, GROUP_LISTED).map(func(m):
				var it := {"node": m[0].node, "measured": _trim_measured(m[0]).get("measured", {})}
				if not same_msg:
					it["message"] = m[1]
				return it)
			if members.size() > GROUP_LISTED:
				g["more"] = members.size() - GROUP_LISTED
		out.append(g)
	return out


## `f` with long lists in `measured` shortened: lists of names folded with Names.compact, then any
## list still longer than MEASURED_LISTED cut, with "<key>_more" saying how many were left out.
## `text` with whole mentions of the node path `node` replaced by "each" (not inside a longer
## name: node "Box" leaves "BoxShape3D" alone). The scene root, ".", is never replaced.
static func _without_node(text: String, node: String) -> String:
	if node == "." or node == "" or not text.contains(node):
		return text
	var esc := ""
	for ch in node:
		esc += ("\\" + ch) if "\\^$.|?*+()[]{}".contains(ch) else ch
	var re := RegEx.create_from_string("(?<![\\w/])" + esc + "(?![\\w/])")
	return re.sub(text, "each", true)


func _trim_measured(f: Dictionary) -> Dictionary:
	var m: Dictionary = f.get("measured", {})
	if not m.values().any(func(v): return v is Array and v.size() > MEASURED_LISTED):
		return f
	var g := f.duplicate()
	g.measured = m.duplicate()
	for k in m:
		if not (m[k] is Array and m[k].size() > MEASURED_LISTED):
			continue
		var v: Array = m[k]
		if v.all(func(x): return x is String):
			v = Names.compact(v)
		g.measured[k] = v.slice(0, MEASURED_LISTED)
		if v.size() > MEASURED_LISTED:
			g.measured[k + "_more"] = v.size() - MEASURED_LISTED
	return g


func _profile(args: Dictionary) -> Dictionary:
	var path := str(args.get("profile", ""))
	var from := "defaults"
	var over := {}
	if path == "" and FileAccess.file_exists(DEFAULT_PROFILE_PATH):
		path = DEFAULT_PROFILE_PATH
	if path != "":
		if not FileAccess.file_exists(path):
			return {"error": "no profile at %s" % path}
		var data = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not data is Dictionary:
			return {"error": "%s is not a JSON object" % path}
		over = data
		from = path
	var o: Dictionary = args.get("overrides", {})
	for k in o:
		if over.has(k) and over[k] is Dictionary and o[k] is Dictionary:
			over[k] = over[k].merged(o[k], true)
		else:
			over[k] = o[k]
	if not o.is_empty():
		from += " + overrides"
	var m := Checks.merge_profile(over)
	if m.has("error"):
		return {"error": "profile (%s): %s" % [from, m.error]}
	m["from"] = from
	return m


## Findings are matched on check + node: a measurement that moves a little is the
## same finding, a new node or a new kind of problem is a regression.
func _compare(report: Dictionary, path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"error": "no baseline report at %s" % path}
	var base = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not base is Dictionary or not base.has("findings"):
		return {"error": "%s is not a saved check report" % path}
	var key := func(f): return "%s|%s" % [f.check, f.node]
	var old := {}
	for f in base.findings:
		old[key.call(f)] = f
	var now := {}
	for f in report.findings:
		now[key.call(f)] = f
	var regressions := []
	var fixed := []
	for k in now:
		if not old.has(k):
			regressions.append(now[k].message)
	for k in old:
		if not now.has(k):
			fixed.append(old[k].message)
	return {"from": path, "regressions": regressions, "fixed": fixed,
		"unchanged": now.size() - regressions.size()}
