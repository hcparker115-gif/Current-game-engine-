extends SceneTree
## Renders views of a scene offscreen, for the `view` tool (experimental, Phase II).
## Launched by the editor as:
##   godot --path <project> --script res://addons/current_ai/runtime/view_runner.gd -- <spec.json>
## The spec names the scene (a temporary copy of the edited scene), the camera
## transforms worked out in the editor, the image size and the render mode. It writes
## one PNG per view and result.json next to the spec, then quits.
##
## Only @tool scripts are kept on the rendered nodes, so the picture matches what the
## editor shows and no game logic runs. The project's autoloads are started by Godot
## before this script runs; they are freed before rendering.

const MODES := ["lit", "clay", "silhouette"]
const BG := Color(0.13, 0.14, 0.16)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("view_runner: no spec given")
		quit(2)
		return
	var spec_path: String = args[0]
	var spec = JSON.parse_string(FileAccess.get_file_as_string(spec_path))
	var dir := spec_path.get_base_dir()
	# Godot starts the project's autoloads in every process, this one included. Take
	# them out before rendering so they cannot change the picture.
	var autoloads := get_root().get_children()
	for n in autoloads:
		n.queue_free()
	var out := {"views": [], "renderer": RenderingServer.get_current_rendering_method(),
		"autoloads_removed": autoloads.map(func(n): return str(n.name))}
	if not spec is Dictionary:
		_finish(dir, {"error": "bad spec"})
		return
	var ps: PackedScene = load(spec.scene)
	if ps == null:
		_finish(dir, {"error": "could not load %s" % spec.scene})
		return
	var scene := ps.instantiate()
	_strip_scripts(scene)
	var mode: String = spec.get("mode", "lit")
	var size := Vector2i(int(spec.size[0]), int(spec.size[1]))

	var vp := SubViewport.new()
	vp.size = size
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.transparent_bg = false
	get_root().add_child(vp)
	vp.add_child(scene)
	var has_env := not scene.find_children("*", "WorldEnvironment", true, false).is_empty()
	var has_light := not scene.find_children("*", "Light3D", true, false).is_empty()
	var added := []
	# Our own environment when we need a known background (clay, silhouette) or the
	# scene has none (the editor shows a default sky; a plain background is clearer).
	if mode != "lit" or not has_env:
		var we := WorldEnvironment.new()
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color.BLACK if mode == "silhouette" else BG
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.55, 0.57, 0.6)
		env.ambient_light_energy = 0.0 if mode == "silhouette" else 0.6
		we.environment = env
		if has_env:
			for e in scene.find_children("*", "WorldEnvironment", true, false):
				e.queue_free()
		vp.add_child(we)
		added.append("environment")
	if mode != "silhouette" and (mode == "clay" or not has_light):
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-55, 35, 0)
		sun.shadow_enabled = true
		vp.add_child(sun)
		added.append("sun")
	if mode != "lit":
		var mat := StandardMaterial3D.new()
		if mode == "silhouette":
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.albedo_color = Color.WHITE
		else:
			mat.albedo_color = Color(0.78, 0.76, 0.72)
			mat.roughness = 0.9
		for g in scene.find_children("*", "GeometryInstance3D", true, false):
			g.material_override = mat
		if scene is GeometryInstance3D:
			scene.material_override = mat
	out["added"] = added
	var cam := Camera3D.new()
	vp.add_child(cam)
	cam.current = true
	var t0 := Time.get_ticks_msec()
	for v in spec.views:
		var t: Array = v.transform
		cam.transform = Transform3D(Vector3(t[0], t[1], t[2]), Vector3(t[3], t[4], t[5]), Vector3(t[6], t[7], t[8]), Vector3(t[9], t[10], t[11]))
		cam.fov = float(v.get("fov", 60.0))
		cam.near = float(v.get("near", 0.05))
		cam.far = float(v.get("far", 4000.0))
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		if img == null:
			_finish(dir, {"error": "the renderer returned no image (no display?)"})
			return
		var file := "%s/%s.png" % [dir, v.name]
		img.save_png(file)
		var bg := Color.BLACK if mode == "silhouette" else BG
		var st := _stats(img, bg, mode != "lit" or not has_env)
		st["name"] = v.name
		st["file"] = file
		out.views.append(st)
	out["render_ms"] = Time.get_ticks_msec() - t0
	_finish(dir, out)


## Coverage = share of pixels that are not background (only when we set the
## background ourselves). Histogram = luminance in 8 bands, darkest first.
func _stats(img: Image, bg: Color, know_bg: bool) -> Dictionary:
	var hist := [0, 0, 0, 0, 0, 0, 0, 0]
	var lum := 0.0
	var covered := 0
	var n := 0
	for y in range(0, img.get_height(), 2):
		for x in range(0, img.get_width(), 2):
			var c := img.get_pixel(x, y)
			var l := c.get_luminance()
			lum += l
			hist[mini(int(l * 8.0), 7)] += 1
			if know_bg and (absf(c.r - bg.r) + absf(c.g - bg.g) + absf(c.b - bg.b)) > 0.03:
				covered += 1
			n += 1
	var out := {"mean_luminance": snappedf(lum / n, 0.001),
		"histogram": hist.map(func(h): return snappedf(float(h) / n, 0.001))}
	if know_bg:
		out["coverage"] = snappedf(float(covered) / n, 0.001)
	return out


func _strip_scripts(n: Node) -> void:
	var s: Script = n.get_script()
	if s != null and not s.is_tool():
		n.set_script(null)
	for c in n.get_children():
		_strip_scripts(c)


func _finish(dir: String, out: Dictionary) -> void:
	var f := FileAccess.open(dir + "/result.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	quit(1 if out.has("error") else 0)
