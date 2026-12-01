extends TestCase
## Procedural people: identity -> body, mesh validity, gait (foot sliding,
## cadence), pose selection per activity, snapshot interpolation, pooling,
## occupancy, inspect readout, collision reactions, CPU cost.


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
		for f: int in 240:
			for i: int in pos.size():
				pos[i] += Vector3(0, 0, 1.3 / 60.0)
			if f % 12 == 0:
				sys._on_batch(_batch(ids, pos, HumanPose.ACT_WALK))
			await tree.process_frame
			if f > 60:
				total += sys.stat_update_ms
				worst = maxf(worst, sys.stat_update_ms)
				count += 1
		var avg: float = total / float(count)
		print("    %d people (near %d, crowd %d): main-thread update avg %.2f ms, max %.2f ms (last frame: near %.2f ms, crowd %.2f ms)" % [n, sys.stat_near, sys.stat_crowd, avg, worst, sys.stat_near_ms, sys.stat_crowd_ms])
		costs.append(avg / float(n))
		sys.queue_free()
		await frames(2)
	# Regression guard only: absolute times depend on the machine's load
	# (measured numbers: BENCHMARKS.md). Per-person cost must not grow
	# superlinearly from 50 to 128 people.
	check(costs[1] < costs[0] * 2.5 + 0.02, "per-person cost %.3f ms (50) vs %.3f ms (128)" % [costs[0], costs[1]])
