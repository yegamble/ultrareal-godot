class_name GameSession
extends RefCounted
## Interface for world-level operations the UI triggers (save/load/reset).
## The sandbox implements it with local files; the sim client will implement
## it with Save (0x06), OpenWorld (0x02), Reset (0x09) frames.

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
