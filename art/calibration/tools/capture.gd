# Renders the fixed calibration captures: every preset from every fixed camera, each PNG with a
# JSON record beside it (camera, lights, environment, exposure, renderer, adapter, driver,
# resolution, file hashes), and a summary with colour-chart and gray-card readings.
#
#   godot --path art/calibration -s tools/capture.gd -- [--scene=res://...tscn] [--out=DIR] [--size=1600x900]
#         [--presets=a,b] [--cameras=a,b] [--frames=N] [--check] [--max-fps=N]
#
# The scene defaults to the project setting calibration/capture/scene, so an exported build can
# default to a material board through a feature tag (see project.godot). The setting (or
# --scene) may list several scenes, comma-separated: each is captured in turn into its own
# folder (named after the scene's folder, e.g. materials/oak/board.tscn -> oak/).
#
# --max-fps (default 30) caps how fast frames are rendered, so a capture run uses a share of
# the GPU and the machine stays usable (0 = uncapped, for a dedicated benchmark run). Render
# times are per frame, so the cap does not change them; p50/p95/p99 are recorded.
#
# --check fails the run (exit 1) unless the colour pipeline holds up where it can be judged
# without a person: under the two neutral presets (neutral_daylight, studio) the chart's
# neutral row and the 18% card come out neutral (no channel more than 3 levels from another)
# and the neutral row steps down from white to black in every preset. Whether the result
# looks right is for a person to judge, from the images.
#
# Needs a display (it renders): on a server, run it under xvfb-run. A headless Godot cannot
# read back rendered images. Frame times are recorded, but on a software renderer (llvmpipe,
# lavapipe) they say nothing about a real GPU: the record marks them as such.
class_name CalibrationCapture   # the exported capture build starts it as the main loop (project.godot)
extends SceneTree

var scene_path: String = ProjectSettings.get_setting_with_override("calibration/capture/scene")
var zip_name: String = ProjectSettings.get_setting_with_override("calibration/capture/zip")

var out_dir := ""
var size := Vector2i(1600, 900)
var presets: PackedStringArray = []
var fatal := false        # a usage error (unknown preset): fails the run even without --check
var cams: PackedStringArray = []
var settle_frames := 8
var timing_frames := 30
var check := false
var max_fps := 30
const NEUTRAL_PRESETS := ["neutral_daylight", "studio"]
const MAX_NEUTRAL_CHROMA := 3.0


func _initialize() -> void:
	# cameras tagged "wireframe" (the kit board's) render the mesh wireframe; Godot builds
	# wireframes only for meshes loaded after this is set
	RenderingServer.set_debug_generate_wireframes(true)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="):
			scene_path = a.substr(8)
		elif a.begins_with("--out="):
			out_dir = a.substr(6)
		elif a.begins_with("--size="):
			var p := a.substr(7).split("x")
			size = Vector2i(int(p[0]), int(p[1]))
		elif a.begins_with("--presets="):
			presets = a.substr(10).split(",")
		elif a.begins_with("--cameras="):
			cams = a.substr(10).split(",")
		elif a.begins_with("--frames="):
			timing_frames = int(a.substr(9))
		elif a.begins_with("--max-fps="):
			max_fps = int(a.substr(10))
		elif a == "--check":
			check = true
	if out_dir == "" and OS.has_feature("template"):
		out_dir = OS.get_executable_path().get_base_dir().path_join("captures")   # an exported build
	if out_dir == "":
		out_dir = ProjectSettings.globalize_path("res://captures/" + Time.get_datetime_string_from_system(true).replace(":", "-"))
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("CAPTURE FAIL: needs a display (run under xvfb-run); a headless Godot cannot read back renders")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(out_dir)
	Engine.max_fps = max_fps
	var vp := SubViewport.new()
	vp.size = size
	vp.msaa_3d = Viewport.MSAA_2X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.own_world_3d = true
	root.add_child(vp)
	# Show what is being rendered, with progress, so a person running it can see it working.
	# The window only displays the viewport's texture; the captures are read from the viewport.
	var view := TextureRect.new()
	view.texture = vp.get_texture()
	view.set_anchors_preset(Control.PRESET_FULL_RECT)
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	root.add_child(view)
	var label := Label.new()
	label.position = Vector2(12, 8)
	label.add_theme_color_override("font_color", Color.YELLOW)
	root.add_child(label)
	RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
	var paths := scene_path.split(",", false)
	var all_failed: PackedStringArray = []
	var images := 0
	var base_dir := out_dir
	var base_presets := presets
	for i in paths.size():
		var path := paths[i].strip_edges()
		var dir := base_dir if paths.size() == 1 else base_dir.path_join(_scene_label(path))
		presets = base_presets
		var res: Array = await _capture_scene(vp, label, path, dir, "%d of %d: " % [i + 1, paths.size()] if paths.size() > 1 else "")
		images += res[0]
		for f: String in res[1]:
			all_failed.append(_scene_label(path) + ": " + f)
	out_dir = base_dir
	if (check or fatal) and not all_failed.is_empty():
		for f in all_failed:
			printerr("  FAIL: " + f)
		_zip_results()
		print("CAPTURE FAIL: %d checks failed (%d images in %s)" % [all_failed.size(), images, out_dir])
		quit(1)
		return
	_zip_results()
	print("CAPTURE OK: %d images in %s" % [images, out_dir])
	quit(0)


## A scene's subfolder in a multi-scene run: its folder (materials/oak/board.tscn -> oak), or
## its file name for a scene at the project root (calibration.tscn -> calibration).
func _scene_label(path: String) -> String:
	var d := path.get_base_dir().get_file()
	return d if d != "" else path.get_file().get_basename()


## Captures one scene into dir; returns [image count, failed checks].
func _capture_scene(vp: SubViewport, label: Label, scene_file: String, dir: String, prefix: String) -> Array:
	out_dir = dir
	DirAccess.make_dir_recursive_absolute(out_dir)
	var scene: Node3D = load(scene_file).instantiate()
	vp.add_child(scene)
	if presets.is_empty():
		presets = PackedStringArray(scene.PRESETS)
	for p in presets:
		if not p in scene.PRESETS:
			var msg := "unknown preset '%s' (this scene has %s)" % [p, ", ".join(scene.PRESETS)]
			fatal = true
			scene.free()
			return [0, [msg]]
	var renderer := _renderer()
	var summary := {"renderer": renderer, "size": [size.x, size.y], "scene": scene_file, "scene_sha256": _sha(scene_file),
		"builder_sha256": _sha("res://tools/build_scene.gd"), "captures": [], "readings": {}}
	print("capturing %s: %d presets at %dx%d on %s (%s)" % [scene_file, presets.size(), size.x, size.y, renderer.adapter, renderer.driver])
	for p in presets:
		var preset_node: Node3D = scene.apply_preset(p)
		for cam: Camera3D in scene.cameras():
			if not cams.is_empty() and not cam.name in cams:
				continue
			cam.current = true
			vp.debug_draw = Viewport.DEBUG_DRAW_WIREFRAME if cam.has_meta("wireframe") else Viewport.DEBUG_DRAW_DISABLED
			label.text = "%s%s capture %d of %d: %s / %s (capped at %d fps)" % [prefix, scene_file.get_base_dir().get_file() if prefix != "" else "AD-001", summary.captures.size() + 1,
				presets.size() * (scene.cameras().size() if cams.is_empty() else cams.size()), p, cam.name, max_fps]
			for i in settle_frames:
				await process_frame
			var cpu := PackedFloat64Array()
			var gpu := PackedFloat64Array()
			for i in timing_frames:
				await process_frame
				cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp.get_viewport_rid()))
				gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid()))
			var img := vp.get_texture().get_image()
			var stem := "%s__%s" % [p, cam.name]
			var png := out_dir.path_join(stem + ".png")
			img.save_png(png)
			var rec := {
				"preset": p, "camera": _camera(cam), "lighting": _lighting(preset_node),
				"renderer": renderer, "size": [size.x, size.y], "msaa_3d": "2x",
				"scene_sha256": summary.scene_sha256, "preset_sha256": _sha(scene.preset_file(p) if scene.has_method("preset_file") else "res://presets/%s.tscn" % p),
				"image": stem + ".png", "image_sha256": FileAccess.get_sha256(png),
				"render_ms": {"cpu": _stats(cpu), "gpu": _stats(gpu), "frames": timing_frames, "max_fps": max_fps,
					"note": "software renderer: not a GPU measurement" if renderer.software else "measured on the adapter named in renderer"},
				"captured_utc": Time.get_datetime_string_from_system(true),
			}
			if scene.has_method("read_image"):
				var board: Dictionary = scene.read_image(p, cam, img)
				if not board.is_empty():
					rec["board"] = board
					summary.readings[p + "/" + cam.name] = board
			if cam.name == "Chart":
				rec["chart"] = _chart(scene, cam, img)
				summary.readings[p + "/chart"] = rec.chart.summary
			if cam.name == "References":
				rec["gray_card"] = _patch(img, cam.unproject_position(scene.get_node("References/GrayCard18").global_position), 7)
				summary.readings[p + "/gray_card"] = rec.gray_card
			_write_json(out_dir.path_join(stem + ".json"), rec)
			summary.captures.append(stem)
			print("  %s" % stem)
	var failed := _checks(summary)
	if scene.has_method("checks"):
		for r: Dictionary in scene.checks(summary.readings):
			summary.checks.append(r)
			if not r.pass:
				failed.append(r.check)
	_write_json(out_dir.path_join("summary.json"), summary)
	scene.queue_free()
	await process_frame
	return [summary.captures.size(), failed]


func _checks(summary: Dictionary) -> PackedStringArray:
	var failed: PackedStringArray = []
	var results := []
	for key: String in summary.readings:
		var p := key.get_slice("/", 0)
		var r: Dictionary = summary.readings[key]
		if key.ends_with("/chart"):
			results.append({"check": p + ": chart neutral row steps down white to black", "pass": r.neutral_row_ordered})
			if p in NEUTRAL_PRESETS:
				results.append({"check": "%s: chart neutral row is neutral (max chroma %s <= %s)" % [p, r.neutral_row_max_chroma, MAX_NEUTRAL_CHROMA],
					"pass": r.neutral_row_max_chroma <= MAX_NEUTRAL_CHROMA})
		elif key.ends_with("/gray_card") and p in NEUTRAL_PRESETS:
			var c: Array = r.srgb
			var chroma := maxf(absf(c[0] - c[1]), maxf(absf(c[1] - c[2]), absf(c[0] - c[2])))
			results.append({"check": "%s: 18%% card is neutral (chroma %.1f <= %s)" % [p, chroma, MAX_NEUTRAL_CHROMA], "pass": chroma <= MAX_NEUTRAL_CHROMA})
	for r in results:
		if not r.pass:
			failed.append(r.check)
	summary["checks"] = results
	return failed


func _renderer() -> Dictionary:
	var adapter := RenderingServer.get_video_adapter_name()
	var software := adapter.to_lower().contains("llvmpipe") or adapter.to_lower().contains("lavapipe") or adapter.to_lower().contains("swiftshader")
	var v := Engine.get_version_info()
	return {
		"godot": "%s.%s.%s.%s" % [v.major, v.minor, v.patch, v.status],
		"method": RenderingServer.get_current_rendering_method(),
		"driver": RenderingServer.get_current_rendering_driver_name(),
		"adapter": adapter, "vendor": RenderingServer.get_video_adapter_vendor(),
		"api": RenderingServer.get_video_adapter_api_version(),
		"type": ["other", "integrated", "discrete", "virtual", "cpu"][RenderingServer.get_video_adapter_type()],
		"software": software, "os": OS.get_name(), "cpu": OS.get_processor_name(),
	}


func _xf(t: Transform3D) -> Dictionary:
	return {"origin": [t.origin.x, t.origin.y, t.origin.z],
		"basis_x": [t.basis.x.x, t.basis.x.y, t.basis.x.z], "basis_y": [t.basis.y.x, t.basis.y.y, t.basis.y.z],
		"basis_z": [t.basis.z.x, t.basis.z.y, t.basis.z.z]}


func _camera(c: Camera3D) -> Dictionary:
	return {"name": String(c.name), "transform": _xf(c.global_transform),
		"projection": "orthogonal" if c.projection == Camera3D.PROJECTION_ORTHOGONAL else "perspective",
		"fov_v_deg": c.fov, "ortho_size": c.size, "near": c.near, "far": c.far}


func _col(c: Color) -> Array:
	return [snappedf(c.r, 0.0001), snappedf(c.g, 0.0001), snappedf(c.b, 0.0001)]


func _lighting(p: Node3D) -> Dictionary:
	var out := {"preset_node": String(p.name), "lights": []}
	var we: WorldEnvironment = p.get_node("WorldEnvironment")
	var e := we.environment
	var a: CameraAttributesPractical = we.camera_attributes
	out["environment"] = {
		"background": ["clear_color", "color", "sky", "canvas", "keep", "camera_feed"][e.background_mode],
		"background_color": _col(e.background_color),
		"sky_material": e.sky.sky_material.get_class() if e.sky else null,
		"ambient_source": ["background", "disabled", "color", "sky"][e.ambient_light_source],
		"ambient_color": _col(e.ambient_light_color), "ambient_energy": e.ambient_light_energy,
		"tonemap": ["linear", "reinhard", "filmic", "aces", "agx"][e.tonemap_mode], "tonemap_exposure": e.tonemap_exposure,
		"glow": e.glow_enabled, "ssao": e.ssao_enabled, "ssil": e.ssil_enabled, "ssr": e.ssr_enabled,
		"sdfgi": e.sdfgi_enabled, "fog": e.fog_enabled, "volumetric_fog": e.volumetric_fog_enabled,
		"adjustment": e.adjustment_enabled,
	}
	out["exposure"] = {"auto_exposure": a.auto_exposure_enabled, "multiplier": a.exposure_multiplier,
		"sensitivity_iso": a.exposure_sensitivity}
	for n in p.find_children("*", "Light3D", true, false):
		var l: Light3D = n
		var d := {"name": String(l.name), "type": l.get_class(), "transform": _xf(l.global_transform),
			"color": _col(l.light_color), "energy": l.light_energy, "shadow": l.shadow_enabled}
		if l is DirectionalLight3D:
			d["angular_distance_deg"] = l.light_angular_distance
		elif l is OmniLight3D:
			d["range"] = l.omni_range
			d["attenuation"] = l.omni_attenuation
		elif l is SpotLight3D:
			d["range"] = l.spot_range
			d["angle_deg"] = l.spot_angle
		out.lights.append(d)
	return out


## Mean sRGB (0-255) over a (2r+1)^2 block around a pixel.
func _patch(img: Image, at: Vector2, r: int) -> Dictionary:
	var sum := Vector3.ZERO
	var n := 0
	var c := Vector2i(int(round(at.x)), int(round(at.y)))
	for y in range(c.y - r, c.y + r + 1):
		for x in range(c.x - r, c.x + r + 1):
			if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
				continue
			var p := img.get_pixel(x, y)
			sum += Vector3(p.r, p.g, p.b)
			n += 1
	var m := sum / maxi(n, 1) * 255.0
	return {"px": [c.x, c.y], "srgb": [snappedf(m.x, 0.1), snappedf(m.y, 0.1), snappedf(m.z, 0.1)]}


func _chart(scene: Node3D, cam: Camera3D, img: Image) -> Dictionary:
	var patches := []
	var neutral_chroma := 0.0
	var neutral_l := []
	for i in 24:
		var node: Node3D = scene.get_node("ColorChart/Patch%02d" % (i + 1))
		var r := _patch(img, cam.unproject_position(node.global_position), 9)
		patches.append(r)
		if i >= 18:
			var s: Array = r.srgb
			neutral_chroma = maxf(neutral_chroma, maxf(absf(s[0] - s[1]), maxf(absf(s[1] - s[2]), absf(s[0] - s[2]))))
			neutral_l.append(snappedf((s[0] + s[1] + s[2]) / 3.0, 0.1))
	var ordered := true
	for i in range(1, neutral_l.size()):
		ordered = ordered and neutral_l[i] < neutral_l[i - 1]
	return {"patches": patches, "summary": {"neutral_row_max_chroma": snappedf(neutral_chroma, 0.1),
		"neutral_row_levels": neutral_l, "neutral_row_ordered": ordered}}


func _stats(v: PackedFloat64Array) -> Dictionary:
	if v.is_empty():
		return {}
	var s := v.duplicate()
	s.sort()
	var at := func(q: float) -> float: return snappedf(s[mini(s.size() - 1, int(q * s.size()))], 0.001)
	var sum := 0.0
	for x in s:
		sum += x
	return {"mean": snappedf(sum / s.size(), 0.001), "p50": at.call(0.5), "p95": at.call(0.95), "p99": at.call(0.99)}


func _sha(res_path: String) -> String:
	return FileAccess.get_sha256(res_path)


func _write_json(path: String, data: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "  ", false) + "\n")
	f.close()


## An exported build packs its results into one zip next to the program (the file name is the
## project setting calibration/capture/zip), so whoever ran it has a single file to send back,
## however the program was started.
func _zip_results() -> void:
	if zip_name == "" or not OS.has_feature("template"):
		return
	var path := OS.get_executable_path().get_base_dir().path_join(zip_name)
	var z := ZIPPacker.new()
	if z.open(path) != OK:
		printerr("could not write " + path)
		return
	_zip_dir(z, out_dir, "")
	z.close()
	print("results packed into " + path)


func _zip_dir(z: ZIPPacker, dir: String, prefix: String) -> void:
	for f in DirAccess.get_files_at(dir):
		z.start_file(prefix + f)
		z.write_file(FileAccess.get_file_as_bytes(dir.path_join(f)))
		z.close_file()
	for sub in DirAccess.get_directories_at(dir):
		_zip_dir(z, dir.path_join(sub), prefix + sub + "/")
