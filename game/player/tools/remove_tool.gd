class_name RemoveTool
extends PlayerTool
## Removes the aimed object (core: ObjectRemoved / VegetationDestroyed).

signal remove_requested(collider: Object, rid: RID, shape: int)

var reach: float = 30.0


func _init() -> void:
	tool_name = "Remove"
	description = "LMB remove aimed object"


func primary(pressed: bool) -> void:
	if not pressed:
		return
	var hit: Dictionary = ray(reach)
	if hit.is_empty():
		return
	var col: Object = hit.get("collider")
	var rid: RID = hit.get("rid", RID())
	var shape: int = int(hit.get("shape", 0))
	remove_requested.emit(col, rid, shape)
	used.emit(&"remove_requested", {"collider": col, "rid": rid, "shape": shape})
	if world != null:
		world.remove_object(col, rid, shape)
