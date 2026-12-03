@tool
extends EditorDebuggerPlugin
## Editor side of the game bridge. The running game's GamewrightRuntime autoload
## talks to us over Godot's own debugger channel (no extra ports), so the AI can
## see game logs, inspect the live scene tree, inject input and take screenshots.

var logs  # log_capture.gd
var _session_id := -1
var _next_id := 1
var _waiting := {}  # request id -> result (null while pending)
var _ready_in_game := false


func _has_capture(capture: String) -> bool:
	return capture == "gamewright"


func _setup_session(session_id: int) -> void:
	var s := get_session(session_id)
	s.started.connect(func():
		_session_id = session_id
		_ready_in_game = false)
	s.stopped.connect(func():
		if _session_id == session_id:
			_ready_in_game = false
			for k in _waiting:
				if _waiting[k] == null:
					_waiting[k] = {"error": "the game stopped"})


func _capture(message: String, data: Array, session_id: int) -> bool:
	match message:
		"gamewright:hello":
			_session_id = session_id
			_ready_in_game = true
		"gamewright:log":
			for e in data:
				logs.add("game", e.get("level", "info"), e.get("message", ""), e.get("file", ""), e.get("line", -1), e.get("function", ""))
		"gamewright:reply":
			var id: int = data[0]
			if _waiting.has(id):
				_waiting[id] = data[1]
		_:
			return false
	return true


func is_connected_to_game() -> bool:
	if _session_id < 0 or not _ready_in_game:
		return false
	var s := get_session(_session_id)
	return s != null and s.is_active()


## Send a request to the game and await its reply (or a timeout).
func request(tree: SceneTree, action: String, args: Dictionary, timeout_ms: int = 5000) -> Dictionary:
	if not is_connected_to_game():
		return {"error": "no running game with the Gamewright runtime attached. Start it with `run`."}
	var id := _next_id
	_next_id += 1
	_waiting[id] = null
	get_session(_session_id).send_message("gamewright:request", [id, action, args])
	var start := Time.get_ticks_msec()
	while _waiting[id] == null and Time.get_ticks_msec() - start < timeout_ms:
		await tree.process_frame
	var r: Variant = _waiting[id]
	_waiting.erase(id)
	if r == null:
		return {"error": "game did not answer within %d ms (is it paused at a breakpoint?)" % timeout_ms}
	return r


## Wait for the runtime to say hello after launching.
func wait_for_game(tree: SceneTree, timeout_ms: int) -> bool:
	var start := Time.get_ticks_msec()
	while not is_connected_to_game() and Time.get_ticks_msec() - start < timeout_ms:
		await tree.process_frame
	return is_connected_to_game()
