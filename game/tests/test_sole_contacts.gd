extends TestCase


func test_contacts_follow_support_and_recycle() -> void:
	var parent := Node3D.new()
	parent.transform = Transform3D(Basis(Vector3.UP, 0.7), Vector3(3, -2, 1))
	add(parent)
	var ground := SoleContacts.new()
	ground.setup(parent)
	var pose := HumanPose.new(BodyParams.from_identity(BodyParams.canonical("male")))
	pose.snap(Vector3.ZERO, 0.0)
	pose.activity = HumanPose.ACT_WALK
	var swing_height: float = 0.0
	var contact_count: int = 0
	for tick in 90:
		pose.pos.z += 1.4 / 60.0
		pose.update(1.0 / 60.0)
		ground.begin()
		ground.add(pose, 3.0)
		ground.finish()
		for i in 2:
			var d := ground.spots[i]
			var f := pose.feet[i]
			if f.planted:
				contact_count += 1
				check(d.visible and absf(d.global_position.y) < 0.04, "planted projection stays near floor")
				if f.pitch > 0.45:
					check(d.global_position.distance_to(pose.ball_world(i)) < 0.04, "contact rolls onto toe")
			else:
				swing_height = maxf(swing_height, d.global_position.y)
	check(contact_count > 50 and swing_height > 0.05, "lifting foot attenuates contact")
	ground.begin()
	for i in 12:
		ground.add(pose, 10.0)
	ground.finish()
	check_eq(ground.used, SoleContacts.PAIRS * 2, "fixed projector budget")
	check(ground.spots[-1].modulate.a < 1.0, "fade before distance cutoff")
	check_eq(parent.get_child_count(), SoleContacts.PAIRS * 2, "reuse the projectors")
	ground.begin()
	ground.add(pose, 30.0)
	pose.w_sit = 1.0
	ground.add(pose, 0.5)
	ground.finish()
	for d: Decal in ground.spots:
		check(not d.visible, "no stale contacts after tier or activity change")
