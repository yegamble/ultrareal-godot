extends SceneTree
## Capture the live MapView over an actual whole-world map reply. Usage:
## -s res://bench/geography_capture.gd -- output_dir small_city 7 ipc

var _client := SimClient.new()
var _saves: String


func _initialize() -> void:
	_saves = BenchUtil.isolate_saves()
	BenchUtil.keep_window_drawable()
	Engine.max_fps = 8
	root.add_child(_client)
	_run.call_deferred()


func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var success: bool = false
	if args.size() >= 4 and args[3] in ["ipc", "native"]:
		if await _client.connect_core(args[3]) and _client.transport_name == args[3]:
			success = await _capture(args[0], WorldConfig.from_preset(args[1], args[2]))
	else:
		push_error("Expected output_dir, preset, seed, transport")
	if _client.is_ready():
		success = await _client.shutdown_and_close() and success
	else:
		_client.close()
	BenchUtil.cleanup_saves(_saves)
	quit(0 if success else 1)


func _capture(dir: String, cfg: WorldConfig) -> bool:
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return false
	cfg.data["persistence"] = 0
	var req: int = _client.open_world(SimProto.MODE_CREATE, "", cfg.to_json())
	var reply: Dictionary = await _client.wait_reply(req, 120000)
	if not reply.get("ok", false):
		push_error("Could not open world: " + str(reply.get("error", "timeout")))
		return false
	var info: Dictionary = JSON.parse_string(reply["info_json"])
	var spawn: Array = info["spawn"]
	# The map needs the real core, world config and spawn, with no chunk
	# streaming or 3D simulation required while the whole world is in view.
	var world := SimWorld.new()
	world.client = _client
	world.config = JSON.parse_string(reply["config_json"])
	var view := MapView.new()
	root.add_child(view)
	var feed := SimMapFeed.new()
	root.add_child(feed)
	feed.setup(world, view)
	view.set_player(Vector2(spawn[0], spawn[2]), 0.0)
	var start: int = Time.get_ticks_msec()
	var loaded: bool = await feed.request_overview()
	var atlas: Dictionary = feed.overview.get("geography", {})
	feed.free()
	world.free()
	if not loaded or view.geography == null:
		push_error("No planned settlements in this overview")
		return false
	var tag: String = "%s-%s-%s" % [cfg.data["preset"], cfg.data["seed"], _client.transport_name]
	print("%s   overview %d ms   %d countries, %d provinces, %d sites" % [
		tag, Time.get_ticks_msec() - start, atlas["countries"].size(), atlas["provinces"].size(), atlas["places"].size()])
	for layer: String in ["countries", "zoom", "local"]:
		if layer == "zoom":
			view.zoom(0.45, view.world_to_screen(view.player_pos))
		else:
			view.set_geography_visible(layer == "countries")
		await process_frame
		var img: Image = await BenchUtil.capture(self)
		var path: String = dir.path_join("%s-%s.jpg" % [tag, layer])
		if img == null or img.get_size() != BenchUtil.RENDER_SIZE or img.save_jpg(path, 0.93) != OK:
			push_error("Capture failed: " + path)
			return false
		print(path)
	return true
