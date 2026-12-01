extends SceneTree
## Dev tool: renders procedural people in a simple daylight scene and saves
## screenshots (lineup front/back, face close-ups, poses: walking, sitting,
## lying, working, distressed). Windowed only.
## Usage: Godot --path game -s res://devtools/people_preview.gd -- <out_dir> [filter]

var out_dir: String = "user://people_preview"
var cam: Camera3D
var rigs: Array[HumanRig] = []
var poses: Array[HumanPose] = []


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	BenchUtil.keep_window_drawable()
	_run.call_deferred(args[1] if args.size() > 1 else "all")


func _env() -> void:
	var we := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.35, 0.5, 0.75)
	sm.sky_horizon_color = Color(0.7, 0.75, 0.8)
	sm.ground_horizon_color = Color(0.5, 0.48, 0.45)
	sm.ground_bottom_color = Color(0.25, 0.24, 0.22)
	sky.sky_material = sm
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.ssao_enabled = true
	we.environment = e
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-38.0), deg_to_rad(-35.0), 0.0)
	sun.light_energy = 2.2
	sun.shadow_enabled = true
	root.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.42, 0.42, 0.4)
	gm.roughness = 0.9
	ground.material_override = gm
	root.add_child(ground)
	cam = Camera3D.new()
	cam.fov = 40.0
	root.add_child(cam)
	cam.make_current()


func _person(ident: Dictionary, at: Vector3, yaw: float) -> int:
	var p: BodyParams = BodyParams.from_identity(ident)
	var t0: int = Time.get_ticks_usec()
	var arrays: Array = HumanMesh.build(p)
	var ms: float = float(Time.get_ticks_usec() - t0) * 0.001
	var mesh: ArrayMesh = HumanMesh.to_mesh(arrays)
	var j: PackedVector3Array = HumanSkeleton.joints(p)
	var rig := HumanRig.new()
	root.add_child(rig)
	rig.assign(int(ident["id"]), p, mesh, HumanSkeleton.make_skin(j), j)
	var pose := HumanPose.new(p)
	pose.activity = HumanPose.ACT_IDLE
	pose.floor_y = at.y
	pose.snap(at, yaw)
	pose.update(0.016)
	rig.global_transform = pose.root
	rig.apply_pose(pose)
	rigs.append(rig)
	poses.append(pose)
	print("person %d: %d verts, %d tris, built in %.1f ms" % [int(ident["id"]), (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3, ms])
	return rigs.size() - 1


func _tick(seconds: float) -> void:
	var n: int = int(seconds * 60.0)
	for i: int in n:
		for k: int in rigs.size():
			var pose: HumanPose = poses[k]
			pose.update(1.0 / 60.0)
			rigs[k].global_transform = pose.root
			rigs[k].apply_pose(pose)
		await process_frame


func _shot(name: String, filter: String, pos: Vector3, at: Vector3, fov: float = 40.0) -> void:
	if filter != "all" and not name.begins_with(filter):
		return
	cam.fov = fov
	cam.global_position = pos
	cam.look_at(at)
	for i: int in 20:
		await process_frame
	var img: Image = await BenchUtil.capture(self)
	BenchUtil.save_image(img, out_dir.path_join(name + ".png"))
	print("saved ", name)


func _run(filter: String) -> void:
	_env()
	var ids: Array[Dictionary] = [BodyParams.canonical("male"), BodyParams.canonical("female"), BodyParams.canonical("elder"), BodyParams.canonical("child"), BodyParams.canonical("toddler")]
	var extra: Array[Dictionary] = [
		{"id": 10, "sex": 0, "age_years": 71, "occupation": 5, "build": 190, "skin": 40, "hair_color": 6, "hair_style": 1, "flags": 1, "height_m": 1.6, "appearance_seed": 1001, "top_rgb": Color(0.3, 0.45, 0.4), "bottom_rgb": Color(0.35, 0.3, 0.28)},
		{"id": 11, "sex": 1, "age_years": 45, "occupation": 3, "build": 230, "skin": 200, "hair_color": 0, "hair_style": 3, "flags": 2, "height_m": 1.83, "appearance_seed": 1002, "top_rgb": Color(0.7, 0.7, 0.68), "bottom_rgb": Color(0.2, 0.22, 0.3)},
		{"id": 12, "sex": 0, "age_years": 24, "occupation": 7, "build": 60, "skin": 150, "hair_color": 0, "hair_style": 4, "flags": 0, "height_m": 1.68, "appearance_seed": 1003, "top_rgb": Color(0.85, 0.75, 0.2), "bottom_rgb": Color(0.15, 0.15, 0.17)},
		{"id": 13, "sex": 1, "age_years": 16, "occupation": 1, "build": 90, "skin": 120, "hair_color": 5, "hair_style": 5, "flags": 0, "height_m": 1.74, "appearance_seed": 1004, "top_rgb": Color(0.2, 0.25, 0.6), "bottom_rgb": Color(0.3, 0.32, 0.36)},
	]
	ids.append_array(extra)
	var x: float = -float(ids.size() - 1) * 0.45
	for d: Dictionary in ids:
		_person(d, Vector3(x, 0.0, 0.0), 0.0)
		x += 0.9
	await _tick(0.5)
	var w: float = float(ids.size()) * 0.9
	await _shot("lineup_front", filter, Vector3(0, 1.1, w * 1.35), Vector3(0, 0.85, 0))
	await _shot("lineup_back", filter, Vector3(0, 1.1, -w * 1.35), Vector3(0, 0.85, 0))
	await _shot("face_male", filter, Vector3(-3.6 + 0.25, 1.66, 0.75), Vector3(-3.6, 1.62, 0.0), 30.0)
	await _shot("face_female", filter, Vector3(-2.7 - 0.2, 1.55, 0.75), Vector3(-2.7, 1.52, 0.0), 30.0)
	await _shot("face_elder", filter, Vector3(-1.8 + 0.35, 1.6, 0.7), Vector3(-1.8, 1.58, 0.0), 30.0)
	await _shot("faces_extra", filter, Vector3(1.35, 1.45, 3.2), Vector3(1.35, 1.4, 0.0), 30.0)
	# Poses.
	for r: HumanRig in rigs:
		r.queue_free()
	rigs.clear()
	poses.clear()
	await process_frame
	var walker: int = _person(BodyParams.canonical("male"), Vector3(-2.0, 0.0, -3.0), PI * 0.5)
	var runner: int = _person(extra[2], Vector3(-2.0, 0.0, -1.5), PI * 0.5)
	var sitter: int = _person(BodyParams.canonical("female"), Vector3(1.0, 0.45, 0.0), 0.0)
	var worker: int = _person(extra[1], Vector3(2.2, 0.45, 0.0), 0.0)
	var sleeper: int = _person(BodyParams.canonical("elder"), Vector3(-0.8, 0.5, 1.2), 0.0)
	var distressed: int = _person(extra[0], Vector3(3.4, 0.0, 0.0), 0.0)
	var talker: int = _person(BodyParams.canonical("child"), Vector3(0.0, 0.0, 0.0), 0.3)
	poses[sitter].activity = HumanPose.ACT_SIT
	poses[sitter].floor_y = 0.0
	poses[worker].activity = HumanPose.ACT_WORK
	poses[worker].floor_y = 0.0
	poses[sleeper].activity = HumanPose.ACT_SLEEP
	poses[sleeper].floor_y = 0.0
	poses[sleeper].lie_yaw = PI * 0.5
	poses[distressed].activity = HumanPose.ACT_DISTRESS
	poses[talker].activity = HumanPose.ACT_TALK
	for k: int in [sitter, worker, sleeper]:
		poses[k].snap(poses[k].pos, poses[k].heading)
	for k: int in poses.size():
		poses[k].floor_y = 0.0 if k != sleeper else 0.0
	# Walk the walker and runner along +X while ticking.
	var v_walk: float = 1.4
	var v_run: float = 4.0
	for i: int in 150:
		poses[walker].activity = HumanPose.ACT_WALK
		poses[walker].pos += Vector3(v_walk / 60.0, 0, 0)
		poses[runner].activity = HumanPose.ACT_WALK
		poses[runner].pos += Vector3(v_run / 60.0, 0, 0)
		if poses[runner].pos.x > 4.0:
			poses[runner].pos.x -= 8.0
			poses[runner].snap(poses[runner].pos, PI * 0.5)
		if poses[walker].pos.x > 4.0:
			poses[walker].pos.x -= 8.0
			poses[walker].snap(poses[walker].pos, PI * 0.5)
		for k: int in rigs.size():
			poses[k].update(1.0 / 60.0)
			rigs[k].global_transform = poses[k].root
			rigs[k].apply_pose(poses[k])
		await process_frame
	await _shot("poses", filter, Vector3(0.5, 2.2, 7.5), Vector3(0.5, 0.6, -0.5), 50.0)
	await _shot("walk_side", filter, Vector3(poses[walker].pos.x, 1.0, 1.5), Vector3(poses[walker].pos.x, 0.9, -3.0), 45.0)
	print("done")
	quit()
