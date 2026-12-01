class_name GameSession
extends RefCounted
## Interface for world-level operations the UI triggers (save/load/reset).
## The sandbox implements it with local files; the sim client will implement
## it with Save (0x06), OpenWorld (0x02), Reset (0x09) frames.

## Progress / results of asynchronous operations (shown by the pause menu).
signal status_changed(text: String)

## Passed from menus to the game scene (static: survives scene changes).
static var pending_config: WorldConfig
static var pending_save: String = ""
static var pending_name: String = ""


func current_name() -> String:
	return ""


func save_world(_name: String) -> Error:
	return ERR_UNAVAILABLE


func load_world(_name: String) -> Error:
	return ERR_UNAVAILABLE


func reset_world() -> void:
	pass


## [{name, modified, config}] newest first.
func list_saves() -> Array[Dictionary]:
	return SaveStore.list_saves()


## Optional features the pause menu offers: "reset_chunk", "snapshots", "save_as".
func supports(_feature: String) -> bool:
	return false


func reset_chunk() -> void:
	pass


## Snapshot names (async in implementations that ask the core).
func list_snapshots() -> PackedStringArray:
	return PackedStringArray()


func take_snapshot(_name: String) -> Error:
	return ERR_UNAVAILABLE


func restore_snapshot(_name: String) -> Error:
	return ERR_UNAVAILABLE


## Ends the session cleanly before leaving the scene (the core commits).
func quit() -> void:
	pass
