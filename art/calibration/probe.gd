# GPU probe: a short, gentle test of the calibration scene on a real GPU, for an exported
# build someone can double-click. Renders the studio preset from the Hero camera at 1280x720,
# capped at 30 fps, for 10 seconds, then writes probe-result.json and probe-hero.png next to
# the program and quits. It records the adapter, driver and API, video memory in use, and
# CPU and GPU render times per frame (p50/p95/p99). It changes nothing on the machine.
extends Node

const SIZE := Vector2i(1280, 720)
const SECONDS := 10.0
const MAX_FPS := 30

var vp: SubViewport
var label: Label
var cpu := PackedFloat64Array()
var gpu := PackedFloat64Array()
var started_ms := 0


func _ready() -> void:
	Engine.max_fps = MAX_FPS
	DisplayServer.window_set_title("AD-001 GPU probe - 10 seconds, then it closes")
	vp = SubViewport.new()
	vp.size = SIZE
	vp.msaa_3d = Viewport.MSAA_2X
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var scene: Node3D = load("res://calibration.tscn").instantiate()
	vp.add_child(scene)
	scene.apply_preset("studio")
	(scene.get_node("Cameras/Hero") as Camera3D).current = true
	RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
	var view := TextureRect.new()
	view.texture = vp.get_texture()
	view.set_anchors_preset(Control.PRESET_FULL_RECT)
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	add_child(view)
	label = Label.new()
	label.position = Vector2(12, 8)
	label.add_theme_color_override("font_color", Color.YELLOW)
	add_child(label)
	started_ms = Time.get_ticks_msec()


func _process(_delta: float) -> void:
	var t := (Time.get_ticks_msec() - started_ms) / 1000.0
	if t > 1.0:   # skip the first second: shader compiles and the first upload
		cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp.get_viewport_rid()))
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid()))
	label.text = "GPU probe: %.0f s left (capped at %d fps)" % [maxf(0.0, SECONDS - t), MAX_FPS]
	if t >= SECONDS:
		set_process(false)
		_finish()


func _stats(v: PackedFloat64Array) -> Dictionary:
	if v.is_empty():
		return {}
	var s := v.duplicate()
	s.sort()
	var sum := 0.0
	for x in s:
		sum += x
	var at := func(q: float) -> float: return snappedf(s[mini(s.size() - 1, int(q * s.size()))], 0.001)
	return {"mean": snappedf(sum / s.size(), 0.001), "p50": at.call(0.5), "p95": at.call(0.95), "p99": at.call(0.99), "frames": s.size()}


func _finish() -> void:
	var dir := OS.get_executable_path().get_base_dir()
	var img := vp.get_texture().get_image()
	img.save_png(dir.path_join("probe-hero.png"))
	var v := Engine.get_version_info()
	var mb := func(i: int) -> float: return snappedf(RenderingServer.get_rendering_info(i) / 1048576.0, 0.1)
	var result := {
		"test": "AD-001 studio preset, Hero camera, %dx%d, MSAA 2x, capped at %d fps, %d s" % [SIZE.x, SIZE.y, MAX_FPS, int(SECONDS)],
		"godot": "%s.%s.%s" % [v.major, v.minor, v.patch],
		"renderer": RenderingServer.get_current_rendering_method(),
		"driver": RenderingServer.get_current_rendering_driver_name(),
		"adapter": RenderingServer.get_video_adapter_name(),
		"vendor": RenderingServer.get_video_adapter_vendor(),
		"api": RenderingServer.get_video_adapter_api_version(),
		"adapter_type": ["other", "integrated", "discrete", "virtual", "cpu"][RenderingServer.get_video_adapter_type()],
		"os": OS.get_name() + " " + OS.get_version(),
		"cpu": OS.get_processor_name(),
		"render_ms_cpu": _stats(cpu),
		"render_ms_gpu": _stats(gpu),
		"video_memory_mb": {"total": mb.call(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED),
			"textures": mb.call(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED),
			"buffers": mb.call(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED)},
		"draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		"image_sha256": FileAccess.get_sha256(dir.path_join("probe-hero.png")),
	}
	var f := FileAccess.open(dir.path_join("probe-result.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(result, "  ", false) + "\n")
	f.close()
	print(JSON.stringify(result, "  ", false))
	get_tree().quit()
