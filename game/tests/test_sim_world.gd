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
	await h.stop()


func test_ipc_suburb_streams_into_all_systems() -> void:
	await _stream_suburb("ipc")


func test_native_suburb_streams_into_all_systems() -> void:
	await _stream_suburb("native")
