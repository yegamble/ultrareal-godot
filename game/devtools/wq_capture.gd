extends SceneTree
## Dev tool (world quality): runs the real game scene on the core (windowed)
## and saves close-up JPG views of buildings: furnished rooms, a house front
## (eaves, windows, doors), the roof from above, props, a damaged wall, an
## open door, dusk / night streets with occupied houses (synthetic occupancy
## through BuildingSystem.set_occupancy), rain next to a house and inside,
## the horizon from high up, and an exposure series.
## Usage: Godot --path game -s res://devtools/wq_capture.gd -- <out_dir> [preset:seed] [comma-separated shot prefixes | all]

var out_dir: String = "user://wq_capture"
var game: GameWorldScene
var cam: Camera3D
var filters: PackedStringArray = ["all"]
var w: SimWorld


func _initialize() -> void:
	_saves_dir = BenchUtil.isolate_saves()   # never the player's saves
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	var spec: String = args[1] if args.size() > 1 else "suburb:7"
	if args.size() > 2:
		filters = args[2].split(",")
	DirAccess.make_dir_recursive_absolute(out_dir)
	BenchUtil.keep_window_drawable()
	var cfg := WorldConfig.from_preset(spec.get_slice(":", 0), spec.get_slice(":", 1))
	cfg.data["persistence"] = 0
	GameSession.pending_config = cfg
	GameSession.pending_name = "wq"
	GameSession.pending_save = ""
	game = (load("res://scenes/game_world.tscn") as PackedScene).instantiate()
	root.add_child(game)
	_run.call_deferred()


func _want(n: String) -> bool:
	for f: String in filters:
		if f == "all" or n.begins_with(f):
			return true
	return false


func _run() -> void:
	await game.world_ready
	w = game.world
	cam = Camera3D.new()
	cam.far = 6000.0
	cam.fov = 70.0
	game.add_child(cam)
	cam.make_current()
	game.player.set_physics_process(false)
	game.ui.hud.visible = false
	w.viewer = cam
	var sp: Vector3 = w.world_to_local(w.spawn_world[0], w.spawn_world[1], w.spawn_world[2])
	var b: SimBuilding = w.buildings.nearest_building(sp)
	await _env({"set_time_of_day_h": 10.5, "weather": "clear"})
	# Let the detail ring stream in around the house.
	cam.global_position = _bw(b, Vector3(0, 2, 12))
	await _settle()
	var front: Vector3 = b.basis() * Vector3(0, 0, 1)
	var right: Vector3 = b.basis() * Vector3(1, 0, 0)
	var bo: Vector3 = _bw(b, Vector3.ZERO)
	var ext: Vector3 = _extent(b)
	print("house id=%d style=%d floors=%d ext=%s" % [b.id, b.style, b.floors, ext])
	await _shot("house_front", bo + front * (ext.z * 0.5 + 7.0) + right * 3.0 + Vector3(0, 1.7, 0), bo + Vector3(0, 2.6, 0))
	await _shot("house_eaves", bo + front * (ext.z * 0.5 + 3.5) + right * (ext.x * 0.5 + 1.5) + Vector3(0, 1.6, 0), bo + right * (ext.x * 0.3) + Vector3(0, 3.2, 0) + front * (ext.z * 0.5))
	await _shot("house_window", _window_eye(b, 1.8), _window_target(b))
	await _shot("roof_above", bo + front * 9.0 + right * 7.0 + Vector3(0, 14.0, 0), bo + Vector3(0, 3.0, 0))
	for room: Array in [["room_living", SimBuilding.KIND_SOFA, -1], ["room_bed", SimBuilding.KIND_BED, -1], ["room_kitchen", SimBuilding.KIND_FIXTURE, 15], ["room_bath", SimBuilding.KIND_FIXTURE, 12]]:
		if _want(str(room[0])):
			var v: Array = _room_view(b, int(room[1]), int(room[2]))
			if not v.is_empty():
				await _shot(str(room[0]), v[0], v[1])
	if _want("door_open"):
		var d: int = _front_door(b)
		if d >= 0:
			var hit: Dictionary = w.buildings.hit_for(b.id, d)
			if not hit.is_empty():
				w.buildings.toggle_door(hit)
			var dp: Vector3 = _bw(b, b.pos(d))
			await _shot("door_open", dp + front * 3.2 + right * 1.2 + Vector3(0, 0.6, 0), dp)
			if not hit.is_empty():
				w.buildings.toggle_door(w.buildings.hit_for(b.id, d))
	if _want("road"):
		var rp: Vector3 = _marking_near(sp)
		if rp != Vector3.INF:
			await _shot("road_markings", rp + Vector3(6.0, 1.7, 6.0), rp)
			await _shot("road_kerb", sp + Vector3(0, 0.9, 0) + right * 1.5, sp + front * -10.0 + right * 6.0)
	if _want("props"):
		var pv: Array = _prop_view(sp)
		if not pv.is_empty():
			await _shot("props", pv[0], pv[1])
		for pk: String in ["wheelie_bin", "bicycle", "barbecue", "garden_chair"]:
			var kv: Array = _prop_view(sp, pk)
			if not kv.is_empty():
				await _shot("props_" + pk, kv[0], kv[1])
	if _want("collapse"):
		var nwall: int = 0
		for i: int in b.count():
			if b.kind(i) == SimBuilding.KIND_WALL and b.pos(i).y < 2.6 and not b.is_interior(i) and b.states[i] == 0:
				if w.buildings.destroy_component(b.id, i, front * -50.0):
					nwall += 1
		print("destroyed %d ground-floor wall pieces" % nwall)
		for k: int in 480:
			await process_frame
		await _shot("collapse", bo + front * (ext.z * 0.5 + 9.0) + right * -5.0 + Vector3(0, 4.0, 0), bo + Vector3(0, 1.5, 0))
	if _want("damage"):
		var wi: int = _front_wall(b)
		if wi >= 0:
			var hit: Dictionary = w.buildings.hit_for(b.id, wi)
			var jc: float = w.buildings.critical_impulse(b, wi)
			w.buildings.strike(hit, front * -jc * 0.7)
			for k: int in 60:
				await process_frame
			var wp: Vector3 = _bw(b, b.pos(wi))
			await _shot("damage", wp + front * 3.5 + right * 0.8 + Vector3(0, 0.2, 0), wp)
	if _want("rain"):
		await _env({"weather": "rain", "set_time_of_day_h": 15.0})
		await _shot("rain_house", bo + front * (ext.z * 0.5 + 5.0) + right * (ext.x * 0.5 + 2.0) + Vector3(0, 1.7, 0), bo + Vector3(0, 2.0, 0))
		var iv: Array = _room_view(b, SimBuilding.KIND_SOFA, -1)
		if not iv.is_empty():
			await _shot("rain_inside", iv[0], iv[0] + (iv[0] - iv[1]).normalized() * -3.0 + Vector3(0, 0.3, 0))
		await _env({"weather": "clear"})
	if _want("dusk") or _want("night"):
		if OS.get_environment("WQ_NO_ROOM_LIGHTS") == "1":   # A/B: lit windows without the room lights
			w.buildings.room_light_pool = 0
		_occupy_all()
		await _env({"weather": "clear", "set_time_of_day_h": 20.4})
		await _shot("dusk_street", sp + Vector3(0, 1.7, 0), bo + Vector3(0, 2.0, 0))
		await _shot("dusk_house", bo + front * (ext.z * 0.5 + 9.0) + right * 4.0 + Vector3(0, 1.7, 0), bo + Vector3(0, 2.4, 0))
		await _env({"set_time_of_day_h": 23.0})
		await _shot("night_street", sp + Vector3(5, 6, 12), sp + Vector3(0, 0, -20))
		# Lit window and the lawn in front of it, close (light spill check).
		await _shot("night_lawn_window", bo + front * (ext.z * 0.5 + 6.0) + right * 2.0 + Vector3(0, 1.6, 0), bo + front * (ext.z * 0.5 + 1.0) + Vector3(0, 0.6, 0))
		await _shot("night_lawn_side", bo + right * (ext.x * 0.5 + 6.0) + Vector3(0, 1.6, 0), bo + right * (ext.x * 0.5 + 0.5) + Vector3(0, 0.4, 0))
	if _want("moon"):
		# Moonless vs full-moon midnight, looking away from the street lights
		# over the back gardens (readability without artificial light).
		_occupy_all()
		for e: Array in [["moon_full", _day_with_phase(0.5)], ["moon_new", _day_with_phase(0.0)]]:
			await _env({"weather": "clear", "set_day_of_year": e[1], "set_time_of_day_h": 0.5})
			await _shot(str(e[0]) + "_garden", bo - front * (ext.z * 0.5 + 4.0) + Vector3(0, 1.7, 0), bo - front * (ext.z * 0.5 + 30.0) + Vector3(0, 0.5, 0))
			await _shot(str(e[0]) + "_street", sp + Vector3(0, 1.7, 0), bo + Vector3(0, 2.0, 0))
		await _env({"set_day_of_year": 172.0})
	if _want("clouds"):
		# partial cover (no core preset gives it): forced on the sky material and globals before each draw
		await _env({"weather": "clear", "set_time_of_day_h": 11.0})
		var force := func() -> void:
			w.env.sky_material.set_shader_parameter("ur_cloud_cover", 0.65)
			RenderingServer.global_shader_parameter_set(&"ur_cloud_cover", 0.65)
		RenderingServer.frame_pre_draw.connect(force)
		await _shot("clouds_aerial", sp + Vector3(-60, 70, 80), sp + Vector3(40, 0, -40))
		await _shot("clouds_street", sp + Vector3(0, 1.7, 0), sp + Vector3(30, 8, -40))
		RenderingServer.frame_pre_draw.disconnect(force)
	if _want("cover"):
		# Cloud cover series at one time of day (verification-2 finding 3):
		# clear / half / full cover through the core's per-quantity override,
		# everything else held, so only the cloud changes the light.
		await _env({"weather": "clear", "set_day_of_year": 172.0, "set_time_of_day_h": 11.0})
		for c: float in [0.0, 0.5, 1.0]:
			await _env({"weather": {"cloud_cover": c, "rain": 0.0, "snow": 0.0, "fog": 0.0, "humidity": 0.6}, "set_time_of_day_h": 11.0})
			await _shot("cover_%03d" % int(c * 100.0), sp + Vector3(0, 2.2, 0), sp + Vector3(6, 0, -14))
		await _env({"weather": "auto"})
	if _want("season"):
		for e: Array in [["season_spring", 120.0, "clear"], ["season_autumn", 288.0, "clear"], ["season_winter", 20.0, "snow"]]:
			await _env({"weather": e[2], "set_day_of_year": e[1], "set_time_of_day_h": 12.0})
			if e[2] == "snow":
				for k: int in 600:
					await process_frame   # let some snow settle
			await _shot(str(e[0]), sp + Vector3(0, 1.7, 0), bo + Vector3(0, 4.0, 0))
		await _env({"weather": "clear", "set_day_of_year": 172.0})
	if _want("horizon"):
		await _env({"weather": "clear", "set_time_of_day_h": 10.5})
		await _shot("horizon_high", sp + Vector3(0, 320, 0), sp + Vector3(800, 250, 600))
	if _want("exp"):
		# exposure series: noon clear, overcast, sunset, full moon, new moon
		for e: Array in [["exp_noon", 12.5, "clear", 172.0], ["exp_overcast", 12.5, "overcast", 172.0], ["exp_sunset", 19.6, "clear", 172.0], ["exp_fullmoon", 0.5, "clear", _day_with_phase(0.5)], ["exp_newmoon", 0.5, "clear", _day_with_phase(0.0)]]:
			await _env({"weather": e[2], "set_day_of_year": e[3], "set_time_of_day_h": e[1]})
			await _shot(str(e[0]), sp + Vector3(0, 1.7, 0), bo + Vector3(0, 2.0, 0))
	print("done")
	await game._shutdown()
	quit()


## World-local (Godot) position of a building-local point.
func _bw(b: SimBuilding, p: Vector3) -> Vector3:
	return b.to_relative(p, w.origin.x, w.origin.y, w.origin.z)


func _extent(b: SimBuilding) -> Vector3:
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_WALL and not b.is_interior(i):
			var p: Vector3 = b.pos(i)
			lo = lo.min(p)
			hi = hi.max(p)
	return hi - lo


func _front_door(b: SimBuilding) -> int:
	var best: int = -1
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_DOOR and not b.is_interior(i) and b.material(i) != MaterialLibrary.Mat.METAL_SHEET:
			if best < 0 or b.pos(i).z > b.pos(best).z:
				best = i
	return best


func _front_wall(b: SimBuilding) -> int:
	var best: int = -1
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_WALL and not b.is_interior(i) and b.pos(i).y < 2.0 and b.size(i).x > 1.2:
			if best < 0 or b.pos(i).z > b.pos(best).z + 0.01:
				best = i
	return best


func _front_window(b: SimBuilding) -> int:
	var best: int = -1
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_WINDOW_FRAME and not b.is_interior(i) and b.pos(i).y < 2.8:
			if best < 0 or b.pos(i).z > b.pos(best).z + 0.01:
				best = i
	return best


func _window_target(b: SimBuilding) -> Vector3:
	var i: int = _front_window(b)
	return _bw(b, b.pos(i)) if i >= 0 else _bw(b, Vector3(0, 1.5, 0))


func _window_eye(b: SimBuilding, d: float) -> Vector3:
	var i: int = _front_window(b)
	if i < 0:
		return _bw(b, Vector3(0, 1.7, 8))
	var p: Vector3 = b.pos(i)
	return _bw(b, p + Vector3(0.9, 0.1, d))


## [eye, target] inside the room holding a component of [param kind]
## (and material, when >= 0): from the far side of the room toward it.
func _room_view(b: SimBuilding, kind: int, mat: int) -> Array:
	for i: int in b.count():
		if b.kind(i) != kind or (mat >= 0 and b.material(i) != mat) or b.pos(i).y > 2.5:
			continue
		var p: Vector3 = b.pos(i)
		var fwd: Vector3 = Basis(Vector3.UP, b.cyaw(i)) * Vector3(0, 0, 1)
		var eye: Vector3 = p + fwd * 2.4
		eye.y = 0.15 + 1.55
		return [_bw(b, eye), _bw(b, Vector3(p.x, 0.15 + 0.5, p.z))]
	return []


## A vertex of a vertex-coloured MESH section (road marking) near [param near], or INF.
func _marking_near(near: Vector3) -> Vector3:
	var best := Vector3.INF
	for k: Vector2i in w.roads._chunks:
		var c: RoadMeshes.MChunk = w.roads._chunks[k]
		var corner: Vector3 = Vector3(k.x * 64.0, 0.0, k.y * 64.0) - w.origin
		for s: int in RenderingServer.mesh_get_surface_count(c.mesh):
			var arr: Array = RenderingServer.mesh_surface_get_arrays(c.mesh, s)
			if arr[Mesh.ARRAY_COLOR] == null or (arr[Mesh.ARRAY_COLOR] as PackedColorArray).is_empty():
				continue
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			for i: int in range(0, v.size(), 7):
				var p: Vector3 = v[i] + corner
				if best == Vector3.INF or p.distance_to(near) < best.distance_to(near):
					best = p
	return best


func _prop_view(near: Vector3, kind_name: String = "") -> Array:
	var best: SimBody = null
	for id: int in w.props.ids():
		var pb: SimBody = w.props.get_prop(id)
		if kind_name != "" and str(w.props._kind(pb.prop_kind).get("name", "")) != kind_name:
			continue
		if best == null or pb.global_position.distance_to(near) < best.global_position.distance_to(near):
			best = pb
	if best == null:
		return []
	var p: Vector3 = best.global_position
	var r: float = maxf(best.size.length(), 1.0)
	return [p + Vector3(1.3, 0.8, 1.3) * r, p]


## Synthetic occupancy: every house gets one or two awake people on the
## ground floor (living room / kitchen) and one asleep upstairs.
func _occupy_all() -> void:
	if not w.buildings.has_method("set_occupancy"):
		return
	for b: SimBuilding in w.buildings.buildings():
		var occ: Array = []
		var r: int = absi(b.id) % 5
		if r == 0:
			occ = []
		elif r == 1:
			occ = [{"storey": 0, "room": 1, "awake": true}]
		elif r == 2:
			occ = [{"storey": 0, "room": 2, "awake": true}, {"storey": 0, "room": 1, "awake": true}, {"storey": 1, "room": 4, "awake": false}]
		elif r == 3:
			occ = [{"storey": 1, "room": 5, "awake": false}, {"storey": 1, "room": 4, "awake": false}]
		else:
			occ = [{"storey": 0, "room": 1, "awake": true}, {"storey": 1, "room": 4, "awake": true}]
		w.buildings.call("set_occupancy", b.id, occ)


func _settle() -> void:
	var t0: int = Time.get_ticks_msec()
	var frames: int = 0
	while frames < 60 or ((w.terrain.pending_count() > 0 or w.buildings.pending_count() > 0 or w._queue.size() > 0) and Time.get_ticks_msec() - t0 < 40000):
		await process_frame
		frames += 1


func _env(ctl: Dictionary) -> void:
	game.env_controller.env_control(ctl)
	game.env_controller.env_control({"time_scale": 120.0})
	for i: int in 90:
		await process_frame
	game.env_controller.env_control({"time_scale": 1.0})
	if ctl.has("set_time_of_day_h"):
		game.env_controller.env_control({"set_time_of_day_h": ctl["set_time_of_day_h"]})
	for i: int in 30:
		await process_frame


func _shot(n: String, pos: Vector3, at: Vector3) -> void:
	if not _want(n):
		return
	cam.global_position = pos
	cam.look_at(at)
	var t0: int = Time.get_ticks_msec()
	await _settle()
	for i: int in 60:
		await process_frame
	var img: Image = await BenchUtil.capture(self)
	var luma: String = _luma(img)
	BenchUtil.save_image(img, out_dir.path_join("%s.jpg" % n), 1280)
	print("saved %s (%d ms) fps=%d  luma %s  %s" % [n, Time.get_ticks_msec() - t0, Engine.get_frames_per_second(), luma, w.summary()])


## A day of year (60-180) whose moon phase at 00:30 is closest to [param phase]
## (0 new, 0.5 full). The old fixed days 104 / 89 were a waning crescent and a
## waxing gibbous, which is why "full" and "new" moon captures looked alike.
static func _day_with_phase(phase: float) -> float:
	var best: float = 60.0
	var best_e: float = INF
	for d: int in range(60, 181):
		var p: float = Astro.moon_phase(float(d), 0.5)
		var e: float = minf(absf(p - phase), 1.0 - absf(p - phase))
		if e < best_e:
			best_e = e
			best = float(d)
	return best


## Mean / 10th / 90th percentile luma (0-255) of a capture (night readability).
static func _luma(img: Image) -> String:
	if img == null:
		return "-"
	var s: Image = img.duplicate()
	s.resize(160, 90, Image.INTERPOLATE_BILINEAR)
	var v := PackedFloat32Array()
	for y: int in s.get_height():
		for x: int in s.get_width():
			var c: Color = s.get_pixel(x, y)
			v.append((0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b) * 255.0)
	v.sort()
	var sum: float = 0.0
	for f: float in v:
		sum += f
	return "mean %.1f p10 %.1f p90 %.1f" % [sum / v.size(), v[int(v.size() * 0.1)], v[int(v.size() * 0.9)]]


## Temporary save root of this run (BenchUtil.isolate_saves), removed at exit.
var _saves_dir: String = ""


func _finalize() -> void:
	BenchUtil.cleanup_saves(_saves_dir)
