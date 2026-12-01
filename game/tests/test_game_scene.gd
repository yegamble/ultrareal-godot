extends TestCase
## The real game scene (scenes/game_world.tscn) end to end: create a
## persistent world as the main menu does, play (push a prop, damage a
## building, dig), save from the session, quit through Shutdown/Bye, start
## the scene again with the save as the load screen does, and find the state.


func _scene() -> GameWorldScene:
	var s: GameWorldScene = (load("res://scenes/game_world.tscn") as PackedScene).instantiate()
	add(s)
	return s


func _ready_or_fail(s: GameWorldScene) -> bool:
	var ok: bool = await SimHarness.wait_until(self, func() -> bool: return not s.loading, 120000)
	if not check(ok and s.error_text == "", "game scene ready: %s" % s.error_text):
		return false
	return true


func _use_transport(t: String) -> String:
	var st: Node = tree.root.get_node_or_null("Settings")
	var prev: String = str(st.values.get("sim_transport", "auto")) if st != null else "auto"
	if st != null:
		st.values["sim_transport"] = t
	return prev


func test_game_scene_flow_ipc() -> void:
	await _flow("ipc")


func test_game_scene_flow_native() -> void:
	await _flow("native")


func _flow(transport: String) -> void:
	var why: String = SimHarness.unavailable(transport)
	if why != "" and skip(why):
		return
	var prev_t: String = _use_transport(transport)
	await _flow_body(transport)
	_use_transport(prev_t)


func _flow_body(transport: String) -> void:
	WorldSaves.root_override = SimHarness.scratch_root().path_join("test_world_saves")
	var wname: String = "flow_%d" % Time.get_ticks_usec()
	var cfg := WorldConfig.from_preset("suburb", "7")
	cfg.data["persistence"] = 2
	GameSession.pending_config = cfg
	GameSession.pending_name = wname
	GameSession.pending_save = ""
	var s: GameWorldScene = _scene()
	if not await _ready_or_fail(s):
		WorldSaves.root_override = ""
		return
	var w: SimWorld = s.world
	check_eq(s.client.transport_name, transport, "transport")
	check(s.player.is_physics_processing(), "player simulated once ground exists")
	await physics_frames(60)
	var sp: Vector3 = w.world_to_local(w.spawn_world[0], w.spawn_world[1], w.spawn_world[2])
	check(s.player.global_position.distance_to(sp) < 2.0, "player spawned at WorldInfo spawn")
	# The game reports the player's body to the core (Obstacles) and the
	# diagnostics show the core's resident counters.
	check(s.obstacle_feed != null and s.obstacle_feed.stat_sent > 0 and s.obstacle_feed.last_count >= 1, "player reported as an obstacle")
	await SimHarness.wait_until(self, func() -> bool: return int(w.core_stats.get("npc_obstacles", -1)) == s.obstacle_feed.last_count, 3000)
	check_eq(int(w.core_stats.get("npc_obstacles", -1)), s.obstacle_feed.last_count, "core uses the game's obstacle set")
	check(s._diag_lines().contains("residents: obstacles %d " % s.obstacle_feed.last_count), "diagnostics show the resident counters as integers: " + s._diag_lines().get_slice("residents", 1).left(80))
	# Play: dig with the terrain interaction, damage a building, push a prop.
	var dig: Vector3 = sp + Vector3(0, 0, 0)
	var b: SimBuilding = w.buildings.nearest_building(sp)
	var wall: int = -1
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_WALL and not b.is_interior(i) and b.pos(i).y < 2.5:
			wall = i
			break
	check(wall >= 0 and w.buildings.destroy_component(b.id, wall, Vector3(0, 0, -100)), "wall piece destroyed")
	var bo_avoid: Vector3 = b.to_relative(Vector3.ZERO, w.origin.x, w.origin.y, w.origin.z)
	var prop: SimBody = w.props.find_pushable(sp, bo_avoid, 25.0)
	var prop_id: int = prop.entity_id if prop != null else 0
	if check(prop != null, "a prop to push"):
		prop.sleeping = false
		prop.apply_central_impulse(Vector3(0.7, 0.5, 0.3).normalized() * prop.mass * 3.0)
		await SimHarness.wait_until(self, func() -> bool: return prop.sleeping and w.props.stat_moved_reports > 0, 30000)
		await frames(30)   # re-issued chunks arrive; the body keeps its pose
	var dig_h0: float = w.terrain.height_at(dig.x + 12.0, dig.z + 12.0)
	s.interaction.terrain_edit(Vector3(dig.x + 12.0, dig_h0, dig.z + 12.0), 3.0, -1.0)
	await SimHarness.wait_until(self, func() -> bool: return w.terrain.height_at(dig.x + 12.0, dig.z + 12.0) < dig_h0 - 0.5, 15000)
	var dig_w: PackedFloat64Array = w.local_to_world(Vector3(dig.x + 12.0, 0, dig.z + 12.0))
	var dig_h1: float = w.terrain.height_at(dig.x + 12.0, dig.z + 12.0)
	# The dig may undercut the prop: let it come to rest again (and report)
	# before recording what the save must contain.
	await frames(60)
	if prop_id != 0 and w.props.get_prop(prop_id) != null:
		await SimHarness.wait_until(self, func() -> bool: return w.props.get_prop(prop_id).sleeping, 20000)
		await physics_frames(3)
	var prop_w: PackedFloat64Array = w.local_to_world(w.props.get_prop(prop_id).global_position) if prop_id != 0 and w.props.get_prop(prop_id) != null else PackedFloat64Array()
	var sent_hist: String = str(w.props._sent.get(prop_id, []))
	var rec_local: Vector3 = w.props.get_prop(prop_id).global_position if prop_id != 0 and w.props.get_prop(prop_id) != null else Vector3.ZERO
	var bid: int = b.id
	await SimHarness.wait_until(self, func() -> bool: return w.buildings.get_building(bid) != null and w.buildings.get_building(bid).states[wall] == 3, 5000)
	# Save from the pause menu's session, then quit (Shutdown -> Bye).
	var statuses: Array = []
	s.session.status_changed.connect(func(t: String) -> void: statuses.append(t))
	check_eq(s.session.save_world(""), OK, "save requested")
	var saved: bool = await SimHarness.wait_until(self, func() -> bool: return s.session.saves > 0, 15000)
	check(saved and bool(s.session.last_save.get("ok", false)), "SaveResult ok: %s" % str(s.session.last_save))
	check(statuses.any(func(t: String) -> bool: return t.begins_with("Saved")), "status shows the save")
	var client: SimClient = s.client
	var pid: int = (client.transport as SimIpcTransport).child_pid if client.transport is SimIpcTransport else -1
	await s._shutdown()
	check_eq(client.state, SimClient.State.CLOSED, "core closed after Bye")
	if pid > 0:
		check(not SimHarness.pid_alive(pid), "core process exited")
	s.queue_free()
	await frames(2)
	check(WorldSaves.list().any(func(d: Dictionary) -> bool: return d["name"] == wname), "world listed for loading")
	# Relaunch: the load screen sets pending_save.
	GameSession.pending_config = null
	GameSession.pending_save = wname
	var s2: GameWorldScene = _scene()
	if not await _ready_or_fail(s2):
		WorldSaves.delete(wname)
		WorldSaves.root_override = ""
		return
	var w2: SimWorld = s2.world
	await SimHarness.wait_until(self, func() -> bool: return w2.buildings.get_building(bid) != null and w2.buildings.pending_count() == 0, 20000)
	var b2: SimBuilding = w2.buildings.get_building(bid)
	check(b2 != null and b2.states[wall] == 3, "destroyed wall still destroyed after load")
	var dl: Vector3 = w2.world_to_local(dig_w[0], 0, dig_w[2])
	check_near(w2.terrain.height_at(dl.x, dl.z), dig_h1, 0.02, "dug terrain restored")
	if not prop_w.is_empty():
		var p2: SimBody = w2.props.get_prop(prop_id)
		if check(p2 != null, "moved prop present"):
			var pw2: PackedFloat64Array = w2.local_to_world(p2.global_position)
			var off: float = Vector3(pw2[0] - prop_w[0], pw2[1] - prop_w[1], pw2[2] - prop_w[2]).length()
			check(off < 0.03, "moved prop at its new pose (off %.3f m; saved %s now %s; sleeping %s; reports(local) %s; recorded local %s)" % [off, str(prop_w), str(pw2), str(p2.sleeping), sent_hist, str(rec_local)])
	check(s2.player.global_position.distance_to(w2.world_to_local(w2.start_position()[0], w2.start_position()[1], w2.start_position()[2])) < 3.0, "player back at the saved viewer position")
	await s2._shutdown()
	WorldSaves.delete(wname)
	WorldSaves.root_override = ""


## Regression: the pause menu's world operations complete while the tree is
## paused (Save stayed at "Saving..." until Resume because pausing stopped
## SimClient). Uses the pause menu's own handlers on the real scene.
func test_pause_menu_ops_while_paused_ipc() -> void:
	await _paused_ops("ipc")


func test_pause_menu_ops_while_paused_native() -> void:
	await _paused_ops("native")


func _paused_ops(transport: String) -> void:
	var why: String = SimHarness.unavailable(transport)
	if why != "" and skip(why):
		return
	var prev_t: String = _use_transport(transport)
	WorldSaves.root_override = SimHarness.scratch_root().path_join("test_world_saves")
	var wname: String = "pause_%d" % Time.get_ticks_usec()
	var copy_name: String = wname + "_copy"
	var cfg := WorldConfig.from_preset("small", "4")
	cfg.data["persistence"] = 3   # historical: snapshots offered
	GameSession.pending_config = cfg
	GameSession.pending_name = wname
	GameSession.pending_save = ""
	var s: GameWorldScene = _scene()
	var ready: bool = await _ready_or_fail(s)
	_use_transport(prev_t)
	if ready:
		await _paused_ops_body(s, copy_name)
	tree.paused = false
	WorldSaves.delete(wname)
	WorldSaves.delete(copy_name)
	WorldSaves.root_override = ""


func _paused_ops_body(s: GameWorldScene, copy_name: String) -> void:
	var pm: PauseMenu = s.ui.pause_menu
	var status: Label = pm._status
	s.ui.set_paused(true)
	check(tree.paused and pm.visible, "paused with the pause menu open")
	# Save (same name): "Saving..." then the SaveResult, still paused.
	var saves0: int = s.session.saves
	pm._on_save()
	check_eq(status.text, "Saving...", "save in progress")
	var saved: bool = await SimHarness.wait_until(self, func() -> bool: return status.text != "Saving...", 10000)
	check(saved and tree.paused, "SaveResult arrived while paused (status '%s')" % status.text)
	check(status.text.begins_with("Saved") and s.session.saves == saves0 + 1 and bool(s.session.last_save.get("ok", false)), "save ok: '%s' %s" % [status.text, str(s.session.last_save)])
	# Snapshot: take, then the list (a SnapshotOp reply) fills while paused.
	pm._snap_name.text = "paused-snap"
	var saves1: int = s.session.saves
	check_eq(s.session.take_snapshot(pm._snap_name.text.strip_edges()), OK, "snapshot requested (the Take button's call)")
	var snapped: bool = await SimHarness.wait_until(self, func() -> bool: return s.session.saves > saves1, 10000)
	check(snapped and tree.paused and bool(s.session.last_save.get("ok", false)), "snapshot SaveResult while paused: %s" % str(s.session.last_save))
	await pm._refresh_snapshots()
	var names: Array = []
	for i: int in pm._snap_list.item_count:
		names.append(pm._snap_list.get_item_text(i))
	check(tree.paused and names.has("paused-snap"), "snapshot list filled while paused: %s" % str(names))
	# Reset chunk: ResetResult reported while paused.
	var texts: Array = []
	s.session.status_changed.connect(func(t: String) -> void: texts.append(t))
	s.session.reset_chunk()
	var reset: bool = await SimHarness.wait_until(self, func() -> bool: return texts.has("Reset done."), 10000)
	check(reset and tree.paused, "ResetResult while paused: %s" % str(texts))
	# Save as another name (SnapshotOp clone) completes while paused.
	pm._name_edit.text = copy_name
	pm._on_save()
	var cloned: bool = await SimHarness.wait_until(self, func() -> bool: return status.text.begins_with("Saved a copy") or status.text.contains("failed"), 15000)
	check(cloned and tree.paused and status.text.begins_with("Saved a copy") and WorldSaves.exists(copy_name), "save-as while paused: '%s'" % status.text)
	# Quit while paused (window close): Shutdown -> Bye without a timeout.
	var client: SimClient = s.client
	var t0: int = Time.get_ticks_msec()
	await s._shutdown()
	check(tree.paused, "still paused during shutdown")
	check_eq(client.state, SimClient.State.CLOSED, "core closed after Bye")
	check(Time.get_ticks_msec() - t0 < 8000, "shutdown completed while paused, no Bye timeout (%d ms)" % (Time.get_ticks_msec() - t0))
	tree.paused = false
	s.queue_free()
	await frames(2)


## IPC only: the crash is a killed core child process; the in-process
## native core cannot crash without taking the game process with it.
func test_game_scene_reports_core_crash() -> void:
	var why: String = SimHarness.unavailable("ipc")
	if why != "" and skip(why):
		return
	var cfg := WorldConfig.from_preset("small", "2")
	cfg.data["persistence"] = 0
	GameSession.pending_config = cfg
	GameSession.pending_name = "crash"
	GameSession.pending_save = ""
	var prev_t: String = _use_transport("ipc")
	var s: GameWorldScene = _scene()
	var ready: bool = await _ready_or_fail(s)
	_use_transport(prev_t)
	if not ready:
		return
	(s.client.transport as SimIpcTransport).kill_child()
	var shown: bool = await SimHarness.wait_until(self, func() -> bool: return s.error_text != "", 3000)
	check(shown, "crash shown in the UI")
	check(s.error_text.contains("stopped unexpectedly"), "message: " + s.error_text.left(80))
	check(s._overlay.visible and s._overlay_button.visible, "error overlay with a way back to the menu")
