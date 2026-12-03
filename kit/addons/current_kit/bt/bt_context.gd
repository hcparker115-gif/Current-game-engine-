## One agent's view of a behaviour tree: who it is, what it knows, the clock,
## its random numbers and every node's running state. [BTPlayer] makes one per
## agent; trees themselves hold no state, so many agents can share one tree.
class_name BTContext
extends RefCounted

## The object actions and conditions call methods on (usually the agent's node).
var agent: Object
## Shared memory for the tree: anything the agent knows or has decided.
var blackboard := {}
## Seconds in this tick, and seconds of tree time so far (the sum of every
## tick's delta, so a replay with the same ticks sees the same times).
var delta := 0.0
var time := 0.0
var tick_count := 0
## Seeded per agent: random choices in a tree are the same on every run with
## the same seed.
var rng := RandomNumberGenerator.new()

var _mem := {}      # node -> Dictionary, while the node runs
var _running := {}  # node -> true
var _trace := {}    # node -> tick * 4 + status + 1 (status -1 = aborted)
var _persist := {}  # node -> Dictionary, kept between runs


func _init(p_agent: Object = null, p_seed: int = 0) -> void:
	agent = p_agent
	rng.seed = p_seed


## Tree time at the start of this tick. A node that starts now counts this
## tick's [member delta] as already spent, so a 0.3 s wait at 0.1 s ticks
## takes exactly 3 ticks.
func start_time() -> float:
	return time - delta


## Whether tree time has reached [param t], allowing for rounding in the sum of deltas.
func reached(t: float) -> bool:
	return time + 1e-9 >= t


## Per-agent scratch memory for [param node] while it runs; cleared when it finishes.
func mem(node: BTNode) -> Dictionary:
	var m: Variant = _mem.get(node)
	if m == null:
		m = {}
		_mem[node] = m
	return m


## Per-agent memory for [param node] that outlives a run (a cooldown's timer).
func persistent(node: BTNode) -> Dictionary:
	var m: Variant = _persist.get(node)
	if m == null:
		m = {}
		_persist[node] = m
	return m


## The status [param node] returned the last time it ran (-1 if it was aborted
## or never ran) and the tick it happened on.
func last_status(node: BTNode) -> int:
	return (_trace[node] & 3) - 1 if _trace.has(node) else -1


func last_tick(node: BTNode) -> int:
	return _trace[node] >> 2 if _trace.has(node) else -1


func _record(node: BTNode, status: int) -> void:
	_trace[node] = (tick_count << 2) | (status + 1)


## Forgets all running state, memory and history. The blackboard is kept.
func clear() -> void:
	_mem.clear()
	_running.clear()
	_trace.clear()
	_persist.clear()
