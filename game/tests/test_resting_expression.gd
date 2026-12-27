extends TestCase


func test_pooled_resting_expression() -> void:
	var rig := HumanRig.new()
	add(rig)
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	var joints := HumanSkeleton.joints(p)
	var mesh := HumanMesh.to_mesh(HumanMesh.build(p))
	var skin := HumanSkeleton.make_skin(joints)
	# Hold geometry and colours fixed. Reassign a single pooled rig across
	# the five-metre fixture and then return to its original occupant.
	for person: int in [52, 51, 43, 442, 119, 52]:
		p.seed = person
		rig.assign(person, p, mesh, skin, joints)
		var lips: Color = rig.mesh_instance.get_instance_shader_parameter(&"lip_col")
		var iris: Color = rig.mesh_instance.get_instance_shader_parameter(&"iris_col")
		var frame: Color = rig.mesh_instance.get_instance_shader_parameter(&"frame_col")
		check(Color(lips, 1.0) == p.lip_tint and Color(iris, 1.0) == p.iris_color, "preserve facial colours")
		check_vec_near(Vector3(lips.a, iris.a, frame.a), HumanRig.resting_expression(person), 0.00001, "new owner sets all controls")


func test_resting_expression_range() -> void:
	var low := Vector3.ONE
	var high := Vector3.ZERO
	var raised := 0
	var relaxed := 0
	for person: int in 100:
		var face := HumanRig.resting_expression(person)
		low = low.min(face)
		high = high.max(face)
		# Strong lift begins halfway up the near shader's smile curve.
		if face.x * 2.0 - 1.0 > 0.57:
			raised += 1
		if absf(face.x * 2.0 - 1.0) < 0.4:
			relaxed += 1
	print("    100 residents, strong lift ", raised, ", relaxed ", relaxed)
	for axis: int in 3:
		check(low[axis] >= 0.0 and high[axis] <= 1.0, "bounded controls")
		check(high[axis] - low[axis] > 0.75, "varied mouth, brow and left/right bias")
	check(raised >= 3 and raised < 25 and relaxed >= 40, "most passing faces avoid a strong smile")


func test_reused_rig_releases_cheek_and_preserves_blink() -> void:
	var rig := HumanRig.new()
	add(rig)
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	var joints := HumanSkeleton.joints(p)
	var mesh := HumanMesh.to_mesh(HumanMesh.build(p))
	var skin := HumanSkeleton.make_skin(joints)
	rig.assign(5, p, mesh, skin, joints)
	var pose := HumanPose.new(p)
	pose.turn_blink = 0.625
	pose.attention = Vector4(0.01, -0.02, 0.125, 1.0)
	for amount: float in [0.75, -0.25, 0.0]:
		pose.glance_release = amount
		rig.apply_pose(pose)
		var controls: Vector4 = rig.mesh_instance.get_instance_shader_parameter(&"speech")
		var gaze: Vector4 = rig.mesh_instance.get_instance_shader_parameter(&"attention")
		check_eq(controls, Vector4(0, 0, 0.625, 1), "blink and gaze weight persist")
		check_eq(gaze, Vector4(0.01, -0.02, 0.125, amount), "cheek can move with pupils held")
	pose.turn_blink = 0.0
	pose.glance_release = -0.5
	rig.apply_pose(pose)
	pose.attention.w = 0.25
	rig.apply_pose(pose)
	check_eq(rig.mesh_instance.get_instance_shader_parameter(&"speech"), Vector4(0, 0, 0, 0.25), "returning gaze")
	rig.assign(6, p, mesh, skin, joints)
	check_eq(rig.mesh_instance.get_instance_shader_parameter(&"speech"), Vector4.ZERO, "new owner has neutral gaze")
	check_eq(rig.mesh_instance.get_instance_shader_parameter(&"attention"), Vector4.ZERO, "new owner has neutral cheeks")
