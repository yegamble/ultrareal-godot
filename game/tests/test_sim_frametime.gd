extends TestCase
## Frame-time run: fly a scripted path across the 1 km² suburb at the Low
## preset while the core streams, and record frame-time percentiles plus the
## per-frame main-thread budget use (frame drain/dispatch, section apply,
## terrain commit, building commit, people). Prints `FRAMETIME {json}`.
## Duration: $ULTRAREAL_FRAMETIME_S (default 40 s of flight). Both transports.
##
## What it guards: the main thread never stalls while streaming.
## - The game's own streaming work (the sum of the sections above, each timed
##   inside the game) stays under [constant STALL_MS] in every frame, and the
##   budgeted sections stay within 4x their budget at p99.
## - Every wall-clock frame over STALL_MS fails, whichever code caused it,
##   unless the process was demonstrably not being scheduled ([StallDetector]:
##   a heartbeat thread that wakes every 2 ms was itself late by at least half
##   of the stall, and the game's own sections were not most of the frame).
##   The old check (any frame > 250 ms) failed whenever the shared machine
##   descheduled the process, which says nothing about the game.

const STALL_MS: float = 250.0


func test_ipc_frametime_suburb_flight() -> void:
	await _flight("ipc")


func test_native_frametime_suburb_flight() -> void:
	await _flight("native")


func _flight(transport: String) -> void:
	var why: String = SimHarness.unavailable(transport)
	if why != "" and skip(why):
		return
	var settings: Node = tree.root.get_node_or_null("Settings")
	var saved_preset: int = -1
	if settings != null:
		saved_preset = settings.get_i("preset")
		settings.apply_preset(0)   # Low
	var h := SimWorldHarness.new(self)
	var load_r: float = settings.get_f("terrain_radius") if settings != null else 384.0
	if not await h.start(transport, SimProto.MODE_CREATE, "", SimHarness.config_json("suburb", "7"), load_r):
		_restore(settings, saved_preset)
		return
	check(await h.settle(90000), "initial area streamed")
	var w: SimWorld = h.world
	var dur_s: float = float(OS.get_environment("ULTRAREAL_FRAMETIME_S")) if OS.get_environment("ULTRAREAL_FRAMETIME_S") != "" else 40.0
	# Path: laps around the suburb (760 m squares) 25-40 m above the spawn at
	# 30 m/s (a fast car / low flight); 40 s cover ~1.2 km.
	var c: Vector3 = h.local_spawn()
	var pts: Array[Vector3] = [c + Vector3(-380, 40, -380), c + Vector3(380, 40, -380), c + Vector3(380, 25, 380), c + Vector3(-380, 25, 380), c + Vector3(-380, 40, -380)]
	var total: float = 0.0
	for i: int in pts.size() - 1:
		total += pts[i].distance_to(pts[i + 1])
	var speed: float = 30.0
	var frame_ms := PackedFloat32Array()
	var pump := PackedFloat32Array()
	var apply := PackedFloat32Array()
	var tcommit := PackedFloat32Array()
	var bcommit := PackedFloat32Array()
	var people_ms := PackedFloat32Array()
	var own := PackedFloat32Array()
	var stalls: Array = []   # [frame ms, own ms, heartbeat late ms] of frames over STALL_MS
	var hb := StallDetector.new()
	hb.start()
	var t_start: int = Time.get_ticks_usec()
	var last: int = t_start
	var chunks0: int = h.client.stat_chunks
	var bytes0: int = h.client.stat_bytes
	h.client.stat_pump_ms_max = 0.0
	while true:
		await tree.process_frame
		var now: int = Time.get_ticks_usec()
		var t: float = float(now - t_start) / 1e6
		if t > dur_s:
			break
		var fms: float = float(now - last) * 0.001
		frame_ms.append(fms)
		last = now
		var d: float = fmod(t * speed, total)
		var seg: int = 0
		while seg < pts.size() - 2 and d > pts[seg].distance_to(pts[seg + 1]):
			d -= pts[seg].distance_to(pts[seg + 1])
			seg += 1
		var dir: Vector3 = (pts[seg + 1] - pts[seg]).normalized()
		h.viewer.global_position = pts[seg] + dir * minf(d, pts[seg].distance_to(pts[seg + 1]))
		h.viewer.look_at(h.viewer.global_position + dir + Vector3(0, -0.3, 0))
		pump.append(h.client.stat_pump_ms)
		apply.append(w.stat_apply_ms)
		tcommit.append(w.terrain.stats_last_commit_ms)
		bcommit.append(w.buildings.stat_last_commit_ms)
		people_ms.append(w.people.stat_update_ms)
		var o: float = h.client.stat_pump_ms + w.stat_apply_ms + w.terrain.stats_last_commit_ms + w.buildings.stat_last_commit_ms + w.people.stat_update_ms
		own.append(o)
		if fms > STALL_MS:
			stalls.append([snappedf(fms, 0.1), snappedf(o, 0.1), snappedf(hb.max_late_ms(now - int(fms * 1000.0), now), 0.1)])
	hb.stop()
	var fs: Dictionary = FrameStats.summarize(frame_ms)
	var res: Dictionary = {
		"preset": "Low", "transport": transport, "duration_s": dur_s, "speed_mps": speed, "frames": frame_ms.size(),
		"headless": DisplayServer.get_name() == "headless",
		"frame_ms": fs, "pump_ms": FrameStats.summarize(pump), "apply_ms": FrameStats.summarize(apply),
		"terrain_commit_ms": FrameStats.summarize(tcommit), "building_commit_ms": FrameStats.summarize(bcommit),
		"people_ms": FrameStats.summarize(people_ms), "own_main_thread_ms": FrameStats.summarize(own), "stalls": stalls,
		"chunks_received": h.client.stat_chunks - chunks0, "mb_received": float(h.client.stat_bytes - bytes0) / 1048576.0,
		"decode_worker_ms_total": h.client.stat_decode_worker_ms, "load_avg": _load_avg(),
		"world": w.summary(),
	}
	print("FRAMETIME " + JSON.stringify(res))
	var own_max: float = float((res["own_main_thread_ms"] as Dictionary).get("max_ms", 0.0))
	check(own_max < STALL_MS, "the game's own streaming work never stalls a frame: max %.1f ms (limit %.0f)" % [own_max, STALL_MS])
	var ours: Array = stalls.filter(func(st: Array) -> bool: return StallDetector.is_game_stall(float(st[0]), float(st[1]), float(st[2])))
	check(ours.is_empty(), "no frame over %.0f ms while the process was being scheduled ([frame ms, own ms, heartbeat late ms]: %s)" % [STALL_MS, str(ours)])
	if not stalls.is_empty():
		print("    frames over %.0f ms (load %s) [frame ms, own ms, heartbeat late ms]: %s" % [STALL_MS, res["load_avg"], str(stalls)])
	var budget: float = h.client.drain_budget_ms
	var pump_p99: float = float((res["pump_ms"] as Dictionary).get("p99_ms", 0.0))
	var apply_p99: float = float((res["apply_ms"] as Dictionary).get("p99_ms", 0.0))
	check(pump_p99 < budget * 4.0, "drain p99 %.1f ms within 4x its %.1f ms budget" % [pump_p99, budget])
	check(apply_p99 < w.apply_budget_ms * 4.0, "apply p99 %.1f ms within 4x its %.1f ms budget" % [apply_p99, w.apply_budget_ms])
	check(res["chunks_received"] > 50, "streamed while flying: %d chunks" % res["chunks_received"])
	await h.stop()
	_restore(settings, saved_preset)


func _restore(settings: Node, preset: int) -> void:
	if settings != null and preset >= 0:
		settings.apply_preset(preset)


static func _load_avg() -> String:
	var out: Array = []
	if OS.get_name() != "Windows" and OS.execute("uptime", PackedStringArray(), out) == 0 and not out.is_empty():
		var s: String = str(out[0]).strip_edges()
		var i: int = s.find("load average")
		return s.substr(i) if i >= 0 else s
	return ""
