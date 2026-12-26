extends SceneTree
## Dev tool (ground look): runs the real game scene on the core (windowed,
## High preset unless told otherwise) and saves JPG views of the ground, the
## meadow and the light under trees from cameras that depend only on the world
## seed, the terrain and the core's plant list, so the same command on two
## builds gives identical cameras (before / after comparisons).
##
## Shots: world "forest": forest_floor (eye level in the densest stand,
## looking along the ground), horizon (35 m up, looking over the land towards
## a world corner). World "suburb": lawn (eye level on a front lawn), aerial
## (70 m up over the settlement), meadow (eye level on the most open natural
## ground, looking towards trees), forest_edge (from that ground towards the
## trees), snow (the meadow view in January snow), dry (the meadow view at
## dormant-season grass, only when asked for), veg_aerial and
## veg_broadleaf_close (devtools/veg_capture.gd's aerial and broadleaf_close
## cameras, VegShots; only when asked for). Explicit street or parked
## views frame the nearest vehicle from the sidewalk, including on Laptop.
## street_overcast and street_dusk repeat that camera in different light.
## World "highland_crossing": map, suburb, town, forest, woodland, city,
## avenue, foothills, pass, desert and dunes. Extra views along the road:
## town_entry, gardens, skyline, crosswalk, climb, ridge, basin and sandstone.
## Additional transitions: greenbelt, frontage, outskirts and rain_shadow.
## One session, no player input.
## Usage: Godot --path game -s res://devtools/ground_capture.gd -- <out_dir> [world:seed] [shots|all] [preset] [then=<world:seed>]
## (then=: after the shots, a second world in the same launch, see _second_world;
## looks=<fill/backlight/floor,..>: each shot again per look variant (crown sky
## fill ur_foliage_fill, the foliage materials' crown_backlight and
## crown_ao_floor), saved as <shot>_look<i>.jpg: look tuning in one launch).
## With --headless no image is taken; each shot prints the ground-cover
## instance counts per density band at its camera instead.

var out_dir: String = "user://ground_capture"
var game: GameWorldScene
var cam: Camera3D
var filters: PackedStringArray = ["all"]
var w: SimWorld
var world_spec: String = "forest:7"
var then_spec: String = ""   # second world (arg then=<world:seed>)
var looks: PackedStringArray = []   # arg looks=<fill/backlight/floor,..>: extra shots per look variant
var _saves_dir: String = ""
var _failed: bool = false

const GRID: float = 8.0
var _grid: Dictionary = {}   # Vector2i -> Array of tree positions


func _initialize() -> void:
	_saves_dir = BenchUtil.isolate_saves()
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	if args.size() > 1:
		world_spec = args[1]
	if args.size() > 2:
		filters = args[2].split(",")
	var preset: int = 2
	if args.size() > 3:
		preset = root.get_node("Settings").PRESET_NAMES.find(args[3].capitalize())
	for a: String in args:
		if a.begins_with("then="):
			then_spec = a.substr(5)
		if a.begins_with("looks="):
			looks = a.substr(6).split(",", false)
	DirAccess.make_dir_recursive_absolute(out_dir)
	BenchUtil.keep_window_drawable()
	var settings: Node = root.get_node("Settings")
	settings.save_path = "user://ground_capture_settings.cfg"
	settings.apply_preset(preset, false)
	settings.values["vsync"] = false
	settings.values["show_diagnostics"] = false
	settings.apply()
	var cfg := WorldConfig.from_preset(world_spec.get_slice(":", 0), world_spec.get_slice(":", 1))
	cfg.data["persistence"] = 0
	GameSession.pending_config = cfg
	GameSession.pending_name = "ground"
	GameSession.pending_save = ""
	game = (load("res://scenes/game_world.tscn") as PackedScene).instantiate()
	root.add_child(game)
	_run.call_deferred()


func _want(n: String) -> bool:
	for f: String in filters:
		if f == n or (f == "all" and n != "dry" and not n.begins_with("veg_")):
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
	await _env({"weather": "clear", "set_day_of_year": 172.0, "set_time_of_day_h": 10.5})
	cam.global_position = sp + Vector3(0, 2, 0)
	await _settle()
	var trees: Array = _trees()
	_build_grid(trees)
	print("trees loaded: %d" % trees.size())
	if OS.get_environment("GROUND_DEBUG") != "":
		print("canopy rasters %d on=%s tex=%s" % [w.canopy._rasters.size(), RenderingServer.global_shader_parameter_get(&"ur_canopy_on"), RenderingServer.global_shader_parameter_get(&"ur_canopy")])
		w.canopy._image.save_png(out_dir.path_join("canopy.png"))
	if world_spec.begins_with("highland_crossing:"):
		await _crossing_shots()
	elif world_spec.begins_with("forest"):
		await _forest_shots(sp, trees)
	else:
		await _suburb_shots(sp)
		await _open_shots(sp, trees)
		# devtools/veg_capture.gd's suburb tree views, same cameras (VegShots),
		# so one launch takes the meadow and those.
		if _want("veg_aerial") or _want("veg_broadleaf_close"):
			var vt: Array = VegShots.trees(w)
			var ac: Array = VegShots.aerial_camera(w, sp)
			await _shot("veg_aerial", ac[1], ac[2])
			var b: Array = VegShots.isolated(vt, VegShots.grid(vt), sp, ["oak", "beech", "alder"])
			if not b.is_empty():
				var tc: Array = VegShots.tree_camera(w, b, 0.95, 0.45)
				await _shot("veg_broadleaf_close", tc[0], tc[1])
	if then_spec != "":
		await _second_world()
	print("done")
	await game._shutdown()
	quit(1 if _failed else 0)


func _crossing_shots() -> void:
	var start: int = Time.get_ticks_msec()
	# Allow the late-reply path one additional cold start budget. Stop on
	# disconnect, and never retry the core request from the camera tool.
	var budget: int = SimMapFeed.overview_timeout_ms(w.config) * 2
	while game.client.is_ready() and game.map_feed.overview_image == null and Time.get_ticks_msec() - start < budget:
		await process_frame
	if w._crossing_landscape == null:
		print("FAILED: missing crossing overview")
		_failed = true
		return
	var road: PackedVector2Array = SimMapFeed.crossing_route(w.config, game.map_feed.overview)
	if road.size() <= 15 or w._crossing_ground.get_shader_parameter("road_profile") == null:
		print("FAILED: missing crossing road profile")
		_failed = true
		return
	if _want("map"):
		game.ui.map_view.visible = true
		await _shot("map", cam.global_position, cam.global_position + Vector3.RIGHT)
		var labels: Dictionary = game.ui.map_view.crossing_label_rects()
		print("map: ", labels.keys())
		if labels.size() != 7:
			_failed = true
		game.ui.map_view.visible = false
	# World x/z, camera height above ground, view direction. Large jumps
	# stream new chunks and may move the floating origin on the next frame.
	await _crossing_view("forest", -2610, 105, 53, Vector3(-0.54, -0.34, -1))
	var dir: Vector2 = (road[10] - road[15]).normalized()
	await _crossing_view("woodland", road[15].x, road[15].y, 1.7, Vector3(dir.x, 0.08, dir.y))
	await _roadside("town_entry", road, -1720, -1.9, 0.13)
	await _crossing_view("town", -1658, -72, 43, Vector3(1, -0.5, 0.67))
	await _crossing_view("greenbelt", -915, 42, 47, Vector3(1, -0.25, -0.21))
	await _crossing_view("suburb", -700, 45, 26, Vector3(1, -0.32, -0.5))
	await _roadside("gardens", road, -693, 5.8, 0.29)
	await _roadside("frontage", road, -682, 5.8, 1.1)
	await _roadside("skyline", road, -65, -3.9, 0.1)
	await _crossing_view("city", 123, -80, 37, Vector3(1, -0.31, 0.62))
	await _crossing_view("avenue", 172, 3.9, 1.7, Vector3(1, 0.07, -0.08))
	await _crossing_view("crosswalk", 233, -3.9, 1.7, Vector3(1, -0.06, 0.26))
	await _crossing_view("outskirts", 374, 42, 52, Vector3(1, -0.28, -0.28))
	await _roadside("climb", road, 595, -2.0, -0.17)
	await _crossing_view("foothills", 1090, 0, 43, Vector3(1, 0.1, -0.45))
	await _roadside("ridge", road, 1580, 2.2, -0.67)
	await _crossing_view("pass", 1560, 14, 95, Vector3(0.83, 0.37, -1))
	await _roadside("rain_shadow", road, 1770, 6.2, 0.37)
	await _roadside("basin", road, 2560, 2.1, -0.18)
	await _crossing_view("sandstone", 3250, -414, 1.65, Vector3(1, -0.24, -0.3))
	await _crossing_view("desert", 3250, -414, 16, Vector3(1, -0.18, -0.3))
	await _crossing_view("dunes", 3570, -280, 10, Vector3(-1, -0.08, 0.18))


## Eye level with a lateral offset from this seed's collector tangent.
func _roadside(label: String, road: PackedVector2Array, x: float, side: float, yaw: float) -> void:
	if not _want(label):
		return
	for i: int in range(1, road.size()):
		var a: Vector2 = road[i - 1]
		var b: Vector2 = road[i]
		if x >= a.x and x < b.x:
			var t: Vector2 = a.direction_to(b)
			var pos: Vector2 = a.lerp(b, inverse_lerp(a.x, b.x, x)) + Vector2(-t.y, t.x) * side
			var look: Vector2 = t.rotated(yaw)
			await _crossing_view(label, pos.x, pos.y, 1.7, Vector3(look.x, 0.045, look.y))
			return
	print("FAILED %s: no road at %s" % [label, x])
	_failed = true


func _crossing_view(label: String, x: float, z: float, height: float, direction: Vector3) -> void:
	if not _want(label):
		return
	var start: int = Time.get_ticks_msec()
	cam.global_position = w.world_to_local(x, w.spawn_world[1] + height, z)
	cam.look_at(cam.global_position + direction)
	var ground: float = NAN
	var ready: bool = false
	while Time.get_ticks_msec() - start < 90000:
		await process_frame
		ground = _ground(cam.global_position)
		if is_finite(ground):
			cam.global_position.y = ground + height
			if Time.get_ticks_msec() - start > 2 * w.stats_interval_ms and BenchUtil.ABView.stream_idle(w.core_stats, game.client.stat_inbox):
				ready = true
				break
	if not ready:
		print("FAILED %s: stream timeout, ground=%s loaded=%s tracked=%s" % [label, ground, w.core_stats.get("chunks_loaded"), w.core_stats.get("chunks_tracked")])
		_failed = true
		return
	print("crossing %s: world (%s, %s, %s), rebases %d" % [label, x, ground, z, w.stat_rebases])
	await _shot(label, cam.global_position, cam.global_position + direction)
	if label in ["town", "gardens", "avenue"]:
		print("garden raster %s: %d bytes, shelter + gardens %.1f ms" % [label, w.shelter.stat_garden_bytes, w.shelter.stat_last_ms])


## A second world in the same launch (arg "then=<world:seed>"): the old game
## is shut down and freed, the new one loaded with the same settings; takes
## devtools/veg_capture.gd's forest views there (veg_forest_interior,
## veg_lod_transition: VegShots cameras, same light).
func _second_world() -> void:
	await game._shutdown()
	game.queue_free()
	for i: int in 10:
		await process_frame
	world_spec = then_spec
	var cfg := WorldConfig.from_preset(world_spec.get_slice(":", 0), world_spec.get_slice(":", 1))
	cfg.data["persistence"] = 0
	GameSession.pending_config = cfg
	GameSession.pending_name = "ground2"
	GameSession.pending_save = ""
	game = (load("res://scenes/game_world.tscn") as PackedScene).instantiate()
	root.add_child(game)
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
	await _env({"weather": "clear", "set_day_of_year": 172.0, "set_time_of_day_h": 10.5})
	cam.global_position = sp + Vector3(0, 2, 0)
	await _settle()
	var vt: Array = VegShots.trees(w)
	for c: Array in VegShots.forest_cameras(w, sp, vt, VegShots.grid(vt)):
		await _shot("veg_" + str(c[0]), c[1], c[2])


func _forest_shots(sp: Vector3, trees: Array) -> void:
	# Forest floor: the tree within 150 m of spawn with the most trees within
	# ~24 m; eye height, looking along the densest direction, slightly down.
	var best: Vector3 = sp
	var best_n: int = -1
	for t: Vector3 in trees:
		if Vector2(t.x - sp.x, t.z - sp.z).length() > 150.0:
			continue
		var n: int = _trees_near(t, 3)
		if n > best_n:
			best_n = n
			best = t
	var d: Vector3 = _densest_dir(trees, best, 40.0)
	var eye: Vector3 = best - d * 1.5 + d.cross(Vector3.UP) * 1.2
	eye.y = _ground(eye) + 1.6
	var at: Vector3 = eye + d * 14.0
	at.y = lerpf(_ground(at) + 0.6, eye.y, 0.5)
	await _shot("forest_floor", eye, at)
	# Horizon: 35 m above spawn ground, looking level along the direction
	# with the most land before the world edge.
	var e3: Vector3 = sp
	e3.y = _ground(sp) + 35.0
	var h_dir := Vector3(1.0, 0.0, 1.0).normalized()   # towards a world corner: most land
	await _shot("horizon", e3, e3 + h_dir * 300.0 + Vector3(0, -18.0, 0))


func _open_shots(sp: Vector3, trees: Array) -> void:
	# Open natural ground: the most open grass sample within 500 m of spawn
	# (no tree trunk within 14 m) that sees the most trees 25-90 m away.
	var open: Array = _open_ground(sp, trees, 500.0)
	print("open ground: %s" % [open])
	if not open.is_empty():
		var p: Vector3 = open[0]
		var dir: Vector3 = open[1]
		var e: Vector3 = p
		e.y = _ground(p) + 1.6
		var a: Vector3 = p + dir * 40.0
		a.y = _ground(a) + 3.0
		await _shot("meadow", e, a)
		# Forest edge: 20 m before the nearest tree along that direction, at
		# eye height, looking at the trees' crowns.
		var hit: float = _first_tree_along(p, dir, 120.0)
		var e2: Vector3 = p + dir * maxf(hit - 22.0, 0.0)
		e2.y = _ground(e2) + 1.7
		var a2: Vector3 = p + dir * (hit + 10.0)
		a2.y = _ground(a2) + 7.0
		await _shot("forest_edge", e2, a2)
	if not open.is_empty() and (_want("snow") or _want("dry")):
		var p: Vector3 = open[0]
		var dir: Vector3 = open[1]
		var e: Vector3 = p
		e.y = _ground(p) + 1.6
		var a: Vector3 = p + dir * 40.0
		a.y = _ground(a) + 3.0
		if _want("dry"):
			await _env({"weather": "clear", "set_day_of_year": 330.0, "set_time_of_day_h": 11.0})
			await _shot("dry", e, a)
		if _want("snow"):
			# Snow lying 15 cm deep (EnvControl override), light snowfall.
			await _env({"weather": {"preset": "snow", "snow_depth_m": 0.15}, "set_day_of_year": 20.0, "set_time_of_day_h": 12.0})
			for k: int in 300:
				await process_frame
			await _shot("snow", e, a)


func _suburb_shots(sp: Vector3) -> void:
	var town := Vector3(sp.x, sp.y, sp.z)
	var st: Variant = w.info.get("settlement")
	if st is Dictionary and (st as Dictionary).get("center") is Array:
		var c: Array = (st as Dictionary)["center"]
		town = w.world_to_local(float(c[0]), w.spawn_world[1], float(c[1]))
	if filters.has("street") or filters.has("parked") or filters.has("street_overcast") or filters.has("street_dusk"):
		await _curb_views(sp)
	if _want("lawn"):
		var lawn: Array = _lawn_view(town, 220.0)
		if not lawn.is_empty():
			var e: Vector3 = lawn[0]
			e.y = _ground(e) + 1.6
			var a: Vector3 = (lawn[0] as Vector3) + (lawn[1] as Vector3) * 20.0
			a.y = _ground(a) + 0.8
			await _shot("lawn", e, a)
	if _want("aerial"):
		var eye: Vector3 = town + Vector3(-140.0, 0.0, -140.0)
		eye.y = _ground(eye) + 70.0
		var at: Vector3 = town
		at.y = _ground(town)
		await _shot("aerial", eye, at)


## Anchor both shots to one physical vehicle. Break distance ties by
## position so streaming order cannot change the camera.
func _curb_views(sp: Vector3) -> void:
	var best: float = INF
	var centre := Vector3.ZERO
	var forward := Vector3.BACK
	for key: Vector2i in w.furniture._chunks:
		var chunk: StreetFurniture.PChunk = w.furniture._chunks[key]
		var base := Vector3(key.x * 64.0, 0, key.y * 64.0) - w.origin
		for i: int in chunk.kinds.size():
			if not ParkedCar.is_car(chunk.kinds[i]):
				continue
			var p: Vector3 = base + chunk.pos[i]
			var d: float = sp.distance_squared_to(p)
			if d < best or (d == best and p < centre):
				best = d
				centre = p
				forward = Basis(Vector3.UP, chunk.yaw[i]).z
	if best == INF:
		print("No parked vehicles near spawn")
		return
	var curb: Vector3 = forward.cross(Vector3.UP)
	var original_fov: float = cam.fov
	cam.fov = 59.0
	var eye: Vector3 = centre + curb * 3.1 + forward * 6.0
	eye.y = _ground(eye) + 1.65
	var target: Vector3 = centre + curb * 1.5 - forward * 12.0 + Vector3.UP
	await _shot("street", eye, target)
	if filters.has("street_overcast"):
		await _env({"weather": "overcast", "set_time_of_day_h": 10.5})
		await _shot("street_overcast", eye, target)
	if filters.has("street_dusk"):
		await _env({"weather": "clear", "set_time_of_day_h": 19.75})
		await _shot("street_dusk", eye, target)
	if filters.has("street_overcast") or filters.has("street_dusk"):
		await _env({"weather": "clear", "set_time_of_day_h": 10.5})
	eye = centre + curb * 3.9 + forward * 4.1
	eye.y = _ground(eye) + 1.65
	await _shot("parked", eye, centre + Vector3.UP * 0.93)
	cam.fov = original_fov


## Tree positions (local) of every tree-sized instance, in a fixed order.
func _trees() -> Array:
	var out: Array = []
	var vs: VegetationSystem = w.vegetation
	for key: Vector2i in vs._chunks:
		var c: VegetationSystem.ChunkVeg = vs._chunks[key]
		var base: Vector3 = vs._chunk_origin(c)
		for i: int in c.species.size():
			if c.state[i] != 0 or not vs.species.has(c.species[i]):
				continue
			var s: VegetationSpecies = vs.species[c.species[i]]
			if s.height * c.scale[i] < 6.0:
				continue
			out.append(base + c.positions[i])
	out.sort_custom(func(a: Vector3, b: Vector3) -> bool:
		return a.x < b.x or (a.x == b.x and a.z < b.z))
	return out


func _build_grid(trees: Array) -> void:
	_grid.clear()
	for t: Vector3 in trees:
		var k := Vector2i(floori(t.x / GRID), floori(t.z / GRID))
		if not _grid.has(k):
			_grid[k] = []
		(_grid[k] as Array).append(t)


func _trees_near(p: Vector3, cells: int) -> int:
	var n: int = 0
	for gx: int in range(-cells, cells + 1):
		for gz: int in range(-cells, cells + 1):
			n += (_grid.get(Vector2i(floori(p.x / GRID) + gx, floori(p.z / GRID) + gz), []) as Array).size()
	return n


func _nearest_tree(p: Vector3, r: float) -> float:
	var best: float = r
	var c: int = ceili(r / GRID)
	for gx: int in range(-c, c + 1):
		for gz: int in range(-c, c + 1):
			for t: Vector3 in _grid.get(Vector2i(floori(p.x / GRID) + gx, floori(p.z / GRID) + gz), []):
				best = minf(best, Vector2(t.x - p.x, t.z - p.z).length())
	return best


func _densest_dir(trees: Array, p: Vector3, r: float) -> Vector3:
	var best := Vector3.FORWARD
	var best_n: int = -1
	for k: int in 16:
		var a: float = TAU * k / 16.0
		var d := Vector3(cos(a), 0.0, sin(a))
		var n: int = 0
		for t: Vector3 in trees:
			var v: Vector3 = t - p
			v.y = 0.0
			var l: float = v.length()
			if l > 3.0 and l < r and v.dot(d) > l * 0.866:
				n += 1
		if n > best_n:
			best_n = n
			best = d
	return best


## [point, direction] of the open natural grass sample (8 m grid within
## [param r] of [param c], no tree within 10 m, gentle slope) that sees the
## most trees 25-90 m away in a 40 degree wedge; [] when there is none.
func _open_ground(c: Vector3, trees: Array, r: float) -> Array:
	var best: Array = []
	var best_score: int = 0
	var steps: int = int(r / GRID)
	var stat := PackedInt32Array([0, 0, 0, 0, 0])
	for iz: int in range(-steps, steps + 1):
		for ix: int in range(-steps, steps + 1):
			var p := Vector3(c.x + ix * GRID, 0.0, c.z + iz * GRID)
			if Vector2(ix, iz).length() * GRID > r:
				continue
			var d: TerrainChunkData = _chunk(p)
			if d == null:
				continue
			stat[0] += 1
			var lp: Vector2 = _local(p, d)
			if (d.aux_at_local(lp.x, lp.y) & 3) != TerrainChunkData.AUX_NATURAL or d.splat_at_local(lp.x, lp.y).r < 0.45:
				continue
			p.y = _ground(p)
			if is_nan(p.y) or absf(_ground(p + Vector3(4, 0, 0)) - p.y) > 1.2 or absf(_ground(p + Vector3(0, 0, 4)) - p.y) > 1.2:
				continue
			stat[1] += 1
			if _nearest_tree(p, 10.0) < 10.0:
				continue
			stat[2] += 1
			for k: int in 16:
				var a: float = TAU * k / 16.0
				var dir := Vector3(cos(a), 0.0, sin(a))
				var n: int = 0
				for t: Vector3 in trees:
					var v: Vector3 = t - p
					v.y = 0.0
					var l: float = v.length()
					if l > 25.0 and l < 90.0 and v.dot(dir) > l * 0.94:
						n += 1
				# Prefer views across open ground: the first trunk at 30+ m.
				if n > best_score and _first_tree_along(p, dir, 90.0) > 30.0:
					best_score = n
					best = [p, dir]
	print("open ground search: loaded %d, grass+flat %d, no tree near %d" % [stat[0], stat[1], stat[2]])
	return best


## Distance to the first tree trunk within 3 m of the ray (else [param reach]).
func _first_tree_along(p: Vector3, d: Vector3, reach: float) -> float:
	var best: float = reach
	var side: Vector3 = d.cross(Vector3.UP)
	var steps: int = int(reach / GRID) + 1
	for s: int in steps + 1:
		var q: Vector3 = p + d * (s * GRID)
		for gx: int in range(-1, 2):
			for gz: int in range(-1, 2):
				for t: Vector3 in _grid.get(Vector2i(floori(q.x / GRID) + gx, floori(q.z / GRID) + gz), []):
					var v: Vector3 = t - p
					v.y = 0.0
					var along: float = v.dot(d)
					if along > 0.0 and along < best and absf(v.dot(side)) < 3.0:
						best = along
	return best


## [point, direction] on a front lawn near [param c]: the lawn sample
## nearest to [param c] with lawn for 8 m ahead in one of 16 directions and a
## street (road) 10-30 m ahead, so the view runs along the lawn to the street
## and the houses across it.
func _lawn_view(c: Vector3, r: float) -> Array:
	var cands: Array = []
	var steps: int = int(r / 4.0)
	for iz: int in range(-steps, steps + 1):
		for ix: int in range(-steps, steps + 1):
			cands.append(Vector2i(ix, iz))
	cands.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.length_squared() < b.length_squared() or (a.length_squared() == b.length_squared() and (a.x < b.x or (a.x == b.x and a.y < b.y))))
	for k2: Vector2i in cands:
		var p := Vector3(c.x + k2.x * 4.0, 0.0, c.z + k2.y * 4.0)
		if not _is_lawn(p):
			continue
		for k: int in 16:
			var a: float = TAU * k / 16.0
			var dir := Vector3(cos(a), 0.0, sin(a))
			var ok: bool = true
			for s: int in range(1, 9):
				if not _is_lawn(p + dir * float(s)):
					ok = false
					break
			if not ok:
				continue
			for s: int in range(10, 31, 2):
				if _aux(p + dir * float(s)) == TerrainChunkData.AUX_ROAD:
					return [p, dir]
	return []


func _aux(p: Vector3) -> int:
	var d: TerrainChunkData = _chunk(p)
	if d == null:
		return -1
	var lp: Vector2 = _local(p, d)
	return d.aux_at_local(lp.x, lp.y) & 3


func _is_lawn(p: Vector3) -> bool:
	var d: TerrainChunkData = _chunk(p)
	if d == null:
		return false
	var lp: Vector2 = _local(p, d)
	return (d.aux_at_local(lp.x, lp.y) & 3) == TerrainChunkData.AUX_LAWN


func _chunk(p: Vector3) -> TerrainChunkData:
	var wx: float = p.x + w.terrain.origin.x
	var wz: float = p.z + w.terrain.origin.z
	return w.terrain.get_chunk_data(floori(wx / TerrainChunkData.CHUNK_SIZE_M), floori(wz / TerrainChunkData.CHUNK_SIZE_M))


func _local(p: Vector3, d: TerrainChunkData) -> Vector2:
	return Vector2(p.x + w.terrain.origin.x - d.cx * TerrainChunkData.CHUNK_SIZE_M, p.z + w.terrain.origin.z - d.cz * TerrainChunkData.CHUNK_SIZE_M)


func _ground(p: Vector3) -> float:
	return w.terrain.height_at(p.x, p.z)


func _settle() -> void:
	var t0: int = Time.get_ticks_msec()
	var frames: int = 0
	while frames < 90 or ((w.terrain.pending_count() > 0 or w.buildings.pending_count() > 0 or w._queue.size() > 0 or w.vegetation.pending_builds() > 0 or w.grass.pending_count() > 0) and Time.get_ticks_msec() - t0 < 40000):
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
	await _settle()
	for i: int in 90:
		await process_frame
	if DisplayServer.get_name() == "headless":
		# Statistics only (no image): ground-cover instances per density band.
		if w.grass.has_method("band_counts"):
			print("grass %s: tiles %d, scattered per band %s, drawn per band %s" % [n, w.grass.tile_count(), w.grass.band_counts(), w.grass.drawn_counts()])
		else:   # older builds (before / after comparisons)
			var total: int = 0
			for k: Vector2i in w.grass._tiles:
				var t: Dictionary = w.grass._tiles[k]
				if t.has("mm"):
					total += RenderingServer.multimesh_get_instance_count(t["mm"])
			print("grass %s: tiles %d, instances %d" % [n, w.grass.tile_count(), total])
		return
	var img: Image = null
	for attempt: int in 3:
		img = await BenchUtil.capture(self)
		if img != null:
			break
	if img == null:
		print("FAILED %s: no frame drawn (window covered; not fought for: retry later)" % n)
		_failed = true
		return
	BenchUtil.save_image(img, out_dir.path_join("%s.jpg" % n), 1280)
	for li: int in looks.size():
		var lv: PackedStringArray = looks[li].split("/")
		_look(float(lv[0]), float(lv[1]), float(lv[2]))
		for i: int in 20:
			await process_frame
		var limg: Image = await BenchUtil.capture(self)
		if limg != null:
			BenchUtil.save_image(limg, out_dir.path_join("%s_look%d.jpg" % [n, li]), 1280)
	if not looks.is_empty():
		_look(float((ProjectSettings.get_setting("shader_globals/ur_foliage_fill") as Dictionary)["value"]), -1.0, -1.0)
	if w.grass.has_method("band_counts"):
		print("grass %s: tiles %d, scattered per band %s, drawn per band %s, draws %d, prims %d" % [n, w.grass.tile_count(), w.grass.band_counts(), w.grass.drawn_counts(),
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
	print("saved %s pos=%s at=%s fps=%d" % [n, pos, at, Engine.get_frames_per_second()])


## Look variant (arg looks=): crown sky fill and, when >= 0, the foliage
## materials' crown_backlight / crown_ao_floor (< 0: VegetationMeshGen's values).
func _look(fill: float, backlight: float, ao_floor: float) -> void:
	RenderingServer.global_shader_parameter_set(&"ur_foliage_fill", fill)
	for sid: int in w.vegetation.species:
		var m: ShaderMaterial = (w.vegetation.species[sid] as VegetationSpecies).leaf_material
		if m == null:
			continue
		m.set_shader_parameter("crown_backlight", backlight if backlight >= 0.0 else VegetationMeshGen.CROWN_BACKLIGHT)
		m.set_shader_parameter("crown_ao_floor", ao_floor if ao_floor >= 0.0 else VegetationMeshGen.CROWN_AO_FLOOR)


func _finalize() -> void:
	BenchUtil.cleanup_saves(_saves_dir)
