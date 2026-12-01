extends SceneTree
## Dev tool: runs the real game scene on the core (windowed) and saves views
## of the wall-ceiling junction of the top storey of the houses nearest the
## spawn (looking up at an exterior wall from inside), for checking that the
## ceiling closes against the walls (docs/reports/ceiling-gaps.md). Views are
## placed from the ceiling's bounding box, so on L-shaped houses some can land
## outside. CEIL_DIAG=noroof|roofonly|all hides building render groups.
## Usage: Godot --path game -s res://bench/ceiling_preview.gd -- <out_dir> [preset:seed] [houses]

var out_dir: String = "user://ceiling_preview"
var game: GameWorldScene
var cam: Camera3D


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	var spec: String = args[1] if args.size() > 1 else "suburb:4242"
	var houses: int = int(args[2]) if args.size() > 2 else 3
	DirAccess.make_dir_recursive_absolute(out_dir)
	BenchUtil.keep_window_drawable()
	var cfg := WorldConfig.from_preset(spec.get_slice(":", 0), spec.get_slice(":", 1))
	cfg.data["persistence"] = 0
	GameSession.pending_config = cfg
	GameSession.pending_name = "preview"
	GameSession.pending_save = ""
	game = (load("res://scenes/game_world.tscn") as PackedScene).instantiate()
	root.add_child(game)
	_run.call_deferred(houses)


func _run(houses: int) -> void:
	await game.world_ready
	var w: SimWorld = game.world
	cam = Camera3D.new()
	cam.far = 2000.0
	cam.near = 0.05
	cam.fov = 75.0
	game.add_child(cam)
	cam.make_current()
	game.player.set_physics_process(false)
	game.ui.hud.visible = false
	w.viewer = cam
	game.env_controller.env_control({"set_time_of_day_h": 12.0, "weather": "clear"})
	var sp: Vector3 = w.world_to_local(w.spawn_world[0], w.spawn_world[1], w.spawn_world[2])
	var done: Dictionary = {}
	var probe: Vector3 = sp
	for h: int in houses:
		var b: SimBuilding = _next_house(w, probe, done)
		if b == null:
			break
		done[b.id] = true
		var views: Array = _junction_views(b)
		for v: int in views.size():
			var eye: Vector3 = b.to_relative(views[v][0], w.origin.x, w.origin.y, w.origin.z)
			var at: Vector3 = b.to_relative(views[v][1], w.origin.x, w.origin.y, w.origin.z)
			await _shot("house%d-view%d" % [h, v], eye, at)
		probe = b.to_relative(Vector3.ZERO, w.origin.x, w.origin.y, w.origin.z) + Vector3(25, 0, 0)
	print("done")
	await game._shutdown()
	quit()


## Nearest building to [param p] with a pitched or hip roof not yet shot.
func _next_house(w: SimWorld, p: Vector3, done: Dictionary) -> SimBuilding:
	var best: SimBuilding = null
	var bd: float = INF
	for b: SimBuilding in w.buildings.buildings():
		if done.has(b.id):
			continue
		var roofed: bool = false
		for i: int in b.count():
			if b.kind(i) == SimBuilding.KIND_ROOF_PITCHED or b.kind(i) == SimBuilding.KIND_ROOF_HIP:
				roofed = true
				break
		if not roofed:
			continue
		var d: float = b.to_relative(Vector3.ZERO, w.origin.x, w.origin.y, w.origin.z).distance_to(p)
		if d < bd:
			bd = d
			best = b
	return best


## Building-local [eye, target] pairs: from 1.3 m inside the middle of each
## side of the highest ceiling's footprint, at 1.6 m above that storey's
## floor, looking at the wall-ceiling junction.
func _junction_views(b: SimBuilding) -> Array:
	var top: float = -INF
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_FLOOR_SLAB:
			top = maxf(top, b.pos(i).y)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var cy0: float = 0.0
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_FLOOR_SLAB and absf(b.pos(i).y - top) < 0.01:
			var p: Vector3 = b.pos(i)
			var s: Vector3 = b.size(i)
			lo = Vector2(minf(lo.x, p.x - s.x * 0.5), minf(lo.y, p.z - s.z * 0.5))
			hi = Vector2(maxf(hi.x, p.x + s.x * 0.5), maxf(hi.y, p.z + s.z * 0.5))
			cy0 = p.y - s.y * 0.5
	var c: Vector2 = (lo + hi) * 0.5
	var eye_y: float = cy0 - 1.0
	var out: Array = []
	for d: Vector2 in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		var wall: Vector2 = Vector2(hi.x if d.x > 0 else lo.x, c.y) if d.x != 0.0 else Vector2(c.x, hi.y if d.y > 0 else lo.y)
		var eye2: Vector2 = wall - d * 1.6
		out.append([Vector3(eye2.x, eye_y, eye2.y), Vector3(wall.x, cy0 + 0.05, wall.y) - Vector3(d.x, 0, d.y) * 0.1])
	return out


func _shot(n: String, pos: Vector3, at: Vector3) -> void:
	cam.global_position = pos
	cam.look_at(at)
	var t0: int = Time.get_ticks_msec()
	var w: SimWorld = game.world
	var frames: int = 0
	while frames < 60 or ((w.terrain.pending_count() > 0 or w.buildings.pending_count() > 0 or w._queue.size() > 0) and Time.get_ticks_msec() - t0 < 30000):
		await process_frame
		frames += 1
	for i: int in 30:
		await process_frame
	_diag()
	await process_frame
	var img: Image = await BenchUtil.capture(self)
	BenchUtil.save_image(img, out_dir.path_join("%s.jpg" % n), 960)
	print("saved %s" % n)


## CEIL_DIAG=noroof hides every roof-shaped (prism / hip) render group;
## CEIL_DIAG=roofonly hides everything else (isolating what is drawn).
func _diag() -> void:
	var mode: String = OS.get_environment("CEIL_DIAG")
	if mode == "":
		return
	var bs: BuildingSystem = game.world.buildings
	for k: Variant in bs._chunks:
		var c: BuildingSystem.BChunk = bs._chunks[k]
		for gi: int in c.group_keys.size():
			var shape: int = (c.group_keys[gi] & (BuildingSystem.INTERIOR_BIT - 1)) % 1024
			var roof: bool = shape == BuildingShapes.SHAPE_PRISM or (shape >= BuildingShapes.SHAPE_HIP_BASE and shape <= BuildingShapes.SHAPE_HIP_BASE + BuildingShapes.HIP_STEPS)
			var hide: bool = true if mode == "all" else (roof if mode == "noroof" else not roof)
			RenderingServer.instance_set_visible(c.instances[gi], not hide)
