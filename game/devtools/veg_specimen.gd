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
##   lodcmp / lodcmp_hi  LOD1 and the impostor of every species, the same
##             place and camera (eye level / 35 degrees up, 180 m): prints the
##             mean colour and pixel coverage of each (LODCMP lines), saves both
##   lodcheck  both comparisons, exits nonzero on missing frames or a crown
##             outside the 0.85–1.20 luma or 0.85 minimum coverage targets
##   atlas     the impostor atlas (as baked, and its mip 3 as the alpha test sees it)
##   <view>@winter / @summer  switches the season before that view
##   <view>@high / @full  LOD0 crown density of the High preset (veg_crown 0.5) / all cards
##   <view>@fill<v>  the crown sky fill (ur_foliage_fill) for that view (default SPECIMEN_FILL;
##             lodcmp always runs with the game's default, as the far trees are seen in game)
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
var cmp_lod1: Array[Node3D] = []   # lodcmp: LOD1 of every species (x + 4000)
var cmp_imp: Array[Node3D] = []    # lodcmp: the impostor at the same place
var cmp_slot: Array = []           # [name, x, half width, height, crown-shaded]
## Crown sky fill here (global ur_foliage_fill): this scene's plain
## ProceduralSky gives far less sky ambient than the game's sky, so the shaded
## side of a lone crown needs more fill than in game (project default) to read
## as it does there.
const SPECIMEN_FILL: float = 0.2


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
	RenderingServer.global_shader_parameter_set("ur_foliage_fill", SPECIMEN_FILL)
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


func _mesh(mesh: Mesh, pos: Vector3, yaw: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation.y = yaw
	root.add_child(mi)
	return mi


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
	we.name = "WorldEnvironment"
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
		# lodcmp: LOD1 and the impostor at one place (shown one at a time).
		var l1: MeshInstance3D = _mesh(s.lods[1], Vector3(x + 4000.0, 0.0, 0.0))
		l1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		l1.visible = false
		cmp_lod1.append(l1)
		var im: MultiMeshInstance3D = _impostor(s, Vector3(x + 4000.0, 0.0, 0.0))
		im.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		im.visible = false
		cmp_imp.append(im)
		cmp_slot.append([s.name, x + 4000.0, s.crown_radius, s.height, s.impostor_crown])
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
	# lodcmp backdrop: a dark forest-green wall behind the row (in a forest
	# the background of a crown is other crowns, not the sky; temporal AA
	# mixes thin twigs with what is behind them).
	var wall := MeshInstance3D.new()
	var wm := QuadMesh.new()
	wm.size = Vector2(400, 120)
	wall.mesh = wm
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color(0.09, 0.12, 0.05)
	wmat.roughness = 1.0
	wall.material_override = wmat
	wall.position = Vector3(4000.0 + x * 0.5, 30.0, -40.0)
	root.add_child.call_deferred(wall)
	cam = Camera3D.new()
	cam.fov = 50.0
	cam.far = 3000.0
	root.add_child(cam)
	cam.make_current()


## The impostor of variant 0 as the game draws it (a one-instance MultiMesh:
## unit quads scaled to the species, its atlas cell in custom.w).
func _impostor(s: VegetationSpecies, pos: Vector3) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = s.impostor
	mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D(Basis.IDENTITY.scaled(Vector3(s.impostor_size.x, s.impostor_size.y, s.impostor_size.x)), Vector3(0.0, s.impostor_cy, 0.0)))
	mm.set_instance_custom_data(0, Color(0.3, 0.5, 1.0, s.impostor_custom_w(0)))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.position = pos
	root.add_child(mmi)
	return mmi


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
		var mods: PackedStringArray = vv.split("@").slice(1)
		if mods.has("winter"):
			RenderingServer.global_shader_parameter_set("ur_leaf", 0.0)
			RenderingServer.global_shader_parameter_set("ur_autumn", 0.0)
		elif mods.has("summer"):
			RenderingServer.global_shader_parameter_set("ur_leaf", 1.0)
		# "@high" / "@full": the LOD0 crown density of the High preset
		# (Settings veg_crown 0.5) or every card (Ultra).
		if mods.has("high") or mods.has("full"):
			for s: VegetationSpecies in lib:
				if s.leaf_material != null and s.kind != VegetationMeshGen.KIND_GRASS:
					s.leaf_material.set_shader_parameter("crown_keep", 0.5 if mods.has("high") else 1.0)
		var fill: float = SPECIMEN_FILL
		for m: String in mods:
			if m.begins_with("fill"):
				fill = float(m.substr(4))
		if v.begins_with("lodcmp") or v == "lodcheck":
			fill = float(ProjectSettings.get_setting("shader_globals/ur_foliage_fill")["value"])
		RenderingServer.global_shader_parameter_set("ur_foliage_fill", fill)
		if v == "front":
			cam.position = Vector3(mid, 8, line_w * 0.66)
			cam.look_at(Vector3(mid, 12, 0))
		elif v == "top":
			cam.position = Vector3(mid, 95, 60)
			cam.look_at(Vector3(mid, 0, -5))
		elif v == "lod":
			cam.position = Vector3(mid + 2000.0, 16, 150)
			cam.look_at(Vector3(mid + 2000.0, 9, -25))
		elif v == "atlas":
			_save_atlas()
			continue
		elif v == "lodcheck":
			var side_ok: bool = await _lodcmp("lodcmp", mid + 4000.0, tag)
			var high_ok: bool = await _lodcmp("lodcmp_hi", mid + 4000.0, tag + "_hi")
			if not side_ok or not high_ok:
				push_error("Crown LOD comparison failed or was incomplete")
				quit(1)
				return
			print("LODCHECK PASS")
			continue
		elif v.begins_with("lodcmp"):
			await _lodcmp(v, mid + 4000.0, tag)
			continue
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


## LOD1 vs impostor at the same place and camera: per species, the mean
## colour (sRGB 0-255) and the pixel count of what each draws (pixels that
## differ from the empty scene).
func _lodcmp(v: String, cx: float, tag: String) -> bool:
	var d: float = 180.0
	var elev: float = deg_to_rad(35.0) if v.ends_with("_hi") else deg_to_rad(1.0)
	cam.position = Vector3(cx, 2.0 + sin(elev) * d, cos(elev) * d)
	cam.look_at(Vector3(cx, 9.0, 0.0))
	var shots: Array[Image] = []
	# _unshaded: albedo only; _nossao: without SSAO (a flat quad gets none).
	(root.get_node("WorldEnvironment") as WorldEnvironment).environment.ssao_enabled = not v.ends_with("_nossao")
	for k: int in 3:
		for n: Node3D in cmp_lod1:
			n.visible = k == 1
		for n: Node3D in cmp_imp:
			n.visible = k == 2
		for i: int in 40:
			await process_frame
		var img: Image
		if v.contains("_unshaded"):
			# Albedo: an unshaded SubViewport onto the same world (the root
			# window's debug draw does not apply).
			var sv := SubViewport.new()
			sv.size = Vector2i(1600, 900)
			sv.world_3d = root.get_world_3d()
			sv.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
			sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			var c2 := Camera3D.new()
			c2.fov = cam.fov
			c2.far = cam.far
			sv.add_child(c2)
			root.add_child(sv)
			c2.global_transform = cam.global_transform
			c2.make_current()
			for i: int in 4:
				await RenderingServer.frame_post_draw
			img = sv.get_texture().get_image()
			sv.queue_free()
		else:
			img = await BenchUtil.capture(self)
		if img == null:
			break
		img.convert(Image.FORMAT_RGB8)
		if img.get_size() != Vector2i(1600, 900):
			img.resize(1600, 900)
		shots.append(img)
	for n: Node3D in cmp_lod1:
		n.visible = false
	for n: Node3D in cmp_imp:
		n.visible = false
	(root.get_node("WorldEnvironment") as WorldEnvironment).environment.ssao_enabled = true
	if shots.size() != 3:
		return false
	var matched: int = 0
	var crowns: int = 0
	var w: int = shots[0].get_width()
	var h: int = shots[0].get_height()
	var e: PackedByteArray = shots[0].get_data()
	for sl: Array in cmp_slot:
		var x0: int = clampi(int(cam.unproject_position(Vector3(float(sl[1]) - float(sl[2]), float(sl[3]) * 0.5, 0.0)).x), 0, w - 1)
		var x1: int = clampi(int(cam.unproject_position(Vector3(float(sl[1]) + float(sl[2]), float(sl[3]) * 0.5, 0.0)).x), 0, w - 1)
		var res: Array = []
		for k: int in [1, 2]:
			var dd: PackedByteArray = shots[k].get_data()
			var sum := Vector3.ZERO
			var n: int = 0
			for y: int in h:
				for x: int in range(x0, x1 + 1):
					var o: int = (y * w + x) * 3
					if absi(dd[o] - e[o]) + absi(dd[o + 1] - e[o + 1]) + absi(dd[o + 2] - e[o + 2]) > 18:
						sum += Vector3(dd[o], dd[o + 1], dd[o + 2])
						n += 1
			res.append(sum / maxf(n, 1.0))
			res.append(n)
		var a: Vector3 = res[0]
		var b: Vector3 = res[2]
		var luma: float = (b.x * 0.3 + b.y * 0.6 + b.z * 0.1) / maxf(a.x * 0.3 + a.y * 0.6 + a.z * 0.1, 1.0)
		var cover: float = float(res[3]) / maxf(float(res[1]), 1.0)
		print("LODCMP %s %-12s lod1 %5.1f %5.1f %5.1f n %6d | imp %5.1f %5.1f %5.1f n %6d | luma x%.2f cover x%.2f" % [v, sl[0], a.x, a.y, a.z, res[1], b.x, b.y, b.z, res[3], luma, cover])
		if sl[4]:
			crowns += 1
			if res[1] > 0 and luma >= 0.85 and luma <= 1.2 and cover >= 0.85:
				matched += 1
	BenchUtil.save_image(shots[1], out_dir.path_join("specimen_%s_lod1.jpg" % tag), width)
	BenchUtil.save_image(shots[2], out_dir.path_join("specimen_%s_imp.jpg" % tag), width)
	return crowns > 0 and matched == crowns


## The impostor atlas as baked (PNG) and its mip 3 as the alpha test sees it
## (texels under the impostor's alpha cut in magenta).
func _save_atlas() -> void:
	var img: Image = VegetationSpecies.impostor_atlas_image()
	if img == null:
		return
	img.save_png(out_dir.path_join("atlas.png"))
	VegetationSpecies.impostor_normal_image().save_png(out_dir.path_join("atlas_normal.png"))
	var m: Image = VegetationSpecies.impostor_atlas_mip(3)
	var cut: float = float(VegetationSpecies.impostor_shared_material().get_shader_parameter("alpha_cut"))
	for y: int in m.get_height():
		for x: int in m.get_width():
			var c: Color = m.get_pixel(x, y)
			m.set_pixel(x, y, Color(c.r, c.g, c.b, 1.0) if c.a >= cut else Color(1.0, 0.0, 1.0, 1.0))
	m.save_png(out_dir.path_join("atlas_mip3.png"))
	print("saved atlas")


func _by_form(form: String) -> VegetationSpecies:
	for s: VegetationSpecies in lib:
		if _form_of(s) == form:
			return s
	return null
