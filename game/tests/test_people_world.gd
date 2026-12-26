extends TestCase
## People on the real core (both transports): residents stream in and render,
## stand on the rendered ground / storey floors, sit on seats and lie on beds.


func _ready_world(transport: String) -> SimWorldHarness:
	var why: String = SimHarness.unavailable(transport)
	if why != "" and skip(why):
		return null
	var h := SimWorldHarness.new(self)
	if not await h.start(transport, SimProto.MODE_CREATE, "", SimHarness.config_json("suburb", "7")):
		return null
	h.world.people.camera = h.viewer
	if not check(await h.settle(90000), "streaming settled"):
		return null
	return h


## Sets the clock and waits until the batches reflect it (people re-planned).
func _clock(h: SimWorldHarness, hour: float) -> void:
	# A clock jump makes active residents walk to their new destination.
	# Allow half a simulated hour for the commute before sampling the
	# requested hour. Keep normal speed for the poses and footing checks.
	h.client.env_control({"set_time_of_day_h": hour - 0.5, "time_scale": 750.0})
	for i: int in 120:
		h.client.send_frame(SimProto.encode_tick(0, 0.02))
	h.client.env_control({"time_scale": 1.0})
	var until: int = Time.get_ticks_msec() + 2500
	await SimHarness.wait_until(self, func() -> bool: return Time.get_ticks_msec() > until, 4000)


func _people_world(transport: String) -> void:
	var h: SimWorldHarness = await _ready_world(transport)
	if h == null:
		return
	var ps: PeopleSystem = h.world.people
	# Evening: most residents are home and awake.
	await _clock(h, 19.3)
	await SimHarness.wait_until(self, func() -> bool: return ps.count() > 5, 8000)
	check(ps.count() > 5, "residents active near the viewer: %d" % ps.count())
	await SimHarness.wait_until(self, func() -> bool: return ps.stat_near + ps.stat_crowd > 0, 5000)
	print("    %s  identities %d batches %d" % [h.world.summary(), ps.people.size(), ps.stat_batches])
	check(ps.stat_near + ps.stat_crowd > 0, "people rendered: near %d crowd %d" % [ps.stat_near, ps.stat_crowd])
	var counts: Array[int] = [0, 0, 0, 0]
	var bad := PackedStringArray()
	_check_placement(h, ps, counts, bad)
	await _clock(h, 7.9)
	await SimHarness.wait_until(self, func() -> bool: return ps.count() > 3, 8000)
	_check_placement(h, ps, counts, bad)
	var named: int = counts[0]
	var outdoors_checked: int = counts[1]
	var indoors_checked: int = counts[2]
	var seated_checked: int = counts[3]
	check(named > 0, "identities carry names (%d)" % named)
	check(bad.is_empty(), "placement: " + "; ".join(bad.slice(0, 6)))
	print("    checked outdoors %d indoors %d seated %d" % [outdoors_checked, indoors_checked, seated_checked])
	check(outdoors_checked + indoors_checked + seated_checked > 0, "some people checked")
	# Seated people (if any rendered): pelvis on the seat after the blend.
	for i: int in 90:
		await tree.process_frame
	for id: int in ps.people:
		var p: Person = ps.people[id]
		if p.tier == 2 and p.pose != null and (p.activity == HumanPose.ACT_SIT or p.activity == HumanPose.ACT_WORK) and p.pose.w_sit > 0.9:
			var hips_y: float = (p.pose.root * p.pose.hips_pos).y
			check_near(hips_y - p.pos.y, 0.095 * p.params.height / 1.75, 0.03, "pelvis on the seat")
			break
	# Night: people asleep lie on their beds.
	await _clock(h, 2.5)
	var sleepers: Array[Person] = []
	await SimHarness.wait_until(self, func() -> bool:
		sleepers.clear()
		for id: int in ps.people:
			var p: Person = ps.people[id]
			if p.activity == HumanPose.ACT_SLEEP and p.visible:
				sleepers.append(p)
		return sleepers.size() > 0, 8000)
	check(sleepers.size() > 0, "someone asleep near the viewer")
	var t_end: int = Time.get_ticks_msec() + 2500
	await SimHarness.wait_until(self, func() -> bool: return Time.get_ticks_msec() > t_end, 4000)
	for p: Person in sleepers:
		if not is_instance_valid(ps) or not ps.people.has(p.id) or p.activity != HumanPose.ACT_SLEEP:
			continue
		check(p.lie_resolved, "lying direction resolved")
		check(p.pose.w_lie > 0.9 or p.pose.root.basis.z.dot(Vector3.UP) > 0.5 or p.tier != 2, "lying (w_lie %.2f)" % p.pose.w_lie)
		var hips: Vector3 = p.pose.root * p.pose.hips_pos if p.tier == 2 else p.pose.crowd_root.origin
		check(absf(hips.y - p.pos.y) < 0.35, "body on the mattress top (%.2f vs %.2f)" % [hips.y, p.pos.y])
		break
	# Occupancy: people at home are reported per building.
	ps.flush_occupancy()
	var any_occ: bool = false
	for id: int in ps.people:
		var b: int = int((ps.people[id] as Person).place.get("building", 0))
		if b != 0 and not ps.occupants(b).is_empty():
			any_occ = true
	check(any_occ, "occupancy per building")
	await h.stop()


func _check_placement(h: SimWorldHarness, ps: PeopleSystem, counts: Array[int], bad: PackedStringArray) -> void:
	for id: int in ps.people:
		var p: Person = ps.people[id]
		if p.params == null or p.n == 0:
			continue
		if str(p.identity.get("name", "")) != "":
			counts[0] += 1
		var f: float = ps.floor_at(p, p.pos.x, p.pos.z, p.pos.y)
		if not p.indoors and p.activity == HumanPose.ACT_WALK:
			var th: float = h.world.terrain.height_at(p.pos.x, p.pos.z)
			if not is_nan(th):
				counts[1] += 1
				if absf(f - th) > 0.01:
					bad.append("outdoor floor %.3f vs terrain %.3f" % [f, th])
				if absf(p.pos.y - th) > 0.25:
					bad.append("core walkway %.2f m from terrain" % (p.pos.y - th))
		if p.indoors and (p.activity == HumanPose.ACT_IDLE or p.activity == HumanPose.ACT_WALK):
			counts[2] += 1
			# The reported feet height is on (or within a stair tread of) the floor we stand them on.
			if absf(p.pos.y - f) > 0.2:
				bad.append("indoor feet %.2f vs floor %.2f (%s)" % [p.pos.y, f, ps.describe(id).get("room")])
		if p.indoors and (p.activity == HumanPose.ACT_SIT or p.activity == HumanPose.ACT_WORK):
			counts[3] += 1
			var seat_h: float = p.pos.y - f
			if seat_h < 0.3 or seat_h > 0.6:
				bad.append("seat %.2f m above the floor" % seat_h)


func test_ipc_people_in_suburb() -> void:
	await _people_world("ipc")


func test_native_people_in_suburb() -> void:
	await _people_world("native")
