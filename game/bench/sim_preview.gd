extends SceneTree
## Dev tool: runs the real game scene on the core (windowed), and saves
## screenshots: aerial neighbourhood, street, a house, an interior, a forest,
## a partially collapsed house, rain and night.
## Usage: Godot --path game -s res://bench/sim_preview.gd -- <out_dir> [preset:seed] [filter]

var out_dir: String = "user://sim_preview"
var game: GameWorldScene
var cam: Camera3D


func _initialize() -> void:
	_saves_dir = BenchUtil.isolate_saves()   # never the player's saves
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	var spec: String = args[1] if args.size() > 1 else "suburb:7"
	var filter: String = args[2] if args.size() > 2 else "all"
	DirAccess.make_dir_recursive_absolute(out_dir)
	BenchUtil.keep_window_drawable()
	var cfg := WorldConfig.from_preset(spec.get_slice(":", 0), spec.get_slice(":", 1))
	cfg.data["persistence"] = 0
	GameSession.pending_config = cfg
	GameSession.pending_name = "preview"
	GameSession.pending_save = ""
	game = (load("res://scenes/game_world.tscn") as PackedScene).instantiate()
	root.add_child(game)
	_run.call_deferred(filter)


func _run(filter: String) -> void:
	await game.world_ready
	var w: SimWorld = game.world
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
	var bo: Vector3 = b.to_relative(Vector3.ZERO, w.origin.x, w.origin.y, w.origin.z) if b != null else sp
	var front: Vector3 = b.basis() * Vector3(0, 0, 1) if b != null else Vector3.FORWARD
	await _env({"set_time_of_day_h": 10.5, "weather": "clear"})
	await _shot("aerial", filter, sp + Vector3(-120, 110, 140), sp)
	await _shot("street", filter, sp + Vector3(0, 1.7, 0), bo + Vector3(0, 2.5, 0))
	if b != null:
		await _shot("house", filter, bo + front * 17.0 + Vector3(0, 3.0, 0) + b.basis() * Vector3(6, 0, 0), bo + Vector3(0, 2.5, 0))
		var ip: Array = _interior_view(b)
		await _shot("interior", filter, b.to_relative(ip[0], w.origin.x, w.origin.y, w.origin.z), b.to_relative(ip[1], w.origin.x, w.origin.y, w.origin.z))
	var fc: Vector3 = _forest_spot(w)
	var fp: Vector3 = fc + Vector3(-14, 0, -14)
	var fh: float = w.terrain.height_at(fp.x, fp.z)
	fp.y = (fc.y if is_nan(fh) else fh) + 1.8
	await _shot("forest", filter, fp, fc + Vector3(10, 5, 10))
	if b != null and (filter == "all" or filter.begins_with("collapse")):
		var n: int = 0
		for i: int in b.count():
			if b.kind(i) == SimBuilding.KIND_WALL and b.pos(i).y < 2.6 and b.pos(i).z > 0.0 and not b.is_interior(i):
				if w.buildings.destroy_component(b.id, i, front * -50.0):
					n += 1
		print("destroyed %d front ground-floor wall pieces" % n)
		for i: int in 360:
			await process_frame
		await _shot("collapse", filter, bo + front * 15.0 + Vector3(0, 4.0, 0) + b.basis() * Vector3(-5, 0, 0), bo + Vector3(0, 2.0, 0))
	await _env({"weather": "rain", "set_time_of_day_h": 15.0})
	await _shot("rain", filter, sp + Vector3(0, 1.7, 0), bo + Vector3(0, 2.5, 0))
	await _env({"weather": "clear", "set_time_of_day_h": 22.5})
	await _shot("night", filter, sp + Vector3(5, 6, 12), sp + Vector3(0, 0, -20))
	print("done")
	await game._shutdown()
	quit()


## A view of a furnished ground-floor room: from 2.2 m in front of a sofa,
## bed or table toward it (building-local [eye, target]).
func _interior_view(b: SimBuilding) -> Array:
	for want: int in [SimBuilding.KIND_SOFA, SimBuilding.KIND_TABLE, SimBuilding.KIND_BED]:
		for i: int in b.count():
			if b.kind(i) == want and b.pos(i).y < 2.0:
				var p: Vector3 = b.pos(i)
				var toward_c: Vector3 = Vector3(-p.x, 0.0, -p.z).normalized()
				var eye: Vector3 = Vector3(p.x, 0.15 + 1.6, p.z) + toward_c * 2.2
				return [eye, Vector3(p.x, 0.6, p.z)]
	return [Vector3(0.0, 1.75, 1.0), Vector3(0.0, 1.6, -3.0)]


func _forest_spot(w: SimWorld) -> Vector3:
	var best := Vector2i.ZERO
	var bn: int = -1
	for k: Vector2i in w.vegetation._chunks:
		var c: VegetationSystem.ChunkVeg = w.vegetation._chunks[k]
		var n: int = 0
		for i: int in c.species.size():
			var s: VegetationSpecies = w.vegetation.species.get(c.species[i])
			if s != null and s.collides:
				n += 1
		if n > bn:
			bn = n
			best = k
	var h: float = w.terrain.height_at(best.x * 64.0 + 32.0 - w.origin.x, best.y * 64.0 + 32.0 - w.origin.z)
	return Vector3(best.x * 64.0 + 32.0, 0.0 if is_nan(h) else h, best.y * 64.0 + 32.0) - Vector3(w.origin.x, 0, w.origin.z)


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


func _shot(n: String, filter: String, pos: Vector3, at: Vector3) -> void:
	if filter != "all" and not n.begins_with(filter):
		return
	cam.global_position = pos
	cam.look_at(at)
	var t0: int = Time.get_ticks_msec()
	var w: SimWorld = game.world
	var frames: int = 0
	while frames < 60 or ((w.terrain.pending_count() > 0 or w.buildings.pending_count() > 0 or w._queue.size() > 0) and Time.get_ticks_msec() - t0 < 30000):
		await process_frame
		frames += 1
	for i: int in 60:
		await process_frame
	var img: Image = await BenchUtil.capture(self)
	BenchUtil.save_image(img, out_dir.path_join("%s.png" % n))
	print("saved %s (%d ms) fps=%d  %s" % [n, Time.get_ticks_msec() - t0, Engine.get_frames_per_second(), w.summary()])


## Temporary save root of this run (BenchUtil.isolate_saves), removed at exit.
var _saves_dir: String = ""


func _finalize() -> void:
	BenchUtil.cleanup_saves(_saves_dir)
