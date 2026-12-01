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
	HumanSkeleton.apply_rest(rig, j)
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
	quit()
