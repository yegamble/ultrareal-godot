class_name DestructionTool
extends PlayerTool
## Raycasts and reports the hit collider + impulse. What breaks, and how, is
## decided elsewhere (the core's structural solver via ComponentDestroyed /
## ComponentDamaged, or the sandbox's local stand-in).

signal destruction_requested(hit: Dictionary, impulse: Vector3)

var reach: float = 200.0
var impulse_ns: float = 4000.0  # N*s, roughly a heavy hammer blow scaled up


func _init() -> void:
	tool_name = "Destroy"
	description = "LMB strike (RMB: heavy)"


func primary(pressed: bool) -> void:
	if pressed:
		_strike(1.0)


func secondary(pressed: bool) -> void:
	if pressed:
		_strike(5.0)


func _strike(mult: float) -> void:
	var hit: Dictionary = ray(reach)
	if hit.is_empty():
		return
	var impulse: Vector3 = belt.view_forward() * impulse_ns * mult
	destruction_requested.emit(hit, impulse)
	used.emit(&"destruction_requested", {"hit": hit, "impulse": impulse})
	if world != null:
		world.destroy(hit, impulse)
