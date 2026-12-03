## Waits for its child to finish, then returns [member result] whatever the
## child returned. For optional steps in a sequence.
@tool
class_name BTAlways
extends BTDecorator

@export_enum("SUCCESS", "FAILURE") var result := 0


func _tick(ctx: BTContext) -> int:
	var s := _tick_child(ctx)
	return s if s == RUNNING else result
