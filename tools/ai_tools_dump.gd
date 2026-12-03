# Prints every Current AI tool as `ai tool <name>(<param>: <type>[?], ...)`, one per line;
# tools marked "experimental" print as `ai experimental-tool ...`.
# Run by tools/api_surface.py on a scratch project holding addons/current_ai.
extends SceneTree

func _init() -> void:
	var lines := PackedStringArray()
	for f in DirAccess.get_files_at("res://addons/current_ai/tools"):
		if not f.ends_with(".gd"):
			continue
		var mod = load("res://addons/current_ai/tools/" + f).new(null)
		for t in mod.tools():
			var schema: Dictionary = t.inputSchema
			var req: Array = schema.get("required", [])
			var props: Dictionary = schema.get("properties", {})
			var keys := props.keys()
			keys.sort()
			var ps := PackedStringArray()
			for k in keys:
				var ty = props[k].get("type", "any")
				if ty is Array:
					ty = "|".join(PackedStringArray(ty))
				ps.append("%s: %s%s" % [k, ty, "" if req.has(k) else "?"])
			var kind := "experimental-tool" if t.get("experimental", false) else "tool"
			lines.append("ai %s %s(%s)" % [kind, t.name, ", ".join(ps)])
	print("\n".join(lines))
	print("AI DUMP OK")
	quit()
