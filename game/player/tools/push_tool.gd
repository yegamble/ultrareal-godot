class_name PushTool
extends PlayerTool
## Applies an impulse at the aimed point of a rigid body (a hard shove / kick).

signal pushed(collider: Object, point: Vector3, impulse: Vector3)

var reach: float = 25.0
var impulse_ns: float = 250.0   # N*s


func _init() -> void:
	tool_name = "Push"
	description = "LMB push (RMB: strong)"


func primary(pressed: bool) -> void:
	if pressed:
		_push(1.0)


func secondary(pressed: bool) -> void:
	if pressed:
		_push(4.0)


func _push(mult: float) -> void:
	var hit: Dictionary = ray(reach)
	if hit.is_empty():
		return
	var dir: Vector3 = belt.view_forward()
	var impulse: Vector3 = dir * impulse_ns * mult
	var point: Vector3 = hit["position"]
	var body := hit.get("collider") as RigidBody3D
	if body != null:
		body.sleeping = false
		body.apply_impulse(impulse, point - body.global_position)
	pushed.emit(hit.get("collider"), point, impulse)
	used.emit(&"pushed", {"collider": hit.get("collider"), "point": point, "impulse": impulse})
