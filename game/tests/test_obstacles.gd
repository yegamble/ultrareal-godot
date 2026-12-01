extends TestCase
## SimObstacleFeed: the player's body and nearby large props reported to the
## core (Obstacles 0x0E) so residents walk around them or wait. Unit tests for
## the send rule and the prop cylinder; end-to-end on the real core (both
## transports): the core uses exactly the reported set, a resident with the
## player in its way steps around or waits, free flight leaves the player out.


func test_prop_entry_upright_and_tipped() -> void:
	var size := Vector3(0.58, 1.07, 0.74)   # wheelie bin
	var e: Array = SimObstacleFeed.prop_entry(Transform3D(Basis.IDENTITY, Vector3(1, 0.535, 2)), size)
	check_vec_near(e[0], Vector3(1, 0, 2), 1e-4, "upright: base centre on the ground")
	check_near(float(e[1]), Vector2(0.29, 0.37).length(), 1e-4, "upright: bounding circle of the footprint")
	check_near(float(e[2]), 1.07, 1e-4, "upright: full height")
	# Knocked over (90 degrees about X): low and long.
	var tipped: Array = SimObstacleFeed.prop_entry(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0.37, 0)), size)
	check_near(float(tipped[2]), 0.74, 1e-4, "tipped: height is the old depth")
	check_near(float((tipped[0] as Vector3).y), 0.0, 1e-4, "tipped: base on the ground")
	check(float(tipped[1]) > float(e[1]), "tipped: wider footprint")
	check(SimObstacleFeed.prop_entry(Transform3D.IDENTITY, Vector3(0, 1, 1)).is_empty(), "degenerate size: no entry")


func test_send_rule() -> void:
	var f := SimObstacleFeed.new()
	add(f)
	check(not f.due(0.0), "nothing collected, nothing sent: no message")
	f._add(SimObstacleFeed.PLAYER_KEY, SimProto.OBSTACLE_PLAYER, 10.0, 2.0, 5.0, 0.3, 1.78)
	check(f.due(0.0), "a new entry is sent at once")
	f._send(0.0)
	check_eq(f.last_count, 1, "one entry sent")
	check(not f.due(0.05), "unchanged: nothing to send")
	f._pos[0] = 10.1
	check(not f.due(0.1), "small move inside the interval: wait")
	check(f.due(0.2), "small move after the interval: sent (keeps reporting while moving, and once after it stops)")
	f._send(0.2)
	check(not f.due(5.0), "stopped and reported: nothing more")
	f._pos[2] = 5.3
	check(f.due(0.21), "a move over 0.25 m is sent at once")
	f._send(0.21)
	f._add(7, SimProto.OBSTACLE_BODY, 12.0, 2.0, 5.0, 0.5, 1.0)
	check(f.due(0.22), "an entry that appeared is sent at once")
	f._send(0.22)
	f._clear_collected()
	check(f.due(0.23), "the set emptied: cleared at once")
	f._send(0.23)
	check_eq(f.last_count, 0, "clear message has no entries")
	check(not f.due(9.0), "cleared stays cleared")


func _start(transport: String) -> SimWorldHarness:
	var why: String = SimHarness.unavailable(transport)
	if why != "" and skip(why):
		return null
	var h := SimWorldHarness.new(self)
	if not await h.start(transport, SimProto.MODE_CREATE, "", SimHarness.config_json("suburb", "7")):
		return null
	h.world.people.camera = h.viewer
	h.world.stats_interval_ms = 100
	if not check(await h.settle(90000), "streaming settled"):
		return null
	return h


## Waits until the core's Stats report [param n] obstacles in use.
func _core_obstacles(h: SimWorldHarness, n: int, timeout_ms: int = 5000) -> bool:
	return await SimHarness.wait_until(self, func() -> bool:
		return int(h.world.core_stats.get("npc_obstacles", -1)) == n, timeout_ms)


func _obstacles_e2e(transport: String) -> void:
	var h: SimWorldHarness = await _start(transport)
	if h == null:
		return
	var player := PlayerController.new()
	player.show_body = false
	add(player)
	player.set_physics_process(false)
	var sp: PackedFloat64Array = h.world.start_position()
	player.teleport(h.world.world_to_local(sp[0], sp[1], sp[2]), 0.0)
	var feed := SimObstacleFeed.new()
	feed.client = h.client
	feed.world = h.world
	feed.player = player
	add(feed)
	await SimHarness.wait_until(self, func() -> bool: return feed.stat_sent > 0, 3000)
	check(feed.stat_sent > 0 and feed.last_count >= 1, "the feed reported the player (%d entries)" % feed.last_count)
	check(await _core_obstacles(h, feed.last_count), "core uses the reported set: %s vs %d sent" % [str(h.world.core_stats.get("npc_obstacles")), feed.last_count])
	check_eq(int(h.world.core_stats.get("obstacles_invalid", -1)), 0, "no entry rejected by the core")
	print("    %s: %d entries sent (%d props), %d messages" % [transport, feed.last_count, feed.last_count - 1, feed.stat_sent])

	# Morning: residents walk. Stand in a walker's way; it must step around or wait.
	h.client.env_control({"set_time_of_day_h": 7.9, "time_scale": 1.0})
	var ps: PeopleSystem = h.world.people
	var reacted: bool = false
	var tries: int = 0
	var deadline: int = Time.get_ticks_msec() + 40000
	while not reacted and Time.get_ticks_msec() < deadline:
		await SimHarness.wait_until(self, func() -> bool: return false, 300)
		var walker: Person = null
		for id: int in ps.people:
			var p: Person = ps.people[id]
			if p.activity == HumanPose.ACT_WALK and not p.indoors and p.speed > 0.5:
				walker = p
				break
		if walker == null:
			continue
		tries += 1
		var ahead := Vector3(sin(walker.heading), 0.0, cos(walker.heading)) * 2.2
		player.teleport(walker.pos + ahead)
		reacted = await SimHarness.wait_until(self, func() -> bool:
			var cs: Dictionary = h.world.core_stats
			return int(cs.get("npc_avoiding", 0)) + int(cs.get("npc_waiting", 0)) > 0, 2500)
	check(reacted, "a resident with the player in its way steps around or waits (%d walkers tried)" % tries)
	print("    %s: reaction after %d walker(s): avoiding %s waiting %s" % [transport, tries,
		str(h.world.core_stats.get("npc_avoiding")), str(h.world.core_stats.get("npc_waiting"))])

	# Free flight: the body is in the air, the player is left out of the set.
	var with_player: int = feed.last_count
	player.set_mode(PlayerController.CameraMode.FREE_FLIGHT)
	await SimHarness.wait_until(self, func() -> bool: return feed.last_count == with_player - 1, 3000)
	check_eq(feed.last_count, with_player - 1, "free flight: player not reported")
	check(await _core_obstacles(h, feed.last_count), "core set follows (%s)" % str(h.world.core_stats.get("npc_obstacles")))
	await h.stop()


func test_ipc_obstacles_reach_the_core() -> void:
	await _obstacles_e2e("ipc")


func test_native_obstacles_reach_the_core() -> void:
	await _obstacles_e2e("native")
