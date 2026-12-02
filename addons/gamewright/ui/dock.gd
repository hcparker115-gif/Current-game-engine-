@tool
extends VBoxContainer
## Gamewright dock: connection status, one-click client setup, and a live
## journal of every change the AI made (each also sits in Ctrl+Z history).

var plugin
var _status: Label
var _journal: ItemList


func setup(p) -> void:
	plugin = p
	add_theme_constant_override("separation", 6)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)

	var row := HBoxContainer.new()
	add_child(row)
	var copy := Button.new()
	copy.text = "Copy Claude Code setup"
	copy.tooltip_text = "Copies a `claude mcp add` command with this project's endpoint and token."
	copy.pressed.connect(func():
		DisplayServer.clipboard_set(plugin.claude_command())
		_flash("Copied. Paste it in a terminal in your project folder."))
	row.add_child(copy)
	var regen := Button.new()
	regen.text = "New token"
	regen.tooltip_text = "Invalidate the current token (disconnects existing clients)."
	regen.pressed.connect(func():
		plugin.regenerate_token()
		_flash("Token regenerated. Re-run the setup command in your AI client."))
	row.add_child(regen)

	var hdr := Label.new()
	hdr.text = "AI changes this session (undo with Ctrl+Z):"
	add_child(hdr)
	_journal = ItemList.new()
	_journal.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_journal.custom_minimum_size = Vector2(0, 200)
	add_child(_journal)
	plugin.ctx.journal.changed.connect(_refresh)
	_refresh()


func _refresh() -> void:
	if plugin.http and plugin.http.is_listening():
		_status.text = "Listening on %s (localhost only, token required)\nGame bridge: %s" % [
			plugin.endpoint(), "connected" if plugin.ctx.bridge.is_connected_to_game() else "idle"]
	else:
		_status.text = "Server not running — see the Output panel."
	_journal.clear()
	var entries: Array = plugin.ctx.journal.entries
	for i in range(entries.size() - 1, -1, -1):
		var e: Dictionary = entries[i]
		_journal.add_item("%s  %s: %s" % [e.time, e.tool, e.summary])


func _flash(msg: String) -> void:
	_status.text = msg
	get_tree().create_timer(4.0).timeout.connect(_refresh)
