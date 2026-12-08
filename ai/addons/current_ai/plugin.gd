@tool
extends EditorPlugin
## Current AI: safe, undoable AI control of the Godot editor over MCP.

const HttpServer := preload("res://addons/current_ai/server/http_server.gd")
const McpServer := preload("res://addons/current_ai/server/mcp_server.gd")
const LogCapture := preload("res://addons/current_ai/core/log_capture.gd")
const Journal := preload("res://addons/current_ai/core/journal.gd")
const Bridge := preload("res://addons/current_ai/runtime/debugger_bridge.gd")
const Dock := preload("res://addons/current_ai/ui/dock.gd")

const AUTOLOAD_NAME := "CurrentAIRuntime"
const AUTOLOAD_PATH := "res://addons/current_ai/runtime/runtime.gd"
const DEFAULT_PORT := 7820
const SETTING_PORT := "current_ai/server/port"

## Shared state handed to every tool module.
class Context:
	var plugin: EditorPlugin
	var undo: EditorUndoRedoManager
	var logs
	var journal
	var bridge
	var changeset  # core/changeset.gd while one is open, else null
	var version := "0.2.0"

	## Checkpoint `path` in the open changeset, if any, BEFORE writing it. "" or an error.
	func checkpoint(path: String) -> String:
		if changeset == null:
			return ""
		changeset.calls += 1
		return changeset.touch(path)

	## Record the edited scene's undo position in the open changeset before changing it.
	func checkpoint_scene(root: Node) -> void:
		if changeset != null:
			changeset.calls += 1
			changeset.touch_scene(root)

var ctx := Context.new()
var http: HttpServer
var mcp: McpServer
var dock: Control
var _tool_modules := []


func _enable_plugin() -> void:
	if not ProjectSettings.has_setting("autoload/" + AUTOLOAD_NAME):
		add_autoload_singleton(AUTOLOAD_NAME, AUTOLOAD_PATH)


func _disable_plugin() -> void:
	if ProjectSettings.has_setting("autoload/" + AUTOLOAD_NAME):
		remove_autoload_singleton(AUTOLOAD_NAME)


func _enter_tree() -> void:
	# A plugin listed in project.godot by hand (a copied project, CI) is never
	# "enabled", so _enable_plugin never registers the runtime: do it here too.
	if not ProjectSettings.has_setting("autoload/" + AUTOLOAD_NAME):
		add_autoload_singleton(AUTOLOAD_NAME, AUTOLOAD_PATH)
		print("Current AI: registered the %s autoload so `run` and `game` can reach the game" % AUTOLOAD_NAME)
	ctx.plugin = self
	ctx.undo = get_undo_redo()
	ctx.logs = LogCapture.new()
	OS.add_logger(ctx.logs)
	ctx.journal = Journal.new()
	ctx.bridge = Bridge.new()
	ctx.bridge.logs = ctx.logs
	add_debugger_plugin(ctx.bridge)

	mcp = McpServer.new()
	mcp.version = ctx.version
	for path in ["inspect_tools.gd", "edit_tools.gd", "script_tools.gd", "run_tools.gd", "playtest_tools.gd", "project_tools.gd", "spatial_tools.gd", "changeset_tools.gd", "check_tools.gd", "view_tools.gd"]:
		var mod = load("res://addons/current_ai/tools/" + path).new(ctx)
		_tool_modules.append(mod)
		for t in mod.tools():
			mcp.register(t)

	# Listen only once the editor has settled. At startup it finishes its first file scan and
	# then reopens the scenes it had open (or the main scene), replacing whatever an agent
	# created or opened in the meantime. Enabled later on, the scan is already done.
	var fs := EditorInterface.get_resource_filesystem()
	var root_dir := fs.get_filesystem()
	if root_dir != null and (root_dir.get_subdir_count() > 0 or root_dir.get_file_count() > 0) and not fs.is_scanning():
		_start_server()
	else:
		fs.sources_changed.connect(func(_exist): _settle_frames = SETTLE_FRAMES, CONNECT_ONE_SHOT)
		_settle_deadline = Time.get_ticks_msec() + SETTLE_TIMEOUT_MS

	dock = Dock.new()
	dock.name = "Current AI"
	dock.setup(self)
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, dock)


func _exit_tree() -> void:
	if dock:
		remove_control_from_docks(dock)
		dock.queue_free()
	if http:
		http.stop()
	if ctx.bridge:
		remove_debugger_plugin(ctx.bridge)
	if ctx.logs:
		OS.remove_logger(ctx.logs)
	_tool_modules.clear()


## Frames to wait after the first scan, for the deferred layout and scene restore to run.
const SETTLE_FRAMES := 5
## Start anyway after this long, so a scan that never reports cannot keep the server down.
const SETTLE_TIMEOUT_MS := 60000
var _settle_frames := -1
var _settle_deadline := 0


func _start_server() -> void:
	http = HttpServer.new()
	http.token = _load_or_create_token()
	var port := _setting(SETTING_PORT, DEFAULT_PORT)
	if http.start(port) != OK:
		push_error("Current AI: could not listen on 127.0.0.1:%d-%d" % [port, port + 9])
	else:
		print("Current AI: MCP server on http://127.0.0.1:%d/mcp (%d tools)" % [http.port, mcp.tool_order.size()])
		_write_connection_file()
	http.request_received.connect(func(req, respond): mcp.handle_http(req, respond))


func _process(_delta: float) -> void:
	if http:
		http.poll()
	elif _settle_frames > 0:
		_settle_frames -= 1
	elif _settle_frames == 0 or (_settle_deadline > 0 and Time.get_ticks_msec() > _settle_deadline):
		_settle_frames = -1
		_settle_deadline = 0
		_start_server()


func _setting(key: String, default: Variant) -> Variant:
	var es := EditorInterface.get_editor_settings()
	if not es.has_setting(key):
		es.set_setting(key, default)
		es.set_initial_value(key, default, false)
	return es.get_setting(key)


## The token lives in .godot/ (git-ignored by default), never in versioned files.
func _token_path() -> String:
	return EditorInterface.get_editor_paths().get_project_settings_dir().path_join("current_ai_token")


func _load_or_create_token() -> String:
	var p := _token_path()
	if FileAccess.file_exists(p):
		var t := FileAccess.get_file_as_string(p).strip_edges()
		if t.length() >= 32:
			return t
	return regenerate_token()


func regenerate_token() -> String:
	var t := Crypto.new().generate_random_bytes(32).hex_encode()
	var f := FileAccess.open(_token_path(), FileAccess.WRITE)
	if f:
		f.store_string(t)
		f.close()
	if http:
		http.token = t
		_write_connection_file()
	return t


func endpoint() -> String:
	return "http://127.0.0.1:%d/mcp" % (http.port if http else _setting(SETTING_PORT, DEFAULT_PORT))


func claude_command() -> String:
	return "claude mcp add --transport http the-current %s --header \"Authorization: Bearer %s\"" % [endpoint(), http.token if http else _load_or_create_token()]


func _write_connection_file() -> void:
	var p := EditorInterface.get_editor_paths().get_project_settings_dir().path_join("current_ai_connection.json")
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"url": endpoint(), "token": http.token, "pid": OS.get_process_id()}, "  "))
		f.close()
