extends TestCase
## Door state persists (ReportEvents DoorState, BUILDINGS component flag 8):
## open a door, the core re-issues it open, save -> quit -> relaunch ->
## load, the door is still open (rendered and colliding swung out), then
## closing it persists too. Both transports.


func _open(transport: String, mode: int, dir: String) -> SimWorldHarness:
	var why: String = SimHarness.unavailable(transport)
	if why != "" and skip(why):
		return null
	var h := SimWorldHarness.new(self)
	if not await h.start(transport, mode, dir, SimHarness.config_json("suburb", "7", 2)):
		return null
	if not check(await h.settle(90000), "streamed: " + h.world.summary()):
		await h.stop()
		return null
	return h


func _save_and_quit(h: SimWorldHarness) -> void:
	await h.world.get_tree().physics_frame
	h.client.flush_events()
	var m: Dictionary = await h.client.wait_reply(h.client.save(SimProto.SAVE_MANUAL), 20000)
	check(bool(m.get("ok", false)), "Save ok: %s" % str(m.get("error", "no reply")))
	check(await h.client.shutdown_and_close(), "quit: Bye")
	h.world.queue_free()
	await tree.process_frame


func _door_of(b: SimBuilding) -> int:
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_DOOR and b.states[i] == 0 and b.material(i) != MaterialLibrary.Mat.METAL_SHEET:
			return i
	return -1


func _door_persists(transport: String) -> void:
	var dir: String = SimHarness.temp_dir("door_" + transport)
	var h: SimWorldHarness = await _open(transport, SimProto.MODE_CREATE, dir)
	if h == null:
		SimHarness.remove_dir(dir)
		return
	var b: SimBuilding = h.world.buildings.nearest_building(h.local_spawn())
	var d: int = _door_of(b) if b != null else -1
	if not check(d >= 0, "a door near the spawn"):
		await h.stop()
		SimHarness.remove_dir(dir)
		return
	var bid: int = b.id
	check(h.world.buildings.toggle_door(h.world.buildings.hit_for(bid, d)), "door toggled")
	check(h.world.buildings.stat_events_door == 1, "DoorState reported")
	# the core re-issues the chunk with flag 8 set
	var flagged: bool = await SimHarness.wait_until(self, func() -> bool:
		var nb: SimBuilding = h.world.buildings.get_building(bid)
		return nb != null and (nb.cflags(d) & SimBuilding.FLAG_DOOR_OPEN) != 0, 20000)
	check(flagged, "re-issued BUILDINGS carry the open flag")
	check(h.world.buildings.is_door_open(bid, d), "still open after the re-issue")
	await _save_and_quit(h)
	var h2: SimWorldHarness = await _open(transport, SimProto.MODE_LOAD, dir)
	if h2 == null:
		SimHarness.remove_dir(dir)
		return
	h2.world.buildings.flush()
	check(h2.world.buildings.is_door_open(bid, d), "door open after save/quit/load")
	var b2: SimBuilding = h2.world.buildings.get_building(bid)
	if check(b2 != null, "building reloaded"):
		var c: BuildingSystem.BChunk = h2.world.buildings._chunks[h2.world.buildings._bld_chunk[bid]]
		var bi: int = c.buildings.find(b2)
		var k: int = BuildingSystem.ckey(bi, d)
		check(c.shape_of.has(k), "open door collides")
		if c.shape_of.has(k):
			var xf: Transform3D = PhysicsServer3D.body_get_shape_transform(c.body, int(c.shape_of[k]))
			var closed: Transform3D = Transform3D(Basis(Vector3.UP, b2.yaw), Vector3(float(b2.ox - c.key.x * 64.0), float(b2.oy), float(b2.oz - c.key.y * 64.0))) * b2.local_frame(d)
			check(xf.origin.distance_to(closed.origin) > 0.3, "collision swung out of the doorway (%.2f m)" % xf.origin.distance_to(closed.origin))
		# close again: persists as closed
		check(h2.world.buildings.toggle_door(h2.world.buildings.hit_for(bid, d)), "door closed")
		var cleared: bool = await SimHarness.wait_until(self, func() -> bool:
			var nb: SimBuilding = h2.world.buildings.get_building(bid)
			return nb != null and (nb.cflags(d) & SimBuilding.FLAG_DOOR_OPEN) == 0, 20000)
		check(cleared, "closed state re-issued")
		check(not h2.world.buildings.is_door_open(bid, d), "closed")
	await h2.stop()
	SimHarness.remove_dir(dir)


func test_ipc_door_state_persists() -> void:
	await _door_persists("ipc")


func test_native_door_state_persists() -> void:
	await _door_persists("native")
