extends TestCase
## Presentation test world: streaming, local tool interface, save/load/reset.


func _world() -> SandboxWorld:
	var w := SandboxWorld.new()
	w.world_seed = 77
	add(w)
	w.streamer.load_radius = 160.0
	var cam := Camera3D.new()
	add(cam)
	cam.position = Vector3(0, 12, 24)
	cam.make_current()
	var t0: int = Time.get_ticks_msec()
	while not w.is_streaming_idle() and Time.get_ticks_msec() - t0 < 60000:
		await tree.process_frame
	return w


func test_streams_terrain_and_vegetation() -> void:
	var w: SandboxWorld = await _world()
	check(w.is_streaming_idle(), "streaming completes")
	check(w.terrain.loaded_keys().size() > 10, "terrain chunks loaded (%d)" % w.terrain.loaded_keys().size())
	check(w.vegetation.instance_count() > 0, "vegetation instances (%d)" % w.vegetation.instance_count())
	check(not is_nan(w.terrain.height_at(0.0, 24.0)), "height at spawn")
	check(w.props_root.get_child_count() > 50, "physics props spawned")


func test_terrain_edit_regenerates_chunk() -> void:
	var w: SandboxWorld = await _world()
	var h0: float = w.terrain.height_at(10.0, 40.0)
	var it := SandboxInteraction.new(w)
	it.terrain_edit(Vector3(10.0, h0, 40.0), 4.0, 2.0)
	var t0: int = Time.get_ticks_msec()
	while (w.terrain.height_at(10.0, 40.0) - h0) < 1.0 and Time.get_ticks_msec() - t0 < 20000:
		await tree.process_frame
	check_near(w.terrain.height_at(10.0, 40.0) - h0, 2.0, 0.05, "edit raised terrain by its delta at the centre")


func test_destroy_breaks_prop_and_place_remove() -> void:
	var w: SandboxWorld = await _world()
	var it := SandboxInteraction.new(w)
	var crate := SandboxProps.make_box("timber", Vector3(0.6, 0.6, 0.6))
	w.props_root.add_child(crate)
	crate.global_position = Vector3(30, w.terrain.height_at(30, 30) + 0.4, 30)
	await physics_frames(2)
	var before: int = w.props_root.get_child_count()
	it.destroy({"collider": crate, "position": crate.global_position, "rid": crate.get_rid(), "shape": 0}, Vector3(0, 0, -5000))
	await frames(2)
	check(not is_instance_valid(crate) or crate.is_queued_for_deletion(), "struck crate removed")
	check_eq(w.props_root.get_child_count(), before - 1 + 8, "replaced by 8 debris pieces")
	var n0: int = w.props_root.get_child_count()
	it.place_object(3, Transform3D(Basis.IDENTITY, Vector3(32, 20, 32)))
	check_eq(w.props_root.get_child_count(), n0 + 1, "placed an object")
	var placed: Node = w.props_root.get_child(w.props_root.get_child_count() - 1)
	it.remove_object(placed, RID(), 0)
	await frames(2)
	check(not is_instance_valid(placed), "removed it")


func test_save_load_reset_round_trip() -> void:
	SaveStore.root_override = SimHarness.scratch_root().path_join("test_saves_sandbox")
	var w: SandboxWorld = await _world()
	var player := PlayerController.new()
	add(player)
	# The player hangs in the air at 20 m: freeze its physics so the restored
	# position is not blurred by gravity when frames are slow (several physics
	# steps per frame on a loaded machine).
	player.set_physics_process(false)
	player.teleport(Vector3(5, 20, 5), 1.0)
	var cfg := WorldConfig.from_preset("forest", "77")
	var sess := SandboxSession.new(w, player, cfg, "rt")
	w.heightfield.add_edit(Vector3(1, 0, 1), 3.0, 1.5)
	var n_props: int = w.props_root.get_child_count()
	w.env_driver.env_control({"set_time_of_day_h": 18.25})
	check_eq(sess.save_world("rt"), OK, "save")
	# Change everything, then load.
	w.heightfield.edits.clear()
	player.teleport(Vector3(-50, 30, -50), 0.0)
	w.env_driver.env_control({"set_time_of_day_h": 3.0})
	check_eq(sess.load_world("rt"), OK, "load")
	await frames(2)
	check_eq(w.heightfield.edits.size(), 1, "terrain edit restored")
	check_vec_near(player.global_position, Vector3(5, 20, 5), 0.01, "player restored")
	check_near(w.env_driver.state.time_of_day_h, 18.25, 0.01, "time restored")
	await frames(2)
	check_eq(w.props_root.get_child_count(), n_props, "same number of props after load")
	sess.reset_world()
	await frames(2)
	check_eq(w.heightfield.edits.size(), 0, "reset clears edits")
	SaveStore.delete_save("rt")
	SaveStore.root_override = ""
