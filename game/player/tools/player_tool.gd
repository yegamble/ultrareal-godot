class_name PlayerTool
extends RefCounted
## Base class for hotbar tools. A tool is driven by the ToolBelt:
## [method primary] / [method secondary] on press/release, [method physics_step]
## every physics tick, [method frame_step] every frame. Tools only raycast,
## emit signals and call the injected [WorldInteraction]; no world logic.

## Generic event mirror of every tool-specific signal (HUD, logging, tests).
signal used(event: StringName, data: Dictionary)

var tool_name: String = "tool"
var description: String = ""
var belt: ToolBelt
var world: WorldInteraction


func primary(_pressed: bool) -> void:
	pass


func secondary(_pressed: bool) -> void:
	pass


## Mouse wheel / bumpers with the modifier held.
func adjust(_steps: int) -> void:
	pass


func physics_step(_delta: float) -> void:
	pass


func frame_step(_delta: float) -> void:
	pass


func activated() -> void:
	pass


func deactivated() -> void:
	pass


## Short status line for the HUD.
func status() -> String:
	return description


func ray(max_dist: float, mask: int = 0xFFFFFFFF) -> Dictionary:
	return belt.ray_from_view(max_dist, mask)
