## Runs a behaviour tree for one agent. Add it as a child of the agent, give it
## a [member tree], and it ticks on its own at [member ticks_per_second].
##
## Ticks are fixed steps: frame time decides how many run, never how long one
## is, so with the same [member seed] and the same inputs the agent makes the
## same choices on every machine. One tree resource can be shared by every
## agent that uses it; each player keeps its own state in a [BTContext].
##
## [method describe] prints the tree with each node's last status, for
## debugging and for Current AI's live inspection
## ([code]game call[/code] on the player's path).
@icon("res://addons/current_kit/bt/bt_player.svg")
class_name BTPlayer
extends Node

## Emitted when the root finishes, with its status.
signal finished(status: int)

@export var tree: BTNode:
	set(v):
		if tree != null and ctx != null:
			tree.abort(ctx)
		tree = v
## The object actions call. Empty: the parent node.
@export var agent: NodePath = ^".."
## Fixed ticks per second of game time. 0 ticks once per frame with the frame's delta.
@export_range(0.0, 240.0, 0.1) var ticks_per_second := 10.0
## Tick in [method Node._physics_process] (on) or [method Node._process] (off).
@export var physics := true
## Seeds the agent's random numbers.
@export var seed := 0
@export var active := true
## When the root finishes, start it again on the next tick. Off: stop ([member active] becomes false).
@export var loop := true
## At most this many ticks per frame; time beyond it is dropped.
@export_range(1, 64) var max_ticks_per_frame := 4
## Entries copied into the blackboard when the player starts.
@export var blackboard := {}

var ctx: BTContext
var last_status := -1
var _acc := 0.0


func _ready() -> void:
	_start()


func _start() -> void:
	var who: Object = null
	if not agent.is_empty() and is_inside_tree():
		who = get_node_or_null(agent)
	ctx = BTContext.new(who, seed)
	ctx.blackboard = blackboard.duplicate(true)
	if tree != null:
		for e in tree.validate():
			push_error("BTPlayer %s: %s" % [get_path(), e])


func _physics_process(delta: float) -> void:
	if physics:
		advance(delta)


func _process(delta: float) -> void:
	if not physics:
		advance(delta)


## Adds [param delta] seconds of game time and runs the ticks that are due.
## Returns how many ran.
func advance(delta: float) -> int:
	if not active or tree == null:
		return 0
	if ctx == null:
		_start()
	if ticks_per_second <= 0.0:
		tick(delta)
		return 1
	var step := 1.0 / ticks_per_second
	_acc += maxf(delta, 0.0)
	var n := 0
	while _acc >= step and n < max_ticks_per_frame and active:
		_acc -= step
		tick(step)
		n += 1
	if _acc >= step:
		_acc = fmod(_acc, step)
	return n


## Runs one tick of [param delta] seconds now. Returns the root's status.
func tick(delta: float) -> int:
	if ctx == null:
		_start()
	if tree == null:
		return BTNode.FAILURE
	ctx.delta = delta
	ctx.time += delta
	ctx.tick_count += 1
	last_status = tree.tick(ctx)
	if last_status != BTNode.RUNNING:
		finished.emit(last_status)
		if not loop:
			active = false
	return last_status


## Aborts whatever is running and forgets all state. The blackboard is kept
## unless [param clear_blackboard].
func reset(clear_blackboard := false) -> void:
	if ctx == null:
		return
	if tree != null:
		tree.abort(ctx)
	ctx.clear()
	if clear_blackboard:
		ctx.blackboard = blackboard.duplicate(true)
	last_status = -1
	_acc = 0.0


## The tree, one node per line, with each node's last status and the tick it
## was set on. Running nodes are marked with *.
func describe() -> String:
	if tree == null:
		return "(no tree)"
	var lines := PackedStringArray()
	_describe(tree, 0, lines)
	return "\n".join(lines)


func _describe(n: BTNode, depth: int, lines: PackedStringArray) -> void:
	var s := ctx.last_status(n) if ctx != null else -1
	var status := "-" if s < 0 else BTNode.STATUS_NAMES[s]
	var mark := "*" if ctx != null and n.is_running(ctx) else " "
	var at := "" if ctx == null or ctx.last_tick(n) < 0 else " @%d" % ctx.last_tick(n)
	lines.append("%s%s %s  %s%s" % ["  ".repeat(depth), mark, n.name(), status, at])
	for c in n.get_child_nodes():
		if c != null:
			_describe(c, depth + 1, lines)
