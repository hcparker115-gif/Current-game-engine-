## Runs its children in order while they succeed. Fails as soon as one fails;
## succeeds when all have. "Do all of these, in order."
@tool
class_name BTSequence
extends BTOrdered


func _init() -> void:
	stop_on = FAILURE
