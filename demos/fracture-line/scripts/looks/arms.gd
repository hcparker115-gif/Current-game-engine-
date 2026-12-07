## The first-person arms (content/arms/sentinel_arms.glb): the Sentinel duty sleeve and fingerless
## glove, holding whatever is in hand. The model is a kit of rigid parts (palm, three segments per
## finger and thumb, forearm, upper arm), each pivoted at its own joint; every frame this places
## them from the weapon's grips and wraps each finger around the grip it holds, segment by segment,
## so the hands follow the gun through recoil, sway, reloads and the sword's swings.
## The left arm is the right one mirrored. Only the forged guns and the Riftward have grips; with
## the classic gun models the arms are hidden.
extends Node3D

const PATH := "res://content/arms/sentinel_arms.glb"
const FILL_LAYER := 1 << 10     # render layer 11: lit by the arms' fill light only
const FINGERS := ["index", "middle", "ring", "pinky"]

## The grips, in each forged model's own space (content/guns/<gun>.glb; the offset is included).
##   at:   the middle of the grip       axis: along the grip, toward where the index finger goes
##   back: which way the back of the hand faces (roughly)
##   r:    the grip's radius            wrap: how far round the fingers may curl (radians)
##   round: the grip is round, so the hand turns on it to whatever sits most naturally
const GRIPS := {
	"revolver": {"right": {"at": Vector3(0, -0.085, 0.034), "axis": Vector3(0, 0.117, -0.038), "back": Vector3(1, 0, 0.35), "r": 0.019}},
	"breacher": {"right": {"at": Vector3(0, -0.078, 0.0825), "axis": Vector3(0, 0.117, -0.03), "back": Vector3(1, 0, 0.35), "r": 0.019},
		"left": {"at": Vector3(0, -0.06, -0.23), "axis": Vector3(0, 0, -1), "back": Vector3(-0.5, -1, 0), "r": 0.035, "wrap": 2.2}},
	"storm": {"right": {"at": Vector3(0, -0.079, 0.0925), "axis": Vector3(0, 0.1175, -0.03), "back": Vector3(1, 0, 0.35), "r": 0.019},
		"left": {"at": Vector3(0, 0.015, -0.13), "axis": Vector3(0, 0, -1), "back": Vector3(-0.5, -1, 0), "r": 0.04, "wrap": 2.0}},
	"rifle": {"right": {"at": Vector3(0, -0.078, 0.0825), "axis": Vector3(0, 0.117, -0.03), "back": Vector3(1, 0, 0.35), "r": 0.019},
		"left": {"at": Vector3(0, -0.005, -0.26), "axis": Vector3(0, 0, -1), "back": Vector3(-0.5, -1, 0), "r": 0.028, "wrap": 2.4}},
	"lance": {"right": {"at": Vector3(0, -0.079, 0.1125), "axis": Vector3(0, 0.1175, -0.03), "back": Vector3(1, 0, 0.35), "r": 0.019},
		"left": {"at": Vector3(0, -0.05, -0.12), "axis": Vector3(0, 0, -1), "back": Vector3(-0.5, -1, 0), "r": 0.036, "wrap": 2.2}},
	"minigun": {"right": {"at": Vector3(0, -0.14, 0.1475), "axis": Vector3(0, 0.1, -0.015), "back": Vector3(1, 0, 0.35), "r": 0.019},
		"left": {"at": Vector3(0, -0.02, -0.1), "axis": Vector3(0, 0, -1), "back": Vector3(-0.45, -1, 0), "r": 0.092, "wrap": 1.1}},
	"riftward": {"right": {"at": Vector3(0, 0, 0.02), "axis": Vector3(0, 0, -1), "back": Vector3(1, 0, 0), "r": 0.019, "round": true}},
}

## Where the arms go back to, in camera space: the shoulders, and which way the elbows hang.
const SHOULDER := Vector3(0.2, -0.3, 0.08)
const ELBOW_DROP := Vector3(0.35, -0.9, 0.1)
const FORE_LEN := 0.27
const UPPER_LEN := 0.3
## A round grip (the sword's hilt) can be held at any turn; the hand takes the turn whose back faces
## nearest this way in camera space: out to the right and a little up, as a fist holds a stick.
const ROUND_BACK := Vector3(1.0, 0.35, 0.0)
const PALM_PHI := -0.35          # the back of the hand, turned this far back from the grip's side
const KNUCKLE_GAP := 0.016       # palm thickness at the knuckles, outside the grip
const THUMB_R := 0.0125

## Segment lengths and radii (as forged).
const SEGS := {
	"index": [0.044, 0.026, 0.021], "middle": [0.048, 0.029, 0.022], "ring": [0.045, 0.027, 0.021],
	"pinky": [0.036, 0.02, 0.018], "thumb": [0.04, 0.032, 0.027]}
const RADII := {"index": 0.0095, "middle": 0.0098, "ring": 0.0093, "pinky": 0.0082, "thumb": 0.0125}
## Knuckles and the thumb's base, in the palm's space (wrist at the origin, -Z to the fingers,
## +Y the back of the hand, +X toward the pinky).
const KNUCKLES := {"index": Vector3(-0.03, 0.0, -0.085), "middle": Vector3(-0.01, 0.002, -0.09),
	"ring": Vector3(0.01, 0.0, -0.086), "pinky": Vector3(0.029, -0.004, -0.078)}
const THUMB_BASE := Vector3(-0.032, -0.022, -0.03)

var sides := {}                  # "right" / "left" -> {part name: MeshInstance3D}


static func available() -> bool:
	return ResourceLoader.exists(PATH)


func _ready() -> void:
	process_priority = 100       # after the guns and the sword have moved this frame
	var src: Node = (load(PATH) as PackedScene).instantiate()
	for side in ["right", "left"]:
		var parts := {}
		for n in src.find_children("*", "MeshInstance3D", true, false):
			var mi := MeshInstance3D.new()
			mi.mesh = (n as MeshInstance3D).mesh if side == "right" else _mirrored((n as MeshInstance3D).mesh)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.layers = 1 | FILL_LAYER
			mi.visible = false
			add_child(mi)
			parts[str(n.name)] = mi
		sides[side] = parts
	src.free()
	# a soft fill from above the shoulder that lights only the arms, so the dark sleeve and glove
	# still read in the shade (the world's own lights still fall on them too)
	var fill := OmniLight3D.new()
	fill.light_cull_mask = FILL_LAYER
	fill.omni_range = 2.0
	fill.light_energy = 0.7
	fill.light_color = Color("b8c8ff")
	fill.position = Vector3(0.1, 0.5, 0.1)
	add_child(fill)


## The mesh reflected left to right (for the left arm), with its triangles turned back outward,
## so the left arm is drawn with ordinary (unmirrored) transforms and lights like the right.
static func _mirrored(src: Mesh) -> ArrayMesh:
	var out := ArrayMesh.new()
	for si in src.get_surface_count():
		var a := src.surface_get_arrays(si)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		for i in v.size():
			v[i].x = -v[i].x
		a[Mesh.ARRAY_VERTEX] = v
		if a[Mesh.ARRAY_NORMAL] != null:
			var nn: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
			for i in nn.size():
				nn[i].x = -nn[i].x
			a[Mesh.ARRAY_NORMAL] = nn
		if a[Mesh.ARRAY_TANGENT] != null:
			var t: PackedFloat32Array = a[Mesh.ARRAY_TANGENT]
			for i in range(0, t.size(), 4):
				t[i] = -t[i]
				t[i + 3] = -t[i + 3]
			a[Mesh.ARRAY_TANGENT] = t
		if a[Mesh.ARRAY_INDEX] != null:
			var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
			for i in range(0, idx.size(), 3):
				var k := idx[i + 1]
				idx[i + 1] = idx[i + 2]
				idx[i + 2] = k
			a[Mesh.ARRAY_INDEX] = idx
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		out.surface_set_material(out.get_surface_count() - 1, src.surface_get_material(si))
	return out


## The left arm's parts are mirrored meshes: a transform worked out for the mirrored (left-handed)
## frame is turned back into a proper rotation by reflecting it once more.
const FLIP := Transform3D(Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)), Vector3.ZERO)


func _place(side: String, part: String, t: Transform3D) -> void:
	(sides[side][part] as MeshInstance3D).transform = t * FLIP if side == "left" else t


## Hides both arms.
func clear() -> void:
	for side in sides:
		_show(side, false)


func _show(side: String, on: bool) -> void:
	for n in sides[side]:
		sides[side][n].visible = on


## Puts the hands on `holder`'s grips (a node in the weapon's model, with grips from GRIPS[id]).
## The left hand is shown only if the weapon has a grip for it.
func hold(id: String, holder: Node3D) -> void:
	var g: Dictionary = GRIPS.get(id, {})
	for side in ["right", "left"]:
		if g.has(side) and holder and holder.is_visible_in_tree():
			_show(side, true)
			_pose(side, g[side], holder)
		else:
			_show(side, false)


static func _dir(phi: float) -> Vector3:
	return Vector3(cos(phi), 0.0, -sin(phi))


## One hand on one grip. The fingers are solved in the grip's frame (X: the back of the hand,
## Y: along the grip toward the index, Z: X cross Y), where the right and left hands are the same;
## the left grip's frame is mirrored, which mirrors the hand.
func _pose(side: String, grip: Dictionary, holder: Node3D) -> void:
	var to_me := global_transform.affine_inverse() * holder.global_transform
	var sc := to_me.basis.get_scale().x
	var c: Vector3 = to_me * (grip.at as Vector3)
	var y := (to_me.basis * (grip.axis as Vector3)).normalized()
	var x := to_me.basis * (grip.back as Vector3)
	if grip.get("round", false):
		x = ROUND_BACK * Vector3(1.0 if side == "right" else -1.0, 1, 1)
		if absf(x.normalized().dot(y)) > 0.9:
			x = Vector3.UP
	x = (x - y * x.dot(y)).normalized()
	var z := x.cross(y) if side == "right" else y.cross(x)
	var frame := Transform3D(Basis(x, y, x.cross(y)), c)
	if side == "left":
		frame = Transform3D(Basis(x, y, z), c)
	var r: float = float(grip.r) * sc
	var wrap: float = float(grip.get("wrap", 3.2))
	var parts: Dictionary = sides[side]

	# the palm: its knuckle line runs along the grip, the back of the hand out to the side
	var yp := _dir(PALM_PHI)
	var xp := Vector3(0, -1, 0)
	var palm_b := Basis(xp, yp, xp.cross(yp))
	var mid_k: Vector3 = KNUCKLES.middle
	var palm := Transform3D(palm_b, Vector3.ZERO)
	palm.origin = yp * (r + KNUCKLE_GAP) - palm_b * Vector3(mid_k.x, 0.0, mid_k.z)
	_place(side, "palm", frame * palm)

	for f in FINGERS:
		var k: Vector3 = palm * (KNUCKLES[f] as Vector3)
		_chain(side, frame, f, k, k.y, r + float(RADII[f]), 1.0, PALM_PHI + wrap)
	# the thumb: from its base it curls the other way round, just above the index finger
	var tb: Vector3 = palm * THUMB_BASE
	var ty: float = (palm * (KNUCKLES.index as Vector3)).y + 0.006
	_chain(side, frame, "thumb", tb, ty, r + THUMB_R, -1.0, PALM_PHI - 2.6)

	# the arm: a two-bone chain from the shoulder to the wrist with fixed lengths; of the elbow
	# positions that fit, the one nearest where the forearm would naturally leave the wrist (along
	# the palm, sagging a little) keeps the wrist straightest
	var hand_t := frame * palm
	var wrist: Vector3 = hand_t.origin
	var flip := Vector3(1.0 if side == "right" else -1.0, 1, 1)
	var natural := (hand_t.basis.z.normalized() * 0.75 + ELBOW_DROP.normalized() * flip * 0.25).normalized()
	var sh := SHOULDER * flip
	var elbow := _elbow(sh, wrist, natural)
	var back_of_hand := hand_t.basis.y.normalized()
	_place(side, "forearm", _aimed(wrist, (elbow - wrist).normalized(), back_of_hand, side))
	var up_dir := (sh - elbow)
	if up_dir.length() > UPPER_LEN:          # out of reach: the shoulder comes forward with the arm
		up_dir = up_dir.normalized() * UPPER_LEN
	_place(side, "upperarm", _aimed(elbow, up_dir.normalized(), back_of_hand, side))


## The elbow for a shoulder and a wrist: on the circle where the upper arm and forearm both fit,
## at the point nearest wrist + natural * forearm. Out of reach, the arm points straight at the
## wrist (the shoulder follows it forward, off screen).
static func _elbow(sh: Vector3, wrist: Vector3, natural: Vector3) -> Vector3:
	var d := wrist - sh
	var L := d.length()
	var n := d / maxf(L, 1e-4)
	var a := UPPER_LEN
	var b := FORE_LEN
	if L >= a + b - 0.002:
		return wrist - n * b
	L = maxf(L, absf(a - b) + 0.01)
	var x := (a * a - b * b + L * L) / (2.0 * L)
	var h := sqrt(maxf(a * a - x * x, 0.0))
	var c := sh + n * x
	var want := wrist + natural * b - c
	var u := want - n * want.dot(n)
	if u.length() < 1e-4:
		u = Vector3.DOWN - n * n.y
	return c + u.normalized() * h


## A part at `at`, its +Z along `z`, its +Y as near `up` as it can be (mirrored for the left).
static func _aimed(at: Vector3, z: Vector3, up: Vector3, side: String) -> Transform3D:
	var yy := (up - z * up.dot(z)).normalized()
	var xx := yy.cross(z)
	if side == "left":
		xx = -xx
	return Transform3D(Basis(xx, yy, z), at)


## A finger's segments from `start` (grip frame), each ending on the circle of radius `radius`
## round the grip in the plane y = `y`, curling in the direction `sign` up to the angle `limit`.
func _chain(side: String, frame: Transform3D, f: String, start: Vector3, y: float, radius: float,
		sign: float, limit: float) -> void:
	var p := start
	var lens: Array = SEGS[f]
	for i in 3:
		var L: float = lens[i]
		var rho := Vector2(p.x, p.z).length()
		var phi := atan2(-p.z, p.x)
		var dy := p.y - y
		var q: Vector3
		if rho < 1e-4:
			q = p + _dir(phi) * L
		else:
			var cs := (rho * rho + radius * radius + dy * dy - L * L) / (2.0 * rho * radius)
			var d := acos(clampf(cs, -1.0, 1.0))
			var to := phi + sign * d
			to = minf(to, limit) if sign > 0.0 else maxf(to, limit)
			q = _dir(to) * radius + Vector3(0, y, 0)
		var dir := (q - p)
		if dir.length() < 1e-5:
			dir = Vector3(0, 0, -sign)
		dir = dir.normalized()
		var mid := p + dir * L * 0.5
		var out := Vector3(mid.x, 0.0, mid.z).normalized()
		var zz := -dir
		var yy := (out - zz * out.dot(zz)).normalized()
		var b := Basis(yy.cross(zz), yy, zz)
		_place(side, "%s_%d" % [f, i], frame * Transform3D(b, p))
		p = p + dir * L


var player                       # set by player.gd: the arms hold its sword or its gun


func _process(_dt: float) -> void:
	if player == null:
		return
	var sw = player.sword
	if sw != null and sw.visible:
		hold("riftward", sw.model)
		return
	var a = player.arsenal
	var id: String = a.current()
	if a.forged.has(id) and a.visible:
		hold(id, (a.forged[id] as Node3D).model)
	else:
		clear()
