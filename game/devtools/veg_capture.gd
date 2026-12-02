extends SceneTree
## Dev tool (vegetation look): runs the real game scene on the core (windowed,
## High preset unless told otherwise) and saves JPG views of trees from cameras
## that depend only on the world seed and the core's plant list, so the same
## command on two builds gives identical cameras (before / after comparisons).
##
## Shots (world "forest"): forest_interior, lod_transition. World "suburb":
## conifer_close, broadleaf_close, trunk_close, aerial, winter.
## Usage: Godot --path game -s res://devtools/veg_capture.gd -- <out_dir> [world:seed] [shots|all] [preset] [lod0_self_shadow]
## (the last flag makes LOD0 trees cast their own shadows, for comparison
## with the default LOD1-mesh near shadows).

var out_dir: String = "user://veg_capture"
var game: GameWorldScene
var cam: Camera3D
var filters: PackedStringArray = ["all"]
var w: SimWorld
var world_spec: String = "forest:7"
var _saves_dir: String = ""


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
		preset = ["low", "medium", "high", "ultra"].find(args[3])
	DirAccess.make_dir_recursive_absolute(out_dir)
	BenchUtil.keep_window_drawable()
	var settings: Node = root.get_node("Settings")
	settings.save_path = "user://veg_capture_settings.cfg"
	settings.apply_preset(preset, false)
	settings.values["vsync"] = false
	settings.values["show_diagnostics"] = false
	settings.apply()
	var cfg := WorldConfig.from_preset(world_spec.get_slice(":", 0), world_spec.get_slice(":", 1))
	cfg.data["persistence"] = 0
	GameSession.pending_config = cfg
	GameSession.pending_name = "veg"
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
	if OS.get_cmdline_user_args().has("lod0_self_shadow"):
		w.vegetation.lod0_shadow_from_lod1 = false
		w.vegetation.rebuild_all()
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
	print("impostor bake: %.0f ms wall, %.1f ms main-thread CPU, from cache %s; vegetation library %s %.0f ms" % [w.stat_impostor_bake_ms, VegetationSpecies.impostor_bake_cpu_ms, w.impostor_from_cache, VegetationLibrary.last_source, VegetationLibrary.last_ms])
	if world_spec.begins_with("forest"):
		await _forest_shots(sp, trees)
	else:
		await _suburb_shots(sp, trees)
	print("done")
	await game._shutdown()
	quit()


func _forest_shots(sp: Vector3, trees: Array) -> void:
	# Forest interior: the tree (within 150 m of spawn) with the most trees
	# within 20 m; eye height, looking along the direction with most trees.
	var best: Array = []
	var best_n: int = -1
	for t: Array in trees:
		var p: Vector3 = t[0]
		if Vector2(p.x - sp.x, p.z - sp.z).length() > 150.0:
			continue
		var n: int = 0
		for gx: int in range(-3, 3):
			for gz: int in range(-3, 3):
				n += (_grid.get(Vector2i(floori(p.x / GRID) + gx, floori(p.z / GRID) + gz), []) as Array).size()
		if n > best_n:
			best_n = n
			best = t
	if not best.is_empty():
		var p: Vector3 = best[0]
		var d: Vector3 = _densest_dir(trees, p, 40.0)
		var eye: Vector3 = p - d * 1.5 + d.cross(Vector3.UP) * 1.2
		eye.y = _ground(eye) + 1.7
		await _shot("forest_interior", eye, eye + d * 20.0 + Vector3(0, 2.5, 0))
	# LOD transition: 30 m above the spawn ground looking across the densest
	# direction (trees from ~20 m to the impostor range in view).
	var d2: Vector3 = _densest_dir(trees, sp, 250.0)
	var eye2: Vector3 = sp
	eye2.y = _ground(sp) + 30.0
	await _shot("lod_transition", eye2, eye2 + d2 * 100.0 + Vector3(0, -22.0, 0))


func _suburb_shots(sp: Vector3, trees: Array) -> void:
	var town := Vector3(sp.x, sp.y, sp.z)
	var st: Variant = w.info.get("settlement")
	if st is Dictionary and (st as Dictionary).get("center") is Array:
		var c: Array = (st as Dictionary)["center"]
		town = w.world_to_local(float(c[0]), w.spawn_world[1], float(c[1]))
	var con: Array = _isolated(trees, sp, ["spruce", "pine"])
	if not con.is_empty():
		await _tree_shot("conifer_close", con, 0.95, 0.45)
	var brd: Array = _isolated(trees, sp, ["oak", "beech", "alder"])
	if not brd.is_empty():
		await _tree_shot("broadleaf_close", brd, 0.95, 0.45)
		var p: Vector3 = brd[0]
		var d: Vector3 = brd[3]
		var eye: Vector3 = p + d * 2.6
		eye.y = _ground(eye) + 1.6
		await _shot("trunk_close", eye, p + Vector3(0, 1.8, 0))
	if _want("aerial"):
		var eye: Vector3 = town + Vector3(-140.0, 0.0, -140.0)
		eye.y = _ground(eye) + 70.0
		var at: Vector3 = town
		at.y = _ground(town)
		await _shot("aerial", eye, at)
	if _want("winter"):
		# The broadleaf close-up again, in snow.
		var b: Array = _isolated(trees, sp, ["oak", "beech", "alder"])
		await _env({"weather": "snow", "set_day_of_year": 20.0, "set_time_of_day_h": 12.0})
		for k: int in 600:
			await process_frame   # let some snow settle
		if not b.is_empty():
			await _tree_shot("winter", b, 0.95, 0.45)


## [pos (local), height, name] of every tree-sized instance loaded.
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
			var h: float = s.height * c.scale[i]
			if h < 6.0:
				continue
			out.append([base + c.positions[i], h, s.name])
	# Deterministic order (dictionary order follows streaming order).
	out.sort_custom(func(a: Array, b: Array) -> bool:
		var pa: Vector3 = a[0]
		var pb: Vector3 = b[0]
		return pa.x < pb.x or (pa.x == pb.x and pa.z < pb.z))
	return out


## The tree of one of [param names] nearest to [param from] (within 400 m)
## that has an open side: no tree trunk in a 7 m wide corridor out to 1.4x
## its height. Returns [pos, height, name, open_dir] or [].
func _isolated(trees: Array, from: Vector3, names: Array) -> Array:
	var cands: Array = []
	for t: Array in trees:
		var p: Vector3 = t[0]
		var d: float = Vector2(p.x - from.x, p.z - from.z).length()
		if names.has(str(t[2])) and d < 700.0 and float(t[1]) > 9.0:
			cands.append([d, t])
	cands.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for e: Array in cands:
		var t: Array = e[1]
		var p: Vector3 = t[0]
		var reach: float = float(t[1]) * 1.2
		for k: int in 16:
			var a: float = TAU * k / 16.0
			var d := Vector3(cos(a), 0.0, sin(a))
			if _corridor_count(p, d, reach, 7.0) == 0:
				return [p, t[1], t[2], d]
	return []


## Trees whose trunk lies in the corridor from [param p] along [param d]
## (1..[param reach] m, half width [param half]).
func _corridor_count(p: Vector3, d: Vector3, reach: float, half: float) -> int:
	var n: int = 0
	var side: Vector3 = d.cross(Vector3.UP)
	var lo := Vector2i(floori((p.x - reach - half) / GRID), floori((p.z - reach - half) / GRID))
	var hi := Vector2i(floori((p.x + reach + half) / GRID), floori((p.z + reach + half) / GRID))
	for gx: int in range(lo.x, hi.x + 1):
		for gz: int in range(lo.y, hi.y + 1):
			for o: Variant in _grid.get(Vector2i(gx, gz), []):
				var r: Vector3 = (o[0] as Vector3) - p
				r.y = 0.0
				var along: float = r.dot(d)
				if along > 1.0 and along < reach and absf(r.dot(side)) < half:
					n += 1
	return n


## Camera at [param dist] x tree height from the tree, on its open side.
func _tree_shot(n: String, t: Array, dist: float, look_h: float) -> void:
	var p: Vector3 = t[0]
	var h: float = t[1]
	var d: Vector3 = t[3]
	var eye: Vector3 = p + d * h * dist
	eye.y = maxf(_ground(eye) + 1.7, p.y + h * 0.3)
	await _shot(n, eye, p + Vector3(0, h * look_h, 0))


const GRID: float = 8.0
var _grid: Dictionary = {}   # Vector2i -> Array of trees


func _build_grid(trees: Array) -> void:
	_grid.clear()
	for t: Array in trees:
		var p: Vector3 = t[0]
		var k := Vector2i(floori(p.x / GRID), floori(p.z / GRID))
		if not _grid.has(k):
			_grid[k] = []
		(_grid[k] as Array).append(t)


## Of 16 horizontal directions, the one with the most trees in a 60 degree
## wedge within [param r] m of [param p].
func _densest_dir(trees: Array, p: Vector3, r: float) -> Vector3:
	var best := Vector3.FORWARD
	var best_n: int = -1
	for k: int in 16:
		var a: float = TAU * k / 16.0
		var d := Vector3(cos(a), 0.0, sin(a))
		var n: int = 0
		for o: Array in trees:
			var v: Vector3 = (o[0] as Vector3) - p
			v.y = 0.0
			var l: float = v.length()
			if l > 3.0 and l < r and v.dot(d) > l * 0.866:
				n += 1
		if n > best_n:
			best_n = n
			best = d
	return best


func _ground(p: Vector3) -> float:
	return w.terrain.height_at(p.x, p.z)


func _settle() -> void:
	var t0: int = Time.get_ticks_msec()
	var frames: int = 0
	while frames < 90 or ((w.terrain.pending_count() > 0 or w.buildings.pending_count() > 0 or w._queue.size() > 0 or w.vegetation.pending_builds() > 0) and Time.get_ticks_msec() - t0 < 40000):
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
	var img: Image = await BenchUtil.capture(self)
	BenchUtil.save_image(img, out_dir.path_join("%s.jpg" % n), 1280)
	print("saved %s pos=%s at=%s fps=%d" % [n, pos, at, Engine.get_frames_per_second()])


func _finalize() -> void:
	BenchUtil.cleanup_saves(_saves_dir)
