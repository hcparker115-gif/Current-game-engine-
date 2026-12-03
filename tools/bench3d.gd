# The Current 3D benchmark. Run through tools/bench3d.py, which makes a scratch
# project holding addons/current_ai and runs this with a window (rendering needs
# one; under Linux CI use Xvfb):
#   godot --path <scratch> --script res://bench3d.gd -- [--quick] [--suites=render,physics,nav,ai]
# Prints one line "BENCH3D {json}" with every result.
#
# The same script is the downloadable benchmark app (tools/bench3d_package.py). In
# an exported build, or with --app, it shows the results in its window when done
# and saves them as Markdown and JSON in a "results" folder next to the program,
# next to a reference run (reference/*.json) made on the machine that built it.
#
# Suites:
#   render   frame time with many separate meshes, with MultiMesh instancing, with
#            a shadowed sun and with many lights
#   physics  a pile of rigid boxes settling; ray casts per second
#   nav      navigation mesh bake around obstacles; path queries per second
#   ai       Current AI's spatial layer and scene checks on a populated room
# Everything is seeded and laid out on grids: the same build gives the same scene.
class_name CurrentBench3D
extends SceneTree

const Spatial := preload("res://addons/current_ai/core/spatial.gd")
const Checks := preload("res://addons/current_ai/core/checks.gd")

var quick := false
var app := false
var results: Array[Dictionary] = []
var world_root: Node3D


func _initialize() -> void:
	var suites := ["render", "physics", "nav", "ai"]
	for a in OS.get_cmdline_user_args():
		if a == "--quick":
			quick = true
		elif a.begins_with("--suites="):
			suites = Array(a.substr(9).split(","))
		elif a == "--app":
			app = true
	if OS.has_feature("template"):
		app = true
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await process_frame
	var headless := DisplayServer.get_name() == "headless"
	var env := {
		"godot": Engine.get_version_info().string,
		"renderer": RenderingServer.get_current_rendering_method(),
		"adapter": RenderingServer.get_video_adapter_name(),
		"cpu": OS.get_processor_name(), "cores": OS.get_processor_count(),
		"window": [get_root().size.x, get_root().size.y], "quick": quick, "headless": headless,
		"physics_engine": str(ProjectSettings.get_setting("physics/3d/physics_engine", "DEFAULT")),
	}
	var done := 0
	for s in suites:
		done += 1
		DisplayServer.window_set_title("The Current 3D benchmark: %s (%d of %d)%s" % [s, done, suites.size(), ", quick" if quick else ""])
		if s == "render" and headless:
			_add("render", "skipped", 0, "", "no display (run with a window, or Xvfb)")
			continue
		var t0 := Time.get_ticks_msec()
		match s:
			"render": await _suite_render()
			"physics": await _suite_physics()
			"nav": await _suite_nav()
			"ai": await _suite_ai()
			_: _add(s, "unknown suite", 0, "", "use render, physics, nav, ai")
		_add(s, "suite_wall_time", Time.get_ticks_msec() - t0, "ms", "")
	print("BENCH3D " + JSON.stringify({"env": env, "results": results}))
	if app and not headless:
		_show_results(env)
	else:
		quit()


# ------------------------------------------------------------------ helpers

func _add(suite: String, name: String, value: float, unit: String, note := "") -> void:
	results.append({"suite": suite, "name": name, "value": snappedf(value, 0.001), "unit": unit, "note": note})


func _fresh() -> Node3D:
	if world_root:
		world_root.free()
	world_root = Node3D.new()
	get_root().add_child(world_root)
	return world_root


func _box_mesh(size := Vector3.ONE, colour := Color(0.7, 0.66, 0.6)) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	m.material = mat
	return m


func _camera(root: Node3D, eye: Vector3, at: Vector3) -> void:
	var cam := Camera3D.new()
	cam.far = 2000.0
	root.add_child(cam)
	cam.look_at_from_position(eye, at)
	cam.current = true


func _sun(root: Node3D, shadows: bool) -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.shadow_enabled = shadows
	root.add_child(sun)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.1, 0.11, 0.13)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.4, 0.4, 0.45)
	we.environment = env
	root.add_child(we)


## Frame times over `frames` frames after `warmup`: whole-frame wall time, and the
## renderer's own CPU time for the viewport. Returns {p50, p95, mean, render_cpu}.
func _frames(frames: int, warmup := 10) -> Dictionary:
	var vp := get_root().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	for i in warmup:
		await process_frame
	var times: Array[float] = []
	var cpu := 0.0
	var gpu := 0.0
	var last := Time.get_ticks_usec()
	for i in frames:
		await process_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp)
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
	times.sort()
	var total := 0.0
	for t in times:
		total += t
	return {"p50": times[times.size() / 2], "p95": times[mini(int(times.size() * 0.95), times.size() - 1)],
		"mean": total / times.size(), "render_cpu": cpu / frames, "render_gpu": gpu / frames}


func _report_frames(suite: String, label: String, f: Dictionary, note: String) -> void:
	_add(suite, label + " frame p50", f.p50, "ms", note)
	_add(suite, label + " frame p95", f.p95, "ms", "")
	_add(suite, label + " render cpu", f.render_cpu, "ms", "renderer's CPU time per frame")
	_add(suite, label + " render gpu", f.render_gpu, "ms", "GPU time per frame (0 if the driver doesn't report it)")


# ------------------------------------------------------------------ render

func _suite_render() -> void:
	var frames := 40 if quick else 120
	# 1. Many separate MeshInstance3D nodes: one draw call each.
	for n in ([1000, 4000] if quick else [1000, 4000, 16000]):
		var root := _fresh()
		_sun(root, false)
		var mesh := _box_mesh(Vector3(0.8, 0.8, 0.8))
		var side := int(ceil(sqrt(float(n))))
		for i in n:
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.position = Vector3((i % side) * 1.2 - side * 0.6, 0.4, (i / side) * 1.2 - side * 0.6)
			root.add_child(mi)
		_camera(root, Vector3(0, side * 0.9, side * 0.9), Vector3.ZERO)
		_report_frames("render", "%d meshes" % n, await _frames(frames), "separate MeshInstance3D nodes, all on screen")
	# 2. MultiMesh instancing: one draw call for all.
	for n in ([10000, 100000] if quick else [10000, 100000, 400000]):
		var root := _fresh()
		_sun(root, false)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _box_mesh(Vector3(0.8, 0.8, 0.8))
		mm.instance_count = n
		var side := int(ceil(sqrt(float(n))))
		for i in n:
			mm.set_instance_transform(i, Transform3D(Basis(), Vector3((i % side) * 1.2 - side * 0.6, 0.4, (i / side) * 1.2 - side * 0.6)))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		root.add_child(mmi)
		_camera(root, Vector3(0, side * 0.9, side * 0.9), Vector3.ZERO)
		_report_frames("render", "%dk instanced" % (n / 1000), await _frames(frames), "one MultiMesh, all on screen")
	# 3. A shadowed sun over 2,000 meshes.
	var root := _fresh()
	_sun(root, true)
	var floor_mi := MeshInstance3D.new()
	floor_mi.mesh = _box_mesh(Vector3(80, 0.2, 80))
	floor_mi.position.y = -0.1
	root.add_child(floor_mi)
	var mesh := _box_mesh(Vector3(0.8, 1.6, 0.8))
	for i in 2000:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = Vector3((i % 45) * 1.6 - 36, 0.8, (i / 45) * 1.6 - 36)
		root.add_child(mi)
	_camera(root, Vector3(0, 40, 45), Vector3.ZERO)
	_report_frames("render", "2000 meshes + shadowed sun", await _frames(frames), "one directional light with shadows")
	# 4. Many omni lights over the same field.
	for i in 64:
		var l := OmniLight3D.new()
		l.omni_range = 8.0
		l.light_color = Color.from_hsv(i / 64.0, 0.6, 1.0)
		l.position = Vector3((i % 8) * 9 - 32, 2.5, (i / 8) * 9 - 32)
		root.add_child(l)
	_report_frames("render", "2000 meshes + 64 omni lights", await _frames(frames),
		"Compatibility lights at most 8 omni/spot lights per mesh; Forward+ clusters them")


# ------------------------------------------------------------------ physics

func _suite_physics() -> void:
	var root := _fresh()
	var floor_body := StaticBody3D.new()
	var fs := CollisionShape3D.new()
	var fb := BoxShape3D.new()
	fb.size = Vector3(200, 1, 200)
	fs.shape = fb
	floor_body.add_child(fs)
	floor_body.position.y = -0.5
	root.add_child(floor_body)
	var n := 1000 if quick else 3000
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.9, 0.9, 0.9)
	# A tight grid of layers, so the boxes land on each other and settle as a pile.
	for i in n:
		var b := RigidBody3D.new()
		var cs := CollisionShape3D.new()
		cs.shape = shape
		b.add_child(cs)
		var layer := i / 400
		var k := i % 400
		b.position = Vector3((k % 20) * 1.0 - 10 + layer * 0.3, 0.5 + layer * 1.2, (k / 20) * 1.0 - 10)
		root.add_child(b)
	var steps := 120 if quick else 300
	var times := await _physics_steps(steps)
	var settled := times.slice(steps / 2)   # the second half: a resting pile, still in contact
	settled.sort()
	var falling := times.slice(0, steps / 2)
	falling.sort()
	_add("physics", "%d boxes falling, step p50" % n, falling[falling.size() / 2], "ms", "first %d physics steps" % (steps / 2))
	_add("physics", "%d boxes piled, step p50" % n, settled[settled.size() / 2], "ms", "steps %d-%d, boxes landing and piling up" % [steps / 2, steps])
	_add("physics", "%d boxes piled, step p95" % n, settled[int(settled.size() * 0.95)], "ms", "")
	var asleep := 0
	for c in root.get_children():
		if c is RigidBody3D and c.sleeping:
			asleep += 1
	_add("physics", "bodies asleep at the end", asleep, "of %d" % n, "")
	# Ray casts against the pile.
	var space := root.get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var rays := 20000 if quick else 100000
	var hits := 0
	var t0 := Time.get_ticks_usec()
	for i in rays:
		var x := rng.randf_range(-12, 12)
		var z := rng.randf_range(-12, 12)
		var q := PhysicsRayQueryParameters3D.create(Vector3(x, 30, z), Vector3(x, -5, z))
		if not space.intersect_ray(q).is_empty():
			hits += 1
	var secs := (Time.get_ticks_usec() - t0) / 1e6
	_add("physics", "ray casts", rays / secs / 1000.0, "k/s", "%d downward rays over the pile (all hit the pile or the floor: %d)" % [rays, hits])


## Wall time per physics step for the next `count` steps. A frame runs its physics
## steps back to back, from the first physics_frame signal to process_frame; when
## steps are slow, Godot runs several in one frame to catch up. So each frame's
## physics time is divided by the steps it ran, and every step is kept (keeping
## only one-step frames would keep only the cheap ones). Godot's Performance time
## monitors update about once a second, so they are not used.
func _physics_steps(count: int) -> Array[float]:
	var out: Array[float] = []
	var st := {"t": 0, "n": 0}
	var on_phys := func():
		if st.n == 0:
			st.t = Time.get_ticks_usec()
		st.n += 1
	physics_frame.connect(on_phys)
	while out.size() < count:
		st.n = 0
		await process_frame
		if st.n > 0:
			var per: float = (Time.get_ticks_usec() - st.t) / 1000.0 / st.n
			for k in st.n:
				out.append(per)
	physics_frame.disconnect(on_phys)
	return out.slice(0, count)


# ------------------------------------------------------------------ navigation

func _suite_nav() -> void:
	var root := _fresh()
	var size := 60.0 if quick else 120.0
	var floor_body := StaticBody3D.new()
	var fs := CollisionShape3D.new()
	var fb := BoxShape3D.new()
	fb.size = Vector3(size, 0.2, size)
	fs.shape = fb
	floor_body.add_child(fs)
	floor_body.position.y = -0.1
	root.add_child(floor_body)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var obstacles := int(size * size / 36.0)
	for i in obstacles:
		var b := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var s := BoxShape3D.new()
		s.size = Vector3(rng.randf_range(0.8, 3.0), 2.0, rng.randf_range(0.8, 3.0))
		cs.shape = s
		b.add_child(cs)
		b.position = Vector3(rng.randf_range(-size / 2 + 2, size / 2 - 2), 1.0, rng.randf_range(-size / 2 + 2, size / 2 - 2))
		root.add_child(b)
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.agent_radius = 0.4
	var src := NavigationMeshSourceGeometryData3D.new()
	var t0 := Time.get_ticks_usec()
	NavigationServer3D.parse_source_geometry_data(nm, src, root)
	var t1 := Time.get_ticks_usec()
	NavigationServer3D.bake_from_source_geometry_data(nm, src)
	var t2 := Time.get_ticks_usec()
	_add("nav", "parse %dx%d m, %d obstacles" % [size, size, obstacles], (t1 - t0) / 1000.0, "ms", "collect collider geometry")
	_add("nav", "bake %dx%d m" % [size, size], (t2 - t1) / 1000.0, "ms", "%d polygons, cell 0.25 m, agent radius 0.4 m" % nm.get_polygon_count())
	var reg := NavigationRegion3D.new()
	reg.navigation_mesh = nm
	root.add_child(reg)
	var nav := Spatial.private_nav(root)
	var paths := 500 if quick else 2000
	var found := 0
	var length := 0.0
	var t3 := Time.get_ticks_usec()
	for i in paths:
		var a := NavigationServer3D.map_get_closest_point(nav.map, Vector3(rng.randf_range(-size / 2, size / 2), 0, rng.randf_range(-size / 2, size / 2)))
		var b := NavigationServer3D.map_get_closest_point(nav.map, Vector3(rng.randf_range(-size / 2, size / 2), 0, rng.randf_range(-size / 2, size / 2)))
		var p := NavigationServer3D.map_get_path(nav.map, a, b, true)
		if p.size() > 1:
			found += 1
			for k in range(1, p.size()):
				length += p[k - 1].distance_to(p[k])
	var secs := (Time.get_ticks_usec() - t3) / 1e6
	Spatial.free_nav(nav)
	_add("nav", "path queries", paths / secs, "/s", "%d random pairs, %d paths, mean %.1f m" % [paths, found, length / maxi(found, 1)])


# ------------------------------------------------------------------ Current AI

func _suite_ai() -> void:
	var root := _fresh()
	var floor_body := StaticBody3D.new()
	var fm := MeshInstance3D.new()
	fm.mesh = _box_mesh(Vector3(60, 0.2, 60))
	floor_body.add_child(fm)
	floor_body.position.y = -0.1
	floor_body.add_to_group("ground")
	root.add_child(floor_body)
	var n := 200 if quick else 600
	var mesh := _box_mesh(Vector3(0.8, 0.8, 0.8))
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.8, 0.8, 0.8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var planted := 0
	for i in n:
		var b := StaticBody3D.new()
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		b.add_child(mi)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		b.add_child(cs)
		var y := 0.4
		if i % 25 == 0:
			y = 0.4 + rng.randf_range(0.1, 0.5)   # every 25th floats: the checks must find them
			planted += 1
		b.position = Vector3((i % 25) * 2.0 - 25, y, (i / 25) * 2.0 - 25)
		b.name = "Crate%d" % i
		root.add_child(b)
	await physics_frame
	var t0 := Time.get_ticks_usec()
	var sp := Spatial.new(root)
	var t1 := Time.get_ticks_usec()
	var floating := 0
	for c in root.get_children():
		if c != floor_body and str(sp.ground(c).get("status", "")) == "floating":
			floating += 1
	var t2 := Time.get_ticks_usec()
	var objects := root.get_children().filter(func(c): return c != floor_body)
	var ov := sp.overlaps(objects)
	var t3 := Time.get_ticks_usec()
	var prof: Dictionary = Checks.merge_profile({}).profile
	var found := 0
	var per := {}
	for id in Checks.CHECKS:
		var c0 := Time.get_ticks_usec()
		var rep: Dictionary = Checks.new(root, prof).run(root, [id])
		per[id] = (Time.get_ticks_usec() - c0) / 1000.0
		if id == "ground_contact":
			found = rep.findings.size()
	var t4 := Time.get_ticks_usec()
	_add("ai", "index %d objects" % n, (t1 - t0) / 1000.0, "ms", "Spatial.new: collect meshes and bounds")
	_add("ai", "ground test per object", (t2 - t1) / 1000.0 / n, "ms", "5 mesh rays each; found %d of %d planted floaters" % [floating, planted])
	_add("ai", "overlap test, %d objects" % n, (t3 - t2) / 1000.0, "ms", "%d pairs found (expected 0)" % ov.pairs.size())
	_add("ai", "all 8 checks, %d objects" % n, (t4 - t3) / 1000.0, "ms", "ground_contact found %d of %d planted floaters" % [found, planted])
	for id in per:
		_add("ai", "check %s" % id, per[id], "ms", "")


# ------------------------------------------------------------------ app mode

## Markdown for a run, with a column for the reference run when there is one.
func _markdown(env: Dictionary, ref: Dictionary) -> String:
	var lines := PackedStringArray()
	lines.append("# The Current 3D benchmark\n")
	lines.append("Godot %s, %s on %s; %s (%d threads); physics %s; window %dx%d%s\n" % [env.godot, env.renderer,
		env.adapter, env.cpu, env.cores, env.physics_engine, env.window[0], env.window[1], "; quick" if env.quick else ""])
	var old := {}
	if not ref.is_empty():
		var re: Dictionary = ref.env
		lines.append("Reference: Godot %s, %s on %s; %s (%d threads).\n" % [re.godot, re.renderer, re.adapter, re.cpu, re.cores])
		for r in ref.results:
			old[r.suite + "|" + r.name] = r.value
	lines.append("| Suite | Measure | Value | %sNotes |" % ("Reference | Speed-up | " if not ref.is_empty() else ""))
	lines.append("|---|---|---:|%s---|" % ("---:|---:|" if not ref.is_empty() else ""))
	var total := 0.0
	for r in results:
		if r.name == "suite_wall_time":
			total += r.value
			continue
		var row := "| %s | %s | %s %s |" % [r.suite, r.name, _num(r.value), r.unit]
		if not ref.is_empty():
			var key: String = r.suite + "|" + r.name
			var o = old.get(key)
			# Renderer CPU/GPU split differs between renderers: only frame times compare across them.
			var split := str(r.name).ends_with("render cpu") or str(r.name).ends_with("render gpu")
			if split and ref.env.renderer != env.renderer:
				row += " %s | n/a |" % ("" if o == null else _num(o))
			elif o != null and float(o) > 0.0 and float(r.value) > 0.0:
				var x := float(o) / float(r.value) if str(r.unit) == "ms" else float(r.value) / float(o)
				row += " %s | %sx |" % [_num(o), _num(snappedf(x, 0.01))]
			else:
				row += " | |"
		lines.append(row + " %s |" % r.note)
	lines.append("\nTotal %d s." % roundi(total / 1000.0))
	return "\n".join(lines)


func _num(v) -> String:
	var f := float(v)
	return str(int(f)) if f == roundf(f) and absf(f) < 1e9 else str(snappedf(f, 0.001))


## The reference run that ships with the app: the one with the same mode (full or quick).
func _reference(quick_run: bool) -> Dictionary:
	var dir := "res://reference"
	if not DirAccess.dir_exists_absolute(dir):
		return {}
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".json"):
			var d = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join(f)))
			if d is Dictionary and d.has("env") and bool(d.env.get("quick", false)) == quick_run:
				return d
	return {}


## Where results go: a "results" folder next to the program, or the user data
## folder when that can't be written.
func _results_dir() -> String:
	var here := OS.get_executable_path().get_base_dir().path_join("results")
	if not OS.has_feature("template"):
		here = ProjectSettings.globalize_path("user://results")
	if DirAccess.make_dir_recursive_absolute(here) == OK and FileAccess.open(here.path_join(".write_test"), FileAccess.WRITE) != null:
		DirAccess.remove_absolute(here.path_join(".write_test"))
		return here
	here = ProjectSettings.globalize_path("user://results")
	DirAccess.make_dir_recursive_absolute(here)
	return here


func _show_results(env: Dictionary) -> void:
	if world_root:
		world_root.free()
		world_root = null
	var ref := _reference(quick)
	var dir := _results_dir()
	var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("T", "-")
	var base := dir.path_join("bench3d-%s%s-%s" % [env.renderer, "-quick" if quick else "", stamp])
	var data := {"env": env, "results": results}
	var f := FileAccess.open(base + ".json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, " "))
		f.close()
	var md := _markdown(env, ref)
	f = FileAccess.open(base + ".md", FileAccess.WRITE)
	if f:
		f.store_string(md + "\n")
		f.close()
	DisplayServer.window_set_title("The Current 3D benchmark: done")
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	Engine.max_fps = 60

	var ui := PanelContainer.new()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.08, 0.09, 0.11)
	bg.set_content_margin_all(16)
	ui.add_theme_stylebox_override("panel", bg)
	get_root().add_child(ui)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	ui.add_child(box)
	var title := Label.new()
	title.text = "The Current 3D benchmark%s" % (" (quick)" if quick else "")
	title.add_theme_font_size_override("font_size", 24)
	box.add_child(title)
	var info := Label.new()
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.text = "Godot %s · %s on %s · %s (%d threads)" % [env.godot, env.renderer, env.adapter, env.cpu, env.cores]
	if not ref.is_empty():
		info.text += "\nReference: %s on %s (%s). Speed-up = how many times faster this machine is." % [ref.env.renderer, ref.env.adapter, ref.env.cpu]
	info.text += "\nSaved to %s.md and .json" % base
	info.modulate = Color(0.8, 0.82, 0.86)
	box.add_child(info)
	var tree := Tree.new()
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree.hide_root = true
	tree.column_titles_visible = true
	var cols := ["Suite", "Measure", "Value"] + (["Reference", "Speed-up"] if not ref.is_empty() else []) + ["Notes"]
	tree.columns = cols.size()
	for i in cols.size():
		tree.set_column_title(i, cols[i])
		tree.set_column_expand(i, cols[i] in ["Measure", "Notes"])
		tree.set_column_custom_minimum_width(i, 300 if cols[i] == "Measure" else (90 if cols[i] == "Suite" else 120))
	var root_item := tree.create_item()
	for line in md.split("\n"):
		if not line.begins_with("| ") or line.begins_with("| Suite"):
			continue
		var cells := line.substr(2, line.length() - 4).split(" | ")
		var it := tree.create_item(root_item)
		for i in mini(cells.size(), cols.size()):
			it.set_text(i, cells[i].strip_edges())
			if cols[i] in ["Value", "Reference", "Speed-up"]:
				it.set_text_alignment(i, HORIZONTAL_ALIGNMENT_RIGHT)
	box.add_child(tree)
	var row := HBoxContainer.new()
	box.add_child(row)
	var open := Button.new()
	open.text = "Open results folder"
	open.pressed.connect(func(): OS.shell_open(dir))
	row.add_child(open)
	var copy := Button.new()
	copy.text = "Copy as Markdown"
	copy.pressed.connect(func():
		DisplayServer.clipboard_set(md)
		copy.text = "Copied")
	row.add_child(copy)
	var close := Button.new()
	close.text = "Quit"
	close.pressed.connect(quit)
	row.add_child(close)
