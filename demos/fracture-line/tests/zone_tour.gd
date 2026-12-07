## Renders a level from fixed viewpoints, for checking a zone against its concept sheets. Writes
## OUT_DIR/<n>_<view>.png and OUT_DIR/sheet.png.
##   godot --resolution 960x540 --path demos/fracture-line -s tests/zone_tour.gd -- OUT_DIR [level]
extends SceneTree

const Level := preload("res://scripts/level.gd")

## [name, eye, target] per level id
const VIEWS := {
	"depot": [
		["hero", Vector3(-17.5, 1.7, 21.5), Vector3(6.0, 2.4, -12.0)],
		["from_gate", Vector3(0.0, 1.7, 29.0), Vector3(2.0, 2.5, -20.0)],
		["layout", Vector3(0.0, 72.0, 8.0), Vector3(0.0, 0.0, 0.0)],
		["axonometric", Vector3(-38.0, 34.0, 42.0), Vector3(2.0, 0.0, -4.0)],
		["side_passage", Vector3(-18.2, 1.7, 14.0), Vector3(-18.2, 1.6, -10.0)],
		["hayloft", Vector3(26.5, 5.3, -16.0), Vector3(0.0, 1.0, 6.0)],
		["loft_stairs", Vector3(20.0, 1.7, 14.0), Vector3(27.0, 2.6, -6.0)],
		["dispatch", Vector3(6.0, 1.7, -8.0), Vector3(7.0, 2.6, -24.0)],
	],
	"docks": [
		["hero", Vector3(-30.0, 1.7, -8.0), Vector3(20.0, 3.0, -12.0)],
		["exposed_quay", Vector3(-12.0, 1.7, 1.0), Vector3(20.0, 4.0, -20.0)],
		["layout", Vector3(0.0, 80.0, 0.0), Vector3(0.0, 0.0, -1.0)],
		["axonometric", Vector3(-42.0, 34.0, 42.0), Vector3(2.0, 0.0, -2.0)],
		["barge_flank", Vector3(-15.0, 0.1, 8.0), Vector3(15.0, -0.3, 12.0)],
		["bridge_remnant", Vector3(6.0, 6.7, -21.5), Vector3(-10.0, 0.0, 5.0)],
		["dry_bank", Vector3(24.0, 0.2, 8.0), Vector3(32.0, 1.5, -14.0)],
		["from_the_river", Vector3(6.0, 2.5, 30.0), Vector3(-2.0, 3.0, -12.0)],
	],
	"foundry": [
		["hero", Vector3(-30.0, 1.7, 3.0), Vector3(0.0, 4.5, -12.0)],
		["furnace_hall", Vector3(-6.0, 1.7, 14.0), Vector3(0.0, 4.0, -16.0)],
		["layout", Vector3(0.0, 80.0, 0.0), Vector3(0.0, 0.0, -1.0)],
		["axonometric", Vector3(-40.0, 34.0, 40.0), Vector3(2.0, 0.0, -2.0)],
		["upper_catwalk", Vector3(-12.0, 6.2, -10.8), Vector3(14.0, 5.0, -10.0)],
		["gantry_perch", Vector3(10.0, 1.7, 8.0), Vector3(-2.0, 6.0, -10.0)],
		["quench_court", Vector3(16.0, 1.7, 16.0), Vector3(34.0, 2.5, 4.0)],
		["cooling_yard", Vector3(-16.0, 1.7, 14.0), Vector3(-28.0, 2.0, -12.0)],
		["slag_channel", Vector3(-2.2, 1.7, 9.0), Vector3(0.3, 0.0, -1.0)],
	],
	"heart": [
		["hero", Vector3(-39.0, 1.7, 3.4), Vector3(0.0, 4.0, -8.0)],
		["shard_canyon", Vector3(-30.0, 1.2, 0.5), Vector3(-12.0, 3.0, -9.0)],
		["layout", Vector3(0.0, 95.0, 0.0), Vector3(0.0, 0.0, -1.0)],
		["axonometric", Vector3(-48.0, 42.0, 48.0), Vector3(2.0, 0.0, -2.0)],
		["raised_shelf", Vector3(8.0, 5.3, -18.0), Vector3(0.0, -2.0, 8.0)],
		["exit_arch", Vector3(20.0, 1.8, 1.0), Vector3(37.0, 3.0, -2.0)],
		["flank_loop", Vector3(-14.0, 2.2, 22.0), Vector3(20.0, 1.0, 19.0)],
		["embedded_face", Vector3(31.0, 2.9, 1.0), Vector3(35.0, 2.9, 2.2)],
	],
}

## places the route has to reach, per level id
const PLACES := {
	"depot": {"hayloft": Vector3(20.0, 3.6, -13.0), "balcony": Vector3(15.3, 3.6, -10.0), "side passage": Vector3(-18.2, 0.0, 0.0),
		"dispatch door": Vector3(7.0, 0.0, -22.0), "east racks": Vector3(24.5, 0.0, 16.5)},
	"docks": {"bridge deck": Vector3(12.0, 5.0, -21.5), "barge deck": Vector3(10.0, -0.3, 12.5), "pier end": Vector3(-26.0, 0.0, 17.0),
		"waterline": Vector3(0.0, -1.6, 8.0), "dry bank": Vector3(27.0, -0.8, 6.0), "inland exit": Vector3(32.5, 0.0, -14.0)},
	"foundry": {"catwalk": Vector3(2.0, 4.5, -10.8), "gallery": Vector3(25.0, 4.5, -10.8), "quench court": Vector3(26.0, 0.0, 10.0),
		"east of the channel": Vector3(6.0, 0.0, 18.0), "south flank": Vector3(10.0, 0.0, 19.5), "under the arcade": Vector3(21.0, 0.0, -11.0)},
	"heart": {"raised shelf": Vector3(10.0, 3.5, -22.0), "exit arch": Vector3(33.0, 0.5, -2.0), "basin": Vector3(3.0, -2.6, 3.0),
		"flank loop": Vector3(0.0, 0.0, 22.5), "shard canyon": Vector3(-22.0, -0.8, -3.0)},
}

var level: Node3D
var cam: Camera3D
var label: Label


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0]
	var index := int(args[1]) if args.size() > 1 else 0
	DirAccess.make_dir_recursive_absolute(out)
	level = Level.new()
	root.add_child(level)
	level.build(index, true)
	cam = Camera3D.new()
	cam.fov = 75
	cam.far = 400
	root.add_child(cam)
	var ui := CanvasLayer.new()
	root.add_child(ui)
	label = Label.new()
	label.position = Vector2(12, 8)
	label.add_theme_font_size_override("font_size", 20)
	ui.add_child(label)
	var shots: Array[String] = []
	var views: Array = VIEWS.get(str(level.def.id), [["overview", Vector3(0, 40, 40), Vector3.ZERO]])
	for i in views.size():
		var v: Array = views[i]
		cam.position = v[1]
		cam.look_at(v[2], Vector3.UP if absf((v[2] - v[1]).normalized().y) < 0.99 else Vector3.FORWARD)
		cam.fov = 50 if v[0] == "layout" or v[0] == "axonometric" else 75
		label.text = "%s: %s" % [level.def.name, v[0]]
		for f in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		var file := out.path_join("%d_%s.png" % [i + 1, v[0]])
		root.get_texture().get_image().save_png(file)
		shots.append(file)
	var imgs: Array[Image] = []
	for s in shots:
		imgs.append(Image.load_from_file(s))
	var w := imgs[0].get_width()
	var h := imgs[0].get_height()
	var sheet := Image.create(w * 2, h * int(ceil(imgs.size() / 2.0)), false, imgs[0].get_format())
	for i in imgs.size():
		sheet.blit_rect(imgs[i], Rect2i(0, 0, w, h), Vector2i((i % 2) * w, (i / 2) * h))
	sheet.save_png(out.path_join("sheet.png"))
	print("tour: %d views, %d lights in the zone" % [shots.size(), level.get_meta("lights", -1)])
	# reachability on the baked navigation mesh, from the player's start
	for i in 3:
		await physics_frame
	var map: RID = level.region.get_navigation_map()
	var from: Vector3 = NavigationServer3D.map_get_closest_point(map, level.player_start)
	var targets := {}
	for k in level.spawns.size():
		targets["spawn %d" % k] = level.spawns[k]
	targets.merge(PLACES.get(str(level.def.id), {}))
	var bad := 0
	for name: String in targets:
		var to: Vector3 = targets[name]
		var path := NavigationServer3D.map_get_path(map, from, to, true)
		var end: Vector3 = path[path.size() - 1] if path.size() > 0 else from
		# within a metre across, and on the same level (sculpted ground is not flat to the centimetre)
		var ok := Vector2(end.x - to.x, end.z - to.z).length() < 1.0 and absf(end.y - to.y) < 1.5
		bad += 0 if ok else 1
		var length := 0.0
		for j in range(1, path.size()):
			length += path[j].distance_to(path[j - 1])
		print("  [%s] %s: path %.1f m, ends at %s, %.2f m from it" % ["PASS" if ok else "FAIL", name, length, end.snapped(Vector3.ONE * 0.1), end.distance_to(to)])
	print("tour: %d places unreachable" % bad)
	quit()
