class_name SimSession
extends GameSession
## World operations on the real core (the core owns persistence):
##   Save (same name)      -> Save kind 0 (manual commit)
##   Save as another name  -> SnapshotOp clone into user://saves/<name> (keeps playing this one)
##   Load                  -> leave the scene (Shutdown, wait for Bye) and reopen with that world
##   Reset world / chunk   -> Reset (0x09); the core re-issues the chunks
##   Snapshots             -> SnapshotOp list / restore, Save kind 2 (historical worlds)
##   Quit                  -> Shutdown, wait for Bye (bounded), close the transport
## Results arrive asynchronously and are reported through status_changed.

signal reload_requested(world_name: String)

var client: SimClient
var world: SimWorld
var player: Node3D
var world_name: String = ""
var persistence: int = 0
var last_save: Dictionary = {}
var saves: int = 0
var autosaves: int = 0


func _init(c: SimClient, w: SimWorld, p: Node3D, n: String, persist: int) -> void:
	client = c
	world = w
	player = p
	world_name = n
	persistence = persist
	client.save_result.connect(_on_save_result)
	client.reset_result.connect(func(m: Dictionary) -> void:
		status_changed.emit("Reset done." if bool(m.get("ok", false)) else "Reset failed: %s" % m.get("error", "")))


func current_name() -> String:
	return world_name


func supports(feature: String) -> bool:
	match feature:
		"reset_chunk", "save_as":
			return true
		"snapshots":
			return persistence >= 3
	return false


func list_saves() -> Array[Dictionary]:
	return WorldSaves.list()


func save_world(n: String) -> Error:
	if not client.is_ready():
		return ERR_UNAVAILABLE
	if persistence == 0:
		status_changed.emit("This world was created without persistence; nothing is saved.")
		return ERR_UNAVAILABLE
	if n == "" or n == world_name:
		client.save(SimProto.SAVE_MANUAL)
		status_changed.emit("Saving...")
		return OK
	var dir: String = WorldSaves.dir_of(n)
	if WorldSaves.exists(n):
		status_changed.emit("A world named '%s' exists already." % n)
		return ERR_ALREADY_EXISTS
	_clone(n, dir)
	return OK


func _clone(n: String, dir: String) -> void:
	status_changed.emit("Saving a copy as '%s'..." % n)
	var m: Dictionary = await client.wait_reply(client.snapshot_op(SimProto.SNAP_CLONE, dir), 30000)
	if bool(m.get("ok", false)):
		WorldSaves.write_meta(n, JSON.stringify(world.config))
		status_changed.emit("Saved a copy as '%s'." % n)
	else:
		status_changed.emit("Save as failed: %s" % m.get("error", "no reply"))


func load_world(n: String) -> Error:
	if not WorldSaves.exists(n):
		return ERR_FILE_NOT_FOUND
	reload_requested.emit(n)
	return OK


func reset_world() -> void:
	client.reset_world()
	status_changed.emit("Resetting the world to its generated state...")


func reset_chunk() -> void:
	var k: Vector2i = world.chunk_of_local(player.global_position)
	client.reset_chunks(PackedInt32Array([k.x, k.y]))


func list_snapshots() -> PackedStringArray:
	var out := PackedStringArray()
	var m: Dictionary = await client.wait_reply(client.snapshot_op(SimProto.SNAP_LIST, ""), 10000)
	var d: Variant = JSON.parse_string(str(m.get("json", "")))
	if d is Dictionary:
		for s: Variant in (d as Dictionary).get("snapshots", []):
			if s is Dictionary:
				out.append(str((s as Dictionary).get("name", "")))
	if not bool(m.get("ok", false)):
		status_changed.emit("Snapshots: %s" % m.get("error", "no reply"))
	return out


func take_snapshot(n: String) -> Error:
	if persistence < 3:
		return ERR_UNAVAILABLE
	if n == "":
		n = Time.get_datetime_string_from_system().replace(":", "-")
	client.save(SimProto.SAVE_SNAPSHOT, n)
	status_changed.emit("Taking snapshot '%s'..." % n)
	return OK


func restore_snapshot(n: String) -> Error:
	_restore(n)
	return OK


func _restore(n: String) -> void:
	status_changed.emit("Restoring '%s'..." % n)
	world.drop_all()
	var m: Dictionary = await client.wait_reply(client.snapshot_op(SimProto.SNAP_RESTORE, n), 30000)
	status_changed.emit("Restored '%s'." % n if bool(m.get("ok", false)) else "Restore failed: %s" % m.get("error", "no reply"))
	var w: PackedFloat64Array = world.local_to_world(player.global_position)
	client.set_viewer(w[0], w[1], w[2], world.load_radius, world.detail_radius, true)


func _on_save_result(m: Dictionary) -> void:
	last_save = m
	var ok: bool = bool(m.get("ok", false))
	if int(m.get("req", 0)) == 0:
		autosaves += 1
	else:
		saves += 1
	if ok:
		status_changed.emit("%s (%s, %.1f ms)" % ["Autosaved" if int(m.get("req", 0)) == 0 else "Saved", String.humanize_size(int(m.get("bytes_written", 0))), float(m.get("ms", 0.0))])
	else:
		status_changed.emit("Save failed: %s" % m.get("error", ""))


## Shutdown -> Bye (the core commits first), then close.
func quit() -> void:
	if client != null and client.is_ready():
		status_changed.emit("Saving and stopping the core...")
		await client.shutdown_and_close(15000)
	elif client != null:
		client.close()
