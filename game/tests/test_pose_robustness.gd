extends TestCase
## Verification-2 finding 6: the player's leg IK went NaN once and never
## recovered (10,930 "Basis [nan...] must be normalized" errors at
## human_pose.gd _solve_leg). Degenerate inputs must give a finite pose,
## and one non-finite input must not stick in the pose's frame-to-frame
## state or reach the player's physics body.


func _pose() -> HumanPose:
	var p := HumanPose.new(BodyParams.from_identity(BodyParams.canonical("male")))
	p.snap(Vector3.ZERO, 0.0)
	return p


## Every output and every piece of state carried to the next frame is finite.
static func pose_problem(p: HumanPose) -> String:
	for i: int in p.rot.size():
		if not p.rot[i].is_finite() or not p.rot[i].is_normalized():
			return "rot[%d] = %s" % [i, p.rot[i]]
	if not p.hips_pos.is_finite():
		return "hips %s" % p.hips_pos
	if not p.root.is_finite():
		return "root %s" % p.root
	for f: HumanPose.Foot in p.feet:
		if not (f.ankle.is_finite() and f.anchor.is_finite() and f.target.is_finite() and f.swing_from.is_finite() and is_finite(f.yaw) and is_finite(f.pitch) and is_finite(f.u)):
			return "foot ankle %s anchor %s yaw %f" % [f.ankle, f.anchor, f.yaw]
	for v: float in [p.speed, p.stride, p.phase, p.w_sit, p.w_lie, p.w_walk, p.w_run, p._pelvis_h, p._heading_s, p._look_yaw]:
		if not is_finite(v):
			return "state scalar %f" % v
	if not p._last_pos.is_finite():
		return "last pos %s" % p._last_pos
	return ""


## Solves one leg toward [param ank] and returns how far the foot joint of
## the forward-kinematics pose lands from it (m).
func _leg_error(p: HumanPose, ank: Vector3, foot_yaw: float) -> float:
	p.rot[HumanSkeleton.HIPS] = Quaternion.IDENTITY
	p._solve_leg(0, ank, foot_yaw, 0.0)
	var g: Array[Transform3D] = p.fk()
	return g[HumanSkeleton.L_FOOT].origin.distance_to(ank)


func test_leg_ik_degenerate_geometry() -> void:
	var p: HumanPose = _pose()
	p.hips_pos = Vector3(0.0, p.p.hip_y, 0.0)
	var hip: Vector3 = p.hips_pos + p.off[HumanSkeleton.L_UPPER_LEG]
	# Leg pointing exactly along the knee's pole (foot straight ahead, level):
	# the bend direction had no fallback and the bone bases collapsed to zero.
	for c: Array in [["straight ahead", Vector3(0, 0, 0.6), 0.0], ["straight back, foot turned", Vector3(0, 0, -0.6), PI], ["straight down", Vector3(0, -0.8, 0), 0.0], ["ahead, foot turned back", Vector3(0, 0, 0.6), PI]]:
		var err: float = _leg_error(p, hip + (c[1] as Vector3), c[2])
		check(err < 0.01, "%s: foot reaches the IK target (off %.3f m)" % [c[0], err])
		check(pose_problem(p) == "", "%s: %s" % [c[0], pose_problem(p)])
	# A body whose shin is longer than its thigh, ankle pulled in until the
	# thigh is perpendicular to the hip-ankle line (cos = 0 in the thigh's
	# front projection).
	p.l_thigh = 0.40
	p.l_shin = 0.45
	var d0: float = sqrt(p.l_shin * p.l_shin - p.l_thigh * p.l_thigh)
	for k: float in [1.0, 0.8, 1.2]:
		p.rot[HumanSkeleton.HIPS] = Quaternion.IDENTITY
		p._solve_leg(0, hip + Vector3(0, -d0 * k, 0), 0.0, 0.0)
		check(pose_problem(p) == "", "thigh perpendicular (x%.1f): %s" % [k, pose_problem(p)])
		var g: Array[Transform3D] = p.fk()
		# The thigh's front (kneecap side) turns continuously with flexion
		# about the knee hinge: front = hinge x thigh direction. The old
		# projection flipped it 180 degrees about the bone when the thigh
		# passed perpendicular, and collapsed it to zero exactly there.
		var gb: Basis = g[HumanSkeleton.L_UPPER_LEG].basis
		var u1: Vector3 = gb * p.rest_thigh_dir[0]
		var y_r: Vector3 = -p.rest_thigh_dir[0]
		var z_r: Vector3 = (Vector3.BACK - y_r * y_r.z).normalized()
		var front: Vector3 = gb * z_r
		var hinge: Vector3 = Vector3.DOWN.cross(Vector3.BACK)   # leg straight down, knee bending forward
		var want: Vector3 = hinge.cross(u1).normalized()
		check(front.dot(want) > 0.99, "thigh front follows the hinge (x%.1f): %s, want %s" % [k, front, want])


## One frame of non-finite input (player transform, view yaw, ground) must
## not stick: the outputs stay finite on that frame and the pose recovers.
func test_non_finite_input_does_not_stick() -> void:
	var cases: Dictionary = {
		"position": func(p: HumanPose) -> void: p.pos = Vector3(NAN, p.pos.y, p.pos.z),
		"heading": func(p: HumanPose) -> void: p.heading = NAN,
		"heading inf": func(p: HumanPose) -> void: p.heading = INF,
		"floor": func(p: HumanPose) -> void: p.floor_y = NAN,
		"crouch": func(p: HumanPose) -> void: p.crouch = NAN,
		"move dir": func(p: HumanPose) -> void: p.move_dir_override = Vector3(NAN, 0, NAN),
		"vertical speed (airborne)": func(p: HumanPose) -> void:
			p.airborne = true
			p.vertical_speed = NAN,
		"dt": func(p: HumanPose) -> void: pass,
	}
	for name: String in cases:
		var p: HumanPose = _pose()
		p.activity = HumanPose.ACT_WALK
		var worst: String = ""
		for i: int in 120:
			p.pos = Vector3(0.0, 0.0, 0.025 * i)
			p.heading = 0.0
			p.floor_y = 0.0
			p.crouch = 0.0
			p.airborne = false
			p.vertical_speed = 0.0
			p.move_dir_override = Vector3(0, 0, 1)
			if i == 40:
				(cases[name] as Callable).call(p)
			p.update(NAN if (name == "dt" and i == 40) else 1.0 / 60.0)
			var prob: String = pose_problem(p)
			if prob != "" and worst == "":
				worst = "frame %d: %s" % [i, prob]
		check(worst == "", "%s: non-finite pose (%s)" % [name, worst])
		check(p.root.origin.distance_to(Vector3(0.0, 0.0, 0.025 * 119)) < 0.5, "%s: the pose follows the body again (root %s)" % [name, p.root.origin])
		check(p.w_walk > 0.5, "%s: walking again after recovery (%.2f)" % [name, p.w_walk])


## Pose state that went non-finite anyway (any future cause) is reset on
## the next update instead of being carried forward.
func test_poisoned_state_is_reset() -> void:
	var p: HumanPose = _pose()
	p.activity = HumanPose.ACT_WALK
	for i: int in 20:
		p.pos = Vector3(0.0, 0.0, 0.025 * i)
		p.update(1.0 / 60.0)
	p._pelvis_h = NAN
	p.speed = NAN
	p.feet[0].anchor = Vector3(NAN, NAN, NAN)
	p._s[0] = NAN
	p.pos = Vector3(0.0, 0.0, 0.5)
	p.update(1.0 / 60.0)
	check_eq(pose_problem(p), "", "pose finite on the next update")
	check(p.stat_nonfinite_resets >= 1, "the reset is counted (%d)" % p.stat_nonfinite_resets)


## The player's physics body never keeps a non-finite position or velocity.
func test_player_rejects_non_finite_motion() -> void:
	InputSetup.register()
	var root3d := Node3D.new()
	add(root3d)
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(40, 1, 40)
	cs.shape = bs
	ground.add_child(cs)
	ground.position = Vector3(0, -0.5, 0)
	root3d.add_child(ground)
	var player := PlayerController.new()
	player.show_body = true
	root3d.add_child(player)
	player.teleport(Vector3(0, 0.05, 0), 0.0)
	await physics_frames(10)
	var good: Vector3 = player.global_position
	player.velocity = Vector3(NAN, NAN, NAN)
	await physics_frames(3)
	check(player.global_position.is_finite() and player.global_position.distance_to(good) < 0.5, "position kept finite: %s" % player.global_position)
	check(player.velocity.is_finite(), "velocity reset: %s" % player.velocity)
	player.yaw = NAN
	player.pitch = INF
	await physics_frames(2)
	await frames(2)
	check(is_finite(player.yaw) and is_finite(player.pitch), "view angles reset: %f %f" % [player.yaw, player.pitch])
	check(player.camera.global_transform.is_finite(), "camera finite")
	if player.body != null and player.body.pose != null:
		check_eq(pose_problem(player.body.pose), "", "player body pose finite")
	check(player.stat_nonfinite_resets >= 2, "resets counted (%d)" % player.stat_nonfinite_resets)


func test_stoop_keeps_the_head_near_level() -> void:
	const DT := 1.0 / 60.0
	const HEADING := 0.77
	for stoop: float in [0.0, 0.5, 1.0]:
		for activity: int in [HumanPose.ACT_IDLE, HumanPose.ACT_WALK]:
			var body := BodyParams.from_identity(BodyParams.canonical("male"))
			body.stoop = stoop
			var pose := HumanPose.new(body)
			pose.activity = activity
			pose.outdoors = true
			pose.snap(Vector3.ZERO, HEADING)
			var peak_pitch := 0.0
			var min_bend := INF
			# Let the posture settle, then sample a full second including
			# the roll of the pelvis and any spontaneous glances.
			for tick: int in 120:
				if activity == HumanPose.ACT_WALK:
					pose.pos += Basis(Vector3.UP, HEADING).z * 1.28 * DT
				pose.update(DT)
				if tick < 60:
					continue
				var joints := pose.fk()
				var head := (pose.root * joints[HumanSkeleton.HEAD]).basis.z
				var chest := (pose.root * joints[HumanSkeleton.CHEST]).basis.z
				peak_pitch = maxf(peak_pitch, absf(rad_to_deg(asin(head.y))))
				min_bend = minf(min_bend, -rad_to_deg(asin(chest.y)))
			var label := "stoop %.1f activity %d" % [stoop, activity]
			check(peak_pitch < 3.0, "%s head within 3 degrees of level, got %.2f" % [label, peak_pitch])
			check(min_bend >= 12.0 * stoop - 1.0, "%s retains chest bend, got %.2f degrees" % [label, min_bend])


func test_stooped_listener_follows_partner_elevation() -> void:
	const HEADING := 0.77
	var body := BodyParams.from_identity(BodyParams.canonical("female"))
	body.stoop = 1.0
	for seated: bool in [false, true]:
		for rise: float in [-0.39, 0.39]:
			var pose := HumanPose.new(body)
			pose.activity = HumanPose.ACT_TALK
			pose.seated_by_height = seated
			pose.snap(Vector3.UP * (0.46 if seated else 0.0), HEADING)
			pose.look_at_dir = Basis(Vector3.UP, HEADING) * Vector3(-0.43, rise, 1.25)
			pose.talk_phase = 0.92  # Listening after the nod.
			for tick: int in 60:
				pose.update(1.0 / 60.0)
			var head := (pose.root * pose.fk()[HumanSkeleton.HEAD]).basis
			var xy := Vector2(pose.attention.x, pose.attention.y) / HumanPose.EYE_RADIUS_UV
			var eyes := head * Vector3(xy.x, xy.y, sqrt(1.0 - xy.length_squared()))
			var error := rad_to_deg(eyes.angle_to(pose.look_at_dir))
			var label := "seated %s partner rise %.2f" % [seated, rise]
			check(head.z.y * signf(rise) > 0.1, "%s head turns toward the partner" % label)
			check(error < 1.0, "%s eye contact off by %.2f degrees" % [label, error])


class SlopingFloor extends RefCounted:
	var queries := 0
	var rise := 0.0

	func foot_ground(x: float, z: float, _hint: float) -> float:
		queries += 1
		return rise + 0.15 * x - 0.08 * z


func test_standing_samples_the_floor_only_for_real_steps() -> void:
	const DT := 1.0 / 60.0
	var p := _pose()
	var slope := SlopingFloor.new()
	p.ground = slope
	p.snap(Vector3.ZERO, 0.35)
	check_eq(slope.queries, 2, "snap places both feet")
	for activity: int in [HumanPose.ACT_IDLE, HumanPose.ACT_TALK]:
		p.activity = activity
		for tick: int in 60:
			p.update(DT)
	check_eq(slope.queries, 2, "planted feet need no candidate heights")
	# Displace one anchor enough to require a settling step, then
	# change the ground between takeoff and touchdown.
	var foot := p.feet[0]
	foot.anchor.z -= 0.30
	p.update(DT)
	check(foot.timed and not foot.planted, "drifting foot lifts")
	check_eq(slope.queries, 3, "sample only the selected target")
	var spot := Basis(Vector3.UP, p.heading) * Vector3(foot.side * p.p.hip_x * 1.12, 0.0, -0.015)
	spot.y = 0.15 * spot.x - 0.08 * spot.z + p.ankle_h
	check_eq(foot.target, spot, "target follows the slope")
	slope.rise = 0.025
	for tick: int in 24:
		p.update(DT)
	check(foot.planted, "settling step completes")
	check_eq(slope.queries, 4, "sample the floor again on landing")
	check_near(foot.anchor.y, spot.y + slope.rise, 0.000001, "contact uses current support")


class CountLegs extends HumanPose:
	var solves := 0

	func _solve_leg(side: int, ank: Vector3, foot_yaw: float, foot_pitch: float, release: float = 0.0) -> float:
		solves += 1
		return super(side, ank, foot_yaw, foot_pitch, release)


func test_resting_leg_reuse() -> void:
	var p := CountLegs.new(BodyParams.from_identity(BodyParams.canonical("male")))
	var fresh := _pose()
	for activity: int in [HumanPose.ACT_SIT, HumanPose.ACT_SLEEP, HumanPose.ACT_WORK]:
		for pose: HumanPose in [p, fresh]:
			pose.activity = activity
			pose.snap(Vector3(0.0, 0.44, 0.0), 0.2)
		p.solves = 0
		for tick: int in 60:
			for f: HumanPose.Foot in fresh.feet:
				f.rest_valid = false
			if tick == 30:
				p.rot[HumanSkeleton.L_UPPER_LEG] = Quaternion.IDENTITY
			for pose: HumanPose in [p, fresh]:
				pose.update(1.0 / 60.0)
			check(p.rot == fresh.rot, "resting rotations match fresh IK for activity %d at %d" % [activity, tick])
		check(p.solves <= 4, "stationary legs only need initial solves, got %d" % p.solves)
		# Leaving the seat must immediately restore both independent solves.
		p.solves = 0
		for pose: HumanPose in [p, fresh]:
			pose.activity = HumanPose.ACT_WALK
			pose.pos.y = pose.floor_y
			pose.pos.z += 0.025
			pose.update(1.0 / 60.0)
		check_eq(p.solves, 2, "both legs release on the first step")
		check(p.rot == fresh.rot, "rising rotations match fresh IK")
	# A repeated out-of-reach target still counts each time. A one-micron
	# shift must invalidate the result, as must a change in pitch.
	p.solves = 0
	var before := p.stat_ik_clamped
	var far := Vector3(0.09, -1.2, 0.4)
	p._resting_leg(0, far, 0.12, 0.18)
	p._resting_leg(0, far, 0.12, 0.18)
	p._resting_leg(0, far + Vector3.RIGHT * 0.000001, 0.12, 0.18)
	p._resting_leg(0, far + Vector3.RIGHT * 0.000001, 0.12, 0.19)
	check_eq(p.stat_ik_clamped - before, 4, "every clamp counted")
	check_eq(p.solves, 3, "only an exact repeat can bypass IK")


func test_seat_support_releases_at_half_weight() -> void:
	# One foot hangs over a lower step. Its reach must only affect the
	# pelvis while the legs are still supporting the body. A fifth of
	# the remaining sit blend makes 0.375 reach exactly half support.
	const STEP := 0.375
	var dt := log(1.25) / 3.5
	for weight: float in [STEP - 0.001, STEP, STEP + 0.001, 0.60]:
		var level := _pose()
		var low := _pose()
		for pose: HumanPose in [level, low]:
			pose.activity = HumanPose.ACT_SIT
			pose.snap(Vector3.UP * 0.44, 0.0)
			pose.w_sit = weight
			if weight == 0.60:
				pose.w_lie = 0.38  # Reclining reduces the effective seat weight.
		low.feet[0].anchor.y -= 0.24
		low.feet[0].ankle = low.feet[0].anchor
		level.update(dt)
		low.update(dt)
		var support := low.w_sit * (1.0 - low.w_lie)
		if weight == STEP:
			check_eq(support, 0.5, "fixture exercises exact half support")
		if support < 0.5:
			check(low._pelvis_h < level._pelvis_h - 0.05, "use ankle reach below half support")
		else:
			check_eq(low._pelvis_h, level._pelvis_h, "seat takes the load at half support")
			check_eq(low.hips_pos, level.hips_pos, "foot height cannot drag the seat down")
			# On rising, each planted ankle must take the current floor
			# height before it can constrain the pelvis.
			low.feet[0].anchor = level.feet[0].anchor
			for pose: HumanPose in [level, low]:
				pose.activity = HumanPose.ACT_IDLE
				pose.pos.y = 0.0
				pose.update(dt)
			check(low.w_sit < 0.5, "fixture crosses back to standing")
			check_eq(low._pelvis_h, level._pelvis_h, "standing reach uses the refreshed ankle")


func test_flat_support_keeps_the_ball_pivot() -> void:
	var pose := _pose()
	pose.activity = HumanPose.ACT_WALK
	for side: int in 2:
		var f := pose.feet[side]
		var lever := Vector3(f.side * pose.ball_vec.x, pose.ball_vec.y, pose.ball_vec.z)
		for yaw: float in [-1.3, 0.0, 0.7]:
			f.yaw = yaw
			var b := Basis(Vector3.UP, yaw)
			f.anchor = Vector3(0.23 * f.side, pose.ankle_h, -0.12)
			var ball := f.anchor + b * lever
			var hip := f.anchor + b * Vector3(0.0, pose.leg_len, -0.18)
			# A flat leading foot still uses the rounded ball position.
			f.pitch = 0.0
			f.ankle = Vector3.ZERO
			pose._stance_pose(f, hip)
			check_eq(f.pitch, 0.0, "leading heel stays down")
			check_eq(f.ankle, ball - b * lever, "flat ankle respects the planted ball")
			# Finish lowering an already raised heel even once it leads.
			f.pitch = 0.08
			pose._stance_pose(f, hip)
			check_eq(f.pitch, 0.04, "heel lowers gradually")
			check(pose.ball_world(side).distance_to(ball) < 0.000001, "keep the toe fixed on release")
			# A flat foot that is now behind the hip can still roll.
			f.pitch = 0.0
			pose._stance_pose(f, f.anchor + b * Vector3(0.0, pose.leg_len, 0.28))
			check(f.pitch > 0.0, "trailing foot rolls for reach")
