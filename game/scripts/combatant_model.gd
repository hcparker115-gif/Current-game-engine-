extends Node3D

# Pivots are authored in metres in the GLBs, including the equipment in each hand.
const SLOTS := {
	"iron": ["brushed_steel", "weathered", Color("a8aaad")],
	"steel": ["brushed_steel", "clean", Color.WHITE],
	"cloth": ["woven_canvas", "weathered", Color("984f42")],
	"lining": ["woven_canvas", "weathered", Color("566376")],
	"oak": ["oak", "weathered", Color.WHITE],
	"bone": ["limestone", "weathered", Color("eedfc4")],
	"earth": ["dry_soil", "weathered", Color("c2b497")],
	"shadow": ["dry_soil", "weathered", Color("554e47")],
}

var weapon: Node3D
var shield_anchor: Node3D
var shield_rest: Vector3
var left_leg: Node3D
var right_leg: Node3D
var stride := 0.0

func assemble(role: String) -> void:
	var scene: PackedScene = load("res://content/combatants/%s.glb" % role)
	var model := scene.instantiate()
	add_child(model)
	# The portrait Warden carries its UV-mapped PBR textures inside its GLB.
	if role != "hero":
		for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			for surface in part.mesh.get_surface_count():
				var slot: String = part.mesh.surface_get_material(surface).resource_name
				var recipe: Array = SLOTS[slot]
				part.set_surface_override_material(surface, Art.plain_material(recipe[0], recipe[1], recipe[2]))
	weapon = model.find_child("Weapon", true, false)
	left_leg = model.find_child("LeftLeg", true, false)
	right_leg = model.find_child("RightLeg", true, false)
	if role == "hero":
		shield_anchor = model.find_child("Shield", true, false)
		shield_rest = shield_anchor.position

func step(speed: float, delta: float) -> void:
	stride = fmod(stride + delta * speed * 3.5, TAU)
	var angle := sin(stride) * clampf(speed * 0.12, 0.0, 0.46)
	left_leg.rotation.x = angle
	right_leg.rotation.x = -angle
