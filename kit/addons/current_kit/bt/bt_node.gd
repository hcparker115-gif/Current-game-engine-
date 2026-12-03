## Base of every behaviour-tree node. A tree is a [Resource]: build it in code
## (see [BT]) or in the inspector, save it as [code].tres[/code], and share one
## tree between any number of agents. Per-agent state never lives on a node;
## it lives in the agent's [BTContext], so nodes stay read-only while running.
##
## A tick returns [constant SUCCESS], [constant FAILURE] or [constant RUNNING]
## (not finished; tick again next time). When a parent stops ticking a running
## node (another branch took over, a time limit passed, the player was reset),
## the node is aborted: [method _exit] still runs, so a node can always clean up.
##
## To write a node, extend [BTAction] or [BTCondition] for game logic, or this
## class for new control flow, and override:
## [codeblock]
## func _enter(ctx: BTContext) -> void   # before the first tick of a run
## func _tick(ctx: BTContext) -> int     # every tick; return a status
## func _exit(ctx: BTContext) -> void    # after the run ends or is aborted
## [/codeblock]
@tool
class_name BTNode
extends Resource

const SUCCESS := 0
const FAILURE := 1
const RUNNING := 2
const STATUS_NAMES: PackedStringArray = ["SUCCESS", "FAILURE", "RUNNING"]

## Shown by [method BTPlayer.describe] and in error messages. Defaults to the class name.
@export var label := ""


## Runs one tick of this node for one agent. Parents call this; game code calls
## [method BTPlayer.tick] instead.
func tick(ctx: BTContext) -> int:
	# Most nodes finish in the tick they start, so the running set is only
	# written for nodes that are still running afterwards.
	var running: Dictionary = ctx._running
	var was_running := running.has(self)
	if not was_running:
		running[self] = true  # visible to children and to abort() during this tick
		_enter(ctx)
	var s := _tick(ctx)
	if s < SUCCESS or s > RUNNING:
		push_error("%s returned %s, not SUCCESS, FAILURE or RUNNING; treated as FAILURE" % [name(), s])
		s = FAILURE
	ctx._trace[self] = (ctx.tick_count << 2) | (s + 1)
	if s != RUNNING:
		running.erase(self)
		_exit(ctx)
		if not ctx._mem.is_empty():
			ctx._mem.erase(self)
	return s


## Stops a running node and its running children. Does nothing if it is not running.
func abort(ctx: BTContext) -> void:
	if not ctx._running.has(self):
		return
	for c in get_child_nodes():
		if c != null:
			c.abort(ctx)
	ctx._running.erase(self)
	_abort(ctx)
	_exit(ctx)
	ctx._mem.erase(self)
	ctx._record(self, -1)


func is_running(ctx: BTContext) -> bool:
	return ctx._running.has(self)


## This node's children, in order. Composites and decorators override it.
func get_child_nodes() -> Array[BTNode]:
	return []


## A display name: [member label], or the class name.
func name() -> String:
	if label != "":
		return label
	var s: Script = get_script()
	while s != null:
		if s.get_global_name() != &"":
			return String(s.get_global_name())
		s = s.get_base_script()
	return "BTNode"


## Problems that would make the tree misbehave: missing children, missing
## method names, a node used twice on one path (a cycle). Empty when fine.
func validate() -> PackedStringArray:
	var out := PackedStringArray()
	_validate_tree([], out)
	return out


func _validate_tree(path: Array, out: PackedStringArray) -> void:
	if path.has(self):
		out.append("%s: contains itself (a cycle)" % name())
		return
	for e in _check():
		out.append("%s: %s" % [name(), e])
	path.append(self)
	for c in get_child_nodes():
		if c == null:
			out.append("%s: has an empty child slot" % name())
		else:
			c._validate_tree(path, out)
	path.pop_back()


## Virtual. Override to report problems with this node's own settings.
func _check() -> PackedStringArray:
	return PackedStringArray()


## Virtual. Called when the node starts running (the first tick after it last finished).
func _enter(_ctx: BTContext) -> void:
	pass


## Virtual. Does this node's work for one tick; returns SUCCESS, FAILURE or RUNNING.
func _tick(_ctx: BTContext) -> int:
	return SUCCESS


## Virtual. Called when the node finishes with SUCCESS or FAILURE, or after [method _abort].
func _exit(_ctx: BTContext) -> void:
	pass


## Virtual. Called when the node is aborted, before [method _exit].
func _abort(_ctx: BTContext) -> void:
	pass
