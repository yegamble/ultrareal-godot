extends TestCase
## physics_complexity / destruction_fidelity have a real effect: the client
## sizes its simulation by WorldInfo `fidelity` (tick rate, body budget, CCD,
## debris bodies vs vanishing pieces, fragments per destroyed component).


func test_fragment_grid() -> void:
	for n: int in [2, 4, 8, 16]:
		var g: Vector3i = DebrisSystem.fragment_grid(Vector3(3.0, 2.6, 0.3), n, false)
		check(g.x * g.y * g.z >= n and g.x * g.y * g.z < n * 2, "about %d pieces (%s)" % [n, str(g)])
	check_eq(DebrisSystem.fragment_grid(Vector3(1.2, 1.0, 0.01), 8, true).z, 1, "glass stays one pane thick")


func _world(physics: int, destruction: int) -> SimWorldHarness:
	var why: String = SimHarness.unavailable("ipc")
	if why != "" and skip(why):
		return null
	var c := WorldConfig.from_preset("suburb", "7")
	c.data["persistence"] = 0
	c.data["physics_complexity"] = physics
	c.data["destruction_fidelity"] = destruction
	var h := SimWorldHarness.new(self)
	h.client = null
	var cl: SimClient = await SimHarness.connect_client(self, "ipc")
	if cl == null:
		return null
	c.data["gen_version"] = int(cl.hello.get("gen_version", WorldConfig.GEN_VERSION))
	await cl.shutdown_and_close()
	if not await h.start("ipc", SimProto.MODE_CREATE, "", c.to_json()):
		return null
	check(await h.settle(90000), "streamed")
	return h


## Destroys the first destroyable exterior wall and counts fragments; detaches
## another one and reports whether it became a debris body.
func _destroy_and_detach(w: SimWorld) -> Array:
	var b: SimBuilding = w.buildings.nearest_building(w.viewer.global_position)
	var walls: Array[int] = []
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_WALL and not b.is_interior(i) and b.states[i] == 0 and w.buildings.has_collision(b.id, i):
			walls.append(i)
	if walls.size() < 2:
		return [-1, false, -1]
	var f0: int = w.debris.fragment_count()
	# Present both changes as one structural update. Reporting the first
	# wall to the core while detaching the second only here lets a chunk
	# refresh restore that second wall before we inspect its body.
	w.buildings.apply_structural(b.id, PackedInt32Array([walls[0], walls[1]]),
			PackedByteArray([BuildingSystem.STATE_REMOVED, BuildingSystem.STATE_DETACHED]))
	var frags: int = w.debris.fragment_count() - f0
	if w.buildings.debris_bodies:
		# Check even an immediate spawn after a fresh spawn budget.
		# process_frame fires before the building system drains its queue.
		await frames(2)
	var live := w.buildings.get_building(b.id)
	if not check(live != null, "building still loaded"):
		return [frags, false, -1]
	check_eq(live.states[walls[0]], BuildingSystem.STATE_REMOVED, "first wall remains removed")
	return [frags, w.debris.has_debris(b.id, walls[1]), live.states[walls[1]]]


func test_ipc_lowest_fidelity() -> void:
	var h: SimWorldHarness = await _world(0, 0)
	if h == null:
		return
	var w: SimWorld = h.world
	check(not w.fidelity.is_empty(), "WorldInfo fidelity received")
	check_eq(Engine.physics_ticks_per_second, 30, "physics level 0 ticks at 30 Hz")
	check(w.debris.max_active <= 32, "physics level 0: at most 32 active bodies (%d)" % w.debris.max_active)
	check(not w.debris.ccd_debris, "no CCD at level 0")
	check(not w.buildings.debris_bodies, "destruction level 0: no debris bodies")
	check(not w.buildings.damaged_visuals, "destruction level 0: damage not drawn")
	var r: Array = await _destroy_and_detach(w)
	check_eq(r[0], 0, "destruction level 0: a destroyed wall leaves no fragments")
	check(not r[1], "destruction level 0: a detached wall does not become a body")
	check_eq(r[2], BuildingSystem.STATE_REMOVED, "it vanished (reported destroyed)")
	await h.stop()
	h.world.queue_free()
	await frames(2)
	var s: Node = tree.root.get_node_or_null("Settings")
	check(s == null or Engine.physics_ticks_per_second == s.get_i("physics_hz"), "tick rate restored when the world closes")


func test_ipc_highest_fidelity() -> void:
	var h: SimWorldHarness = await _world(4, 4)
	if h == null:
		return
	var w: SimWorld = h.world
	check_eq(Engine.physics_ticks_per_second, 120, "physics level 4 ticks at 120 Hz")
	check(w.debris.ccd_debris, "CCD for debris at level 4")
	check(w.buildings.damaged_visuals, "damage drawn at level 4")
	check_eq(w.debris.fragments_per_component, 16, "16 fragments per component")
	check_eq(w.debris.fragment_rest_ms, 30000, "fragments kept 30 s after resting")
	var r: Array = await _destroy_and_detach(w)
	check(int(r[0]) >= 16, "destruction level 4: a destroyed wall breaks into >= 16 fragments (%d)" % int(r[0]))
	check(r[1], "a detached wall becomes a debris body")
	check_eq(r[2], BuildingSystem.STATE_DETACHED, "the live building still marks that wall detached")
	await h.stop()
	h.world.queue_free()
	await frames(2)
