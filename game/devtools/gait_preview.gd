extends SceneTree
## Dev tool: contact sheet of the procedural gait seen from the side (walk,
## run, child walk), camera tracking the character. Windowed only.
## Usage: Godot --path game -s res://devtools/gait_preview.gd -- <out_dir> [speed=1.4] [kind=male]

var out_dir: String = "user://gait_preview"


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	BenchUtil.keep_window_drawable()
	_run.call_deferred(float(args[1]) if args.size() > 1 else 1.4, args[2] if args.size() > 2 else "male")


func _run(speed: float, kind: String) -> void:
	var we := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.75, 0.78, 0.82)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.6, 0.62, 0.65)
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	we.environment = e
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-50.0), deg_to_rad(20.0), 0.0)
	sun.shadow_enabled = true
	root.add_child(sun)
	# Ground with 0.5 m stripes to judge foot sliding.
	for i: int in 80:
		var m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.5, 0.02, 3.0)
		m.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.35, 0.35, 0.34) if i % 2 == 0 else Color(0.5, 0.5, 0.48)
		m.material_override = mat
		m.position = Vector3(-5.0 + i * 0.5 + 0.25, -0.01, 0.0)
		root.add_child(m)
	var p: BodyParams = BodyParams.from_identity(BodyParams.canonical(kind))
	var mesh: ArrayMesh = HumanMesh.to_mesh(HumanMesh.build(p))
	var j: PackedVector3Array = HumanSkeleton.joints(p)
	var rig := HumanRig.new()
	root.add_child(rig)
	rig.assign(1, p, mesh, HumanSkeleton.make_skin(j), j)
	var pose := HumanPose.new(p)
	pose.floor_y = 0.0
	pose.snap(Vector3(-4.0, 0.0, 0.0), PI * 0.5)
	var cam := Camera3D.new()
	cam.fov = 35.0
	root.add_child(cam)
	cam.make_current()
	var frames: Array[Image] = []
	var dt: float = 1.0 / 60.0
	var cycle: float = pose.stride_for(speed) / speed
	var total: int = int((1.5 + cycle) * 60.0)
	var shots: int = 8
	for i: int in total:
		pose.activity = HumanPose.ACT_WALK
		pose.pos += Vector3(speed * dt, 0.0, 0.0)
		pose.update(dt)
		rig.global_transform = pose.root
		rig.apply_pose(pose)
		cam.global_position = Vector3(pose.pos.x, p.height * 0.55, 3.6 * p.height / 1.75)
		cam.look_at(Vector3(pose.pos.x, p.height * 0.5, 0.0))
		var k: int = i - int(1.5 * 60.0)
		if k >= 0 and k % maxi(1, int(cycle * 60.0 / shots)) == 0 and frames.size() < shots:
			await process_frame
			var img: Image = await BenchUtil.capture(self)
			img.resize(img.get_width() / 4, img.get_height() / 4)
			frames.append(img)
		else:
			await process_frame
	var w: int = frames[0].get_width()
	var h: int = frames[0].get_height()
	var sheet := Image.create(w * 4, h * 2, false, frames[0].get_format())
	for k: int in frames.size():
		sheet.blit_rect(frames[k], Rect2i(0, 0, w, h), Vector2i((k % 4) * w, (k / 4) * h))
	BenchUtil.save_image(sheet, out_dir.path_join("gait_%s_%.1f.png" % [kind, speed]))
	print("stride %.2f m, cadence %.2f steps/s, ik clamps %d" % [pose.stride, 2.0 * speed / pose.stride, pose.stat_ik_clamped])
	quit()
