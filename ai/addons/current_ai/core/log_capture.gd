@tool
extends Logger
## Captures engine/editor errors and messages into a bounded ring buffer with
## monotonically increasing sequence numbers, so the AI can read "only what's new"
## instead of re-downloading the whole log every call.
## Logger callbacks may come from any thread, so everything is mutex-guarded.

const MAX_ENTRIES := 2000

var _mutex := Mutex.new()
var _entries: Array[Dictionary] = []
var _seq := 0
var _capturing_check := false
var _check_errors: Array[Dictionary] = []

const ERROR_TYPES := ["error", "warning", "script_error", "shader_error"]


func _log_error(function: String, file: String, line: int, code: String, rationale: String,
		_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
	var msg := rationale if rationale != "" else code
	var level: String = ERROR_TYPES[error_type] if error_type < ERROR_TYPES.size() else "error"
	add("editor", level, msg, file, line, function)


func _log_message(message: String, error: bool) -> void:
	add("editor", "stderr" if error else "info", message.strip_edges(false, true))


func add(source: String, level: String, message: String, file: String = "", line: int = -1, function: String = "") -> void:
	if message.is_empty():
		return
	_mutex.lock()
	_seq += 1
	message = _ANSI.sub(message, "", true)  # terminal colours in Godot's own log lines
	var e := {"seq": _seq, "time": Time.get_unix_time_from_system(), "source": source, "level": level, "message": message.left(4000)}
	if file != "":
		e["file"] = file
		e["line"] = line
	if function != "":
		e["function"] = function
	if _capturing_check and source == "editor":
		# Errors from a compile check belong to that check's result, not the project log.
		_check_errors.append(e)
		_seq -= 1
		_mutex.unlock()
		return
	_entries.append(e)
	if _entries.size() > MAX_ENTRIES:
		_entries = _entries.slice(_entries.size() - MAX_ENTRIES)
	_mutex.unlock()


func query(since: int, levels: Array, source: String, limit: int) -> Dictionary:
	_mutex.lock()
	var out: Array[Dictionary] = []
	var truncated := false
	for e in _entries:
		if e.seq <= since:
			continue
		if not levels.is_empty() and not levels.has(e.level):
			continue
		if source != "" and e.source != source:
			continue
		out.append(e)
	if out.size() > limit:
		out = out.slice(out.size() - limit)
		truncated = true
	var cursor := _seq
	_mutex.unlock()
	return {"entries": out, "cursor": cursor, "truncated_older": truncated}


func cursor() -> int:
	_mutex.lock()
	var c := _seq
	_mutex.unlock()
	return c


## Collect errors emitted while `callable` runs (used to capture GDScript parse errors).
func capture_during(callable: Callable) -> Array[Dictionary]:
	_mutex.lock()
	_capturing_check = true
	_check_errors.clear()
	_mutex.unlock()
	callable.call()
	_mutex.lock()
	_capturing_check = false
	var errs := _check_errors.duplicate()
	_check_errors.clear()
	_mutex.unlock()
	return errs


static var _ANSI := RegEx.create_from_string("\\x1b\\[[0-9;]*[A-Za-z]")
