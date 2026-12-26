extends "res://devtools/people_preview.gd"
## Render regression for the open hem. Hold the pose and lighting fixed,
## varying only the left and right hip loads already used by the trousers.


func _run(_mode: String) -> void:
	_env()
	BenchUtil.set_render_size(Vector2i(800, 450))
	RenderingServer.render_loop_enabled = false
	var d := BodyParams.canonical("male")
	d.appearance_seed = 11
	_person(d, Vector3.ZERO, 0.0)
	cam.fov = 18
	cam.position = Vector3(0, 1.28, 2.92)
	cam.look_at(Vector3(0, 1.22, 0))
	var rig := rigs[0]
	rig.apply_pose(poses[0])
	var spans: Array[Vector2i] = []
	for load_value: Vector4 in [Vector4.ZERO, Vector4(1, 0, 0, 0), Vector4(0, 0, 1, 0)]:
		rig.mesh_instance.set_instance_shader_parameter(&"folds", load_value)
		for tick: int in 4:
			await process_frame
			RenderingServer.force_draw(false, 0.05)
		var frame := root.get_texture().get_image()
		BenchUtil.save_image(frame, out_dir.path_join("hem%d.png" % spans.size()))
		spans.append(_edges(frame))
	print("Undershirt edges at rest, left hip, right hip ", spans)
	var left := spans[1] - spans[0]
	var right := spans[2] - spans[0]
	# The wearer faces the camera, so their left panel is on screen right.
	var passed := left.y >= 3 and absi(left.x) <= 2 and right.x <= -3 and absi(right.y) <= 2
	quit(0 if passed else 1)


func _edges(frame: Image) -> Vector2i:
	var total := Vector2.ZERO
	for y: int in range(364, 374):
		var edge := Vector2(450, 350)
		for x: int in range(350, 451):
			var c := frame.get_pixel(x, y)
			if c.r8 > 136 and abs(c.r8 - c.b8) < 22:
				edge.x = minf(edge.x, x)
				edge.y = maxf(edge.y, x)
		total += edge
	return Vector2i((total / 10.0).round())
