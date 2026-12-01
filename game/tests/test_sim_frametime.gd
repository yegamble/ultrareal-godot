extends TestCase
## Frame-time run: fly a scripted path across the 1 km² suburb at the Low
## preset while the core streams, and record frame-time percentiles plus the
## per-frame main-thread budget use (frame drain/dispatch, section apply,
## terrain commit, building commit). Fails only on gross stalls (a single
## frame > 250 ms). Prints `FRAMETIME {json}`. Duration: $ULTRAREAL_FRAMETIME_S
## (default 30 s of flight). Runs on both transports.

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
		frame_ms.append(float(now - last) * 0.001)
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
	var fs: Dictionary = FrameStats.summarize(frame_ms)
	var res: Dictionary = {
		"preset": "Low", "transport": transport, "duration_s": dur_s, "speed_mps": speed, "frames": frame_ms.size(),
		"headless": DisplayServer.get_name() == "headless",
		"frame_ms": fs, "pump_ms": FrameStats.summarize(pump), "apply_ms": FrameStats.summarize(apply),
		"terrain_commit_ms": FrameStats.summarize(tcommit), "building_commit_ms": FrameStats.summarize(bcommit),
		"chunks_received": h.client.stat_chunks - chunks0, "mb_received": float(h.client.stat_bytes - bytes0) / 1048576.0,
		"decode_worker_ms_total": h.client.stat_decode_worker_ms, "load_avg": _load_avg(),
		"world": w.summary(),
	}
	print("FRAMETIME " + JSON.stringify(res))
	check(float(fs.get("max_ms", 0.0)) < STALL_MS, "no frame over %.0f ms (max %.1f ms)" % [STALL_MS, float(fs.get("max_ms", 0.0))])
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
