extends SceneTree
## Dev tool: screenshots of the in-game map (streamed suburb), the Inspect
## readout on a house wall, the world creation screen, the F3 diagnostics
## overlay and the Load world list.
## Usage: Godot --path game [--resolution 1280x720] -s res://devtools/ui_gaps_preview.gd -- <out_dir> [preset:seed] [shots]
##   shots: comma list of inspect, map, create, diag, load (default inspect,map,create)

var out_dir: String = "user://ui_gaps_preview"
var game: GameWorldScene
var shots: PackedStringArray = ["inspect", "map", "create"]


func _initialize() -> void:
	_saves_dir = BenchUtil.isolate_saves()   # never the player's saves
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	var spec: String = args[1] if args.size() > 1 else "suburb:7"
	if args.size() > 2:
		shots = args[2].split(",")
	DirAccess.make_dir_recursive_absolute(out_dir)
	BenchUtil.keep_window_drawable()
	var cfg := WorldConfig.from_preset(spec.get_slice(":", 0), spec.get_slice(":", 1))
	cfg.data["persistence"] = 0
	GameSession.pending_config = cfg
	GameSession.pending_name = "ui_gaps_preview"
	GameSession.pending_save = ""
	game = (load("res://scenes/game_world.tscn") as PackedScene).instantiate()
	root.add_child(game)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i: int in n:
		await process_frame


func _shot(n: String) -> void:
	await _frames(10)
	var img: Image = await BenchUtil.capture(self)
	BenchUtil.save_image(img, out_dir.path_join(n + ".png"))
	print("saved ", n)


func _run() -> void:
	await game.world_ready
	game.env_controller.env_control({"set_time_of_day_h": 10.5, "weather": "clear"})
	await _frames(120)
	if shots.has("inspect") or shots.has("map"):
		await _inspect_and_map()
	if shots.has("create"):
		await _create_screen()
	if shots.has("diag"):
		await _diagnostics()
	if shots.has("load"):
		await _load_list()
	quit()


## F3 overlay with live core stats, at the window's size.
func _diagnostics() -> void:
	game.ui.diagnostics.visible = true
	var t0: int = Time.get_ticks_msec()
	while game.world.core_stats.is_empty() and Time.get_ticks_msec() - t0 < 20000:
		await process_frame
	await _frames(60)
	var r: Rect2 = game.ui.diagnostics.get_global_rect()
	print("diagnostics rect %s in window %s" % [r, root.get_visible_rect().size])
	await _shot("ui-diagnostics-%dx%d" % [int(root.get_visible_rect().size.x), int(root.get_visible_rect().size.y)])
	game.ui.diagnostics.visible = false


## Load world list with a few saves (in this run's isolated save root).
func _load_list() -> void:
	for n: String in ["verify2s_1796156344", "suburb-7", "a_neighbourhood_with_a_name_much_too_long_for_its_column", "town-424242"]:
		DirAccess.make_dir_recursive_absolute(WorldSaves.dir_of(n).path_join("save"))
		WorldSaves.write_meta(n, WorldConfig.from_preset(n.get_slice("-", 0) if n.contains("-") else "suburb", "7").to_json())
	var layer := CanvasLayer.new()
	layer.layer = 30
	root.add_child(layer)
	var screen := LoadWorldScreen.new()
	layer.add_child(screen)
	await _frames(5)
	await _shot("ui-load-list")
	layer.queue_free()


func _inspect_and_map() -> void:
	var w: SimWorld = game.world
	var p: PlayerController = game.player
	# Inspect: stand in front of a load-bearing wall of the nearest house.
	var sp: Vector3 = w.world_to_local(w.spawn_world[0], w.spawn_world[1], w.spawn_world[2])
	var b: SimBuilding = w.buildings.nearest_building(sp)
	if b != null:
		for i: int in b.count():
			if b.kind(i) == SimBuilding.KIND_WALL and not b.is_interior(i) and (b.cflags(i) & SimBuilding.FLAG_LOAD_BEARING) != 0 and b.pos(i).y < 2.6:
				var hit: Dictionary = w.buildings.hit_for(b.id, i)
				if hit.is_empty():
					continue
				var c: Vector3 = hit["position"]
				var sz: Vector3 = b.size(i)
				var axis: Vector3 = Vector3(0, 0, 1) if sz.z <= sz.x else Vector3(1, 0, 0)
				var n: Vector3 = ((b.basis() * Basis(Vector3.UP, b.cyaw(i))) * axis).normalized()
				if n.dot(c - b.to_relative(Vector3.ZERO, w.origin.x, w.origin.y, w.origin.z)) < 0.0:
					n = -n
				var at: Vector3 = c + n * 4.0
				var h: float = w.terrain.height_at(at.x, at.z)
				at.y = (c.y - 1.5) if is_nan(h) else h + 0.05
				p.teleport(at, atan2(n.x, n.z))
				p.pitch = -0.05
				break
	for t: int in p.tools.tools.size():
		if p.tools.tools[t] is InspectTool:
			p.tools.select(t)
	await _frames(60)
	await _shot("ui-inspect")
	# Map.
	p.tools.select(0)
	game.ui.map_view.visible = true
	game.map_feed.flush()
	var t0: int = Time.get_ticks_msec()
	while game.map_feed.overview_image == null and Time.get_ticks_msec() - t0 < 60000:
		await process_frame
	game.ui.map_view.meters_per_px = 0.9
	game.map_feed.update_markers()
	await _frames(30)
	await _shot("ui-map")
	game.ui.map_view.meters_per_px = 3.0
	game.ui.map_view.queue_redraw()
	await _shot("ui-map-wide")
	game.ui.map_view.visible = false


func _create_screen() -> void:
	# World creation screen on top.
	var layer := CanvasLayer.new()
	layer.layer = 30
	root.add_child(layer)
	var screen := WorldCreateScreen.new()
	layer.add_child(screen)
	var cfg := WorldConfig.from_preset("suburb", "7")
	cfg.data["max_active_npcs"] = 256
	screen.set_config(cfg)
	await _frames(5)
	# Scroll the form to its end so the newest fields are in view.
	for sc: Node in screen.find_children("*", "ScrollContainer", true, false):
		(sc as ScrollContainer).scroll_vertical = 100000
	await _shot("ui-world-create")
	layer.queue_free()


## Temporary save root of this run (BenchUtil.isolate_saves), removed at exit.
var _saves_dir: String = ""


func _finalize() -> void:
	BenchUtil.cleanup_saves(_saves_dir)
