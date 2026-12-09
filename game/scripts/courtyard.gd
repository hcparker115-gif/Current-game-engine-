# The Ashen Court: an abandoned stone courtyard built in code from the approved AD-009 kit.
# 18 x 18 m inside, walled on a 2 m chain, with a doorway in the middle of each side (the gates the
# dead come through). With the proposed looks it is 20 x 20 m with the proposed 4 m wide gate
# (TC-GEO-000006) in the middle of each side instead, wide enough for the brutes to walk in. Crate stacks give cover. Wear and grime follow the style overlay's courtyard
# settings: long abandoned, walls 0.8, floor 1.0, crates 0.9, grime 0.45.
class_name Courtyard
extends Node3D

const GATE_PIECE := "proposed/kit/gate_4m"
static var half := 9.0            # courtyard half-size (m); walls chain every 2 m from -half to half
static var gate_radius := 0.35    # widest body the gates (and their navmesh) admit
static var wide_gates := false
const SEG := 2.0
const WEAR := {"kit/wall_2m": 0.8, "kit/doorway_2m": 0.8, "kit/floor_2m": 1.0, "kit/crate_0_6m": 0.9, GATE_PIECE: 0.8}
const GRIME := 0.45
const GATE_LAYER := 8             # physics layer 4: blocks the hero only (enemies walk the gates)

## Gate centres (world), facing into the courtyard: where waves enter.
var gates: Array[Transform3D] = []
## Positions just outside each gate, where enemies gather before entering.
var spawn_points: Array[Vector3] = []
var nav_region: NavigationRegion3D
var foliage: Foliage
var _plain_walls: Array = []      # [transform, width] of each plain wall piece (for the ivy)
var _crate_spots: Array = []
var _prop_spots: Array = []                # [position, radius] of the proposed furnishings, for the foliage
## Places inside the yard where the broad dead (too wide for the gates) claw up out of the ground.
var rise_points: Array[Vector3] = [Vector3(-4.5, 0, -1.5), Vector3(4.0, 0, 1.0), Vector3(0.5, 0, -6.0), Vector3(-1.0, 0, 6.0)]


func build() -> void:
	wide_gates = Settings.looks == "proposed" and Art.has_piece(GATE_PIECE)
	half = 10.0 if wide_gates else 9.0
	# doorway_2m's clear opening is 0.84 m: skeletons and ghouls. gate_4m's is 2.4 m: brutes too.
	gate_radius = 0.7 if wide_gates else 0.35
	nav_region = NavigationRegion3D.new()
	nav_region.name = "Navigation"
	add_child(nav_region)
	_lighting()
	_ground()
	_floor()
	_walls()
	_crates()
	if Settings.looks == "proposed":
		_furnishings()
	_bake_navigation()
	if Settings.looks == "proposed" and Foliage.available(Settings.foliage):
		# Proposed foliage pilot (TC-GEO-000007..11, TC-SHD-000002): added after the navmesh bake,
		# with no collision, so it changes nothing in play.
		foliage = Foliage.new()
		foliage.name = "Foliage"
		foliage.source = Settings.foliage
		add_child(foliage)
		foliage.plant(half, _crate_spots + _prop_spots, _plain_walls, Settings.tier == "Performance")


func _piece(piece: String, pos: Vector3, yaw_deg: float, parent: Node = null) -> Node3D:
	var n := Art.kit_piece(piece, WEAR[piece], GRIME)
	n.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), pos)
	(parent if parent else nav_region).add_child(n)
	return n


func _floor() -> void:
	var x := -half
	while x < half - 0.01:
		var z := -half
		while z < half - 0.01:
			_piece("kit/floor_2m", Vector3(x, 0, z), 0.0)
			z += SEG
		x += SEG


## One side of the wall: n segments of 2 m, the middle one a doorway (or, with wide gates, the middle
## two replaced by one 4 m gate). A piece spans local +X 0..w m with its front on +Z; each side is
## turned so its front faces in.
func _walls() -> void:
	var n := int(2 * half / SEG)
	var i := 0
	while i < n:
		var a := -half + i * SEG
		var piece := "kit/wall_2m"
		var w := SEG
		if wide_gates and i == n / 2 - 1:
			piece = GATE_PIECE
			w = 2 * SEG
		elif not wide_gates and i == n / 2:
			piece = "kit/doorway_2m"
		for node in [_piece(piece, Vector3(a, 0, -half), 0.0),       # north, front +Z
				_piece(piece, Vector3(a + w, 0, half), 180.0),         # south, front -Z
				_piece(piece, Vector3(half, 0, a), -90.0),             # east, front -X
				_piece(piece, Vector3(-half, 0, a + w), 90.0)]:        # west, front +X
			if piece == "kit/wall_2m":
				_plain_walls.append([node.transform, w])
		i += int(w / SEG)
	for d in [[Vector3(0, 0, -half), 0.0], [Vector3(0, 0, half), 180.0], [Vector3(half, 0, 0), -90.0], [Vector3(-half, 0, 0), 90.0]]:
		var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(d[1])), d[0])
		gates.append(xf)
		spawn_points.append(xf * Vector3(0, 0, -4.0))           # 4 m outside, behind the doorway
		_gate_barrier(xf)


## An invisible bar across a doorway that only the hero collides with: the dead come through it.
func _gate_barrier(xf: Transform3D) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = GATE_LAYER
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.6, 2.6, 0.4) if wide_gates else Vector3(1.2, 2.4, 0.4)
	shape.shape = box
	shape.position = Vector3(0, box.size.y / 2, 0)
	body.add_child(shape)
	body.transform = xf
	add_child(body)


func _crates() -> void:
	# [position, yaw] of single crates and stacks; kept clear of the gate lanes so the waves can enter
	var stacks := [
		[Vector3(-5.6, 0, -5.4), 8.0, 2], [Vector3(-4.9, 0, -5.9), -14.0, 1],
		[Vector3(5.3, 0, 5.6), 21.0, 2], [Vector3(6.0, 0, 4.9), -5.0, 1],
		[Vector3(-6.2, 0, 4.6), 35.0, 1], [Vector3(5.8, 0, -4.8), -30.0, 1],
		[Vector3(-2.6, 0, 2.9), 12.0, 1],
		# outside, by the gates and along the walls
		[Vector3(-10.4, 0, -6.0), 5.0, 2], [Vector3(10.6, 0, 6.5), -18.0, 1], [Vector3(4.5, 0, -10.6), 40.0, 1],
	]
	for s in stacks:
		_crate_spots.append(s[0])
		var base := _piece("kit/crate_0_6m", s[0], s[1])
		if s[2] > 1:
			_piece("kit/crate_0_6m", s[0] + Vector3(0.03, 0.6, -0.02), s[1] + 17.0)


## GPT's proposed courtyard furnishings (REQUEST-002; no TC- ID yet): a well, two cold braziers flanking the
## north gate and a wool standard. [file, position, yaw, collision radius, collision height]; each is a simple
## cylinder (the well's matches GPT's well.tscn) on layer 1, so the navmesh bakes around it like the crates.
## All are outside the 5 m combat floor and the gate lanes. The braziers and the standard stand against the
## north wall (under 0.1 m gap) and the well has 1.8 m or more all round: no gap a body can get wedged in.
const FURNISHINGS := [
	["well", Vector3(6.6, 0, -7.2), 30.0, 0.84, 0.816],
	["brazier", Vector3(-3.1, 0, -9.4), 0.0, 0.39, 0.9],
	["brazier", Vector3(3.1, 0, -9.4), 25.0, 0.39, 0.9],
	["banner", Vector3(-7.2, 0, -9.3), 0.0, 0.5, 2.45],
]


func _furnishings() -> void:
	for f in FURNISHINGS:
		var path := Art.PROPOSED + "furnishings/%s.glb" % f[0]
		if not ResourceLoader.exists(path):
			continue
		var body := StaticBody3D.new()
		body.name = "Furnishing_%s" % f[0]
		body.collision_layer = 1
		body.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(f[2])), f[1])
		body.add_child(load(path).instantiate())
		var shape := CylinderShape3D.new()
		shape.radius = f[3]
		shape.height = f[4]
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.position = Vector3(0, f[4] * 0.5, 0)
		body.add_child(cs)
		nav_region.add_child(body)
		_prop_spots.append([f[1], f[3]])


## Dry ground outside the walls (the approved dry soil, weathered), so the gates open onto something.
func _ground() -> void:
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(80, 80)
	mi.mesh = plane
	mi.material_override = Art.plain_material("dry_soil", "weathered")
	mi.position = Vector3(0, -0.01, 0)   # just under the floor tiles
	mi.name = "OuterGround"
	nav_region.add_child(mi)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	# A thick box rather than a world boundary: the navmesh baker parses boxes, so the dead can path
	# from outside the walls through the gates.
	var box := BoxShape3D.new()
	box.size = Vector3(44, 1.0, 44)
	shape.shape = box
	body.add_child(shape)
	# Collider top level with the floor: a 0.1 m step at the gates reads as a wall to the ghoul's
	# 0.32 m capsule (contact angle ~47 degrees, past the 45 degree floor limit).
	body.position = Vector3(0, -0.5, 0)
	nav_region.add_child(body)


func _lighting() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	# late afternoon: about 25 degrees up, from the south-west, so the walls cast long shadows into the yard
	sun.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(-25.0), deg_to_rad(-140.0), 0)), Vector3.ZERO)
	sun.light_temperature = 4800.0
	sun.light_energy = 2.2
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60.0
	add_child(sun)
	var env := Environment.new()
	var sky := Sky.new()
	var mat := ProceduralSkyMaterial.new()
	mat.sky_top_color = Color(0.36, 0.45, 0.58)
	mat.sky_horizon_color = Color(0.66, 0.66, 0.64)
	mat.ground_horizon_color = Color(0.5, 0.47, 0.42)
	mat.ground_bottom_color = Color(0.2, 0.18, 0.16)
	mat.sun_angle_max = 20.0
	sky.sky_material = mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _bake_navigation() -> void:
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	# The approved doorway's clear opening is 0.84 m (1.0 m less the oak frame), so the gates admit
	# bodies up to 0.35 m radius: skeletons and ghouls. Brutes are too broad and rise inside instead,
	# unless the proposed 4 m gates are in (2.4 m clear), when they walk in like the rest.
	# Recast rounds the radius up to whole cells, so 0.3 m on 0.1 m cells leaves a 0.24 m corridor
	# down the middle of the opening for the paths (the bodies themselves fit the 0.84 m gap).
	nm.agent_radius = 0.3
	nm.agent_height = 1.8
	nm.agent_max_climb = 0.2       # a whole number of cell heights
	nm.cell_size = 0.1
	nm.cell_height = 0.1
	nm.filter_baking_aabb = AABB(Vector3(-20, -1, -20), Vector3(40, 6, 40))
	nav_region.navigation_mesh = nm
	nav_region.bake_navigation_mesh(false)
