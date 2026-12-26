extends "res://devtools/people_preview.gd"

## Fixed poses for visual regression, plus an optional 20 fps walk cycle.
## Godot --disable-render-loop --path game -s res://devtools/pedestrian_capture.gd -- <dir> [walk|faces|talk|talk_cost|stance|hands|hair|crowd]
## Use a private display and an isolated save root, as for people_preview.gd.

func _initialize() -> void:
	super._initialize()
	BenchUtil.set_render_size(Vector2i(1440, 820))
	RenderingServer.render_loop_enabled = false


func _run(filter: String) -> void:
	_env()
	if filter == "hair":
		await _hair()
		quit()
		return
	if filter == "crowd":
		var status: int = await _crowd()
		quit(status)
		return
	if filter in ["talk", "talk_cost", "stance", "hands"]:
		await _talk(filter)
		quit()
		return
	if filter == "faces":
		await _faces()
		quit()
		return
	if filter == "walk":
		await _walk()
		quit()
		return
	var tops: Array[int] = [0x695246, 0x22584c, 0x4879b2, 0xd5c7b3, 0x503751, 0x656666]
	var bottoms: Array[int] = [0x222835, 0x221e19, 0x635041, 0x292929, 0x2e3846, 0x262834]
	var angles: Array[float] = [0.62, -0.28, 0.06, -0.95, 0.34, 1.15]
	for k in 6:
		var ident := BodyParams.canonical(["elder", "female", "male", "female", "child", "male"][k])
		ident.merge({"id": k + 1, "appearance_seed": 85 + k, "top_rgb": Color.hex(tops[k] * 256 + 255),
				"bottom_rgb": Color.hex(bottoms[k] * 256 + 255), "flags": [1, 0, 0, 1, 0, 2][k],
				"skin": [40, 120, 145, 190, 80, 85][k], "hair_color": [6, 1, 0, 0, 3, 2][k],
				"build": [138, 185, 140, 85, 112, 98][k], "hair_style": [3, 4, 0, 5, 1, 0][k]}, true)
		var angle: float = angles[k]
		var at := Vector3(0.77 * (k - 2.5), 0.0, 0.0)
		_person(ident, at, angle)
		var pose := poses[k]
		pose.outdoors = true
		if k != 3:
			pose.activity = HumanPose.ACT_WALK
			var step := Vector3(sin(angle), 0.0, cos(angle)) * (1.1 + 0.06 * k) / 60.0
			pose.snap(at - step * 90.0, angle)
			for frame in 90:
				pose.pos += step
				pose.update(1.0 / 60.0)
		else:
			for frame in 90:
				pose.update(1.0 / 60.0)
		rigs[k].global_transform = pose.root
		rigs[k].apply_pose(pose)
	for s in [1, -1]:
		cam.position = Vector3(0.0, 1.35, s * 5.0)
		cam.look_at(Vector3(0.0, 0.95, 0.0))
		cam.fov = 30.0
		for j in 3:
			await process_frame
			RenderingServer.force_draw(false, 0.05)
		BenchUtil.save_image(root.get_texture().get_image(), out_dir.path_join("front.png" if s > 0 else "rear.png"))
	quit()


## A fixed camera and 128 walkers between 28 and 40 m. Each frame
## exercises all four template buffers at full animation cadence.
func _crowd() -> int:
	BenchUtil.set_render_size(Vector2i(1024, 512))
	cam.position = Vector3(0.0, 4.4, 33.0)
	cam.look_at(Vector3.UP * 0.9)
	cam.fov = 17.0
	var sys := PeopleSystem.new()
	root.add_child(sys)
	sys.camera = cam
	sys.set_process(false)
	sys.set_physics_process(false)
	var walkers: Array[Person] = []
	var starts := PackedVector3Array()
	for k: int in 128:
		var ident: Dictionary = BodyParams.canonical(CrowdRenderer.KINDS[k % 11 if k % 11 < 4 else k % 2])
		ident["id"] = k + 1
		ident["appearance_seed"] = k * 7919 + 34
		ident["build"] = 65 + k % 128
		ident["top_rgb"] = Color.from_hsv(fposmod(0.37 * k, 1.0), 0.25 + 0.06 * (k % 7), 0.2 + 0.07 * (k % 9))
		sys._on_identity([ident])
		var p: Person = sys.people[k + 1]
		p.pose.phase = k * 0.101
		walkers.append(p)
		starts.append(Vector3((k % 16 - 7.5) * 0.98 + 0.33 * sin(k), 0, -4.75 + k / 16))
	var stream := PackedInt32Array()
	for frame: int in 120:
		for k: int in walkers.size():
			var speed: float = 1.1 + (k % 16) * 0.022
			var point: Vector3 = starts[k] + Vector3.BACK * (speed * frame / 60.0)
			walkers[k].push(0.0, point, 0.0, speed, HumanPose.ACT_WALK, 2)
		sys._process_body(1.0 / 60.0)
		if sys.crowd.count() != walkers.size():
			push_error("Expected all 128 walkers in crowd buffers")
			return 1
		stream.append(hash(sys.crowd._all))
		if frame in [29, 59, 89, 119]:
			await process_frame
			RenderingServer.force_draw(false, 1.0 / 60.0)
			BenchUtil.save_image(root.get_texture().get_image(), out_dir.path_join("crowd%03d.png" % frame))
	print("128 walkers, 120 updates, buffer fingerprint ", hash(stream))
	return 0


## Track the pair at eye level. Speeds differ enough to exchange the lead.
## The third walker crosses behind. Run the solver at a fixed 60 Hz.
func _walk() -> void:
	BenchUtil.set_render_size(Vector2i(960, 540))
	var starts: Array[Vector3] = [Vector3(0.46, 0, -0.26), Vector3(-0.44, 0, 0.19), Vector3(-2.0, 0, -1.2)]
	var speeds: Array[Vector3] = [Vector3(0, 0, 1.39), Vector3(0, 0, 1.19), Vector3(1.51, 0, 0.0)]
	for k in 3:
		var d := BodyParams.canonical("female" if k == 1 else "male")
		d.merge({"id": k + 1, "appearance_seed": [88, 142, 99][k],
				"top_rgb": [Color("4978a4"), Color("215346"), Color("8b5d3d")][k],
				"bottom_rgb": [Color("645449"), Color("2f2b28"), Color("303a48")][k],
				"flags": [0, 1, 2][k], "build": [155, 148, 92][k],
				"skin": [125, 60, 180][k], "hair_style": [1, 4, 5][k]}, true)
		_person(d, starts[k] - speeds[k], atan2(speeds[k].x, speeds[k].z))
		poses[k].outdoors = true
		poses[k].activity = HumanPose.ACT_WALK
	cam.fov = 35.0
	for tick in 240:
		for k in 3:
			poses[k].pos += speeds[k] / 60.0
			poses[k].update(1.0 / 60.0)
		if tick < 60 or tick % 3 != 0:
			continue
		for k in 3:
			rigs[k].global_transform = poses[k].root
			rigs[k].apply_pose(poses[k])
		var centre: Vector3 = (poses[0].pos + poses[1].pos) * 0.5
		cam.position = centre + Vector3(1.65 - (tick - 60) * 0.019, 1.48, 3.67)
		cam.look_at(centre + Vector3.UP * 0.99)
		await process_frame
		RenderingServer.force_draw(false, 0.05)
		BenchUtil.save_image(root.get_texture().get_image(), out_dir.path_join("walk%03d.png" % ((tick - 60) / 3)))


## Four seconds across the handover of an eight-second conversation.
## Both fixed reverse angles see the same performance at 24 fps.
func _talk(mode: String) -> void:
	var hands: bool = mode == "hands"
	var stance: bool = mode == "stance" or hands
	BenchUtil.set_render_size(Vector2i(512, 384))
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cam.fov = 23.0
	var first: Dictionary = BodyParams.canonical("female")
	var second: Dictionary = BodyParams.canonical("male")
	first["appearance_seed"] = 442
	second["appearance_seed"] = 803
	second["flags"] = 2
	var x: float = 0.55 if stance else -0.55
	_person(first, Vector3(x, 0, 0), -1.05 if stance else 1.24)
	_person(second, Vector3(-x, 0, 0), 1.10 if stance else -1.21)
	for k: int in 2:
		rigs[k].physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		var other: HumanPose = poses[1 - k]
		var pose: HumanPose = poses[k]
		pose.activity = HumanPose.ACT_TALK
		pose.outdoors = true
		pose.look_at_dir = other.pos - pose.pos + Vector3.UP * (other.p.eye_y - pose.p.eye_y)
	if mode == "talk_cost":
		_talk_cost()
		return
	if stance:
		# View both gesturing hands and both pairs of feet for a full cycle.
		cam.position = Vector3(0.0, 1.14, 5.2)
		cam.look_at(Vector3.UP * 0.90)
	if hands:
		# Watch both hands as the listener reaches and the speaker gestures.
		BenchUtil.set_render_size(Vector2i(640, 360))
		cam.position = Vector3(0.02, 1.45, 2.35)
		cam.fov = 18.0
		cam.look_at(Vector3(0.02, 1.17, 0.0))
	for tick: int in range(-120, 960 if stance else 480):
		for k: int in 2:
			var pose: HumanPose = poses[k]
			pose.talk_phase = fposmod(0.25 + tick / 960.0 + 0.5 * k, 1.0)
			pose.update(1.0 / 120.0)
		if tick < 0 or tick % 5 != 0 or (hands and (tick < 200 or tick >= 680)):
			continue
		for k: int in 2:
			rigs[k].global_transform = poses[k].root
			rigs[k].apply_pose(poses[k])
		var frame: int = tick / 5
		if stance:
			await process_frame
			RenderingServer.force_draw(false, 1.0 / 24.0)
			var file: String = "hands%03d.png" % (frame - 40) if hands else "stance%03d.png" % frame
			BenchUtil.save_image(root.get_texture().get_image(), out_dir.path_join(file))
			if hands and frame % 24 == 0:
				print("hand view: %d draws, %d primitives" % [Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
			continue
		for k: int in 2:
			var face: Vector3 = poses[k].pos + Vector3.UP * (poses[k].p.eye_y - 0.04)
			cam.position = face + Vector3(0.73 if k == 0 else -0.73, 0.065 if k == 0 else -0.045, 0.39)
			cam.look_at(face)
			await process_frame
			if frame == 0 and k == 0:
				RenderingServer.force_draw(false, 1.0 / 48.0)
				await process_frame
			RenderingServer.force_draw(false, 1.0 / 48.0)
			BenchUtil.save_image(root.get_texture().get_image(), out_dir.path_join("talk%d-%03d.png" % [k, frame]))
		if frame % 24 == 0:
			print("two people: %d draws, %d primitives" % [Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
			cam.position = Vector3(0.0, 1.26, 5.2)
			cam.look_at(Vector3.UP * 0.90)
			await process_frame
			RenderingServer.force_draw(false, 1.0 / 48.0)
			BenchUtil.save_image(root.get_texture().get_image(), out_dir.path_join("pair%03d.png" % frame))


## Headless cost of driving two existing rigs. Exclude mesh creation,
## rendering, and the first eight-second conversation.
func _talk_cost() -> void:
	var times := PackedFloat32Array()
	for tick: int in 2880:
		var start: int = Time.get_ticks_usec()
		for k: int in 2:
			var pose: HumanPose = poses[k]
			pose.talk_phase = fposmod(tick / 480.0 + 0.5 * k, 1.0)
			pose.update(1.0 / 60.0)
			rigs[k].global_transform = pose.root
			rigs[k].apply_pose(pose)
		if tick >= 480:
			times.append((Time.get_ticks_usec() - start) * 0.001)
	print("talk pair CPU ms ", JSON.stringify(FrameStats.summarize(times)))


## Fixed eye height and field of view make it possible to compare the same
## features across revisions. The third view checks readability at 3.4 m.
func _faces() -> void:
	BenchUtil.set_render_size(Vector2i(1160, 640))
	var bodies: Array[String] = ["male", "female", "elder", "male", "female", "child"]
	var hair: Array[int] = [0, 2, 3, 5, 4, 1]
	var angles: Array[float] = [-0.08, 0.0, -1.3, 0.5, 0.76, -0.5]
	for k: int in bodies.size():
		var d := BodyParams.canonical(bodies[k])
		d["hair_style"] = hair[k]
		d["id"] = k
		if k >= 3:
			d["flags"] = 2 if k == 3 else 0
			d["appearance_seed"] = 1000 + k
			d["skin"] = 200 if k == 3 else 140
		_person(d, Vector3(0.298 * (k % 3 - 1), 1.78 - float(d.height_m), -4.0 if k >= 3 else 0.0), angles[k])
	cam.fov = 31.0
	for i: int in 4:
		var at := Vector3(0.0, 1.67, -4.0 if i == 1 else 0.0)
		if i == 2:
			at = Vector3(0.0, 1.58, 0.0)
		if i == 3:
			# Check the first row again in skylight without SSAO.
			for child: Node in root.get_children():
				if child is DirectionalLight3D:
					child.visible = false
				elif child is WorldEnvironment:
					child.environment.ssao_enabled = false
		cam.position = at + (Vector3(0.3, 0.06, 3.4) if i == 2 else Vector3(0.0, 0.0, 0.86))
		cam.look_at(at)
		for k: int in 2:
			await process_frame
			RenderingServer.force_draw(false, 0.05)
		BenchUtil.save_image(root.get_texture().get_image(), out_dir.path_join("face%d.png" % i))
		print("face %d: %d draws, %d primitives" % [i, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])


## Matched rear view. The walkers glance outwards, then stop and settle.
func _hair() -> void:
	BenchUtil.set_render_size(Vector2i(640, 360))
	for k: int in 2:
		var d := BodyParams.canonical("female")
		d.merge({"id": k + 1, "appearance_seed": [142, 442][k],
				"hair_style": [BodyParams.HAIR_PONYTAIL, BodyParams.HAIR_LONG][k],
				"hair_color": [1, 2][k], "flags": 0,
				"top_rgb": [Color("568596"), Color("aa565f")][k]}, true)
		_person(d, Vector3(0.32 - k * 0.64, 0, 0), 0.0)
		poses[k].outdoors = true
	cam.fov = 29.0
	for tick: int in range(-60, 240):
		var t: float = tick / 60.0
		for k: int in 2:
			var pose := poses[k]
			var speed: float = 1.35 * (1.0 - smoothstep(2.4, 2.85, t))
			pose.activity = HumanPose.ACT_WALK if speed > 0.0 else HumanPose.ACT_IDLE
			pose.pos.z += speed / 60.0
			var glance: float = smoothstep(0.7, 0.93, t) - smoothstep(1.65, 1.9, t)
			pose.look_at_dir = Vector3(1.4 * (1.0 - 2.0 * k) * glance, 0.0, 1.0)
			pose.update(1.0 / 60.0)
		if tick < 0 or tick % 3 != 0:
			continue
		for k: int in 2:
			rigs[k].global_transform = poses[k].root
			rigs[k].apply_pose(poses[k])
		var target: Vector3 = poses[0].pos + Vector3(-0.32, 1.40, 0.0)
		cam.position = target + Vector3(0.0, 0.09, -1.50)
		cam.look_at(target)
		await process_frame
		RenderingServer.force_draw(false, 0.05)
		if tick == 120:
			print("hair view: %d draws, %d primitives" % [Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
		BenchUtil.save_image(root.get_texture().get_image(), out_dir.path_join("hair%03d.png" % (tick / 3)))
