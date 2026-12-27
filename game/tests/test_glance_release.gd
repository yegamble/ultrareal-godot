extends TestCase

const Capture = preload("res://devtools/people_five_metres.gd")


func _walker(slot: int = 0) -> HumanPose:
	var pose := HumanPose.new(BodyParams.from_identity(Capture.AGE_CAST[slot]))
	pose.activity = HumanPose.ACT_WALK
	pose.outdoors = true
	pose.reported_speed = 1.28
	pose.snap(Vector3.ZERO, 0.0)
	return pose


func _advance(pose: HumanPose, steps: int, hz: int = 60) -> void:
	for i: int in steps:
		pose.pos.z += 1.28 / hz
		pose.update(1.0 / hz)


func test_delayed_release_at_two_rates() -> void:
	var fast := _walker()
	var slow := _walker()
	var last := 0.0
	for tick: int in 81:
		_advance(fast, 2)
		_advance(slow, 1, 30)
		check_near(slow.glance_release, fast.glance_release, 0.0001, "same elapsed time")
		check(fast.speech == Vector2.ZERO and fast.rot[HumanSkeleton.JAW] == Quaternion.IDENTITY, "silent glance")
		check(absf(fast.glance_release - last) < 0.25, "no step at acquisition or release")
		last = fast.glance_release
		if tick == 51:
			check(fast.attention.x > 0.0 and last == 0.0, "eyes move before cheek")
		if tick == 60:
			check(fast._look_yaw > 0.0 and last > 0.7 and last <= 1.0, "near-side release")
	check(last == 0.0 and fast._look_target > 0.0, "settles while the head still looks aside")


func test_resident_and_direction_variation() -> void:
	var quiet := _walker(2)
	var neutral := _walker(1)
	var opposite := _walker()
	# Align first events for the two controls and the red walker's third
	# outward glance. Keep the actual event targets and durations.
	opposite._look_index = 4
	for pose: HumanPose in [quiet, neutral, opposite]:
		pose._look_timer = 0.5075
		_advance(pose, 50)
	check(quiet._look_yaw > 0.0 and quiet.glance_release > 0.0 and quiet.glance_release < 0.25, "quieter large glance")
	check(neutral._look_yaw > 0.0 and neutral.glance_release == 0.0, "neutral control")
	check(opposite._look_yaw < 0.0 and opposite.glance_release < -0.7 and opposite.glance_release >= -1.0, "opposite side")
	_advance(opposite, 18)
	check(opposite._look_target == 0.0 and opposite.glance_release == 0.0, "short glance has no return pulse")


func test_steering_can_override_the_glance() -> void:
	var pose := _walker()
	pose._look_timer = 0.5075
	_advance(pose, 35)
	var opposing := 0
	for tick: int in 30:
		# Round a corner in the opposite direction as the glance starts.
		pose.heading = -minf(1.57, 0.08 * tick)
		pose.pos += Vector3(sin(pose.heading), 0, cos(pose.heading)) * (1.28 / 60.0)
		pose.update(1.0 / 60.0)
		if pose._look_yaw < -0.05 and pose._look_target > 0.7:
			opposing += 1
			check(pose.glance_release == 0.0, "no lift opposite a sustained head turn")
	check(opposing >= 6, "the corner overrules the spontaneous glance")


func test_interruptions_do_not_replay() -> void:
	for reason: String in ["snap", "idle", "speech", "target", "crowd"]:
		var pose := _walker()
		pose._look_timer = 0.5075
		_advance(pose, 50)
		check(pose.glance_release > 0.7, "active before " + reason)
		match reason:
			"snap":
				pose.snap(pose.pos, pose.heading)
			"idle":
				pose.activity = HumanPose.ACT_IDLE
				_advance(pose, 1)
			"speech":
				pose.activity = HumanPose.ACT_TALK
				pose.talk_phase = 0.1
				_advance(pose, 1)
				check(pose.speech != Vector2.ZERO, "speech owns articulation")
			"target":
				pose.look_at_dir = Vector3.RIGHT
				_advance(pose, 1)
			"crowd":
				pose.update_crowd(1.0 / 60.0)
		var fading := reason in ["idle", "target"]
		if fading:
			check(pose.glance_release > 0.5, "no abrupt change on " + reason)
		else:
			check(pose.glance_release == 0.0, "clear on " + reason)
		pose.activity = HumanPose.ACT_WALK
		pose.talk_phase = -1.0
		pose.look_at_dir = Vector3.ZERO
		for tick: int in 10:
			var previous := pose.glance_release
			_advance(pose, 1)
			check(pose.glance_release <= previous, "no rebound after " + reason)
		check(pose.glance_release == 0.0, "no replay after " + reason)
