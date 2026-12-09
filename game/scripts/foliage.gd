# Courtyard foliage (PROPOSED pilot, RESPONSE-002's planting schedule): grass in the open flagstone
# joints and thick along the wall bases, dock at the wall foot, moss along the shaded mortar, ivy on
# some wall faces, fallen oak leaves in the corners, and grass on the soil outside the walls. The
# central combat floor and the gate lanes stay clear and readable.
#
# Every species is one MultiMesh per variant on the proposed foliage shader (TC-SHD-000002), with no
# collision and outside the navmesh. Placement uses its own seeded generator, so it is the same every
# run and never touches the gameplay random numbers. Counts stay under the schedule's ceilings per
# 100 m2 for the tier (High, or Medium on the Performance tier).
class_name Foliage
extends Node3D

const ROOT := "res://content/proposed/"
const SHADER := ROOT + "shaders/foliage_wind/foliage_wind.gdshader"
const SEED := 20261209
## REQUEST-004 bake-off: GPT's independent entry, same species, its own meshes and its own scatter
const GPT_ROOT := ROOT + "foliage_gpt/"
const GPT_NAMES := {"grass_tuft": "grass", "dock_rosette": "dock", "moss_patch": "moss", "ivy_strip": "ivy", "leaf_litter": "litter"}
const CLEAR_RADIUS := 5.0        # the central combat floor: no plants within this of the centre
const GATE_LANE := 2.0           # half-width of each gate lane kept clear, out to 4 m inside the gate
## species -> [transmission, sway (0 still .. 1 gentle), ceiling per 100 m2 high, medium]
const SPECIES := {
	"grass_tuft": [0.24, 1.0, 150, 55],
	"dock_rosette": [0.18, 0.6, 36, 12],
	"moss_patch": [0.0, 0.0, 32, 12],
	"ivy_strip": [0.20, 0.5, 14, 6],
	"leaf_litter": [0.08, 0.0, 80, 32],
}

var _rng := RandomNumberGenerator.new()
var _half := 10.0
var _avoid: Array[Vector3] = []          # crates and other props on the floor
var _avoid_r: Array[float] = []          # their radii
var _xforms := {}                        # "species/variant" -> Array[Transform3D]
var _meshes := {}                        # "species/variant" -> Mesh
var _variants := {}                      # species -> count
var counts := {}                         # species -> instances placed (for tests and the report)
## "gpt" (the REQUEST-004 entry, the game's choice) or "claude" (the pilot, TC-GEO-000007..11).
## Both use the same shader.
var source := "gpt"


static func available(src := "gpt") -> bool:
	var probe := GPT_ROOT + "grass/grass.glb" if src == "gpt" else ROOT + "foliage/grass_tuft/grass_tuft.glb"
	return ResourceLoader.exists(probe) and ResourceLoader.exists(SHADER)


## Plants a courtyard of half-size `half` (walls on its edges); `avoid`: floor props to keep clear of,
## each a position (a crate, 0.55 m) or [position, radius];
## `walls`: [transform, width] of each plain wall piece (front +Z faces in) that ivy may climb.
func plant(half: float, avoid: Array, walls: Array, medium: bool) -> void:
	_rng.seed = SEED
	_half = half
	for p in avoid:
		_avoid.append(p[0] if p is Array else p)
		_avoid_r.append(float(p[1]) if p is Array else 0.55)
	for sp: String in SPECIES:
		_load(sp)
	if source == "gpt":
		_gpt_placement()
		_build()
		return
	var tier := 3 if medium else 2
	var inner_area := (2.0 * half) * (2.0 * half) / 100.0
	var cap := func(sp: String) -> int: return int(SPECIES[sp][tier] * inner_area)
	_joint_grass(cap.call("grass_tuft"))
	_wall_foot("dock_rosette", cap.call("dock_rosette"), 0.15, 0.45)
	_wall_foot("moss_patch", cap.call("moss_patch"), 0.1, 0.35)
	_corners("leaf_litter", cap.call("leaf_litter"))
	_ivy(walls, mini(cap.call("ivy_strip"), 8 if medium else 14))
	_outside_grass(160 if medium else 420)
	_build()


## GPT's own scatter (placement.json: asset, variant, Godot position, rotation_y in radians, scale), less
## anything that would stand inside a prop placed after GPT wrote it (the furnishings).
func _gpt_placement() -> void:
	var by_name := {}
	for sp: String in GPT_NAMES:
		by_name[GPT_NAMES[sp]] = sp
	var items: Array = JSON.parse_string(FileAccess.get_file_as_string(GPT_ROOT + "placement.json"))
	for it: Dictionary in items:
		var sp: String = by_name[it.asset]
		var p := Vector3(it.position[0], it.position[1], it.position[2])
		var blocked := false
		for i in _avoid.size():
			if _avoid_r[i] > 0.6 and Vector2(p.x - _avoid[i].x, p.z - _avoid[i].z).length() < _avoid_r[i] + 0.1:
				blocked = true
		if blocked:
			continue
		var key := "%s/%d" % [sp, int(it.variant)]
		if not _xforms.has(key):
			_xforms[key] = []
		_xforms[key].append(Transform3D(Basis(Vector3.UP, float(it.rotation_y)).scaled(Vector3.ONE * float(it.scale)), p))
		counts[sp] += 1


func _load(sp: String) -> void:
	var path := GPT_ROOT + "%s/%s.glb" % [GPT_NAMES[sp], GPT_NAMES[sp]] if source == "gpt" else ROOT + "foliage/%s/%s.glb" % [sp, sp]
	var scene: PackedScene = load(path)
	var root := scene.instantiate()
	var mat := ShaderMaterial.new()
	mat.shader = load(SHADER)
	mat.set_shader_parameter("transmission", SPECIES[sp][0])
	mat.set_shader_parameter("sway", SPECIES[sp][1])
	var n := 0
	var mis := root.find_children("*", "MeshInstance3D", true, false)
	mis.sort_custom(func(a, b): return String(a.name) < String(b.name))     # GPT: <sp>_v0.._v2 by name
	for mi in mis:
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			mesh.surface_set_material(s, mat)
		_meshes["%s/%d" % [sp, n]] = mesh
		n += 1
	_variants[sp] = n
	counts[sp] = 0
	root.free()


func _add(sp: String, pos: Vector3, yaw: float, scale: float = 1.0) -> void:
	var v := _rng.randi_range(0, _variants[sp] - 1)
	var key := "%s/%d" % [sp, v]
	if not _xforms.has(key):
		_xforms[key] = []
	_xforms[key].append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * scale), pos))
	counts[sp] += 1


func _clear(p: Vector3, margin: float) -> bool:
	if Vector2(p.x, p.z).length() < CLEAR_RADIUS:
		return false
	# gate lanes: the middle of each side, from the wall in to 4 m
	if absf(p.x) < GATE_LANE and absf(p.z) > _half - 4.0:
		return false
	if absf(p.z) < GATE_LANE and absf(p.x) > _half - 4.0:
		return false
	for i in _avoid.size():
		var q := _avoid[i]
		if Vector2(p.x - q.x, p.z - q.z).length() < _avoid_r[i] + margin:
			return false
	return true


## Grass where the flagstones meet (joints on the 1 m grid), sparse in the open, thick near walls.
func _joint_grass(n: int) -> void:
	var placed := 0
	var tries := 0
	while placed < n and tries < n * 30:
		tries += 1
		var along_x := _rng.randf() < 0.5
		var a := float(_rng.randi_range(int(-_half) + 1, int(_half) - 1))          # the joint line
		var b := _rng.randf_range(-_half + 0.2, _half - 0.2)                       # along it
		var p := Vector3(a, 0.0, b) if along_x else Vector3(b, 0.0, a)
		var to_wall := _half - maxf(absf(p.x), absf(p.z))
		# near walls almost always; in the open, a sparse scatter
		if to_wall > 1.6 and _rng.randf() > 0.12:
			continue
		if to_wall < 0.18 or not _clear(p, 0.0):
			continue
		p += (Vector3(0, 0, 1) if along_x else Vector3(1, 0, 0)) * 0.0      # stay on the joint
		_add("grass_tuft", p, _rng.randf() * TAU, _rng.randf_range(0.7, 1.15))
		placed += 1


## Along the foot of the walls, `lo`..`hi` m out from the wall face.
func _wall_foot(sp: String, n: int, lo: float, hi: float) -> void:
	var placed := 0
	var tries := 0
	var face := _half - 0.125
	while placed < n and tries < n * 30:
		tries += 1
		var side := _rng.randi_range(0, 3)
		var t := _rng.randf_range(-_half + 0.4, _half - 0.4)
		var d := face - _rng.randf_range(lo, hi)
		var p: Vector3 = [Vector3(t, 0, -d), Vector3(t, 0, d), Vector3(d, 0, t), Vector3(-d, 0, t)][side]
		if not _clear(p, 0.1):
			continue
		_add(sp, p, _rng.randf() * TAU, _rng.randf_range(0.8, 1.2))
		placed += 1


## Fallen leaves blown into the corners (and a few along the walls).
func _corners(sp: String, n: int) -> void:
	var placed := 0
	var tries := 0
	var face := _half - 0.125
	while placed < n and tries < n * 30:
		tries += 1
		var cx := -1.0 if _rng.randf() < 0.5 else 1.0
		var cz := -1.0 if _rng.randf() < 0.5 else 1.0
		var r := absf(_rng.randfn(0.0, 1.0)) * 1.1
		var a := _rng.randf() * PI * 0.5
		var p := Vector3(cx * (face - 0.2 - r * cos(a)), 0, cz * (face - 0.2 - r * sin(a)))
		if not _clear(p, 0.05):
			continue
		_add(sp, p, _rng.randf() * TAU, _rng.randf_range(0.8, 1.3))
		placed += 1


## Ivy up some of the plain wall pieces' inner faces.
func _ivy(walls: Array, n: int) -> void:
	var order := range(walls.size())
	for i in range(order.size() - 1, 0, -1):          # seeded shuffle
		var j := _rng.randi_range(0, i)
		var tmp = order[i]
		order[i] = order[j]
		order[j] = tmp
	for k in mini(n, order.size()):
		var w: Array = walls[order[k]]
		var xf: Transform3D = w[0]
		var x := _rng.randf_range(0.0, maxf(0.0, float(w[1]) - 1.6))
		var local := Transform3D(Basis.IDENTITY, Vector3(x, 0.0, 0.125 + 0.002))
		var key := "ivy_strip/%d" % _rng.randi_range(0, _variants["ivy_strip"] - 1)
		if not _xforms.has(key):
			_xforms[key] = []
		_xforms[key].append(xf * local)
		counts["ivy_strip"] += 1


## Grass on the dry soil outside the walls, thicker away from the gates' approaches.
func _outside_grass(n: int) -> void:
	var placed := 0
	var tries := 0
	while placed < n and tries < n * 20:
		tries += 1
		var p := Vector3(_rng.randf_range(-_half - 7.0, _half + 7.0), 0.0, _rng.randf_range(-_half - 7.0, _half + 7.0))
		var out := maxf(absf(p.x), absf(p.z)) - _half
		if out < 0.35:
			continue
		if (absf(p.x) < 2.2 or absf(p.z) < 2.2) and out < 6.0:          # the approaches to the gates
			continue
		var skip := true
		for i in _avoid.size():
			var q := _avoid[i]
			if Vector2(p.x - q.x, p.z - q.z).length() < _avoid_r[i] + 0.05:
				skip = false
		if not skip:
			continue
		_add("grass_tuft", p + Vector3(0, -0.01, 0), _rng.randf() * TAU, _rng.randf_range(0.8, 1.35))
		placed += 1


func _build() -> void:
	for key: String in _xforms:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _meshes[key]
		var xs: Array = _xforms[key]
		mm.instance_count = xs.size()
		for i in xs.size():
			mm.set_instance_transform(i, xs[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = key.replace("/", "_v")
		mmi.multimesh = mm
		# small plants cast little useful shadow; the ivy does, on the wall
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if key.begins_with("ivy") else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
