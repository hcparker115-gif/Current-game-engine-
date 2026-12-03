@tool
extends RefCounted
## `changeset`: group many tool calls into one change you can commit or roll back.
## Experimental (Phase II). The bookkeeping lives in core/changeset.gd.

const Changeset := preload("res://addons/current_ai/core/changeset.gd")

var ctx


func _init(context) -> void:
	ctx = context


func tools() -> Array[Dictionary]:
	return [{
		"name": "changeset",
		"experimental": true,
		"description": "(Experimental) Group several tool calls into one change you can undo as a whole. begin (with a `label`) starts one; from then on every scene edit, script write, scene save, scene creation, project setting and saved playtest is checkpointed before it happens. status lists what it holds. rollback restores every touched file byte for byte, undoes the AI's scene edits and project settings, and deletes files it created; it is all-or-nothing and refuses if the developer edited a touched scene meanwhile. commit keeps everything and closes the changeset. One changeset at a time; checkpoints are kept in memory, so closing the editor ends it.",
		"inputSchema": {"type": "object", "properties": {
			"action": {"type": "string", "enum": ["begin", "status", "commit", "rollback"]},
			"label": {"type": "string", "description": "begin: what this change is, e.g. 'Build the room kit'"},
		}, "required": ["action"], "additionalProperties": false},
		"handler": changeset,
	}]


func changeset(args: Dictionary) -> Dictionary:
	var cs = ctx.changeset
	match str(args.action):
		"begin":
			if cs != null:
				return {"error": "changeset '%s' is already open; commit or roll it back first" % cs.label}
			ctx.changeset = Changeset.new(ctx.undo, str(args.get("label", "changeset")).left(80))
			ctx.journal.record("changeset", "begin: " + ctx.changeset.label)
			return {"begun": ctx.changeset.id, "label": ctx.changeset.label,
				"note": "every write is now checkpointed until commit or rollback"}
		"status":
			if cs == null:
				return {"open": false}
			var s: Dictionary = cs.summary()
			s["open"] = true
			return s
		"commit":
			if cs == null:
				return {"error": "no changeset is open"}
			var s: Dictionary = cs.summary()
			ctx.changeset = null
			ctx.journal.record("changeset", "commit: %s (%d files, %d scenes)" % [s.label, s.files.size(), s.scenes_edited.size()], s)
			return {"committed": s}
		"rollback":
			if cs == null:
				return {"error": "no changeset is open"}
			var r: Dictionary = cs.rollback()
			if r.has("error") and not r.has("rolled_back"):
				return r  # refused before changing anything; the changeset stays open
			ctx.changeset = null
			_refresh(r)
			ctx.journal.record("changeset", "rollback: " + cs.label, r)
			return r
	return {"error": "unknown action '%s'" % args.action}


## Tell the editor what changed on disk: rescan, reload restored scripts, close
## scenes whose files no longer exist.
func _refresh(r: Dictionary) -> void:
	for p in r.restored:
		if p.ends_with(".gd") and ResourceLoader.has_cached(p):
			var s: Script = ResourceLoader.load(p, "", ResourceLoader.CACHE_MODE_REPLACE)
			if s:
				s.reload(true)
	var root := EditorInterface.get_edited_scene_root()
	for p in r.removed:
		if root and root.scene_file_path == p:
			EditorInterface.close_scene()
			root = EditorInterface.get_edited_scene_root()
	EditorInterface.get_resource_filesystem().scan()
