extends "res://devtools/people_preview.gd"
## Render the passing glance and check the dark lid line in the near eye.
## Windowed, --disable-render-loop. See docs/reports/lid-motion.md.

func _run(_filter: String) -> void:
	_env()
	BenchUtil.set_render_size(Vector2i(640, 360))
	RenderingServer.render_loop_enabled = false
	var d := BodyParams.canonical("female")
	d.appearance_seed = 442
	_person(d, Vector3.ZERO, 0.0)
	var pose := poses[0]
	# The absolute lid rows below use the original level head. Keep
	# the moving target and the full turn, isolating the blink from
	# the seeded neck pitch and head roll added after calibration.
	pose._neck_flex = 0.0
	pose._head_incline = 0.0
	pose.outdoors = true
	cam.fov = 21
	cam.position = Vector3(-0.25, 1.56, 0.89)
	cam.look_at(Vector3(0, 1.53, 0))
	var passed := true
	for tick: int in 156:
		pose.look_at_dir = Vector3(-4.5 + (tick - 90) / 15.0, -0.44, 1.9) if tick >= 90 and tick < 123 else Vector3.ZERO
		pose.update(1.0 / 60.0)
		if tick < 112:
			continue
		rigs[0].global_transform = pose.root
		rigs[0].apply_pose(pose)
		await process_frame
		RenderingServer.force_draw(false, 0.05)
		var frame := root.get_texture().get_image()
		BenchUtil.save_image(frame, out_dir.path_join("pack%d.png" % tick))
		if tick >= 123 and tick <= 132:
			var contrast := _dark_spike(frame)
			print("tick %d peak isolated contrast %.1f" % [tick, contrast])
			if contrast > 75.0:
				push_error("Isolated dark pixel in moving lids at tick %d" % tick)
				passed = false
		if tick == 122 or (tick >= 125 and tick <= 128):
			var row := _lid_row(frame)
			print("tick %d lid centre %.3f" % [tick, row])
			var ok := row > 173.0 and row < 176.0 if tick == 122 else row > 176.0 and row < 177.6
			if not ok:
				push_error("Unexpected lid height at tick %d" % tick)
				passed = false
	quit(0 if passed else 1)


func _luma(pixel: Color) -> float:
	return 0.299 * pixel.r8 + 0.587 * pixel.g8 + 0.114 * pixel.b8


# Look for a single dark pixel surrounded by much brighter skin.
func _dark_spike(frame: Image) -> float:
	if frame.get_size() != Vector2i(640, 360):
		return INF
	var peak := 0.0
	for y: int in range(168, 183):
		for x: int in range(192, 290):
			var neighbours := _luma(frame.get_pixel(x - 1, y)) + _luma(frame.get_pixel(x + 1, y))
			neighbours += _luma(frame.get_pixel(x, y - 1)) + _luma(frame.get_pixel(x, y + 1))
			peak = maxf(peak, neighbours * 0.25 - _luma(frame.get_pixel(x, y)))
	return peak


func _lid_row(frame: Image) -> float:
	if frame.get_size() != Vector2i(640, 360):
		return -1.0
	var moment := 0.0
	var total := 0.0
	for y: int in range(171, 184):
		for x: int in range(251, 274):
			var luma := _luma(frame.get_pixel(x, y))
			var weight := maxf(122.0 - luma, 0.0)
			moment += y * weight
			total += weight
	return moment / total if total > 0.0 else -1.0
