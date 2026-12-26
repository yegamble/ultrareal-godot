extends TestCase


# Compare the arm sockets in chest space, removing whole-body sway and yaw.
static func _sockets(pose: HumanPose) -> Vector3:
	var g := pose.fk()
	var local := g[HumanSkeleton.CHEST].affine_inverse()
	var l: Vector3 = local * g[HumanSkeleton.L_UPPER_ARM].origin
	var r: Vector3 = local * g[HumanSkeleton.R_UPPER_ARM].origin
	return Vector3(l.y - r.y, l.z - r.z, (l.y + r.y) * 0.5)


func test_relaxed_shoulder_variation() -> void:
	# Same skeleton in each case. Only the seed driving carriage changes.
	var low := Vector3.INF
	var high := -Vector3.INF
	for seed_id: int in 24:
		var p := BodyParams.from_identity(BodyParams.canonical("male"))
		p.seed = seed_id
		p.bag = BodyParams.Bag.NONE
		var pose := HumanPose.new(p)
		pose.snap(Vector3.ZERO, 0.0)
		for tick: int in 30:
			pose.update(1.0 / 30.0)
		var point := _sockets(pose)
		low = low.min(point)
		high = high.max(point)
	print("    L-R %.1f to %.1f mm, mean height range %.1f mm" % [low.x * 1000, high.x * 1000, (high.z - low.z) * 1000])
	check(low.x < -0.012 and high.x > 0.010, "either shoulder can hang lower at rest")
	check(maxf(-low.x, high.x) < 0.04, "avoid an exaggerated resting tilt")
	check(high.z - low.z > 0.010, "vary total shoulder drop independently of tilt")


func test_shoulder_travel_under_load() -> void:
	var ranges := PackedFloat32Array()
	for bag: int in [BodyParams.Bag.NONE, BodyParams.Bag.PACK]:
		var p := BodyParams.from_identity(BodyParams.canonical("female"))
		p.bag = bag
		var pose := HumanPose.new(p)
		pose.snap(Vector3.ZERO, 0.0)
		pose.activity = HumanPose.ACT_WALK
		pose.outdoors = true
		var low := Vector3.INF
		var high := -Vector3.INF
		for tick: int in 180:
			pose.pos.z += 1.28 / 60.0
			pose.update(1.0 / 60.0)
			if tick >= 60:
				var point := _sockets(pose)
				low = low.min(point)
				high = high.max(point)
		var travel := high - low
		print("    bag %d L-R vertical %.1f, fore-aft %.1f mm" % [bag, travel.x * 1000, travel.y * 1000])
		ranges.append(travel.y)
		check(travel.x > 0.001 and travel.x < 0.025, "small change in slope over a step")
	check(ranges[0] > 0.012 and ranges[0] < 0.035, "clavicles advance and retreat over a step")
	check(ranges[1] > 0.001 and ranges[1] < ranges[0] * 0.5, "pack steadies both shoulders")


func test_free_elbow_lead() -> void:
	# Hold the swing midpoint to separate habitual bend from step phase.
	for seed_id: int in [43, 173]:
		var p := BodyParams.from_identity(BodyParams.canonical("male"))
		p.seed = seed_id
		p.bag = BodyParams.Bag.NONE
		var pose := HumanPose.new(p)
		pose.snap(Vector3.ZERO, 0.0)
		pose.activity = HumanPose.ACT_WALK
		pose.outdoors = true
		pose.speed = 1.28
		pose.w_walk = 1.0
		pose.phase = 0.25
		for tick: int in 30:
			pose._upper_body(1.0 / 30.0)
		var g := pose.fk()
		var local := g[HumanSkeleton.CHEST].affine_inverse()
		var lead := (local * g[HumanSkeleton.L_HAND].origin).z - (local * g[HumanSkeleton.R_HAND].origin).z
		pose.phase += 0.35 / TAU  # crowd arm lag
		var word := int(pose._crowd_arms(0.0))
		var delta := float(((word >> 6) & 63) - ((word >> 18) & 63)) / 24.0
		print("    seed %d L-R wrist depth %.1f mm, crowd elbow bend %.1f degrees" % [seed_id, lead * 1000, rad_to_deg(delta)])
		check(absf(lead) > 0.035 and absf(lead) < 0.13, "one relaxed wrist falls farther forward")
		check(lead * delta > 0.0 and absf(delta) >= 0.08, "same side leads in both tiers")
		check((lead > 0.0) == (seed_id == 173), "vary the leading side")
