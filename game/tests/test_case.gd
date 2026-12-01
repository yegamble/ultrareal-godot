class_name TestCase
extends RefCounted
## Minimal test base: methods named test_* are run by tests/run_tests.gd.
## Tests may `await` (e.g. physics frames). Assertions record failures and the
## runner reports them; a test passes when it records none.

var tree: SceneTree
var failures: PackedStringArray = []
## Set by [method skip]: the test did not run its checks (reported as SKIP,
## never as PASS). ULTRAREAL_NO_SKIP=1 turns skips into failures (CI).
var skipped: String = ""
var _nodes: Array[Node] = []


func check(cond: bool, msg: String) -> bool:
	if not cond:
		failures.append(msg)
	return cond


## Marks the test as not executed (missing prerequisite). Returns true so a
## test can `if skip_unless(...): return`.
func skip(reason: String) -> bool:
	if OS.get_environment("ULTRAREAL_NO_SKIP") == "1":
		failures.append("required but unavailable: " + reason)
	else:
		skipped = reason
	return true


func check_eq(a: Variant, b: Variant, msg: String) -> bool:
	return check(a == b, "%s: expected %s, got %s" % [msg, str(b), str(a)])


func check_near(a: float, b: float, tol: float, msg: String) -> bool:
	return check(absf(a - b) <= tol, "%s: expected %.6f +- %.6f, got %.6f" % [msg, b, tol, a])


func check_vec_near(a: Vector3, b: Vector3, tol: float, msg: String) -> bool:
	return check(a.distance_to(b) <= tol, "%s: expected %s +- %.4f, got %s" % [msg, str(b), tol, str(a)])


## Adds a node to the tree for the duration of the test (freed afterwards).
func add(n: Node) -> Node:
	tree.root.add_child(n)
	_nodes.append(n)
	return n


func physics_frames(n: int) -> void:
	for i: int in n:
		await tree.physics_frame


func frames(n: int) -> void:
	for i: int in n:
		await tree.process_frame


func cleanup() -> void:
	for n: Node in _nodes:
		if is_instance_valid(n):
			n.queue_free()
	_nodes.clear()
