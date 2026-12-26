extends SceneTree
## Named, repeatable benchmark scenarios on the REAL core: the game scene
## (`res://scenes/game_world.tscn`) with SimClient + SimWorld, a fixed seed, a
## scripted camera/player path, a warm-up and then a fixed measurement window.
##
## Usage (normally through tools/bench.sh):
##   Godot --path game --windowed --resolution 800x450 -s res://bench/scenario_run.gd -- \
##     scenario=<name> preset=<low|medium|high|ultra|laptop> out=<file.json> \
##     [warmup=10] [measure=35] [run=a] [pprof=127.0.0.1:6060 pprof_out=<dir>] \
##     [--sim-transport=ipc|native] [window=full|WxH]  </dev/null
## Renders at 1600x900 whatever the window size (BenchUtil.set_render_size).
## Scenarios: see SCENARIOS. Writes one JSON document (no per-frame arrays) and
## prints `BENCH_RESULT <json>`. Exit code 0 = measured, 1 = failed.
##
## No game code is changed for this: the script reaches into the scene's nodes
## (player, SimWorld, SimClient) like milestone_run.gd does.

const SCENARIOS: PackedStringArray = ["suburb_flythrough", "neighbourhood_walk", "forest", "destruction_stress", "weather_night", "unbounded_flythrough"]
const PRESETS: PackedStringArray = ["low", "medium", "high", "ultra", "laptop"]
const SEED: String = "7"
## Buildings collapsed by destruction_stress.
const DESTROY_BUILDINGS: int = 6
## neighbourhood_walk: eye height above the walkway and the side of the square walked around the settlement centre.
const WALK_EYE_M: float = 1.65
const WALK_SQUARE_M: float = 240.0
## Debris/physics timeline sample interval (destruction_stress), seconds.
const TIMELINE_DT: float = 0.5

var scenario: String = "suburb_flythrough"
var preset_name: String = "low"
var out_path: String = "user://bench_scenario.json"
var run_label: String = "a"
var warmup_s: float = 10.0
var measure_s: float = 35.0
var pprof_addr: String = ""
var pprof_out: String = ""
## A run is "contended" (not representative) when the 1-minute load average
## at window start or end exceeds this (8-core M2: other jobs compete).
var contended_load: float = 12.0
## Optional per-frame CSV (diagnosis only; not written by default).
var frames_out: String = ""
## Ablation (diagnosis): Settings overrides after the preset, "key:value;key:value"
## (values parsed as JSON), and systems to hide/stop, "people;grass;vegetation;...".
var overrides: String = ""
var _ph := PackedInt64Array()
## Diagnosis: the window ends after measure_s of steady drawn frames (wall
## time at most 6x), so ablations survive an intermittently occluded window.
var drawn_window: bool = false
## In-process A/B profiler (diagnosis, see [method _gpu_ab]): configurations
## "name=key:value,key:value/name2=..." (values JSON; keys are Settings keys
## or toggles of [method _toggle]), repetitions, and path distances (m) of the
## fixed viewpoints "d1,d2,...".
var ab_configs: String = ""
var ab_reps: int = 3
var ab_views: String = "40,140,260"
var hide: String = ""
## After an A/B run: save devtools/veg_capture.gd's look shots of this world
## (forest: forest_interior, lod_transition; else aerial) into this directory,
## same cameras (VegShots), same light (clear, 21 June, 10:30), so one launch
## gives the cost and the look of one build.
var shots_dir: String = ""
## Which generation "-crowns" swaps in (VegetationMeshGen.legacy): 1 = main
## 2b85abd (default), 2 = main 02bea1f.
var crowns_base: int = 1

var game: GameWorldScene
var settings: Node
var t_launch_ms: int = 0
var notes: PackedStringArray = []

# Path state (world-space offsets relative to the anchor; float64 world anchor).
var anchor := PackedFloat64Array([0.0, 0.0, 0.0])
var route: Array[Vector3] = []          # anchor-relative waypoints
var route_len: float = 0.0
var speed: float = 30.0
var alt_smooth: float = NAN
var walk: WalkRoute
var ground_missing_frames: int = 0
var npc_batches: int = 0
var npc_max: int = 0
var npc_sum: int = 0


func _initialize() -> void:
	_saves_dir = BenchUtil.isolate_saves()   # never the player's saves
	for a: String in OS.get_cmdline_user_args():
		var k: String = a.get_slice("=", 0)
		var v: String = a.substr(k.length() + 1)
		match k:
			"scenario": scenario = v
			"preset": preset_name = v.to_lower()
			"out": out_path = v
			"run": run_label = v
			"warmup": warmup_s = float(v)
			"measure": measure_s = float(v)
			"pprof": pprof_addr = v
			"pprof_out": pprof_out = v
			"contended_load": contended_load = float(v)
			"frames_out": frames_out = v
			"set": overrides = v
			"hide": hide = v
			"drawn_window": drawn_window = v == "1"
			"ab": ab_configs = v
			"ab_reps": ab_reps = int(v)
			"ab_views": ab_views = v
			"shots": shots_dir = v
			"crowns_base": crowns_base = int(v)
	t_launch_ms = Time.get_ticks_msec()
	BenchUtil.keep_window_drawable()
	_run.call_deferred()


func _fail(why: String) -> void:
	push_error("BENCH FAIL: " + why)
	print("BENCH_FAIL %s %s: %s" % [scenario, preset_name, why])
	_write({"ok": false, "scenario": scenario, "preset": preset_name, "run": run_label, "error": why,
		"timestamp": Time.get_datetime_string_from_system(true), "load_avg_start": _load_avg()})
	if game != null and game.client != null:
		await game._shutdown()
	quit(1)


func _run() -> void:
	if not SCENARIOS.has(scenario):
		await _fail("unknown scenario '%s' (%s)" % [scenario, ", ".join(SCENARIOS)])
		return
	if not PRESETS.has(preset_name):
		await _fail("unknown preset '%s' (%s)" % [preset_name, ", ".join(PRESETS)])
		return
	settings = root.get_node("Settings")
	settings.save_path = "user://bench_settings.cfg"   # never touch the player's settings
	settings.apply_preset(settings.PRESET_NAMES.find(preset_name.capitalize()), false)
	settings.values["vsync"] = false
	settings.values["max_fps"] = 0
	settings.values["show_diagnostics"] = false
	for kv: String in overrides.split(";", false):
		var parsed: Variant = JSON.parse_string(kv.get_slice(":", 1))
		settings.values[kv.get_slice(":", 0)] = parsed if parsed != null else kv.get_slice(":", 1)
		notes.append("override %s" % kv)
	settings.apply()
	BenchUtil.set_render_size(BenchUtil.RENDER_SIZE)   # renders 1600x900; small window unless window=full
	var load_start: String = _load_avg()
	var cfg: WorldConfig = WorldConfig.from_preset(_world_preset(), SEED)
	cfg.data["persistence"] = 0   # in memory: no disk writes from benchmarks
	GameSession.pending_config = cfg
	GameSession.pending_name = "bench-%s" % scenario
	GameSession.pending_save = ""
	game = (load("res://scenes/game_world.tscn") as PackedScene).instantiate()
	# The scene creates its SimClient in a deferred _start(); hook it before connect_core().
	game.child_entered_tree.connect(_on_game_child)
	root.add_child(game)
	var ready: bool = await _wait(func() -> bool: return not game.loading, 240000)
	if not ready or game.error_text != "":
		await _fail("game scene not ready: %s" % game.error_text)
		return
	var startup_ms: int = Time.get_ticks_msec() - t_launch_ms
	var w: SimWorld = game.world
	var p: PlayerController = game.player
	game.ui.hud.visible = false
	for n: String in hide.split(";", false):
		var node: Node = w.get_node_or_null(n)
		if node == null:
			notes.append("hide: no SimWorld child %s" % n)
			continue
		if node is Node3D:
			(node as Node3D).visible = false
		node.process_mode = Node.PROCESS_MODE_DISABLED
		notes.append("hidden %s" % n)
	game.client.npc_batch.connect(_on_npc)
	await _setup_scenario(w, p)
	# Warm-up: follow the scenario's path (streaming, shader compiles).
	var t0: int = Time.get_ticks_usec()
	while float(Time.get_ticks_usec() - t0) / 1e6 < warmup_s:
		await process_frame
		if not _alive():
			await _fail("core failed during warm-up: %s" % game.error_text)
			return
		_drive(w, p, float(Time.get_ticks_usec() - t0) / 1e6, 0.0)
	if ab_configs != "":
		await _gpu_ab(w, p)
		return
	# Snapshot before the window (out-of-window work: ps / sysctl / stats).
	var stats0: Dictionary = await _fresh_stats(w)
	var rss0: Dictionary = _rss()
	var load0: String = _load_avg()
	var chunks0: int = game.client.stat_chunks
	var bytes0: int = game.client.stat_bytes
	var applied0: int = w.stat_chunks_applied
	var decode0: float = game.client.stat_decode_worker_ms
	var terrain_loaded0: int = w.terrain.loaded_keys().size()
	var destroyed: Dictionary = {}
	if scenario == "destruction_stress":
		destroyed = _collapse(w, p)
	if pprof_addr != "" and pprof_out != "":
		DirAccess.make_dir_recursive_absolute(pprof_out)
		var secs: int = mini(30, int(measure_s))
		OS.create_process("curl", PackedStringArray(["-s", "-o", pprof_out.path_join("cpu.pprof"), "http://%s/debug/pprof/profile?seconds=%d" % [pprof_addr, secs]]))
	# Measurement window.
	var frame_ms := PackedFloat32Array()
	var pump := PackedFloat32Array()
	var apply := PackedFloat32Array()
	var tcommit := PackedFloat32Array()
	var bcommit := PackedFloat32Array()
	var draws := PackedFloat32Array()
	var prims := PackedFloat32Array()
	var phys_active := PackedFloat32Array()
	var timeline: Array = []
	var t_tl: float = -1.0
	var bodies_awake_max: int = 0
	var drain_budget: float = game.client.drain_budget_ms
	var apply_budget: float = w.apply_budget_ms
	var pump_over: int = 0
	var apply_over: int = 0
	ground_missing_frames = 0
	npc_batches = 0
	npc_max = 0
	npc_sum = 0
	var tw0: float = warmup_s
	game.client.stat_dispatch_max_ms.clear()
	w.stat_apply_section_max_ms.clear()
	# Main-thread time per system (FrameProbe), engine process / physics time,
	# viewport render CPU / GPU time and people counts, per frame.
	var vp_rid: RID = root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp_rid, true)
	FrameProbe.set_enabled(true)
	var probe: Dictionary = {}      # label -> PackedFloat32Array (ms per frame)
	var probe_counts: Dictionary = {}   # label -> PackedFloat32Array
	var r_cpu := PackedFloat32Array()
	var iterations_undrawn: int = 0
	var iterations_unsteady: int = 0
	var drawn_prev: bool = false
	var steady_s: float = 0.0
	var ppl := PackedFloat32Array()
	var ppl_near := PackedFloat32Array()
	var ppl_crowd := PackedFloat32Array()
	# Main-loop phases from engine signals: physics (first physics_frame ->
	# process_frame), process (process_frame -> frame_pre_draw), draw
	# (frame_pre_draw -> frame_post_draw), and the rest (post_draw -> next
	# physics: swap / GPU wait / input).
	_ph = PackedInt64Array([0, 0, 0, 0, 0])
	var on_phys := func() -> void:
		if _ph[0] == 0:
			_ph[0] = Time.get_ticks_usec()
	var on_pre := func() -> void: _ph[2] = Time.get_ticks_usec()
	var on_post := func() -> void: _ph[3] = Time.get_ticks_usec()
	physics_frame.connect(on_phys)
	RenderingServer.frame_pre_draw.connect(on_pre)
	RenderingServer.frame_post_draw.connect(on_post)
	var ph_phys := PackedFloat32Array()
	var ph_proc := PackedFloat32Array()
	var ph_draw := PackedFloat32Array()
	var ph_wait := PackedFloat32Array()
	var prev_proc: int = 0
	var start: int = Time.get_ticks_usec()
	var last: int = start
	while true:
		await process_frame
		var tp: int = Time.get_ticks_usec()
		# Was the previous iteration drawn? macOS does not draw occluded windows
		# (another Space, a full-screen app on top): those iterations do no
		# rendering at all and are not frames. They are counted, not measured.
		var drawn: bool = prev_proc > 0 and _ph[2] > prev_proc and _ph[3] >= _ph[2]
		if drawn and drawn_prev:
			ph_proc.append((_ph[2] - prev_proc) * 0.001)
			ph_draw.append((_ph[3] - _ph[2]) * 0.001)
			var p0: int = _ph[0] if _ph[0] > _ph[3] else tp
			ph_wait.append((p0 - _ph[3]) * 0.001)
			ph_phys.append((tp - p0) * 0.001)
		prev_proc = tp
		_ph[0] = 0
		var now: int = Time.get_ticks_usec()
		var t: float = float(now - start) / 1e6
		if (not drawn_window and t > measure_s) or (drawn_window and (steady_s > measure_s or t > measure_s * 6.0)):
			break
		if not _alive():
			await _fail("core failed during measurement at %.1f s: %s" % [t, game.error_text])
			return
		var interval: float = float(now - last) * 0.001
		last = now
		# A frame drawn right after an undrawn iteration found an idle GPU: it
		# is not a steady-state frame either.
		var steady: bool = drawn and drawn_prev
		drawn_prev = drawn
		if not steady:
			iterations_undrawn += 0 if drawn else 1
			iterations_unsteady += 1 if drawn else 0
			FrameProbe.take()
			FrameProbe.take_counts()
			_drive(w, p, tw0 + t, t)
			continue
		frame_ms.append(interval)
		steady_s += interval * 0.001
		var nf: int = frame_ms.size()
		_probe_append(probe, FrameProbe.take(), nf, 0.001)
		_probe_append(probe_counts, FrameProbe.take_counts(), nf, 1.0)
		r_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp_rid) + RenderingServer.get_frame_setup_time_cpu())
		ppl.append(w.people.count())
		ppl_near.append(w.people.stat_near)
		ppl_crowd.append(w.people.stat_crowd)
		_drive(w, p, tw0 + t, t)
		pump.append(game.client.stat_pump_ms)
		apply.append(w.stat_apply_ms)
		if game.client.stat_pump_ms > drain_budget * 1.05:
			pump_over += 1
		if w.stat_apply_ms > apply_budget * 1.05:
			apply_over += 1
		tcommit.append(w.terrain.stats_last_commit_ms)
		bcommit.append(w.buildings.stat_last_commit_ms)
		draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		prims.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		phys_active.append(Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS))
		if t - t_tl >= TIMELINE_DT and (scenario == "destruction_stress" or int(t) % 5 == 0 and t - t_tl >= 5.0):
			t_tl = t
			var e: Dictionary = _body_counts(w)
			e["t"] = snappedf(t, 0.01)
			e["chunks_rx"] = game.client.stat_chunks - chunks0
			e["terrain_loaded"] = w.terrain.loaded_keys().size()
			bodies_awake_max = maxi(bodies_awake_max, int(e["awake_total"]))
			timeline.append(e)
	var dur: float = float(last - start) / 1e6
	physics_frame.disconnect(on_phys)
	RenderingServer.frame_pre_draw.disconnect(on_pre)
	RenderingServer.frame_post_draw.disconnect(on_post)
	if frames_out != "":
		probe[&"~phase_physics"] = _pad(ph_phys, frame_ms.size())
		probe[&"~phase_process"] = _pad(ph_proc, frame_ms.size())
		probe[&"~phase_draw"] = _pad(ph_draw, frame_ms.size())
		probe[&"~phase_wait"] = _pad(ph_wait, frame_ms.size())
		_write_frames_csv(frames_out, frame_ms, r_cpu, ppl, ppl_near, ppl_crowd, probe)
		for k: StringName in [&"~phase_physics", &"~phase_process", &"~phase_draw", &"~phase_wait"]:
			probe.erase(k)
	FrameProbe.set_enabled(false)
	RenderingServer.viewport_set_measure_render_time(vp_rid, false)
	# After the window: snapshot again.
	var rss1: Dictionary = _rss()
	var load1: String = _load_avg()
	var stats1: Dictionary = await _fresh_stats(w)
	if pprof_addr != "" and pprof_out != "":
		OS.execute("curl", PackedStringArray(["-s", "-o", pprof_out.path_join("heap.pprof"), "http://%s/debug/pprof/heap" % pprof_addr]))
	var fs: Dictionary = FrameStats.summarize(frame_ms)
	var sorted: PackedFloat32Array = frame_ms.duplicate()
	sorted.sort()
	var p999: float = FrameStats.percentile(sorted, 0.999)
	fs["p999_ms"] = p999
	fs["fps_01pct_low"] = 1000.0 / maxf(p999, 1e-6)
	# "1% low" as the average FPS over the slowest 1% / 0.1% of frames as well.
	fs["fps_1pct_low_avg"] = _low_avg_fps(sorted, 0.01)
	fs["fps_01pct_low_avg"] = _low_avg_fps(sorted, 0.001)
	var chunks: int = game.client.stat_chunks - chunks0
	var applied: int = w.stat_chunks_applied - applied0
	var occluded: bool = iterations_undrawn > int(0.02 * float(frame_ms.size() + iterations_undrawn)) and not drawn_window
	var l0: float = _load1(load0)
	var l1: float = _load1(load1)
	var res: Dictionary = {
		# A run is not representative when the machine was loaded or the window
		# was not drawn for more than 2 % of the main-loop iterations.
		"ok": true, "contended": maxf(l0, l1) > contended_load or occluded, "contended_threshold": contended_load,
		"window_occluded": occluded, "iterations_undrawn": iterations_undrawn, "frames_after_undrawn": iterations_unsteady, "frames_drawn": frame_ms.size(),
		"load_1m_start": l0, "load_1m_end": l1, "scenario": scenario, "preset": preset_name.capitalize(), "run": run_label,
		"timestamp": Time.get_datetime_string_from_system(true), "git_commit": _git_commit(),
		"transport": game.client.transport_name, "world_preset": _world_preset(), "seed": SEED,
		"resolution": [BenchUtil.render_resolution(root).x, BenchUtil.render_resolution(root).y], "window_size": [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y] if DisplayServer.get_name() != "headless" else [0, 0],
		"screen_scale": DisplayServer.screen_get_scale() if DisplayServer.get_name() != "headless" else 1.0,
		"vsync": DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED if DisplayServer.get_name() != "headless" else false,
		"headless": DisplayServer.get_name() == "headless",
		"renderer": "%s / %s" % [RenderingServer.get_current_rendering_method(), RenderingServer.get_current_rendering_driver_name()],
		"gpu": RenderingServer.get_video_adapter_name(),
		"upscaler": settings.UPSCALER_NAMES[settings.effective_upscaler()], "render_scale": settings.get_f("render_scale"),
		"terrain_radius_m": settings.get_f("terrain_radius"), "view_distance_m": settings.get_f("view_distance"),
		"anchor_world": [anchor[0], anchor[1], anchor[2]], "warmup_s": warmup_s, "measure_s": snappedf(dur, 0.001), "startup_ms": startup_ms, "speed_mps": speed,
		"load_avg": {"launch": load_start, "start": load0, "end": load1},
		"frame": fs,
		"drain_ms": _ms_summary(pump), "apply_ms": _ms_summary(apply),
		"dispatch_max_ms_by_type": game.client.stat_dispatch_max_ms,
		"apply_section_max_ms": w.stat_apply_section_max_ms,
		"drain_budget_ms": drain_budget, "apply_budget_ms": apply_budget,
		"drain_budget_use_avg": _avg(pump) / maxf(drain_budget, 1e-6), "apply_budget_use_avg": _avg(apply) / maxf(apply_budget, 1e-6),
		"drain_over_budget_frames": pump_over, "apply_over_budget_frames": apply_over,
		"terrain_commit_ms": _ms_summary(tcommit), "building_commit_ms": _ms_summary(bcommit),
		"chunks_received": chunks, "chunks_per_s": float(chunks) / maxf(dur, 1e-3),
		"chunks_applied": applied, "chunks_applied_per_s": float(applied) / maxf(dur, 1e-3),
		"mb_received": float(game.client.stat_bytes - bytes0) / 1048576.0,
		"decode_worker_ms": game.client.stat_decode_worker_ms - decode0,
		"terrain_chunks_loaded": {"start": terrain_loaded0, "end": w.terrain.loaded_keys().size()},
		"frames_without_ground_under_viewer": ground_missing_frames,
		"core": {"start": _core_subset(stats0), "end": _core_subset(stats1)},
		"rss_mb": {"start": rss0, "end": rss1},
		"godot": {
			"static_mem_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
			"static_mem_max_mb": Performance.get_monitor(Performance.MEMORY_STATIC_MAX) / 1048576.0,
			"vram_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
			"texture_mem_mb": Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0,
			"buffer_mem_mb": Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0,
			"draw_calls_avg": _avg(draws), "draw_calls_max": _maxf(draws),
			"primitives_avg": _avg(prims), "primitives_max": _maxf(prims),
			"objects_in_frame": Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
			"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
			# Performance.PHYSICS_3D_ACTIVE_OBJECTS (reads 0 with Jolt in 4.5) and own counts of the game's rigid bodies.
			"physics_active_avg": _avg(phys_active), "physics_active_max": _maxf(phys_active),
			"bodies_awake_max": bodies_awake_max, "bodies_end": _body_counts(w),
			"physics_islands": Performance.get_monitor(Performance.PHYSICS_3D_ISLAND_COUNT),
		},
		"world": w.summary(),
		"npc": {"batches": npc_batches, "max_people_in_batch": npc_max, "avg_people_per_batch": float(npc_sum) / maxf(npc_batches, 1),
			"rendered": true, "people_avg": _avg(ppl), "people_max": _maxf(ppl), "near_rigs_avg": _avg(ppl_near), "near_rigs_max": _maxf(ppl_near),
			"crowd_avg": _avg(ppl_crowd), "crowd_max": _maxf(ppl_crowd)},
		# Main thread per frame: engine totals (Godot's own monitors, ms) and the
		# game's systems (FrameProbe labels "<script>.proc" / ".phys", ms).
		"main_thread": {"phase_physics_ms": _ms_summary(ph_phys), "phase_process_ms": _ms_summary(ph_proc), "phase_draw_ms": _ms_summary(ph_draw), "phase_wait_ms": _ms_summary(ph_wait),
			"render_cpu_ms": _ms_summary(r_cpu),
			"systems_ms": _probe_summary(probe), "counts": _probe_summary(probe_counts)},
		"timeline": timeline,
		"notes": notes,
	}
	if scenario == "destruction_stress":
		res["destruction"] = destroyed
		res["destruction"]["debris_spawned_total"] = w.debris.stat_spawned
		res["destruction"]["debris_settled_reports"] = w.debris.stat_settled_reports
		res["destruction"]["debris_forced_settles"] = w.debris.stat_forced
		res["destruction"]["debris_cap"] = w.debris.max_active
	if scenario == "neighbourhood_walk":
		res["walk"] = {"distance_in_window_m": dur * speed, "route_points": walk.size(), "route_length_m": walk.core_length_m, "path_length_m": walk.length_m, "failed_legs": walk.failed_legs}
	if scenario == "weather_night" and w.last_env != null:
		res["env"] = {"time_of_day_h": w.last_env.time_of_day_h, "sun_dir_y": w.last_env.sun_dir.y, "rain": w.last_env.rain, "cloud_cover": w.last_env.cloud_cover,
			"lightning": w.last_env.lightning, "streetlights_on": w.furniture.lights_on}
	_write(res)
	print("BENCH_RESULT " + JSON.stringify(res))
	await game._shutdown()
	quit(0)


# --- in-process A/B profiler -------------------------------------------------------------

## Frame cost per configuration with everything else fixed: at each viewpoint
## (a path distance, camera held still) every configuration is applied in
## turn for an untimed warm-up, then [member ab_reps] interleaved rounds
## (A B C, B C A, C A B) so slow drifts
## (thermals, other GPU clients) hit every configuration alike; each segment
## settles 0.6 s, then records 2.5 s of steady drawn frames. Writes
## {"ab": {config: {median_ms, segments: [...]}}} and quits. Windowed only:
## the frame time of a GPU-bound frame is the GPU's (Metal has no timestamps
## in Godot 4.5).
func _gpu_ab(w: SimWorld, p: PlayerController) -> void:
	var configs: Array = []   # [name, {key: value}]
	configs.append(["base", {}])
	for part: String in ab_configs.split("/", false):
		var nm: String = part.get_slice("=", 0)
		var kv: Dictionary = {}
		for item: String in part.substr(nm.length() + 1).split(",", false):
			var parsed: Variant = JSON.parse_string(item.get_slice(":", 1))
			kv[item.get_slice(":", 0)] = parsed if parsed != null else item.get_slice(":", 1)
		configs.append([nm, kv])
	# Generate every compared generation's meshes before any segment is timed.
	for lv: int in [1, 2, 3]:
		if ab_configs.contains("-crowns%d" % lv) or (lv == crowns_base and ab_configs.contains("-crowns:")):
			_swap_crowns(w, lv)
			_swap_crowns(w, 0)
	var views: PackedStringArray = ab_views.split(",", false)
	var res: Dictionary = {}
	for c: Array in configs:
		res[c[0]] = []
	var load0: String = _load_avg()
	var on_post := func() -> void: _ph[3] = Time.get_ticks_usec()
	_ph = PackedInt64Array([0, 0, 0, 0, 0])
	RenderingServer.frame_post_draw.connect(on_post)
	var changes := BenchUtil.ABChanges.new()
	var on_chunk: Callable = changes.on_chunk.bind(w.props._owner)
	game.client.chunk_data.connect(on_chunk)
	game.client.chunk_drop.connect(changes.on_drop)
	var problem: String = await _sample_ab(w, p, configs, views, res, changes)
	game.client.chunk_drop.disconnect(changes.on_drop)
	game.client.chunk_data.disconnect(on_chunk)
	RenderingServer.frame_post_draw.disconnect(on_post)
	var load1: String = _load_avg()
	var result: Dictionary = BenchUtil.ab_status(res, views.size() * ab_reps, _load1(load0), _load1(load1), contended_load, changes.warmup_undrawn)
	if problem != "":
		result["ok"] = false
	var out: Dictionary = {}
	result.merge({"scenario": scenario, "preset": preset_name, "ab": out, "veg_tiers": _veg_tier_stats(w), "load_avg": load1,
		"timestamp": Time.get_datetime_string_from_system(true), "git_commit": _git_commit()})
	# Keep the raw evidence on failure. Dropping a missing segment from the
	# summary would compare different sets of viewpoints or rounds.
	for c: Array in configs:
		var segs: Array = res[c[0]]
		out[c[0]] = {"settings": c[1], "segments": segs}
		if not result["ok"]:
			continue
		var rel := PackedFloat32Array()
		var abs_ms := PackedFloat32Array()
		for k: int in segs.size():
			var b: Dictionary = (res["base"] as Array)[k]
			var m: float = float(segs[k]["median_ms"])
			rel.append(m / float(b["median_ms"]))
			abs_ms.append(m)
		rel.sort()
		abs_ms.sort()
		out[c[0]]["median_ms"] = FrameStats.percentile(abs_ms, 0.5)
		out[c[0]]["rel_to_base"] = FrameStats.percentile(rel, 0.5)
		print("AB %-14s %7.2f ms  x%.3f" % [c[0], out[c[0]]["median_ms"], out[c[0]]["rel_to_base"]])
	if not result["ok"]:
		result["error"] = problem if problem != "" else "incomplete A/B run: missing steady drawn frames"
		print("BENCH_FAIL %s %s: %s" % [scenario, preset_name, result["error"]])
	_write(result)
	if result["ok"] and shots_dir != "":
		await _veg_shots(w)
	await game._shutdown()
	quit(0 if result["ok"] else 1)


func _sample_ab(w: SimWorld, p: PlayerController, configs: Array, views: PackedStringArray, res: Dictionary, changes: BenchUtil.ABChanges) -> String:
	var base_values: Dictionary = settings.values.duplicate()
	for vd: String in views:
		# Stream and settle at the viewpoint.
		var d: float = float(vd)
		var t_view: float = d / maxf(speed, 0.1)
		var view := BenchUtil.ABView.new()
		var started: int = Time.get_ticks_msec()
		var frames: int = 0
		while true:
			# The flythrough limits descent to 0.16 m per frame. A fixed
			# viewpoint must start at its target height even after a big drop.
			alt_smooth = NAN
			var missing: int = ground_missing_frames
			_drive(w, p, t_view, 0.0)
			await process_frame
			if not _alive():
				return "core disconnected while settling at %s m" % vd
			frames += 1
			var ready: bool = frames > 240 - BenchUtil.ABView.IDLE_FRAMES and missing == ground_missing_frames \
				and BenchUtil.ABView.stream_idle(w.core_stats, game.client.stat_inbox) and not _pending_builds(w)
			if view.observe(w.stat_chunks_applied, ready) and frames >= 240:
				break
			if Time.get_ticks_msec() - started > 60000:
				return "world did not settle at %s m (loaded %s of %s, queued %s, running %s, bulk %s, inbox %d)" % [
					vd, w.core_stats.get("chunks_loaded"), w.core_stats.get("chunks_tracked"), w.core_stats.get("queue_depth"),
					w.core_stats.get("jobs_running"), w.core_stats.get("outbox_bulk"), game.client.stat_inbox]
		var settled: int = changes.scene_changes
		# New MultiMeshes arrive at every viewpoint. Exercise all swaps and
		# restores here so the first base sample has also seen a restore.
		for rep: int in range(-1, ab_reps):
			var warmup: bool = rep < 0
			# Sample between rounds, outside both the settle and timing intervals.
			var round_load: float = -1.0 if warmup else _load1(_load_avg())
			for index: int in BenchUtil.ab_order(configs.size(), rep):
				var c: Array = configs[index]
				var props_before: int = changes.prop_updates
				if not _apply_ab(w, base_values, c[1], true):
					_apply_ab(w, base_values, c[1], false)
					return "no crown meshes swapped during %s at %s m" % [c[0], vd]
				var ms := PackedFloat32Array()
				var t0: int = Time.get_ticks_usec()
				var last: int = 0
				var prev_draw: int = 0
				var undrawn: int = 0
				while true:
					_drive(w, p, t_view, 0.0)
					await process_frame
					var now: int = Time.get_ticks_usec()
					if not _alive() or changes.scene_changes != settled:
						_apply_ab(w, base_values, c[1], false)
						if not _alive():
							return "core disconnected during %s at %s m" % [c[0], vd]
						return "%d late scene changes during %s at %s m" % [changes.scene_changes - settled, c[0], vd]
					var drew: bool = _ph[3] > last and last > 0
					if last > 0 and not drew:
						undrawn += 1
						if warmup:
							changes.warmup_undrawn += 1
					if drew and prev_draw > 0 and now - t0 > 600000:
						if warmup:
							break
						ms.append((now - last) * 0.001)
					prev_draw = 1 if drew else 0
					last = now
					if ms.size() > 0 and now - t0 > 3100000 or now - t0 > 15000000:
						break
				_apply_ab(w, base_values, c[1], false)
				if warmup:
					if prev_draw == 0:
						return "window covered while warming %s at %s m" % [c[0], vd]
					continue
				var sorted: PackedFloat32Array = ms.duplicate()
				sorted.sort()
				(res[c[0]] as Array).append({"view_m": d, "rep": rep, "frames": ms.size(), "iterations_undrawn": undrawn,
					"prop_updates": changes.prop_updates - props_before, "load_1m_round": round_load,
					"median_ms": FrameStats.percentile(sorted, 0.5) if not sorted.is_empty() else -1.0,
					"draws": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), "prims": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)})
				if ms.is_empty():
					return "no steady drawn frames during %s at %s m" % [c[0], vd]
	return ""


## Vegetation MultiMesh instances and instance counts per render tier.
static func _veg_tier_stats(w: SimWorld) -> Dictionary:
	var names: PackedStringArray = ["impostor", "grass", "lod0", "lod1", "shadow_near", "shadow_proxy"]
	var out: Dictionary = {}
	for k: Vector2i in w.vegetation._chunks:
		var c: Variant = w.vegetation._chunks[k]
		for i: int in c.tiers.size():
			var nm: String = names[c.tiers[i]]
			var e: Array = out.get(nm, [0, 0])
			e[0] += 1
			e[1] += c.counts[i]
			out[nm] = e
	print("VEG tiers [multimeshes, instances]: %s" % out)
	return out


func _apply_ab(w: SimWorld, base_values: Dictionary, kv: Dictionary, on: bool) -> bool:
	var touched_settings: bool = false
	for k: String in kv:
		if k.begins_with("-"):
			if not _toggle(w, k.substr(1), not on):
				return false
		elif settings.values.has(k):
			settings.values[k] = kv[k] if on else base_values[k]
			touched_settings = true
	if touched_settings:
		_apply_render_only(w)
	return true


## Settings.apply() without its `changed` signal: vegetation, grass and
## people rebuild on `changed`, which would put streaming work into the
## segments. Only rendering state (viewport, shadows, environment, sun, sky).
func _apply_render_only(w: SimWorld) -> void:
	settings.apply_to_viewport(root)
	RenderingServer.directional_shadow_atlas_set_size(settings.get_i("shadow_size"), true)
	RenderingServer.directional_soft_shadow_filter_set_quality(settings.get_i("shadow_filter") as RenderingServer.ShadowQuality)
	RenderingServer.positional_soft_shadow_filter_set_quality(clampi(settings.get_i("shadow_filter") - 1, 0, 5) as RenderingServer.ShadowQuality)
	RenderingServer.environment_set_ssao_quality(settings.get_i("ssao_quality") as RenderingServer.EnvironmentSSAOQuality, settings.get_i("ssao_quality") < 3, 0.5, 2, 50.0, 300.0)
	RenderingServer.environment_set_ssil_quality(settings.get_i("ssao_quality") as RenderingServer.EnvironmentSSILQuality, settings.get_i("ssao_quality") < 3, 0.5, 4, 50.0, 300.0)
	var fv: int = settings.get_i("fog_volume_size")
	RenderingServer.environment_set_volumetric_fog_volume_size(fv, fv)
	w.env._on_settings_changed()


## Diagnosis toggles (hide RenderingServer instances or switch their shadows).
## devtools/veg_capture.gd's shots of this world (see [member shots_dir]).
func _veg_shots(w: SimWorld) -> void:
	DirAccess.make_dir_recursive_absolute(shots_dir)
	var cam := Camera3D.new()
	cam.far = 6000.0
	cam.fov = 70.0
	game.add_child(cam)
	cam.make_current()
	game.ui.hud.visible = false
	w.viewer = cam
	var sp: Vector3 = w.world_to_local(w.spawn_world[0], w.spawn_world[1], w.spawn_world[2])
	game.env_controller.env_control({"weather": "clear", "set_day_of_year": 172.0, "set_time_of_day_h": 10.5})
	game.env_controller.env_control({"time_scale": 120.0})
	for i: int in 90:
		await process_frame
	game.env_controller.env_control({"time_scale": 1.0})
	game.env_controller.env_control({"set_time_of_day_h": 10.5})
	for i: int in 30:
		await process_frame
	cam.global_position = sp + Vector3(0, 2, 0)
	await _shots_settle(w)
	var trees: Array = VegShots.trees(w)
	var cams: Array = VegShots.forest_cameras(w, sp, trees, VegShots.grid(trees)) if _world_preset() == "forest" else [VegShots.aerial_camera(w, sp)]
	for c: Array in cams:
		cam.global_position = c[1]
		cam.look_at(c[2])
		await _shots_settle(w)
		for i: int in 90:
			await process_frame
		var img: Image = await BenchUtil.capture(self)
		if img == null:
			print("SHOT FAILED %s: no frame drawn (window covered)" % c[0])
			continue
		BenchUtil.save_image(img, shots_dir.path_join("%s.jpg" % c[0]), 1280)
		print("saved %s pos=%s at=%s fps=%d" % [c[0], c[1], c[2], Engine.get_frames_per_second()])


static func _pending_builds(w: SimWorld) -> bool:
	return w.terrain.pending_count() > 0 or w.buildings.pending_count() > 0 or not w._queue.is_empty() or w.vegetation.pending_builds() > 0


func _shots_settle(w: SimWorld) -> void:
	var t0: int = Time.get_ticks_msec()
	var frames: int = 0
	while frames < 90 or (_pending_builds(w) and Time.get_ticks_msec() - t0 < 40000):
		await process_frame
		frames += 1


var _crown_maps: Dictionary = {}      # generation -> {mesh RID of the running build -> that generation's mesh RID}
var _legacy_libs: Dictionary = {}     # generation -> Array[VegetationSpecies] (kept alive)


## Swaps every vegetation MultiMesh to an earlier generation's meshes of the
## same species, variant and LOD ([param level] = VegetationMeshGen.legacy:
## 1 = main 2b85abd, 2 = 02bea1f, 3 = 13ceae0), or back to the running build's
## (0). Each generation's library is generated on first use.
func _swap_crowns(w: SimWorld, level: int) -> int:
	if level > 0 and not _crown_maps.has(level):
		VegetationMeshGen.legacy = level
		var lib: Array[VegetationSpecies] = VegetationLibrary.create_default()
		VegetationMeshGen.legacy = 0
		_legacy_libs[level] = lib
		var map: Dictionary = {}
		var groups: Dictionary = {}
		for sid: int in w.vegetation.species:
			var s: VegetationSpecies = w.vegetation.species[sid]
			groups[s.group] = s
		for gid: int in groups:
			var s: VegetationSpecies = groups[gid]
			if s.kind == VegetationMeshGen.KIND_GRASS or gid >= lib.size():
				continue
			var l: VegetationSpecies = lib[gid]
			w.vegetation._apply_crown(l)
			for v: int in mini(s.variant_lods.size(), l.variant_lods.size()):
				for k: int in 2:
					map[((s.variant_lods[v] as Array)[k] as Mesh).get_rid()] = ((l.variant_lods[v] as Array)[k] as Mesh).get_rid()
			for k: int in mini(s.lods.size(), l.lods.size()):
				map[s.lods[k].get_rid()] = l.lods[k].get_rid()
			if s.shadow_near_mesh != null and l.shadow_near_mesh != null:
				map[s.shadow_near_mesh.get_rid()] = l.shadow_near_mesh.get_rid()
			if s.shadow_mesh != null and l.shadow_mesh != null:
				map[s.shadow_mesh.get_rid()] = l.shadow_mesh.get_rid()
		_crown_maps[level] = map
		notes.append("crowns A/B: generation %d, %d meshes mapped" % [level, map.size()])
	var m: Dictionary = _crown_maps.get(level, {})
	var swapped: int = 0
	for key: Vector2i in w.vegetation._chunks:
		var c: Variant = w.vegetation._chunks[key]
		for mm: RID in c.mesh_of:
			var orig: RID = c.mesh_of[mm]
			if level > 0 and not m.has(orig):
				continue
			RenderingServer.multimesh_set_mesh(mm, m.get(orig, orig))
			swapped += 1
	if level > 0:
		print("CROWNS generation %d: %d multimeshes" % [level, swapped])
	return swapped


func _toggle(w: SimWorld, what: String, on: bool) -> bool:
	match what:
		"people":
			w.people.visible = on
			for inst: RID in w.people.crowd._inst:
				RenderingServer.instance_set_visible(inst, on)
		"grass":
			for k: Vector2i in w.grass._tiles:
				var t: Dictionary = w.grass._tiles[k]
				if t.has("inst"):
					RenderingServer.instance_set_visible(t["inst"], on)
		"veg", "veg_lod0", "veg_lod1", "veg_imp", "veg_grass", "veg_shadows", "veg_shadows_lod0", "veg_shadows_lod1":
			# Shadows of the LOD0 range: LOD0 casting itself or the shadows-only
			# LOD1 instance; of the LOD1 range: LOD1 casting or the crown proxy.
			var tier: int = ["veg_imp", "veg_grass", "veg_lod0", "veg_lod1"].find(what)
			for k: Vector2i in w.vegetation._chunks:
				var c: Variant = w.vegetation._chunks[k]
				for i: int in c.tiers.size():
					var t: int = c.tiers[i]
					var near_t: bool = t == VegetationSystem.TIER_LOD0 or t == VegetationSystem.TIER_SHADOW_NEAR
					var mid_t: bool = t == VegetationSystem.TIER_LOD1 or t == VegetationSystem.TIER_SHADOW_PROXY
					if what.begins_with("veg_shadows"):
						if (near_t and what != "veg_shadows_lod1") or (mid_t and what != "veg_shadows_lod0"):
							if t == VegetationSystem.TIER_SHADOW_NEAR or t == VegetationSystem.TIER_SHADOW_PROXY:
								RenderingServer.instance_set_visible(c.rids[i * 2], on)
							else:
								RenderingServer.instance_geometry_set_cast_shadows_setting(c.rids[i * 2], c.casts[i] if on else RenderingServer.SHADOW_CASTING_SETTING_OFF)
					elif what == "veg" or t == tier:
						RenderingServer.instance_set_visible(c.rids[i * 2], on)
		"crowns", "crowns1", "crowns2", "crowns3":
			# Off: an earlier generation's broadleaf crowns on the same instances
			# ("crowns": crowns_base; "crowns<n>": VegetationMeshGen.legacy n:
			# 1 = main 2b85abd, 2 = 02bea1f, 3 = 13ceae0), so new and old trees are
			# compared inside one process (A/B config "main=-crowns1:1").
			# Impostors stay the new bake.
			var lv: int = crowns_base if what == "crowns" else int(what.substr(6))
			return _swap_crowns(w, 0 if on else lv) > 0
		"veg_near_lod1_shadow":
			# Off: trees in the LOD0 range cast their own (LOD0) shadow instead
			# of the shadows-only LOD1 instance (what the near shadow costs).
			for k: Vector2i in w.vegetation._chunks:
				var c: Variant = w.vegetation._chunks[k]
				for i: int in c.tiers.size():
					if c.tiers[i] == VegetationSystem.TIER_SHADOW_NEAR:
						RenderingServer.instance_set_visible(c.rids[i * 2], on)
					elif c.tiers[i] == VegetationSystem.TIER_LOD0:
						RenderingServer.instance_geometry_set_cast_shadows_setting(c.rids[i * 2], c.casts[i] if on else RenderingServer.SHADOW_CASTING_SETTING_ON)
		"buildings", "interiors", "interior_shadows", "bld_shadows":
			for k: Vector2i in w.buildings._chunks:
				var c: Variant = w.buildings._chunks[k]
				for gi: int in c.instances.size():
					var interior: bool = (c.group_keys[gi] & BuildingSystem.INTERIOR_BIT) != 0
					var glass: bool = ((c.group_keys[gi] & (BuildingSystem.INTERIOR_BIT - 1)) / 1024) == BuildingSystem.GLASS
					if what == "buildings" or (what == "interiors" and interior):
						RenderingServer.instance_set_visible(c.instances[gi], on)
					elif not glass and ((what == "interior_shadows" and interior) or what == "bld_shadows"):
						RenderingServer.instance_geometry_set_cast_shadows_setting(c.instances[gi], RenderingServer.SHADOW_CASTING_SETTING_ON if on else RenderingServer.SHADOW_CASTING_SETTING_OFF)
		"terrain":
			for k: Vector2i in w.terrain._chunks:
				var c: Variant = w.terrain._chunks[k]
				if c.instance.is_valid():
					RenderingServer.instance_set_visible(c.instance, on)
		"furniture":
			for k: Variant in w.furniture._chunks:
				var c: Variant = w.furniture._chunks[k]
				for i: int in range(0, c.rids.size(), 2):
					RenderingServer.instance_set_visible(c.rids[i], on)
		"sun_shadows":
			w.env.sun.shadow_enabled = on
		"sky":
			w.env.environment.background_mode = Environment.BG_SKY if on else Environment.BG_COLOR
		_:
			notes.append("ab: unknown toggle %s" % what)
	return true


# --- scenarios -----------------------------------------------------------------------

func _world_preset() -> String:
	match scenario:
		"forest": return "forest"
		"unbounded_flythrough": return "continent"
	return "suburb"


func _setup_scenario(w: SimWorld, p: PlayerController) -> void:
	var sp: PackedFloat64Array = w.local_to_world(p.global_position)
	anchor = sp
	# Bounded worlds are centred on (0, 0): fly-throughs circle the world centre.
	var centre := PackedFloat64Array([0.0, sp[1], 0.0])
	var town: Array = [sp[0], sp[2]]
	var st: Variant = w.info.get("settlement")
	if st is Dictionary and (st as Dictionary).get("center") is Array:
		town = (st as Dictionary)["center"]
	match scenario:
		"suburb_flythrough":
			# Laps of a 700 m square around the centre of the 1 km world, 25-40 m above the spawn height, 40 m/s.
			anchor = centre
			speed = 40.0
			route = [Vector3(-350, 40, -350), Vector3(350, 40, -350), Vector3(350, 25, 350), Vector3(-350, 25, 350), Vector3(-350, 40, -350)]
			p.set_mode(PlayerController.CameraMode.FREE_FLIGHT)
		"forest":
			# A 1.2 km square around the centre of the 2 km forest, 18 m above the terrain, 25 m/s.
			anchor = centre
			speed = 25.0
			route = [Vector3(-600, 0, -600), Vector3(600, 0, -600), Vector3(600, 0, 600), Vector3(-600, 0, 600), Vector3(-600, 0, -600)]
			p.set_mode(PlayerController.CameraMode.FREE_FLIGHT)
		"weather_night":
			# Thunderstorm at 23:00, slow low flight over the neighbourhood (a 300 m
			# square around the settlement centre, 15 m above the spawn height, 15 m/s).
			anchor = PackedFloat64Array([float(town[0]), sp[1], float(town[1])])
			speed = 15.0
			route = [Vector3(-150, 15, -150), Vector3(150, 15, -150), Vector3(150, 15, 150), Vector3(-150, 15, 150), Vector3(-150, 15, -150)]
			p.set_mode(PlayerController.CameraMode.FREE_FLIGHT)
			game.env_controller.env_control({"set_time_of_day_h": 23.0, "weather": "storm", "time_scale": 1.0})
		"unbounded_flythrough":
			# Straight line (heading ~17 deg off +X) 70 m above the terrain at 120 m/s.
			speed = 120.0
			route = [Vector3.ZERO, Vector3(20000, 0, 6000)]
			p.set_mode(PlayerController.CameraMode.FREE_FLIGHT)
		"destruction_stress":
			# Hover 30 m from the centroid of the collapsed houses, looking at it.
			speed = 0.0
			p.set_mode(PlayerController.CameraMode.FREE_FLIGHT)
			var near: Array[SimBuilding] = _nearest_buildings(w, p.global_position, DESTROY_BUILDINGS)
			var c := Vector3.ZERO
			for b: SimBuilding in near:
				c += b.to_relative(Vector3.ZERO, w.origin.x, w.origin.y, w.origin.z)
			if not near.is_empty():
				c /= float(near.size())
			var cw: PackedFloat64Array = w.local_to_world(c)
			route = [Vector3(cw[0] - anchor[0], cw[1] - anchor[1], cw[2] - anchor[2])]
		"neighbourhood_walk":
			# First-person eye height along walkway routes from the core (GetRoute):
			# spawn -> the corners of a 240 m square around the settlement centre and
			# around it, jogging pace. Kinematic (position = f(time)), so every run
			# and every preset sees the same camera path.
			speed = p.run_speed
			p.set_mode(PlayerController.CameraMode.FREE_FLIGHT)
			walk = await WalkRoute.fetch(game.client, sp[0], sp[2], float(town[0]), float(town[1]), WALK_SQUARE_M)
			if walk.size() < 2:
				await _fail("no walkway route from the core (GetRoute)")
				return
			if walk.failed_legs > 0:
				notes.append("walk: %d legs without a route" % walk.failed_legs)
	route_len = 0.0
	for i: int in route.size() - 1:
		route_len += route[i].distance_to(route[i + 1])
	if walk != null:
		route_len = walk.length_m
	await process_frame


## Places the viewer for path time [param t] (seconds since warm-up start).
func _drive(w: SimWorld, p: PlayerController, t: float, _tm: float) -> void:
	match scenario:
		"neighbourhood_walk":
			_drive_walk(w, p, t)
			return
		"destruction_stress":
			var c: Vector3 = _local(w, route[0])
			var eye: Vector3 = c + Vector3(-22.0, 18.0, 22.0)
			_place(w, p, eye, (c + Vector3(0, 3, 0) - eye).normalized())
			return
	var d: float = fmod(t * speed, route_len) if route_len > 0.0 else 0.0
	var seg: int = 0
	while seg < route.size() - 2 and d > route[seg].distance_to(route[seg + 1]):
		d -= route[seg].distance_to(route[seg + 1])
		seg += 1
	var dir: Vector3 = (route[seg + 1] - route[seg]).normalized()
	var off: Vector3 = route[seg] + dir * minf(d, route[seg].distance_to(route[seg + 1]))
	var lp: Vector3 = _local(w, off)
	if scenario == "forest" or scenario == "unbounded_flythrough":
		var clear: float = 18.0 if scenario == "forest" else 70.0
		var g: float = w.terrain.height_at(lp.x, lp.z)
		if is_nan(alt_smooth):
			alt_smooth = (g + clear) if not is_nan(g) else (p.global_position.y)
		if not is_nan(g):
			alt_smooth = lerpf(alt_smooth, maxf(g + clear, alt_smooth - 2.0), 0.08)
			alt_smooth = maxf(alt_smooth, g + clear * 0.5)
		lp.y = alt_smooth
	var look: Vector3 = dir
	look.y = 0.0
	look = (look.normalized() + Vector3(0, -0.3, 0)).normalized()
	_place(w, p, lp, look)
	if is_nan(w.terrain.height_at(lp.x, lp.z)):
		ground_missing_frames += 1


func _drive_walk(w: SimWorld, p: PlayerController, t: float) -> void:
	var d: float = t * speed
	var e: PackedFloat64Array = walk.at(d)
	var ah: PackedFloat64Array = walk.at(d + 6.0)
	var eye: Vector3 = w.world_to_local(e[0], e[1] + WALK_EYE_M, e[2])
	var ahead: Vector3 = w.world_to_local(ah[0], ah[1] + WALK_EYE_M, ah[2])
	var look: Vector3 = Vector3(ahead.x - eye.x, 0.0, ahead.z - eye.z)
	if look.length() < 0.01:
		look = Vector3(0, 0, -1)
	look = (look.normalized() + Vector3(0, -0.06, 0)).normalized()
	_place(w, p, eye, look)
	if is_nan(w.terrain.height_at(eye.x, eye.z)):
		ground_missing_frames += 1


func _nearest_buildings(w: SimWorld, local_pos: Vector3, n: int) -> Array[SimBuilding]:
	var all: Array[SimBuilding] = w.buildings.buildings()
	all.sort_custom(func(a: SimBuilding, b: SimBuilding) -> bool:
		var pa: Vector3 = a.to_relative(Vector3.ZERO, w.origin.x, w.origin.y, w.origin.z)
		var pb: Vector3 = b.to_relative(Vector3.ZERO, w.origin.x, w.origin.y, w.origin.z)
		var da: float = Vector2(pa.x - local_pos.x, pa.z - local_pos.z).length()
		var db: float = Vector2(pb.x - local_pos.x, pb.z - local_pos.z).length()
		return da < db or (da == db and a.id < b.id))
	var out: Array[SimBuilding] = []
	for b: SimBuilding in all:
		if out.size() >= n:
			break
		out.append(b)
	return out


## Destroys every exterior ground-floor wall and every foundation piece of the
## N buildings nearest the spawn (as milestone_run.gd does for one house).
func _collapse(w: SimWorld, _p: PlayerController) -> Dictionary:
	var spawn_local: Vector3 = _local(w, Vector3.ZERO)
	var near: Array[SimBuilding] = _nearest_buildings(w, spawn_local, DESTROY_BUILDINGS)
	var walls: int = 0
	var found: int = 0
	var ids: Array = []
	for b: SimBuilding in near:
		ids.append(WorldConfig.u64_to_dec(b.id))
		var front: Vector3 = b.basis() * Vector3(0, 0, 1)
		for i: int in b.count():
			var k: int = b.kind(i)
			if k == SimBuilding.KIND_WALL and b.pos(i).y < 2.8 and not b.is_interior(i):
				if w.buildings.destroy_component(b.id, i, -front * 150.0):
					walls += 1
			elif k == SimBuilding.KIND_FOUNDATION:
				if w.buildings.destroy_component(b.id, i, Vector3.ZERO):
					found += 1
	return {"buildings": near.size(), "building_ids": ids, "walls_destroyed": walls, "foundations_destroyed": found}


func _place(_w: SimWorld, p: PlayerController, eye: Vector3, look: Vector3) -> void:
	p.yaw = atan2(-look.x, -look.z)
	p.pitch = asin(clampf(look.y, -1.0, 1.0))
	var body: Vector3 = eye - (p.eye_position() - p.global_position)
	p.teleport(body)


func _local(w: SimWorld, off: Vector3) -> Vector3:
	return w.world_to_local(anchor[0] + off.x, anchor[1] + off.y, anchor[2] + off.z)


func _on_game_child(n: Node) -> void:
	if n is SimClient and pprof_addr != "":
		(n as SimClient).ipc_extra_args = PackedStringArray(["--pprof", pprof_addr])
		notes.append("core profiled via --pprof %s (numbers include profiler overhead)" % pprof_addr)


func _on_npc(msg: Dictionary) -> void:
	var ids: PackedInt64Array = msg.get("ids", PackedInt64Array())
	npc_batches += 1
	npc_sum += ids.size()
	npc_max = maxi(npc_max, ids.size())


## Rigid bodies the game simulates: debris (detached components), temporary
## fragments and props; awake = not sleeping and not frozen.
static func _body_counts(w: SimWorld) -> Dictionary:
	var d_awake: int = 0
	var d_frozen: int = 0
	for k: String in w.debris._debris:
		var b: SimBody = w.debris._debris[k]
		if b.freeze:
			d_frozen += 1
		elif not b.sleeping:
			d_awake += 1
	var f_awake: int = 0
	for b: SimBody in w.debris._fragments:
		if not b.sleeping:
			f_awake += 1
	var p_awake: int = 0
	for id: Variant in w.props._props:
		var b: SimBody = w.props._props[id]
		if not b.sleeping and not b.freeze:
			p_awake += 1
	var n: int = w.debris.debris_count()
	return {"debris": n, "debris_awake": d_awake, "debris_sleeping": n - d_awake - d_frozen, "debris_frozen": d_frozen,
		"fragments": w.debris.fragment_count(), "fragments_awake": f_awake, "props": w.props.count(), "props_awake": p_awake,
		"awake_total": d_awake + f_awake + p_awake}


func _alive() -> bool:
	return game.error_text == "" and game.client != null and game.client.state == SimClient.State.READY


# --- measurements ----------------------------------------------------------------------

func _fresh_stats(w: SimWorld) -> Dictionary:
	var got: Array[bool] = [false]
	var cb := func(_j: String) -> void: got[0] = true
	game.client.stats_received.connect(cb, CONNECT_ONE_SHOT)
	game.client.get_stats()
	await _wait(func() -> bool: return got[0], 3000)
	if game.client.stats_received.is_connected(cb):
		game.client.stats_received.disconnect(cb)
	await process_frame
	return w.core_stats.duplicate(true)


static func _core_subset(s: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k: String in ["sim_time_s", "heap_bytes", "gc_cycles", "gc_pauses", "gc_pause_total_s", "goroutines", "frames_sent", "bytes_sent",
			"outbox_control", "outbox_bulk", "chunks_invalidated", "events_applied", "residents", "households", "active", "active_cap", "far"]:
		if s.has(k):
			out[k] = s[k]
	# Keep the rest of the (small) population / stream counters if present.
	for k: String in s:
		if not out.has(k) and typeof(s[k]) != TYPE_DICTIONARY and typeof(s[k]) != TYPE_ARRAY:
			out[k] = s[k]
	return out


## Resident set sizes (MiB) of the Godot process and the IPC core child.
func _rss() -> Dictionary:
	var out: Dictionary = {"godot": _rss_of(OS.get_process_id())}
	var tr: SimTransport = game.client.transport if game != null and game.client != null else null
	if tr is SimIpcTransport and (tr as SimIpcTransport).child_pid > 0:
		out["core"] = _rss_of((tr as SimIpcTransport).child_pid)
	else:
		out["core"] = -1.0   # native: the core lives inside the Godot process
	return out


static func _rss_of(pid: int) -> float:
	var o: Array = []
	if OS.get_name() == "Windows":
		return -1.0
	if OS.execute("ps", PackedStringArray(["-o", "rss=", "-p", str(pid)]), o) != 0 or o.is_empty():
		return -1.0
	return float(str(o[0]).strip_edges()) / 1024.0


static func _load_avg() -> String:
	var o: Array = []
	if OS.get_name() == "macOS" and OS.execute("sysctl", PackedStringArray(["-n", "vm.loadavg"]), o) == 0 and not o.is_empty():
		return str(o[0]).strip_edges().trim_prefix("{").trim_suffix("}").strip_edges()
	if OS.get_name() == "Linux":
		return FileAccess.get_file_as_string("/proc/loadavg").strip_edges()
	return ""


static func _load1(s: String) -> float:
	var f: String = s.strip_edges().get_slice(" ", 0)
	return f.to_float() if f.is_valid_float() else -1.0


static func _git_commit() -> String:
	var o: Array = []
	if OS.execute("git", PackedStringArray(["-C", ProjectSettings.globalize_path("res://"), "rev-parse", "--short=12", "HEAD"]), o) == 0 and not o.is_empty():
		return str(o[0]).strip_edges()
	return ""


## Stage-time summary (ms) without the FPS fields.
static func _ms_summary(a: PackedFloat32Array) -> Dictionary:
	var d: Dictionary = FrameStats.summarize(a)
	for k: String in ["avg_fps", "min_fps", "fps_1pct_low"]:
		d.erase(k)
	return d


static func _pad(a: PackedFloat32Array, n: int) -> PackedFloat32Array:
	var o := PackedFloat32Array()
	o.resize(n - a.size())
	o.append_array(a)
	return o


static func _write_frames_csv(path: String, frame_ms: PackedFloat32Array, r_cpu: PackedFloat32Array, ppl: PackedFloat32Array, near: PackedFloat32Array, crowd: PackedFloat32Array, probe: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	var keys: Array = probe.keys()
	keys.sort()
	var head: PackedStringArray = ["frame_ms", "render_cpu_ms", "people", "near", "crowd"]
	for k: Variant in keys:
		head.append(str(k))
	f.store_line(",".join(head))
	for i: int in frame_ms.size():
		var row: PackedStringArray = ["%.2f" % frame_ms[i], "%.2f" % r_cpu[i], str(int(ppl[i])), str(int(near[i])), str(int(crowd[i]))]
		for k: Variant in keys:
			row.append("%.2f" % (probe[k] as PackedFloat32Array)[i])
		f.store_line(",".join(row))
	f.close()


## Appends this frame's FrameProbe values (scaled) to per-label series of
## [param n] frames (labels absent in a frame read 0).
static func _probe_append(acc: Dictionary, frame: Dictionary, n: int, scale: float) -> void:
	for k: Variant in frame:
		if not acc.has(k):
			var a := PackedFloat32Array()
			a.resize(n - 1)
			acc[k] = a
	for k: Variant in acc:
		var a: PackedFloat32Array = acc[k]
		a.append(float(frame.get(k, 0)) * scale)
		acc[k] = a


## {label: {avg_ms, p50_ms, p95_ms, p99_ms, max_ms}} sorted by label.
static func _probe_summary(acc: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var keys: Array = acc.keys()
	keys.sort()
	for k: Variant in keys:
		var d: Dictionary = _ms_summary(acc[k])
		d.erase("frames")
		out[str(k)] = d
	return out


static func _avg(a: PackedFloat32Array) -> float:
	var s: float = 0.0
	for v: float in a:
		s += v
	return s / maxf(a.size(), 1)


static func _maxf(a: PackedFloat32Array) -> float:
	var m: float = 0.0
	for v: float in a:
		m = maxf(m, v)
	return m


## Average FPS over the slowest [param frac] of frames (ascending-sorted ms).
static func _low_avg_fps(sorted: PackedFloat32Array, frac: float) -> float:
	if sorted.is_empty():
		return 0.0
	var n: int = maxi(1, int(ceil(sorted.size() * frac)))
	var s: float = 0.0
	for i: int in n:
		s += sorted[sorted.size() - 1 - i]
	return 1000.0 / maxf(s / n, 1e-6)


func _write(d: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		push_error("cannot write %s" % out_path)
		return
	f.store_string(JSON.stringify(d, " ", false))
	f.close()


func _wait(pred: Callable, ms: int) -> bool:
	var t: int = Time.get_ticks_msec() + ms
	while not pred.call():
		if Time.get_ticks_msec() > t:
			return false
		await process_frame
	return true


## Temporary save root of this run (BenchUtil.isolate_saves), removed at exit.
var _saves_dir: String = ""


func _finalize() -> void:
	BenchUtil.cleanup_saves(_saves_dir)
