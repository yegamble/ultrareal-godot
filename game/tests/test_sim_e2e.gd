extends TestCase
## Milestone flows end to end against the real core, on both transports:
## physics on streamed collision, prop displacement, building destruction ->
## debris, terrain edits, chunk unload/reload, each persisted through
## save -> quit (Shutdown/Bye) -> relaunch (new core) -> load.

const SUBURB_SEED: String = "7"


func _cfg(persistence: int = 2) -> String:
	return SimHarness.config_json("suburb", SUBURB_SEED, persistence)


func _open(transport: String, mode: int, dir: String, persistence: int = 2) -> SimWorldHarness:
	var why: String = SimHarness.unavailable(transport)
	if why != "" and skip(why):
		return null
	var h := SimWorldHarness.new(self)
	if not await h.start(transport, mode, dir, _cfg(persistence)):
		return null
	if not check(await h.settle(90000), "streamed: " + h.world.summary()):
		await h.stop()
		return null
	return h


## [param after_bye] runs once the core has committed (Bye arrived; the world
## still exists). Since protocol 2 SaveResult and Bye follow every frame the
## core queued before them (docs/PROTOCOL.md, Delivery order); re-issued chunk
## data may still follow, so the destruction test also waits for a quiet
## world before it saves (see _collapse_over).
func _save_and_quit(h: SimWorldHarness, after_bye: Callable = Callable()) -> bool:
	await h.world.get_tree().physics_frame   # flush pending events first
	h.client.flush_events()
	var m: Dictionary = await h.client.wait_reply(h.client.save(SimProto.SAVE_MANUAL), 20000)
	var ok: bool = check(bool(m.get("ok", false)), "Save ok: %s" % str(m.get("error", "no reply")))
	var bye: bool = await h.client.shutdown_and_close()
	check(bye, "quit: Shutdown answered with Bye")
	if after_bye.is_valid():
		after_bye.call()
	h.world.queue_free()
	await tree.process_frame
	return ok and bye


func _frames(n: int) -> void:
	for i: int in n:
		await tree.process_frame


# --- player on streamed collision ------------------------------------------------------

func _player_stands(transport: String) -> void:
	var h: SimWorldHarness = await _open(transport, SimProto.MODE_CREATE, "", 0)
	if h == null:
		return
	var p := PlayerController.new()
	p.world = SimInteraction.new(h.world)
	h.world.add_child(p)
	var sp: Vector3 = h.local_spawn()
	p.teleport(sp + Vector3(0, 0.5, 0), 0.0)
	await physics_frames(150)
	check(p.is_on_floor(), "player is on the floor after 2.5 s")
	check_near(p.global_position.y, sp.y, 0.3, "player stands at the ground height of the spawn")
	await h.stop()


func test_ipc_player_stands_on_streamed_collision() -> void:
	await _player_stands("ipc")


func test_native_player_stands_on_streamed_collision() -> void:
	await _player_stands("native")


# --- moved prop persists ---------------------------------------------------------------

func _nearest_prop(h: SimWorldHarness) -> SimBody:
	var sp: Vector3 = h.local_spawn()
	var best: SimBody = null
	for id: int in h.world.props.ids():
		var b: SimBody = h.world.props.get_prop(id)
		if b.waiting_for_ground or b.mass > 40.0 or b.mass < 4.0 or not (b.col.shape is BoxShape3D):
			continue
		if best == null or b.global_position.distance_to(sp) < best.global_position.distance_to(sp):
			best = b
	return best


func _prop_persists(transport: String) -> void:
	var dir: String = SimHarness.temp_dir("prop_" + transport)
	var h: SimWorldHarness = await _open(transport, SimProto.MODE_CREATE, dir)
	if h == null:
		SimHarness.remove_dir(dir)
		return
	var b: SimBody = _nearest_prop(h)
	if not check(b != null, "a prop near the spawn"):
		await h.stop()
		SimHarness.remove_dir(dir)
		return
	var id: int = b.entity_id
	var start: Vector3 = b.global_position
	b.sleeping = false
	b.apply_central_impulse(Vector3(1.0, 0.6, 0.4).normalized() * b.mass * 3.5)
	var settled: bool = await SimHarness.wait_until(self, func() -> bool: return b.sleeping and h.world.props.stat_moved_reports > 0, 30000)
	check(settled, "prop (kind %d, %.1f kg) came to rest and ObjectMoved was reported: at %s from %s, v=%s" % [b.prop_kind, b.mass, str(b.global_position), str(start), str(b.linear_velocity)])
	await _frames(30)   # the core re-issues the chunks; the body must survive reconciliation
	b = h.world.props.get_prop(id)
	if not check(b != null, "prop still simulated after the core re-issued its chunks"):
		await h.stop()
		SimHarness.remove_dir(dir)
		return
	var moved: float = b.global_position.distance_to(start)
	check(moved > 0.3, "prop was pushed (moved %.2f m)" % moved)
	var w: PackedFloat64Array = h.world.local_to_world(b.global_position)
	var q: Quaternion = b.global_basis.get_rotation_quaternion()
	await _save_and_quit(h)
	# Relaunch: a new core loads the save.
	var h2: SimWorldHarness = await _open(transport, SimProto.MODE_LOAD, dir)
	if h2 == null:
		SimHarness.remove_dir(dir)
		return
	var b2: SimBody = h2.world.props.get_prop(id)
	if check(b2 != null, "prop %d present after reload" % id):
		var w2: PackedFloat64Array = h2.world.local_to_world(b2.global_position)
		var d: float = Vector3(w2[0] - w[0], w2[1] - w[1], w2[2] - w[2]).length()
		check(d < 0.02, "prop at its new pose after save/quit/load (off by %.4f m)" % d)
		check(b2.global_basis.get_rotation_quaternion().angle_to(q) < 0.01, "prop rotation restored")
	await h2.stop()
	SimHarness.remove_dir(dir)


func test_ipc_prop_push_persists_through_reload() -> void:
	await _prop_persists("ipc")


func test_native_prop_push_persists_through_reload() -> void:
	await _prop_persists("native")


# --- destruction persists --------------------------------------------------------------

func _destruction_persists(transport: String) -> void:
	var dir: String = SimHarness.temp_dir("destroy_" + transport)
	var h: SimWorldHarness = await _open(transport, SimProto.MODE_CREATE, dir)
	if h == null:
		SimHarness.remove_dir(dir)
		return
	var w: SimWorld = h.world
	var b: SimBuilding = w.buildings.nearest_building(h.local_spawn())
	if not check(b != null, "a building near the spawn"):
		await h.stop()
		SimHarness.remove_dir(dir)
		return
	var bid: int = b.id
	var updates: Array = []
	h.client.structural_update.connect(func(bb: int, comps: PackedInt32Array, states: PackedByteArray) -> void:
		if bb == bid:
			updates.append([comps, states]))
	# Knock out the ground-floor exterior walls: what they carried must fall.
	var destroyed: PackedInt32Array = []
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_WALL and b.pos(i).y < 2.8 and not b.is_interior(i):
			if w.buildings.destroy_component(bid, i, Vector3(0, 0, -200)):
				destroyed.append(i)
	check(destroyed.size() >= 4, "destroyed %d ground-floor wall pieces" % destroyed.size())
	for i: int in destroyed:
		check_eq(w.buildings.visible_instances(bid, i), 0, "destroyed piece %d hidden at once" % i)
	var got: bool = await SimHarness.wait_until(self, func() -> bool: return not updates.is_empty() and w.debris.debris_count() > 0, 15000)
	check(got, "StructuralUpdate applied and detached components became rigid bodies (%d updates, %d bodies)" % [updates.size(), w.debris.debris_count()])
	# The collapse cascades for seconds after the first update: falling debris
	# damages what it hits and the core detaches more (often 20-30 more pieces
	# in later updates). Wait until it is over: every detached piece rests in
	# Jolt by itself (asleep, not frozen, reported DebrisSettled), and no event,
	# update or chunk is in flight. This test is about the collapse at rest
	# (poses, sleep, nothing falls again); a save taken while pieces still move
	# stores them in flight and is covered by test_inflight_debris
	# (docs/reports/reload-flake.md, docs/reports/inflight-debris.md).
	# The forced freeze (25 s of simulated resting without sleep) is pushed out
	# of reach so the only way to pass is real sleep.
	w.debris.max_awake_ms = 600000
	var forced0: int = w.debris.stat_forced
	var su_count: Array = [0]
	h.client.structural_update.connect(func(bb: int, _c: PackedInt32Array, _s: PackedByteArray) -> void:
		if bb == bid:
			su_count[0] += 1)
	var t0: int = Time.get_ticks_msec()
	var over: bool = await _collapse_over(h, bid, su_count, 120000)
	var detached: Array = _detached_of(w, bid)
	check(detached.size() > 0, "core detached dependent components: %d" % detached.size())
	check(over, "collapse over after %d ms: all %d detached pieces asleep in Jolt (not frozen) and reported, nothing in flight (%d reports, %d forced; not at rest: %s)" % [Time.get_ticks_msec() - t0, detached.size(), w.debris.stat_settled_reports, w.debris.stat_forced, str(_not_at_rest(w, bid))])
	check_eq(w.debris.stat_forced - forced0, 0, "no debris body was force-settled")
	# Record what the save holds after the core committed (Shutdown -> Bye).
	# The building must not change between the save request and the Bye (the
	# client keeps simulating while it waits); if it does, say what. Poses:
	# bodies asleep since their last DebrisSettled report (that report is the
	# saved pose).
	var poses: Dictionary = {}
	var rec: Dictionary = {}
	var at_save: PackedByteArray = w.buildings.get_building(bid).states.duplicate()
	var ev_at_save: int = h.client.stat_events_sent + h.client.events.count
	await _save_and_quit(h, func() -> void:
		rec["states"] = w.buildings.get_building(bid).states.duplicate()
		rec["moved"] = _not_at_rest(w, bid)
		rec["events"] = h.client.stat_events_sent - ev_at_save
		for c: int in _detached_of(w, bid):
			var body: SimBody = w.debris.get_debris(bid, c)
			if body != null and _asleep_in_jolt(body):
				var xf: Transform3D = body.global_transform.orthonormalized()
				poses[c] = [w.local_to_world(xf.origin), xf.basis.get_rotation_quaternion()])
	check((rec.get("moved", ["?"]) as Array).is_empty() and rec.get("states") == at_save, "the building did not change between the save and the Bye (not at rest: %s; states changed: %s; client events sent meanwhile, any object: %d)" % [str(rec.get("moved")), str(rec.get("states") != at_save), int(rec.get("events", -1))])
	var before: PackedByteArray = rec.get("states", PackedByteArray())
	check(before.count(3) >= destroyed.size(), "authoritative data has the removed pieces (%d)" % before.count(3))
	check(before.count(2) > 0, "authoritative data has detached pieces (%d)" % before.count(2))
	var h2: SimWorldHarness = await _open(transport, SimProto.MODE_LOAD, dir)
	if h2 == null:
		SimHarness.remove_dir(dir)
		return
	var w2: SimWorld = h2.world
	var b2: SimBuilding = w2.buildings.get_building(bid)
	if check(b2 != null, "building present after reload"):
		var diff: Array = []
		for i: int in mini(b2.states.size(), before.size()):
			if b2.states[i] != before[i]:
				diff.append("%d(kind %d):%d->%d" % [i, b2.kind(i), before[i], b2.states[i]])
		# The loaded world starts at rest: no piece falls again, the reloaded
		# client reported nothing that could have changed the building.
		check_eq(w2.debris.stat_spawned, 0, "no debris falls again after the reload")
		check(b2.states == before, "same component states after reload (removed %d, detached %d; diff %s; reloaded client: %d events sent, %d impact damage reports, %d bodies spawned)" % [b2.states.count(3), b2.states.count(2), str(diff), h2.client.stat_events_sent, w2.buildings.stat_events_damaged, w2.debris.stat_spawned])
		var checked: int = 0
		for c: int in poses:
			var pw: Array = w2.buildings.debris_world_pose(bid, c)
			if not check(not pw.is_empty(), "debris pose of %d restored" % c):
				continue
			var a: PackedFloat64Array = poses[c][0]
			var p2: PackedFloat64Array = pw[0]
			var d: float = Vector3(p2[0] - a[0], p2[1] - a[1], p2[2] - a[2]).length()
			check(d < 0.02, "debris %d at its settled position (off by %.4f m)" % [c, d])
			check((pw[1] as Quaternion).angle_to(poses[c][1]) < 0.02, "debris %d rotation" % c)
			check(w2.buildings.visible_instances(bid, c) > 0, "debris %d rendered (static) after reload" % c)
			checked += 1
		check(checked > 0, "debris poses compared: %d" % checked)
		for i: int in destroyed:
			check_eq(w2.buildings.visible_instances(bid, i), 0, "removed piece %d stays gone" % i)
			check(not w2.buildings.has_collision(bid, i), "removed piece %d has no collision" % i)
	await h2.stop()
	SimHarness.remove_dir(dir)


## Components of [param bid] the client holds as detached (state 2).
static func _detached_of(w: SimWorld, bid: int) -> Array:
	var out: Array = []
	var b: SimBuilding = w.buildings.get_building(bid)
	if b != null:
		for i: int in b.count():
			if b.states[i] == BuildingSystem.STATE_DETACHED:
				out.append(i)
	return out


## Detached components of [param bid] not at rest: a body not asleep in Jolt
## (or frozen, or not reported), or no body and no reported pose (would fall
## when built). Each with what it is doing, for the failure message.
static func _not_at_rest(w: SimWorld, bid: int) -> Array:
	var out: Array = []
	for c: int in _detached_of(w, bid):
		var body: SimBody = w.debris.get_debris(bid, c)
		if body == null:
			if w.buildings.debris_world_pose(bid, c).is_empty():
				out.append("%d(no body, no pose)" % c)
			continue
		if _asleep_in_jolt(body):
			continue
		var touching: Array = []
		for o: Node3D in body.get_colliding_bodies():
			touching.append(str(o.name))
		var ds: PhysicsDirectBodyState3D = PhysicsServer3D.body_get_direct_state(body.get_rid())
		if ds != null and w.people != null:
			for ci: int in ds.get_contact_count():
				if ds.get_contact_collider_id(ci) == w.people.get_instance_id() and not touching.has("resident"):
					touching.append("resident")
		out.append("%d(sleeping %s freeze %s reported %s v %.2f w %.2f at %s touching %s)" % [c, body.sleeping, body.freeze, body.reported_settled,
			body.linear_velocity.length(), body.angular_velocity.length(), str(body.global_position.snappedf(0.01)), str(touching)])
	return out


## The collapse is over: for [param quiet_frames] frames in a row every
## detached component of [param bid] is at rest (above), the client sent no
## event and has none pending, no StructuralUpdate for the building arrived
## ([param su_count] counts them) and no chunk data waits to be applied or
## built.
func _collapse_over(h: SimWorldHarness, bid: int, su_count: Array, timeout_ms: int, quiet_frames: int = 90) -> bool:
	var w: SimWorld = h.world
	var quiet: int = 0
	var last_ev: int = h.client.stat_events_sent
	var last_su: int = su_count[0]
	var deadline: int = Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		await tree.process_frame
		var still: bool = h.client.stat_events_sent == last_ev and h.client.events.is_empty() and su_count[0] == last_su \
			and w._queue.is_empty() and w.buildings.pending_count() == 0 and _not_at_rest(w, bid).is_empty()
		quiet = quiet + 1 if still else 0
		last_ev = h.client.stat_events_sent
		last_su = su_count[0]
		if quiet >= quiet_frames:
			return true
	return false


## Real rest: Jolt put the body to sleep. A forced freeze (DebrisSystem
## _force_settle) reports settled too, but is not rest.
static func _asleep_in_jolt(b: SimBody) -> bool:
	return b.sleeping and not b.freeze and b.reported_settled


## The rest check used above rejects a forced freeze and accepts a body that
## fell onto a floor and fell asleep (no core needed).
func test_debris_rest_check_rejects_forced_freeze() -> void:
	var root := Node3D.new()
	add(root)
	var floor_body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 1, 40)
	cs.shape = box
	floor_body.add_child(cs)
	floor_body.position = Vector3(0, -0.5, 0)
	root.add_child(floor_body)
	var d := DebrisSystem.new()
	root.add_child(d)
	var size := Vector3(1.0, 0.5, 1.0)
	var fell: SimBody = d.spawn_component(1, 1, SimBuilding.KIND_WALL, 0, size, Transform3D(Basis.IDENTITY, Vector3(0, 2.0, 0)), 50.0)
	var forced: SimBody = d.spawn_component(1, 2, SimBuilding.KIND_WALL, 0, size, Transform3D(Basis.IDENTITY, Vector3(5, 6.0, 0)), 50.0)
	await physics_frames(2)
	d._force_settle(forced)   # what the 25 s timeout / body cap does
	check(forced.reported_settled and forced.freeze, "forced body reported settled and frozen")
	check(not _asleep_in_jolt(forced), "a forced freeze does not count as rest (sleeping %s)" % forced.sleeping)
	var slept: bool = await SimHarness.wait_until(self, func() -> bool: return _asleep_in_jolt(fell), 10000)
	check(slept, "a falling body comes to rest in Jolt: sleeping %s freeze %s reported %s y %.2f" % [fell.sleeping, fell.freeze, fell.reported_settled, fell.global_position.y])
	check_near(fell.global_position.y, size.y * d.shrink * 0.5, 0.05, "resting on the floor")
	check(not _asleep_in_jolt(forced), "forced body still not counted as rest")


func test_ipc_destruction_debris_persists_through_reload() -> void:
	await _destruction_persists("ipc")


func test_native_destruction_debris_persists_through_reload() -> void:
	await _destruction_persists("native")


# --- terrain edit persists; unload/reload keeps modifications -------------------------

func _edit_spot(h: SimWorldHarness) -> Vector3:
	# A point on open ground ~30 m from the spawn, away from buildings.
	var sp: Vector3 = h.local_spawn()
	for k: int in 16:
		var a: float = k * TAU / 16.0
		var p: Vector3 = sp + Vector3(cos(a), 0, sin(a)) * 30.0
		var hit: Dictionary = h.ray(p + Vector3(0, 40, 0), p - Vector3(0, 40, 0))
		if not hit.is_empty() and hit["collider"] == h.world.terrain:
			return hit["position"]
	return sp


func _terrain_edit(transport: String) -> void:
	var dir: String = SimHarness.temp_dir("edit_" + transport)
	var h: SimWorldHarness = await _open(transport, SimProto.MODE_CREATE, dir)
	if h == null:
		SimHarness.remove_dir(dir)
		return
	var p: Vector3 = _edit_spot(h)
	var h0: float = h.world.terrain.height_at(p.x, p.z)
	SimInteraction.new(h.world).terrain_edit(p, 4.0, -1.5)
	var dug: bool = await SimHarness.wait_until(self, func() -> bool: return h.world.terrain.height_at(p.x, p.z) < h0 - 1.0, 15000)
	var h1: float = h.world.terrain.height_at(p.x, p.z)
	check(dug, "re-issued chunk lowers the ground (%.2f -> %.2f)" % [h0, h1])
	var hit: Dictionary = h.ray(p + Vector3(0, 10, 0), p - Vector3(0, 10, 0))
	check(not hit.is_empty() and absf((hit["position"] as Vector3).y - h1) < 0.05, "collision replaced with the mesh")
	# Unload: fly far enough that the chunk drops, come back: still dug.
	var k: Vector2i = h.world.chunk_of_local(p)
	var home: Vector3 = h.viewer.global_position
	h.viewer.global_position = home + Vector3(700, 0, 700)
	var dropped: bool = await SimHarness.wait_until(self, func() -> bool: return not h.world.terrain.has_chunk(k.x, k.y), 20000)
	check(dropped, "chunk %s dropped after moving away" % str(k))
	h.viewer.global_position = home
	var back: bool = await SimHarness.wait_until(self, func() -> bool: return h.world.terrain.has_chunk(k.x, k.y), 20000)
	check(back, "chunk streamed back")
	check_near(h.world.terrain.height_at(p.x, p.z), h1, 0.01, "edit kept through unload/reload")
	var w: PackedFloat64Array = h.world.local_to_world(p)
	await _save_and_quit(h)
	var h2: SimWorldHarness = await _open(transport, SimProto.MODE_LOAD, dir)
	if h2 == null:
		SimHarness.remove_dir(dir)
		return
	var p2: Vector3 = h2.world.world_to_local(w[0], w[1], w[2])
	await SimHarness.wait_until(self, func() -> bool: return not is_nan(h2.world.terrain.height_at(p2.x, p2.z)), 10000)
	check_near(h2.world.terrain.height_at(p2.x, p2.z), h1, 0.01, "terrain edit restored after save/quit/load")
	await h2.stop()
	SimHarness.remove_dir(dir)


func test_ipc_terrain_edit_persists_and_survives_unload() -> void:
	await _terrain_edit("ipc")


func test_native_terrain_edit_persists_and_survives_unload() -> void:
	await _terrain_edit("native")
