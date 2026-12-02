extends SceneTree
## Dev tool (vegetation look): the built-in tree species on a flat lawn under
## a plain sky and sun, LOD0 in front and LOD1 / impostor of the same species
## behind, so foliage and bark can be judged without the world around them.
## Saves <out_dir>/specimen_<view>.jpg for each view.
## Usage: Godot --path game -s res://devtools/veg_specimen.gd -- <out_dir> [views: front,close,lod,top] [season: summer|autumn|winter]

var out_dir: String = "user://veg_specimen"
var cam: Camera3D
var lib: Array[VegetationSpecies] = []


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	var views: PackedStringArray = ["front", "close", "lod"] if args.size() < 2 else args[1].split(",")
	var season: String = args[2] if args.size() > 2 else "summer"
	DirAccess.make_dir_recursive_absolute(out_dir)
	BenchUtil.keep_window_drawable()
	DisplayServer.window_set_size(Vector2i(1600, 900))
	match season:
		"autumn":
			RenderingServer.global_shader_parameter_set("ur_autumn", 1.0)
			RenderingServer.global_shader_parameter_set("ur_leaf", 0.8)
		"winter":
			RenderingServer.global_shader_parameter_set("ur_leaf", 0.0)
			RenderingServer.global_shader_parameter_set("ur_snow_cover", 0.5)
		_:
			RenderingServer.global_shader_parameter_set("ur_leaf", 1.0)
			RenderingServer.global_shader_parameter_set("ur_autumn", 0.0)
	_build_scene()
	_run.call_deferred(views)


func _build_scene() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var mat := ProceduralSkyMaterial.new()
	sky.sky_material = mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -35, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 200.0
	root.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(400, 400)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.3, 0.38, 0.18)
	ground.material_override = gm
	root.add_child(ground)
	var t0: int = Time.get_ticks_usec()
	lib = VegetationLibrary.create_default()
	print("species generated in %.1f ms" % ((Time.get_ticks_usec() - t0) * 0.001))
	var x: float = -34.0
	for s: VegetationSpecies in lib:
		if s.kind == VegetationMeshGen.KIND_GRASS:
			continue
		var w: float = maxf(s.crown_radius * 2.0, 3.0)
		x += w * 0.5
		for lod: int in 3:
			var mi := MeshInstance3D.new()
			mi.mesh = s.lods[lod] if lod < 2 else s.impostor
			mi.position = Vector3(x, 0.0, -lod * 26.0)
			root.add_child(mi)
		x += w * 0.5 + 2.0
	cam = Camera3D.new()
	cam.fov = 60.0
	cam.far = 2000.0
	root.add_child(cam)
	cam.make_current()


func _run(views: PackedStringArray) -> void:
	for s: VegetationSpecies in lib:
		await s.bake_impostor(self)
	for v: String in views:
		match v:
			"front":
				cam.position = Vector3(0, 9, 46)
				cam.look_at(Vector3(0, 10, 0))
			"close":
				cam.position = Vector3(-18, 3, 14)
				cam.look_at(Vector3(-18, 8, 0))
			"lod":
				cam.position = Vector3(0, 12, 75)
				cam.look_at(Vector3(0, 9, -20))
			"top":
				cam.position = Vector3(0, 60, 40)
				cam.look_at(Vector3(0, 0, -10))
		for i: int in 30:
			await process_frame
		var img: Image = await BenchUtil.capture(self)
		BenchUtil.save_image(img, out_dir.path_join("specimen_%s.jpg" % v), 1600)
		print("saved ", v)
	quit()
