## GPU check, stage 1: renders the forged characters and weapons in the courtyard's own lighting, for
## review on real hardware. Called from game.gd in --gpu-check mode before the timed match.
##
## Writes into OUT/sheets/:
##   <kind>_<view or clip@t>.png   one image per frame, at the window's resolution
##   <kind>_sheet.png              those frames as one contact sheet (4 per row, half size)
##   warden_<view>.png, warden_sheet.png   GPT's Courtyard Warden hero, turnaround
##   hero_runstrip_NN.png          8 consecutive run frames (1/30 s apart), close on the torso: the
##                                 cloth and leather should stay put on the body, not slide over it
##   weapons_*.png                 each forged weapon, close
class_name GpuCheck
extends RefCounted

const FRAMES := {
	"hero": ["idle@0", "run@0.18", "light1@0.23", "light3@0.2", "heavy@0.42", "heavy@0.56", "block@0", "roll@0.2"],
	"skeleton": ["idle@0", "walk@0.3", "attack@0.6", "attack@0.72", "stagger@0.12", "death@1.4"],
	"ghoul": ["idle@0", "walk@0.2", "attack@0.38", "attack@0.48", "stagger@0.12", "death@1.3"],
	"brute": ["idle@0", "walk@0.4", "attack@1.0", "attack@1.16", "rise@0.6", "death@2.0"],
}
const HEIGHT := {"hero": 1.85, "skeleton": 1.85, "ghoul": 1.6, "brute": 2.4}
const SPOT := Vector3(0, 0, 2)        # the hero's spawn point: open floor, the gate behind


static func run(host: Node, out: String) -> int:
	var dir := out.path_join("sheets")
	DirAccess.make_dir_recursive_absolute(dir)
	var tree := host.get_tree()
	var cam := Camera3D.new()
	cam.fov = 40.0
	host.add_child(cam)
	cam.make_current()
	var count := 0
	for kind: String in FRAMES:
		var stand := Node3D.new()
		host.add_child(stand)
		stand.global_position = SPOT
		var rig := Rig.new()
		stand.add_child(rig)
		rig.build(kind)
		var h: float = HEIGHT[kind]
		var d := h * 1.8
		var at := SPOT + Vector3(0, h * 0.5, 0)
		var images: Array[Image] = []
		var shots: Array = []
		for v in [["front", Vector3(0, h * 0.6, -d)], ["three", Vector3(-d * 0.65, h * 0.7, -d * 0.75)],
				["side", Vector3(-d, h * 0.6, 0)], ["back", Vector3(0, h * 0.6, d)]]:
			shots.append(["idle@0", v[0], v[1]])
		for f: String in FRAMES[kind].slice(1):
			shots.append([f, f.replace("@", "_at_"), Vector3(-d * 0.65, h * 0.7, -d * 0.75)])
		for s in shots:
			var parts: PackedStringArray = String(s[0]).split("@")
			rig.show_pose(parts[0], float(parts[1]))
			cam.look_at_from_position(SPOT + s[2], at, Vector3.UP)
			var img := await _grab(tree)
			img.save_png(dir.path_join("%s_%s.png" % [kind, s[1]]))
			images.append(img)
			count += 1
		_contact(images).save_png(dir.path_join(kind + "_sheet.png"))
		if kind == "hero":
			# texture-slide check: consecutive frames, close on the torso and hips
			cam.look_at_from_position(SPOT + Vector3(-0.9, 1.25, -1.0), SPOT + Vector3(0, 1.1, 0), Vector3.UP)
			for i in 8:
				rig.show_pose("run", 0.1 + i / 30.0)
				(await _grab(tree)).save_png(dir.path_join("hero_runstrip_%02d.png" % i))
				count += 1
		stand.queue_free()
		await tree.process_frame
	# GPT's Courtyard Warden (the hero with hero_model "warden"): a turnaround, as it stands in game
	if ResourceLoader.exists("res://content/combatants/hero.glb"):
		var stand := Node3D.new()
		host.add_child(stand)
		stand.global_position = SPOT
		var warden = preload("res://scripts/combatant_model.gd").new()
		stand.add_child(warden)
		warden.assemble("hero")
		var h := 1.85
		var d := h * 1.8
		var images: Array[Image] = []
		for v in [["front", Vector3(0, h * 0.6, -d)], ["three", Vector3(-d * 0.65, h * 0.7, -d * 0.75)],
				["side", Vector3(-d, h * 0.6, 0)], ["back", Vector3(0, h * 0.6, d)]]:
			cam.look_at_from_position(SPOT + v[1], SPOT + Vector3(0, h * 0.5, 0), Vector3.UP)
			var img := await _grab(tree)
			img.save_png(dir.path_join("warden_%s.png" % v[0]))
			images.append(img)
			count += 1
		_contact(images).save_png(dir.path_join("warden_sheet.png"))
		stand.queue_free()
		await tree.process_frame
	# the weapons on their own, close
	var weapons := {"hero_sword": "clean", "hero_shield": "weathered", "skeleton_sword": "weathered", "brute_maul": "weathered"}
	for w: String in weapons:
		var stand := Node3D.new()
		host.add_child(stand)
		stand.global_position = SPOT + Vector3(0, 1.2, 0)
		var m := Art.forged_prop("res://forge/weapons/%s.glb" % w, weapons[w])
		stand.add_child(m)
		var aabb := _bounds(m)
		var c := stand.global_transform * aabb.get_center()
		var r := aabb.size.length() * 0.75
		for v in [["side", Vector3(-1, 0.25, 0)], ["front", Vector3(-0.3, 0.3, -1)]]:
			cam.look_at_from_position(c + (v[1] as Vector3).normalized() * r * 1.6, c, Vector3.UP)
			(await _grab(tree)).save_png(dir.path_join("weapons_%s_%s.png" % [w, v[0]]))
			count += 1
		stand.queue_free()
		await tree.process_frame
	cam.queue_free()
	return count


static func _grab(tree: SceneTree) -> Image:
	for i in 4:
		await tree.process_frame
	await RenderingServer.frame_post_draw
	return tree.root.get_viewport().get_texture().get_image()


static func _contact(images: Array[Image]) -> Image:
	var w := images[0].get_width() / 2
	var h := images[0].get_height() / 2
	var cols := mini(images.size(), 4)
	var rows := ceili(images.size() / 4.0)
	var sheet := Image.create(w * cols, h * rows, false, images[0].get_format())
	for i in images.size():
		var small := images[i].duplicate() as Image
		small.resize(w, h, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(small, Rect2i(0, 0, w, h), Vector2i((i % 4) * w, (i / 4) * h))
	return sheet


static func _bounds(n: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = (mi as MeshInstance3D).get_aabb()
		b = (mi as MeshInstance3D).transform * b
		box = b if first else box.merge(b)
		first = false
	return box
