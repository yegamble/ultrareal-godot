extends TestCase
## Building details on the real core: interiors at detail 1, doors open,
## glass shatters on an energetic impact (contact -> ComponentDestroyed ->
## shards), batching stays few draw groups per chunk. Both transports.


func _open(transport: String) -> SimWorldHarness:
	var why: String = SimHarness.unavailable(transport)
	if why != "" and skip(why):
		return null
	var h := SimWorldHarness.new(self)
	if not await h.start(transport, SimProto.MODE_CREATE, "", SimHarness.config_json("suburb", "7")):
		return null
	check(await h.settle(90000), "streamed")
	return h


func test_ipc_interiors_doors_glass() -> void:
	await _interiors_doors_glass("ipc")


func test_native_interiors_doors_glass() -> void:
	await _interiors_doors_glass("native")


func _interiors_doors_glass(transport: String) -> void:
	var h: SimWorldHarness = await _open(transport)
	if h == null:
		return
	var w: SimWorld = h.world
	var b: SimBuilding = w.buildings.nearest_building(h.local_spawn())
	if not check(b != null, "building near the spawn"):
		await h.stop()
		return
	# Interiors: the near building (detail 1) has its interior tail rendered.
	var interior: int = -1
	for i: int in b.count():
		if b.is_interior(i) and b.kind(i) >= SimBuilding.KIND_FURNITURE and b.kind(i) <= SimBuilding.KIND_SOFA:
			interior = i
			break
	check(interior >= 0, "furniture in the interior tail (detail 1)")
	if interior >= 0:
		check(w.buildings.visible_instances(b.id, interior) > 0, "interior furniture rendered")
		check(w.buildings.has_collision(b.id, interior), "interior furniture collides")
	# Batching: draw groups per chunk stay small.
	var groups: int = 0
	var chunks: int = 0
	for k: Vector2i in w.buildings._chunks:
		groups += (w.buildings._chunks[k] as BuildingSystem.BChunk).groups.size()
		chunks += 1
	check(chunks > 0 and float(groups) / chunks < 40.0, "MultiMesh groups per building chunk: %.1f (%d instances in %d groups)" % [float(groups) / maxi(chunks, 1), w.buildings.stat_instances, groups])
	# Doors open on interact (shape rotated out of the doorway) and close again.
	var door: int = -1
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_DOOR and b.states[i] == 0:
			door = i
			break
	if check(door >= 0, "a door"):
		var hit: Dictionary = w.buildings.hit_for(b.id, door)
		var through: Vector3 = hit["position"]
		var n: Vector3 = (b.basis() * Basis(Vector3.UP, b.cyaw(door))) * Vector3(0, 0, 1)
		var r0: Dictionary = h.ray(through + n * 1.0, through - n * 1.0)
		check(not r0.is_empty() and w.buildings.lookup(r0["rid"], r0["shape"]).get("component", -1) == door, "closed door blocks the doorway")
		check(SimInteraction.new(w).interact(hit), "interact toggles the door")
		check(w.buildings.is_door_open(b.id, door), "door open")
		var r1: Dictionary = h.ray(through + n * 1.0, through - n * 1.0)
		check(r1.is_empty() or w.buildings.lookup(r1["rid"], r1["shape"]).get("component", -1) != door, "open door leaves the doorway")
		w.buildings.toggle_door(hit)
		check(not w.buildings.is_door_open(b.id, door), "door closed again")
	# Glass: a 6 kg crate thrown at 9 m/s (54 N*s >> ~3 N*s critical impulse).
	var glass: int = -1
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_WINDOW_GLASS and b.states[i] == 0 and not b.is_interior(i):
			glass = i
			break
	if check(glass >= 0, "a window"):
		var gh: Dictionary = w.buildings.hit_for(b.id, glass)
		var gp: Vector3 = gh["position"]
		# The first pane may face the rear or side. Throw from outside, so
		# the new bathroom partition cannot redirect the crate indoors.
		var frame: Transform3D = BuildingShapes.canonical(b.local_frame(glass), b.size(glass), b.pos(glass))[0]
		var gn: Vector3 = b.basis() * frame.basis.z
		var start: Vector3 = gp + gn * 2.5
		var ray: Dictionary = h.ray(start, gp - gn * 0.1)
		check(ray.get("rid") == gh["rid"] and ray.get("shape") == gh["shape"], "clear throw to the selected pane")
		var crate_kind: int = 1
		var id: int = w.props.spawn_new(crate_kind, Transform3D(Basis.IDENTITY, start))
		var crate: SimBody = w.props.get_prop(id)
		crate.gravity_scale = 0.0
		crate.linear_velocity = -gn * 9.0
		var updates: Array = []
		h.client.structural_update.connect(func(bb: int, comps: PackedInt32Array, states: PackedByteArray) -> void:
			if bb == b.id:
				for k: int in comps.size():
					if comps[k] == glass:
						updates.append(states[k]))
		var broke: bool = await SimHarness.wait_until(self, func() -> bool: return b.states[glass] == 3 or w.buildings.get_building(b.id).states[glass] == 3, 4000)
		check(broke, "glass destroyed by the impact")
		check(w.debris.fragment_count() >= 3, "glass shattered into shards (%d)" % w.debris.fragment_count())
		check_eq(w.buildings.visible_instances(b.id, glass), 0, "pane hidden")
		var confirmed: bool = await SimHarness.wait_until(self, func() -> bool: return updates.has(3), 4000)
		check(confirmed, "core confirmed with StructuralUpdate state 3")
		crate.gravity_scale = 1.0
		# Shards are temporary: they are recycled after coming to rest.
		var gone: bool = await SimHarness.wait_until(self, func() -> bool: return w.debris.fragment_count() == 0, 25000)
		check(gone, "shards recycled (pool %d)" % w.debris.pooled_count())
	await h.stop()


## Cap policy: spawning beyond max_active freezes (settles) the oldest body.
func test_ipc_debris_cap_policy() -> void:
	await _debris_cap_policy("ipc")


func test_native_debris_cap_policy() -> void:
	await _debris_cap_policy("native")


func _debris_cap_policy(transport: String) -> void:
	var h: SimWorldHarness = await _open(transport)
	if h == null:
		return
	var w: SimWorld = h.world
	w.debris.max_active = 4
	w.debris.max_bodies = 8
	var spawned: int = 0
	for b: SimBuilding in w.buildings.buildings():
		var key: Vector2i = w.buildings._bld_chunk[b.id]
		var c: BuildingSystem.BChunk = w.buildings._chunks[key]
		for i: int in b.count():
			if spawned >= 10:
				break
			var k: int = b.kind(i)
			if k >= SimBuilding.KIND_FURNITURE and k <= SimBuilding.KIND_FIXTURE and k != SimBuilding.KIND_ROOF_PITCHED:
				var xf: Transform3D = w.buildings.component_transform(c, b, i)
				w.debris.spawn_component(b.id, i, k, b.material(i), b.size(i), xf.translated(Vector3(0, 6, 0)), b.mass(i))
				spawned += 1
				check(w.debris.active_count() <= 4, "active bodies never exceed the cap (%d)" % w.debris.active_count())
	check(spawned >= 6, "spawned %d test bodies" % spawned)
	# Cap reached: the extra bodies wait frozen at their pose (they used to be
	# frozen in mid-air and reported settled there); none is reported yet.
	check(w.debris.stat_waited >= spawned - 4, "bodies over the cap wait for a slot (%d waited)" % w.debris.stat_waited)
	check_eq(w.debris.stat_forced_midair, 0, "no falling body was settled in mid-air")
	var done: bool = await SimHarness.wait_until(self, func() -> bool:
		check(w.debris.active_count() <= 4, "active bodies never exceed the cap (%d)" % w.debris.active_count())
		return w.debris.waiting_count() == 0 and w.debris.active_count() == 0, 60000)
	check(done, "every waiting body got a slot, fell and came to rest (waiting %d, active %d)" % [w.debris.waiting_count(), w.debris.active_count()])
	await physics_frames(2)
	check(w.debris.debris_count() <= 8, "total kept bodies bounded (%d)" % w.debris.debris_count())
	check_eq(w.debris.stat_forced_midair, 0, "still none settled in mid-air")
	await h.stop()
