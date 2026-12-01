class_name PlaceTool
extends PlayerTool
## Places objects at the aimed surface (LMB); RMB cycles the kind. Spawning is
## delegated to the WorldInteraction (core: ObjectSpawned).

signal place_requested(kind: int, xform: Transform3D)

var reach: float = 12.0
var kind: int = 0
var yaw: float = 0.0


func _init() -> void:
	tool_name = "Place"
	description = "LMB place, RMB next kind, Alt+wheel rotate"


func kinds() -> PackedStringArray:
	return world.place_kind_names() if world != null else PackedStringArray()


func primary(pressed: bool) -> void:
	if not pressed:
		return
	var hit: Dictionary = ray(reach)
	if hit.is_empty():
		return
	var n: Vector3 = hit["normal"]
	var p: Vector3 = (hit["position"] as Vector3) + n * 0.6
	var xf := Transform3D(Basis(Vector3.UP, yaw), p)
	place_requested.emit(kind, xf)
	used.emit(&"place_requested", {"kind": kind, "transform": xf})
	if world != null:
		world.place_object(kind, xf)


func secondary(pressed: bool) -> void:
	if not pressed:
		return
	var n: int = maxi(kinds().size(), 1)
	kind = (kind + 1) % n
	used.emit(&"kind_changed", {"kind": kind})


func adjust(steps: int) -> void:
	yaw = fposmod(yaw + steps * PI / 8.0, TAU)


func status() -> String:
	var k: PackedStringArray = kinds()
	var label: String = k[kind] if kind < k.size() else str(kind)
	return "Place: %s  (RMB next)" % label
