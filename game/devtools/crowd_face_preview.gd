extends "res://devtools/people_preview.gd"
## Crowd-only tracking shot. Use the Linux High preset at 800x450 with
## --disable-render-loop. Append "wide" for the smaller head sizes,
## or "glance" for the full turn and release at the inspection scale.
## "dye" checks trouser colour across the skin byte boundary.
## "shoulder" reverses a glance with the stride frozen at tick 60.


func _run(mode: String) -> void:
	_env()
	BenchUtil.set_render_size(Vector2i(800, 450))
	RenderingServer.render_loop_enabled = false
	var crowd := CrowdRenderer.new()
	crowd.setup(root.get_world_3d().scenario, 8)
	var walkers: Array[HumanPose] = []
	for i: int in 3:
		var d := BodyParams.canonical("female" if i == 0 else "male")
		d.appearance_seed = 51 + i
		var pose := HumanPose.new(BodyParams.from_identity(d))
		pose.snap(Vector3((i - 1) * 1.04, 0, 0), 0.0)
		pose.activity = HumanPose.ACT_WALK
		walkers.append(pose)
	if mode == "shoulder" or mode == "dye":
		cam.fov = 14
		root.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		root.scaling_3d_scale = 1.0
		root.use_taa = false
		var ok: bool
		if mode == "dye":
			ok = await _check_dye(crowd)
		else:
			ok = await _check_shoulders(crowd, walkers[1])
		crowd.free_rids()
		quit(0 if ok else 1)
		return
	var wide := mode == "wide"
	# Keep the original nose and lip sampling strip on a frontal face.
	var frontal := not wide and mode != "glance"
	cam.fov = 42 if wide else 14
	var clear_frames := 0
	for tick: int in (84 if wide else (126 if frontal else 168)):
		crowd.begin()
		for pose in walkers:
			pose.pos.z += 1.35 / 60.0
			pose.update_crowd(1.0 / 60)
			var p := pose.p
			var kind := CrowdRenderer.template_for(p)
			var sc := p.height / crowd.templates[kind].height
			crowd.add(kind, pose.crowd_root,
				CrowdRenderer.pack_look(p, 0.4), true, pose.crowd_arm, pose.crowd_hip_l,
				pose.crowd_knee_l, pose.crowd_hip_r, pose.crowd_knee_r, pose.crowd_load,
				0.0 if frontal else pose.crowd_yaw, 0.0 if frontal else pose.attention.x, Vector3.ONE * sc)
		crowd.commit()
		if tick < (18 if mode == "glance" else 60) or tick % 3 != 0:
			continue
		var z := walkers[1].pos.z
		cam.position = Vector3(0, 1.4, z + 9)
		cam.look_at(Vector3(0, 0.95, z))
		await process_frame
		RenderingServer.force_draw(false, 0.05)
		var frame := root.get_texture().get_image()
		BenchUtil.save_image(frame, out_dir.path_join("walk%d.png" % tick))
		if frontal and _features_visible(frame):
			clear_frames += 1
	crowd.free_rids()
	if frontal:
		print("Distinct nose and lip shadows in %d/22 frames" % clear_frames)
	quit(0 if not frontal or clear_frames >= 18 else 1)


# Follow the centre walker's dark hair against the sky through the stride.
func _features_visible(frame: Image) -> bool:
	var y := 45
	while y < 90 and _luma(frame.get_pixel(400, y)) >= 85.0:
		y += 1
	var total := 0
	var count := 0
	for row: int in range(y + 15, y + 22):
		for x: int in range(365, 435):
			if frame.get_pixel(x, row).b8 < 152:
				total += x
				count += 1
	if count == 0 or y == 90:
		return false
	var centre := roundi(float(total) / count)
	return _dip(frame, centre, y + 28, y + 36) > 8.0 and _dip(frame, centre, y + 35, y + 42) > 10.0


func _dip(frame: Image, centre: int, top: int, bottom: int) -> float:
	var border := 255.0
	var inside := 255.0
	for y: int in range(top, bottom + 1):
		var level := 0.0
		for x: int in range(centre - 3, centre + 3):
			level += _luma(frame.get_pixel(x, y)) / 6.0
		if y == top or y == bottom:
			border = minf(border, level)
		else:
			inside = minf(inside, level)
	return border - inside


func _luma(c: Color) -> float:
	return 0.299 * c.r8 + 0.587 * c.g8 + 0.114 * c.b8


func _check_shoulders(crowd: CrowdRenderer, pose: HumanPose) -> bool:
	for tick: int in 61:
		pose.pos.z += 1.35 / 60.0
		pose.update_crowd(1.0 / 60)
	cam.position = Vector3(0, 1.4, pose.pos.z + 9)
	cam.look_at(Vector3(0, 0.95, pose.pos.z))
	var kind := CrowdRenderer.template_for(pose.p)
	var sc := pose.p.height / crowd.templates[kind].height
	var frames: Array[Image] = []
	for yaw: float in [-0.33, 0.33]:
		crowd.begin()
		crowd.add(kind, pose.crowd_root,
			CrowdRenderer.pack_look(pose.p, 0.4), true, pose.crowd_arm, pose.crowd_hip_l,
			pose.crowd_knee_l, pose.crowd_hip_r, pose.crowd_knee_r, pose.crowd_load, yaw, 0.0, Vector3.ONE * sc)
		crowd.commit()
		await process_frame
		RenderingServer.force_draw(false, 0.05)
		frames.append(root.get_texture().get_image())
		BenchUtil.save_image(frames.back(), out_dir.path_join("turn%d.png" % frames.size()))
	var delta := _strap_x(frames[1]) - _strap_x(frames[0])
	var feet := Rect2i(359, 360, 82, 70)
	# Allow one 8-bit level of shading noise in the shoe crop.
	var a := frames[0].get_region(feet).get_data()
	var b := frames[1].get_region(feet).get_data()
	var fixed := true
	for i: int in a.size():
		if absi(a[i] - b[i]) > 1:
			fixed = false
			break
	print("Strap travel %.2f px, fixed feet %s" % [delta, fixed])
	return delta > 1.0 and delta < 6.0 and fixed


# Track the dark strap against seed 52's blue shirt.
func _strap_x(frame: Image) -> float:
	var total := 0
	var count := 0
	for y: int in range(144, 165):
		for x: int in range(370, 405):
			if frame.get_pixel(x, y).b8 < 95:
				total += x
				count += 1
	return float(total) / maxi(count, 1)


# Hold the trousers still and toggle the high bit of the skin byte.
# Adding 0.5 to a packed float32 used to change odd blue codes above 2^23.
func _check_dye(crowd: CrowdRenderer) -> bool:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	p.hem = 1.0
	p.bottom_color = Color(0.13, 0.18, 13.0 / 31.0)
	cam.fov = 6
	cam.position = Vector3(0, 0.6, 5)
	cam.look_at(Vector3(0, 0.6, 0))
	var blue := PackedFloat32Array()
	for skin: int in [127, 128]:
		crowd.begin()
		crowd.add(0, Transform3D.IDENTITY, CrowdRenderer.pack_look(p, skin / 255.0), true,
			0.0, 0.0, 0.0, 0.0, 0.0)
		crowd.commit()
		await process_frame
		RenderingServer.force_draw(false, 0.05)
		var frame := root.get_texture().get_image()
		BenchUtil.save_image(frame, out_dir.path_join("dye%d.png" % skin))
		var total := 0
		var count := 0
		for y: int in range(160, 290):
			for x: int in range(280, 520):
				var pixel := frame.get_pixel(x, y)
				if pixel.b8 > pixel.r8 + 24:
					total += pixel.b8
					count += 1
		if count < 2000:
			return false
		blue.append(float(total) / count)
	print("Trouser mean blue %.2f -> %.2f" % [blue[0], blue[1]])
	return absf(blue[1] - blue[0]) < 1.0
