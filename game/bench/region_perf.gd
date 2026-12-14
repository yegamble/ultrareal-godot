extends "res://bench/scenario_run.gd"
## Timings only. tools/region_perf.sh runs the same game scene, scripted
## neighbourhood_walk camera and drawn-frame sampler on both revisions.
## The separate region_trial driver tests real grounded player movement.

const Session = preload("res://bench/region_session.gd")

var case_name: String
var revision: String
var requested: String
var regional: bool
var warm_draws: int = 0
var warm_misses: int = 0
var last_draw: int
var collision_misses: int = 0
var settled: Dictionary = {}
var linux_load: PackedStringArray = []


func _initialize() -> void:
	_saves_dir = BenchUtil.isolate_saves()
	BenchUtil.keep_window_drawable()
	t_launch_ms = Time.get_ticks_msec()
	scenario = "neighbourhood_walk"
	preset_name = "high"
	overrides = "fov:70"
	drawn_window = true
	out_path = ""
	for arg: String in OS.get_cmdline_user_args():
		match arg.get_slice("=", 0):
			"case": case_name = arg.trim_prefix("case=")
			"out": out_path = arg.trim_prefix("out=")
			"revision": revision = arg.trim_prefix("revision=")
			"run": run_label = arg.trim_prefix("run=")
			"--sim-transport": requested = arg.trim_prefix("--sim-transport=")
			_:
				push_error("Unexpected regional benchmark argument: " + arg)
				quit(1)
				return
	if DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() != "forward_plus":
		push_error("Regional timings require a windowed Forward+ renderer")
		quit(1)
		return
	if requested not in ["ipc", "native"] or case_name not in ["base", "suburb", "link0", "link1"] \
			or revision.is_empty() or not out_path.is_absolute_path():
		push_error("Use tools/region_perf.sh with an isolated output directory")
		quit(1)
		return
	regional = case_name.begins_with("link")
	frames_out = out_path.get_basename() + ".csv"
	_sample_load()
	_run.call_deferred()


func _world_preset() -> String:
	return "region" if regional else "suburb"


# GameWorldScene awaits connect_core() before serialising the configuration.
# Reject a fallback or the wrong binary in the Hello callback, before OpenWorld.
func _on_game_child(n: Node) -> void:
	if n is SimClient:
		(n as SimClient).connected.connect(_hello, CONNECT_ONE_SHOT)


func _hello(msg: Dictionary) -> void:
	if game.client.transport_name != requested or str(msg.core_version).ends_with(" regiontrial") != regional:
		push_error("Wrong transport or build for " + case_name)
		game.client.close()
		return
	if regional:
		game.config.data.merge({"size_m": 4096, "terrain_elevation": 0.25, "water_coverage": 0.12}, true)


func _connector(w: SimWorld) -> WalkRoute:
	var session := Session.new()
	if not session._read_region(w.info.get("region", {})):
		return null
	var i: int = 0 if case_name == "link0" else (2 if session.itinerary[2] == 0 else 1)
	var a: PackedFloat64Array = session._anchors[session.itinerary[i]]
	var b: PackedFloat64Array = session._anchors[session.itinerary[i + 1]]
	var route_data: Dictionary = await game.client.wait_reply(game.client.get_route(a[0], a[1], b[0], b[1]))
	if not session._validate_route(route_data, a, b):
		return null
	var r := WalkRoute.new()
	var pts: PackedFloat64Array = route_data.points
	for j: int in range(0, pts.size(), 3):
		r._add(pts[j], pts[j + 1], pts[j + 2])
	r.core_length_m = route_data.length_m
	return r


func _setup_scenario(w: SimWorld, p: PlayerController) -> void:
	if regional:
		speed = p.run_speed
		p.set_mode(PlayerController.CameraMode.FREE_FLIGHT)
		walk = await _connector(w)
	else:
		await super._setup_scenario(w, p)
	if walk == null or walk.failed_legs > 0 or walk.length_m <= speed * (warmup_s + measure_s) + 6:
		await _fail("Missing route or insufficient length for the camera and its look-ahead")
		return
	anchor = walk.at(0)
	_drive_walk(w, p, 0)
	# Link 1 can start far from spawn. Let the camera's own neighbourhood
	# stream and the clear-weather override blend in before starting the clock.
	game.client.env_control({"weather": "clear", "time_scale": 120.0})
	var ready := func() -> bool:
		return w.has_ground_collision(p.global_position) and w.last_env != null and absf(w.last_env.cloud_cover - 0.05) < 0.00001
	if not await _wait(ready, 90000):
		await _fail("No terrain or clear weather at the camera start")
		return
	# Keep real simulation ticks (including residents) during the walk.
	game.client.env_control({"set_day_of_year": 171.0, "set_time_of_day_h": 10.5, "time_scale": 1.0})
	var lit := func() -> bool:
		return floori(w.last_env.day_of_year) == 171 and absf(w.last_env.time_of_day_h - 10.5) < 0.001
	if not await _wait(lit, 10000):
		await _fail("Lighting mismatch")
		return
	w.env.snap_state(w.last_env)
	last_draw = Engine.get_frames_drawn()


func _drive(w: SimWorld, p: PlayerController, t: float, tm: float) -> void:
	super._drive(w, p, t, tm)
	if tm == 0.0:
		var drawn: int = Engine.get_frames_drawn()
		if drawn == last_draw:
			warm_misses += 1
		else:
			warm_draws += 1
		last_draw = drawn
	elif not w.has_ground_collision(p.global_position):
		collision_misses += 1


# /proc/loadavg advertises a zero file length. get_file_as_string in
# scenario_run returns "" here, whereas get_line reads the actual data.
func _sample_load() -> void:
	if OS.get_name() == "Linux":
		var f := FileAccess.open("/proc/loadavg", FileAccess.READ)
		linux_load.append(f.get_line() if f != null else "")


func _fresh_stats(w: SimWorld) -> Dictionary:
	if settled.is_empty():
		# Exact 55 m mark, independent of the last warm-up frame's duration.
		_drive_walk(w, game.player, warmup_s)
		var stable: int = 0
		var until: int = Time.get_ticks_msec() + 60000
		while stable < 8 and Time.get_ticks_msec() < until:
			await process_frame
			var clear: bool = w.has_ground_collision(game.player.global_position) and w._queue.is_empty() \
					and w.terrain.pending_count() == 0 and w.buildings.pending_count() == 0 \
					and w.vegetation.pending_builds() == 0 and w.water.pending_count() == 0 and game.client.stat_inbox == 0
			stable = stable + 1 if clear else 0
		settled = {"ready": stable >= 8, "eye": w.local_to_world(game.player.camera.global_position),
			"static_bytes": Performance.get_monitor(Performance.MEMORY_STATIC)}
	_sample_load()
	return await super._fresh_stats(w)


func _write(d: Dictionary) -> void:
	d.git_commit = revision
	d.case_name = case_name
	if d.ok:
		d.cpu = OS.get_processor_name()
		d.driver = OS.get_video_adapter_driver_info()
		# Godot cannot query a driver version on every platform.
		if d.driver.is_empty() and OS.get_name() == "macOS":
			d.driver = ["macOS", OS.get_version()]
		if d.driver.is_empty() and OS.get_environment("ULTRAREAL_GPU_DRIVER") != "":
			d.driver = ["operator", OS.get_environment("ULTRAREAL_GPU_DRIVER")]
		d.api = RenderingServer.get_video_adapter_api_version()
		d.engine = Engine.get_version_info().string
		d.core_version = game.client.hello.core_version
		d.path_sha256 = walk.points.to_byte_array().hex_encode().sha256_text()
		d.fov = game.player.camera.fov
		d.end_day = game.world.last_env.day_of_year
		d.end_hour = game.world.last_env.time_of_day_h
		d.settled = settled
		d.warmup_draws = warm_draws
		d.warmup_undrawn = warm_misses
		d.collision_missing_frames = collision_misses
		d.drawn_ms = d.frame.get("avg_ms", 0.0) * d.frame.frames
		if linux_load.size() == 3:
			d.load_avg = {"launch": linux_load[0], "start": linux_load[1], "end": linux_load[2]}
			d.load_1m_start = _load1(linux_load[1])
			d.load_1m_end = _load1(linux_load[2])
		# scenario_run counts the initial interval without a preceding
		# process timestamp as undrawn. Any further gap spoils this run.
		d.window_occluded = d.iterations_undrawn > 1 or warm_misses > 0
		d.contended = d.contended or d.window_occluded or d.load_1m_start < 0 or d.load_1m_end < 0 \
				or maxf(d.load_1m_start, d.load_1m_end) > contended_load
	super._write(d)
