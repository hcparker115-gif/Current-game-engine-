## A forged character (forge/characters/*.glb, proposed): the skinned model, its clips, and its
## weapons held in the hands. Materials named after approved records get the approved material
## (Art.forged_prop); any other slot keeps the forge's flat preview colour until a material for it
## is approved.
##
## The model is authored facing +Z; the game's bodies face -Z, so the model is turned half a circle.
class_name Rig
extends Node3D

const CHARACTERS := {
	"hero": {"model": "res://forge/characters/hero.glb", "cond": "weathered",
		"tint": {"woven_canvas": Color(0.4, 0.37, 0.32), "woven_canvas__cape": Color(0.2, 0.19, 0.19),
			"woven_canvas__scarf": Color(0.45, 0.24, 0.17), "woven_canvas__tabard": Color(0.26, 0.26, 0.31)},
		"held": [["R", "res://forge/weapons/hero_sword.glb", "blade", 0.0, "clean"],
				 ["L", "res://forge/weapons/hero_shield.glb", "shield", 0.0, "weathered"]]},
	"skeleton": {"model": "res://forge/characters/skeleton.glb", "cond": "weathered",
		"tint": {"woven_canvas": Color(0.38, 0.33, 0.27), "woven_canvas__shroud": Color(0.27, 0.25, 0.22),
			"brushed_steel": Color(0.62, 0.45, 0.33), "brushed_steel__rust": Color(0.55, 0.36, 0.24)},
		"held": [["R", "res://forge/weapons/skeleton_sword.glb", "blade", 0.0, "weathered"]]},
	"ghoul": {"model": "res://forge/characters/ghoul.glb", "cond": "weathered", "tint": {"woven_canvas": Color(0.35, 0.31, 0.26), "woven_canvas__wrap": Color(0.42, 0.37, 0.3)}, "held": []},
	"brute": {"model": "res://forge/characters/brute.glb", "cond": "weathered",
		"tint": {"woven_canvas": Color(0.3, 0.26, 0.2), "brushed_steel": Color(0.55, 0.5, 0.45),
			"brushed_steel__iron": Color(0.4, 0.38, 0.36)},
		"held": [["R", "res://forge/weapons/brute_maul.glb", "blade", 0.16, "weathered"]]},
}

static var _looped := {}

var kind := ""
var model: Node3D
var ap: AnimationPlayer
var skeleton: Skeleton3D
var held := {}                    # "R"/"L" -> the weapon node
var meshes: Array[MeshInstance3D] = []
var clip := ""


static func available(k: String) -> bool:
	return CHARACTERS.has(k) and ResourceLoader.exists(CHARACTERS[k].model)


func build(k: String) -> void:
	kind = k
	var c: Dictionary = CHARACTERS[k]
	model = Art.forged_prop(c.model, c.cond, c.tint)
	model.rotation.y = PI
	add_child(model)
	ap = model.find_children("*", "AnimationPlayer", true, false)[0]
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	if not _looped.has(c.model):
		_looped[c.model] = true
		for n in ["idle", "run", "walk", "block"]:   # looping is a property of the shared clips
			if ap.has_animation(n):
				ap.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	for n in model.find_children("*", "MeshInstance3D", true, false):
		meshes.append(n as MeshInstance3D)
	for h in c.held:
		_hold(h[0], Art.forged_prop(h[1], h[4]), h[2], h[3])


func _hold(side: String, weapon: Node3D, how: String, grip_back: float) -> void:
	# Rest geometry of the hand: the fingers curl around the grip axis toward the palm side `n`,
	# the thumb sits at the `t` end of the grip. A blade leaves the fist on the thumb side, its
	# edges in the plane of the forearm; a shield's grip bar runs along the fist with its face on
	# the back of the hand.
	var hb := skeleton.find_bone("hand_" + side)
	var wrist := skeleton.get_bone_global_rest(hb).origin
	var knuckle := skeleton.get_bone_global_rest(skeleton.find_bone("middle_01_" + side)).origin
	var dir := (knuckle - wrist).normalized()
	var sx := 1.0 if side == "L" else -1.0
	var n := Vector3(-sx, 0, 0)
	n = (n - dir * n.dot(dir)).normalized()
	var t := dir.cross(n).normalized() * -sx            # the thumb end of the grip
	var grip := knuckle + n * 0.03 - dir * 0.012
	var b: Basis
	if how == "shield":
		b = Basis((t).cross(n), t, n)                      # x, y = grip bar, z = n (face is -z)
	else:
		var y := -dir
		b = Basis(y.cross(-t), y, -t)                      # tip (-z) toward the thumb
	var want := Transform3D(b.orthonormalized(), grip)
	if grip_back != 0.0:                                   # hold a long haft up from its butt
		want = want * Transform3D(Basis(), Vector3(0, 0, -grip_back))
	var att := BoneAttachment3D.new()
	att.bone_name = "hand_" + side
	skeleton.add_child(att)
	var holder := Node3D.new()
	holder.transform = skeleton.get_bone_global_rest(hb).affine_inverse() * want
	att.add_child(holder)
	holder.add_child(weapon)
	held[side] = weapon


func play(name: String, blend := 0.12, speed := 1.0, restart := false) -> void:
	if not ap.has_animation(name):
		return
	if clip != name or restart:
		clip = name
		ap.play(name, blend)
		if restart:
			ap.seek(0.0, true)
	ap.speed_scale = speed


func show_pose(name: String, t: float) -> void:
	# A still frame, for review sheets.
	clip = name
	ap.play(name, 0.0)
	ap.seek(t, true)
	ap.pause()


func length(name: String) -> float:
	return ap.get_animation(name).length if ap.has_animation(name) else 0.0
