extends "res://devtools/people_preview.gd"
## Hold the jaw, head and camera still. A change in lip colour alone
## must not pass the silhouette check. Run with a real rendering backend.


func _run(mode: String) -> void:
	_env()
	BenchUtil.set_render_size(Vector2i(800, 450))
	if mode not in ["motion", "beard"]:
		# Isolate geometry from the history of earlier mouth shapes.
		root.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		root.scaling_3d_scale = 1.0
		root.use_taa = false
	RenderingServer.render_loop_enabled = false
	var d := BodyParams.canonical("male")
	d.appearance_seed = 11
	if mode == "beard":
		d.flags = BodyParams.FLAG_BEARD
		_person(d, Vector3.ZERO, -0.26)
		cam.fov = 18
		cam.position = Vector3(0, 1.59, 0.90)
		cam.look_at(Vector3(0, 1.58, 0))
		await _motion(true)
		return
	_person(d, Vector3.ZERO, -1.57)
	cam.fov = 18
	cam.position = Vector3(0, 1.62, 1.17)
	cam.look_at(Vector3(0, 1.61, 0))
	if mode == "motion":
		await _motion()
		return
	var pose := poses[0]
	pose.rot[HumanSkeleton.JAW] = Quaternion(Vector3.RIGHT, 0.5 * HumanPose.JAW_OPEN_RAD)
	var edges: Array[Vector3] = []
	for rounding: float in [-0.8, 0.0, 0.8, 0.0]:
		pose.speech = Vector2(0.5, rounding)
		rigs[0].apply_pose(pose)
		for tick: int in 4:
			await process_frame
			RenderingServer.force_draw(false, 0.05)
		var frame := root.get_texture().get_image()
		BenchUtil.save_image(frame, out_dir.path_join("mouth%d.png" % edges.size()))
		edges.append(Vector3(_edge(frame, 201, 211), _edge(frame, 243, 261), _edge(frame, 279, 287)))
	print("Nose, lips and chin at spread, neutral, rounded and release ", edges)
	var passed := edges[1].y - edges[2].y > 2.0 and edges[0].y - edges[1].y > 0.4
	for edge: Vector3 in edges:
		passed = passed and absf(edge.x - edges[1].x) < 1.0 and absf(edge.z - edges[1].z) < 1.0
	quit(0 if passed and absf(edges[3].y - edges[1].y) < 0.5 else 1)


func _edge(frame: Image, start: int, stop: int) -> float:
	var total := 0
	for y: int in range(start, stop):
		var x := 270
		while x < 350:
			var c := frame.get_pixel(x, y)
			if c.r8 - c.b8 > 18:
				break
			x += 1
		if x == 350:
			return NAN
		total += x
	return float(total) / (stop - start)


# Keep the production temporal path for this replay. The bounds are
# calibrated for the Linux High preset at 800 x 450.
func _motion(beard: bool = false) -> void:
	var exposed := 0
	var edge_jump := 0.0
	var rounded := false
	var teeth_visible := false
	var jaw_detail := false
	var pose := poses[0]
	var peak := 0.0
	var dark := 0
	for tick: int in 53:
		pose.t = float(tick + 30) / 60.0
		pose._articulate(0.1, 1.0 / 60.0)
		rigs[0].apply_pose(pose)
		# Submit the rig before the first sample. With a fixed time
		# step the initial draw can contain only the environment.
		if tick < 16 or tick % 2 != 0:
			continue
		await process_frame
		RenderingServer.force_draw(false, 0.05)
		if tick == 16:
			continue
		var frame := root.get_texture().get_image()
		BenchUtil.save_image(frame, out_dir.path_join("pack%d.png" % tick))
		if beard:
			# The dense centre above the lip must stay covered through rounding.
			rounded = rounded or pose.speech.y > 0.8
			if tick == 28:
				teeth_visible = _check_incisors(frame)
				jaw_detail = _check_beard_shadow(frame)
			var count := 0
			for y: int in range(184, 198):
				for x: int in range(356, 382):
					if _luma(frame, x, y) > 130.0:
						count += 1
			exposed = maxi(exposed, count)
			edge_jump = maxf(edge_jump, _beard_jump(frame))
			continue
		for y: int in range(240, 263):
			for x: int in range(296, 334):
				var level := _luma(frame, x, y)
				# A silhouette step is expected. Count dips below BOTH neighbours.
				var horizontal := minf(_luma(frame, x - 1, y), _luma(frame, x + 1, y))
				var vertical := minf(_luma(frame, x, y - 1), _luma(frame, x, y + 1))
				peak = maxf(peak, maxf(horizontal, vertical) - level)
				if level < 80 and x >= 302 and x < 325:
					dark += 1
	if beard:
		print("Peak exposed moustache pixels ", exposed, ", rounded ", rounded)
		print("Peak moustache coverage step ", edge_jump)
		quit(0 if jaw_detail and teeth_visible and rounded and exposed < 10 and edge_jump < 3.5 else 1)
		return
	print("Mouth peak dip %.2f, dark samples %d" % [peak, dark])
	quit(0 if peak < 30.0 and dark >= 90 else 1)


func _luma(frame: Image, x: int, y: int) -> float:
	var c := frame.get_pixel(x, y)
	return 0.299 * c.r8 + 0.587 * c.g8 + 0.114 * c.b8


# Integrate the dark portion of each column across the upper moustache.
# Partial coverage counts proportionally between hair and skin luma.
func _beard_jump(frame: Image) -> float:
	var previous := 0.0
	var peak := 0.0
	for x: int in range(345, 385):
		var coverage := 0.0
		for y: int in range(160, 190):
			coverage += clampf((160.0 - _luma(frame, x, y)) / 90.0, 0.0, 1.0)
		if x > 345:
			peak = maxf(peak, absf(coverage - previous))
		previous = coverage
	return peak


# Spread vowel at the same camera and exposure. Enamel should form a
# narrow highlight between two shadows without spilling onto the lip.
func _check_incisors(frame: Image) -> bool:
	var peak := 0.0
	var lit_columns := 0
	for x: int in range(360, 380):
		var ridge := 0.0
		for y: int in range(211, 215):
			var level := _luma(frame, x, y)
			peak = maxf(peak, level)
			var surround := maxf(_luma(frame, x, y - 3), _luma(frame, x, y + 3))
			ridge = maxf(ridge, level - surround)
		if ridge > 10.0:
			lit_columns += 1
	print("Incisor peak %.2f, lit columns %d" % [peak, lit_columns])
	return peak < 140.0 and lit_columns >= 8


# The underside should retain dark fibre variation below the brighter chin.
func _check_beard_shadow(frame: Image) -> bool:
	var total := 0.0
	var squares := 0.0
	for y: int in range(277, 284):
		for x: int in range(372, 412):
			var level := _luma(frame, x, y)
			total += level
			squares += level * level
	var mean := total / 280.0
	var contrast := sqrt(maxf(0.0, squares / 280.0 - mean * mean))
	print("Jaw shadow mean %.2f, deviation %.2f" % [mean, contrast])
	return mean > 10.0 and mean < 25.0 and contrast > 1.0
