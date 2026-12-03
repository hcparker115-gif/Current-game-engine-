## Tries its children in order until one succeeds, then succeeds. Fails if they
## all fail. "Do the first of these that works", in priority order.
@tool
class_name BTSelector
extends BTOrdered


func _init() -> void:
	stop_on = SUCCESS
