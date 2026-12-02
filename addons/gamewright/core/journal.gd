@tool
extends RefCounted
## Human-readable record of every change the AI made this session.
## Shown in the Gamewright dock so the developer always knows what happened.

signal changed

const MAX := 300
var entries: Array[Dictionary] = []


func record(tool_name: String, summary: String, details: Variant = null) -> void:
	var e := {"time": Time.get_time_string_from_system(), "tool": tool_name, "summary": summary}
	if details != null:
		e["details"] = details
	entries.append(e)
	if entries.size() > MAX:
		entries.pop_front()
	changed.emit()
