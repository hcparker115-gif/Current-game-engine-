@tool
extends EditorPlugin
## Test-only. run_e2e.sh enables it in the scratch project. When e2e.py creates
## res://changeset_probe.go it runs once and writes res://changeset_probe.txt. A developer's action cannot be
## made through the MCP tools, so this one test runs inside the editor.

const Changeset := preload("res://addons/current_ai/core/changeset.gd")
var lines: Array[String] = []


var _ran := false


func _process(_d: float) -> void:
	if not _ran and FileAccess.file_exists("res://changeset_probe.go"):
		_ran = true
		_run()


func _run() -> void:
	var ok := true
	EditorInterface.open_scene_from_path("res://main.tscn")
	await get_tree().process_frame
	var root := EditorInterface.get_edited_scene_root()
	var ur := get_undo_redo()
	var cs := Changeset.new(ur, "probe")
	cs.touch_scene(root)
	_act(ur, root, "AI: probe edit", Vector2(5, 0))
	_act(ur, root, "Move Node", Vector2(9, 0))       # the developer's own edit
	var r: Dictionary = cs.rollback()
	ok = _ok("refused with a developer edit interleaved",
		r.has("error") and not r.has("rolled_back") and "developer" in str(r.error), r) and ok
	ok = _ok("nothing undone by the refusal", root.position == Vector2(9, 0), root.position) and ok
	ur.get_history_undo_redo(ur.get_object_history_id(root)).undo()  # developer undoes their edit
	r = cs.rollback()
	ok = _ok("rollback after the developer's edit is gone", r.has("rolled_back") and not r.has("error"), r) and ok
	ok = _ok("AI edit undone", root.position == Vector2.ZERO, root.position) and ok
	lines.push_front("PASS" if ok else "FAIL")
	var f := FileAccess.open("res://changeset_probe.txt", FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")


func _act(ur: EditorUndoRedoManager, root: Node, name: String, to: Vector2) -> void:
	ur.create_action(name, UndoRedo.MERGE_DISABLE, root)
	ur.add_do_property(root, "position", to)
	ur.add_undo_property(root, "position", root.position)
	ur.commit_action()


func _ok(name: String, cond: bool, detail) -> bool:
	lines.append(("ok   " if cond else "FAIL ") + name + ("" if cond else "  " + str(detail)))
	return cond
