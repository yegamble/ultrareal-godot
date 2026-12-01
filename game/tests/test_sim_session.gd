extends TestCase
## SimSession operations on the real core: autosave push (indicator),
## snapshots (historical worlds: take, list, restore in place), reset chunk,
## save-as (clone) that loads like any save. Both transports.


func _harness(transport: String, dir: String, persistence: int, extra: PackedStringArray = PackedStringArray()) -> SimWorldHarness:
	var why: String = SimHarness.unavailable(transport)
	if why != "" and skip(why):
		return null
	var h := SimWorldHarness.new(self)
	h.ipc_extra_args = extra
	if not await h.start(transport, SimProto.MODE_CREATE, dir, SimHarness.config_json("suburb", "7", persistence)):
		return null
	check(await h.settle(90000), "streamed")
	return h


func _dig(h: SimWorldHarness, p: Vector3, delta: float) -> float:
	var h0: float = h.world.terrain.height_at(p.x, p.z)
	SimInteraction.new(h.world).terrain_edit(Vector3(p.x, h0, p.z), 3.0, delta)
	await SimHarness.wait_until(self, func() -> bool: return absf(h.world.terrain.height_at(p.x, p.z) - h0) > absf(delta) * 0.5, 30000)
	return h.world.terrain.height_at(p.x, p.z)


func test_ipc_autosave_push_drives_indicator() -> void:
	await _autosave("ipc")


func test_native_autosave_push_drives_indicator() -> void:
	await _autosave("native")


## IPC shortens the interval with `--autosave 1s`. The in-process core has no
## such option (ur_init takes none), so the native run keeps the default
## interval (2 min of Tick time; the autosave clock is the sum of Tick dt)
## and advances it with Tick frames of 1 s each.
func _autosave(transport: String) -> void:
	var dir: String = SimHarness.temp_dir("autosave_" + transport)
	var h: SimWorldHarness = await _harness(transport, dir, 2, PackedStringArray(["--autosave", "1s"]))
	if h == null:
		SimHarness.remove_dir(dir)
		return
	var p := Node3D.new()
	h.world.add_child(p)
	var session := SimSession.new(h.client, h.world, p, "autosave", 2)
	var texts: Array = []
	session.status_changed.connect(func(t: String) -> void: texts.append(t))
	await _dig(h, h.local_spawn() + Vector3(15, 0, 15), -0.8)   # an unsaved change
	if transport == "native":
		for i: int in 125:
			h.client.send_frame(SimProto.encode_tick(0, 1.0))
	var got: bool = await SimHarness.wait_until(self, func() -> bool: return session.autosaves > 0, 15000)
	check(got, "SaveResult push (req 0) after the autosave interval")
	check(texts.any(func(t: String) -> bool: return t.begins_with("Autosaved")), "indicator text: %s" % str(texts))
	await h.stop()
	SimHarness.remove_dir(dir)


func test_ipc_snapshots_reset_and_save_as() -> void:
	await _snapshots_reset_save_as("ipc")


func test_native_snapshots_reset_and_save_as() -> void:
	await _snapshots_reset_save_as("native")


func _snapshots_reset_save_as(transport: String) -> void:
	var dir: String = SimHarness.temp_dir("snap_" + transport)
	var h: SimWorldHarness = await _harness(transport, dir, 3)
	if h == null:
		SimHarness.remove_dir(dir)
		return
	var w: SimWorld = h.world
	var p := Node3D.new()
	w.add_child(p)
	p.global_position = h.local_spawn()
	var session := SimSession.new(h.client, w, p, "snap", 3)
	check(session.supports("snapshots"), "historical world offers snapshots")
	var spot: Vector3 = h.local_spawn() + Vector3(18, 0, 12)
	var base: float = w.terrain.height_at(spot.x, spot.z)
	var dug1: float = await _dig(h, spot, -1.0)
	check_eq(session.take_snapshot("after-dig"), OK, "snapshot requested")
	await SimHarness.wait_until(self, func() -> bool: return session.saves > 0, 10000)
	check(bool(session.last_save.get("ok", false)), "snapshot saved: %s" % str(session.last_save))
	var names: PackedStringArray = await session.list_snapshots()
	check(names.has("after-dig"), "snapshot listed: %s" % str(names))
	var dug2: float = await _dig(h, spot, -1.0)
	check(dug2 < dug1 - 0.5, "dug further after the snapshot")
	session.restore_snapshot("after-dig")
	var restored: bool = await SimHarness.wait_until(self, func() -> bool:
		var hh: float = w.terrain.height_at(spot.x, spot.z)
		return not is_nan(hh) and absf(hh - dug1) < 0.02, 60000)
	check(restored, "restore re-streamed the snapshot state (%.2f, want %.2f)" % [w.terrain.height_at(spot.x, spot.z), dug1])
	# Reset chunk: generated ground comes back.
	p.global_position = spot
	session.reset_chunk()
	var reset: bool = await SimHarness.wait_until(self, func() -> bool: return absf(w.terrain.height_at(spot.x, spot.z) - base) < 0.02, 60000)
	check(reset, "reset chunk restores the generated terrain (%.2f, want %.2f)" % [w.terrain.height_at(spot.x, spot.z), base])
	# Save as: clone into a new directory that loads like any save.
	await _dig(h, spot, -0.7)
	var dug3: float = w.terrain.height_at(spot.x, spot.z)
	WorldSaves.root_override = SimHarness.scratch_root().path_join("test_world_saves")
	var copy_name: String = "copy_%d" % Time.get_ticks_usec()
	check_eq(session.save_world(copy_name), OK, "save-as requested")
	var texts: Array = []
	session.status_changed.connect(func(t: String) -> void: texts.append(t))
	var cloned: bool = await SimHarness.wait_until(self, func() -> bool: return texts.any(func(t: String) -> bool: return t.begins_with("Saved a copy") or t.contains("failed")), 15000)
	check(cloned and WorldSaves.exists(copy_name), "clone written: %s" % str(texts))
	var spot_w: PackedFloat64Array = w.local_to_world(spot)
	await h.stop()
	var h2 := SimWorldHarness.new(self)
	if await h2.start(transport, SimProto.MODE_LOAD, WorldSaves.dir_of(copy_name), ""):
		check(await h2.settle(90000), "clone streamed")
		var sp2: Vector3 = h2.world.world_to_local(spot_w[0], spot_w[1], spot_w[2])
		check_near(h2.world.terrain.height_at(sp2.x, sp2.z), dug3, 0.02, "clone holds the state at save-as time")
		await h2.stop()
	WorldSaves.delete(copy_name)
	WorldSaves.root_override = ""
	SimHarness.remove_dir(dir)
