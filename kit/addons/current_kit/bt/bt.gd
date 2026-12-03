## Shorthand for building behaviour trees in code.
## [codeblock]
## var tree := BT.selector([
##     BT.sequence([BT.when(func(ctx): return ctx.agent.sees_enemy()), BT.action("attack")], true),
##     BT.sequence([BT.action("pick_waypoint"), BT.action("walk", [], true), BT.wait(2.0, 1.0)]),
## ])
## [/codeblock]
## The same tree can be made in the inspector from the node resources and
## saved as a [code].tres[/code] file; trees using [method run] or [method when]
## hold Callables and can't be saved.
class_name BT
extends RefCounted

const SUCCESS := BTNode.SUCCESS
const FAILURE := BTNode.FAILURE
const RUNNING := BTNode.RUNNING


static func sequence(children: Array, reactive := false, random_order := false) -> BTSequence:
	var n := BTSequence.new()
	n.children.assign(children)
	n.reactive = reactive
	n.random_order = random_order
	return n


static func selector(children: Array, reactive := false, random_order := false) -> BTSelector:
	var n := BTSelector.new()
	n.children.assign(children)
	n.reactive = reactive
	n.random_order = random_order
	return n


static func parallel(children: Array, success_count := 0, failure_count := 1) -> BTParallel:
	var n := BTParallel.new()
	n.children.assign(children)
	n.success_count = success_count
	n.failure_count = failure_count
	return n


static func action(method: StringName, args := [], pass_context := false, abort_method := &"") -> BTAction:
	var n := BTAction.new()
	n.method = method
	n.args = args
	n.pass_context = pass_context
	n.abort_method = abort_method
	return n


static func condition(method: StringName, args := [], pass_context := false) -> BTCondition:
	var n := BTCondition.new()
	n.method = method
	n.args = args
	n.pass_context = pass_context
	return n


## A leaf running [param fn] with the context each tick.
static func run(fn: Callable, label := "") -> BTCall:
	var n := BTCall.new()
	n.fn = fn
	n.label = label
	return n


## A condition from [param fn]: true succeeds, anything else fails.
static func when(fn: Callable, label := "") -> BTCall:
	var n := run(fn, label)
	n.condition = true
	return n


static func wait(seconds: float, random_extra := 0.0) -> BTWait:
	var n := BTWait.new()
	n.seconds = seconds
	n.random_extra = random_extra
	return n


static func check(key: StringName, op: String, value: Variant = null) -> BTCheck:
	var n := BTCheck.new()
	n.key = key
	n.op = op
	n.value = value
	return n


static func set_value(key: StringName, value: Variant) -> BTSet:
	var n := BTSet.new()
	n.key = key
	n.value = value
	return n


static func erase(key: StringName) -> BTSet:
	var n := BTSet.new()
	n.key = key
	n.erase = true
	return n


static func invert(child: BTNode) -> BTInverter:
	var n := BTInverter.new()
	n.child = child
	return n


static func always(child: BTNode, result := SUCCESS) -> BTAlways:
	var n := BTAlways.new()
	n.child = child
	n.result = result
	return n


static func repeat(child: BTNode, times := 0, ignore_failure := false) -> BTRepeat:
	var n := BTRepeat.new()
	n.child = child
	n.times = times
	n.ignore_failure = ignore_failure
	return n


static func cooldown(child: BTNode, seconds: float) -> BTCooldown:
	var n := BTCooldown.new()
	n.child = child
	n.seconds = seconds
	return n


static func time_limit(child: BTNode, seconds: float) -> BTTimeLimit:
	var n := BTTimeLimit.new()
	n.child = child
	n.seconds = seconds
	return n
