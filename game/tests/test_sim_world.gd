extends TestCase
## World runtime against the real core: a suburb streams into every system
## (terrain + collision, roads, buildings, vegetation, props, street furniture).


func _stream_suburb(transport: String) -> void:
	var why: String = SimHarness.unavailable(transport)
	if why != "" and skip(why):
		return
	var h := SimWorldHarness.new(self)
	if not await h.start(transport, SimProto.MODE_CREATE, "", SimHarness.config_json("suburb", "7")):
		return
	var npc: Array = [0, 0, 0]
	h.client.npc_batch.connect(func(_m: Dictionary) -> void: npc[0] += 1)
	h.client.npc_identity.connect(func(p: Array) -> void: npc[1] += p.size())
	h.client.npc_place.connect(func(p: Array) -> void: npc[2] += p.size())
	var ok: bool = await h.settle(90000)
	check(ok, "streaming settled: " + h.world.summary())
	var w: SimWorld = h.world
	print("    ", w.summary())
	check(w.terrain.loaded_keys().size() >= 30, "terrain chunks %d" % w.terrain.loaded_keys().size())
	check(w.buildings.building_count() > 0, "buildings near the spawn: %d" % w.buildings.building_count())
	check(w.buildings.stat_instances > 100, "component instances %d" % w.buildings.stat_instances)
	check(w.buildings.stat_shapes > 50, "building collision shapes %d" % w.buildings.stat_shapes)
	check(w.roads.chunk_count() > 0, "road mesh chunks %d" % w.roads.chunk_count())
	check(w.furniture.item_count() > 0, "street furniture items %d" % w.furniture.item_count())
	check(w.props.count() > 0, "props %d" % w.props.count())
	check(w.vegetation.instance_count() > 0, "vegetation instances %d" % w.vegetation.instance_count())
	# Spawn is on a sidewalk: a ray down hits streamed collision at the spawn height.
	var sp: Vector3 = h.local_spawn()
	var hit: Dictionary = h.ray(sp + Vector3(0, 5, 0), sp - Vector3(0, 5, 0))
	check(not hit.is_empty(), "collision under the spawn")
	if not hit.is_empty():
		check_near((hit["position"] as Vector3).y, sp.y, 0.35, "ground height at spawn")
	# Population pushes are decoded and exposed (rendering is a follow-up).
	await SimHarness.wait_until(self, func() -> bool: return npc[0] > 0 and npc[1] > 0, 5000)
	check(npc[0] > 0 and npc[1] > 0 and npc[2] > 0, "population pushes received: %d batches, %d identities, %d places" % npc)
	await h.stop()


func test_ipc_suburb_streams_into_all_systems() -> void:
	await _stream_suburb("ipc")


func test_native_suburb_streams_into_all_systems() -> void:
	await _stream_suburb("native")


class GroundFixture extends SimWorld:
	var ready_x: float = 0.0

	func has_ground_collision(local_p: Vector3) -> bool:
		return local_p.x <= ready_x


func test_pending_ground_bodies() -> void:
	var w := GroundFixture.new()
	var props := PropSystem.new()
	props.world = w
	add(props)
	var solid := props._spawn(1, 0, Transform3D.IDENTITY)
	var a := props._spawn(2, 0, Transform3D(Basis.IDENTITY, Vector3.RIGHT))
	var b := props._spawn(3, 0, Transform3D(Basis.IDENTITY, Vector3.RIGHT * 2.0))
	check(not solid.freeze and a.freeze and b.freeze, "only bodies over missing ground freeze")
	check_eq(props._waiting_ground.size(), 2, "settled bodies skipped")
	w.ready_x = 1.0
	props._physics_process_body(0.0)
	check(not a.freeze and not a.waiting_for_ground and b.freeze, "release only the ready body")
	props._release(3)
	check(props._waiting_ground.is_empty(), "unloaded body leaves pending set")
	var reused := props._spawn(4, 0, Transform3D.IDENTITY)
	check(reused == b and not reused.waiting_for_ground, "pooled prop has no stale ground wait")
	props._spawn(5, 0, Transform3D(Basis.IDENTITY, Vector3.RIGHT * 3.0))
	props.clear()
	check(props._waiting_ground.is_empty(), "clear releases pending bodies")
	props.world = null
	w.free()
