## A forged creature (.glb from tools/forge): skinned mesh, baked chitin, clips idle / walk /
## attack / death. The defeat runs in three beats: the core goes dark, the shards drop, the frame
## folds through the knees. The core is darkened here at runtime; the rest is the death clip.
extends "res://scripts/looks/look.gd"

const STRIKE_AT := 0.78      # seconds into the attack clip where the blow lands
const WALK_METRES := 1.5     # ground covered by one walk cycle at size 1
const CORE_FADE := 0.25

static var _scenes := {}

var path := ""
var _model: Node3D
var _ap: AnimationPlayer
var _meshes: Array[MeshInstance3D] = []
var _core: StandardMaterial3D
var _flash_mat: StandardMaterial3D
var _state := ""
var _dying := false


func build(_kind: String, _def: Dictionary) -> void:
	if not _scenes.has(path):
		var scene: PackedScene = load(path)
		_scenes[path] = scene
		# looping is a property of the shared clips, so set it once per model
		var probe := scene.instantiate()
		var ap: AnimationPlayer = probe.find_children("*", "AnimationPlayer", true, false)[0]
		for clip in ["idle", "walk"]:
			if ap.has_animation(clip):
				ap.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		probe.free()
	_model = (_scenes[path] as PackedScene).instantiate()
	add_child(_model)
	scale = Vector3.ONE * size
	_ap = _model.find_children("*", "AnimationPlayer", true, false)[0]
	for n in _model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		_meshes.append(mi)
		for s in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(s)
			if m is StandardMaterial3D and m.resource_name == "core":
				_core = (m as StandardMaterial3D).duplicate()   # each husk's core dies on its own
				mi.set_surface_override_material(s, _core)
	_flash_mat = StandardMaterial3D.new()
	_flash_mat.albedo_color = Color(1, 1, 1, 0.55)
	_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_play("idle", 0.0)
	_ap.seek(randf() * _ap.current_animation_length, true)


func _play(clip: String, blend := 0.15, speed := 1.0) -> void:
	if _state != clip:
		_state = clip
		_ap.play(clip, blend)
	_ap.speed_scale = speed


func animate(_dt: float, stride: float, windup: float, windup_total: float) -> void:
	if _dying:
		return
	if windup >= 0.0:
		# time the clip so its strike lands when the game applies the hit
		if _state != "attack":
			_play("attack", 0.08, STRIKE_AT / maxf(windup_total, 0.05))
			_ap.seek(0.0, true)
		return
	if _state == "attack" and _ap.is_playing() and _ap.current_animation_position < _ap.current_animation_length - 0.1:
		return   # let the recovery finish
	if stride > 0.4:
		_play("walk", 0.2, clampf(stride / (WALK_METRES * size), 0.5, 3.5))
	else:
		_play("idle", 0.3, 1.0)


func set_flash(on: bool) -> void:
	for mi in _meshes:
		mi.material_overlay = _flash_mat if on else null


func die() -> float:
	_dying = true
	set_flash(false)
	var tw := create_tween()
	if _core:
		_core.emission_energy_multiplier = maxf(_core.emission_energy_multiplier, 0.01)
		tw.tween_property(_core, "emission_energy_multiplier", 0.0, CORE_FADE)
		tw.parallel().tween_property(_core, "albedo_color", Color(0.06, 0.05, 0.1), CORE_FADE)
	tw.tween_callback(func():
		_state = "death"
		_ap.speed_scale = 1.0
		_ap.play("death", 0.05))
	var dur: float = _ap.get_animation("death").length if _ap.has_animation("death") else 0.0
	tw.tween_interval(dur + 0.5)
	tw.tween_property(self, "position:y", position.y - 0.8 * size, 0.6).set_ease(Tween.EASE_IN)
	return CORE_FADE + dur + 0.5 + 0.6
