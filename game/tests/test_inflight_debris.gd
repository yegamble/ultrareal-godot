extends TestCase
## A save taken in the middle of a collapse reloads to a world that goes on
## from where it was (docs/reports/inflight-debris.md), on both transports:
## knock out the ground-floor walls of a house, 1.5 s (physics time) after the
## first debris body appears either
##   - "save": pause the game (as the pause menu does), Save, wait for the
##     SaveResult, then quit; or
##   - "quit": quit at once without pausing (Shutdown -> Bye; the core commits);
## then relaunch a new core on the save. PR #37 reproduced the bug exactly
## like this: 54-55 pieces had no pose and fell again from where they were
## built in 6 of 6 runs. Checks:
##   - the building's component states when its chunk is first applied after
##     the reload equal the client's states at the SaveResult / Bye;
##   - every piece in flight at the save is spawned at the pose it was
##     reported at (DebrisMoving), not at its built pose;
##   - no piece that had settled before the save falls again; pieces that
##     had not started to fall at the save (waiting for a spawn slot, or
##     detached by an update that arrived after the report) and pieces the
##     continued motion detaches fall from where they were built, as they
##     would have without the reload.

const SUBURB_SEED: String = "7"
const SAVE_AFTER_S: float = 1.5


func _cfg() -> String:
	return SimHarness.config_json("suburb", SUBURB_SEED, 2)


func test_ipc_save_mid_collapse_continues_after_reload() -> void:
	await _mid_collapse("ipc", "save")


func test_native_save_mid_collapse_continues_after_reload() -> void:
	await _mid_collapse("native", "save")


func test_ipc_quit_mid_collapse_continues_after_reload() -> void:
	await _mid_collapse("ipc", "quit")


func test_native_quit_mid_collapse_continues_after_reload() -> void:
	await _mid_collapse("native", "quit")


func _open(transport: String, mode: int, dir: String) -> SimWorldHarness:
	var why: String = SimHarness.unavailable(transport)
	if why != "" and skip(why):
		return null
	var h := SimWorldHarness.new(self)
	if not await h.start(transport, mode, dir, _cfg()):
		return null
	return h


## World pose [PackedFloat64Array position, Quaternion] of a local transform.
static func _world_pose(w: SimWorld, xf: Transform3D) -> Array:
	var o: Transform3D = xf.orthonormalized()
	return [w.local_to_world(o.origin), o.basis.get_rotation_quaternion()]


static func _dist(a: PackedFloat64Array, b: PackedFloat64Array) -> float:
	return Vector3(a[0] - b[0], a[1] - b[1], a[2] - b[2]).length()


## World position of component [param i] where it was built.
static func _built_pos(w: SimWorld, b: SimBuilding, i: int) -> PackedFloat64Array:
	var r: Vector3 = b.to_relative(b.pos(i), w.origin.x, w.origin.y, w.origin.z)
	return w.local_to_world(r)


func _mid_collapse(transport: String, how: String) -> void:
	var dir: String = SimHarness.temp_dir("inflight_%s_%s" % [how, transport])
	var h: SimWorldHarness = await _open(transport, SimProto.MODE_CREATE, dir)
	if h == null:
		SimHarness.remove_dir(dir)
		return
	if not check(await h.settle(90000), "streamed: " + h.world.summary()):
		await h.stop()
		SimHarness.remove_dir(dir)
		return
	var w: SimWorld = h.world
	var b: SimBuilding = w.buildings.nearest_building(h.local_spawn())
	if not check(b != null, "a building near the spawn"):
		await h.stop()
		SimHarness.remove_dir(dir)
		return
	var bid: int = b.id
	var destroyed: int = 0
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_WALL and b.pos(i).y < 2.8 and not b.is_interior(i):
			if w.buildings.destroy_component(bid, i, Vector3(0, 0, -200)):
				destroyed += 1
	check(destroyed >= 4, "destroyed %d ground-floor wall pieces" % destroyed)
	var fell: bool = await SimHarness.wait_until(self, func() -> bool: return w.debris.debris_count() > 0, 15000)
	if not check(fell, "the house collapses (a debris body appeared)"):
		await h.stop()
		SimHarness.remove_dir(dir)
		return
	await physics_frames(roundi(SAVE_AFTER_S * Engine.physics_ticks_per_second))

	# What the save must hold, captured right when the client reports (signal
	# before_commit, after DebrisSystem.report_in_flight): the pieces in
	# flight, the settled ones, and the detached ones that had not moved yet.
	var flying: Dictionary = {}    # component -> [world pos, rotation, linear velocity, angular velocity]
	var settled: Dictionary = {}   # component -> true
	var unmoved: Dictionary = {}   # component -> true
	var reported: Array = [false, 0]
	h.client.before_commit.connect(func() -> void:
		if reported[0]:
			return   # quit after the save: the same state (paused)
		reported[0] = true
		reported[1] = w.debris.stat_moving_reports
		for c: int in _detached(w, bid):
			var body: SimBody = w.debris.get_debris(bid, c)
			if body != null and not body.reported_settled:
				flying[c] = _world_pose(w, body.global_transform) + [body.pending_lin if body.waiting else body.linear_velocity,
					body.pending_ang if body.waiting else body.angular_velocity]
			elif body != null or not w.buildings.debris_world_pose(bid, c).is_empty():
				settled[c] = true
			else:
				unmoved[c] = true)
	var at_save: PackedByteArray
	if how == "save":
		tree.paused = true   # the pause menu: physics stops, the client keeps talking to the core
		# Contacts of the last physics step report their damage deferred (idle
		# time) and the client sends it at its next flush: a player clicks
		# Save some frames after pausing. Without this wait such a report
		# could be sent after the Save and change the building before the Bye
		# (seen once in CI: component 110 changed 0 -> 1 between SaveResult and Bye).
		await frames(3)
		var m: Dictionary = await h.client.wait_reply(h.client.save(SimProto.SAVE_MANUAL), 30000)
		check(bool(m.get("ok", false)), "Save ok: %s" % str(m.get("error", "no reply")))
		at_save = w.buildings.get_building(bid).states.duplicate()
	var bye: bool = await h.client.shutdown_and_close()
	check(bye, "quit: Shutdown answered with Bye")
	var at_bye: PackedByteArray = w.buildings.get_building(bid).states.duplicate()
	tree.paused = false
	if how == "save":
		check(at_bye == at_save, "nothing changed between the SaveResult and the Bye (paused)")
	else:
		at_save = at_bye
	var built: Dictionary = {}
	for c: int in flying:
		built[c] = _built_pos(w, b, c)
	h.world.queue_free()
	await tree.process_frame
	check(flying.size() >= 10, "pieces in flight at the save: %d (PR #37: 54-55 re-dropped)" % flying.size())
	check(int(reported[1]) >= flying.size(), "the in-flight report covered them (%d DebrisMoving)" % int(reported[1]))

	# Relaunch on the save.
	var h2: SimWorldHarness = await _open(transport, SimProto.MODE_LOAD, dir)
	if h2 == null:
		SimHarness.remove_dir(dir)
		return
	var w2: SimWorld = h2.world
	check(not str(h2.world_info_msg.get("info_json", "")).contains("debris_repaired"), "a current save needs no repair")
	var at_load: Array = []
	w2.chunk_applied.connect(func(_k: Vector2i) -> void:
		var b2: SimBuilding = w2.buildings.get_building(bid)
		if at_load.is_empty() and b2 != null:
			at_load.append(b2.states.duplicate()))
	check(await h2.settle(90000), "reloaded world streamed: " + w2.summary())
	await SimHarness.wait_until(self, func() -> bool: return not at_load.is_empty() and w2.buildings.waiting_detach_count() == 0, 15000)
	if check(not at_load.is_empty(), "building %d applied after the reload" % bid):
		var loaded: PackedByteArray = at_load[0]
		var diff: Array = []
		for i: int in mini(loaded.size(), at_save.size()):
			if loaded[i] != at_save[i]:
				diff.append("%d:%d->%d" % [i, at_save[i], loaded[i]])
		check(loaded == at_save, "component states at load equal the states at the save (diff %s)" % str(diff))
	# Every body the reloaded client spawned for this building.
	var resumed: int = 0
	var refell: Array = []
	var off: Array = []
	for c: int in _detached(w2, bid):
		var body: SimBody = w2.debris.get_debris(bid, c)
		if body == null:
			continue
		var sp: Array = _world_pose(w2, body.spawn_xform)
		if flying.has(c):
			var f: Array = flying[c]
			var d: float = _dist(sp[0], f[0])
			var a: float = (sp[1] as Quaternion).angle_to(f[1])
			var dv: float = body.spawn_lin.distance_to(f[2])
			var dw: float = body.spawn_ang.distance_to(f[3])
			if d > 0.002 or a > 0.002 or dv > 0.001 or dw > 0.001:
				off.append("%d(off %.4f m, %.4f rad, %.4f m/s, %.4f rad/s)" % [c, d, a, dv, dw])
			else:
				resumed += 1
		elif settled.has(c):
			refell.append(c)
	var missing: Array = []
	for c: int in flying:
		if w2.debris.get_debris(bid, c) == null:
			missing.append(c)
	check(off.is_empty(), "pieces in flight resume at their reported pose and velocity: %s" % str(off))
	check(missing.is_empty(), "every piece in flight at the save is simulated again (missing %s)" % str(missing))
	check(refell.is_empty(), "no piece that had settled before the save falls again: %s" % str(refell))
	var moved: int = 0
	for c: int in flying:
		if _dist(flying[c][0], built[c]) > 0.05:
			moved += 1
	check(resumed == flying.size(), "resumed %d of %d pieces in flight (%d had left their built position by > 5 cm); %d settled, %d not yet falling at the save; reloaded client: %d bodies spawned, %d resumed, %d damage reports" % [
		resumed, flying.size(), moved, settled.size(), unmoved.size(), w2.debris.stat_spawned, w2.buildings.stat_resumed, w2.buildings.stat_events_damaged])
	check(moved > 0, "pieces had moved before the save (%d)" % moved)
	print("    %s/%s: in flight %d (moved > 5 cm %d), settled %d, not yet falling %d; reload: resumed %d, bodies %d, damage reports %d" % [
		transport, how, flying.size(), moved, settled.size(), unmoved.size(), resumed, w2.debris.stat_spawned, w2.buildings.stat_events_damaged])
	await h2.stop()
	SimHarness.remove_dir(dir)


## The core's autosave during a collapse (IPC core with --autosave 1s; the
## native library has no autosave override): it asks for the in-flight
## report (SaveRequest), the client reports and saves (req 0), the result
## comes back like an autosave result. The core is then killed (no further
## commit), so the reload shows exactly what the autosave stored: the same
## component states, and the pieces in flight resume where they were.
func test_ipc_autosave_mid_collapse_includes_pieces_in_flight() -> void:
	var dir: String = SimHarness.temp_dir("inflight_autosave")
	var why: String = SimHarness.unavailable("ipc")
	if why != "" and skip(why):
		return
	var h := SimWorldHarness.new(self)
	h.ipc_extra_args = PackedStringArray(["--autosave", "1s"])
	if not await h.start("ipc", SimProto.MODE_CREATE, dir, _cfg()) or not check(await h.settle(90000), "streamed"):
		await h.stop()
		SimHarness.remove_dir(dir)
		return
	var w: SimWorld = h.world
	var b: SimBuilding = w.buildings.nearest_building(h.local_spawn())
	var bid: int = b.id
	# Autosave results (req 0); plain autosaves before the collapse (viewer,
	# sim time) need no SaveRequest and do not count.
	var results: Array = []
	h.client.save_result.connect(func(m: Dictionary) -> void:
		if int(m.get("req", -1)) == 0:
			results.append(m))
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_WALL and b.pos(i).y < 2.8 and not b.is_interior(i):
			w.buildings.destroy_component(bid, i, Vector3(0, 0, -200))
	await SimHarness.wait_until(self, func() -> bool: return w.debris.debris_count() > 0, 15000)
	await physics_frames(roundi(SAVE_AFTER_S * Engine.physics_ticks_per_second * 0.5))
	var flying: Dictionary = {}
	var asked: Array = [0, 0]   # requests answered, autosave results seen when the first was answered
	h.client.before_commit.connect(func() -> void:
		flying.clear()
		for c: int in _detached(w, bid):
			var body: SimBody = w.debris.get_debris(bid, c)
			if body != null and not body.reported_settled:
				flying[c] = _world_pose(w, body.global_transform))
	h.client.save_requested.connect(func(_k: int) -> void:
		if asked[0] == 0:
			asked[1] = results.size()
		asked[0] += 1
		tree.paused = true)   # hold the world still until the result is in
	# The result of the answer (an earlier plain autosave's result can still be
	# on its way: it waits behind queued chunk frames, so count only later ones).
	var got: bool = await SimHarness.wait_until(self, func() -> bool: return asked[0] > 0 and results.size() > int(asked[1]), 20000)
	check(got, "autosave during the collapse went through SaveRequest (%d requests, %d autosave results after it)" % [asked[0], results.size() - int(asked[1])])
	var at_save: PackedByteArray = w.buildings.get_building(bid).states.duplicate()
	check(bool(results.back().get("ok", false)) if not results.is_empty() else false, "autosave ok")
	var t: SimIpcTransport = h.client.transport
	t.kill_child()   # no commit after the autosave
	tree.paused = false
	h.client.close()
	w.queue_free()
	await tree.process_frame
	check(flying.size() >= 5, "pieces in flight at the autosave: %d" % flying.size())
	var h2: SimWorldHarness = await _open("ipc", SimProto.MODE_LOAD, dir)
	if h2 == null:
		SimHarness.remove_dir(dir)
		return
	var at_load: Array = []
	h2.world.chunk_applied.connect(func(_k: Vector2i) -> void:
		var b2: SimBuilding = h2.world.buildings.get_building(bid)
		if at_load.is_empty() and b2 != null:
			at_load.append(b2.states.duplicate()))
	check(await h2.settle(90000), "reloaded")
	await SimHarness.wait_until(self, func() -> bool: return not at_load.is_empty(), 15000)
	check(not at_load.is_empty() and at_load[0] == at_save, "component states at load equal the states at the autosave")
	var off: Array = []
	for c: int in flying:
		var body: SimBody = h2.world.debris.get_debris(bid, c)
		if body == null:
			off.append("%d(no body)" % c)
			continue
		var sp: Array = _world_pose(h2.world, body.spawn_xform)
		if _dist(sp[0], flying[c][0]) > 0.002 or (sp[1] as Quaternion).angle_to(flying[c][1]) > 0.002:
			off.append(c)
	check(off.is_empty(), "pieces in flight at the autosave resume where they were: %s" % str(off))
	print("    ipc/autosave: in flight %d, requests %d" % [flying.size(), asked[0]])
	await h2.stop()
	SimHarness.remove_dir(dir)


static func _detached(w: SimWorld, bid: int) -> Array:
	var out: Array = []
	var b: SimBuilding = w.buildings.get_building(bid)
	if b != null:
		for i: int in b.count():
			if b.states[i] == BuildingSystem.STATE_DETACHED:
				out.append(i)
	return out
