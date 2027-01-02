extends TestCase
## Procedural people: identity -> body, mesh validity, gait (foot sliding,
## cadence), pose selection per activity, snapshot interpolation, pooling,
## occupancy, inspect readout, collision reactions, CPU cost.

const FrameTime = preload("res://tests/test_sim_frametime.gd")


static func _ident(id: int, sex: int, age: int, height: float, build: int = 128, hair: int = 0, flags: int = 0) -> Dictionary:
	return {"id": id, "sex": sex, "age_years": age, "occupation": 2, "build": build, "skin": 100, "hair_color": 1, "hair_style": hair,
		"flags": flags, "height_m": height, "appearance_seed": id * 7919, "top_rgb": Color(0.3, 0.3, 0.5), "bottom_rgb": Color(0.2, 0.2, 0.2), "name": "P%d" % id}


func test_identity_drives_proportions() -> void:
	var man := BodyParams.from_identity(_ident(1, 1, 35, 1.8, 128))
	var woman := BodyParams.from_identity(_ident(2, 0, 35, 1.65, 128))
	var child := BodyParams.from_identity(_ident(3, 1, 6, 1.15, 128))
	var heavy := BodyParams.from_identity(_ident(4, 1, 35, 1.8, 250))
	var slim := BodyParams.from_identity(_ident(5, 1, 35, 1.8, 5))
	var elder := BodyParams.from_identity(_ident(6, 0, 80, 1.6, 128))
	check(child.head_h / child.height > man.head_h / man.height + 0.025, "child head ratio %.3f > adult %.3f" % [child.head_h / child.height, man.head_h / man.height])
	check(child.hip_y / child.height < man.hip_y / man.height - 0.04, "child legs shorter relative to height")
	check(woman.shoulder_half / woman.height < man.shoulder_half / man.height, "female shoulders narrower (relative)")
	check(woman.hip_half_w / woman.height > man.hip_half_w / man.height, "female hips wider (relative)")
	check(woman.bust > 0.0 and man.bust == 0.0, "bust only for women")
	check(heavy.waist_half_w > slim.waist_half_w * 1.25, "build widens the waist: %.3f vs %.3f" % [heavy.waist_half_w, slim.waist_half_w])
	check(elder.stoop > 0.3 and man.stoop == 0.0, "elderly stoop")
	check_near(man.head_h / man.height, 0.13, 0.01, "adult head ~1/7.5 of stature")
	# Beard only on adult men; glasses from flags.
	check(not BodyParams.from_identity(_ident(7, 0, 30, 1.6, 128, 0, 2)).beard, "no beard on women")
	check(BodyParams.from_identity(_ident(8, 1, 30, 1.8, 128, 0, 3)).glasses, "glasses flag")
	# Deterministic per appearance seed.
	var a := BodyParams.from_identity(_ident(9, 0, 30, 1.7))
	var b := BodyParams.from_identity(_ident(9, 0, 30, 1.7))
	check(a.skin_color == b.skin_color and a.sleeve == b.sleeve and a.head_w == b.head_w, "same identity -> same body")


func test_mesh_valid_and_sized() -> void:
	var kinds: Array[Dictionary] = [_ident(1, 1, 35, 1.8, 128, 0, 2), _ident(2, 0, 30, 1.62, 90, 2, 1), _ident(3, 0, 4, 1.0, 120, 4), _ident(4, 1, 70, 1.72, 220, 3), _ident(5, 1, 15, 1.7, 60, 5)]
	for d: Dictionary in kinds:
		var p := BodyParams.from_identity(d)
		var arr: Array = HumanMesh.build(p)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
		var w: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		check(v.size() > 3000 and v.size() < 14000, "vertex count %d" % v.size())
		check(bones.size() == v.size() * 4 and w.size() == v.size() * 4, "4 influences per vertex")
		var bad_w: int = 0
		var bad_b: int = 0
		var lo := Vector3(INF, INF, INF)
		var hi := Vector3(-INF, -INF, -INF)
		for i: int in v.size():
			var s: float = w[i * 4] + w[i * 4 + 1] + w[i * 4 + 2] + w[i * 4 + 3]
			if absf(s - 1.0) > 1e-3:
				bad_w += 1
			for k: int in 4:
				if bones[i * 4 + k] < 0 or bones[i * 4 + k] >= HumanSkeleton.BONE_COUNT:
					bad_b += 1
			if not v[i].is_finite() or absf(nrm[i].length() - 1.0) > 1e-3:
				bad_w += 1
			lo = lo.min(v[i])
			hi = hi.max(v[i])
		check_eq(bad_w, 0, "weights sum to 1, finite positions, unit normals")
		check_eq(bad_b, 0, "bone indices in range")
		var oob: int = 0
		for i: int in idx:
			if i < 0 or i >= v.size():
				oob += 1
		check(oob == 0 and idx.size() % 3 == 0, "index buffer valid")
		check_near(lo.y, 0.0, 0.012, "soles on y = 0 (%s)" % str(d["id"]))
		var top: float = hi.y
		check(top >= p.height - 0.005 and top <= p.height + 0.06, "top of head/hair %.3f for height %.3f" % [top, p.height])
		check(hi.z > 0.05 and lo.z < -0.05, "has depth")
	# Crowd templates carry limb segments and colour.
	var t: Array = HumanMesh.build(BodyParams.from_identity(BodyParams.canonical("male")), true)
	check((t[Mesh.ARRAY_CUSTOM1] as PackedFloat32Array).size() == (t[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() * 4, "template CUSTOM1 per vertex")
	check((t[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() < 2600, "crowd template is low-poly: %d" % (t[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())


## Walks a pose along a path and returns [max stance slide (m), steps/s, ik clamps].
func _walk(p: BodyParams, speed: float, turn_radius: float, seconds: float) -> Array:
	var pose := HumanPose.new(p)
	pose.floor_y = 0.0
	pose.snap(Vector3.ZERO, 0.0)
	var dt: float = 1.0 / 60.0
	var heading: float = 0.0
	var pos := Vector3.ZERO
	var anchor: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var planted_frames: Array[int] = [0, 0]
	var worst: float = 0.0
	var steps: int = 0
	var was_planted: Array[bool] = [true, true]
	var frames: int = int(seconds / dt)
	for i: int in frames:
		if turn_radius > 0.0:
			heading += speed * dt / turn_radius
		pos += Vector3(sin(heading), 0.0, cos(heading)) * speed * dt
		pose.pos = pos
		pose.heading = heading
		pose.activity = HumanPose.ACT_WALK
		pose.update(dt)
		if i < 120:
			continue
		var g: Array[Transform3D] = pose.fk()
		for side: int in 2:
			var f: HumanPose.Foot = pose.feet[side]
			var toes: int = HumanSkeleton.L_TOES if side == 0 else HumanSkeleton.R_TOES
			var ball: Vector3 = pose.root * g[toes].origin
			if f.planted:
				if not was_planted[side]:
					steps += 1
					planted_frames[side] = 0
				if planted_frames[side] == 2:
					anchor[side] = ball
				elif planted_frames[side] > 2:
					worst = maxf(worst, Vector2(ball.x - anchor[side].x, ball.z - anchor[side].z).length())
				planted_frames[side] += 1
			was_planted[side] = f.planted
	var t: float = float(frames - 120) * dt
	return [worst, float(steps) / t, pose.stat_ik_clamped]


func test_gait_feet_do_not_slide() -> void:
	var people: Array[BodyParams] = [BodyParams.from_identity(BodyParams.canonical("male")), BodyParams.from_identity(BodyParams.canonical("female")),
		BodyParams.from_identity(BodyParams.canonical("child")), BodyParams.from_identity(BodyParams.canonical("elder"))]
	var report := PackedStringArray()
	for p: BodyParams in people:
		var speeds: Array[float] = [0.9, 1.15, 1.3]
		if p.age >= 13.0:
			speeds.append(1.7)
		for v: float in speeds:
			var r: Array = _walk(p, v, 0.0, 8.0)
			report.append("%.2fm %.2fm/s: slide %.1f mm, %.2f steps/s" % [p.height, v, float(r[0]) * 1000.0, float(r[1])])
			check(float(r[0]) < 0.02, "straight walk h=%.2f v=%.2f: stance foot slides %.1f mm (< 20)" % [p.height, v, float(r[0]) * 1000.0])
			check(float(r[1]) > 1.3 and float(r[1]) < 3.4, "cadence %.2f steps/s plausible" % float(r[1]))
		var rt: Array = _walk(p, 1.3, 5.0, 10.0)
		report.append("%.2fm turning r=5 m: slide %.1f mm" % [p.height, float(rt[0]) * 1000.0])
		check(float(rt[0]) < 0.03, "turning walk (r = 5 m): slide %.1f mm (< 30)" % (float(rt[0]) * 1000.0))
	# Adult at 1.4 m/s: cadence close to measured walking (~1.8-2.1 steps/s).
	var adult: Array = _walk(people[0], 1.4, 0.0, 8.0)
	check(float(adult[1]) > 1.7 and float(adult[1]) < 2.25, "adult cadence at 1.4 m/s: %.2f steps/s" % float(adult[1]))
	print("    " + "\n    ".join(report))


## World-space contacts expire while the analytic crowd gait advances.
## Validate the FK joints on the first near frame as well as subsequent
## frames. A clamped solver can keep bone lengths correct while leaving
## the entire supporting leg nearly horizontal.
func test_walk_after_crowd_at_slow_and_normal_rates() -> void:
	for label: String in ["male", "child", "elder"]:
		var speed: float = 1.15 if label == "child" else 1.4
		for hz: int in [60, 10, 5, 2]:
			var pose := HumanPose.new(BodyParams.from_identity(BodyParams.canonical(label)))
			pose.activity = HumanPose.ACT_WALK
			pose.floor_y = 1.25
			pose.snap(Vector3.UP * pose.floor_y, 0.0)
			for i: int in 60:
				pose.pos.z += speed / 30.0
				pose.update(1.0 / 30.0)
			for i: int in 240:
				pose.pos.z += speed / 30.0
				pose.update_crowd(1.0 / 30.0)
			var dt: float = 1.0 / hz
			var phase: float = pose.phase
			var clamps: int = pose.stat_ik_clamped
			var unsupported: int = 0
			var contact_error: float = 0.0
			var length_error: float = 0.0
			var ankle_error: float = 0.0
			var hip_velocity: float = 0.0
			var hip_height: float = 0.0
			for i: int in hz * 3:
				pose.pos.z += speed * dt
				pose.update(dt)
				if i == 0:
					check(pose.phase > phase, "promotion preserves stride phase")
				else:
					hip_velocity = maxf(hip_velocity, absf(pose.hips_pos.y - hip_height) / dt)
				hip_height = pose.hips_pos.y
				var g: Array[Transform3D] = pose.fk()
				if not pose.feet[0].planted and not pose.feet[1].planted:
					unsupported += 1
				for side: int in 2:
					var f: HumanPose.Foot = pose.feet[side]
					var thigh: int = HumanSkeleton.L_UPPER_LEG if side == 0 else HumanSkeleton.R_UPPER_LEG
					var shin: int = HumanSkeleton.L_LOWER_LEG if side == 0 else HumanSkeleton.R_LOWER_LEG
					var foot: int = HumanSkeleton.L_FOOT if side == 0 else HumanSkeleton.R_FOOT
					var toes: int = HumanSkeleton.L_TOES if side == 0 else HumanSkeleton.R_TOES
					var hip: Vector3 = pose.root * g[thigh].origin
					var knee: Vector3 = pose.root * g[shin].origin
					var ankle: Vector3 = pose.root * g[foot].origin
					length_error = maxf(length_error, absf(hip.distance_to(knee) - pose.l_thigh))
					length_error = maxf(length_error, absf(knee.distance_to(ankle) - pose.l_shin))
					ankle_error = maxf(ankle_error, ankle.distance_to(f.ankle))
					if f.planted:
						var ball: Vector3 = pose.root * g[toes].origin
						contact_error = maxf(contact_error, ball.distance_to(pose.ball_world(side)))
						if f.pitch < 0.0:   # rolling down over the heel
							var heel := Vector3(0.0, -pose.ankle_h, -pose.p.heel_back - 0.008 * pose.p.foot_len / 0.26)
							contact_error = maxf(contact_error, absf((pose.root * g[foot] * heel).y - pose.floor_y))
							continue
						contact_error = maxf(contact_error, absf(ball.y - pose.floor_y - pose.joints[toes].y))
						if ankle.z > hip.z:
							contact_error = maxf(contact_error, absf(ankle.y - pose.floor_y - pose.ankle_h))
			var tag: String = "%s at %d Hz" % [label, hz]
			check_near(pose.speed, speed, 0.02, tag + " keeps the sampled speed")
			check_eq(unsupported, 0, tag + " has support on every frame")
			check_eq(pose.stat_ik_clamped, clamps, tag + " all ankle targets reachable")
			check_eq(pose.stat_nonfinite_resets, 0, tag + " finite gait")
			check(length_error < 0.00005, tag + " fixed thigh and shin lengths")
			check(ankle_error < 0.002, tag + " ankles reach targets")
			check(contact_error < 0.002, "%s planted toe / leading heel error %.2f mm" % [tag, contact_error * 1000.0])
			check(hip_velocity < 0.8, "%s hip vertical velocity %.2f m/s" % [tag, hip_velocity])


# Decode the submitted leg as in human_crowd.gdshader::seg_xf. The two
# legs share YZ pivots on this straight walk. Track a fixed point at the
# ball for slide, but use every shoe vertex for ground clearance.
class CrowdFoot:
	var points := PackedVector3Array()
	var planted_z := INF
	var slide := 0.0
	var supported_roll := 0.0
	var toe_up_frames := 0

	func sample(data: PackedFloat32Array, start: int, side: int, j: PackedVector3Array, phase: float, floor_y: float) -> float:
		var index := start + 16 + 2 * side
		var steps := floorf(data[index] * 0.125 + 0.5)
		var hip := data[index] - 8.0 * steps
		var knee := fposmod(data[index + 1], 4.0)
		var pitch := steps / 128.0
		var h := j[HumanSkeleton.L_UPPER_LEG]
		var k := j[HumanSkeleton.L_LOWER_LEG]
		var a := j[HumanSkeleton.L_FOOT]
		var ankle := h + (k - h).rotated(Vector3.RIGHT, -hip) + (a - k).rotated(Vector3.RIGHT, knee - hip)
		var ball := Vector3(0.0, -a.y, 2.2 * a.y)
		var spin := Basis(Vector3.RIGHT, pitch)
		var pivot := spin * ball
		var low := INF
		for v: Vector3 in points:
			low = minf(low, v.y + pivot.y - ball.y if pitch > 0.0 and v.z > ball.z else (spin * v).y)
		var gap := data[start + 7] + data[start + 5] * (ankle.y + low) - floor_y
		var cycle := fposmod(phase + side * 0.5, 1.0)
		if cycle < HumanPose.WALK_DUTY:
			var z := data[start + 11] + data[start + 10] * (ankle.z + pivot.z)
			if is_inf(planted_z):
				planted_z = z
			slide = maxf(slide, absf(z - planted_z))
			if absf(gap) < 0.015:
				supported_roll = maxf(supported_roll, pitch)
		else:
			planted_z = INF
			if cycle > (1.0 + HumanPose.WALK_DUTY) * 0.5 and pitch < -deg_to_rad(2.0):
				toe_up_frames += 1
		return gap


func _check_walk_handoff(identity: Dictionary, pace: float) -> void:
	const DT := 1.0 / 60.0
	const ENTER := 122
	const RETURN_NEAR := 272
	var sys := _system()
	sys.set_process(false)
	sys._on_identity([identity])
	var walker: Person = sys.people[identity.id]
	var kind := walker.template
	var template := sys.crowd.templates[kind]
	var joints := HumanSkeleton.joints(template)
	var mesh := HumanMesh.build(template, true)
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var segments: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM1]
	var feet: Array[CrowdFoot] = [CrowdFoot.new(), CrowdFoot.new()]
	for i: int in points.size():
		if tags[4 * i] == HumanMesh.PART_SHOE:
			var side := 0 if segments[4 * i] == 3.0 else 1
			feet[side].points.append(points[i] - joints[HumanSkeleton.L_FOOT])
	var start := kind * sys.crowd.capacity * CrowdRenderer.STRIDE
	# Prime the mesh so the two tier changes do not depend on a worker.
	var rig := HumanSkeleton.joints(walker.params)
	sys._mesh_cache[walker.id] = [HumanMesh.to_mesh(HumanMesh.build(walker.params)), HumanSkeleton.make_skin(rig), rig]
	var step := Vector3.BACK * pace * DT
	var control := HumanPose.new(walker.params)
	control.activity = HumanPose.ACT_WALK
	control.outdoors = true
	control.reported_speed = pace
	control.floor_y = 1.25
	control.snap(Vector3.UP * control.floor_y - step * ENTER, 0.0)
	var previous := 0.0
	var peak := 0.0
	var jump := 0.0
	var contact_error := 0.0
	var penetration := 0.0
	for tick: int in RETURN_NEAR + 9:
		var crowd := tick >= ENTER and tick < RETURN_NEAR
		sys.near_count = 0 if crowd else 1
		if tick > 0:
			control.pos += step
		control.update(DT)
		walker.push(0.0, control.pos, 0.0, pace, HumanPose.ACT_WALK, 2)
		sys._process_body(DT)
		if not check_eq(walker.tier, 1 if crowd else 2, "tier at tick %d" % tick):
			return
		var height := walker.pose.root.origin.y + walker.pose.hips_pos.y
		if crowd:
			var data := sys.crowd._all
			height = data[start + 7] + template.hip_y * data[start + 5]
			var lower := INF
			for side: int in 2:
				var gap := feet[side].sample(data, start, side, joints, walker.pose.phase, control.floor_y)
				lower = minf(lower, gap)
			contact_error = maxf(contact_error, absf(lower))
			penetration = maxf(penetration, -lower)
		if tick >= ENTER:
			peak = maxf(peak, absf(height - (control.root.origin.y + control.hips_pos.y)))
			jump = maxf(jump, absf(height - previous))
		previous = height
	var tag := "%s %.2f m/s" % [CrowdRenderer.KINDS[kind], pace]
	for foot: CrowdFoot in feet:
		check(foot.toe_up_frames >= 2, "%s raises toes before landing" % tag)
		check(foot.slide < 0.010, "%s planted ball travels %.1f mm" % [tag, 1000.0 * foot.slide])
		check(foot.supported_roll > 0.5, "%s rolls while supported %.2f rad" % [tag, foot.supported_roll])
	check(contact_error < 0.012, "%s lower sole deviates from ground by %.1f mm" % [tag, 1000.0 * contact_error])
	check(penetration < 0.002, "%s sole penetration %.1f mm" % [tag, 1000.0 * penetration])
	check(peak < 0.030, "%s peak hip difference from near %.1f mm" % [tag, 1000.0 * peak])
	check(jump < 0.022, "%s largest one-frame hip step %.1f mm" % [tag, 1000.0 * jump])


func test_crowd_walk_height_through_handoff() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	_check_walk_handoff(Capture.AGE_CAST[0], 1.49225807189941)
	_check_walk_handoff(BodyParams.canonical("female"), 1.05)
	_check_walk_handoff(BodyParams.canonical("child"), 1.15)


func test_crowd_last_step_settles() -> void:
	# Stop at toe-off, mid-swing or heel approach. The phase no longer
	# advances, but the foot must lower before the idle pose is cached.
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	for phase: float in [0.62, 0.81, 0.94]:
		var pose := HumanPose.new(p)
		pose.activity = HumanPose.ACT_WALK
		pose.snap(Vector3.ZERO, 0.0)
		pose.speed = 1.4
		pose.stride = pose.stride_for(pose.speed)
		pose.w_walk = 1.0
		pose.phase = phase
		var previous := Vector3.ZERO
		var peak := Vector3.ZERO
		for tick: int in 65:
			if tick == 1:
				pose.activity = HumanPose.ACT_IDLE
			pose.update_crowd(0.0 if tick == 0 else 1.0 / 60.0)
			var hip := pose.crowd_root.origin.y + p.hip_y
			var ankle := hip - pose.l_thigh * cos(pose.crowd_hip_l) - pose.l_shin * cos(pose.crowd_hip_l - pose.crowd_knee_l)
			var current := Vector3(hip, ankle, pose._crowd_roll_l / 128.0)
			if tick > 0:
				peak = peak.max((current - previous).abs())
			previous = current
		check(peak.x < 0.015 and peak.y < 0.015 and peak.z < 0.10, "phase %.2f hip/ankle/pitch step %s" % [phase, peak])
		check(absf(previous.y - p.ankle_y) < 0.002 and previous.z == 0.0, "phase %.2f foot rests flat" % phase)


func test_stopped_crowd_promotion_is_silent_and_grounded() -> void:
	var pose := HumanPose.new(BodyParams.from_identity(BodyParams.canonical("female")))
	pose.snap(Vector3.ZERO, 0.0)
	pose.activity = HumanPose.ACT_IDLE
	pose.pos = Vector3(17.0, 0.5, -11.0)
	pose.floor_y = pose.pos.y
	pose.heading = -1.2
	for i: int in 30:
		pose.update_crowd(0.1)
	for i: int in 15:
		pose.update(1.0 / 30.0)
	var g: Array[Transform3D] = pose.fk()
	for foot: int in [HumanSkeleton.L_FOOT, HumanSkeleton.R_FOOT]:
		var ankle: Vector3 = pose.root * g[foot].origin
		check_near(ankle.y, pose.floor_y + pose.ankle_h, 0.002, "ankle rests on the new floor")
		check(ankle.distance_to(pose.pos) < 0.25, "ankle stays under the torso")
	check_eq(pose.steps, 0, "no phantom footstep during reattachment")


func test_pose_per_activity() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	var pose := HumanPose.new(p)
	pose.floor_y = 0.0
	# Sitting: pelvis on the seat (seat surface reported at 0.45 m).
	pose.activity = HumanPose.ACT_SIT
	pose.snap(Vector3(0, 0.45, 0), 0.0)
	for i: int in 120:
		pose.update(1.0 / 60.0)
	check(pose.w_sit > 0.95, "sitting weight %.2f" % pose.w_sit)
	var g: Array[Transform3D] = pose.fk()
	var hips_w: Vector3 = pose.root * g[HumanSkeleton.HIPS].origin
	check_near(hips_w.y, 0.45 + 0.095 * p.height / 1.75, 0.02, "pelvis on the seat")
	var foot_w: Vector3 = pose.root * g[HumanSkeleton.L_FOOT].origin
	check_near(foot_w.y, pose.ankle_h, 0.03, "seated feet on the floor")
	check(foot_w.z > hips_w.z + 0.25, "feet in front of the seat")
	# Working: hands forward of the chest at desk height.
	pose.activity = HumanPose.ACT_WORK
	for i: int in 90:
		pose.update(1.0 / 60.0)
	g = pose.fk()
	check(g[HumanSkeleton.L_HAND].origin.z > g[HumanSkeleton.CHEST].origin.z + 0.2, "working: hands forward")
	# Sleeping: lying on the back on the mattress (top at 0.55).
	pose.activity = HumanPose.ACT_SLEEP
	pose.lie_yaw = 0.0
	pose.pos = Vector3(0, 0.55, 0)
	for i: int in 300:
		pose.update(1.0 / 60.0)
	check(pose.w_lie > 0.95, "lying weight")
	check(pose.root.basis.z.dot(Vector3.UP) > 0.95, "face up")
	g = pose.fk()
	var head_w: Vector3 = pose.root * g[HumanSkeleton.HEAD].origin
	var hip_l: Vector3 = pose.root * g[HumanSkeleton.HIPS].origin
	check(absf(head_w.y - hip_l.y) < 0.1, "body horizontal (head %.2f, hips %.2f)" % [head_w.y, hip_l.y])
	check(hip_l.y > 0.55 and hip_l.y < 0.55 + 0.25, "lying on top of the mattress: hips at %.2f" % hip_l.y)
	check(head_w.z < hip_l.z, "head toward lie_yaw (-Z for yaw 0)")
	# Talking: seated when the reported point is a seat, standing otherwise.
	var t := HumanPose.new(p)
	t.activity = HumanPose.ACT_TALK
	t.floor_y = 0.0
	t.seated_by_height = true
	t.snap(Vector3(0, 0.45, 0), 0.0)
	for i: int in 60:
		t.update(1.0 / 60.0)
	check(t.w_sit > 0.9, "talking on a sofa sits")
	# Distressed: hands raised at some point of the cycle.
	var d := HumanPose.new(p)
	d.activity = HumanPose.ACT_DISTRESS
	d.snap(Vector3.ZERO, 0.0)
	var max_hand: float = 0.0
	for i: int in 600:
		d.update(1.0 / 60.0)
		max_hand = maxf(max_hand, d.fk()[HumanSkeleton.L_HAND].origin.y)
	check(max_hand > p.shoulder_y, "distressed: hands go to the head (%.2f > %.2f)" % [max_hand, p.shoulder_y])
	# Idle breathing / weight shift moves the pelvis a little, feet stay.
	var idle := HumanPose.new(p)
	idle.snap(Vector3.ZERO, 0.0)
	var xs := PackedFloat32Array()
	var a0: Vector3 = idle.feet[0].anchor
	for i: int in 600:
		idle.update(1.0 / 60.0)
		xs.append(idle.hips_pos.x)
	var span: float = 0.0
	for x: float in xs:
		span = maxf(span, absf(x))
	check(span > 0.005 and span < 0.05, "idle weight shift %.3f m" % span)
	check(idle.feet[0].anchor.distance_to(a0) < 0.001, "idle feet planted")


func test_delayed_activity_across_wrapped_history() -> void:
	var person := Person.new()
	# Wrap twice. The transition to talking crosses the ring boundary.
	for k: int in 36:
		var speaking: bool = k >= 32
		person.push(k * 0.2, Vector3(mini(k, 32), 0, 0), 0.1, 0.0 if speaking else 1.0,
				HumanPose.ACT_TALK if speaking else HumanPose.ACT_WALK, 1 if speaking else 0)
	for k: int in range(20, 35):
		for fraction: float in [0.0, 0.25, 0.75]:
			person.sample((k + fraction) * 0.2)
			check_near(person.pos.x, minf(k + fraction, 32.0), 0.0001, "delayed position")
			var speaking: bool = k + fraction > 31.5
			check_eq(person.activity, HumanPose.ACT_TALK if speaking else HumanPose.ACT_WALK, "nearest activity")
			check_eq(person.indoors, speaking, "indoor flag changes with the activity")
	person.sample(8.0)
	check_eq(person.pos.x, 32.0, "late packet keeps a stationary talker in place")
	person.push(8.2, Vector3(33, 0, 0), 0.0, 1.2, HumanPose.ACT_WALK, 0)
	person.sample(8.7)
	check_near(person.pos.z, 0.3, 0.0001, "extrapolation still stops after a quarter second")


func test_interpolation_uses_both_sides_of_a_tied_arrival() -> void:
	var p := Person.new()
	# The interval leading to the tied arrivals crosses the end of the ring.
	for i: int in Person.RING + 1:
		p.push(float(i), Vector3.RIGHT * i, 3.0, 1.0, HumanPose.ACT_WALK, 0)
	var at := float(Person.RING)
	p.push(at, Vector3.RIGHT * 20.0, -3.0, 3.0, HumanPose.ACT_TALK, 1)
	p.push(at + 1.0, Vector3.RIGHT * 24.0, 3.0, 1.0, HumanPose.ACT_WALK, 0)
	p.sample(at)
	check(p.pos.x == 20.0 and p.indoors and p.speed == 3.0, "select the last tied arrival")
	p.sample(at - 0.5)
	check(p.pos.x == at - 0.5 and not p.indoors, "rewind across the wrap to the first tied arrival")
	p.sample(at + 0.5)
	check(p.pos.x == 22.0 and p.speed == 2.0 and not p.indoors, "midpoint chooses the later flags")
	check_eq(p.activity, HumanPose.ACT_WALK, "later activity")
	check_near(p.heading, lerp_angle(-3.0, 3.0, 0.5), 0.000001, "short turn across the angle seam")
	# A sub-100 us interval keeps the same denominator floor.
	p.push(at + 1.00005, Vector3.RIGHT * 28.0, 0.0, 0.0, HumanPose.ACT_IDLE, 1)
	p.sample(at + 1.000025)
	check_near(p.pos.x, 25.0, 0.0001, "do not amplify tiny arrival differences")
	check(not p.indoors and p.activity == HumanPose.ACT_WALK, "tiny interval keeps the earlier state")


func test_interpolation_continuity() -> void:
	var person := Person.new()
	person.set_identity(_ident(1, 1, 30, 1.8))
	var v: float = 1.4
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	# 5 Hz batches with arrival jitter, walking a curve.
	var t: float = 0.0
	var samples: Array = []
	for k: int in 40:
		var ang: float = k * (v * 0.2 / 20.0)
		var pos := Vector3(sin(ang) * 20.0, 0.0, cos(ang) * 20.0 - 20.0)
		samples.append([t + rng.randf_range(0.0, 0.03), pos, ang + PI * 0.5])
		t += 0.2
	var si: int = 0
	var prev := Vector3.INF
	var prev_h: float = 0.0
	var worst_jump: float = 0.0
	var worst_turn: float = 0.0
	var rt: float = 0.0
	while rt < 7.5:
		while si < samples.size() and float(samples[si][0]) <= rt:
			person.push(float(samples[si][0]), samples[si][1], samples[si][2], v, HumanPose.ACT_WALK, 0)
			si += 1
		person.sample(rt - 0.24)
		if prev != Vector3.INF and rt > 0.6:
			worst_jump = maxf(worst_jump, person.pos.distance_to(prev))
			worst_turn = maxf(worst_turn, absf(wrapf(person.heading - prev_h, -PI, PI)))
		prev = person.pos
		prev_h = person.heading
		rt += 1.0 / 60.0
	check(worst_jump < v / 60.0 * 1.8, "no position jumps: worst %.4f m per frame (speed %.4f)" % [worst_jump, v / 60.0])
	check(worst_turn < 0.02, "heading continuous: worst %.4f rad per frame" % worst_turn)
	# Entered (flag 2) places without interpolation.
	person.push(rt, Vector3(100, 0, 100), 0.0, 0.0, 0, 2)
	person.sample(rt - 0.24)
	check_vec_near(person.pos, Vector3(100, 0, 100), 1e-4, "entered sample placed directly")
	check_eq(person.n, 1, "history cleared on entry")
	# Late batch: short extrapolation only.
	person.push(rt + 0.2, Vector3(100, 0, 101), 0.0, 1.0, 1, 0)
	person.sample(rt + 5.0)
	check(person.pos.z <= 101.0 + 0.26, "extrapolation capped at 0.25 s")
	var ref: WeakRef = weakref(person)
	person = null
	check(ref.get_ref() == null, "a standalone resident can release its pose and body")


func _system() -> PeopleSystem:
	var sys := PeopleSystem.new()
	add(sys)
	var cam := Camera3D.new()
	add(cam)
	sys.camera = cam
	return sys


func _batch(ids: Array[int], positions: Array[Vector3], activity: int, flags: int = 0) -> Dictionary:
	var pid := PackedInt64Array()
	var pp := PackedFloat64Array()
	var hd := PackedFloat32Array()
	var spd := PackedFloat32Array()
	var act := PackedByteArray()
	var fl := PackedByteArray()
	for i: int in ids.size():
		pid.append(ids[i])
		pp.append_array(PackedFloat64Array([positions[i].x, positions[i].y, positions[i].z]))
		hd.append(0.0)
		spd.append(1.3 if activity == 1 else 0.0)
		act.append(activity)
		fl.append(flags)
	return {"ids": pid, "pos": pp, "heading": hd, "speed": spd, "activity": act, "flags": fl}


func test_crowd_cadence_keeps_root_and_elapsed_time() -> void:
	var sys: PeopleSystem = _system()
	sys.set_process(false)
	sys.near_count = 0
	sys.interior_range = 100.0
	sys._on_identity([_ident(77, 1, 30, 1.75)])
	var p: Person = sys.people[77]
	# Frame + id starts at 78. Cross both cadence thresholds while
	# accumulating time, using binary fractions for exact comparisons.
	var distances: Array[float] = [80.0, 80.0, 80.0, 80.0, 80.0, 39.5, 40.0, 40.0, 39.5]
	var pending: Array[int] = [0, 1, 2, 0, 1, 0, 0, 1, 0]
	var step := Vector3(0, 0.03125, 0.0625)
	for tick: int in distances.size():
		var pos := step * tick
		sys.camera.position = pos + Vector3.RIGHT * distances[tick]
		# Enter and leave a room between two gait updates. Lighting
		# and position must still follow the current sample.
		var inside := tick == 1
		p.push(0.0, pos, 0.0, 2.0, HumanPose.ACT_WALK, 3 if inside else 2)
		var previous := p.pose.crowd_root.origin
		sys._process_body(0.03125)
		check_eq(p.crowd_dt, pending[tick] * 0.03125, "pending time on tick %d" % tick)
		check_eq(p.pose.t + p.crowd_dt, (tick + 1) * 0.03125, "elapsed time counted exactly once")
		var start := p.template * sys.crowd.capacity * CrowdRenderer.STRIDE
		var outdoor_bit := int(sys.crowd._all[start + 12]) & (16 << 16)
		check_eq(outdoor_bit, 0 if inside else 16 << 16, "current room on tick %d" % tick)
		if pending[tick] > 0:
			check_eq(p.pose.crowd_root.origin, previous + step, "root follows travel and floor on skipped ticks")


func test_near_rig_accounts_for_skipped_crowd_frames() -> void:
	var sys: PeopleSystem = _system()
	sys.set_process(false)
	sys.far_range = 100.0
	sys.near_count = 1
	sys._on_identity([_ident(77, 1, 30, 1.75)])
	var p: Person = sys.people[77]
	var joints: PackedVector3Array = HumanSkeleton.joints(p.params)
	sys._mesh_cache[p.id] = [HumanMesh.to_mesh(HumanMesh.build(p.params)), HumanSkeleton.make_skin(joints), joints]
	sys.camera.position = Vector3(50.0, 0.0, 0.0)
	# A single sample bypasses wall-clock interpolation. Pass it through
	# the actual tier selection, skipped crowd updates and pooled rig.
	for i: int in 62:
		p.push(0.0, Vector3(0.0, 0.0, i * 0.14), 0.0, 1.4, HumanPose.ACT_WALK, 2)
		sys._process_body(0.1)
	check_eq(p.tier, 1, "crowd tier")
	check_near(p.crowd_dt, 0.1, 0.0001, "one decimated frame pending")
	sys.camera.position = p.pos
	p.push(0.0, p.pos + Vector3.BACK * 0.14, 0.0, 1.4, HumanPose.ACT_WALK, 2)
	sys._process_body(0.1)
	check_eq(p.tier, 2, "back on the near rig")
	check_eq(p.rig.physics_interpolation_mode, Node.PHYSICS_INTERPOLATION_MODE_OFF, "only one interpolation clock")
	check_eq(p.rig.mesh_instance.layers & 1, 0, "keep projection off shoe uppers")
	check_near(p.crowd_dt, 0.0, 0.0001, "consumed pending time")
	check_near(p.pose.speed, 1.4, 0.01, "no speed spike on promotion")
	check_eq(p.pose.stat_ik_clamped, 0, "near rig reaches both feet")
	sys.camera.position.x = 150.0
	sys._process_body(0.1)
	check_eq(p.tier, 0, "hidden")
	sys.camera.position.x = 0.0
	p.push(0.0, p.pos + Vector3.BACK * 1.6, 0.0, 0.0, HumanPose.ACT_IDLE, 2)
	sys._process_body(0.1)
	check_eq(p.tier, 2, "visible after moving while hidden")
	check_near(p.pose.speed, 0.0, 0.001, "hidden interval does not count as one frame of travel")
	for f: HumanPose.Foot in p.pose.feet:
		check(f.planted and f.ankle.distance_to(p.pos) < 0.25, "both feet under the returning resident")


func test_pooling_no_growth_after_churn() -> void:
	var sys: PeopleSystem = _system()
	await frames(2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var base_children: int = sys.get_child_count()
	var max_rigs: int = 0
	var max_near: int = 0
	for wave: int in 12:
		var ids: Array[int] = []
		var pos: Array[Vector3] = []
		var idents: Array = []
		for k: int in 40:
			var id: int = 1000 + wave * 100 + k
			ids.append(id)
			pos.append(Vector3(rng.randf_range(-20, 20), 0.0, rng.randf_range(-20, 20)))
			idents.append(_ident(id, k % 2, 10 + (k * 7) % 70, 1.2 + float(k % 7) * 0.1))
		sys._on_identity(idents)
		sys._on_batch(_batch(ids, pos, HumanPose.ACT_WALK, 2))
		for f: int in 20:
			for i: int in pos.size():
				pos[i] += Vector3(0, 0, 0.3)
			if f % 6 == 0:
				sys._on_batch(_batch(ids, pos, HumanPose.ACT_WALK))
			await tree.process_frame
			max_near = maxi(max_near, sys.stat_near)
		# Let near meshes finish once in a while.
		if wave % 4 == 0:
			await SimHarness.wait_until(self, func() -> bool: return sys.stat_near > 0, 4000)
			max_near = maxi(max_near, sys.stat_near)
		check_eq(sys.count(), 40, "active people after wave %d" % wave)
		max_rigs = maxi(max_rigs, sys.rig_nodes())
	check(sys.stat_meshes_built > 0, "near meshes built on workers: %d" % sys.stat_meshes_built)
	check(max_near > 0 and sys.stat_crowd > 0, "both tiers used: near %d crowd %d" % [max_near, sys.stat_crowd])
	check(sys.rig_nodes() <= sys.near_count, "rig nodes %d never exceed near slots %d" % [sys.rig_nodes(), sys.near_count])
	check(sys.get_child_count() <= base_children + sys.near_count, "no node growth: %d children" % sys.get_child_count())
	check(sys._mesh_cache.size() <= sys.mesh_cache_size + sys.near_count, "mesh cache bounded: %d" % sys._mesh_cache.size())
	# Everyone leaves: nothing active, resources pooled.
	sys._on_batch(_batch([], [], 0))
	await frames(2)
	check_eq(sys.count(), 0, "empty batch clears everyone")
	check_eq(sys._body_person.size(), 0, "no bodies assigned")


func test_occupancy_and_describe() -> void:
	var sys: PeopleSystem = _system()
	await frames(1)
	sys._on_identity([_ident(1, 0, 40, 1.65), _ident(2, 1, 42, 1.8), _ident(3, 1, 9, 1.3)])
	sys._on_place([{"id": 1, "building": 77, "purpose": 0, "storey": 0, "room": 1}, {"id": 2, "building": 77, "purpose": 1, "storey": 1, "room": 5}, {"id": 3, "building": 0, "purpose": 6, "storey": 0, "room": 255}])
	sys._on_batch(_batch([1, 2, 3] as Array[int], [Vector3(0, 0.45, 0), Vector3(1, 2.9, 0), Vector3(5, 0, 5)] as Array[Vector3], 0, 2))
	var m: Dictionary = _batch([1, 2, 3] as Array[int], [Vector3(0, 0.45, 0), Vector3(1, 2.9, 0), Vector3(5, 0, 5)] as Array[Vector3], 0)
	var ma: PackedByteArray = m["activity"]
	ma[0] = HumanPose.ACT_SIT
	ma[1] = HumanPose.ACT_SLEEP
	m["activity"] = ma
	var mf: PackedByteArray = m["flags"]
	mf[0] = 1
	mf[1] = 1
	m["flags"] = mf
	sys._on_batch(m)
	var t_end: int = Time.get_ticks_msec() + 500
	await SimHarness.wait_until(self, func() -> bool: return Time.get_ticks_msec() > t_end, 2000)
	sys.flush_occupancy()
	var occ: Array = sys.occupants(77)
	check_eq(occ.size(), 2, "two people in building 77")
	var awake: int = 0
	for o: Dictionary in occ:
		awake += 1 if bool(o["awake"]) else 0
	check_eq(awake, 1, "one awake, one asleep")
	var d: Dictionary = sys.describe(2)
	check_eq(str(d.get("name")), "P2", "name")
	check_eq(int(d.get("age")), 42, "age")
	check_eq(str(d.get("activity")), "sleeping", "activity name")
	check_eq(str(d.get("purpose")), "sleeping", "purpose name")
	check_eq(str(d.get("room")), "master bedroom", "room name")
	check_eq(str(d.get("occupation")), "commuter", "occupation name")
	check_eq(str(sys.describe(3).get("room")), "outdoors", "outdoors room")
	sys._on_place([{"id": 3, "building": 0, "purpose": 10, "storey": 0, "room": 255}])
	check_eq(str(sys.describe(3).get("purpose")), "appointment", "walking to a clinic")
	# Pick: a ray through person 3's body hits them.
	var hit: int = sys.pick(Vector3(5, 1.2, 0), Vector3(5, 1.2, 10))
	check_eq(hit, 3, "ray picks the person it passes through")
	check_eq(sys.pick(Vector3(50, 1, 0), Vector3(50, 1, 10)), 0, "ray elsewhere picks nobody")
	var mp := PackedVector3Array()
	var mh := PackedFloat32Array()
	sys.marker_positions(mp, mh)
	check_eq(mp.size(), 3, "map markers")


func test_collision_and_reactions() -> void:
	var sys: PeopleSystem = _system()
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(40, 1, 40)
	cs.shape = bs
	ground.add_child(cs)
	ground.position = Vector3(0, -0.5, 0)
	add(ground)
	await frames(1)
	sys._on_identity([_ident(1, 1, 30, 1.8)])
	sys._on_batch(_batch([1] as Array[int], [Vector3(0, 0, 0)] as Array[Vector3], 0, 2))
	await physics_frames(4)
	check(sys._body_person.size() == 1, "capsule body for the nearby person")
	# A crate thrown at the person collides with the capsule and makes them stumble.
	var crate := SimBody.new()
	crate.mass = 8.0
	var box := BoxShape3D.new()
	box.size = Vector3(0.4, 0.4, 0.4)
	crate.col.shape = box
	crate.collision_layer = 1
	crate.collision_mask = 1 | 16
	add(crate)
	crate.global_position = Vector3(0, 1.2, -3.0)
	crate.linear_velocity = Vector3(0, 1.0, 9.0)
	var hit: bool = await SimHarness.wait_until(self, func() -> bool: return sys.stat_reactions > 0, 3000)
	check(hit, "thrown crate makes the person react")
	check(crate.global_position.z < 0.5, "crate stopped by the person (z = %.2f)" % crate.global_position.z)
	var p: Person = sys.person(1)
	check(p.pose.reaction == HumanPose.REACT_STUMBLE or p.stat_reactions > 0, "stumble reaction")
	check(p.hold > 0.0 or p.extra_delay > 0.0, "person holds (client-side stop)")
	# The player walking into them is blocked. No client-side stop: since core
	# wave 3 the core makes residents walk around or wait for the player (the
	# game sends Obstacles), and a client stop + catch-up fought that.
	await SimHarness.wait_until(self, func() -> bool: return p.pose.reaction == HumanPose.REACT_NONE, 3000)
	crate.queue_free()
	await physics_frames(2)
	var player := PlayerController.new()
	add(player)
	await frames(1)
	player.set_physics_process(false)
	player.teleport(Vector3(2.0, 0.05, 0.0), 0.0)
	await tree.physics_frame
	var r0: int = sys.stat_reactions
	# Drive with move_and_slide directly (no input in tests).
	for i: int in 90:
		player.velocity = Vector3(-1.6, 0, 0)
		player.move_and_slide()
		for k: int in player.get_slide_collision_count():
			var c: KinematicCollision3D = player.get_slide_collision(k)
			if c.get_collider() == sys:
				sys.on_body_contact(c.get_collider_rid(), player, player.velocity)
		await tree.physics_frame
	check(player.global_position.x > 0.2, "player blocked by the person (x = %.2f)" % player.global_position.x)
	check_eq(sys.stat_reactions, r0, "walking into a person: no client-side stop (the core handles it)")
	# Running into them hard still makes them stumble (not modelled by the core).
	await SimHarness.wait_until(self, func() -> bool: return p.pose.reaction == HumanPose.REACT_NONE, 3000)
	sys.on_body_contact(p.body, player, Vector3(-5.0, 0, 0))
	check(sys.stat_reactions > r0 and p.pose.reaction == HumanPose.REACT_STUMBLE, "a sprinting player makes them stumble")


func test_crowd_slots_follow_the_current_pose_and_identity() -> void:
	var sys: PeopleSystem = _system()
	sys.set_process(false)
	sys.near_count = 0
	sys._on_identity([_ident(31, 1, 31, 1.77), _ident(32, 1, 50, 1.86, 192)])
	var a: Person = sys.people[31]
	var b: Person = sys.people[32]
	var renderer: CrowdRenderer = sys.crowd
	# Hold a slot, change rooms, move the second walker into its slot,
	# then update that resident's identity without a change of template.
	for tick: int in 6:
		if tick == 3:
			a.place["purpose"] = 9
		if tick == 4:
			sys._on_identity([_ident(32, 1, 50, 1.59, 78)])
		var who: Person = a if tick < 3 else b
		a.push(0.0, Vector3(2.0, 0.0, tick * 0.02), 0.0, 1.2, HumanPose.ACT_WALK, 3 if tick == 2 else 2)
		b.push(0.0, Vector3(-3.0, 0.0, tick * 0.02), 0.6, 1.2, HumanPose.ACT_WALK, 2)
		sys._process_body(1.0 / 60.0)
		var ref: BodyParams = renderer.templates[who.template]
		var h: float = who.params.height / ref.height
		var width: float = h * clampf(sqrt(who.params.girth / ref.girth), 0.9, 1.15)
		var pose: HumanPose = who.pose
		var bs: Basis = pose.crowd_root.basis * Basis.from_scale(Vector3(width, h, width))
		var pos: Vector3 = pose.crowd_root.origin
		# Assemble the expected IEEE 754 bits independently of the upload arithmetic.
		var raw := ~who.look.y if who.look.y < 0 else who.look.y
		var green := PackedInt32Array([0x20000000 + raw]).to_byte_array().decode_float(0)
		if who.look.y < 0:
			green = -green
		var blue := PackedInt32Array([0x20000000 + absi(who.look.z)]).to_byte_array().decode_float(0)
		if who.look.z < 0:
			blue = -blue
		var expected := PackedFloat32Array([
			bs.x.x, bs.y.x, bs.z.x, pos.x, bs.x.y, bs.y.y, bs.z.y, pos.y, bs.x.z, bs.y.z, bs.z.z, pos.z,
			who.look.x | (0 if who.indoors else 16 << 16) | ((roundi(pose.attention.x * 128.0) & 7) << 21), green, blue, pose.crowd_arm,
			pose.crowd_hip_l + 8.0 * pose._crowd_roll_l, pose.crowd_knee_l + 4.0 * roundi(pose.crowd_yaw * 64.0),
			pose.crowd_hip_r + 8.0 * pose._crowd_roll_r, pose.crowd_knee_r + 4.0 * roundi(pose.crowd_load * 31.0)])
		var start: int = who.template * renderer.capacity * CrowdRenderer.STRIDE
		check(renderer._all.slice(start, start + CrowdRenderer.STRIDE) == expected, "all 20 floats match on tick %d" % tick)
		check_eq(renderer.count(), 2 if tick < 3 else 1, "all visible people submitted")
	# The last visible walker leaves. The next frame must have no record.
	var probing := FrameProbe.enabled
	FrameProbe.set_enabled(true)
	sys._process_body(1.0 / 60.0)
	var probes := FrameProbe.take()
	var counts := FrameProbe.take_counts()
	check_eq(counts.get(&"crowd_slow_ordinal", 0), 1, "one visible walker")
	var write := PeopleSystem.crowd_write_timing(probes, counts, 0)
	check_eq(write.get("ordinal", 0), 1, "one buffer write")
	check_eq(write.get("duration_us", -1), counts.get(&"crowd_slow_write_us", -2), "same resident and write")
	b.place["purpose"] = 9
	sys._process_body(1.0 / 60.0)
	check_eq(FrameProbe.take().get(&"people.crowd_slowest", -1), 0, "empty crowd")
	counts = FrameProbe.take_counts()
	check(not counts.has(&"crowd_slow_start_us"), "empty frame clears resident trace")
	check(not counts.has(&"crowd_write_start_us"), "empty frame clears write trace")
	FrameProbe.set_enabled(probing)


func test_rank_releases_distant_rigs_after_slots_fill() -> void:
	var sys := _system()
	sys.set_process(false)
	sys.near_count = 2
	sys.near_range = 14.0
	sys.max_mesh_jobs = 0
	for i: int in 12:
		sys._on_identity([_ident(500 + i, i % 2, 34, 1.7)])
		var p: Person = sys.people[500 + i]
		p.push(0.0, Vector3(i, 0, 0), 0.0, 0.0, HumanPose.ACT_IDLE, 2)
		if i in [0, 1, 10, 11]:
			var joints := HumanSkeleton.joints(p.params)
			sys._mesh_cache[p.id] = [HumanMesh.to_mesh(HumanMesh.build(p.params)), HumanSkeleton.make_skin(joints), joints]
	# Retain both rigs, move both holders to the far end of the list,
	# then take all slots away. Finally the closest mesh is unavailable.
	for tick: int in 5:
		if tick == 2:
			sys.camera.position.x = 11.0
		elif tick == 3:
			sys.near_count = 0
		elif tick == 4:
			sys.camera.position.x = 9.125
			sys.near_count = 1
		sys._process_body(1.0 / 60.0)
		var expected: Array = [[500, 501], [500, 501], [511, 510], [], [510]][tick]
		var reference := sys._residents.duplicate()
		reference.sort_custom(PeopleSystem._closer)
		check(sys._cand == reference and sys._order == reference, "keep the full candidate and draw order")
		check_eq(sys.stat_near, expected.size(), "all available slots assigned")
		check_eq(sys.crowd.count(), 12 - expected.size(), "submit all other walkers")
		check_eq(sys.rig_nodes(), 2, "reuse the two original rigs")
		for p: Person in sys._residents:
			check((p.rig != null) == expected.has(p.id), "correct holder at tick %d" % tick)


func test_candidate_ranking_matches_comparator() -> void:
	var sys := PeopleSystem.new()
	# Include symmetric groups twice and shrink the list while a tie is
	# remembered. All entries have distinct identities even at equal depths.
	for scenario: int in 8:
		sys._cand.clear()
		var count: int = [128, 128, 128, 12, 24, 12, 12, 7][scenario]
		for i: int in count:
			var who := Person.new()
			who.dist = float((37 * i + 3) % 131)
			match scenario:
				1, 2:
					if i >= 123:
						who.dist = 4.0
				3:
					who.dist = 10.0 + float(count - i) * 0.0000000001
				4:
					who.dist = float(count - i) * 1099511627776.0
				5:
					if i == 3:
						who.dist = NAN
				6:
					if i == 5:
						who.dist = INF
			sys._cand.append(who)
		var reference := sys._cand.duplicate()
		reference.sort_custom(PeopleSystem._closer)
		sys._rank_candidates()
		check(sys._cand == reference, "same candidate order in case %d" % scenario)
	sys.free()


# Check both peaks after timing. A stale frame or a mix of independent
# maxima would place the interval outside its frame or break the sum.
func _crowd_resident(probes: Dictionary, counts: Dictionary, start: int, end: int, population: int) -> Dictionary:
	var resident := PeopleSystem.crowd_timing(counts, start)
	var ordinal := int(resident.get("ordinal", 0))
	var offset := int(resident.get("start_us", -1))
	var drive := int(resident.get("drive_us", -1))
	var pose := int(resident.get("pose_us", -1))
	var prep := int(resident.get("prep_us", -1))
	var write := int(resident.get("write_us", -1))
	var elapsed := int(probes.get(&"people.crowd_slowest", 0))
	check(ordinal > 0 and ordinal <= population, "crowd ordinal in the measured batch")
	check(offset >= 0 and offset + elapsed <= end - start, "slow resident belongs to this frame")
	check(drive >= 0 and pose >= 0 and prep >= 0 and write >= 0, "all resident phases present")
	check_eq(drive + pose + prep + write, elapsed, "split covers exactly one slow resident")
	return resident


# Compare the tail's independent callbacks with the PeopleSystem timers
# after capture, including frames with no fixed ticks.
func _check_crowd_phases(phases: Dictionary, probes: Dictionary, counts: Dictionary, frame_us: int) -> void:
	var steps := int(counts.get(&"people_physics_steps", 0))
	check_eq(phases.physics_steps, steps, "tail and people count the same physics ticks")
	check_eq(phases.physics_callbacks_us.size(), steps, "one callback span per tick")
	check_eq(phases.physics_gaps_us.size(), maxi(0, steps - 1), "gaps only between ticks")
	var callbacks := 0
	for span: int in phases.physics_callbacks_us:
		check(span >= 0, "ordered physics callbacks")
		callbacks += span
	check(callbacks >= int(probes.get(&"people_system.phys", 0)), "people physics fits within callbacks")
	var fixed := callbacks
	for gap: int in phases.physics_gaps_us:
		check(gap >= 0, "ordered catch-up ticks")
		fixed += gap
	check_eq(fixed, roundi(phases.physics_ms * 1000.0), "callbacks and gaps cover physics")
	var process_us := roundi(phases.process_ms * 1000.0)
	check(process_us >= int(probes.get(&"people_system.proc", 0)), "people processing fits within process")
	check(phases.between_ms >= 0 and phases.after_physics_ms >= 0, "ordered frame boundaries")
	check_eq(process_us + fixed + roundi((phases.between_ms + phases.after_physics_ms) * 1000.0),
			frame_us, "phases cover the retained crowd frame")


func test_cpu_cost_50_and_128_people() -> void:
	var costs: Array[float] = []
	for n: int in [50, 128]:
		var sys: PeopleSystem = _system()
		await frames(1)
		var ids: Array[int] = []
		var pos: Array[Vector3] = []
		var idents: Array = []
		for k: int in n:
			ids.append(5000 + k)
			pos.append(Vector3(float(k % 12) * 3.0 - 18.0, 0.0, float(k / 12) * 3.0 - 15.0))
			idents.append(_ident(5000 + k, k % 2, 8 + (k * 13) % 70, 1.2 + float(k % 7) * 0.1))
		sys._on_identity(idents)
		sys._on_batch(_batch(ids, pos, HumanPose.ACT_WALK, 2))
		var total: float = 0.0
		var count: int = 0
		var worst: float = 0.0
		var peak_near: float = 0.0
		var peak_crowd: float = 0.0
		var peak_jobs: int = 0
		var peak_counts := Vector2i.ZERO
		var peak_probes: Dictionary = {}
		var peak_counters: Dictionary = {}
		var submitted: int = n
		var crowd_times := PackedFloat32Array()
		var peak_start: int = 0
		var peak_end: int = 0
		var hb := StallDetector.new()
		check_eq(hb.start(), OK, "heartbeat started")
		var probing: bool = FrameProbe.enabled
		FrameProbe.set_enabled(true)
		# Only the opt-in 128-person trace extends the benchmark. Measure
		# complete frames after warm-up and turn back before leaving the grid.
		var trace := OS.get_environment("ULTRAREAL_WALK_TRACE") == "1"
		var duration_us := roundi(float(OS.get_environment("ULTRAREAL_WALK_S")) * 1e6) if trace and n == 128 else 0
		var tail: FrameTime.FrameTail
		var frame_phases: Dictionary = {}
		var peak_phases: Dictionary = {}
		var previous_us := 0
		if trace:
			tail = FrameTime.FrameTail.new()
			tail.process_priority = 100000
			tail.process_physics_priority = 100000
			tree.root.add_child(tail)
			tree.physics_frame.connect(tail.physics_begin)
		var frame_peak_us := 0
		var frame_peak_end := 0
		var frame_people_ms := 0.0
		var frame_probes: Dictionary = {}
		var frame_counts: Dictionary = {}
		var f := 0
		var last: int = Time.get_ticks_usec()
		var start := last
		while f < 240 or last - start < duration_us:
			var forward := f % 480 < 240
			var step := Vector3(0, 0, (1.3 if forward else -1.3) / 60.0)
			for i: int in pos.size():
				pos[i] += step
			if f % 12 == 0:
				var batch := _batch(ids, pos, HumanPose.ACT_WALK)
				if not forward:
					batch.heading.fill(PI)
				sys._on_batch(batch)
			await tree.process_frame
			var now: int = Time.get_ticks_usec()
			var probes: Dictionary = FrameProbe.take()
			var counts := FrameProbe.take_counts()
			if f == 60:
				start = now
			if f > 60:
				if trace:
					# A burst can follow a slow update. Keep the adjacent
					# durations without taking more clocks or extending the run.
					if frame_phases.get("frame", -1) == count:
						frame_phases.next_frame_us = now - last
					if peak_phases.get("frame", -1) == count:
						peak_phases.next_frame_us = now - last
					if now - last > frame_peak_us or sys.stat_update_ms > worst:
						var phases := tail.boundaries(last, now)
						phases.frame = count + 1
						phases.previous_frame_us = previous_us
						if now - last > frame_peak_us:
							frame_phases = phases
						if sys.stat_update_ms > worst:
							peak_phases = phases
				if now - last > frame_peak_us:
					frame_peak_us = now - last
					frame_peak_end = now
					frame_people_ms = sys.stat_update_ms
					frame_probes = probes
					frame_counts = counts
				crowd_times.append(sys.stat_crowd_ms)
				submitted = mini(submitted, sys.stat_near + sys.crowd.count())
				total += sys.stat_update_ms
				if sys.stat_update_ms > worst:
					worst = sys.stat_update_ms
					peak_near = sys.stat_near_ms
					peak_crowd = sys.stat_crowd_ms
					peak_jobs = sys._jobs.size()
					peak_counts = Vector2i(sys.stat_near, sys.stat_crowd)
					peak_probes = probes
					peak_counters = counts
					peak_start = last
					peak_end = now
				count += 1
			if trace:
				tail.steps = 0
				previous_us = now - last
			last = now
			f += 1
		FrameProbe.set_enabled(probing)
		hb.stop()
		if trace:
			tree.physics_frame.disconnect(tail.physics_begin)
			tail.free()
			_check_crowd_phases(frame_phases, frame_probes, frame_counts, frame_peak_us)
			_check_crowd_phases(peak_phases, peak_probes, peak_counters, peak_end - peak_start)
		check(last - start >= duration_us, "include the final crowd frame")
		check(frame_peak_us >= peak_end - peak_start, "cover the frame containing the peak people update")
		var frame_resident := _crowd_resident(frame_probes, frame_counts, frame_peak_end - frame_peak_us, frame_peak_end, n)
		var peak_resident := _crowd_resident(peak_probes, peak_counters, peak_start, peak_end, peak_counts.y)
		var peak_late := hb.max_late_ms(peak_start, peak_end)
		if trace:
			# Relate the peak update to the entire frame between two
			# process_frame signals without sampling wall time in the loop.
			var unix_ms := Time.get_unix_time_from_system() * 1000.0
			var now := Time.get_ticks_usec()
			var offset := -1
			if frame_counts.has(&"people_physics_start_us"):
				offset = int(frame_counts.people_physics_start_us) - (frame_peak_end - frame_peak_us)
				check(offset >= 0 and offset + int(frame_counts.people_physics_max_us) <= frame_peak_us,
						"the slowest physics tick belongs to the longest frame")
			print("CROWD_FRAME ", JSON.stringify({
				"population": n, "submitted_min": submitted, "frames": count, "measured_s": (last - start) / 1e6,
				"unix_ms": unix_ms - (now - frame_peak_end) / 1000.0, "people_ms": frame_people_ms,
				"frame_ms": frame_peak_us / 1000.0, "steps_us": frame_probes,
				"visibility": PeopleSystem.visibility_timing(frame_probes, frame_counts, frame_peak_end - frame_peak_us),
				"crowd_resident": frame_resident,
				"near_drive": PeopleSystem.drive_timing(frame_counts, frame_peak_end - frame_peak_us),
				"near_rig": PeopleSystem.rig_timing(frame_counts, frame_peak_end - frame_peak_us),
				"crowd_write": PeopleSystem.crowd_write_timing(frame_probes, frame_counts, frame_peak_end - frame_peak_us),
				"heartbeat_late_ms": hb.max_late_ms(frame_peak_end - frame_peak_us, frame_peak_end),
				"physics_steps": frame_counts.get(&"people_physics_steps", 0),
				"longest_physics_step_us": frame_counts.get(&"people_physics_max_us", 0),
				"longest_physics_start_us": offset,
				"longest_physics_write_us": frame_counts.get(&"people_physics_write_us", 0),
				"longest_physics_targets": frame_counts.get(&"people_physics_targets", 0),
				"longest_physics_reused": frame_counts.get(&"people_physics_reused", 0),
				"body_targets": frame_counts.get(&"people_body_targets", 0),
				"body_reused": frame_counts.get(&"people_body_reused", 0),
			}.merged(frame_phases)))
			print("CROWD_PEAK ", JSON.stringify({
				"population": n, "unix_ms": unix_ms - (now - peak_end) / 1000.0, "people_ms": worst,
				"frame_ms": (peak_end - peak_start) / 1000.0, "steps_us": peak_probes,
				"visibility": PeopleSystem.visibility_timing(peak_probes, peak_counters, peak_start),
				"crowd_resident": peak_resident, "heartbeat_late_ms": peak_late,
				"near_drive": PeopleSystem.drive_timing(peak_counters, peak_start),
				"near_rig": PeopleSystem.rig_timing(peak_counters, peak_start),
				"crowd_write": PeopleSystem.crowd_write_timing(peak_probes, peak_counters, peak_start),
			}.merged(peak_phases)))
		check_eq(submitted, n, "every measured frame includes every walker")
		var parts: int = int(peak_probes.get(&"people.crowd_drive", 0)) + int(peak_probes.get(&"people.crowd_pose", 0)) + int(peak_probes.get(&"people.crowd_pack", 0))
		var slowest: int = int(peak_probes.get(&"people.crowd_slowest", 0))
		var writes := int(peak_probes.get(&"people.crowd_buffer", 0))
		var largest := int(peak_probes.get(&"people.crowd_max_write", 0))
		check(largest > 0 and largest <= writes and writes <= int(peak_probes.get(&"people.crowd_pack", 0)), "buffer writes fit within packing")
		check_eq(parts, roundi(peak_crowd * 1000.0), "crowd timings account for the peak frame")
		check(slowest > 0 and slowest <= parts, "slowest crowd member measured within the loop")
		var avg: float = total / float(count)
		print("    %d people: main-thread update avg %.2f ms, max %.2f ms (at peak: %d near %.2f ms, %d crowd %.2f ms, mesh jobs %d)" % [n, avg, worst, peak_counts.x, peak_near, peak_counts.y, peak_crowd, peak_jobs])
		print("    peak people substeps in microseconds ", peak_probes)
		var times: Dictionary = FrameStats.summarize(crowd_times)
		print("    crowd median %.3f ms, p99 %.3f ms, max %.3f ms, heartbeat late at people peak %.2f ms" % [times.p50_ms, times.p99_ms, times.max_ms, peak_late])
		costs.append(avg / float(n))
		sys.queue_free()
		await frames(2)
	# Regression guard only: absolute times depend on the machine's load
	# (measured numbers: BENCHMARKS.md). Per-person cost must not grow
	# superlinearly from 50 to 128 people.
	check(costs[1] < costs[0] * 2.5 + 0.02, "per-person cost %.3f ms (50) vs %.3f ms (128)" % [costs[0], costs[1]])


func test_pose_support_preserves_the_sample_and_floor_cache() -> void:
	var sys := PeopleSystem.new()
	var p := Person.new()
	p.set_identity(_ident(1, 0, 38, 1.65))
	p.activity = HumanPose.ACT_WALK
	p.pos.y = 0.1
	p.drive_pose(sys)
	check_eq(p.pose.floor_y, p.pos.y, "missing terrain falls back to sample height")
	# Simulate a cached path just below the interpolated walkway.
	p.floor_cache = 0.0
	p.pos.z = 0.011
	p.drive_pose(sys)
	check_eq(p.pose.pos, Vector3(0, 0, 0.011), "walker follows ground within cache range")
	check_eq(p.pos, Vector3(0, 0.1, 0.011), "grounding preserves sample")
	p.pos.z = 0.022
	p.drive_pose(sys)
	check_eq(p.pose.floor_y, p.pos.y, "small steps accumulate from the last query")
	p.floor_cache = -0.4
	p.activity = HumanPose.ACT_TALK
	p.drive_pose(sys)
	check(p.pose.seated_by_height and p.pose.pos == p.pos, "retain seat height on a cache hit")
	p.indoors = true
	p.drive_pose(sys)
	check(not p.pose.seated_by_height and not p.pose.outdoors, "entering a building invalidates outdoor support")
	p.activity = HumanPose.ACT_SLEEP
	p.heading = 0.25
	p.drive_pose(sys)
	check(p.lie_resolved and p.pose.lie_yaw == 0.25 + PI, "resolve sleep direction without a nearby bed")
	p.heading = 0.75
	p.drive_pose(sys)
	check_eq(p.pose.lie_yaw, 0.25 + PI, "keep the resolved sleep direction while the heading changes")
	sys.free()


func test_stationary_drive_keeps_floor_and_delayed_inputs_current() -> void:
	var sys := _system()
	var identity := _ident(1, 0, 38, 1.65)
	sys._on_identity([identity])
	var p: Person = sys.people[1]
	var seat := Vector3(2.0, 0.45, 0.0)
	p.push(1.0, Vector3.ZERO, 0.0, 0.0, HumanPose.ACT_IDLE, 2)
	for i: int in 2:
		p.push(1.0, seat, 0.5, 0.0, HumanPose.ACT_TALK, 1)
	check(not p.sample_visible(1.25, Vector3.ZERO, 0.0, 10.0, 0.5), "first sample hidden")
	p.floor_valid = true
	p.floor_indoor = true
	p.floor_at_pos = seat
	check(p.sample_visible(1.25, seat, 0.0, 10.0, 0.5), "now at the seat")
	p.drive_pose(sys)
	check(p._steady_driven and p.pose.seated_by_height and p.pose.pos == seat, "first visible frame supplies the pose")
	check(not p.drive_pose(sys), "steady seat reuses support")
	p.hold = 0.25
	p.sample_visible(1.25, Vector3.ZERO, 0.25, 10.0, 0.5)
	p.drive_pose(sys)
	check(p.pose.pos == Vector3.ZERO and p.pose.activity == HumanPose.ACT_IDLE and p.pose.outdoors, "rewind to oldest tie")
	p.sample_visible(1.5, seat, 0.25, 10.0, 0.5)
	p.drive_pose(sys)
	check(p.pose.pos == seat and not p.pose.outdoors, "release into the same indoor sample")
	p.shift(Vector3.UP)
	p.drive_pose(sys)
	check_eq(p.pose.floor_y, p.pos.y, "vertical origin shift refreshes floor")
	sys._on_identity([identity])
	p.drive_pose(sys)
	check(p.pose.heading == 0.5 and p.pose.activity == HumanPose.ACT_TALK, "replacement pose needs current inputs")
	p.push(2.0, Vector3.LEFT, 0.25, 0.0, HumanPose.ACT_SLEEP, 3)
	for i: int in 2:
		p.push(2.0, Vector3.LEFT, 0.25, 0.0, HumanPose.ACT_SLEEP, 1)
	p.sample(2.1)
	p.drive_pose(sys)
	check(p._steady_driven and p.lie_resolved and p.pose.pos == Vector3.LEFT, "fresh stationary suffix after re-entry")
	sys._on_place([{"id": 1, "building": 77}])
	p.drive_pose(sys)
	check(p.lie_resolved and p.pose.lie_yaw == 0.25 + PI, "place change refreshes sleep direction")
	sys._on_identity([identity])
	p.drive_pose(sys)
	check(p.pose.lie_yaw == 0.25 + PI, "replacement pose still faces along the bed")
	p.floor_cache = -0.4
	p.drive_pose(sys)
	check(p.pose.seated_by_height and p.pose.floor_y == -0.4, "changed support reaches the same sample")
	p.floor_valid = false
	check(p.drive_pose(sys), "trace the invalidated support query")
	check(p.floor_valid and p.pose.floor_y == p.pos.y, "floor invalidation survives a stationary sample")
	for i: int in 2:
		p.push(3.0, Vector3.LEFT, INF, 0.0, HumanPose.ACT_IDLE, 1)
	p.sample(3.1)
	p.drive_pose(sys)
	check(not p._steady_driven, "never reuse inputs the solver may repair")


func test_converted_workplace_and_stair_heights() -> void:
	var sys: PeopleSystem = _system()
	var w := SimWorld.new()
	var bs := BuildingSystem.new()
	sys.world = w
	w.buildings = bs
	bs.world = w
	w.info = {"population": {"building_roles": {"77": "office"}}}
	sys._on_identity([_ident(1, 0, 42, 1.7)])
	sys._on_place([{"id": 1, "building": 77, "purpose": 3, "room": 1}])
	check_eq(sys.describe(1)["occupation"], "office worker", "on duty at office")
	check_eq(sys.describe(1)["room"], "office", "converted workplace")
	var b := SimBuilding.new()
	b.id = 77
	var chunk := BuildingSystem.BChunk.new()
	chunk.buildings.append(b)
	bs._chunks[Vector2i.ZERO] = chunk
	bs._bld_chunk[b.id] = Vector2i.ZERO
	var floor_data := PeopleSystem.BuildingFloors.new()
	floor_data.levels.append(0.0)
	floor_data.stairs.append(Transform3D(Basis.from_scale(Vector3(4, 3, 1)), Vector3(0, 1.5, 0)))
	floor_data.stair_steps.append(15)
	sys._floors[b.id] = floor_data
	var p: Person = sys.people[1]
	p.indoors = true
	check_near(sys.floor_at(p, 1.1, 0.0, 0.0), 0.0, 0.001, "walking below the flight")
	check_near(sys.floor_at(p, 1.1, 0.0, 2.3), 2.4, 0.001, "walking up the flight")
	for i: int in 2:
		p.push(float(i), Vector3(1.1, 2.3, 0.0), 0.0, 0.0, HumanPose.ACT_IDLE, 1)
	p.sample(1.0)
	p.drive_pose(sys)
	check_near(p.pose.floor_y, 2.4, 0.001, "stationary support on a tread")
	sys._on_place([{"id": 1, "building": 77, "room": 2}])
	check(p.floor_valid, "changing rooms keeps the same building floor")
	sys._on_place([{"id": 1, "building": 78}])
	p.drive_pose(sys)
	check_eq(p.pose.floor_y, p.pos.y, "the old building cannot support the same sample in a new one")
	sys.world = null
	bs.free()
	w.free()


# Compare actual wrist rotation to the elbow-only bend. Both swing
# directions should show a small offset while supported hands stay steady.
func test_free_wrist_follow_through() -> void:
	for hz: int in [30, 60, 120]:
		for style: int in [HumanPose.Carriage.FREE, HumanPose.Carriage.LEFT, HumanPose.Carriage.RIGHT, HumanPose.Carriage.LOW]:
			var p := BodyParams.from_identity(BodyParams.canonical("male"))
			p.seed = 13 * 193 + style
			var pose := HumanPose.new(p)
			pose.snap(Vector3.ZERO, 0.0)
			pose.activity = HumanPose.ACT_WALK
			var lo := Vector2.INF
			var hi := -Vector2.INF
			var dt: float = 1.0 / hz
			for i: int in 4 * hz:
				if i < 3 * hz:
					pose.pos.z += 1.4 * dt
				else:
					pose.activity = HumanPose.ACT_IDLE
				pose.update(dt)
				if i < hz:
					continue
				for side: int in 2:
					var left: bool = side == 0
					var elbow: float = pose._s[HumanPose.S.ELB_L if left else HumanPose.S.ELB_R]
					var inward: float = pose._s[HumanPose.S.IN_L if left else HumanPose.S.IN_R]
					var bend: float = -0.1 + clampf((elbow - 0.22) * 0.55, -0.12, 0.42) - inward * 0.87
					var hand: int = HumanSkeleton.L_HAND if left else HumanSkeleton.R_HAND
					var offset: float = pose.rot[hand].get_euler().x - bend
					lo[side] = minf(lo[side], offset)
					hi[side] = maxf(hi[side], offset)
					if i == 4 * hz - 1:
						check(absf(offset) < 0.001, "hand settles after stop")
			if style == HumanPose.Carriage.FREE:
				print("    %d Hz wrist offset degrees %v to %v" % [hz, lo * 180.0 / PI, hi * 180.0 / PI])
			for side: int in 2:
				var held: int = HumanPose.Carriage.LEFT if side == 0 else HumanPose.Carriage.RIGHT
				if style == held or style == HumanPose.Carriage.LOW:
					check(maxf(absf(lo[side]), absf(hi[side])) < 0.0001, "no drift on supported wrist")
				else:
					check(lo[side] < -0.05 and hi[side] > 0.05 and maxf(-lo[side], hi[side]) <= 0.121, "free wrist trails both ways within seven degrees")


# Measure the hands on the posed skeleton, relative to the shoulder seams.
# Isolate arm use by keeping proportions and speed identical.
func test_walking_arm_carriage() -> void:
	for style: int in [HumanPose.Carriage.FREE, HumanPose.Carriage.LOW, HumanPose.Carriage.LEFT, HumanPose.Carriage.RIGHT]:
		var p := BodyParams.from_identity(BodyParams.canonical("male"))
		p.seed = 13 * 193 + style
		var pose := HumanPose.new(p)
		pose.snap(Vector3.ZERO, 0.0)
		pose.activity = HumanPose.ACT_WALK
		var lo := Vector2.INF
		var hi := -Vector2.INF
		var wrist := Vector2(INF, -INF)
		var side := Vector2(INF, -INF)
		for i: int in 240:
			pose.pos.z += 1.4 / 60.0
			pose.update(1.0 / 60.0)
			if i < 60:
				continue
			var g: Array[Transform3D] = pose.fk()
			var z := Vector2(g[HumanSkeleton.L_HAND].origin.z - g[HumanSkeleton.L_UPPER_ARM].origin.z,
				g[HumanSkeleton.R_HAND].origin.z - g[HumanSkeleton.R_UPPER_ARM].origin.z)
			lo = lo.min(z)
			hi = hi.max(z)
			var angle: float = pose.rot[HumanSkeleton.L_HAND].get_euler().x
			wrist = Vector2(minf(wrist.x, angle), maxf(wrist.y, angle))
			var x: float = g[HumanSkeleton.HEAD].origin.x
			side = Vector2(minf(side.x, x), maxf(side.y, x))
		var travel: Vector2 = hi - lo
		match style:
			HumanPose.Carriage.FREE:
				check(travel.x > 0.25 and travel.y > 0.25, "both arms swing %v" % travel)
				check(wrist.y - wrist.x > deg_to_rad(4.0), "the wrist follows through the reversal")
			HumanPose.Carriage.LOW:
				check(maxf(travel.x, travel.y) < 0.12, "both hands close to hips %v" % travel)
			HumanPose.Carriage.LEFT:
				check(travel.x < 0.10 and travel.y > 0.25, "left hand held in %v" % travel)
			HumanPose.Carriage.RIGHT:
				check(travel.y < 0.10 and travel.x > 0.25, "right hand held in %v" % travel)
		check(side.y - side.x > 0.02 and side.y - side.x < 0.09, "balanced lateral transfer %v" % side)
		check_eq(pose.stat_ik_clamped, 0, "no reach clamps during walk")


func test_running_landing_continuity() -> void:
	var pose := HumanPose.new(BodyParams.from_identity(BodyParams.canonical("male")))
	pose.snap(Vector3.ZERO, 0.0)
	pose.activity = HumanPose.ACT_RUN
	var peak: float = 0.0
	var clamps: int = 0
	for i: int in 360:
		var old_y: float = pose.hips_pos.y
		pose.pos.z += 4.5 / 60.0
		pose.update(1.0 / 60.0)
		if i < 60:
			clamps = pose.stat_ik_clamped
		else:
			peak = maxf(peak, absf(pose.hips_pos.y - old_y))
	check_eq(pose.stat_ik_clamped, clamps, "swing foot stays within reach")
	check(peak < 0.025, "max hip displacement at 4.5 m/s and 60 Hz was %.1f mm" % (1000.0 * peak))


static func _eye_axis(head: Basis, signal_uv: Vector4) -> Vector3:
	var xy := Vector2(signal_uv.x, signal_uv.y) / HumanPose.EYE_RADIUS_UV
	return head * Vector3(xy.x, xy.y, sqrt(1.0 - xy.length_squared()))


func test_waiting_arm_release() -> void:
	for i: int in 2:
		var d := BodyParams.canonical("male" if i == 0 else "female")
		d.appearance_seed = 803 if i == 0 else 442
		var pose := HumanPose.new(BodyParams.from_identity(d))
		pose.snap(Vector3.ZERO, 0.0)
		pose.outdoors = true
		var low := INF
		var high := -INF
		var steady := 0
		var release := 0.0
		var previous := 0.0
		var fastest := 0.0
		for tick: int in 1381:
			pose.update(1.0 / 60.0)
			var bend: float = pose._s[HumanPose.S.ELB_L]
			if tick >= 60:
				fastest = maxf(fastest, absf(bend - previous))
			previous = bend
			if pose._s[HumanPose.S.LOAD] < 0.65:
				steady = 0
				low = INF
				high = -INF
				continue
			steady += 1
			if steady >= 36 and tick >= 60:
				low = minf(low, bend)
				high = maxf(high, bend)
				release = maxf(release, high - low)
		print("    %d held elbow range %.2f deg, peak %.2f deg/tick" % [d.appearance_seed, rad_to_deg(release), rad_to_deg(fastest)])
		check(release > deg_to_rad(6.0), "vary free arm within a sustained lean")
		check(fastest < deg_to_rad(1.5), "avoid snapping the elbow")


func test_waiting_arms() -> void:
	for i: int in 4:
		var d := BodyParams.canonical("male" if i == 0 else "female")
		d.appearance_seed = 803 if i == 0 else 442
		var pose := HumanPose.new(BodyParams.from_identity(d))
		pose.snap(Vector3.ZERO, 0.0)
		pose.outdoors = true
		if i == 2:
			pose._street_carriage = HumanPose.Carriage.LEFT
		elif i == 3:
			pose._street_carriage = HumanPose.Carriage.LOW
		var low := Vector2(INF, INF)
		var high := Vector2(-INF, -INF)
		var clearance := INF
		for tick: int in 541:
			pose.update(1.0 / 60.0)
			if tick < 60:
				continue
			var g := pose.fk()
			# Measure in the chest frame to remove whole-body sway and turns.
			var chest := g[HumanSkeleton.CHEST].affine_inverse()
			var wrists := Vector2((chest * g[HumanSkeleton.L_HAND].origin).z, (chest * g[HumanSkeleton.R_HAND].origin).z)
			low = low.min(wrists)
			high = high.max(wrists)
			if i == 0:
				var wrist := g[HumanSkeleton.L_HAND].origin - g[HumanSkeleton.HIPS].origin
				clearance = minf(clearance, wrist.x - (0.83 * pose.p.hip_half_w + 0.112 * pose.p.height / 1.75))
		var span := high - low
		print("    %d wrist depth L/R %.1f/%.1f mm" % [d.appearance_seed, span.x * 1000, span.y * 1000])
		if i == 3:
			check(span.length() < 0.005, "keep both hands in the low hold")
			continue
		var free: float = span.y if i == 2 else span.x
		var steady: float = span.x if i == 2 else span.y
		check(free > 0.045 and free < 0.14, "one forearm relaxes forward")
		check(steady < 0.005, "other arm remains independent")
		if i == 0:
			print("    satchel clearance %.1f mm" % (clearance * 1000))
			check(clearance > 0.015, "free wrist stays outside satchel")
			check(pose.fk()[HumanSkeleton.R_HAND].origin.y > pose.p.hip_y + 0.22, "keep strap hand high")


func test_waiting_load() -> void:
	for i: int in 2:
		var d := BodyParams.canonical("male" if i == 0 else "female")
		d.appearance_seed = 803 if i == 0 else 442
		var pose := HumanPose.new(BodyParams.from_identity(d))
		pose.snap(Vector3.ZERO, 0.0)
		pose.outdoors = true
		var hips := PackedFloat32Array()
		var start: Array[Transform3D] = []
		var transfer := 0.0
		var drift := 0.0
		var quiet := 0
		var hold := 0
		for tick: int in range(-60, 481):
			pose.update(1.0 / 60.0)
			if tick < 0:
				continue
			var g := pose.fk()
			if tick == 0:
				start = g.duplicate()
			for j: int in [HumanSkeleton.L_FOOT, HumanSkeleton.R_FOOT, HumanSkeleton.L_TOES, HumanSkeleton.R_TOES]:
				drift = maxf(drift, g[j].origin.distance_to(start[j].origin))
			hips.append(pose.hips_pos.x)
			if tick >= 68:
				transfer = maxf(transfer, absf(hips[tick] - hips[tick - 68]))
			if tick >= 30:
				quiet = quiet + 1 if absf(hips[tick] - hips[tick - 30]) < 0.002 else 0
				hold = maxi(hold, quiet)
		print("    %d transfer %.1f mm, quiet %.2f s, drift %.4f mm" % [d.appearance_seed, transfer * 1000, hold / 60.0, drift * 1000])
		check(transfer > 0.032 and transfer < 0.075, "shift onto one leg over 1.13 seconds")
		check(hold >= 60, "pause between transfers")
		check(drift < 0.001 and pose.steps == 0 and pose.stat_ik_clamped == 0, "keep both shoes planted")


func test_standing_conversation() -> void:
	# Same seeds, stance and clocks as pedestrian_capture's eight second replay.
	var contacts: Array[int] = [HumanSkeleton.L_FOOT, HumanSkeleton.R_FOOT, HumanSkeleton.L_TOES, HumanSkeleton.R_TOES]
	for k: int in 2:
		var d: Dictionary = BodyParams.canonical("female" if k == 0 else "male")
		d.appearance_seed = 442 if k == 0 else 803
		if k == 1:
			d.flags = 2
		var p := BodyParams.from_identity(d)
		var pose := HumanPose.new(p)
		pose.snap(Vector3(0.55 if k == 0 else -0.55, 0, 0), -1.05 if k == 0 else 1.10)
		pose.update(0.016)
		pose.activity = HumanPose.ACT_TALK
		pose.outdoors = true
		pose.look_at_dir = Vector3(-1.1 if k == 0 else 1.1, 0.12 if k == 0 else -0.12, 0.0)
		var hand: int = HumanSkeleton.L_HAND if k == 0 else HumanSkeleton.R_HAND
		var support: int = HumanSkeleton.R_HAND if k == 0 else HumanSkeleton.L_HAND
		var start: Array[Transform3D] = []
		var hips := PackedFloat32Array()
		var shift: float = 0.0
		var slide: float = 0.0
		var low := Vector2(INF, INF)
		var high := Vector2(-INF, -INF)
		var palm_up: float = -1.0
		for tick: int in range(-120, 960):
			pose.talk_phase = fposmod(0.25 + tick / 960.0 + 0.5 * k, 1.0)
			pose.update(1.0 / 120.0)
			if tick < 0:
				continue
			var g: Array[Transform3D] = pose.fk()
			if tick == 0:
				start = g.duplicate()
			for j: int in contacts:
				slide = maxf(slide, g[j].origin.distance_to(start[j].origin))
			hips.append(pose.hips_pos.x)
			if tick >= 136:
				shift = maxf(shift, absf(hips[tick] - hips[tick - 136]))
			var sample := Vector2(pose.rot[hand].get_euler().x, g[support].origin.y)
			low = low.min(sample)
			high = high.max(sample)
			palm_up = maxf(palm_up, g[hand].basis.x.y * (-1.0 if k == 0 else 1.0))
		var span: Vector2 = high - low
		print("    seed %d, transfer %.1f mm, wrist %.1f deg, other hand %.1f mm, drift %.4f mm" % [p.seed, shift * 1000, rad_to_deg(span.x), span.y * 1000, slide * 1000])
		check(shift > p.height * 0.03 and shift < p.height * 0.055, "transfer over 34 video frames at 30 fps")
		check(slide < 0.001 and pose.steps == 0 and pose.stat_ik_clamped == 0, "ankles and toes stay planted without stretching")
		check(palm_up > 0.25 and span.x > 0.45 and span.x < 0.85, "open the palm and vary wrist pitch")
		check(span.y > 0.35 if k == 0 else span.y > 0.05 and span.y < 0.18, "pack and satchel have distinct listening poses")
		pose.activity = HumanPose.ACT_IDLE
		for tick: int in 60:
			pose.update(1.0 / 60.0)
		for i: int in [HumanPose.S.PALM, HumanPose.S.WRIST, HumanPose.S.STRAP]:
			check_eq(pose._s[i], 0.0, "conversation offsets release on exit")
		# Standing outdoors still uses LOAD after the conversation ends.
		pose.activity = HumanPose.ACT_WALK
		for tick: int in 60:
			pose.pos += pose.root.basis.z * (1.35 / 60.0)
			pose.update(1.0 / 60.0)
		check_eq(pose._s[HumanPose.S.LOAD], 0.0, "release standing load on departure")


func test_listener_arm_clears_shirt() -> void:
	# Both sides of a broad torso, from hanging at the hip to reaching
	# towards the pack. Compare the limb axes to the skinned shirt.
	for kind: String in ["female", "male", "child"]:
		for seed_value: int in [442, 803]:
			var d := BodyParams.canonical(kind)
			d.merge({"appearance_seed": seed_value, "build": 230}, true)
			var p := BodyParams.from_identity(d)
			p.bag = BodyParams.Bag.PACK
			var pose := HumanPose.new(p)
			pose.snap(Vector3.ZERO, 1.10)
			pose.update(0.016)
			pose.outdoors = true
			pose.activity = HumanPose.ACT_TALK
			pose.look_at_dir = Vector3.RIGHT
			var hand: int = HumanSkeleton.R_HAND if seed_value == 442 else HumanSkeleton.L_HAND
			var mesh: Array = HumanMesh.build(p)
			var v: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
			var weights: PackedFloat32Array = mesh[Mesh.ARRAY_WEIGHTS]
			var bones: PackedInt32Array = mesh[Mesh.ARRAY_BONES]
			var parts: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
			var gaps := Vector2(INF, INF)
			for tick: int in range(-60, 300):
				pose.talk_phase = 0.36 + tick / 480.0
				pose.update(1.0 / 60.0)
				if tick < 0 or tick % 15 != 0:
					continue
				var g: Array[Transform3D] = pose.fk()
				var elbow: Vector3 = g[HumanSkeleton.PARENTS[hand]].origin
				var wrist: Vector3 = g[hand].origin
				var tip: Vector3 = g[hand] * (pose.off[hand].normalized() * p.hand_len * 0.9)
				for k: int in v.size():
					if parts[k * 4] != HumanMesh.PART_TRUNK:
						continue
					var point := Vector3.ZERO
					for j: int in 4:
						var idx: int = k * 4 + j
						var bone: int = bones[idx]
						if weights[idx] > 0.0:
							point += weights[idx] * (g[bone] * (v[k] - pose.joints[bone]))
					gaps.x = minf(gaps.x, point.distance_to(Geometry3D.get_closest_point_to_segment(point, elbow, wrist)))
					gaps.y = minf(gaps.y, point.distance_to(Geometry3D.get_closest_point_to_segment(point, wrist, tip)))
			check(gaps.is_finite() and gaps.x > 0.024 * p.height and gaps.y > 0.011 * p.height, "%s %d forearm and hand gaps in mm %s" % [kind, seed_value, gaps * 1000])


func test_partner_glance_leads_head() -> void:
	var dt: float = 1.0 / 60.0
	for yaw: float in [0.0, PI * 0.5, -PI * 0.5, PI - 0.04]:
		var pose := HumanPose.new(BodyParams.from_identity(_ident(101, 0, 38, 1.55)))
		pose.activity = HumanPose.ACT_TALK
		pose.seated_by_height = true
		pose.snap(Vector3.UP * 0.46, yaw)
		pose.look_at_dir = Basis(Vector3.UP, yaw) * Vector3(0.41, 0.32, 1.1)
		for tick: int in range(-60, 146):
			pose.talk_phase = maxf(0.0, float(tick) / 480.0)
			pose.update(dt)
			if tick != 55 and tick != 66 and tick != 124:
				continue
			var head: Basis = pose.root.basis * pose.fk()[HumanSkeleton.HEAD].basis
			var eyes: Vector3 = _eye_axis(head, pose.attention)
			var error: float = rad_to_deg(eyes.angle_to(pose.look_at_dir))
			var face: float = rad_to_deg(head.z.angle_to(pose.look_at_dir))
			if tick == 66:
				check(error > 20.0 and error > face + 8.0, "eyes break contact before the head turns")
			else:
				check(error < 1.0, "seated gaze before and after the break, yaw %.2f, error %.2f" % [yaw, error])
				if tick == 124:
					check(face > 8.0, "head is still turning back")
		pose.react(HumanPose.REACT_STOP, Vector3.FORWARD)
		pose.update(dt)
		check(pose.attention == Vector4.ZERO, "reaction takes priority over tracking")


# Hold a quiet moment without the aside or listener nod. Compare to a
# level target on the same beat to cancel posture and head roll.
func test_near_conversation_shares_partner_height_with_the_eyes() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	const Street = preload("res://devtools/people_street_profile.gd")
	const DT := 1.0 / 60.0
	const HEIGHT := 0.33
	const DISTANCE := 1.25
	var elevation := atan2(HEIGHT, DISTANCE)
	for resident: Dictionary in Cast.RESIDENTS:
		var body := BodyParams.from_identity(resident)
		for yaw: float in [0.0, Street.HEADING]:
			var poses: Array[HumanPose] = []
			for dy: float in [0.0, -HEIGHT, HEIGHT]:
				var pose := HumanPose.new(body)
				pose.activity = HumanPose.ACT_TALK
				pose.outdoors = true
				pose.snap(Vector3.ZERO, yaw)
				pose.talk_phase = 0.45
				pose.look_at_dir = Vector3(0.0, dy, DISTANCE)
				poses.append(pose)
			var least := INF
			var most := -INF
			var worst := 0.0
			var weight := 1.0
			for tick: int in range(-90, 30):
				var level := 0.0
				for pose: HumanPose in poses:
					pose.update(DT)
					if tick < 0:
						continue
					var head := (pose.root * pose.fk()[HumanSkeleton.HEAD]).basis
					var sight := _eye_axis(head, pose.attention)
					worst = maxf(worst, sight.angle_to(pose.look_at_dir))
					weight = minf(weight, pose.attention.w)
					var pitch := asin(pose.attention.y / HumanPose.EYE_RADIUS_UV)
					if pose.look_at_dir.y == 0.0:
						level = pitch
					else:
						var change := signf(pose.look_at_dir.y) * (pitch - level)
						least = minf(least, change)
						most = maxf(most, change)
			var label := "resident %d yaw %.2f" % [body.id, yaw]
			check(weight > 0.99 and worst < deg_to_rad(1.0), "%s eye aim error %.2f deg" % [label, rad_to_deg(worst)])
			check(least > deg_to_rad(1.0) and most < 0.5 * elevation,
				"%s eye contribution %.2f to %.2f deg" % [label, rad_to_deg(least), rad_to_deg(most)])


# During the first hand accent the chin rises and the speaker glances
# down and aside. Both the break and return must stay within reach.
func test_glance_below_a_shorter_partner_stays_in_reach() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	const Street = preload("res://devtools/people_street_profile.gd")
	for resident: Dictionary in Cast.RESIDENTS:
		for hz: int in [30, 60]:
			var pose := HumanPose.new(BodyParams.from_identity(resident))
			pose.activity = HumanPose.ACT_TALK
			pose.outdoors = true
			pose.snap(Vector3.ZERO, Street.HEADING)
			pose.look_at_dir = Vector3(0.0, -0.48, 1.25)
			var aside := pose.look_at_dir.rotated(Vector3.UP, 0.44 if pose._bias > 0.0 else -0.44)
			aside.y -= 0.11 * aside.length()
			var max_error := 0.0
			var weight := 1.0
			for tick: int in range(-3 * hz / 2, 3 * hz):
				pose.talk_phase = maxf(0.0, float(tick) / (8 * hz))
				pose.update(1.0 / hz)
				if pose.talk_phase < 0.135 or (pose.talk_phase > 0.239 and pose.talk_phase < 0.26):
					continue
				var aim := aside if pose.talk_phase <= 0.239 else pose.look_at_dir
				var head := (pose.root * pose.fk()[HumanSkeleton.HEAD]).basis
				weight = minf(weight, pose.attention.w)
				max_error = maxf(max_error, _eye_axis(head, pose.attention).angle_to(aim))
			check(weight > 0.99 and max_error < deg_to_rad(1.0),
				"resident %d at %d Hz misses glance by %.2f degrees" % [resident.id, hz, rad_to_deg(max_error)])


func test_talkers_turn_to_each_other() -> void:
	var sys: PeopleSystem = _system()
	sys.set_process(false)
	sys.near_count = 2
	sys._on_identity([_ident(101, 0, 38, 1.55), _ident(102, 1, 37, 1.9)])
	var a: Person = sys.people[101]
	var b: Person = sys.people[102]
	for p: Person in [a, b]:
		var joints: PackedVector3Array = HumanSkeleton.joints(p.params)
		sys._mesh_cache[p.id] = [HumanMesh.to_mesh(HumanMesh.build(p.params)), HumanSkeleton.make_skin(joints), joints]
		p.place = {"building": 4, "storey": 0, "room": 3}
	# Slightly offset, different heights. Both start in the same room.
	a.push(0.0, Vector3.ZERO, 0.0, 0.0, HumanPose.ACT_TALK, 3)
	b.push(0.0, Vector3(0.7, 0.0, 1.2), PI, 0.0, HumanPose.ACT_TALK, 3)
	var turns := Vector2i.ZERO
	var overlap: int = 0
	var gaze: int = 0
	var speaking := Vector2i.ZERO
	var simultaneous: int = 0
	var listener_max: float = 0.0
	var nod_frames: int = 0
	var head_error: float = 0.0
	var eye_error: float = 0.0
	var lift: float = 0.0
	for frame: int in 330:
		sys._process_body(1.0 / 30.0)
		if frame < 30:
			continue
		var a_g: Array[Transform3D] = a.pose.fk()
		var b_g: Array[Transform3D] = b.pose.fk()
		var head_a: Transform3D = a.pose.root * a_g[HumanSkeleton.HEAD]
		var head_b: Transform3D = b.pose.root * b_g[HumanSkeleton.HEAD]
		var line: Vector3 = head_a.origin.direction_to(head_b.origin)
		if line.dot(head_a.basis.z) > 0.985 and line.dot(-head_b.basis.z) > 0.985:
			gaze += 1
		var raised_a: bool = maxf(a_g[HumanSkeleton.L_HAND].origin.z, a_g[HumanSkeleton.R_HAND].origin.z) > 0.25
		var raised_b: bool = maxf(b_g[HumanSkeleton.L_HAND].origin.z, b_g[HumanSkeleton.R_HAND].origin.z) > 0.25
		if raised_a:
			turns.x += 1
		if raised_b:
			turns.y += 1
		if raised_a and raised_b:
			overlap += 1
		if a.pose.speech.x > 0.25:
			speaking.x += 1
		if b.pose.speech.x > 0.25:
			speaking.y += 1
		if minf(a.pose.speech.x, b.pose.speech.x) > 0.01:
			simultaneous += 1
		for p: Person in [a, b]:
			if p.pose.talk_phase > 0.5:
				listener_max = maxf(listener_max, p.pose.speech.length())
			var phase: float = p.pose.talk_phase
			var signal_uv: Vector4 = p.rig._attention
			check(signal_uv.w == 1.0 and signal_uv == p.pose.attention, "paired rig receives eye control")
			if phase >= 0.76 and phase <= 0.85:
				var head: Basis = head_a.basis if p == a else head_b.basis
				var aim: Vector3 = p.pose.look_at_dir
				head_error = maxf(head_error, rad_to_deg(head.z.angle_to(aim)))
				eye_error = maxf(eye_error, rad_to_deg(_eye_axis(head, signal_uv).angle_to(aim)))
				lift = maxf(lift, signal_uv.z)
				nod_frames += 1
			elif phase >= 0.86:
				check(signal_uv.z == 0.0, "listener brow settles")
			check(p.rig.get_bone_pose_rotation(HumanSkeleton.JAW).is_equal_approx(p.pose.rot[HumanSkeleton.JAW]), "rig follows jaw")
	print("    paired conversation, 300 frames: gesturing %v, overlap %d, mutual gaze %d" % [turns, overlap, gaze])
	print("    mouth opening > 25%% %v, simultaneous %d, peak listener %.4f" % [speaking, simultaneous, listener_max])
	print("    %d nod frames, peak deviation from partner, head %.2f deg, eyes %.3f deg, brow %.2f" % [nod_frames, head_error, eye_error, lift])
	check(nod_frames > 25 and head_error > 3.0 and eye_error < 0.5, "eyes compensate through listening nods")
	check(lift > 0.6 and lift <= 1.0, "listener responds with a bounded brow lift")
	check(speaking.x > 30 and speaking.y > 30, "both speakers articulate")
	check(simultaneous == 0 and listener_max < 0.001, "listener rests through the other turn")
	check(turns.x > 15 and turns.y > 15, "each speaker gestures %v" % turns)
	check(overlap < 10, "turns alternate, %d overlapping frames" % overlap)
	check(gaze > 210, "both faces aim within ten degrees for %d / 300 frames" % gaze)
	sys.near_count = 0
	sys._process_body(1.0 / 30.0)
	check(a.pose.crowd_pitch < -0.08 and b.pose.crowd_pitch > 0.08, "keep neck inclination on demotion")
	check(a.pose.talk_phase < 0.0 and b.pose.talk_phase < 0.0, "crowd tier has no stale paired phase")
	check(a.pose.speech == Vector2.ZERO and b.pose.speech == Vector2.ZERO, "no stale mouth on demotion")
	check(a.pose.attention == Vector4.ZERO and b.pose.attention == Vector4.ZERO, "clear paired gaze on demotion")
	sys.near_count = 2
	a.place["room"] = 2
	sys._process_body(1.0 / 30.0)
	check(a.pose.look_at_dir == Vector3.ZERO and b.pose.look_at_dir == Vector3.ZERO, "no staring through a wall")
	check(a.rig._attention == Vector4.ZERO and b.rig._attention == Vector4.ZERO, "unpaired faces resume independent glances")


func test_crowd_speech_matches_the_detailed_jaw() -> void:
	const DT := 1.0 / 60.0
	for seated: bool in [false, true]:
		var body := BodyParams.from_identity(_ident(114 if seated else 113, 1, 34, 1.74))
		var shared := HumanPose.new(body)
		var detailed := HumanPose.new(body)
		for pose: HumanPose in [shared, detailed]:
			pose.activity = HumanPose.ACT_TALK
			pose.seated_by_height = seated
			pose.snap(Vector3.UP * (0.45 if seated else 0.0), 0.0)
		var open_frames := 0
		for tick: int in 480:
			var turn := float(tick) / 480.0
			detailed.talk_phase = turn
			detailed.update(DT)
			shared.update_crowd(DT, turn)
			check_near(shared.crowd_jaw, detailed.speech.x, 0.00001, "same opening on both tiers")
			if shared.crowd_jaw > 0.25:
				open_frames += 1
			if tick >= 240 or (tick >= 93 and tick < 102):
				check(shared.crowd_jaw == 0.0, "rest during the breath and reply")
		check(shared._crowd_settled and open_frames > 60, "the jaw keeps moving with cached legs")
		for entering: bool in [false, true]:
			shared.activity = HumanPose.ACT_TALK
			for tick: int in 90:
				shared.update_crowd(DT, 0.12)
				if shared.crowd_jaw > 0.5:
					break
			check(shared.crowd_jaw > 0.5, "speaking before interruption")
			if entering:
				shared.snap(Vector3.ZERO, 0.0)
			else:
				shared.activity = HumanPose.ACT_IDLE
				for tick: int in 6:
					shared.update_crowd(DT)
			check(shared.crowd_jaw == 0.0, "no stale opening on entry or after interruption")


func test_crowd_speech_alternates_across_tiers() -> void:
	var sys := _system()
	sys.set_process(false)
	sys.camera.position = Vector3(0.0, 1.6, -5.0)
	sys._on_identity([_ident(101, 0, 38, 1.55), _ident(102, 1, 37, 1.9)])
	var a: Person = sys.people[101]
	var b: Person = sys.people[102]
	var joints := HumanSkeleton.joints(a.params)
	sys._mesh_cache[a.id] = [HumanMesh.to_mesh(HumanMesh.build(a.params)), HumanSkeleton.make_skin(joints), joints]
	a.push(0.0, Vector3.ZERO, 0.0, 0.0, HumanPose.ACT_TALK, 2)
	b.push(0.0, Vector3.BACK * 1.4, PI, 0.0, HumanPose.ACT_TALK, 2)
	const DT := 1.0 / 30.0
	var resting_arms := HumanPose._pack_arms(-0.08, 0.21, -0.08, 0.21)
	var changes := 0
	sys.near_count = 1
	for pair: int in 2:
		var speaking := Vector2i.ZERO
		for frame: int in 240:
			var last := a.pose.speech.x if a.tier == 2 else a.pose.crowd_jaw
			# Switch the first resident mid-word in both directions.
			if changes == pair and last > 0.5:
				sys.near_count = pair
				changes += 1
			sys._process_body(DT)
			var opening := a.pose.speech.x if a.tier == 2 else a.pose.crowd_jaw
			check(absf(opening - last) <= 10.0 * DT + 0.00001, "no jaw pop on a tier change")
			check(b.tier == 1 and a.tier == 1 + sys.near_count, "same pair visible")
			check(minf(opening, b.pose.crowd_jaw) == 0.0, "only the speaker moves their jaw")
			if opening > 0.25:
				check(b.pose.crowd_arm == resting_arms, "the listening partner holds both arms still")
			speaking.x += int(opening > 0.25)
			speaking.y += int(b.pose.crowd_jaw > 0.25)
		check(speaking.x > 20 and speaking.y > 20, "both members spoke %v" % speaking)
	check(changes == 2, "both handoffs happened during speech")


func test_crowd_speech_eyes_lead_the_head_and_release() -> void:
	const DT := 1.0 / 60.0
	for side: int in [-1, 1]:
		var sys := _system()
		sys.set_process(false)
		sys.camera.position = Vector3(0.0, 1.6, -5.0)
		sys.near_count = 0
		sys._on_identity([_ident(101, 0, 38, 1.55), _ident(102, 1, 37, 1.9)])
		var a: Person = sys.people[101]
		var b: Person = sys.people[102]
		for p: Person in [a, b]:
			p.place = {"building": 4, "storey": 0, "room": 3}
		a.push(0.0, Vector3.ZERO, 0.0, 0.0, HumanPose.ACT_TALK, 3)
		b.push(0.0, Vector3(side, 0.0, 1.0), PI, 0.0, HumanPose.ACT_TALK, 3)
		var elevation := atan2(b.params.eye_y - a.params.eye_y, sqrt(2.0))
		for tick: int in 60:
			var before := a.pose.crowd_yaw
			var pitch := a.pose.crowd_pitch
			sys._process_body(DT)
			check(absf(a.pose.crowd_yaw - before) <= 3.2 * DT, "bounded neck turn")
			check(absf(a.pose.crowd_pitch - pitch) <= 3.2 * DT, "bounded neck pitch")
			if tick == 9:
				check(absf(a.pose.crowd_yaw - b.pose.crowd_yaw) > 1.0 / 64.0, "two turn rates remain distinct at mesh precision")
			for p: Person in [a, b]:
				var up := 1.0 if p == a else -1.0
				check(side * p.pose.attention.x > 0.0039, "both eyes turn towards the partner")
				if tick < 3:
					check(absf(p.pose.crowd_yaw) < 0.0001, "eyes move before the head")
					check(up * p.pose.attention.y > 0.0039 and absf(p.pose.crowd_pitch) < 0.0001, "vertical saccade leads pitch")
				if tick == 59:
					check(side * p.pose.crowd_yaw > 0.4 and absf(p.pose.crowd_yaw) <= 0.45, "limited turn")
					var share := -up * p.pose.crowd_pitch / elevation
					check(share > 0.60 and share < 0.85 and up * p.pose.attention.y > 0.0, "neck and eyes share the vertical turn")
				check(p.pose.look_at_dir == Vector3.ZERO, "no stored target for the next rig")
		# The same line in space becomes invalid behind a room boundary.
		b.place["room"] = 4
		for tick: int in 60:
			sys._process_body(DT)
			check(a.pose.attention == Vector4.ZERO and b.pose.attention == Vector4.ZERO, "no gaze through the wall")
		check(maxf(absf(a.pose.crowd_yaw), absf(b.pose.crowd_yaw)) < 0.005, "unpaired heads return to rest")
		check(a.pose.crowd_pitch == 0.0 and b.pose.crowd_pitch == 0.0, "both inclinations release")


func test_crowd_speech_seat_and_eye_height() -> void:
	const DT := 1.0 / 60.0
	for seated: bool in [false, true]:
		var sys := _system()
		sys.set_process(false)
		sys.camera.position = Vector3(0.0, 1.6, -5.0)
		sys.near_count = 0
		sys._on_identity([_ident(101, 1, 38, 1.75), _ident(102, 1, 38, 1.75)])
		var a: Person = sys.people[101]
		var b: Person = sys.people[102]
		var seat := Vector3.UP * (0.45 if seated else 0.0)
		a.push(0.0, seat, 0.0, 0.0, HumanPose.ACT_TALK, 2)
		b.push(0.0, Vector3.BACK * 1.4, PI, 0.0, HumanPose.ACT_TALK, 2)
		# The simple test world has no terrain. Seed the same cached
		# floor for the seat and the standing partner.
		a.floor_valid = true
		a.floor_at_pos = seat
		for tick: int in 60:
			sys._process_body(DT)
		check(a.pose.seated_by_height == seated, "seat support resolved")
		if not seated:
			check(absf(a.pose.crowd_pitch) < 0.001 and absf(b.pose.crowd_pitch) < 0.001, "level conversation")
			var nod := 0.0
			for tick: int in 240:
				sys._process_body(DT)
				nod = maxf(nod, b.pose.crowd_pitch)
			check(nod >= 0.025 and nod <= 0.04, "a small visible nod during the reply")
			check(b.pose.crowd_pitch < 0.001, "listener recovers eye level")
			continue
		var elevation := atan2(a.params.hip_y - 0.095 - seat.y, 1.4)
		for p: Person in [a, b]:
			var share := p.pose.crowd_pitch / (-elevation if p == a else elevation)
			check(share > 0.60 and share < 0.85, "seated eyes are lower despite the raised seat")
		b.push(0.0, Vector3.BACK, PI, 0.0, HumanPose.ACT_TALK, 2)
		for tick: int in 60:
			sys._process_body(DT)
		check_near(a.pose.crowd_pitch, -0.225, 0.002, "seated partner looks up to the neck limit")
		check_near(b.pose.crowd_pitch, 0.225, 0.002, "standing partner looks down to the neck limit")
		var slot := a.template * sys.crowd.capacity
		var red := absf(sys.crowd._all[slot * CrowdRenderer.STRIDE + 12])
		check(red > 0.0 and red < 1.0, "inclination reaches the shared mesh")
		var joints := HumanSkeleton.joints(a.params)
		sys._mesh_cache[a.id] = [HumanMesh.to_mesh(HumanMesh.build(a.params)), HumanSkeleton.make_skin(joints), joints]
		sys.near_count = 1
		sys._process_body(DT)
		check(a.tier == 2 and (a.pose.head_rotation() * Vector3.BACK).y > 0.15, "upward look survives promotion")
		b.pose.snap(b.pos, b.heading)
		check(b.pose.crowd_pitch == 0.0 and b.pose.attention == Vector4.ZERO, "snap clears vertical tracking")


func test_crowd_speech_partner_distance_bound() -> void:
	var sys := _system()
	sys.set_process(false)
	sys.near_count = 0
	var positions := [Vector3.BACK * 2.0, Vector3.BACK * 6.0, Vector3(1.5, 0.0, 6.0),
		Vector3.BACK * 6.5, Vector3.BACK * 7.0, Vector3.BACK * 8.5]
	for i: int in positions.size():
		sys._on_identity([_ident(100 + i, 1, 38, 1.75)])
		var p: Person = sys.people[100 + i]
		p.place = {"building": 4, "storey": 0, "room": 2 if i == 3 else 3}
		p.push(0.0, positions[i], 0.0, 0.0, HumanPose.ACT_TALK, 3)
	sys._process_body(1.0 / 60.0)
	var speaker: Person = sys.people[101]
	sys._partner_turn(speaker)
	check(speaker.pose.look_at_dir.is_equal_approx(Vector3.BACK), "closer match after a sideways candidate and a nearer person behind a wall")


func test_crowd_walking_glance() -> void:
	var sys := _system()
	sys.set_process(false)
	var renderer := sys.crowd
	var knee_error := 0.0
	var first_turns: Array[float] = []
	for seed_value: int in [51, 52]:
		var d := BodyParams.canonical("male")
		d.appearance_seed = seed_value
		var p := BodyParams.from_identity(d)
		var side := 1.0 if seed_value == 51 else -1.0
		for hz: int in [20, 30, 60]:
			var pose := HumanPose.new(p)
			pose.snap(Vector3.ZERO, 0.0)
			pose.activity = HumanPose.ACT_WALK
			var peak := 0.0
			var dt := 1.0 / hz
			var previous := 0.0
			var onset := -1.0
			for tick: int in 3 * hz:
				pose.pos.z += 1.35 * dt
				pose.update_crowd(dt)
				renderer.begin()
				renderer.add(0, pose.crowd_root, Vector3i.ZERO, true, pose.crowd_arm,
					pose.crowd_hip_l, pose.crowd_knee_l, pose.crowd_hip_r, pose.crowd_knee_r,
					pose.crowd_load, pose.crowd_yaw)
				var word := renderer._all[17]
				var step := floori(word * 0.25)
				var angle := step / 64.0
				knee_error = maxf(knee_error, absf(word - 4.0 * step - pose.crowd_knee_l))
				if onset < 0.0 and absf(angle) > 0.02:
					onset = tick * dt
				peak = maxf(peak, angle * side)
				check(absf(angle - previous) < 3.2 * dt, "gradual head turn")
				check_near(angle, pose.crowd_yaw, 0.008, "head angle round trip")
				check(pose.crowd_root.basis == Basis.IDENTITY, "walk direction remains straight")
				previous = angle
			if hz == 60:
				first_turns.append(onset)
			print("    seed %d at %d Hz peak %.2f degrees onset %.3f s" % [seed_value, hz, rad_to_deg(peak), onset])
			check(peak > 0.18 and peak < 0.38, "glance to the expected side")
			check(absf(previous) < 0.02, "return to forward attention")
	check(absf(first_turns[1] - first_turns[0]) > 0.4, "adjacent seeds look at different times")
	print("    left knee max error %.8f rad" % knee_error)
	check(knee_error < 0.00001, "glances preserve knee precision")


func test_crowd_weight_transfer() -> void:
	var sys := _system()
	sys.set_process(false)
	var renderer := sys.crowd
	var pose := HumanPose.new(renderer.templates[0])
	pose.snap(Vector3.ZERO, 0.0)
	pose.activity = HumanPose.ACT_WALK
	var low := 0
	var high := 0
	var max_error := 0.0
	for tick: int in 240:
		if tick < 150:
			pose.pos.z += 1.35 / 60.0
		pose.update_crowd(1.0 / 60.0)
		renderer.begin()
		renderer.add(0, pose.crowd_root, Vector3i.ZERO, true, pose.crowd_arm,
			pose.crowd_hip_l, pose.crowd_knee_l, pose.crowd_hip_r, pose.crowd_knee_r, pose.crowd_load, pose.crowd_yaw)
		var word := renderer._all[19]
		var step := floori(word * 0.25)
		max_error = maxf(max_error, absf(word - 4.0 * step - pose.crowd_knee_r))
		if tick >= 60 and tick < 150:
			low = mini(step, low)
			high = maxi(step, high)
			var load_target := cos(TAU * (pose.phase - 0.31))
			check_near(float(step) / 31.0, load_target, 0.025, "transfer toward stance leg")
	print("    load steps %d to %d, knee error %.8f rad" % [low, high, max_error])
	check(low == -31 and high == 31, "both mid-stance peaks reached")
	check(max_error < 0.00001, "knee precision preserved")
	check(absf(pose.crowd_load) < 0.01, "standing settles to centre")
	renderer.commit()
	check_eq(renderer._last[0], 1, "walker submitted")
	renderer.begin()
	renderer.commit()
	check_eq(renderer._last[0], 0, "empty template hidden")


func test_crowd_arm_word() -> void:
	# Exercise the actual float32 precision used by the MultiMesh buffer.
	var word := PackedFloat32Array([HumanPose._pack_arms(-0.36, 1.17, 0.08, 2.37)])
	var packed: int = int(word[0])
	check_near(float(packed & 63) / 24.0 - 1.0, -0.36, 0.021, "left arm")
	check_near(float((packed >> 6) & 63) / 24.0, 1.17, 0.021, "left elbow")
	check_near(float((packed >> 12) & 63) / 24.0 - 1.0, 0.08, 0.021, "right arm")
	check_near(float((packed >> 18) & 63) / 24.0, 2.37, 0.021, "right elbow")


# The satchel-side fingers used to pass through the trousers for the
# first few near frames. Check both skinned outlines as the thigh rises.
func test_satchel_hand_clears_thigh_on_promotion() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var p := BodyParams.from_identity(Capture.RESIDENTS[0])
	check_eq(p.bag, BodyParams.Bag.SATCHEL, "outdoor satchel walker")
	var pose := HumanPose.new(p)
	pose.activity = HumanPose.ACT_WALK
	pose.outdoors = true
	pose.snap(Vector3.ZERO, 0.0)
	for tick: int in 40:
		pose.pos.z += 1.425 / 20.0
		pose.update_crowd(1.0 / 20.0)
	pose.phase = 0.125
	var mesh := HumanMesh.new()
	mesh.p = p
	mesh.j = pose.joints
	var wrist := mesh._arm(1.0, HumanMesh.ARM_SIDES)
	mesh._hand(1.0, HumanMesh.HAND_SIDES, wrist)
	mesh._leg(1.0, 16)
	var gap := INF
	for tick: int in 12:
		pose.pos.z += 1.425 / 60.0
		pose.update(1.0 / 60.0)
		var g := pose.fk()
		var hand := INF
		var thigh := -INF
		for i: int in mesh._v.size():
			var part := mesh._c0[4 * i]
			if part != HumanMesh.PART_HAND and part != HumanMesh.PART_LEG:
				continue
			var x := 0.0
			for k: int in 4:
				var j := 4 * i + k
				if mesh._w[j] > 0.0:
					var bone := mesh._bones[j]
					x += mesh._w[j] * (g[bone] * (mesh._v[i] - pose.joints[bone])).x
			if part == HumanMesh.PART_HAND:
				hand = minf(hand, x)
			else:
				thigh = maxf(thigh, x)
		gap = minf(gap, hand - thigh)
	print("    left hand to trouser seam %.1f mm" % (gap * 1000.0))
	check(is_finite(gap) and gap > 0.0, "hand stays outside the thigh from the first near frame")


func test_satchel_follows_outdoor_wardrobe() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	p.seed = 98
	p.bag = BodyParams.Bag.SATCHEL
	var pose := HumanPose.new(p)
	pose.snap(Vector3.ZERO, 0.0)
	pose.activity = HumanPose.ACT_WALK
	pose.outdoors = true
	var clearance: float = INF
	for i: int in 180:
		pose.pos.z += 1.4 / 60.0
		pose.update(1.0 / 60.0)
		if i >= 60:
			var g: Array[Transform3D] = pose.fk()
			var wrist: Vector3 = g[HumanSkeleton.L_HAND].origin - g[HumanSkeleton.HIPS].origin
			if wrist.z > 0.08:
				clearance = minf(clearance, wrist.x - (0.83 * p.hip_half_w + 0.112 * p.height / 1.75))
	check(is_finite(clearance) and clearance > 0.015, "left wrist clears the satchel by %.1f mm" % (1000.0 * clearance))
	check(pose.fk()[HumanSkeleton.R_HAND].origin.y > p.hip_y + 0.22, "right hand steadies the strap")
	pose.outdoors = false
	pose.activity = HumanPose.ACT_IDLE
	for i: int in 90:
		pose.update(1.0 / 60.0)
	check(pose.fk()[HumanSkeleton.R_HAND].origin.y < p.hip_y, "hand relaxes after putting the satchel away")


# Check against the posed shirt surface. Rigid rest-pose bounds miss the
# forearm cutting through the wearer as the upper body turns.
func test_strap_arm_clears_shirt() -> void:
	var d := BodyParams.canonical("female")
	d.merge({"appearance_seed": 86, "build": 185, "hair_style": 4, "skin": 120}, true)
	var p := BodyParams.from_identity(d)
	p.bag = BodyParams.Bag.SATCHEL
	var pose := HumanPose.new(p)
	pose.snap(Vector3.ZERO, 0.0)
	pose.outdoors = true
	pose.activity = HumanPose.ACT_WALK
	var mesh: Array = HumanMesh.build(p)
	var v: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var weights: PackedFloat32Array = mesh[Mesh.ARRAY_WEIGHTS]
	var bones: PackedInt32Array = mesh[Mesh.ARRAY_BONES]
	var parts: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var gap: float = INF
	for frame: int in 120:
		pose.pos.z += 1.16 / 60.0
		pose.update(1.0 / 60.0)
		if frame < 60 or frame % 10 != 9:
			continue
		var g: Array[Transform3D] = pose.fk()
		var elbow: Vector3 = g[HumanSkeleton.R_LOWER_ARM].origin
		var wrist: Vector3 = g[HumanSkeleton.R_HAND].origin
		check(wrist.y > p.hip_y + 0.2, "wrist near the strap")
		for k: int in v.size():
			if parts[k * 4] != HumanMesh.PART_TRUNK or v[k].z < 0.0 or v[k].y < p.hip_y:
				continue
			var point := Vector3.ZERO
			for j: int in 4:
				var idx: int = k * 4 + j
				var bone: int = bones[idx]
				if weights[idx] > 0.0:
					point += weights[idx] * (g[bone] * (v[k] - pose.joints[bone]))
			var closest: Vector3 = Geometry3D.get_closest_point_to_segment(point, elbow, wrist)
			gap = minf(gap, closest.distance_to(point))
	check(is_finite(gap) and gap > 0.04, "forearm axis to shirt %.1f mm" % (1000.0 * gap))


func test_late_walk_snapshots_rebuild_contacts() -> void:
	# A 1.685 m backlog consumed in a single 100 ms frame made the
	# clinic pedestrian sprint, then crouch to reach old contact points.
	for crowd_first: bool in [false, true]:
		var p := BodyParams.from_identity(BodyParams.canonical("male"))
		var pose := HumanPose.new(p)
		pose.activity = HumanPose.ACT_WALK
		pose.reported_speed = 1.4 if crowd_first else 0.0
		pose.snap(Vector3.ZERO, 0.0)
		for i: int in 90:
			pose.pos.z += 1.4 / 60.0
			pose.update(1.0 / 60.0)
		var clamps: int = pose.stat_ik_clamped
		var steps: int = pose.steps
		var min_height: float = INF
		var peak: float = 0.0
		for i: int in 4:
			pose.pos.z += 1.685
			if crowd_first and i < 3:
				pose.update_crowd(0.1)
			else:
				pose.update(0.1)
				min_height = minf(min_height, pose.hips_pos.y)
			peak = maxf(peak, pose.speed)
		check(peak < 1.7, "a late walking sample is not a sprint (%.2f m/s)" % peak)
		check(pose.w_run < 0.01, "no false running pose")
		check(min_height > p.hip_y - 0.14, "pelvis after late walk %.3f m" % min_height)
		check(pose.root.origin.distance_to(pose.pos) < 0.001, "rig at latest position")
		check(pose.steps - steps <= 1, "no burst of skipped footsteps")
		check_eq(pose.stat_ik_clamped, clamps, "contacts within reach on recovery")
		var planted: int = 0
		for side: int in 2:
			if pose.feet[side].planted:
				planted += 1
				var ball: Vector3 = pose.ball_world(side)
				check(absf(ball.y - pose.joints[HumanSkeleton.L_TOES].y) < 0.001, "support foot grounded")
		check(planted > 0, "at least one contact on the first displayed frame")
		for i: int in 30:
			pose.pos.z += 1.4 / 60.0
			pose.update(1.0 / 60.0)
		check_eq(pose.stat_ik_clamped, clamps, "resumed walk keeps both legs within reach")


func test_crowd_walk_correction_threshold() -> void:
	const DT := 1.0 / 60.0
	var pose := HumanPose.new(BodyParams.from_identity(BodyParams.canonical("male")))
	pose.activity = HumanPose.ACT_WALK
	pose.reported_speed = 1.4
	for distance: float in [0.02, 0.119999, 0.120001, 1.685]:
		pose.snap(Vector3.ZERO, 0.0)
		var start := pose.phase
		pose.pos = Vector3(0.6, 0.0, 0.8) * distance
		pose.update_crowd(DT)
		var travel := distance if distance < 0.12 else 1.4 * DT
		check_near((pose.phase - start) * pose.stride, travel, 0.000001, "advance only the corrected step at %.6f m" % distance)
		check_eq(pose.root.origin.z, pose.pos.z, "keep the authoritative destination")
	# At 100 ms the speed-dependent limit is 60 cm. Reaching the
	# minimum only warrants a check, not an unconditional correction.
	pose.snap(Vector3.ZERO, 0.0)
	var before := pose.phase
	pose.pos = Vector3(0.0, 0.0, 0.2)
	pose.update_crowd(0.1)
	check_near((pose.phase - before) * pose.stride, 0.2, 0.000001, "preserve travel during a long frame")


func test_walk_correction_preserves_continuous_motion() -> void:
	var pose := HumanPose.new(BodyParams.from_identity(BodyParams.canonical("male")))
	pose.activity = HumanPose.ACT_WALK
	pose.reported_speed = 1.35
	pose.snap(Vector3.ZERO, 0.0)
	for dt: float in [1.0 / 60.0, 0.05, 0.2, 0.5]:
		for i: int in (150 if dt < 0.02 else 36):
			pose.pos.z += pose.reported_speed * dt
			pose.update(dt)
		check_near(pose.speed, pose.reported_speed, 0.001, "full travel at dt %.3f s" % dt)
	pose.activity = HumanPose.ACT_RUN
	for i: int in 90:
		pose.pos.z += 7.0 / 30.0
		pose.update(1.0 / 30.0)
	check_near(pose.speed, 7.0, 0.01, "fast running is still a run")
	check(pose.w_run > 0.99, "running weight retained")


func test_heel_can_pivot_during_a_tight_turn() -> void:
	# Turn both ways, starting on different parts of the step. Check the
	# world-space support point on every frame until that foot lifts.
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	for hz: int in [30, 60]:
		var dt: float = 1.0 / hz
		var raised: int = 0
		var wide: int = 0
		var worst: float = 0.0
		var drift: float = 0.0
		for start: int in 12:
			for direction: int in [-1, 1]:
				var pose := HumanPose.new(p)
				pose.activity = HumanPose.ACT_WALK
				pose.snap(Vector3.ZERO, 0.0)
				var pivot: Array[Vector3] = [Vector3.INF, Vector3.INF]
				for tick: int in hz * 3:
					pose.heading = direction * PI * 0.5 * smoothstep(1.0, 1.25, tick * dt - start / 24.0)
					pose.pos += Vector3(sin(pose.heading), 0.0, cos(pose.heading)) * 1.2 * dt
					pose.update(dt)
					for k: int in 2:
						var f := pose.feet[k]
						if not f.planted or f.pitch < 0.0:   # the heel is the pivot until the sole is flat
							pivot[k] = Vector3.INF
							continue
						var ball := pose.ball_world(k)
						if pivot[k].is_finite():
							drift = maxf(drift, ball.distance_to(pivot[k]))
						else:
							pivot[k] = ball
						if f.pitch < 0.1 or not pose.feet[1 - k].planted:
							continue
						raised += 1
						var error: float = absf(angle_difference(f.yaw, pose._heading_s))
						worst = maxf(error, worst)
						if error > deg_to_rad(50):
							wide += 1
		print("    %d Hz: %d/%d heel rolls over 50 deg, peak %.2f deg, ball drift %.3f mm" % [hz, wide, raised, rad_to_deg(worst), drift * 1000])
		check(raised > 60, "heel roll was exercised")
		check(drift < 0.001, "the ball of the foot holds position")
		check(wide * 100 < 6 * raised and worst < deg_to_rad(79), "limit sideways heel during load transfer")


func test_recycle_talking_rig_before_promoting_a_neighbour() -> void:
	var sys: PeopleSystem = _system()
	sys.set_process(false)
	sys.near_count = 1
	sys.near_range = 10.0
	sys.far_range = 24.0
	sys._on_identity([_ident(12, 0, 32, 1.64), _ident(13, 1, 38, 1.79)])
	var a: Person = sys.people[12]
	var b: Person = sys.people[13]
	for p: Person in [a, b]:
		var joints: PackedVector3Array = HumanSkeleton.joints(p.params)
		sys._mesh_cache[p.id] = [HumanMesh.to_mesh(HumanMesh.build(p.params)), HumanSkeleton.make_skin(joints), joints]
	a.push(0.0, Vector3.ZERO, 0.0, 0.0, HumanPose.ACT_TALK, 2)
	b.push(0.0, Vector3.BACK * 1.4, PI, 0.0, HumanPose.ACT_TALK, 2)
	sys._process_body(0.016)
	var first: HumanRig = a.rig
	check(first._attention.w == 1.0, "talker tracks a nearby crowd member")
	# Both are still visible and eligible. The nearer resident changes.
	sys.camera.position = b.pos
	sys._process_body(0.016)
	check(a.tier == 1 and b.tier == 2, "closest talker has the near slot")
	check(b.rig == first and sys.rig_nodes() == 1, "reuse the same rig on a crossing")
	# The speaker leaves as an idle resident moves back into view.
	b.place["purpose"] = 9
	a.push(1.0, Vector3.ZERO, 0.0, 0.0, HumanPose.ACT_IDLE, 2)
	var was_enabled := FrameProbe.enabled
	FrameProbe.set_enabled(true)
	var start := Time.get_ticks_usec()
	sys._process_body(0.016)
	var elapsed := Time.get_ticks_usec() - start
	var times := FrameProbe.take()
	var counts := FrameProbe.take_counts()
	var rig := PeopleSystem.rig_timing(counts, start)
	var drive := PeopleSystem.drive_timing(counts, start)
	check_eq(drive.get("duration_us"), times.get(&"people.near_drive", -1), "one resident covers all preparation")
	check_eq(drive.get("was_hidden"), false, "visible promotion needs no snap")
	check_eq(rig.get("ordinal"), 1, "reassigned rig has the sole near slot")
	check_eq(rig.get("duration_us"), times.get(&"people.near_rig", -1), "one rig covers the entire sum")
	check(not rig.is_empty() and rig.start_us + rig.duration_us <= elapsed, "rig belongs to measured update")
	FrameProbe.set_enabled(was_enabled)
	check(times.has(&"people.visibility_release") and times[&"people.visibility_release"] <= times[&"people.visibility"], "trace hidden rig release inside visibility")
	check(sys.stat_hidden == 1 and b.tier == 0 and b.rig == null, "away speaker hidden")
	check(a.rig == first and sys.rig_nodes() == 1, "reclaim hidden rig before assigning the slot")
	check(a.rig._attention == Vector4.ZERO and a.rig._speech == Vector2.ZERO, "new occupant has a neutral face")


func test_batch_setup_keeps_one_interval_and_the_frame_sum() -> void:
	var probing := FrameProbe.enabled
	FrameProbe.set_enabled(true)
	for pair: Vector2i in [Vector2i(1040, 20), Vector2i(1130, 70), Vector2i(1280, 30)]:
		FrameProbe.record_peak(&"people.batch_setup", pair.x, pair.y, &"batch_setup_start_us", &"batch_setup_max_us")
	var probes := FrameProbe.take()
	var counts := FrameProbe.take_counts()
	FrameProbe.set_enabled(probing)
	check_eq(probes[&"people.batch_setup"], 120, "frame total includes every setup")
	check_eq(PeopleSystem.batch_setup_timing(counts, 1000), {"start_us": 130, "duration_us": 70},
			"one setup interval excludes unrelated work")
	check(PeopleSystem.batch_setup_timing(counts, 1200).is_empty(), "reject stale setup")
	check(PeopleSystem.batch_setup_timing({}, 1000).is_empty(), "no setup")


func test_visibility_timing_requires_one_scan() -> void:
	var sys := _system()
	sys.set_process(false)
	sys.near_count = 0
	sys.far_range = 30.0
	sys._on_identity([_ident(77, 1, 30, 1.75), _ident(78, 0, 45, 1.66)])
	sys.people[77].push(0.0, Vector3.RIGHT, 0.0, 0.0, HumanPose.ACT_IDLE, 2)
	sys.people[78].push(0.0, Vector3.RIGHT * 45.0, 0.0, 0.0, HumanPose.ACT_IDLE, 2)
	var probing := FrameProbe.enabled
	FrameProbe.set_enabled(true)
	var start := Time.get_ticks_usec()
	sys._process_body(0.016)
	var elapsed := Time.get_ticks_usec() - start
	var probes := FrameProbe.take()
	var counts := FrameProbe.take_counts()
	var scan := PeopleSystem.visibility_timing(probes, counts, start)
	sys.far_range = 60.0
	sys._process_body(0.016)
	sys._process_body(0.016)
	var combined := PeopleSystem.visibility_timing(FrameProbe.take(), FrameProbe.take_counts(), start)
	FrameProbe.set_enabled(probing)
	check(scan.has("start_us") and scan.start_us >= 0 and scan.start_us + scan.duration_us <= elapsed,
			"visibility scan fits in its frame")
	check_eq(scan.get("duration_us"), probes.get(&"people.visibility", -1), "same measured scan")
	check_eq(scan.get("residents", -1), 2, "the scan visits hidden residents too")
	check_eq(scan.get("hidden", -1), 1, "keep the original range decision when both later appear")
	check_eq(sys.stat_crowd, 2, "both residents return at the longer range")
	check(PeopleSystem.visibility_timing(probes, {}, start).is_empty(), "no stale start")
	check(combined.is_empty(), "separate scans cannot be timed as one")


func test_visibility_preserves_reaction_time_and_camera_boundaries() -> void:
	var p := Person.new()
	p.hold = 0.25
	p.visible = true
	p.wants_rig = true
	check(not p.sample_visible(1.0, Vector3.ZERO, 0.25, 6.0, 5.0), "missing sample hidden")
	check(not p.wants_rig and not p.visible and p.hold == 0.25, "no reaction time lost before entry")
	p.push(1.0, Vector3.RIGHT * 4.0, 0.0, 2.0, HumanPose.ACT_WALK, 0)
	p.push(2.0, Vector3.RIGHT * 6.0, 0.0, 0.0, HumanPose.ACT_IDLE, 1)
	check(not p.sample_visible(1.0, Vector3.ZERO, 0.25, 6.0, 5.0), "missing identity hidden")
	p.params = BodyParams.from_identity(BodyParams.canonical("female"))
	check(p.sample_visible(1.625, Vector3.ZERO, 0.25, 6.0, 5.0), "held walker is still outside")
	check(p.dist == 4.75 and p.activity == HumanPose.ACT_WALK and not p.indoors, "sample time includes hold")
	check(not p.sample_visible(1.875, Vector3.ZERO, 0.25, 6.0, 5.0), "catch-up crosses indoor boundary")
	check(p.dist == 5.5 and p.activity == HumanPose.ACT_IDLE and p.indoors, "hidden arrival still advances")
	p.push(3.0, Vector3.RIGHT * 6.0, 0.0, 0.0, HumanPose.ACT_IDLE, 1)
	check(p.sample_visible(2.5, Vector3.RIGHT, 0.25, 6.0, 5.0), "indoor limit inclusive")
	check(not p.sample_visible(2.5, Vector3.ZERO, 0.0, 6.0, 10.0), "far limit exclusive after camera move")
	p.place["purpose"] = 9
	check(not p.sample_visible(2.5, Vector3.RIGHT, 0.0, 6.0, 5.0), "away during stationary frame")
	p.place["purpose"] = 0
	check(p.sample_visible(2.5, Vector3.RIGHT, 0.0, 6.0, 5.0), "place change visible without a new snapshot")


func test_stationary_history_rewind_and_release() -> void:
	var person := Person.new()
	for k: int in 22:
		person.push(k, Vector3.RIGHT, 0.0, 0.0, HumanPose.ACT_IDLE, 0)
	person.shift(Vector3.RIGHT)
	person.push(22, Vector3.ZERO, 1.0, 0.0, HumanPose.ACT_TALK, 1)
	person.push(23, Vector3.ZERO, 1.0, 0.0, HumanPose.ACT_TALK, 1)
	person.sample(22.5)
	check(person.indoors and person.activity == HumanPose.ACT_TALK, "stationary talker indoors")
	person.sample(21.25)
	check_near(person.heading, 0.25, 0.0001, "rewind interpolates the stationary turn")
	check(not person.indoors and person.activity == HumanPose.ACT_IDLE, "rewind restores previous activity")
	person.sample(22.5)
	person.shift(Vector3.RIGHT)
	person.sample(23.5)
	check_eq(person.pos, Vector3.LEFT, "origin shift preserved through stationary samples")
	check(person.indoors and person.activity == HumanPose.ACT_TALK, "forward sample after rewind")
	person.push(24, Vector3.LEFT, 0.0, 0.0, HumanPose.ACT_IDLE, 2)
	person.sample(20.0)
	check_eq(person.pos, Vector3.LEFT, "re-entry clears stationary history")
	check(not person.indoors and person.activity == HumanPose.ACT_IDLE, "re-entry changes stationary activity")
	# Batches drained together can share an arrival time.
	for k: int in 2:
		person.push(24, Vector3.RIGHT, 0.0, 0.0, HumanPose.ACT_TALK, 1)
	person.sample(24.0)
	check_eq(person.pos, Vector3.LEFT, "exact oldest time selects the first sample")
	person.sample(24.1)
	check_eq(person.pos, Vector3.RIGHT, "stationary suffix wins after tied arrivals")


func test_visible_stationary_suffix_obeys_delay_and_oldest_tie() -> void:
	var p := Person.new()
	p.set_identity(_ident(12, 0, 32, 1.64))
	p.push(5.0, Vector3.ZERO, 0.0, 0.0, HumanPose.ACT_IDLE, 2)
	for i: int in 2:
		p.push(5.0, Vector3.RIGHT, 1.0, 0.0, HumanPose.ACT_TALK, 1)
	check(not p.sample_visible(5.25, Vector3.ZERO, 0.0, 10.0, 0.5), "stationary indoors")
	check(p.sample_visible(5.25, Vector3.RIGHT, 0.0, 10.0, 0.5), "camera moves during stationary suffix")
	p.hold = 0.25
	check(p.sample_visible(5.25, Vector3.ZERO, 0.25, 10.0, 0.5), "delay rewinds to first tied outdoor sample")
	check(p.pos == Vector3.ZERO and p.activity == HumanPose.ACT_IDLE, "oldest sample restored")
	check(not p.sample_visible(5.5, Vector3.ZERO, 0.25, 10.0, 0.5), "release selects the indoor suffix again")
	check(p.pos == Vector3.RIGHT and p.activity == HumanPose.ACT_TALK, "resampled after rewind")


func test_batch_keeps_centimetres_across_origin_changes() -> void:
	var world := SimWorld.new()
	world.terrain = TerrainRenderer.new()
	world.add_child(world.terrain)
	var sys := PeopleSystem.new()
	world.add_child(sys)
	sys.world = world
	var batch := _batch([41, 42], [Vector3.ZERO, Vector3.ZERO], HumanPose.ACT_WALK, 2)
	batch.pos = PackedFloat64Array([28000000.01, 4096.125, -9000000.04, 27999999.88, 4096.75, -8999999.92])
	for shift: int in [0, 4]:
		world.origin = Vector3(28000000 + shift, 4096, -9000000 - shift)
		sys._on_batch(batch)
		for i: int in 2:
			var j := 3 * i
			var expected := world.world_to_local(batch.pos[j], batch.pos[j + 1], batch.pos[j + 2])
			var person := sys.person(41 + i)
			check(person.px[person.newest()] == expected, "subtract current origin before rounding local coordinates")
	sys._on_batch({})
	world.free()


func test_batch_duplicates_do_not_mask_departures() -> void:
	var sys := _system()
	sys.set_process(false)
	sys.set_physics_process(false)
	var positions: Array[Vector3] = [Vector3.RIGHT, Vector3.LEFT]
	sys._on_batch(_batch([5, 6] as Array[int], positions, HumanPose.ACT_WALK, 2))
	var staying := sys.person(5)
	# The number of entries still matches the active count, but one ID left.
	sys._on_batch(_batch([5, 5] as Array[int], positions, HumanPose.ACT_IDLE))
	check_eq(sys._residents, [staying], "count each distinct ID only once")
	check(not sys.people.has(6), "drop missing ID even when batch size is unchanged")
	check_eq(staying.n, 3, "keep both samples in arrival order")
	check_eq(staying.px[staying.newest()], Vector3.LEFT, "second occurrence is latest")


func test_push_reports_activity_before_wrap_and_reentry() -> void:
	var p := Person.new()
	for k: int in Person.RING + 3:
		var previous := p.push(1.0, Vector3.ZERO, 0.0, 0.0, k % 7, 0)
		check_eq(previous, (k - 1) % 7 if k > 0 else -1, "previous activity at sample %d" % k)
	var before := p.push(1.0, Vector3.LEFT, 0.0, 0.0, HumanPose.ACT_IDLE, 2)
	check_eq(before, (Person.RING + 2) % 7, "re-entry reports the activity before resetting history")
	check_eq(p.n, 1, "reset the history on re-entry")
	check_eq(p.push(1.0, Vector3.LEFT, 0.0, 0.0, HumanPose.ACT_WORK, 0), HumanPose.ACT_IDLE, "new history wins")


func test_resident_scans_follow_membership() -> void:
	var sys := _system()
	sys.set_process(false)
	sys.set_physics_process(false)
	sys.near_count = 0
	sys._on_place([{"id": 5}, {"id": 2}])
	sys._on_identity([_ident(2, 1, 30, 1.8), _ident(8, 0, 34, 1.7)])
	var first: Array[int] = [8, 3, 2, 5]
	var pos: Array[Vector3] = [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]
	sys._on_batch(_batch(first, pos, 0, 2))
	sys._process_body(0.016)
	sys._physics_process_body(0.016)
	check_eq(sys.stat_bodies, 4, "place, identity and batch entries all have capsules")
	check_eq(sys._residents, sys.people.values(), "arrival order, independent of batch order")
	var departed := sys.person(2)
	var staying := sys.person(3)
	sys._on_batch(_batch([3, 3, 9, 8] as Array[int], pos, 0, 2))
	check(not departed.body.is_valid(), "departure releases the capsule before the next scan")
	sys._physics_process_body(0.016)
	check_eq(sys.stat_bodies, 2, "between batch and display only the two survivors are visible")
	sys._process_body(0.016)
	sys._physics_process_body(0.016)
	check_eq(sys.stat_bodies, 3, "newcomer gains one capsule")
	check_eq(sys.people.keys(), [8, 3, 9], "departures keep the order of survivors")
	check_eq(sys._residents, sys.people.values(), "no stale or duplicate residents")
	check(sys.person(3) == staying, "survivor keeps pose history")
	sys._on_batch(_batch([] as Array[int], [] as Array[Vector3], 0))
	sys._physics_process_body(0.016)
	check(sys._residents.is_empty() and sys.stat_bodies == 0, "empty batch releases everyone")
	sys._on_batch(_batch(first, pos, 0, 2))
	check(sys.person(2) != departed and sys._residents == sys.people.values(), "clean arrival after empty batch")


func test_catch_up_capsules_follow_exact_targets() -> void:
	var sys := _system()
	sys.set_process(false)
	sys.set_physics_process(false)
	sys._on_identity([_ident(1, 1, 30, 1.8)])
	sys._on_batch(_batch([1] as Array[int], [Vector3.ZERO] as Array[Vector3], 0, 2))
	sys._process_body(0.016)
	var p: Person = sys.person(1)
	sys._physics_process_body(0.016)
	# Place can precede identity. Count the scan without adding a target.
	sys._on_place([{"id": 2}])
	var before := FrameProbe.enabled
	FrameProbe.set_enabled(true)
	var begin := Time.get_ticks_usec()
	for i: int in 4:
		sys._physics_process(0.016)
	var steps := FrameProbe.take_counts()
	var profile := FrameProbe.take()
	check_eq(steps.get(&"people_physics_steps", 0), 4, "count each catch-up step")
	check_eq(steps.get(&"people_body_reused", 0), 4, "identical capsule targets reuse the last write")
	check(not profile.has(&"people.body_write"), "no redundant physics writes")
	var longest := int(steps.get(&"people_physics_max_us", -1))
	check(longest >= 0 and longest <= int(profile.get(&"people_system.phys", 0)), "largest step fits in the measured interval")
	var start := int(steps.get(&"people_physics_start_us", -1))
	check(start >= begin and start + longest <= Time.get_ticks_usec(), "peak lies within the measured ticks")
	check_eq(steps.people_physics_residents, 2, "scan includes the resident awaiting a pose")
	check_eq(steps.people_physics_targets, 1, "count only the slowest tick's targets")
	check_eq(steps.people_physics_reused, 1, "slowest tick also reuses its target")
	check_eq(steps.people_physics_write_us, 0, "no writes during the slowest tick")
	p.pose.root.origin.x += 0.125
	sys._physics_process(0.016)
	var moved := FrameProbe.take_counts()
	var writes := FrameProbe.take()
	check(writes.has(&"people.body_write"), "a moving target still updates")
	check_eq(moved.people_physics_reused, 0, "a new sample does not inherit reuse")
	check_eq(moved.people_physics_write_us, writes.get(&"people.body_write", -1), "one tick covers all writes")
	FrameProbe.set_enabled(before)
	await physics_frames(2)
	sys._physics_process_body(0.016)
	await physics_frames(2)
	var actual: Transform3D = PhysicsServer3D.body_get_state(p.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
	var velocity: Vector3 = PhysicsServer3D.body_get_state(p.body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
	check_near(actual.origin.x, p.pose.root.origin.x, 0.0001, "motion reaches its target")
	check(velocity.length() < 0.001, "stationary capsule stops after a move")
	sys.camera.position.z = sys.collision_range + 1.0
	sys._physics_process_body(0.016)
	check(not p.body.is_valid(), "a camera move releases unchanged targets")
	sys.camera.position = Vector3.ZERO
	sys._physics_process_body(0.016)
	check(p.body.is_valid() and sys.stat_bodies == 1, "a returning capsule is recreated")
	for sit: float in [0.25, 0.5, 0.75, 1.0, 0.0]:
		p.pose.w_sit = sit
		sys._physics_process_body(0.016)
		var expected := p.pose.root.origin + Vector3.UP * (p.params.height * 0.5 * (1.0 - 0.3 * sit))
		if sit > 0.5:
			expected = p.pose.root * (p.pose.hips_pos + Vector3.UP * (0.25 * p.params.height / 1.75))
		check_eq(p.body_target, expected, "capsule follows seated transition at %.2f" % sit)


func test_capsule_boundaries_between_render_updates() -> void:
	var sys := _system()
	sys.set_process(false)
	sys.set_physics_process(false)
	sys.near_count = 0
	sys._on_identity([_ident(1, 1, 30, 1.75)])
	sys._on_batch(_batch([1] as Array[int], [Vector3(3, 0, 4)] as Array[Vector3], 0, 2))
	sys._process_body(0.016)
	var p := sys.person(1)
	# No new display frame or camera motion between these physics ticks.
	sys.collision_range = 5.0
	sys._physics_process_body(0.016)
	check(not p.body.is_valid() and sys.stat_bodies == 0, "exact collision range is excluded")
	sys.collision_range = 5.125
	sys._physics_process_body(0.016)
	check(p.body.is_valid(), "a larger range immediately admits the capsule")
	p.pose.w_lie = 0.5
	sys._physics_process_body(0.016)
	check(not p.body.is_valid(), "lying threshold immediately releases the capsule")
	p.pose.w_lie = 0.49
	sys._physics_process_body(0.016)
	check(p.body.is_valid() and sys.stat_bodies == 1, "an unchanged target still needs a new body")

	# A camera change can put the same resident exactly on a nonintegral
	# boundary. Squaring this rounded distance can admit the capsule.
	sys.camera.position = p.pos - Vector3(1, 1, 2)
	sys.collision_range = p.pos.distance_to(sys.camera.global_position)
	sys._physics_process_body(0.016)
	check(not p.body.is_valid() and sys.stat_bodies == 0, "release at rounded camera distance")
	sys.collision_range += 0.01
	sys._physics_process_body(0.016)
	check(p.body.is_valid(), "restore the capsule just inside the new range")
	sys.camera.position = Vector3.ZERO
	sys.collision_range = 5.125

	p.pose.w_sit = 1.0
	p.pose.hips_pos = Vector3(0.25, 0, 0)
	sys._physics_process_body(0.016)
	p.pose.hips_pos.z += 0.125
	sys._physics_process_body(0.016)
	var local_center := p.pose.hips_pos + Vector3.UP * (0.25 * p.params.height / 1.75)
	check_eq(p.body_target, p.pose.root * local_center, "seated hips can shift without moving the root")
	p.pose.root.basis = Basis(Vector3.UP, PI * 0.5)
	sys._physics_process_body(0.016)
	check_eq(p.body_target, p.pose.root * local_center, "a seated turn changes the capsule target")
	sys.rebase(Vector3.RIGHT)
	sys._physics_process_body(0.016)
	check_eq(p.body_target, p.pose.root * local_center, "a rebase moves an otherwise unchanged capsule")
	# The body can survive a new identity. Derive the offset from the new
	# height but keep sampling the current hips and orientation each tick.
	for height: float in [1.55, 1.89]:
		sys._on_identity([_ident(1, 1, 30, height)])
		p.pose.w_sit = 1.0
		p.pose.hips_pos = Vector3(0.1, 0.23, -0.15)
		p.pose.root = Transform3D(Basis(Vector3.RIGHT, 0.1), p.pos)
		sys._physics_process_body(0.016)
		var centre := p.pose.hips_pos + Vector3(0, 0.25 * p.params.height / 1.75, 0)
		check_eq(p.body_target, p.pose.root * centre, "seated offset follows height %.2f" % height)
		var shape := PhysicsServer3D.body_get_shape(p.body, 0)
		var size: Dictionary = PhysicsServer3D.shape_get_data(shape)
		check_near(size.height, height * 0.62, 0.00001, "new seated height")
		check_near(size.radius, sys._capsule_radius(p), 0.00001, "new shoulder width")


func test_capsule_resize_at_unchanged_centre() -> void:
	var sys := _system()
	sys.set_process(false)
	sys.set_physics_process(false)
	sys._on_identity([_ident(1, 1, 30, 1.75)])
	var p := sys.person(1)
	p.visible = true
	sys._physics_process_body(0.016)
	var body := p.body
	var shape := PhysicsServer3D.body_get_shape(body, 0)
	var standing := p.body_target
	p.pose.hips_pos = p.capsule_offset - p.seated_capsule_offset
	var before := FrameProbe.enabled
	FrameProbe.set_enabled(true)
	p.pose.w_sit = 0.51
	sys._physics_process_body(0.016)
	check_eq(p.body_target, standing, "centre stays fixed at the transition")
	var seated: Dictionary = PhysicsServer3D.shape_get_data(shape)
	check_near(seated.height, 1.085, 0.00001, "standing shape shrinks in place")
	check(FrameProbe.take().has(&"people.body_write"), "shape change is timed")
	sys._physics_process_body(0.016)
	check(not FrameProbe.take().has(&"people.body_write"), "unchanged seat needs no writes")
	FrameProbe.set_enabled(before)
	p.pose.w_sit = 0.5
	sys._physics_process_body(0.016)
	var upright: Dictionary = PhysicsServer3D.shape_get_data(shape)
	check_eq(p.body, body, "keep the active body")
	check_near(upright.height, 1.75, 0.00001, "restore standing height at the boundary")


func test_recycled_capsule_starts_at_new_owner() -> void:
	var sys: PeopleSystem = _system()
	sys.set_process(false)
	sys.set_physics_process(false)
	sys._on_identity([_ident(1, 1, 30, 1.8), _ident(2, 1, 30, 1.8)])
	sys._on_batch(_batch([1, 2] as Array[int], [Vector3.LEFT * 5, Vector3.RIGHT * 5] as Array[Vector3], 0, 2))
	sys._process_body(0.016)
	var first: Person = sys.person(1)
	var second: Person = sys.person(2)
	second.visible = false
	sys._physics_process_body(0.016)
	var capsule: RID = first.body
	await physics_frames(2)
	first.visible = false
	second.visible = true
	sys._physics_process_body(0.016)
	check(capsule.is_valid() and second.body == capsule, "second resident reuses the first capsule")
	if second.body.is_valid():
		var initial: Transform3D = PhysicsServer3D.body_get_state(second.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		check_near(initial.origin.x, second.pose.root.origin.x, 0.001, "new owner starts at destination before the next physics step")
		await physics_frames(2)
		var velocity: Vector3 = PhysicsServer3D.body_get_state(second.body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
		print("    recycled capsule speed %.1f m/s" % velocity.length())
		check(velocity.length() < 0.1, "stationary resident inherits no cross-street velocity")


# Inject the historical elapsed time, not a wall-clock stall. The probe
# must cover every catch-up step and leave the animation unchanged.
func test_near_pose_trace_covers_recovery() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	p.seed = 88
	p.hair_style = BodyParams.HAIR_LONG
	var plain := HumanPose.new(p)
	var traced := HumanPose.new(p)
	for pose: HumanPose in [plain, traced]:
		pose.snap(Vector3.ZERO, 0.0)
		pose.activity = HumanPose.ACT_WALK
		for tick: int in 60:
			pose.pos.z += 1.35 / 60.0
			pose.update(1.0 / 60.0)
		pose.pos.z += 1.35 * 0.255672
	var was_enabled: bool = FrameProbe.enabled
	FrameProbe.set_enabled(true)
	plain.update(0.255672)
	check(not FrameProbe.counts.has(&"near_steps"), "ordinary update leaves trace empty")
	check(not FrameProbe.frame.has(&"people.pose_prepare") and not FrameProbe.frame.has(&"people.pose_validate"), "untraced guards stay silent")
	var start := Time.get_ticks_usec()
	traced.update(0.255672, true)
	var elapsed := Time.get_ticks_usec() - start
	var times: Dictionary = FrameProbe.take()
	var counts: Dictionary = FrameProbe.take_counts()
	FrameProbe.set_enabled(was_enabled)
	check_eq(counts.get(&"near_steps", 0), 3, "three recovery steps")
	check_eq(counts.get(&"guide_calls", 0), 0, "a walking step skips the seated reach")
	check_eq(counts.get(&"guide_peak_called", -1), 0, "the measured interval still records the skip")
	var slowest := int(counts.get(&"slowest_leg_pair_us", 0))
	var total := int(counts.get(&"leg_pair_us", 0))
	var measured := total
	for key: StringName in [&"people.pose_webbing", &"people.pose_lap", &"people.pose_guide"]:
		check(times.has(key), "timed %s" % key)
		measured += int(times.get(key, 0))
	check(slowest > 0 and slowest <= total and measured <= int(times.get(&"people.pose_legs", 0)), "leg pair and adjustments nested within leg phase")
	measured = 0
	for key: StringName in [&"people.pose_prepare", &"people.pose_gait", &"people.pose_balance", &"people.pose_upper", &"people.pose_legs", &"people.pose_validate"]:
		check(times.has(key), "timed %s" % key)
		measured += int(times.get(key, 0))
	check(measured <= elapsed, "guards do not overlap the catch-up phases")
	var upper_us := 0
	for key: StringName in [&"people.upper_targets", &"people.upper_gaze_spine", &"people.upper_arms", &"people.upper_hair"]:
		check(times.has(key), "timed %s" % key)
		upper_us += int(times.get(key, 0))
	check(upper_us <= int(times.get(&"people.pose_upper", 0)), "upper timings nested within pose")
	var upper_start := int(counts.get(&"upper_start_us", -1))
	var upper_peak := int(counts.get(&"upper_max_us", -1))
	check(upper_peak > 0 and upper_peak <= int(times[&"people.pose_upper"]), "single upper step within recovery sum")
	check(upper_start >= start and upper_start + upper_peak <= start + elapsed, "upper window within recovery")
	var gaze := int(counts.get(&"gaze_start_us", -1))
	var spine := int(counts.get(&"spine_start_us", -1))
	var eyes := int(counts.get(&"eyes_start_us", -1))
	var peak := int(counts.get(&"gaze_max_us", -1))
	check(gaze > 0 and gaze <= spine and spine <= eyes and eyes <= gaze + peak, "one complete gaze update")
	check(peak <= int(times[&"people.upper_gaze_spine"]), "peak fits within recovery")
	check(traced.rot == plain.rot and traced.root == plain.root and traced.hand_shape == plain.hand_shape, "identical pose with tracing enabled")


func test_satchel_trace_counts_actual_reaches() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	p.bag = BodyParams.Bag.SATCHEL
	var pose := HumanPose.new(p)
	pose.snap(Vector3.ZERO, 0.0)
	pose.activity = HumanPose.ACT_SIT
	pose.outdoors = true
	var probing := FrameProbe.enabled
	FrameProbe.set_enabled(true)
	pose.update(1.0 / 60.0, true)
	var counts := FrameProbe.take_counts()
	FrameProbe.set_enabled(probing)
	check_eq(counts.get(&"guide_calls", 0), 1, "one outdoor satchel reach")
	check_eq(counts.get(&"guide_peak_called", -1), 1, "the recorded step reached for the bag")
	check_eq(counts.get(&"webbing_calls", 0), 1, "the bag moved with its wearer")
	check_eq(counts.get(&"webbing_peak_called", -1), 1, "the measured step included a satchel")


func test_standing_satchel_clears_previous_offset() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	p.bag = BodyParams.Bag.SATCHEL
	var pose := HumanPose.new(p)
	pose.activity = HumanPose.ACT_IDLE
	pose.snap(Vector3.ZERO, 0.0)
	pose.off[HumanSkeleton.WEBBING] = Vector3(-0.02, 0.14, 0.01)
	pose.update(1.0 / 60.0)
	check_eq(pose.off[HumanSkeleton.WEBBING], Vector3.ZERO, "a stationary bag has no leftover lift")


func test_webbing_trace_distinguishes_a_skipped_satchel() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	p.bag = BodyParams.Bag.NONE
	var pose := HumanPose.new(p)
	pose.snap(Vector3.ZERO, 0.0)
	var probing := FrameProbe.enabled
	FrameProbe.set_enabled(true)
	pose.update(1.0 / 60.0, true)
	var counts := FrameProbe.take_counts()
	FrameProbe.set_enabled(probing)
	check_eq(counts.get(&"webbing_calls", 0), 0, "no satchel work")
	check_eq(counts.get(&"webbing_peak_called", -1), 0, "retain an interval even for the skipped update")


func test_passing_glances() -> void:
	var ps := PeopleSystem.new()
	var traffic := VehicleTraffic.new()
	var waiter := Person.new()
	var walker := Person.new()
	for p: Person in [waiter, walker]:
		p.id = 1 if p == waiter else 2
		var d := BodyParams.canonical("female" if p == waiter else "male")
		d.appearance_seed = 442 if p == waiter else 803
		p.set_identity(d)
		p.pose.outdoors = true
		p.pose.snap(Vector3.ZERO, 0.0)
		p.visible = true
		ps.people[p.id] = p
		ps._cand.append(p)
	walker.activity = HumanPose.ACT_WALK
	walker.heading = PI / 2
	walker.speed = 1.5
	var car := VehicleTraffic.Car.new()
	car.slot = 0
	car.speed = 6.0
	car.phase = 1
	traffic._moving.append(car)
	var pedestrian_ticks := 0
	var car_ticks := 0
	var aim := Vector2.ZERO
	for tick: int in 511:
		var t := tick / 60.0
		ps._talk_clock = t
		walker.pos = Vector3(-4.6 + t * walker.speed, 0, 1.45)
		car.pose.origin = Vector3((7.0 - t) * car.speed, 0, 3.6)
		car.source = car.pose.origin
		car.target = car.source - Vector3(1.2, 0, 0)
		waiter.pose.look_at_dir = Vector3.ZERO
		var previous_yaw := waiter.pose._look_yaw
		ps._watch_passing(waiter, traffic)
		waiter.pose.update(1.0 / 60)
		if waiter.pose.look_at_dir != Vector3.ZERO:
			if waiter.watch_car == null:
				pedestrian_ticks += 1
				aim.x = minf(aim.x, waiter.pose._look_yaw)
			else:
				car_ticks += 1
				aim.y = maxf(aim.y, waiter.pose._look_yaw)
			check(absf(waiter.pose._look_yaw - previous_yaw) <= 3.21 / 60, "limit head turn speed")
			check(waiter.pose.attention.w == 1.0, "eyes track the passing subject")
	print("    pedestrian %d ticks, car %d ticks, yaw %.1f / %.1f degrees" % [pedestrian_ticks, car_ticks, rad_to_deg(aim.x), rad_to_deg(aim.y)])
	check(pedestrian_ticks >= 54 and pedestrian_ticks <= 84 and car_ticks >= 39 and car_ticks <= 69, "brief looks with release")
	check(aim.x < -0.4 and aim.y > 0.4, "turn toward each approach")
	check(waiter.pose.steps == 0 and waiter.pose.attention == Vector4.ZERO, "release gaze without stepping")
	car.pose.origin = Vector3(2, 0, 3)
	car.phase = 2
	car.speed = 0.0
	for pos: Vector3 in [Vector3(1, 0, 1), Vector3(-1, 0, -1), Vector3(-1, 3, 1)]:
		ps._talk_clock += 3.0
		walker.pos = pos
		ps._watch_passing(waiter, traffic)
		check(waiter.pose.look_at_dir == Vector3.ZERO, "ignore parked cars, receding, rear and upstairs walkers")
	ps.free()
	traffic.free()


func test_passing_sightlines() -> void:
	var ps := _system()
	ps.set_process(false)
	ps.set_physics_process(false)
	var observer := Person.new()
	var walker := Person.new()
	for p: Person in [observer, walker]:
		p.id = 1 if p == observer else 2
		p.set_identity(_ident(p.id, 1, 32, 1.75))
		p.visible = true
		ps.people[p.id] = p
		ps._cand.append(p)
	walker.activity = HumanPose.ACT_WALK
	walker.speed = 1.4
	walker.heading = PI / 2
	walker.pos = Vector3(-1, 0, 2)
	var wall := StaticBody3D.new()
	var cabin := StaticBody3D.new()
	for body: StaticBody3D in [wall, cabin]:
		var collider := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.6, 2.4, 0.1) if body == wall else Vector3(2, 1.5, 1)
		collider.shape = box
		body.add_child(collider)
		body.position = Vector3(-0.5, 1.2, 1) if body == wall else Vector3(-2, 0.75, 4)
		add(body)
	await physics_frames(2)
	var traffic := VehicleTraffic.new()
	ps._watch_passing(observer, traffic)
	check(observer.pose.look_at_dir == Vector3.ZERO, "wall hides approaching walker")
	walker.pos.x = -0.15
	ps._talk_clock += 0.25
	ps._watch_passing(observer, traffic)
	check(observer.pose.look_at_dir.x < 0.0, "emergence can trigger a look without a full cooldown")
	walker.pos.x = -1.0
	ps._talk_clock += 0.11
	observer.pose.look_at_dir = Vector3.ZERO
	ps._watch_passing(observer, traffic)
	check(observer.pose.look_at_dir == Vector3.ZERO, "release when a wall interrupts a glance")
	walker.indoors = true
	var car := VehicleTraffic.Car.new()
	car.phase = 1
	car.speed = 4.0
	car.slot = 0
	car.body = cabin.get_rid()
	car.pose.origin = Vector3(-2, 0, 4)
	car.source = car.pose.origin
	car.target = car.source + Vector3.RIGHT
	traffic._moving.append(car)
	ps._talk_clock += 5.0
	ps._watch_passing(observer, traffic)
	check(observer.pose.look_at_dir == Vector3.ZERO, "wall also hides the car")
	wall.position.x = -3.0
	await physics_frames(2)
	ps._talk_clock += 0.25
	ps._watch_passing(observer, traffic)
	check(observer.pose.look_at_dir.z == 4.0, "car cabin does not occlude itself")
	traffic.free()


func test_visible_alternative_at_corner() -> void:
	var ps := _system()
	ps.set_process(false)
	ps.set_physics_process(false)
	var observer := Person.new()
	var near := Person.new()
	var far := Person.new()
	for p: Person in [observer, near, far]:
		p.id = ps.people.size() + 1
		p.set_identity(_ident(p.id, 1, 32, 1.75))
		p.visible = true
		ps.people[p.id] = p
		ps._cand.append(p)
		if p != observer:
			p.activity = HumanPose.ACT_WALK
			p.speed = 1.5
	near.heading = PI / 2
	near.pos = Vector3(-0.75, 0, 1.2)
	far.heading = -PI / 2
	far.pos = Vector3(1.3, 0, 1.93)
	var wall := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.8, 2.2, 0.14)
	collider.shape = box
	wall.add_child(collider)
	wall.position = Vector3(-1.1, 1.1, 0.78)
	add(wall)
	await physics_frames(2)
	ps._watch_passing(observer, null)
	check(observer.pose.look_at_dir.x > 1.2, "visible walker gets attention past a blocked nearer walker")
	near.pos.x = -0.1
	ps._talk_clock += 0.25
	observer.pose.look_at_dir = Vector3.ZERO
	ps._watch_passing(observer, null)
	check(observer.watch_id == far.id, "do not switch targets as the nearer walker emerges")
	near.pos.x = -0.75
	far.indoors = true
	var traffic := VehicleTraffic.new()
	var car := VehicleTraffic.Car.new()
	car.phase = 1
	car.slot = 0
	car.speed = 4.0
	car.pose.origin = Vector3(2, 0, 4)
	car.source = car.pose.origin
	car.target = car.source + Vector3.LEFT
	traffic._moving.append(car)
	ps._talk_clock += 5.0
	observer.pose.look_at_dir = Vector3.ZERO
	ps._watch_passing(observer, traffic)
	check(observer.pose.look_at_dir.z == 4.0, "consider a visible car when the only walker is hidden")
	traffic.free()


func test_vehicle_glance_budget() -> void:
	var ps := _system()
	ps.set_process(false)
	ps.set_physics_process(false)
	var observer := Person.new()
	observer.set_identity(_ident(1, 1, 32, 1.75))
	var wall := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2, 2.4, 0.1)
	collider.shape = box
	wall.add_child(collider)
	wall.position = Vector3(-1.1, 1.2, 1)
	add(wall)
	await physics_frames(2)
	var traffic := VehicleTraffic.new()
	# Farther visible car is inserted first to exercise reordering.
	for pos: Vector3 in [Vector3(3, 0, 4), Vector3(-2, 0, 3), Vector3(-3, 0, 3)]:
		var car := VehicleTraffic.Car.new()
		car.phase = 1
		car.slot = 0
		car.speed = 4.0
		car.pose.origin = pos
		car.source = pos
		car.target = pos + Vector3.LEFT * signf(pos.x)
		traffic._moving.append(car)
	ps._watch_passing(observer, traffic)
	check(observer.pose.look_at_dir == Vector3.ZERO, "stop after two blocked candidates")
	traffic._moving.pop_back()
	ps._talk_clock += 0.25
	ps._watch_passing(observer, traffic)
	check(observer.pose.look_at_dir.x == 3.0, "second car visible past the wall")
	traffic.free()


func test_passing_gaze_shares_height_and_returns_to_level() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	const HEADING := -0.78
	var body := BodyParams.from_identity(Cast.RESIDENTS[1])
	var facing := Basis(Vector3.UP, HEADING)
	for hz: int in [30, 60, 120]:
		for rise: float in [-0.48, 0.48, -0.15]:
			var pose := HumanPose.new(body)
			pose.outdoors = true
			pose.snap(Vector3.ZERO, HEADING)
			pose._look_timer = 3.0  # Return straight ahead, without a second glance.
			var dt := 1.0 / hz
			var label := "rise %.2f at %d Hz" % [rise, hz]
			var worst := 0.0
			# The passer approaches off centre, finishing 1.25 m away.
			for tick: int in hz:
				var distance := 0.8 * (1.0 - (tick + 1) * dt)
				pose.look_at_dir = facing * Vector3(0.52, rise, 1.14 + distance)
				pose.update(dt)
				if tick >= 2 * hz / 3:
					var head := (pose.root * pose.fk()[HumanSkeleton.HEAD]).basis
					worst = maxf(worst, _eye_axis(head, pose.attention).angle_to(pose.look_at_dir))
			check(pose.attention.w == 1.0 and worst < deg_to_rad(1.0),
				"%s gaze misses by %.2f degrees" % [label, rad_to_deg(worst)])
			if absf(rise) < 0.2:
				check(absf((pose.head_rotation() * Vector3.BACK).y) < 0.02, label + " small glance stays in the eyes")
				continue
			check(signf(rise) * pose.attention.y > 0.0 and absf(pose.attention.y) < 0.009, label + " eyes retain travel")
			var pitch := asin((pose.head_rotation() * Vector3.BACK).y)
			pose.look_at_dir = Vector3.ZERO
			for tick: int in hz / 10:
				pose.update(dt)
				if tick == 0:
					var released := asin((pose.head_rotation() * Vector3.BACK).y)
					check(absf(released - pitch) < deg_to_rad(24.0) * dt, label + " ease into the return")
			var returning := (pose.root * pose.fk()[HumanSkeleton.HEAD]).basis
			check(pose.attention.w == 1.0 and signf(rise) * returning.z.y > 0.08 and _eye_axis(returning, pose.attention).angle_to(facing.z) < deg_to_rad(1.0),
				label + " gaze levels before the neck")
			for tick: int in hz:
				pose.update(dt)
			check(pose.attention == Vector4.ZERO and absf((pose.head_rotation() * Vector3.BACK).y) < 0.02,
				label + " undo the tilt before resuming idle")


func test_passing_gaze_release() -> void:
	var d := BodyParams.canonical("female")
	d.appearance_seed = 442
	for hz: int in [30, 60, 120]:
		var pose := HumanPose.new(BodyParams.from_identity(d))
		pose.outdoors = true
		pose.snap(Vector3.ZERO, 0.0)
		var peak := 0.0
		var lead := 0.0
		var closure := 0.0
		var blink_time := 0.0
		var dt := 1.0 / hz
		for tick: int in 3 * hz:
			var t := tick * dt
			var prior := pose._look_yaw
			pose.look_at_dir = Vector3(-4.5 + 4.0 * (t - 1.5), -0.44, 1.9) if t >= 1.5 and t < 2.05 else Vector3.ZERO
			pose.update(dt)
			if pose.turn_blink > 0.01:
				check(t >= 2.05 and t < 2.27, "blink confined to the large gaze release")
				closure = maxf(closure, pose.turn_blink)
				blink_time += dt
			if t >= 2.05 and t < 2.7:
				peak = maxf(peak, absf(pose._look_yaw - prior) * hz)
				if pose._look_yaw < -0.7:
					lead = maxf(lead, pose.attention.x * pose.attention.w)
		print("    %d Hz peak %.1f deg/s, leading pupil %.4f UV" % [hz, rad_to_deg(peak), lead])
		check(peak <= 3.201 and peak > 2.0, "release stays within the tracking turn limit")
		print("    blink %.3f s, peak %.3f" % [blink_time, closure])
		check(closure > 0.97 and blink_time >= 0.13 and blink_time <= 0.22, "brief lid closure on redirection")
		check(lead > 0.012, "eyes lead the head away from the lost subject")
		check(pose.attention == Vector4.ZERO and pose._look_yaw > 0.2, "resume the independent gaze")


func test_short_turn_blinks_at_low_rates() -> void:
	# Fixed rates, a fast recovery, and two steps across the hold.
	const INTERVALS := [
		[0.25], [1.0 / 15], [1.0 / 24], [1.0 / 30], [1.0 / 60], [1.0 / 120],
		[1.0 / 15, 1.0 / 120], [0.047, 0.069, 1.0 / 120],
	]
	for seed_id: int in [0, 637, 762, 999]:
		var ident := BodyParams.canonical("female")
		ident.appearance_seed = seed_id
		for times: Array in INTERVALS:
			var pose := HumanPose.new(BodyParams.from_identity(ident))
			pose.outdoors = true
			pose.snap(Vector3.ZERO, 0.0)
			pose._look_target = 0.70
			pose._look_timer = 2.0
			pose.look_at_dir = Vector3(-2.8, -0.1, 1.2)
			for tick: int in 30:
				pose.update(1.0 / 60.0)
			pose.look_at_dir = Vector3.ZERO
			var peak := 0.0
			var elapsed := 0.0
			var step := 0
			while elapsed < 0.22:
				var prior := pose.turn_blink
				var dt: float = times[mini(step, times.size() - 1)]
				pose.update(dt)
				elapsed += dt
				step += 1
				if peak == 1.0:
					check(pose.turn_blink <= prior, "one closure after a slow frame")
				var held := pose.turn_blink
				pose.update(0.0)
				check_eq(pose.turn_blink, held, "zero time preserves closure")
				peak = maxf(peak, held)
			if times[0] == 0.25:
				check_eq(peak, 0.0, "a quarter second covers the complete blink")
			else:
				check(peak > 0.999, "seed %d with intervals %s reached %.3f closure" % [seed_id, times, peak])
			check_eq(pose.turn_blink, 0.0, "eyes reopen on time")


func test_small_glance_stays_open() -> void:
	var pose := HumanPose.new(BodyParams.from_identity(BodyParams.canonical("female")))
	pose.snap(Vector3.ZERO, 0.0)
	pose.outdoors = true
	pose._look_target = 0.0
	pose._look_timer = 2.0
	for tick: int in 36:
		pose.look_at_dir = Vector3(0.18, 0, 1) if tick < 16 else Vector3.ZERO
		pose.update(1.0 / 60.0)
		check(pose.turn_blink == 0.0, "small glance leaves natural blink clock alone")


func test_eye_lead_survives_a_tier_change() -> void:
	var pose := HumanPose.new(BodyParams.from_identity(_ident(1, 0, 38, 1.65)))
	pose.snap(Vector3.ZERO, 0.0)
	pose.activity = HumanPose.ACT_WALK
	# Start a glance as the walker sets off, with no accumulated stride yet.
	pose._look_timer = 0.0
	pose.update(0.020)
	check_near(pose._eye_lead, 0.030, 1e-8, "consume the first 20 ms of the hold")
	check(pose._look_yaw == 0.0 and pose.attention.x != 0.0, "eyes move first")
	var look := pose._look_target * 0.64
	var target := clampf(look, -0.48, 0.48)
	pose.update_crowd(0.040)
	var expected := target * (1.0 - exp(-6.5 * 0.010))
	check_near(pose._look_yaw, expected, 1e-8, "only the last 10 ms turn the head")
	check_eq(pose._eye_lead, 0.0, "the hold ran out")
	pose.update_crowd(0.040)
	expected = lerpf(expected, target, 1.0 - exp(-6.5 * 0.040))
	check_near(pose._look_yaw, expected, 1e-8, "full crowd time resumes")
	pose.update(0.025)
	expected = lerpf(expected, look, 1.0 - exp(-6.5 * 0.025))
	check_near(pose._look_yaw, expected, 1e-8, "the near rig keeps the same glance")


func test_walker_eye_lead() -> void:
	var sys := _system()
	sys.set_process(false)
	var renderer := sys.crowd
	for crowd: bool in [false, true]:
		for seed_value: int in [51, 52]:
			var d := BodyParams.canonical("male")
			d.appearance_seed = seed_value
			var side := 1 if seed_value == 51 else -1
			for hz: int in [20, 30, 60]:
				var pose := HumanPose.new(BodyParams.from_identity(d))
				pose.snap(Vector3.ZERO, 0.0)
				pose.activity = HumanPose.ACT_WALK
				var eye := -1
				var head := -1
				var released := false
				var dt := 1.0 / hz
				for tick: int in 5 * hz:
					pose.pos.z += 1.35 * dt
					if crowd:
						pose.update_crowd(dt)
					else:
						pose.update(dt)
					var x := pose.attention.x
					if crowd:
						renderer.begin()
						renderer.add(0, pose.crowd_root, Vector3i(65535, 0, 0), true,
							0, 0, 0, 0, 0, 0, pose.crowd_yaw, x)
						var packed := int(renderer._all[12])
						check((packed & 0x1fffff) == 0x10ffff, "preserve shirt and outdoor flag")
						var step := packed >> 21
						x = float(step - 8 if step >= 4 else step) / 128.0
						check_near(x, pose.attention.x, 0.004, "iris offset round trip")
					if eye < 0 and x * side > 0.003:
						eye = tick
					if head < 0 and pose._look_yaw * side > 0.001:
						head = tick
					if x * side < -0.003 and pose._look_yaw * side > 0.1:
						released = true
						break
				print("    crowd %s seed %d at %d Hz eye lead %.1f ms" % [crowd, seed_value, hz, (head - eye) * dt * 1000])
				check(eye >= 0 and head > eye and (head - eye) * dt <= 0.067, "eyes move before the head")
				check(released, "eyes return while the head is still turned")


func test_crowd_segment_priority() -> void:
	var m := HumanMesh.new()
	m.crowd = true
	# Empty and rigid vertices, two bones in one segment, both orders,
	# a tie and two smaller influences that win only when combined.
	var bones := [HumanSkeleton.L_HAND, HumanSkeleton.L_LOWER_ARM, HumanSkeleton.L_UPPER_ARM, HumanSkeleton.CHEST]
	var weights := [Vector4.ZERO, Vector4(2, 0, 0, 0), Vector4(3, 1, 0, 0),
		Vector4(3, 0, 1, 0), Vector4(1, 0, 3, 0), Vector4(1, 0, 1, 0), Vector4(2, 2, 3, 1)]
	var expected := [Vector3.ZERO, Vector3(8, 8, 0), Vector3(8, 8, 0),
		Vector3(8, 7, 0.25), Vector3(7, 8, 0.25), Vector3(7, 8, 0.5), Vector3(8, 7, 3.0 / 7.0)]
	for i: int in weights.size():
		m._wreset()
		for j: int in 4:
			m._wadd(bones[j], weights[i][j])
		m._vert(Vector3.ZERO, Vector2.ZERO, HumanMesh.PART_ARM, 0.0, 0.0)
		var result := Vector3(m._c1[-4], m._c1[-3], m._c1[-2])
		check(result.is_equal_approx(expected[i]), "crowd blend for weights %s" % weights[i])


func test_near_mesh_cache_reuses_full_person_ids() -> void:
	var sys := PeopleSystem.new()
	var ids := PackedInt64Array([9007199254740992, 9007199254740993, -4294967295, 4294967297])
	var p := Person.new()
	for id: int in ids:
		p.id = id
		sys._mesh_cache[id] = []
		check(sys._ensure_mesh(p), "seeded mesh hits even before first recency update")
	for i: int in [1, 0, 1, 3]:
		p.id = ids[i]
		check(sys._ensure_mesh(p), "touching a cached rig never starts a new job")
	check_eq(sys._mesh_lru, PackedInt64Array([ids[2], ids[0], ids[1], ids[3]]), "touch each full ID once in least to most recent order")
	sys.free()


func test_crowd_load_shares_the_walk_run_transition() -> void:
	var pose := HumanPose.new(BodyParams.from_identity(BodyParams.canonical("female")))
	pose.snap(Vector3.ZERO, 0.0)
	pose.activity = HumanPose.ACT_WALK
	for speed: float in [1.4, 2.0 - 1e-9, 2.0, 2.0 + 1e-9, 2.4, 2.9, 3.2, 3.6]:
		pose.speed = speed
		pose.phase = 0.0
		pose.w_walk = 1.0
		pose.update_crowd(0.0)
		var beta := HumanPose.duty_for(speed)
		var load_target := cos(TAU * (pose.phase - beta * 0.5)) * (beta - 0.27) / 0.35
		check_near(pose.crowd_load, load_target, 1e-8, "load follows near duty at %.10f m/s" % speed)
		# At phase zero the left foot has just reached the ground.
		var height := pose.crowd_root.origin.y + pose.p.hip_y - pose.ankle_h
		var landing := pose._sagittal_angles(pose._landing_offset(beta), height)
		check_near(pose.crowd_hip_l, landing.x, 1e-5, "hip reaches the near landing position")
		check_near(pose.crowd_knee_l, landing.y, 1e-5, "knee reaches the near landing position")


func test_crowd_ankle_targets_through_walk_threshold() -> void:
	for kind: String in ["male", "female", "elder", "child", "toddler"]:
		var pose := HumanPose.new(BodyParams.from_identity(BodyParams.canonical(kind)))
		pose.activity = HumanPose.ACT_WALK
		for weight: float in [0.0, 0.01, 0.010001]:
			pose.snap(Vector3.ZERO, 0.0)
			pose.phase = 0.0
			pose.speed = 1.4
			pose.w_walk = weight
			pose.update_crowd(0.0)
			# At phase zero both shoes are flat. Above the threshold one
			# lands ahead of the pelvis while the other trails behind.
			var left := pose.l_thigh * sin(pose.crowd_hip_l) + pose.l_shin * sin(pose.crowd_hip_l - pose.crowd_knee_l)
			var right := pose.l_thigh * sin(pose.crowd_hip_r) + pose.l_shin * sin(pose.crowd_hip_r - pose.crowd_knee_r)
			var step := weight * pose.stride if weight > 0.01 else 0.0
			var ahead := HumanPose.WALK_DUTY * HumanPose.WALK_REACH * step
			check_near(left, ahead, 1e-5, kind + " leading foot")
			check_near(right, ahead - 0.5 * step, 1e-5, kind + " trailing foot")


func test_quiet_crowd_pose_releases_and_wakes() -> void:
	var pose := HumanPose.new(BodyParams.from_identity(BodyParams.canonical("female")))
	pose.activity = HumanPose.ACT_WORK
	pose.snap(0.44 * Vector3.UP, 0.0)
	pose.update_crowd(0.05)
	check(pose._crowd_settled, "supported office pose settles")
	# Even with fixed legs, a reaction consumes the clamped elapsed time.
	var seat := pose.crowd_root
	pose.react(HumanPose.REACT_STOP, Vector3.RIGHT, 0.625)
	var before := pose.t
	pose.update_crowd(0.75)
	check_eq(pose.t, before + 0.5, "retain the clock on long frames")
	check_eq(pose.react_t, 0.125, "continue reaction timing")
	pose.update_crowd(0.125)
	check_eq(pose.reaction, HumanPose.REACT_NONE, "release the reaction while still seated")
	check_eq(pose.crowd_root, seat, "keep the same support")
	# Check the channels independently. A speech interruption can leave
	# one of them active after the eyes and legs have settled.
	pose._look_yaw = 0.005
	pose.crowd_yaw = pose._look_yaw
	pose.update_crowd(0.05)
	check(pose.crowd_yaw > 0.0 and pose.crowd_yaw < 0.005, "ease the last neck turn at threshold")
	pose.crowd_pitch = 0.10
	pose.update_crowd(0.5)
	check_eq(pose.crowd_pitch, 0.0, "finish releasing pitch")
	pose.crowd_jaw = 0.75
	pose.update_crowd(0.05)
	check_eq(pose.crowd_jaw, 0.25, "keep jaw closing speed")
	pose.update_crowd(0.1)
	pose.attention = Vector4(0.01, 0.005, 0.0, 1.0)
	pose._eye_lead = 0.05
	pose.update_crowd(0.01)
	check_eq(pose.attention, Vector4.ZERO, "release remaining gaze")
	check_eq(pose._eye_lead, 0.0, "do not carry over saccade delay")
	pose.heading = 0.3
	pose.update_crowd(0.05)
	check(pose.crowd_root.basis != seat.basis, "face the new heading")
	pose.activity = HumanPose.ACT_WALK
	pose.pos += Vector3.BACK * 0.07
	pose.update_crowd(0.05)
	check(pose.w_walk > 0.0, "respond to the first step")


# Measure the shoulder line in pelvis space. The chest already takes
# one fifth of an ordinary glance. Only measure the additional turn.
static func _passing_shoulder_turn(pose: HumanPose) -> float:
	var across := pose.rot[HumanSkeleton.SPINE] * pose.rot[HumanSkeleton.CHEST] * Vector3.RIGHT
	return atan2(-across.z, across.x) - 0.2 * pose._look_yaw


func test_shoulders_follow_a_wide_passing_glance() -> void:
	const HEADING := 2.70  # One side crosses the world yaw seam.
	var body := BodyParams.from_identity(BodyParams.canonical("female"))
	body.bag = BodyParams.Bag.NONE
	for yaw: float in [-1.08, -0.24, 0.24, 1.08]:
		var reference := Vector3.ZERO
		for hz: int in [30, 60, 120]:
			var pose := HumanPose.new(body)
			pose.outdoors = true
			pose.snap(Vector3.ZERO, HEADING)
			pose._look_timer = 3.0  # Keep spontaneous turns out of the release.
			pose.look_at_dir = Basis(Vector3.UP, HEADING + yaw).z
			var dt := 1.0 / hz
			var label := "passing %.2f rad at %d Hz" % [yaw, hz]
			var early := 0.0
			var rising := 0.0
			var held := 0.0
			var peak := 0.0
			var miss := 0.0
			for tick: int in range(1, hz + 1):
				pose.update(dt)
				held = signf(yaw) * _passing_shoulder_turn(pose)
				peak = maxf(peak, absf(held))
				var face := pose.head_rotation() * Vector3.BACK
				miss = maxf(miss, absf(angle_difference(pose._look_yaw, atan2(face.x, face.z))))
				if tick == hz / 10:
					early = held
				if tick == 3 * hz / 10:
					rising = held
			var head := (pose.root * pose.fk()[HumanSkeleton.HEAD]).basis
			check(miss < deg_to_rad(1.0) and head.z.angle_to(pose.look_at_dir) < deg_to_rad(2.0),
				label + " head keeps its aim as the shoulders turn")
			check(pose.attention.w == 1.0 and _eye_axis(head, pose.attention).angle_to(pose.look_at_dir) < deg_to_rad(1.0),
				label + " eyes reach the passer")
			if absf(yaw) < 0.3:
				check(peak < deg_to_rad(0.1), label + " small glance keeps the ordinary chest turn")
				continue
			check(absf(early) < deg_to_rad(0.8) and rising > deg_to_rad(0.5) and rising < held - deg_to_rad(0.5),
				"%s delayed follow at 100 and 300 ms, %.2f and %.2f degrees" % [label, rad_to_deg(early), rad_to_deg(rising)])
			check(held > deg_to_rad(5.0) and peak < deg_to_rad(9.0),
				"%s extra shoulder turn %.2f degrees" % [label, rad_to_deg(held)])
			# The sightline breaks. The shoulders must unwind without
			# snapping back to the ordinary chest turn on that frame.
			pose.look_at_dir = Vector3.ZERO
			var prior := held
			var releasing := 0.0
			var fastest := 0.0
			for tick: int in range(1, hz + 1):
				pose.update(dt)
				var turn := signf(yaw) * _passing_shoulder_turn(pose)
				fastest = maxf(fastest, absf(turn - prior) * hz)
				prior = turn
				if tick == hz / 5:
					releasing = turn
			check(fastest < deg_to_rad(85.0) and releasing > 0.0 and releasing < 0.8 * held,
				"%s peak return speed %.1f degrees/s" % [label, rad_to_deg(fastest)])
			check(absf(prior) < deg_to_rad(0.25) and pose.steps == 0, label + " settles without stepping")
			var samples := Vector3(rising, held, releasing)
			if hz == 30:
				reference = samples
			else:
				check(samples.distance_to(reference) < deg_to_rad(1.0),
					label + " shoulder timing agrees with 30 Hz")


func test_passing_shoulders_reset_when_the_rig_changes() -> void:
	const DT := 1.0 / 60.0
	var body := BodyParams.from_identity(BodyParams.canonical("male"))
	for snap: bool in [false, true]:
		var pose := HumanPose.new(body)
		pose.outdoors = true
		pose.snap(Vector3.ZERO, 0.0)
		pose.look_at_dir = Vector3(1.5, 0.1, 0.7)
		for tick: int in 60:
			pose.update(DT)
		check(_passing_shoulder_turn(pose) > 0.08, "start with a held turn")
		pose.look_at_dir = Vector3.ZERO
		if snap:
			pose.snap(Vector3.ZERO, 0.0)
		else:
			pose.update_crowd(DT)
			pose.resume_near_face()
		pose.update(DT)
		check(absf(_passing_shoulder_turn(pose)) < 0.002, "no stale torso turn on return")


func test_empty_hand_rests_beside_the_hip_in_both_tiers() -> void:
	for left: bool in [true, false]:
		var body := BodyParams.from_identity(BodyParams.canonical("female" if left else "male"))
		body.seed = 13 * 193 + (HumanPose.Carriage.LEFT if left else HumanPose.Carriage.RIGHT)
		body.bag = BodyParams.Bag.NONE
		var pose := HumanPose.new(body)
		pose.outdoors = true
		pose.snap(Vector3.ZERO, 0.0)
		var hand := HumanSkeleton.L_HAND if left else HumanSkeleton.R_HAND
		var side := 1.0 if left else -1.0
		for walking: bool in [false, true]:
			pose.activity = HumanPose.ACT_WALK if walking else HumanPose.ACT_IDLE
			for frame: int in 120:
				if walking:
					pose.pos.z += 1.4 / 60.0
				pose.update(1.0 / 60.0)
				if frame < 60 or frame % 10 != 0:
					continue
				var g := pose.fk()
				var palm := g[hand] * (Vector3.DOWN * 0.08) - g[HumanSkeleton.HIPS].origin
				check(palm.y < 0.0 and palm.y > -0.16, "unloaded palm stays near pocket height")
				check(side * palm.x > body.hip_half_w + 0.015, "keep palm outside trousers")
				var joint := 6 if left else 18
				var bend := float((int(pose._crowd_arms(0.0)) >> joint) & 63) / 24.0
				var elbow := pose._s[HumanPose.S.ELB_L if left else HumanPose.S.ELB_R]
				check(bend < 1.0 and absf(bend - elbow) < 0.05, "shared elbow stays close to detailed bend")
