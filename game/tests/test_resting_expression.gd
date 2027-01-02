extends TestCase


func test_iris_and_socket_use_the_local_cheek() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(7, 12, false, Image.FORMAT_RGB8)
	var centre := Vector2i(3, 3)
	patch.fill(Color.BLACK)
	check_eq(Capture.iris_patch(patch, centre), Vector2.ZERO, "unlit cheek")
	patch.fill(Color8(100, 100, 100))
	patch.fill_rect(Rect2i(0, 2, 7, 3), Color8(50, 50, 50))
	patch.fill_rect(Rect2i(2, 2, 3, 3), Color8(30, 30, 30))
	patch.fill_rect(Rect2i(2, 3, 3, 1), Color8(20, 20, 28))
	var iris := Capture.iris_patch(patch, centre)
	check_near(iris.x, 0.23, 0.0001, "darker centre between lit corners")
	check_near(iris.y, 8.0 / 3.0, 0.0001, "blue reflection on one row")
	check_eq(Capture.dark_eye_pixels(patch, centre + Vector2i.DOWN), 9, "follow the darkest row")
	patch.fill_rect(Rect2i(0, 2, 7, 3), Color8(30, 30, 30))
	patch.fill_rect(Rect2i(0, 3, 7, 1), Color8(20, 20, 20))
	check_eq(Capture.iris_patch(patch, centre), Vector2.ZERO, "uniform shadow loses the iris")
	check_eq(Capture.dark_eye_pixels(patch, centre), 21, "pooled shadow fills the patch")


func test_iris_tint_tracks_colour_across_exposures() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(5, 5, false, Image.FORMAT_RGB8)
	var centre := Vector2i(2, 2)
	patch.fill(Color.BLACK)
	check_eq(Capture.iris_tint(patch, centre), 0.0, "unlit iris")
	for scale: int in [1, 2]:
		patch.fill_rect(Rect2i(1, 1, 3, 3), Color8(20 * scale, 20 * scale, 25 * scale))
		patch.set_pixelv(centre, Color.BLACK)
		check_near(Capture.iris_tint(patch, centre), 1.0 / 9.0, 0.0001, "same cast in a darker iris")


func test_eye_blue_shift_compares_the_core_with_its_surround() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(13, 11, false, Image.FORMAT_RGB8)
	var centre := Vector2i(6, 5)
	var eye := Rect2i(4, 4, 5, 3)
	patch.fill(Color.BLACK)
	check_eq(Capture.eye_blue_shift(patch, centre), 0.0, "no light")
	check_eq(Capture.red_share(patch, centre), 0.0, "unlit cheek")
	var warm := Color8(80, 80, 40)
	var cool := Color8(20, 20, 60)
	patch.fill(warm)
	patch.fill_rect(eye, Color8(20, 20, 10))
	check_near(Capture.eye_blue_shift(patch, centre), 0.0, 0.0001, "darker eye with the same hue")
	# Median overlap is 10 of 15 eye pixels. The remaining five join
	# 79 skin pixels in the surround. Sum each region before dividing.
	patch.fill_rect(eye, cool)
	check_near(Capture.red_share(patch, centre), 0.2, 0.0001, "red share in central 3×3")
	var blue := 800.0 / 2000.0 - 3460.0 / 16300.0
	check_near(Capture.eye_blue_shift(patch, centre), blue, 0.0001, "blue core in warmer skin")
	patch.fill(cool)
	patch.fill_rect(eye, warm)
	var amber := 700.0 / 2500.0 - 4940.0 / 8900.0
	check_near(Capture.eye_blue_shift(patch, centre), amber, 0.0001, "warm core in cooler skin")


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
	var parted := 0
	for person: int in 100:
		var face := HumanRig.resting_expression(person)
		low = low.min(face)
		high = high.max(face)
		# Strong lift begins halfway up the near shader's smile curve.
		var mouth := face.x * 2.0 - 1.0
		if mouth > 0.57:
			raised += 1
		if absf(mouth) < 0.4:
			relaxed += 1
		# Halfway up the resting shadow curve for lowered corners.
		if mouth < -0.61:
			parted += 1
	print("    100 residents, strong lift ", raised, ", relaxed ", relaxed, ", parted ", parted)
	for axis: int in 3:
		check(low[axis] >= 0.0 and high[axis] <= 1.0, "bounded controls")
		check(high[axis] - low[axis] > 0.75, "varied mouth, brow and left/right bias")
	check(raised >= 3 and raised < 25 and relaxed >= 40, "most passing faces avoid a strong smile")
	check(parted >= 3 and parted < 25, "only a minority get a pronounced central lip shadow")


func test_resting_lips_after_speech() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var rig := HumanRig.new()
	add(rig)
	var p := BodyParams.from_identity(Capture.RESIDENTS[2])
	var joints := HumanSkeleton.joints(p)
	var mesh := HumanMesh.to_mesh(HumanMesh.build(p))
	var skin := HumanSkeleton.make_skin(joints)
	# The frontal walker has lower corners. The redhead keeps a seal.
	for slot: int in [2, 0, 2]:
		p.seed = Capture.RESIDENTS[slot].appearance_seed
		rig.assign(slot + 1, p, mesh, skin, joints)
		var pose := HumanPose.new(p)
		pose.speech = Vector2(0.8, 0.5)
		rig.apply_pose(pose)
		var speech: Vector4 = rig.mesh_instance.get_instance_shader_parameter(&"speech")
		check_eq(speech, Vector4(0.8, 0.5, 0.0, 0.0), "mouth shape leaves speech intact")
		pose.speech = Vector2.ZERO
		rig.apply_pose(pose)
		var lip: Color = rig.mesh_instance.get_instance_shader_parameter(&"lip_col")
		var control := lip.a * 2.0 - 1.0
		check(control < -0.61 if slot == 2 else control > 0.0, "resting mouth follows the wearer")
		check_eq(rig.mesh_instance.get_instance_shader_parameter(&"speech"), Vector4.ZERO, "no lingering speech")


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
	pose.turn_blink = 1.0
	rig.apply_pose(pose)
	check_eq(rig.mesh_instance.get_instance_shader_parameter(&"speech"), Vector4(0, 0, 1, 1), "fully closed")
	pose.turn_blink = 0.375
	rig.apply_pose(pose)
	check_eq(rig.mesh_instance.get_instance_shader_parameter(&"speech"), Vector4(0, 0, -0.375, 1), "reopening")
	pose.speech = Vector2(0.25, 0.125)
	pose.attention.w = 0.5
	rig.apply_pose(pose)
	check_eq(rig.mesh_instance.get_instance_shader_parameter(&"speech"), Vector4(0.25, 0.125, -0.375, 0.5), "speech preserves reopening")
	pose.speech = Vector2.ZERO
	pose.turn_blink = 0.0
	pose.glance_release = -0.5
	rig.apply_pose(pose)
	pose.attention.w = 0.25
	rig.apply_pose(pose)
	check_eq(rig.mesh_instance.get_instance_shader_parameter(&"speech"), Vector4(0, 0, 0, 0.25), "returning gaze")
	rig.assign(6, p, mesh, skin, joints)
	check_eq(rig.mesh_instance.get_instance_shader_parameter(&"speech"), Vector4.ZERO, "new owner has neutral gaze")
	check_eq(rig.mesh_instance.get_instance_shader_parameter(&"attention"), Vector4.ZERO, "new owner has neutral cheeks")


func test_moving_iris_follows_the_pupil() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(15, 13, false, Image.FORMAT_RGB8)
	var centre := Vector2i(7, 4)
	patch.fill(Color.BLACK)
	check_eq(Capture.moving_iris(patch, centre), 0.0, "unlit cheek")
	for offset: int in [-2, 0, 1]:
		patch.fill(Color8(100, 100, 100))
		patch.fill_rect(Rect2i(0, 2, 15, 4), Color8(60, 60, 60))
		check_eq(Capture.moving_iris(patch, centre), 0.0, "lash without a pupil")
		patch.fill_rect(Rect2i(7 + offset, 3, 2, 2), Color8(35, 35, 35))
		check_near(Capture.moving_iris(patch, centre), 0.25, 0.001, "core against two flanks")


func test_outer_lid_light_follows_lash_and_side() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(7, 13, false, Image.FORMAT_RGB8)
	var centre := Vector2i(3, 4)
	patch.fill(Color.BLACK)
	check_eq(Capture.outer_lid_light(patch, centre, 1), 0.0, "unlit cheek")
	patch.fill(Color8(100, 100, 100))
	patch.fill_rect(Rect2i(0, 5, 7, 1), Color8(25, 25, 25))
	patch.fill_rect(Rect2i(0, 3, 2, 1), Color8(80, 80, 80))
	check_near(Capture.outer_lid_light(patch, centre, 1), 0.2, 0.001, "shifted lash")
	check_near(Capture.outer_lid_light(patch, centre, -1), -0.2, 0.001, "other temple")


func test_lower_lid_recovery_follows_the_moving_lash() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(7, 13, false, Image.FORMAT_RGB8)
	var centre := Vector2i(3, 4)
	for y: int in [3, 5]:
		patch.fill(Color8(100, 100, 100))
		patch.fill_rect(Rect2i(0, y, 7, 1), Color8(20, 20, 20))
		patch.fill_rect(Rect2i(0, y + 2, 7, 1), Color8(60, 60, 60))
		patch.fill_rect(Rect2i(0, y + 3, 7, 1), Color8(80, 80, 80))
		var eye := Capture._eye_row(patch, centre)
		check_near(Capture.lower_lid_shadow(patch, eye).x, 0.50, 0.001, "upper margin")
		check_near(Capture.lower_lid_shadow(patch, eye, 3).x, 0.25, 0.001, "recovery before cheek")


func test_eye_spread_tracks_lash_beyond_a_shifted_iris() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(7, 13, false, Image.FORMAT_RGB8)
	var centre := Vector2i(3, 4)
	patch.fill(Color8(100, 100, 100))
	check_eq(Capture.eye_spread(patch, centre), 0.0, "flat skin")
	patch.fill_rect(Rect2i(0, 4, 7, 3), Color8(80, 80, 80))
	patch.set_pixel(4, 5, Color.BLACK)
	check_eq(Capture.eye_spread(patch, centre), 0.0, "pin against broad shadow")
	patch.set_pixel(2, 5, Color.BLACK)
	check_near(Capture.eye_spread(patch, centre), 1.0, 0.001, "two dark columns")


func test_diagonal_temple_seam_follows_the_darker_flank() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(17, 9, false, Image.FORMAT_RGB8)
	var start := Vector2i(11, 0)
	patch.fill(Color8(140, 140, 140))
	for row: int in 9:
		var x := start.x - roundi(0.6 * row)
		patch.fill_rect(Rect2i(0, row, x, 1), Color8(100, 100, 100))
		if row >= 4:
			patch.fill_rect(Rect2i(x, row, 2, 1), Color8(75, 75, 75))
	check_near(Capture.temple_seam(patch, start), 0.25, 0.001, "five coherent rows")
