extends "res://devtools/people_preview.gd"
## Render regression. Pass an output directory, or an existing capture
## directory followed by "check" to measure saved PNGs headlessly.


func _run(mode: String) -> void:
	if mode != "check":
		await _capture_turn()
	var passed := true
	for tick: int in [38, 44, 48, 52]:
		var frame := Image.load_from_file(out_dir.path_join("pack%d.png" % tick))
		if frame == null or frame.get_size() != Vector2i(800, 450):
			quit(1)
			return
		# Follow the moving edge by finding the first neutral or blue
		# fabric below warm skin. Use the median to reject stray pixels.
		var contrast: Array[int] = []
		for x: int in range(370, 441):
			for y: int in range(350, 450):
				var c := frame.get_pixel(x, y)
				if c.r8 - c.b8 < 15:
					contrast.append(frame.get_pixel(x, y - 13).r8 - frame.get_pixel(x, y - 3).r8)
					break
		contrast.sort()
		if contrast.size() < 60:
			quit(1)
			return
		var median: int = contrast[contrast.size() >> 1]
		print("tick %d neckline contrast %d" % [tick, median])
		passed = passed and median >= 4 and median <= 45
	quit(0 if passed else 1)


func _capture_turn() -> void:
	_env()
	BenchUtil.set_render_size(Vector2i(800, 450))
	RenderingServer.render_loop_enabled = false
	var d := BodyParams.canonical("male")
	d.appearance_seed = 11
	_person(d, Vector3.ZERO, -1.57)
	cam.fov = 18
	cam.position = Vector3(0, 1.62, 1.17)
	cam.look_at(Vector3(0, 1.61, 0))
	var pose := poses[0]
	for tick: int in 53:
		pose.activity = HumanPose.ACT_WALK
		pose.heading = -1.57 + 0.85 * smoothstep(20, 50, tick)
		pose.pos += Vector3(sin(pose.heading), 0, cos(pose.heading)) * 1.25 / 60.0
		pose.update(1.0 / 60.0)
		rigs[0].global_transform = pose.root
		rigs[0].position = Vector3.ZERO
		rigs[0].apply_pose(pose)
		await process_frame
		RenderingServer.force_draw(false, 0.05)
		if tick >= 18 and tick % 2 == 0:
			var path := out_dir.path_join("pack%d.png" % tick)
			BenchUtil.save_image(root.get_texture().get_image(), path)
