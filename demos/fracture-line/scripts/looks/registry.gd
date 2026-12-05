## Which look each enemy kind gets. Forged models are listed here; any kind without one, or every
## kind when the player picks "Classic" in Settings → Video, uses the built-in primitive look.
extends RefCounted

const ClassicLook := preload("res://scripts/looks/classic_look.gd")
const ModelLook := preload("res://scripts/looks/model_look.gd")

const MODELS := {
	"grunt": "res://content/creatures/echo_husk.glb",
	"broodling": "res://content/creatures/hive_mite.glb",
	"runner": "res://content/creatures/furlong_runner.glb",
	"spitter": "res://content/creatures/siltmaw_spitter.glb",
	"bulwark": "res://content/creatures/doorward_bulwark.glb",
}


static func make(kind: String, def: Dictionary, style: String) -> Node3D:
	var look: Node3D
	if style == "forged" and MODELS.has(kind) and ResourceLoader.exists(MODELS[kind]):
		look = ModelLook.new()
		look.path = MODELS[kind]
	else:
		look = ClassicLook.new()
	look.kind = kind
	look.size = float(def.size)
	look.build(kind, def)
	return look
