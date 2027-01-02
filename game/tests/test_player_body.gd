extends TestCase
## The player's procedural body: walk / run / crouch / jump animation driven
## by the rig's motion, visibility per camera mode.


func test_player_body_animation() -> void:
	InputSetup.register()
	var root3d := Node3D.new()
	add(root3d)
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(80, 1, 80)
	cs.shape = bs
	ground.add_child(cs)
	ground.position = Vector3(0, -0.5, 0)
	root3d.add_child(ground)
	var player := PlayerController.new()
	root3d.add_child(player)
	player.teleport(Vector3(0, 0.05, 0), 0.0)
	player.set_mode(PlayerController.CameraMode.THIRD_PERSON)
	await physics_frames(10)
	var body: PlayerBody = player.body
	await SimHarness.wait_until(self, func() -> bool: return body.is_ready(), 20000)
	check(body != null and body.rig.visible, "third person shows the body")
	check(body.rig.mesh_instance.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "body casts shadows")
	# Walk forward: walk cycle at the player's speed, body follows the rig.
	Input.action_press("move_forward")
	await physics_frames(30)
	var steps: int = 0
	var was: bool = true
	var worst_follow: float = 0.0
	var start_z: float = player.global_position.z
	for i: int in 120:
		await tree.physics_frame
		await tree.process_frame
		var f: HumanPose.Foot = body.pose.feet[0]
		if f.planted and not was:
			steps += 1
		was = f.planted
		worst_follow = maxf(worst_follow, Vector2(body.pose.root.origin.x - player.global_position.x, body.pose.root.origin.z - player.global_position.z).length())
	var dist: float = start_z - player.global_position.z
	check(body.pose.w_walk > 0.8, "walking blend %.2f" % body.pose.w_walk)
	check(steps >= 1, "left foot planted %d times while walking %.2f m" % [steps, dist])
	check(worst_follow < 0.3, "body stays on the rig (%.2f m)" % worst_follow)
	# Run: running blend.
	Input.action_press("sprint")
	await physics_frames(60)
	for i: int in 30:
		await tree.process_frame
	check(body.pose.w_run > 0.5, "running blend %.2f at %.1f m/s" % [body.pose.w_run, body.pose.speed])
	Input.action_release("sprint")
	Input.action_release("move_forward")
	await physics_frames(60)
	for i: int in 30:
		await tree.process_frame
	# Crouch lowers the pelvis.
	var stand_h: float = body.pose.hips_pos.y
	Input.action_press("crouch")
	await physics_frames(40)
	for i: int in 30:
		await tree.process_frame
	check(body.pose.hips_pos.y < stand_h - 0.2, "crouch lowers hips %.2f -> %.2f" % [stand_h, body.pose.hips_pos.y])
	Input.action_release("crouch")
	await physics_frames(40)
	# Jump: a short push off the toes, then feet tucked above the ground.
	Input.action_press("jump")
	await physics_frames(2)
	Input.action_release("jump")
	var air_seen: bool = false
	for i: int in 40:
		await tree.physics_frame
		await tree.process_frame
		if body.pose.airborne and player.global_position.y > 0.5:
			air_seen = true
			check(body.pose.feet[0].ankle.y > 0.15 and body.pose.feet[1].ankle.y > 0.15, "feet off the ground in the air (%.2f, %.2f m)" % [body.pose.feet[0].ankle.y, body.pose.feet[1].ankle.y])
			break
	check(air_seen, "airborne pose while jumping")
	await physics_frames(90)
	for i: int in 10:
		await tree.process_frame
	check(body.pose.feet[0].planted and body.pose.feet[1].planted, "feet planted after landing")
	# First person: shadow only; free flight: hidden.
	player.set_mode(PlayerController.CameraMode.FIRST_PERSON)
	check(body.rig.mesh_instance.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY, "first person: shadow only")
	player.set_mode(PlayerController.CameraMode.FREE_FLIGHT)
	check(not body.rig.visible, "free flight hides the body")
