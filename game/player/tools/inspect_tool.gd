class_name InspectTool
extends PlayerTool
## Shows what is under the crosshair (building component, person, prop,
## plant, terrain) via [method WorldInteraction.describe], refreshed a few
## times per second. LMB pins the current readout (look around while reading
## it), LMB again releases it.

var reach: float = 80.0
var interval_s: float = 0.1
## Last readout: {"title", "lines", ...} (InspectFormat); empty when nothing is aimed at.
var info: Dictionary = {}
var pinned: bool = false
var _accum: float = 0.0


func _init() -> void:
	tool_name = "Inspect"
	description = "aim to inspect   LMB pin/unpin"


func activated() -> void:
	_accum = interval_s
	pinned = false


func deactivated() -> void:
	info = {}
	pinned = false


func primary(pressed: bool) -> void:
	if not pressed:
		return
	pinned = not pinned and not info.is_empty()
	if not pinned:
		refresh()


func frame_step(delta: float) -> void:
	if pinned:
		return
	_accum += delta
	if _accum < interval_s:
		return
	_accum = 0.0
	refresh()


## Casts the view ray now and updates [member info].
func refresh() -> void:
	if belt == null or world == null:
		return
	var from: Vector3 = belt.view_origin()
	var to: Vector3 = from + belt.view_forward() * reach
	var hit: Dictionary = ray(reach)
	var d: Dictionary = world.describe(hit, from, to)
	var changed: bool = InspectFormat.text(d) != InspectFormat.text(info)
	info = d
	if changed:
		used.emit(&"inspect", d)


func readout() -> String:
	return InspectFormat.text(info)


func status() -> String:
	if info.is_empty():
		return "Inspect: nothing in reach   (aim at a building, person or object)"
	return "Inspect: %s%s" % [str(info.get("title", "")), "   [pinned, LMB release]" if pinned else "   LMB pin"]
