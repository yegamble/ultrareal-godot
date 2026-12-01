class_name SandboxSession
extends GameSession
## PRESENTATION TEST save/load/reset (local files via SaveStore). Saves the
## world config + presentation state (player, environment, terrain edits,
## prop poses). The core will own persistence next wave.

var world: SandboxWorld
var player: PlayerController
var config: WorldConfig
var save_name: String = "sandbox"


func _init(w: SandboxWorld, p: PlayerController, c: WorldConfig, n: String) -> void:
	world = w
	player = p
	config = c
	save_name = n


func current_name() -> String:
	return save_name


func capture_state() -> Dictionary:
	var props: Array = []
	for c: Node in world.props_root.get_children():
		if c is RigidBody3D and c.has_meta("kind_spec") and not c.is_queued_for_deletion():
			var b := c as RigidBody3D
			var spec: Array = b.get_meta("kind_spec")
			var size: Variant = spec[1]
			var q: Quaternion = b.global_basis.get_rotation_quaternion()
			var p: Vector3 = b.global_position
			props.append({"material": spec[0], "size": [size.x, size.y, size.z] if size is Vector3 else size,
				"pos": [p.x, p.y, p.z], "rot": [q.x, q.y, q.z, q.w]})
	var edits: Array = []
	for e: Array in world.heightfield.edits:
		var ep: Vector3 = e[0]
		edits.append([ep.x, ep.y, ep.z, e[1], e[2]])
	var s: EnvState = world.env_driver.get_state()
	var pp: Vector3 = player.global_position
	return {
		"format": 1,
		"player": {"pos": [pp.x, pp.y, pp.z], "yaw": player.yaw, "pitch": player.pitch, "mode": player.mode},
		"env": {"time_of_day_h": s.time_of_day_h, "day_of_year": s.day_of_year, "weather": world.env_driver.weather_target},
		"terrain_edits": edits,
		"props": props,
	}


func save_world(n: String) -> Error:
	if n.is_empty():
		n = save_name
	var err: Error = SaveStore.save(n, config.to_json(), capture_state())
	if err == OK:
		save_name = n
	return err


func load_world(n: String) -> Error:
	var d: Dictionary = SaveStore.load_save(n)
	if d.is_empty():
		return ERR_FILE_CORRUPT
	var cfg: WorldConfig = d["config"]
	if WorldConfig.u64_from_dec(str(cfg.data["seed"])) != WorldConfig.u64_from_dec(str(config.data["seed"])):
		# Different terrain seed: reopen the scene with that save.
		GameSession.pending_save = n
		GameSession.pending_config = null
		player.get_tree().paused = false
		player.get_tree().reload_current_scene()
		return OK
	apply_state(d["state"])
	save_name = n
	return OK


func apply_state(st: Dictionary) -> void:
	world.heightfield.edits.clear()
	for e: Array in st.get("terrain_edits", []):
		world.heightfield.add_edit(Vector3(e[0], e[1], e[2]), e[3], e[4])
	world.streamer.mark_dirty(world.terrain.loaded_keys())
	for c: Node in world.props_root.get_children():
		if c is RigidBody3D:
			c.queue_free()
	for pd: Dictionary in st.get("props", []):
		var size: Variant = pd["size"]
		var spec: Array = [pd["material"], Vector3(size[0], size[1], size[2]) if size is Array else float(size)]
		var b := SandboxProps.from_spec(spec)
		world.props_root.add_child(b)
		var r: Array = pd["rot"]
		var p: Array = pd["pos"]
		b.global_transform = Transform3D(Basis(Quaternion(r[0], r[1], r[2], r[3])), Vector3(p[0], p[1], p[2]))
	var env: Dictionary = st.get("env", {})
	if not env.is_empty():
		world.env_driver.env_control({"set_time_of_day_h": env["time_of_day_h"], "set_day_of_year": env["day_of_year"], "weather": env.get("weather", {})})
		world.env.snap_state(world.env_driver.get_state())
	var pl: Dictionary = st.get("player", {})
	if not pl.is_empty():
		var pp: Array = pl["pos"]
		player.teleport(Vector3(pp[0], pp[1], pp[2]), float(pl["yaw"]))
		player.pitch = float(pl.get("pitch", 0.0))


func reset_world() -> void:
	world.heightfield.edits.clear()
	world.streamer.mark_dirty(world.terrain.loaded_keys())
	world.spawn_default_props()
	player.teleport(world.spawn_position(), 0.0)
