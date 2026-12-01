class_name ThreadGuard
extends RefCounted
## Main-thread assertions for the code that runs next to WorkerThreadPool jobs
## (docs/reports/game-stability.md, item 1).
##
## Rule: worker jobs (chunk decode, terrain / building / map / shelter / people
## mesh builds, the sound bank) work on immutable snapshots and plain data
## only. They never touch a Node, the scene tree, a live object the main
## thread mutates, or a signal. Every API that is main-thread only and that a
## worker-adjacent path could reach calls [method main] first: off the main
## thread it records a violation (counted, readable by tests) and reports an
## error with the caller, instead of letting the engine corrupt state.
##
## Workers are started through [method task] so every job is a static
## function on plain data (the Callable never targets a Node) and is counted.

static var _mutex := Mutex.new()
static var _violations: PackedStringArray = []
static var _tasks: int = 0


static func is_main_thread() -> bool:
	return OS.get_thread_caller_id() == OS.get_main_thread_id()


## Asserts that the caller runs on the main thread. Returns false (and
## records the violation) when it does not; callers then return early.
static func main(where: String) -> bool:
	if OS.get_thread_caller_id() == OS.get_main_thread_id():
		return true
	_mutex.lock()
	if _violations.size() < 64:
		_violations.append("%s on thread %d" % [where, OS.get_thread_caller_id()])
	_mutex.unlock()
	push_error("ThreadGuard: %s called off the main thread (thread %d)" % [where, OS.get_thread_caller_id()])
	return false


## Starts a WorkerThreadPool job. [param job] must be a static function
## (bound to its script, not to a Node instance) or a lambda that captures
## only plain data. A job bound to a Node is reported as a violation (error +
## [method violations]) so tests catch it.
static func task(job: Callable, description: String) -> int:
	var target: Object = job.get_object()
	if target is Node:
		push_error("ThreadGuard: worker job '%s' targets the node %s; use a static function on plain data" % [description, (target as Node).name])
		_mutex.lock()
		_violations.append("job '%s' bound to a Node" % description)
		_mutex.unlock()
	_mutex.lock()
	_tasks += 1
	_mutex.unlock()
	return WorkerThreadPool.add_task(job, false, description)


static func violations() -> PackedStringArray:
	_mutex.lock()
	var v: PackedStringArray = _violations.duplicate()
	_mutex.unlock()
	return v


static func tasks_started() -> int:
	return _tasks


static func reset() -> void:
	_mutex.lock()
	_violations.clear()
	_tasks = 0
	_mutex.unlock()
