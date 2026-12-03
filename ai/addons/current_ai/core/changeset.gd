@tool
extends RefCounted
## A changeset groups many tool calls into one change that can be rolled back
## together. Experimental (Phase II).
##
## While one is open, every tool that writes calls in BEFORE it writes:
##   touch(path)          checkpoints a file's bytes (or that it did not exist);
##   touch_scene(root)    records the edited scene's undo version at its first edit;
##   add_revert(...)      registers how to undo an in-memory change (project settings).
## Rollback is all-or-nothing. It first checks that every scene change since the
## checkpoint was made by the AI (it never undoes the developer's own edits), then
## undoes scenes in memory, runs the reverts, and restores every file byte for byte.
## Checkpoints live in memory: closing the editor ends the changeset.

const MAX_BYTES := 64 * 1024 * 1024

var id := ""
var label := ""
var started := ""
var files := {}     # res:// path -> {"existed": bool, "bytes": PackedByteArray, "new_dirs": [...]}
var order: Array[String] = []
var scenes := {}    # scene path -> {"history": int, "version": int}
var reverts: Array[Dictionary] = []   # {label, callable}
var calls := 0
var _bytes := 0
var _undo: EditorUndoRedoManager


func _init(undo: EditorUndoRedoManager, name: String) -> void:
	_undo = undo
	label = name
	id = "cs-%d" % Time.get_ticks_msec()
	started = Time.get_datetime_string_from_system()


## Checkpoint a file before it is first written. Returns "" or an error.
func touch(path: String) -> String:
	if files.has(path):
		return ""
	var entry := {"existed": FileAccess.file_exists(path), "bytes": PackedByteArray(), "new_dirs": []}
	# Folders the write will create (deepest first), so a rollback can remove them again.
	var d := path.get_base_dir()
	while d != "res://" and d != "" and not DirAccess.dir_exists_absolute(d):
		entry.new_dirs.append(d)
		d = d.get_base_dir()
	if entry.existed:
		entry.bytes = FileAccess.get_file_as_bytes(path)
		if _bytes + entry.bytes.size() > MAX_BYTES:
			return "the changeset already holds %d MB of checkpoints; commit or roll it back first" % (_bytes / 1048576)
		_bytes += entry.bytes.size()
	files[path] = entry
	order.append(path)
	return ""


## Record the edited scene's undo position before the AI first changes it.
func touch_scene(root: Node) -> void:
	if root == null or root.scene_file_path == "" or scenes.has(root.scene_file_path):
		return
	var h := _undo.get_object_history_id(root)
	scenes[root.scene_file_path] = {"history": h, "version": _undo.get_history_undo_redo(h).get_version()}


func add_revert(what: String, callable: Callable) -> void:
	reverts.append({"label": what, "callable": callable})


func summary() -> Dictionary:
	return {"id": id, "label": label, "started": started, "calls": calls,
		"files": order.map(func(p): return {"path": p, "new": not files[p].existed}),
		"scenes_edited": scenes.keys(), "settings_changes": reverts.map(func(r): return r.label)}


## Everything the rollback would have to undo in each scene, or an error if any of
## it was not the AI's.
func _scene_plan() -> Dictionary:
	var plan := {}
	for path in scenes:
		var s: Dictionary = scenes[path]
		var ur := _undo.get_history_undo_redo(s.history)
		if ur == null:
			return {"error": "the undo history of %s is gone (was the scene closed?)" % path}
		var steps := ur.get_version() - int(s.version)
		if steps < 0:
			return {"error": "%s was undone past the changeset's start; roll back by hand" % path}
		var names := []
		var idx := ur.get_current_action()
		for i in steps:
			var name := ur.get_action_name(idx - i)
			if not name.begins_with("AI: "):
				return {"error": "%s has a change made by the developer during the changeset ('%s'); nothing was rolled back" % [path, name]}
			names.append(name)
		plan[path] = {"ur": ur, "steps": steps, "actions": names}
	return plan


func rollback() -> Dictionary:
	var plan := _scene_plan()
	if plan.has("error"):
		return {"error": plan.error}
	var undone := []
	for path in plan:
		var p: Dictionary = plan[path]
		for i in p.steps:
			p.ur.undo()
		undone.append_array(p.actions)
	for i in range(reverts.size() - 1, -1, -1):
		reverts[i].callable.call()
	var restored := []
	var removed := []
	var failed := []
	for i in range(order.size() - 1, -1, -1):
		var path := order[i]
		var f: Dictionary = files[path]
		if f.existed:
			var fa := FileAccess.open(path, FileAccess.WRITE)
			if fa == null:
				failed.append(path)
				continue
			fa.store_buffer(f.bytes)
			fa.close()
			restored.append(path)
		elif FileAccess.file_exists(path):
			if DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) != OK:
				failed.append(path)
				continue
			removed.append(path)
			# The editor's sidecars for a file that did not exist before.
			for side in [path + ".uid", path + ".import"]:
				if FileAccess.file_exists(side) and not files.has(side):
					DirAccess.remove_absolute(ProjectSettings.globalize_path(side))
			for d in f.new_dirs:
				var ga := ProjectSettings.globalize_path(d)
				if DirAccess.dir_exists_absolute(ga) and DirAccess.get_files_at(ga).is_empty() and DirAccess.get_directories_at(ga).is_empty():
					DirAccess.remove_absolute(ga)
					removed.append(d + "/")
	var out := {"rolled_back": id, "undone": undone, "restored": restored, "removed": removed,
		"settings_reverted": reverts.map(func(r): return r.label)}
	if not failed.is_empty():
		out["error"] = "could not restore %s" % failed
	return out
