@tool
extends RefCounted
## `view`: render pictures of the edited 3D scene. Experimental (Phase II).
##
## The editor may be headless, and a headless editor cannot render (see
## docs/phase2/m0-spike.md). So this saves the edited scene, unsaved changes
## included, to a temporary file under .godot/current_ai/, works out the cameras
## here, and launches a separate Godot process (runtime/view_runner.gd) that renders
## offscreen and writes PNGs. One code path whether the editor has a window or not.

const Spatial := preload("res://addons/current_ai/core/spatial.gd")
const EditTools := preload("res://addons/current_ai/tools/edit_tools.gd")
const RUNNER := "res://addons/current_ai/runtime/view_runner.gd"
const WORK := "res://.godot/current_ai/view"
const MAX_VIEWS := 6
const TIMEOUT_MS := 60000

var ctx


func _init(context) -> void:
	ctx = context


func tools() -> Array[Dictionary]:
	return [{
		"name": "view",
		"experimental": true,
		"description": "(Experimental) Render pictures of the edited 3D scene, unsaved changes included, and measure them. `views`: up to 6 of front, back, left, right, top, three_quarter (framed on `node`, default the whole scene) or 'camera:<path>' to look through a Camera3D in the scene. `mode`: lit (the scene's own lights and environment; a default sun and plain background are added if it has none), clay (every surface one matte grey under a fixed sun: shapes and proportions without materials), silhouette (white shapes on black: outlines and coverage). Returns one PNG per view, plus each view's mean luminance, an 8-band luminance histogram and, when the background is known, coverage (share of the picture the scene fills). Renders in a separate Godot process with the project's renderer; on Linux it needs a display (DISPLAY, e.g. Xvfb). Scripts other than @tool scripts do not run; the project's autoloads are started by Godot in that process (their _ready runs) and removed before rendering.",
		"inputSchema": {"type": "object", "properties": {
			"views": {"type": "array", "items": {"type": "string"}, "description": "default [\"three_quarter\"]"},
			"node": {"type": "string", "description": "frame this node instead of the whole scene"},
			"mode": {"type": "string", "enum": ["lit", "clay", "silhouette"], "description": "default lit"},
			"size": {"type": "array", "items": {"type": "integer"}, "description": "[width, height] in pixels, default [512, 384], at most 1280"},
			"margin": {"type": "number", "description": "framing room around the target, 1.0 = tight (default 1.15)"},
		}, "additionalProperties": false},
		"annotations": {"readOnlyHint": true},
		"handler": view,
	}]


func view(args: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"error": "no scene is open. Use scene_open or scene_create first."}
	if not root is Node3D:
		return {"error": "the edited scene's root is a %s, not a Node3D. `view` renders 3D scenes." % root.get_class()}
	if OS.get_name() in ["Linux", "FreeBSD", "NetBSD", "OpenBSD", "BSD"] \
			and OS.get_environment("DISPLAY") == "" and OS.get_environment("WAYLAND_DISPLAY") == "":
		return {"error": "rendering needs a display and there is none (DISPLAY is not set). On a Linux server or CI, run under Xvfb: e.g. `Xvfb :99 &` then start the editor with DISPLAY=:99."}
	var names: Array = args.get("views", ["three_quarter"])
	if names.is_empty() or names.size() > MAX_VIEWS:
		return {"error": "give 1 to %d views" % MAX_VIEWS}
	var size: Array = args.get("size", [512, 384])
	if size.size() != 2 or int(size[0]) < 16 or int(size[1]) < 16 or int(size[0]) > 1280 or int(size[1]) > 1280:
		return {"error": "size must be [width, height], each 16 to 1280"}
	var aspect := float(size[0]) / float(size[1])
	var target: Node = root
	if args.has("node"):
		target = root.get_node_or_null(str(args.node)) if str(args.node) != "." else root
		if target == null:
			return {"error": "node '%s' not found" % args.node}
	var sp := Spatial.new(root)
	if not sp.has_geometry(target):
		return {"error": "%s has no visible geometry to frame" % ("the scene" if target == root else str(args.node))}
	var b := sp.bounds_of(target)
	var margin := float(args.get("margin", 1.15))
	var views := []
	var seen := {}
	for v in names:
		var name := str(v)
		var t: Transform3D
		var fov := 50.0
		var near := 0.05
		var far := 4000.0
		if name.begins_with("camera:"):
			var cam := root.get_node_or_null(name.substr(7)) as Camera3D
			if cam == null:
				return {"error": "'%s': no Camera3D at that path" % name}
			t = cam.global_transform
			fov = cam.fov
			near = cam.near
			far = cam.far
		elif EditTools.VIEW_DIRS.has(name):
			t = EditTools.frame_transform(b, EditTools.VIEW_DIRS[name], fov, margin, aspect)
			far = maxf(far, b.size.length() * 4.0)
		else:
			return {"error": "unknown view '%s'. Use %s or camera:<path>" % [name, ", ".join(EditTools.VIEW_DIRS.keys())]}
		var file := name.replace("camera:", "camera_").replace("/", "_").validate_filename()
		if seen.has(file):
			return {"error": "view '%s' is listed twice" % name}
		seen[file] = true
		var bs := t.basis
		views.append({"name": file, "fov": fov, "near": near, "far": far, "transform": [
			bs.x.x, bs.x.y, bs.x.z, bs.y.x, bs.y.y, bs.y.z, bs.z.x, bs.z.y, bs.z.z, t.origin.x, t.origin.y, t.origin.z]})

	# A fresh work folder with the scene as it is now.
	var work := ProjectSettings.globalize_path(WORK)
	if DirAccess.dir_exists_absolute(work):
		for f in DirAccess.get_files_at(work):
			DirAccess.remove_absolute(work.path_join(f))
	DirAccess.make_dir_recursive_absolute(work)
	var ps := PackedScene.new()
	var e := ps.pack(root)
	if e != OK:
		return {"error": "could not pack the edited scene: %s" % error_string(e)}
	e = ResourceSaver.save(ps, WORK + "/scene.tscn")
	if e != OK:
		return {"error": "could not write the temporary scene: %s" % error_string(e)}
	var mode := str(args.get("mode", "lit"))
	var spec := {"scene": WORK + "/scene.tscn", "mode": mode, "size": [int(size[0]), int(size[1])], "views": views}
	var sf := FileAccess.open(work.path_join("spec.json"), FileAccess.WRITE)
	sf.store_string(JSON.stringify(spec))
	sf.close()

	var t0 := Time.get_ticks_msec()
	var pid := OS.create_process(OS.get_executable_path(), ["--path", ProjectSettings.globalize_path("res://"),
		"--script", RUNNER, "--audio-driver", "Dummy", "--resolution", "64x64", "--", work.path_join("spec.json")])
	if pid <= 0:
		return {"error": "could not start a Godot process to render"}
	while OS.is_process_running(pid):
		if Time.get_ticks_msec() - t0 > TIMEOUT_MS:
			OS.kill(pid)
			return {"error": "rendering took longer than %d s and was stopped" % (TIMEOUT_MS / 1000)}
		await ctx.plugin.get_tree().create_timer(0.1).timeout
	var rpath := work.path_join("result.json")
	if not FileAccess.file_exists(rpath):
		return {"error": "the render process ended without a result (it may have crashed; is a display available?)"}
	var res = JSON.parse_string(FileAccess.get_file_as_string(rpath))
	if not res is Dictionary:
		return {"error": "the render process wrote an unreadable result"}
	if res.has("error"):
		return {"error": "render failed: %s" % res.error}
	var images := []
	var out_views := []
	for v in res.views:
		images.append(Marshalls.raw_to_base64(FileAccess.get_file_as_bytes(v.file)))
		var o: Dictionary = v.duplicate()
		o.erase("file")
		out_views.append(o)
	var out := {"views": out_views, "mode": mode, "size": spec.size,
		"framed": "." if target == root else str(args.node), "bounds": Spatial.aabb_json(b),
		"renderer": res.renderer, "render_ms": res.render_ms, "total_ms": Time.get_ticks_msec() - t0,
		"_images_png_base64": images}
	if not res.added.is_empty():
		out["added_for_render"] = res.added
	return out
