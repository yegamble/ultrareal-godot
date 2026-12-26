extends SceneTree
## Dev tool: the crowd (MultiMesh) tier next to near rigs of the same people:
## rows of walkers, sitters and a sleeper rendered both ways.
## Usage: Godot --path game -s res://devtools/crowd_preview.gd -- <out_dir>


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://crowd_preview"
	DirAccess.make_dir_recursive_absolute(out_dir)
	BenchUtil.keep_window_drawable()
	_run.call_deferred(out_dir)


func _run(out_dir: String) -> void:
	var we := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.7, 0.75, 0.82)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.58, 0.62)
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	we.environment = e
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-45.0), deg_to_rad(-30.0), 0.0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 60)
	g.mesh = pm
	root.add_child(g)
	var crowd := CrowdRenderer.new()
	crowd.setup(root.get_world_3d().scenario, 32)
	var ids: Array[Dictionary] = [BodyParams.canonical("male"), BodyParams.canonical("female"), BodyParams.canonical("child"), BodyParams.canonical("toddler"), BodyParams.canonical("elder"),
		{"id": 12, "sex": 0, "age_years": 24, "occupation": 7, "build": 60, "skin": 150, "hair_color": 0, "hair_style": 4, "flags": 0, "height_m": 1.68, "appearance_seed": 1003, "top_rgb": Color(0.85, 0.75, 0.2), "bottom_rgb": Color(0.15, 0.15, 0.17)},
		{"id": 11, "sex": 1, "age_years": 45, "occupation": 3, "build": 230, "skin": 200, "hair_color": 0, "hair_style": 3, "flags": 2, "height_m": 1.83, "appearance_seed": 1002, "top_rgb": Color(0.7, 0.7, 0.68), "bottom_rgb": Color(0.2, 0.22, 0.3)}]
	var crowd_poses: Array[HumanPose] = []
	var crowd_ps: Array[BodyParams] = []
	var rigs: Array[HumanRig] = []
	var near_poses: Array[HumanPose] = []
	for k: int in ids.size():
		var p := BodyParams.from_identity(ids[k])
		var x: float = -4.5 + k * 1.5
		var cp := HumanPose.new(p)
		cp.floor_y = 0.0
		cp.snap(Vector3(x, 0, 2.0), 0.0)
		crowd_poses.append(cp)
		crowd_ps.append(p)
		var np := HumanPose.new(p)
		np.floor_y = 0.0
		np.snap(Vector3(x, 0, -2.0), 0.0)
		near_poses.append(np)
		var j := HumanSkeleton.joints(p)
		var rig := HumanRig.new()
		root.add_child(rig)
		rig.assign(k, p, HumanMesh.to_mesh(HumanMesh.build(p)), HumanSkeleton.make_skin(j), j)
		rigs.append(rig)
	var cam := Camera3D.new()
	cam.fov = 45.0
	root.add_child(cam)
	cam.make_current()
	var shots: Array = [["walk", HumanPose.ACT_WALK], ["sit", HumanPose.ACT_SIT], ["idle", HumanPose.ACT_IDLE]]
	for sh: Array in shots:
		var act: int = sh[1]
		for k: int in ids.size():
			var y: float = 0.45 if act == HumanPose.ACT_SIT else 0.0
			crowd_poses[k].activity = act
			near_poses[k].activity = act
			crowd_poses[k].snap(Vector3(-4.5 + k * 1.5, y, 2.0), 0.0)
			near_poses[k].snap(Vector3(-4.5 + k * 1.5, y, -2.0), 0.0)
		for f: int in 75:
			crowd.begin()
			for k: int in ids.size():
				for pose: HumanPose in [crowd_poses[k], near_poses[k]]:
					if act == HumanPose.ACT_WALK:
						pose.pos += Vector3(0, 0, 1.3 / 60.0)
				crowd_poses[k].update_crowd(1.0 / 60.0)
				near_poses[k].update(1.0 / 60.0)
				rigs[k].global_transform = near_poses[k].root
				rigs[k].apply_pose(near_poses[k])
				var tp: BodyParams = crowd.templates[CrowdRenderer.template_for(crowd_ps[k])]
				var sc: float = crowd_ps[k].height / tp.height
				crowd.add(CrowdRenderer.template_for(crowd_ps[k]), Transform3D(crowd_poses[k].crowd_root.basis * Basis.from_scale(Vector3(sc, sc, sc)), crowd_poses[k].crowd_root.origin), CrowdRenderer.pack_look(crowd_ps[k], 0.4), true, crowd_poses[k].crowd_arm, crowd_poses[k].crowd_hip_l, crowd_poses[k].crowd_knee_l, crowd_poses[k].crowd_hip_r, crowd_poses[k].crowd_knee_r, crowd_poses[k].crowd_load, crowd_poses[k].crowd_yaw, crowd_poses[k].attention.x)
			crowd.commit()
			var zc: float = crowd_poses[0].pos.z
			cam.global_position = Vector3(-1.0, 3.2, zc + 9.0)
			cam.look_at(Vector3(0.0, 0.7, zc - 1.0))
			await process_frame
		var img: Image = await BenchUtil.capture(self)
		BenchUtil.save_image(img, out_dir.path_join("crowd_%s.png" % sh[0]))
		print("saved ", sh[0])
	crowd.free_rids()
	quit()
