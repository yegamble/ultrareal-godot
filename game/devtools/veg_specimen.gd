extends SceneTree
## Dev tool (vegetation look): every built-in tree and shrub species on a flat
## lawn under a plain sky and sun, so shapes, foliage and bark can be judged
## without the world around them. Saves <out_dir>/specimen_<view>.jpg.
##   front     the species line-up (variant 0, LOD0), side by side
##   top       the line-up from above (crowns must not show their skeletons)
##   lod       the line-up with LOD1 and the impostor of each species behind it
##   close     a near view of the first trees
##   var_<form>  the four shape variants of one form (e.g. var_spruce)
##   one_<form>  variant 0 of one form, close; top_<form> the same from above
##   stand_<form> a 7 x 7 stand of one form, 4.5 m apart (variants by hash)
##   <view>@winter / @summer  switches the season before that view
## Usage (unattended, AGENTS.md): Godot --path game --windowed --resolution 800x450
##   -s res://devtools/veg_specimen.gd -- <out_dir> [views,...] [summer|autumn|winter] [width] </dev/null

var out_dir: String = "user://veg_specimen"
var cam: Camera3D
var lib: Array[VegetationSpecies] = []
var line_x: Dictionary = {}     # species name -> x of its line-up slot
var line_w: float = 0.0
var var_x: Dictionary = {}      # form -> x of its variant row (z = 0)
var stand_at: Dictionary = {}   # form -> centre of its stand
var width: int = 1600


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	var views: PackedStringArray = ["front", "close", "lod"] if args.size() < 2 else args[1].split(",")
	var season: String = args[2] if args.size() > 2 else "summer"
	if args.size() > 3:
		width = int(args[3])
	DirAccess.make_dir_recursive_absolute(out_dir)
	BenchUtil.keep_window_drawable()
	match season:
		"autumn":
			RenderingServer.global_shader_parameter_set("ur_autumn", 1.0)
			RenderingServer.global_shader_parameter_set("ur_leaf", 0.8)
		"winter":
			RenderingServer.global_shader_parameter_set("ur_leaf", 0.0)
			RenderingServer.global_shader_parameter_set("ur_snow_cover", 0.0)
		_:
			RenderingServer.global_shader_parameter_set("ur_leaf", 1.0)
			RenderingServer.global_shader_parameter_set("ur_autumn", 0.0)
	_build_scene()
	_run.call_deferred(views)


func _form_of(s: VegetationSpecies) -> String:
	for sp: Array in VegetationLibrary.SPECS:
		if int(sp[0]) == s.id:
			return str(sp[2])
	return s.name


func _mesh(mesh: Mesh, pos: Vector3, yaw: float = 0.0) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation.y = yaw
	root.add_child(mi)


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
	sun.directional_shadow_max_distance = 250.0
	root.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(9000, 9000)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.3, 0.38, 0.18)
	ground.material_override = gm
	root.add_child(ground)
	var t0: int = Time.get_ticks_usec()
	lib = VegetationLibrary.create_default()
	print("species generated in %.1f ms" % ((Time.get_ticks_usec() - t0) * 0.001))
	var x: float = 0.0
	var zrow: float = 0.0
	var sx: float = 0.0
	for s: VegetationSpecies in lib:
		if s.kind == VegetationMeshGen.KIND_GRASS:
			continue
		var w: float = maxf(s.crown_radius * 2.0, 2.0)
		x += w * 0.5
		line_x[s.name] = x
		_mesh(s.lods[0], Vector3(x, 0.0, 0.0))
		_mesh(s.lods[0], Vector3(x + 2000.0, 0.0, 0.0))
		_mesh(s.lods[1], Vector3(x + 2000.0, 0.0, -30.0))
		_impostor(s, Vector3(x + 2000.0, 0.0, -60.0))
		x += w * 0.5 + 1.5
		# Variant row (far away from the line-up).
		var form: String = _form_of(s)
		var vx: float = 400.0 + zrow
		var_x[form] = vx
		for v: int in s.variant_lods.size():
			_mesh((s.variant_lods[v] as Array)[0], Vector3(vx + v * (w + 1.5), 0.0, 0.0))
		zrow += 200.0
		# A stand (MultiMesh with variants by hash, like the game draws it).
		var centre := Vector3(400.0 + sx, 0.0, 600.0)
		stand_at[form] = centre
		sx += 200.0
		_stand(s, centre)
	line_w = x
	cam = Camera3D.new()
	cam.fov = 50.0
	cam.far = 3000.0
	root.add_child(cam)
	cam.make_current()


## The impostor of variant 0 as the game draws it (a one-instance MultiMesh:
## unit quads scaled to the species, its atlas cell in custom.w).
func _impostor(s: VegetationSpecies, pos: Vector3) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = s.impostor
	mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D(Basis.IDENTITY.scaled(Vector3(s.impostor_size.x, s.impostor_size.y, s.impostor_size.x)), Vector3.ZERO))
	mm.set_instance_custom_data(0, Color(0.3, 0.5, 1.0, s.impostor_custom_w(0)))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.position = pos
	root.add_child(mmi)


## A 7 x 7 stand drawn like VegetationSystem draws trees: LOD0 MultiMeshes per
## variant with INSTANCE_CUSTOM.w = variant + 1, variants from the hash.
func _stand(s: VegetationSpecies, centre: Vector3) -> void:
	var sizes: Dictionary = {s.id: [s.id, 1.0, s.variant_lods.size(), s.crowd_variants, s.collides, 0.0, 1.0, 1.0]}
	var sp := PackedInt32Array()
	var st := PackedByteArray()
	var pos := PackedVector3Array()
	var yaw := PackedFloat32Array()
	var sc := PackedFloat32Array()
	var r := RandomNumberGenerator.new()
	r.seed = 5
	var step: float = clampf(s.crown_radius * 0.9, 1.0, 5.0)
	for i: int in 49:
		sp.append(s.id)
		st.append(0)
		pos.append(Vector3((i % 7 - 3) * step + r.randf_range(-0.6, 0.6), 0.0, (i / 7 - 3) * step + r.randf_range(-0.6, 0.6)))
		yaw.append(r.randf() * TAU)
		sc.append(r.randf_range(0.85, 1.15))
	var var_of: PackedByteArray = VegetationSystem.variants_for(3, 4, sp, st, pos, sizes)
	for v: int in s.variant_lods.size():
		var idx := PackedInt32Array()
		for i: int in 49:
			if var_of[i] == v:
				idx.append(i)
		if idx.is_empty():
			continue
		var buf: PackedFloat32Array = VegetationSystem._fill(3, 4, idx, sp, pos, yaw, sc, sizes, var_of)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = (s.variant_lods[v] as Array)[0]
		mm.instance_count = idx.size()
		mm.buffer = buf
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.position = centre
		root.add_child(mmi)


func _run(views: PackedStringArray) -> void:
	for s: VegetationSpecies in lib:
		await s.bake_impostor(self)
	var mid: float = line_w * 0.5
	for vv: String in views:
		# "<view>@winter" / "@summer": switch the season for that view.
		var v: String = vv.get_slice("@", 0)
		var tag: String = vv.replace("@", "_")
		if vv.ends_with("@winter"):
			RenderingServer.global_shader_parameter_set("ur_leaf", 0.0)
			RenderingServer.global_shader_parameter_set("ur_autumn", 0.0)
		elif vv.ends_with("@summer"):
			RenderingServer.global_shader_parameter_set("ur_leaf", 1.0)
		if v == "front":
			cam.position = Vector3(mid, 8, line_w * 0.66)
			cam.look_at(Vector3(mid, 12, 0))
		elif v == "top":
			cam.position = Vector3(mid, 95, 60)
			cam.look_at(Vector3(mid, 0, -5))
		elif v == "lod":
			cam.position = Vector3(mid + 2000.0, 16, 150)
			cam.look_at(Vector3(mid + 2000.0, 9, -25))
		elif v == "close":
			cam.position = Vector3(18, 3, 20)
			cam.look_at(Vector3(18, 9, 0))
		elif v.begins_with("var_"):
			var form: String = v.substr(4)
			var s: VegetationSpecies = _by_form(form)
			if s == null:
				continue
			var w: float = maxf(s.crown_radius * 2.0, 2.0)
			var cx: float = float(var_x[form]) + 1.5 * (w + 1.5)
			var d: float = maxf(s.height * 1.25, (w + 1.5) * 4.0 * 0.95)
			cam.position = Vector3(cx, s.height * 0.35, d)
			cam.look_at(Vector3(cx, s.height * 0.45, 0.0))
		elif v.begins_with("one_") or v.begins_with("top_"):
			var form: String = v.substr(4)
			var s: VegetationSpecies = _by_form(form)
			if s == null:
				continue
			var cx: float = float(var_x[form])
			var d: float = s.height * 1.15
			if v.begins_with("one_"):
				cam.position = Vector3(cx, s.height * 0.4, d)
				cam.look_at(Vector3(cx, s.height * 0.5, 0.0))
			else:
				cam.position = Vector3(cx, s.height * 1.6, d * 0.5)
				cam.look_at(Vector3(cx, s.height * 0.55, 0.0))
		elif v.begins_with("stand_"):
			var form: String = v.substr(6)
			var s: VegetationSpecies = _by_form(form)
			if s == null:
				continue
			var c: Vector3 = stand_at[form]
			var d: float = maxf(s.height * 1.6, 12.0)
			cam.position = c + Vector3(d * 0.7, s.height * 0.45 + 1.5, d * 0.9)
			cam.look_at(c + Vector3(0.0, s.height * 0.4, 0.0))
		else:
			continue
		for i: int in 30:
			await process_frame
		var img: Image = await BenchUtil.capture(self)
		BenchUtil.save_image(img, out_dir.path_join("specimen_%s.jpg" % tag), width)
		print("saved ", tag)
	quit()


func _by_form(form: String) -> VegetationSpecies:
	for s: VegetationSpecies in lib:
		if _form_of(s) == form:
			return s
	return null
