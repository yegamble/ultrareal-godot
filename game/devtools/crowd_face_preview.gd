extends "res://devtools/people_preview.gd"
## Crowd-only tracking shot. Use the Linux High preset at 800x450 with
## --disable-render-loop. Append "wide" for the smaller head sizes,
## or "glance" for the full turn and release at the inspection scale.
## "dye" checks trouser colour across the skin byte boundary.
## "scalp" checks receding hair and collar coverage in profile.
## "silver" checks for a repeated diagonal stamp inside the silver crown.
## "beards" checks the mouth, chin and cheek across four facial hair states.
## "chin" checks jaw shadow in skylight and cheek response to a low rear sun.
## "glasses" compares dark and brass frames with the same bare face.
## "ponytail" checks length selection and clearance over a hood.
## "parting" checks the side of the fringe on two adult templates.
## "posture" checks head travel and foot contact during slot reuse.
## "temples" checks the fit of the fringe and the exposed ear on both profiles.
## "curls" isolates the hair outline by changing only the dye.
## "collars" checks the cut of eight necklines on a single template.
## "expression" checks the resting mouth and its lateral bias at five metres.
## "speech" checks a shared jaw opening and returning to rest.
## "elevation" separates vertical pupil motion from head pitch.
## "eyes" checks gaze, nose and lip shadows across two complexions at five metres.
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
	if mode in ["shoulder", "dye", "beards", "scalp", "silver", "chin", "glasses", "curls", "parting", "temples", "ponytail", "eyes", "expression", "speech", "elevation", "collars", "posture"]:
		cam.fov = 14
		root.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		root.scaling_3d_scale = 1.0
		root.use_taa = false
		var ok: bool
		if mode == "dye":
			ok = await _check_dye(crowd)
		elif mode == "scalp":
			ok = await _check_scalp(crowd)
		elif mode == "silver":
			ok = await _check_silver(crowd)
		elif mode == "beards":
			ok = await _check_beards(crowd)
		elif mode == "chin":
			ok = await _check_chin(crowd)
		elif mode == "glasses":
			ok = await _check_glasses(crowd)
		elif mode == "collars":
			ok = await _check_collars(crowd)
		elif mode == "expression":
			ok = await _check_expression(crowd)
		elif mode == "speech":
			ok = await _check_speech(crowd)
		elif mode == "elevation":
			ok = await _check_elevation(crowd)
		elif mode == "eyes":
			ok = await _check_eyes(crowd)
		elif mode == "ponytail":
			ok = await _check_ponytail(crowd)
		elif mode == "parting":
			ok = await _check_parting(crowd)
		elif mode == "posture":
			ok = await _check_posture(crowd)
		elif mode == "temples":
			ok = await _check_temples(crowd)
		elif mode == "curls":
			ok = await _check_curls(crowd)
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


# Change one dye at a time on the same paused crowd template. A shared
# channel once made the collar run across the neck under the jaw.
func _check_scalp(crowd: CrowdRenderer) -> bool:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	p.hair_style = BodyParams.HAIR_BALD
	_profile(p, -1)
	cam.fov = rad_to_deg(2.0 * atan(1.25 * p.head_h / 5.0))
	var frames: Array[Image] = []
	for i: int in 3:
		p.hair_color = Color.BLACK if i == 0 else Color.WHITE
		p.top_color = Color.WHITE if i == 2 else Color.BLACK
		crowd.begin()
		crowd.add(0, Transform3D.IDENTITY, CrowdRenderer.pack_look(p, 0.4), true,
			0.0, 0.0, 0.0, 0.0, 0.0)
		crowd.commit()
		await process_frame
		RenderingServer.force_draw(false, 0.05)
		frames.append(root.get_texture().get_image())
		BenchUtil.save_image(frames.back(), out_dir.path_join("scalp%d.png" % i))
	var rear := _dye_change(frames[0], frames[1], Rect2(-0.40, -0.62, 0.20, 0.30))
	var crown := _dye_change(frames[0], frames[1], Rect2(-0.16, -0.98, 0.26, 0.08))
	var neck := _dye_change(frames[1], frames[2], Rect2(-0.20, -0.05, 0.32, 0.10))
	var shirt := _dye_change(frames[1], frames[2], Rect2(-0.20, 0.55, 0.32, 0.20))
	print("Dye change rear %.2f crown %.2f neck %.2f shirt %.2f" % [rear, crown, neck, shirt])
	return rear > 12.0 and crown < 3.0 and neck < 3.0 and shirt > 12.0


# Match the pixel scale of a 900p, 42 degree street shot. Use a fixed
# profile and avoid the silhouette, hairline and ear in the sample.
func _check_silver(crowd: CrowdRenderer) -> bool:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	p.hair_style = BodyParams.HAIR_PONYTAIL
	p.hair_color = Color(0.47, 0.455, 0.42)
	var eye := Vector3(0.0, p.eye_y, 0.01 * p.height)
	cam.position = eye + Vector3.RIGHT * 5.0
	cam.look_at(eye)
	cam.fov = rad_to_deg(2.0 * atan(0.5 * tan(deg_to_rad(21.0))))
	crowd.begin()
	crowd.add(0, Transform3D.IDENTITY, CrowdRenderer.pack_look(p, 0.45), true,
		0.0, 0.0, 0.0, 0.0, 0.0)
	crowd.commit()
	await process_frame
	RenderingServer.force_draw(false, 0.05)
	var frame := root.get_texture().get_image()
	BenchUtil.save_image(frame, out_dir.path_join("silver.png"))
	# Compare horizontal luma differences so a broad lighting gradient
	# cannot pass for texture. A flat patch must also fail.
	var edges := PackedFloat32Array()
	var energy := 0.0
	for y: int in range(204, 216):
		for x: int in range(389, 410):
			var edge := _luma(frame.get_pixel(x + 1, y)) - _luma(frame.get_pixel(x, y))
			edges.append(edge)
			energy += edge * edge
	var peak := 0.0
	for dx: int in range(3, 11):
		for dy: int in range(-5, 6):
			var dot := 0.0
			var aa := 0.0
			var bb := 0.0
			for y: int in range(maxi(0, -dy), mini(12, 12 - dy)):
				for x: int in 21 - dx:
					var a := edges[y * 21 + x]
					var b := edges[(y + dy) * 21 + x + dx]
					dot += a * b
					aa += a * a
					bb += b * b
			peak = maxf(peak, dot / sqrt(maxf(aa * bb, 0.001)))
	var rms := sqrt(energy / edges.size())
	print("Silver profile edge RMS %.2f, peak repeat %.3f" % [rms, peak])
	return rms > 4.0 and peak < 0.60


# Sample in head heights from frame centre, +Y down.
func _dye_change(a: Image, b: Image, area: Rect2) -> float:
	var scale := a.get_height() / 2.5
	var box := Rect2i(Rect2(Vector2(a.get_size()) * 0.5 + area.position * scale, area.size * scale))
	var total := 0.0
	for y: int in range(box.position.y, box.end.y):
		for x: int in range(box.position.x, box.end.x):
			total += absf(_luma(a.get_pixel(x, y)) - _luma(b.get_pixel(x, y)))
	return total / maxi(1, box.get_area())


# These two seeds have identical resting expressions and opposite parts.
# Switch dyes to measure the edge on both sides of the forehead, clear
# of the brows, at 180 pixels per head height.
func _check_parting(crowd: CrowdRenderer) -> bool:
	var ok := true
	var spread := 0.0
	for kind: int in [0, 1]:
		var p := BodyParams.from_identity(BodyParams.canonical(CrowdRenderer.KINDS[kind]))
		p.glasses = false
		p.beard = false
		p.age = 17.0
		p.hair_style = BodyParams.HAIR_SHORT if kind == 0 else BodyParams.HAIR_CURLY
		cam.fov = rad_to_deg(2.0 * atan(1.25 * p.head_h / 5.0))
		cam.position = Vector3(0.0, p.eye_y, 5.0)
		cam.look_at(Vector3.UP * p.eye_y)
		var edge: Array[Vector2] = []
		for seed_id: int in [140, 9]:
			p.seed = seed_id
			var frames := await _hair_dyes(crowd, kind, p, "part%d-%d" % [kind, seed_id])
			var contrast := _fringe_contrast(frames[0])
			spread += contrast.z
			print("Dark fringe mean step %.2f over range %.2f" % [contrast.x, contrast.y])
			ok = ok and contrast.y > 90.0 and contrast.x < 0.40 * contrast.y
			var sides := Vector2(_fringe_row(frames, 380), _fringe_row(frames, 412))
			print("Template %d seed %d forehead edge %.2f / %.2f" % [kind, seed_id, sides.x, sides.y])
			ok = ok and minf(sides.x, sides.y) > 150.0 and maxf(sides.x, sides.y) < 201.0
			# Hair sweeps down from the higher side of the fringe. Measure
			# inside the crown so moving the hairline alone cannot pass.
			for frame: Image in frames:
				var lean := _crown_lean(frame)
				print("Crown lean %.3f" % lean)
				ok = ok and lean * signf(sides.x - sides.y) > 0.10
			# A broad lock continues towards the temple. Compare the
			# lower strip with one a tenth of a head farther out.
			var outer := _fringe_row(frames, 362 if sides.x > sides.y else 430)
			var rise := maxf(sides.x, sides.y) - outer
			print("Outer rise %.2f px" % rise)
			ok = ok and outer > 150.0 and outer < 201.0 and rise < 6.5
			edge.append(sides)
		var shift := edge[1] - edge[0]
		ok = ok and shift.x > 3.0 and shift.y < -3.0
	# Average over both parts and templates at this fixed field of view.
	spread *= 0.25
	print("Fringe transition spread %.2f px" % spread)
	return ok and spread > 5.0 and spread < 8.0


# Signed diagonal component of the image gradient tensor. With image
# Y down, positive values mean the brighter locks lean down to the left.
func _crown_lean(frame: Image) -> float:
	var diagonal := 0.0
	var energy := 0.0
	for y: int in range(137, 151):
		for x: int in range(373, 427):
			var dx := _luma(frame.get_pixel(x + 1, y)) - _luma(frame.get_pixel(x - 1, y))
			var dy := _luma(frame.get_pixel(x, y + 1)) - _luma(frame.get_pixel(x, y - 1))
			diagonal += 2.0 * dx * dy
			energy += dx * dx + dy * dy
	return diagonal / maxf(energy, 1.0)


# A hard cap puts most of the change from dark hair to forehead in
# one row. Keep the full light range while softening the largest jump.
func _fringe_contrast(frame: Image) -> Vector3:
	var total := Vector3.ZERO
	for x: int in range(380, 420):
		var previous := _luma(frame.get_pixel(x, 145))
		var low := previous
		var high := previous
		var peak := 0.0
		var energy := 0.0
		var first := 0.0
		var second := 0.0
		for y: int in range(146, 202):
			var value := _luma(frame.get_pixel(x, y))
			# A solid edge concentrates the rise into too few rows.
			# Weight by squared positive steps to suppress quantisation.
			var rise := maxf(0.0, value - previous)
			var weight := rise * rise
			var row := y - 146
			energy += weight
			first += row * weight
			second += row * row * weight
			peak = maxf(peak, rise)
			low = minf(low, value)
			high = maxf(high, value)
			previous = value
		if energy == 0.0:
			return Vector3.ZERO
		var mean := first / energy
		var spread := sqrt(maxf(0.0, second / energy - mean * mean))
		total += Vector3(peak, high - low, spread)
	return total / 40.0


func _fringe_row(frames: Array[Image], start: int) -> float:
	var total := 0.0
	for x: int in range(start, start + 8):
		var edge := -1
		for y: int in range(145, 202):
			if absf(_luma(frames[0].get_pixel(x, y)) - _luma(frames[1].get_pixel(x, y))) > 5.0:
				edge = y
		if edge < 0:
			return -1.0
		total += edge
	return total / 8.0


# Keep dye patches centred on the upright chin after the neck offset.
func _profile(p: BodyParams, side: int) -> void:
	var chin := Vector3(0.0, p.chin_y, 0.01 * p.height)
	cam.position = chin + Vector3.RIGHT * (5.0 * side)
	cam.look_at(chin)


# Observe the real shader with a fixed side camera. Reuse the same
# instance at maximum bend, then check the upright pose comes back.
func _check_posture(crowd: CrowdRenderer) -> bool:
	var ok := true
	for k: int in [0, 1]:
		var p := BodyParams.from_identity(BodyParams.canonical(CrowdRenderer.KINDS[k]))
		p.hair_style = BodyParams.HAIR_SHORT
		var at := Vector3.UP * (0.5 * p.height)
		cam.position = at + Vector3.LEFT * 5.0
		cam.look_at(at)
		cam.fov = rad_to_deg(2.0 * atan(0.6 * p.height / 5.0))
		var first := Vector2i.ZERO
		for step: int in [0, 1, 2, 3, 0]:
			p.stoop = step * 0.25
			var frame := await _render_collar(crowd, k, p)
			BenchUtil.save_image(frame, out_dir.path_join("posture%d-%d.png" % [k, step]))
			var edges := Vector2i(_front_edge(frame, 62), _front_edge(frame, 398))
			if first == Vector2i.ZERO:
				first = edges
			var travel := edges - first
			print("Template %d bend %d head and shoe edges %s shift %s" % [k, step, edges, travel])
			# A 1.3% step at 375 px per body height. Allow for perspective.
			ok = ok and edges.x > 0 and edges.y > 0 and travel.y == 0 and absf(travel.x - 4.875 * step) < 1.5
	return ok


func _front_edge(frame: Image, y: int) -> int:
	var sky := frame.get_pixel(600, y)
	for x: int in range(550, 300, -1):
		if absf(_luma(frame.get_pixel(x, y)) - _luma(sky)) > 8.0:
			return x
	return -1


# Switch dye on the same profile to locate the hairline independently of
# the ear, skin tone and which side catches the light.
func _check_temples(crowd: CrowdRenderer) -> bool:
	var ok := true
	for kind: int in [0, 1]:
		var p := BodyParams.from_identity(BodyParams.canonical(CrowdRenderer.KINDS[kind]))
		p.hair_style = BodyParams.HAIR_CURLY if kind == 1 else BodyParams.HAIR_SHORT
		cam.fov = rad_to_deg(2.0 * atan(1.25 * p.head_h / 5.0))
		for side: int in [-1, 1]:
			_profile(p, side)
			var frames := await _hair_dyes(crowd, kind, p, "temple%d-%d" % [kind, side])
			var holes := _fringe_gaps(frames[1], side)
			# Offsets in head heights from the chin. Follow the projected
			# hairline just above the ear for each cut.
			var top := -0.65 if kind == 0 else -0.59
			var corner := Vector2(-0.033 if side > 0 else 0.0, top)
			var patch := Rect2(corner, Vector2(0.033, 0.033))
			var tip := _dye_change(frames[0], frames[1], patch)
			patch.position = corner + Vector2(-side * 0.11, 0.0)
			var brow := _dye_change(frames[0], frames[1], patch)
			patch.position = corner + Vector2(side * 0.11, 0.11)
			var ear := _dye_change(frames[0], frames[1], patch)
			print("Profile %d side %d dye at temple %.2f brow %.2f ear %.2f" % [kind, side, tip, brow, ear])
			ok = ok and tip > 4.0 and brow < 2.0 and ear < 2.0
			if kind == 0:
				# Same head and dye. A ponytail pulls the front roots
				# back relative to the short cut, leaving more skin.
				p.hair_style = BodyParams.HAIR_PONYTAIL
				var tied := await _hair_dyes(crowd, kind, p, "tied%d-%d" % [kind, side])
				p.hair_style = BodyParams.HAIR_SHORT
				holes += _fringe_gaps(tied[1], side)
				var retreat := _temple_width(frames, side) - _temple_width(tied, side)
				print("Tied hair pulls back %.2f px" % retreat)
				ok = ok and retreat > 0.25 and retreat < 4.0
			print("Sky pixels within the fringe ", holes)
			ok = ok and holes == 0
	return ok


# Isolate the tail below the chin on a fixed 180 px head. The length flag
# should add about 60 px. A hood pushes the bundle just clear of the collar.
func _check_ponytail(crowd: CrowdRenderer) -> bool:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	p.hair_style = BodyParams.HAIR_PONYTAIL
	p.glasses = false
	p.beard = false
	cam.fov = rad_to_deg(2.0 * atan(1.25 * p.head_h / 5.0))
	_profile(p, -1)
	var ok := true
	for phase: int in [24, 0]:
		p.seed = phase
		var shirt_edge := 0
		for top: BodyParams.Top in [BodyParams.Top.TEE, BodyParams.Top.HOODIE]:
			p.top = top
			var frames := await _hair_dyes(crowd, 1, p, "tail%d-%d" % [top, phase])
			var bottom := 0
			var edge := 400
			for y: int in range(225, 395):
				for x: int in range(185, 345):
					if absf(_luma(frames[0].get_pixel(x, y)) - _luma(frames[1].get_pixel(x, y))) > 5.0:
						bottom = y
						edge = mini(edge, x)
			print("Top %d phase %d last dyed row %d edge %d" % [top, phase, bottom, edge])
			var expected := 354 if phase == 0 else 292
			ok = ok and absi(bottom - expected) < 12
			if top == BodyParams.Top.TEE:
				shirt_edge = edge
			else:
				ok = ok and shirt_edge - edge >= 3 and shirt_edge - edge < 20
	return ok


func _hair_dyes(crowd: CrowdRenderer, kind: int, p: BodyParams, prefix: String) -> Array[Image]:
	var frames: Array[Image] = []
	for dye: int in [0, 5]:
		p.hair_color = BodyParams.HAIR_COLORS[dye]
		crowd.begin()
		crowd.add(kind, Transform3D.IDENTITY, CrowdRenderer.pack_look(p, 0.4), true,
			0.0, 0.0, 0.0, 0.0, 0.0)
		crowd.commit()
		await process_frame
		RenderingServer.force_draw(false, 0.05)
		frames.append(root.get_texture().get_image())
		BenchUtil.save_image(frames.back(), out_dir.path_join("%s-%d.png" % [prefix, dye]))
	return frames


# At 180 px per head height, count dye-sensitive pixels across a
# 20-row strip of the temple between the ear and the forehead.
func _temple_width(frames: Array[Image], side: int) -> float:
	var count := 0
	for y: int in range(92, 112):
		for offset: int in 38:
			var x := 400 - side * offset
			if absf(_luma(frames[0].get_pixel(x, y)) - _luma(frames[1].get_pixel(x, y))) > 8.0:
				count += 1
	return count / 20.0


# Scan from the forehead towards the sky. Only count a gap if
# the hair silhouette comes back beyond it, floating off the face.
func _fringe_gaps(frame: Image, side: int) -> int:
	var gaps := 0
	for y: int in range(58, 119):
		var sky := frame.get_pixel(270, y)
		var run := 0
		for offset: int in range(30, 85):
			var diff := frame.get_pixel(400 - side * offset, y) - sky
			if Vector3(diff.r, diff.g, diff.b).length_squared() < 0.0022:
				run += 1
			else:
				gaps += run
				run = 0
	return gaps


# Measure the width above the temples at 180 px per head height. A dye
# change excludes the ears, face and background even in shadow.
func _check_curls(crowd: CrowdRenderer) -> bool:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	cam.position = Vector3(0.0, p.chin_y, 5.0)
	cam.look_at(Vector3.UP * p.chin_y)
	cam.fov = rad_to_deg(2.0 * atan(1.25 * p.head_h / 5.0))
	var widths := PackedFloat32Array()
	var gaps := 0
	for cut: int in [BodyParams.HAIR_SHORT, BodyParams.HAIR_CURLY]:
		p.hair_style = cut
		var frames: Array[Image] = []
		for dye: int in [0, 5]:
			p.hair_color = BodyParams.HAIR_COLORS[dye]
			crowd.begin()
			crowd.add(1, Transform3D.IDENTITY, CrowdRenderer.pack_look(p, 0.4), true,
				0.0, 0.0, 0.0, 0.0, 0.0)
			crowd.commit()
			await process_frame
			RenderingServer.force_draw(false, 0.05)
			frames.append(root.get_texture().get_image())
			BenchUtil.save_image(frames.back(), out_dir.path_join("cut%d-dye%d.png" % [cut, dye]))
		var span := 0.0
		for y: int in range(73, 91):
			var first := 500
			var last := 300
			for x: int in range(300, 500):
				if absf(_luma(frames[0].get_pixel(x, y)) - _luma(frames[1].get_pixel(x, y))) > 8.0:
					first = mini(first, x)
					last = x
			span += maxi(0, last - first + 1) / 18.0
		widths.append(span)
		# The sky must not show through between the shell and the ear.
		var frame := frames[1]
		for y: int in range(66, 125):
			var sky := frame.get_pixel(270, y)
			var inside := false
			var run := 0
			for x: int in range(275, 525):
				var diff := frame.get_pixel(x, y) - sky
				if Vector3(diff.r, diff.g, diff.b).length_squared() > 0.0036:
					inside = true
					gaps += run
					run = 0
				elif inside:
					run += 1
	print("Short %.1f px, curly %.1f px above temples, sky gaps %d px" % [widths[0], widths[1], gaps])
	return widths[0] > 90.0 and widths[1] > widths[0] + 9.0 and widths[1] < widths[0] + 42.0 and gaps == 0


# Keep the template, pose, pigments and camera fixed. Change only the
# facial hair code, including a clean comparison on the adult template.
func _check_beards(crowd: CrowdRenderer) -> bool:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	p.hair_color = BodyParams.HAIR_COLORS[1]
	p.glasses = false
	cam.position = Vector3(0.0, p.eye_y, 5.0)
	cam.look_at(Vector3.UP * p.eye_y)
	cam.fov = rad_to_deg(2.0 * atan(1.25 * p.head_h / 5.0))
	var frames: Array[Image] = []
	var clean := Vector3i.ZERO
	for mode: int in 4:
		p.age = 17.0 if mode == 0 else 35.0
		# Both seeds have the same part, resting mouth, bias and brow.
		p.seed = 870 if mode == 2 else 4
		p.beard = mode >= 2
		var look := CrowdRenderer.pack_look(p, 0.25)
		if mode == 0:
			clean = look
		elif look.x != clean.x or look.z != clean.z or (look.y & ~(7 << 24)) != clean.y:
			push_error("Facial hair comparison changed another appearance trait")
			return false
		crowd.begin()
		crowd.add(0, Transform3D.IDENTITY, look, true, 0.0, 0.0, 0.0, 0.0, 0.0)
		crowd.commit()
		await process_frame
		RenderingServer.force_draw(false, 0.05)
		frames.append(root.get_texture().get_image())
		BenchUtil.save_image(frames.back(), out_dir.path_join("beard%d.png" % mode))
	var ok := true
	var trimmed := 0.0
	for mode: int in range(1, 4):
		var face := frames[mode]
		var chin := _dye_change(frames[0], face, Rect2(-0.075, 0.36, 0.15, 0.045))
		var lip := _dye_change(frames[0], face, Rect2(-0.05, 0.302, 0.10, 0.02))
		var eye := _dye_change(frames[0], face, Rect2(-0.25, -0.07, 0.50, 0.12))
		var neck := _dye_change(frames[0], face, Rect2(-0.12, 0.46, 0.24, 0.12))
		var cheek := _dye_change(frames[0], face, Rect2(0.195, 0.23, 0.07, 0.09))
		print("Mode %d chin %.2f cheek %.2f lip %.2f eye %.2f neck %.2f" % [mode, chin, cheek, lip, eye, neck])
		ok = ok and chin > 1.0 and maxf(lip, maxf(eye, neck)) < 0.8
		if mode == 1:
			# Stubble here darkened the lower rim into the mouth during a stride.
			var rim := _dye_change(frames[0], face, Rect2(-0.033, 0.34, 0.067, 0.023))
			print("Stubble on lower rim %.2f" % rim)
			ok = ok and rim < 0.8
		elif mode == 2:
			trimmed = cheek
		elif mode == 3:
			ok = ok and cheek > trimmed + 10.0
	return ok


# Match the scalp control's 180 px per head height, facing the camera.
# Remove direct sunlight so a cast shadow cannot mask missing occlusion.
func _check_chin(crowd: CrowdRenderer) -> bool:
	for child in root.get_children():
		if child is DirectionalLight3D:
			child.hide()
	var p := crowd.templates[0]
	cam.position = Vector3(0.0, p.chin_y, 5.0)
	cam.look_at(Vector3.UP * p.chin_y)
	cam.fov = rad_to_deg(2.0 * atan(1.25 * p.head_h / 5.0))
	crowd.begin()
	crowd.add(0, Transform3D.IDENTITY, CrowdRenderer.pack_look(p, 0.4), true,
		0.0, 0.0, 0.0, 0.0, 0.0)
	crowd.commit()
	await process_frame
	RenderingServer.force_draw(false, 0.05)
	var frame := root.get_texture().get_image()
	BenchUtil.save_image(frame, out_dir.path_join("chin.png"))
	# Compare both cheeks to the central strip below the chin at y=225.
	# Check adjacent rows across the join as well as the mean shadow.
	var cheek := 0.0
	for y: int in range(150, 157):
		cheek += (_chin_row(frame, 367, y) + _chin_row(frame, 433, y)) / 14.0
	var peak_step := 0.0
	var shade := 0.0
	# The centre alone misses triangular notches on either side.
	for x: int in [365, 400, 435]:
		var previous := _chin_row(frame, x, 209)
		for y: int in range(210, 243):
			var row := _chin_row(frame, x, y)
			peak_step = maxf(peak_step, absf(row - previous))
			previous = row
			if x == 400 and y >= 225 and y < 237:
				shade += row / 12.0
	print("Cheeks %.1f, under chin %.1f, largest row step %.1f" % [cheek, shade, peak_step])
	var chin_ok := shade > 0.56 * cheek and shade < 0.88 * cheek and peak_step < 0.09 * cheek
	# A low sun behind the right cheek should reach its edge through
	# the tissue. The opposite side should retain its skylight level.
	for child in root.get_children():
		if child is DirectionalLight3D:
			child.rotation_degrees = Vector3(-14, 150, 0)
			child.show()
	await process_frame
	RenderingServer.force_draw(false, 0.05)
	var lit := root.get_texture().get_image()
	BenchUtil.save_image(lit, out_dir.path_join("backlight.png"))
	var right := 0.0
	var left := 0.0
	for y: int in range(150, 157):
		right += (_chin_row(lit, 433, y) - _chin_row(frame, 433, y)) / 7.0
		left += (_chin_row(lit, 367, y) - _chin_row(frame, 367, y)) / 7.0
	print("Cheek response %.1f facing the light, %.1f in shade" % [right, left])
	return chin_ok and right > 3.0 and right < 20.0 and absf(left) < 2.0


func _chin_row(frame: Image, centre: int, y: int) -> float:
	var total := 0.0
	for x: int in range(centre - 7, centre + 7):
		total += _luma(frame.get_pixel(x, y))
	return total / 14.0


# Use the same neck, complexion and blue fabric to isolate the eight
# garment cuts in the instance buffer. The camera faces the sternum.
func _check_collars(crowd: CrowdRenderer) -> bool:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	p.hair_style = BodyParams.HAIR_SHORT
	p.top_color = Color(0.08, 0.20, 0.58)
	p.bag = BodyParams.Bag.NONE
	var at := Vector3.UP * p.neck_y
	cam.position = at + Vector3.BACK * 5.0
	cam.look_at(at)
	cam.fov = rad_to_deg(2.0 * atan(0.5 / 5.0))
	var centres := PackedInt32Array()
	var ok := true
	for cut: int in BodyParams.Top.size():
		p.top = cut as BodyParams.Top
		var frame := await _render_collar(crowd, 0, p)
		BenchUtil.save_image(frame, out_dir.path_join("collar%d.png" % cut))
		var centre := _cloth_edge(frame, 400)
		centres.append(centre)
		# On the open layers the pale lining can have the same hue as skin.
		if cut == BodyParams.Top.JACKET or cut == BodyParams.Top.OVERSHIRT:
			continue
		var left := _cloth_edge(frame, 375)
		var right := _cloth_edge(frame, 424)
		var depth := centre - maxi(left, right)
		print("Cut %d edge %d/%d/%d" % [cut, left, centre, right])
		if mini(left, right) < 0 or depth < (13 if cut == BodyParams.Top.SHIRT else 4):
			ok = false
	# On short necks the rear rise used to reach the face UV seam,
	# painting a second band of shirt across the underside of the jaw.
	cam.fov = rad_to_deg(2.0 * atan(0.35 / 5.0))
	for k: int in [2, 3]:
		p = BodyParams.from_identity(BodyParams.canonical(CrowdRenderer.KINDS[k]))
		p.hair_style = BodyParams.HAIR_SHORT
		p.top_color = Color(0.06, 0.20, 0.88)
		p.bag = BodyParams.Bag.NONE
		p.top = BodyParams.Top.SHIRT
		at = Vector3.UP * p.neck_y
		cam.position = at + Vector3(0, -0.32, 1).normalized() * 5.0
		cam.look_at(at)
		var frame := await _render_collar(crowd, k, p)
		BenchUtil.save_image(frame, out_dir.path_join("throat%d.png" % k))
		var first := _cloth_edge(frame, 400, 190)
		print("Template %d first blue pixel at %d" % [k, first])
		if first < 222:
			ok = false
	return ok and centres[BodyParams.Top.TEE] > centres[BodyParams.Top.KNIT] + 2 \
		and centres[BodyParams.Top.KNIT] > centres[BodyParams.Top.HOODIE] + 3


func _render_collar(crowd: CrowdRenderer, k: int, p: BodyParams) -> Image:
	crowd.begin()
	crowd.add(k, Transform3D.IDENTITY, CrowdRenderer.pack_look(p, 0.25), true,
		0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
	crowd.commit()
	await process_frame
	RenderingServer.force_draw(false, 0.05)
	return root.get_texture().get_image()


func _cloth_edge(frame: Image, x: int, start: int = 212) -> int:
	for y: int in range(start, 260):
		var c := frame.get_pixel(x, y)
		if c.b8 > c.r8:
			return y
	return -1


# Change only the expression on a clean face. In order, lowered, near
# neutral, raised, then the same neutral mouth with opposite side bias.
func _check_expression(crowd: CrowdRenderer) -> bool:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	p.hair_style = BodyParams.HAIR_SHORT
	p.glasses = false
	var at := Vector3.UP * p.eye_y
	cam.position = at + Vector3.BACK * 5.0
	cam.look_at(at)
	cam.fov = rad_to_deg(2.0 * atan(1.25 * p.head_h / 5.0))
	var shape: Array[Vector3] = []
	var neutral: Image
	# All five seeds keep the same part.
	for seed_id: int in [57, 9, 3, 111, 115]:
		p.seed = seed_id
		crowd.begin()
		crowd.add(1, Transform3D.IDENTITY, CrowdRenderer.pack_look(p, 0.4), true,
			0.0, 0.0, 0.0, 0.0, 0.0)
		crowd.commit()
		await process_frame
		RenderingServer.force_draw(false, 0.05)
		var frame := root.get_texture().get_image()
		BenchUtil.save_image(frame, out_dir.path_join("mouth%d.png" % seed_id))
		if seed_id == 9:
			neutral = frame
			# The neutral seam should stay legible out to about 20 mm
			# on each side, then fade into the skin before the cheek.
			var middle := _lip_contrast(frame, 400)
			var wings := 0.0
			for side: int in [-1, 1]:
				var wing := _lip_contrast(frame, 400 + 16 * side)
				var edge := _lip_contrast(frame, 400 + 20 * side)
				print("Lip side %d centre %.3f wing %.3f edge %.3f" % [side, middle, wing, edge])
				if wing < 0.065 or edge > 0.65 * wing:
					return false
				wings += wing
			if wings < 0.9 * middle or wings > 1.4 * middle:
				return false
		elif seed_id == 3:
			# The cheek highlight should rise on both sides of the
			# smile while the upper lash stays at the same height.
			for x: int in [378, 422]:
				var lid := _face_patch(frame, x, 229) - _face_patch(neutral, x, 229)
				var cheek := _face_patch(frame, x, 237) - _face_patch(neutral, x, 237)
				var lash := _face_patch(frame, x, 221) - _face_patch(neutral, x, 221)
				print("Eye %d lid %.2f cheek %.2f lash %.2f" % [x, lid, cheek, lash])
				if lid < 1.0 or cheek > -0.5 or absf(lash) > 0.5:
					return false
		var left := _lip_row(frame, 388)
		var centre := _lip_row(frame, 400)
		var right := _lip_row(frame, 412)
		if minf(left, minf(centre, right)) < 0.0:
			return false
		# At 180 px per head, compare the hollow with the lit lower lip
		# and chin on either side. The mouth stays the deeper shadow.
		var y := roundi(centre)
		var roll := _face_patch(frame, 400, y + 5)
		var hollow := _face_patch(frame, 400, y + 10)
		var chin := _face_patch(frame, 400, y + 15)
		if minf(roll, chin) < 1.0:
			return false
		var dip := 1.0 - 2.0 * hollow / (roll + chin)
		var gap := (hollow - _face_patch(frame, 400, y)) / roll
		print("Seed %d hollow %.3f separation %.3f" % [seed_id, dip, gap])
		if dip < 0.04 or dip > 0.15 or gap < 0.035:
			return false
		var curve := centre - 0.5 * (left + right)
		print("Seed %d centre %.2f lift %.2f bias %.2f" % [seed_id, centre, curve, left - right])
		shape.append(Vector3(centre, curve, left - right))
	return (shape[0].y < shape[1].y - 0.35 and shape[2].y > shape[1].y + 0.7
		and absf(shape[0].x - shape[2].x) < 0.5 and shape[3].z < -1.0 and shape[4].z > 1.0)


# The seam bends away from the centre row. Track the strongest
# local dip relative to the surrounding tissue in each column.
func _lip_contrast(frame: Image, x: int) -> float:
	var peak := 0.0
	for y: int in range(271, 286):
		var surround := 0.5 * (_face_patch(frame, x, y - 5) + _face_patch(frame, x, y + 5))
		if surround > 1.0:
			peak = maxf(peak, 1.0 - _face_patch(frame, x, y) / surround)
	return peak


# At 180 px per head locate the lip seam by its contrast with the
# tissue above and below. Smooth over four columns to mute skin grain.
func _lip_row(frame: Image, x: int) -> float:
	var mass := 0.0
	var moment := 0.0
	for y: int in range(271, 286):
		var surround := 0.5 * (_face_patch(frame, x, y - 5) + _face_patch(frame, x, y + 5))
		var dip := maxf(0.0, surround - _face_patch(frame, x, y))
		mass += dip
		moment += y * dip
	return moment / mass if mass > 1.0 else -1.0


# Locate the moving inner brow by its shadow on the forehead.
func _brow_row(image: Image, x: int) -> float:
	var mass := 0.0
	var moment := 0.0
	for y: int in range(203, 217):
		var surround := 0.5 * (_face_patch(image, x, y - 6) + _face_patch(image, x, y + 6))
		var dip := maxf(0.0, surround - _face_patch(image, x, y))
		mass += dip
		moment += y * dip
	return moment / mass if mass > 1.0 else -1.0


# Hold the head and viewing direction fixed at 180 pixels per head.
# Compare a closed mouth with an open vowel and a return to silence.
func _check_speech(crowd: CrowdRenderer) -> bool:
	var ok := true
	for kind: int in [0, 1, 2]:
		var p := BodyParams.from_identity(BodyParams.canonical(CrowdRenderer.KINDS[kind]))
		p.glasses = false
		var at := Vector3.UP * p.eye_y
		cam.position = at + Vector3.BACK * 5.0
		cam.look_at(at)
		cam.fov = rad_to_deg(2.0 * atan(1.25 * p.head_h / 5.0))
		var look := CrowdRenderer.pack_look(p, 0.78 if kind == 1 else 0.24)
		var pose := HumanPose.new(p)
		pose.crowd_root = Transform3D.IDENTITY
		var frames: Array[Image] = []
		for opening: float in [0.0, 0.8, 0.0]:
			pose.crowd_jaw = opening
			crowd.begin()
			pose.add_to_crowd(crowd, kind, look, Vector3.ONE)
			crowd.commit()
			await process_frame
			RenderingServer.force_draw(false, 0.05)
			frames.append(root.get_texture().get_image())
			BenchUtil.save_image(frames.back(), out_dir.path_join("speech%d-%d.png" % [kind, frames.size()]))
		var eyes := _dye_change(frames[0], frames[1], Rect2(-0.23, -0.12, 0.46, 0.29))
		var lips := _dye_change(frames[0], frames[1], Rect2(-0.055, 0.28, 0.11, 0.08))
		var chin := _dye_change(frames[0], frames[1], Rect2(-0.085, 0.40, 0.17, 0.13))
		var rest := _dye_change(frames[0], frames[2], Rect2(-0.25, 0.20, 0.50, 0.36))
		# An open vowel should have a shallow arc. Carrying the closed
		# Cupid's bow into the opening produces a conspicuous V instead.
		var center := _lip_row(frames[1], 400)
		var flanks := 0.5 * (_lip_row(frames[1], 395) + _lip_row(frames[1], 405))
		var notch := absf(center - flanks)
		print("Speech %d lip %.2f chin %.2f eye %.2f rest %.2f notch %.2f" % [kind, lips, chin, eyes, rest, notch])
		ok = ok and lips > 4.0 and chin > 1.0 and eyes < 0.8 and rest < 0.8
		ok = ok and center > 0.0 and notch < 0.85
	return ok


# Isolate the first part of a look, then compare the two directions
# of neck motion with the pupils centred. Hold jaw and shoulders still.
func _check_elevation(crowd: CrowdRenderer) -> bool:
	var ok := true
	for kind: int in [0, 1]:
		var p := BodyParams.from_identity(BodyParams.canonical(CrowdRenderer.KINDS[kind]))
		p.glasses = false
		var at := Vector3.UP * p.eye_y
		cam.position = at + Vector3.BACK * 5.0
		cam.look_at(at)
		cam.fov = rad_to_deg(2.0 * atan(1.25 * p.head_h / 5.0))
		var look := CrowdRenderer.pack_look(p, 0.24 if kind == 0 else 0.78)
		var frames: Array[Image] = []
		for step: int in [-1, 1, -3, 3]:
			var pitch := step / 40.0 if absi(step) == 3 else 0.0
			var gaze := step / 128.0 if absi(step) == 1 else 0.0
			crowd.begin()
			crowd.add(kind, Transform3D.IDENTITY, look, true, 0.0, 0.0, 0.0, 0.0, 0.0,
					0.0, 0.0, 0.0, Vector3.ONE, 0.0, pitch, gaze)
			crowd.commit()
			await process_frame
			RenderingServer.force_draw(false, 0.05)
			frames.append(root.get_texture().get_image())
			BenchUtil.save_image(frames.back(), out_dir.path_join("elevation%d-%d.png" % [kind, step]))
		for side: int in [-1, 1]:
			var x := 400 + side * (25 if kind == 0 else 22)
			var upper := _face_patch(frames[0], x, 223) - _face_patch(frames[1], x, 223)
			var lower := _face_patch(frames[1], x, 227) - _face_patch(frames[0], x, 227)
			print("Pupil %d upper %.2f lower %.2f" % [x, upper, lower])
			ok = ok and upper > 1.0 and lower > 1.0
		var drift := _dye_change(frames[0], frames[1], Rect2(-0.16, 0.15, 0.32, 0.25))
		var rise := _lip_row(frames[3], 400) - _lip_row(frames[2], 400)
		print("Elevation %d mouth drift %.2f pitch travel %.2f px" % [kind, drift, rise])
		ok = ok and drift < 0.5 and rise > 3.0
	return ok


# Toggle the outermost gaze codes while keeping both skulls still.
func _check_eyes(crowd: CrowdRenderer) -> bool:
	var ok := true
	for kind: int in [0, 1]:
		var p := BodyParams.from_identity(BodyParams.canonical(CrowdRenderer.KINDS[kind]))
		p.hair_style = BodyParams.HAIR_SHORT
		p.glasses = false
		var at := Vector3.UP * p.eye_y
		cam.position = at + Vector3.BACK * 5.0
		cam.look_at(at)
		cam.fov = rad_to_deg(2.0 * atan(1.25 * p.head_h / 5.0))
		var look := CrowdRenderer.pack_look(p, 0.24 if kind == 0 else 0.78)
		var frames: Array[Image] = []
		for code: int in [-3, 0, 3, 0]:
			var flip := frames.size() == 3
			if flip:
				# These templates have no frames. Change only the brow.
				look.z ^= 1 << 29
			crowd.begin()
			crowd.add(kind, Transform3D.IDENTITY, look, true, 0.0, 0.0, 0.0, 0.0, 0.0,
				0.0, 0.0, code / 128.0)
			crowd.commit()
			await process_frame
			RenderingServer.force_draw(false, 0.05)
			frames.append(root.get_texture().get_image())
			var filename := "brow%d.png" % kind if flip else "eyes%d-%d.png" % [kind, code]
			BenchUtil.save_image(frames.back(), out_dir.path_join(filename))
		ok = _lower_face_visible(frames[1], kind) and ok
		# Fixed eye centres at 180 pixels per head height on these two
		# templates. Compare patches on either side of each pupil.
		for side: int in [-1, 1]:
			var x := 400 + side * (25 if kind == 0 else 22)
			var inner := x - 6 * side
			var before := _brow_row(frames[1], inner)
			var after := _brow_row(frames[3], inner)
			var rise := (before - after) * (1.0 if look.z >> 29 else -1.0)
			var drift := absf(_face_patch(frames[1], x, 225) - _face_patch(frames[3], x, 225))
			print("Brow %d lift %.2f px, pupil luma change %.2f" % [x, rise, drift])
			ok = ok and before > 0.0 and after > 0.0 and rise > 1.0 and rise < 4.0 and drift < 0.5
			var cheek := _face_patch(frames[1], x, 238)
			if cheek < 1.0:
				return false
			var left := _face_patch(frames[2], x - 4, 225) - _face_patch(frames[0], x - 4, 225)
			var right := _face_patch(frames[0], x + 4, 225) - _face_patch(frames[2], x + 4, 225)
			var brow := _face_patch(frames[1], x, 210)
			var lid := _face_patch(frames[1], x, 217)
			var centre := _face_patch(frames[1], x, 225)
			var corners := 0.5 * (_face_patch(frames[1], x - 7, 225) + _face_patch(frames[1], x + 7, 225))
			print("Eye %d gaze %.2f %.2f brow %.2f iris %.2f" % [x, left / cheek,
				right / cheek, (lid - brow) / cheek, (corners - centre) / cheek])
			ok = ok and minf(left, right) > 0.20 * cheek and lid - brow > 0.095 * cheek
			ok = ok and corners - centre > 0.12 * cheek and corners < 1.05 * cheek
			# Even on the shaded side the exposed eye corners should
			# pick up light from the lid, independently of iris contrast.
			print("Eye %d corners relative to cheek %.3f" % [x, corners / cheek])
			ok = ok and corners > 0.74 * cheek
			# At 180 px per head the old highlight brought the lower
			# lid almost to cheek brightness, leaving a horizontal slit.
			var lower := _face_patch(frames[1], x, 230)
			print("Lower lid %d relative to cheek %.3f" % [x, lower / cheek])
			ok = ok and lower < 0.91 * cheek and lower - centre > 0.20 * cheek
	return ok


# Compare the two nostrils with the strip of skin between them.
# Normalise each strip by its own tip light to allow for side lighting.
func _lower_face_visible(frame: Image, kind: int) -> bool:
	var nose_y := 257 if kind == 0 else 255
	var middle := 0.0
	var wing := 0.0
	for x: int in [392, 400, 408]:
		var tip := _face_patch(frame, x, nose_y - 7)
		if tip < 1.0:
			return false
		var ratio := _face_patch(frame, x, nose_y) / tip
		if x == 400:
			middle = ratio
		else:
			wing = maxf(wing, ratio)
	# The lower lip catches light below the seam. Reject both a
	# featureless mouth and a black bar running into the corners.
	var lip_y := 281 if kind == 0 else 278
	var seam := 0.0
	var outer := 0.0
	for x: int in [386, 400, 414]:
		var roll := _face_patch(frame, x, lip_y + 5)
		if roll < 1.0:
			return false
		var contrast := 1.0 - _face_patch(frame, x, lip_y) / roll
		if x == 400:
			seam = contrast
		else:
			outer = maxf(outer, contrast)
	print("Nose separation %.2f, lip centre %.2f, corners %.2f" % [middle - wing, seam, outer])
	return middle - wing > 0.055 and seam > 0.10 and seam < 0.27 and outer < seam - 0.015


func _face_patch(image: Image, x: int, y: int) -> float:
	var total := 0.0
	for row: int in range(y - 2, y + 2):
		for col: int in range(x - 2, x + 2):
			total += _luma(image.get_pixel(col, row))
	return total / 16.0


# Keep the same exposed temples and eye line at five metres. Toggle
# only the frame bits after the appearance has been generated.
func _check_glasses(crowd: CrowdRenderer) -> bool:
	const VIEWS := ["front", "profile", "rear"]
	const STYLES := ["off", "dark", "brass", "round"]
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	p.hair_style = BodyParams.HAIR_BALD
	# Keep the same resting expression and stubble density across frames.
	const SEEDS := [11, 11, 301, 216]
	cam.position = Vector3(0.0, p.eye_y, 5.0)
	cam.look_at(Vector3.UP * p.eye_y)
	cam.fov = rad_to_deg(2.0 * atan(1.25 * p.head_h / 5.0))
	var ok := true
	for view: int in VIEWS.size():
		var xf := Transform3D(Basis(Vector3.UP, view * PI * 0.5), Vector3.ZERO)
		var frames: Array[Image] = []
		for style: int in STYLES.size():
			p.glasses = style != 0
			p.seed = SEEDS[style]
			crowd.begin()
			crowd.add(0, xf, CrowdRenderer.pack_look(p, 0.4), true, 0.0, 0.0, 0.0, 0.0, 0.0)
			crowd.commit()
			await process_frame
			RenderingServer.force_draw(false, 0.05)
			frames.append(root.get_texture().get_image())
			var filename := "glasses-%s-%s.png" % [VIEWS[view], STYLES[style]]
			BenchUtil.save_image(frames.back(), out_dir.path_join(filename))
		for style: int in range(1, STYLES.size()):
			var a := frames[0]
			var b := frames[style]
			var spill := _dye_change(a, b, Rect2(-0.24, 0.13, 0.48, 0.15))
			if view == 0:
				# Require both rims but leave a clear centre over each iris.
				for x: float in [-0.139, 0.139]:
					var rim := _dye_change(a, b, Rect2(x - 0.12, -0.10, 0.24, 0.20))
					var iris := _dye_change(a, b, Rect2(x - 0.04, -0.03, 0.08, 0.06))
					print("%s rim %.2f iris %.2f" % [STYLES[style], rim, iris])
					ok = ok and rim > 0.8
					spill = maxf(spill, iris)
			elif view == 1:
				# Between the ear and the lens, away from the front rim.
				var arm := _dye_change(a, b, Rect2(0.06, -0.075, 0.15, 0.09))
				print("%s arm %.2f" % [STYLES[style], arm])
				ok = ok and arm > 0.8
			else:
				spill = maxf(spill, _dye_change(a, b, Rect2(-0.30, -0.12, 0.60, 0.24)))
			print("%s %s spill %.2f" % [VIEWS[view], STYLES[style], spill])
			ok = ok and spill < 0.8
		if view == 0:
			var finish := _dye_change(frames[1], frames[2], Rect2(-0.26, -0.10, 0.52, 0.20))
			var shape := _dye_change(frames[1], frames[3], Rect2(-0.26, -0.10, 0.52, 0.20))
			print("Dark to brass %.2f, square to round %.2f" % [finish, shape])
			ok = ok and finish > 1.0 and shape > 1.0
	return ok
