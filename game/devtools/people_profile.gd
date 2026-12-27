extends SceneTree
## Dev tool: micro-benchmarks of the people pipeline pieces (headless ok).
## Usage: Godot --headless --path game -s res://devtools/people_profile.gd


func _us(label: String, n: int, t0: int) -> void:
	print("%-28s %8.2f us" % [label, float(Time.get_ticks_usec() - t0) / float(n)])


func _initialize() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	var pose := HumanPose.new(p)
	pose.floor_y = 0.0
	pose.snap(Vector3.ZERO, 0.0)
	var n: int = 2000
	var t0: int = Time.get_ticks_usec()
	for i: int in n:
		pose.pos += Vector3(0, 0, 1.4 / 60.0)
		pose.activity = 1
		pose.update(1.0 / 60.0)
	_us("near pose.update (walk)", n, t0)
	var pose2 := HumanPose.new(p)
	pose2.snap(Vector3.ZERO, 0.0)
	t0 = Time.get_ticks_usec()
	for i: int in n:
		pose2.update(1.0 / 60.0)
	_us("near pose.update (idle)", n, t0)
	var pc := HumanPose.new(p)
	pc.snap(Vector3.ZERO, 0.0)
	t0 = Time.get_ticks_usec()
	for i: int in n:
		pc.pos += Vector3(0, 0, 1.4 / 60.0)
		pc.activity = 1
		pc.update_crowd(1.0 / 60.0)
	_us("crowd pose.update_crowd", n, t0)
	var person := Person.new()
	person.set_identity(BodyParams.canonical("male"))
	for k: int in 16:
		person.push(k * 0.2, Vector3(0, 0, k * 0.28), 0.0, 1.4, 1, 0)
	t0 = Time.get_ticks_usec()
	for i: int in n:
		person.sample(1.0 + float(i % 100) * 0.01)
	_us("person.sample", n, t0)
	var cr := CrowdRenderer.new()
	cr.setup(RID(), 160)
	t0 = Time.get_ticks_usec()
	for i: int in n:
		if i % 150 == 0:
			cr.begin()
		cr.add(0, Transform3D.IDENTITY, Vector3i(1, 2, 3), true, 0.1, 0.2, 0.3, 0.4, 0.5)
	_us("crowd.add", n, t0)
	var rig := HumanRig.new()
	root.add_child(rig)
	var j := HumanSkeleton.joints(p)
	rig.assign(1, p, HumanMesh.to_mesh(HumanMesh.build(p)), HumanSkeleton.make_skin(j), j)
	t0 = Time.get_ticks_usec()
	for i: int in n:
		rig.apply_pose(pose)
	_us("rig.apply_pose", n, t0)
	t0 = Time.get_ticks_usec()
	for i: int in n:
		pose._solve_leg(0, Vector3(0.1, 0.1, 0.2), 0.0, 0.0)
	_us("_solve_leg", n, t0)
	t0 = Time.get_ticks_usec()
	for i: int in n:
		pose._upper_body(1.0 / 60.0, 0.6)
	_us("_upper_body", n, t0)
	t0 = Time.get_ticks_usec()
	for i: int in n:
		pose._stance_pose(pose.feet[0], Vector3(0, 0.9, 0.0))
	_us("_stance_pose", n, t0)
	cr.free_rids()
	for count: int in [128, 50, 18]:
		if not _rank_profile(count, false):
			quit(1)
			return
	quit(0 if _rank_profile(128, true) else 1)


# Alternate which implementation runs first. Copying inputs, computing
# distances and verifying the exact slot order stay outside the timer.
func _rank_profile(count: int, symmetric: bool) -> bool:
	var system := PeopleSystem.new()
	var people: Array[Person] = []
	for i: int in count:
		var walker := Person.new()
		walker.pos = Vector3((i % 12) * 3 - 18, 0, floori(i / 12.0) * 3 - 15)
		people.append(walker)
	var expected: Array[Person] = []
	var original := PackedInt32Array()
	var ranked := PackedInt32Array()
	for frame: int in 1200:
		var x := 0.0 if symmetric else sin(frame * 0.01) + 0.0027
		var camera := Vector3(x, 1.5, 1.77 * cos(frame * 0.03))
		for walker: Person in people:
			walker.dist = walker.pos.distance_to(camera)
		for run: int in 2:
			system._cand.assign(people)
			var control := (frame + run) % 2 == 0
			var start := Time.get_ticks_usec()
			if control:
				system._cand.sort_custom(PeopleSystem._closer)
			else:
				system._rank_candidates()
			var elapsed := Time.get_ticks_usec() - start
			if run == 0:
				expected.assign(system._cand)
			elif expected != system._cand:
				printerr("Candidate order changed at frame ", frame)
				system.free()
				return false
			if frame >= 100:
				if control:
					original.append(elapsed)
				else:
					ranked.append(elapsed)
	system.free()
	original.sort()
	ranked.sort()
	print(count, " candidates", " with ties" if symmetric else "",
		" median us ", original[550], " -> ", ranked[550],
		", p95 us ", original[1045], " -> ", ranked[1045])
	return true
