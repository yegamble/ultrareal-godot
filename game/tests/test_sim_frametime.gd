extends TestCase
## Frame-time runs on the real core. Flight: fly a scripted path across the 1 km² suburb at the Low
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

# Sample the boundaries as well as the timed world sections. A pause
# outside a system callback otherwise has no attribution in the log.
class FrameTail extends Node:
	var process_end: int = 0
	var physics_start: int = 0
	var physics_end: int = 0
	var steps: int = 0
	var step_start: int = 0
	var callbacks_us := PackedInt64Array()
	var gaps_us := PackedInt64Array()
	var systems: Array[Dictionary] = []
	var previous: Dictionary = {}
	var debris: DebrisSystem
	var debris_counts: Array[Vector3i] = []

	# Name the counts only on retained frames. Vectors stringify as text.
	func debris_ticks() -> Array[Dictionary]:
		var ticks: Array[Dictionary] = []
		for v: Vector3i in debris_counts:
			ticks.append({"bodies": v.x, "fragments": v.y, "waiting": v.z})
		return ticks

	func _process(_delta: float) -> void:
		process_end = Time.get_ticks_usec()

	func physics_begin() -> void:
		step_start = Time.get_ticks_usec()
		if steps == 0:
			physics_start = step_start
			callbacks_us.clear()
			gaps_us.clear()
			systems.clear()
			debris_counts.clear()
			previous.clear()
		else:
			gaps_us.append(step_start - physics_end)
		# The callback can release fragments or wake queued bodies. Snapshot
		# before each tick without triggering active_count()'s lazy recount.
		if debris != null:
			debris_counts.append(Vector3i(debris.debris_count(), debris.fragment_count(), debris.waiting_count()))
		steps += 1

	func _physics_process(_delta: float) -> void:
		physics_end = Time.get_ticks_usec()
		callbacks_us.append(physics_end - step_start)
		if debris == null:
			return  # Flights time boundaries only, without enabling per-system probes.
		# FrameProbe accumulates until the next process frame. Difference
		# successive totals to isolate each catch-up tick without draining it.
		var tick: Dictionary = {}
		for label: StringName in FrameProbe.frame:
			if not String(label).ends_with(".phys"):
				continue
			var total: int = FrameProbe.frame[label]
			tick[label] = total - int(previous.get(label, 0))
			previous[label] = total
		systems.append(tick)

	# Process signals bracket one variable update and zero or more fixed ticks.
	# Copy the intervals only when retaining a frame. Later ticks reuse both arrays.
	func boundaries(last: int, now: int) -> Dictionary:
		var fixed := steps > 0 and physics_start >= process_end and physics_end >= physics_start
		var start := physics_start if fixed else now
		var end := physics_end if fixed else now
		return {
			"frame_ms": (now - last) * 0.001, "process_ms": (process_end - last) * 0.001,
			"between_ms": (start - process_end) * 0.001, "physics_ms": (end - start) * 0.001,
			"after_physics_ms": (now - end) * 0.001, "has_physics": fixed,
			"physics_steps": steps if fixed else 0,
			"physics_callbacks_us": callbacks_us.duplicate() if fixed else PackedInt64Array(),
			"physics_gaps_us": gaps_us.duplicate() if fixed else PackedInt64Array(),
		}


## Was 250 ms. CI (5 main runs, 2026-12-26, headless Linux runner): every
## flight and walk frame p99 <= 7.4 ms, max <= 12.7 ms, the game's own work max
## <= 5.1 ms. 100 ms keeps ~8x margin over the CI worst frame and stays above
## the M2 verifier's loaded headless max (73.5 ms); descheduled frames are still
## excused by [StallDetector].
const STALL_MS: float = 100.0


func _frame_tail(debris: DebrisSystem = null) -> FrameTail:
	var tail := FrameTail.new()
	tail.debris = debris
	tail.process_priority = 100000
	tail.process_physics_priority = 100000
	add(tail)
	tree.physics_frame.connect(tail.physics_begin)
	return tail


func test_retained_frame_boundaries() -> void:
	var tail := FrameTail.new()
	tail.process_end = 3000
	tail.physics_start = 4000
	tail.physics_end = 9000
	tail.steps = 2
	tail.callbacks_us.append_array(PackedInt64Array([500, 750]))
	tail.gaps_us.append(3750)
	var peak := tail.boundaries(1000, 11000)
	tail.steps = 0
	tail.process_end = 14000
	var idle := tail.boundaries(11000, 15500)
	tail.callbacks_us.clear()
	tail.gaps_us.clear()
	tail.free()
	check_eq(peak.process_ms, 2.0, "time through the end of process")
	check_eq(peak.between_ms, 1.0, "time until first physics tick")
	check_eq(peak.physics_ms, 5.0, "physics span includes the gap")
	check_eq(peak.after_physics_ms, 2.0, "time after last tick")
	check_eq(peak.physics_callbacks_us, PackedInt64Array([500, 750]), "captured ticks survive reuse")
	check_eq(peak.physics_gaps_us, PackedInt64Array([3750]), "gap between catch-up ticks")
	check(not idle.has_physics and idle.physics_callbacks_us.is_empty() and idle.physics_gaps_us.is_empty(), "no stale ticks")
	check_eq(idle.between_ms, 1.5, "no ticks between process and next signal")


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
	var pending_stalls: Array = []   # [frame ms, own ms, frame end us]
	var tail := _frame_tail()
	var longest: Dictionary = {}
	var peak_us := -1
	var hb := StallDetector.new()
	check_eq(hb.start(), OK, "heartbeat started")
	var t_start: int = Time.get_ticks_usec()
	var last: int = t_start
	var chunks0: int = h.client.stat_chunks
	var bytes0: int = h.client.stat_bytes
	h.client.stat_pump_ms_max = 0.0
	# A frame that starts before the deadline belongs to the trace even
	# when a stall delays the next signal until after the deadline.
	var deadline := t_start + roundi(dur_s * 1e6)
	while last < deadline:
		await tree.process_frame
		var now: int = Time.get_ticks_usec()
		var t: float = float(now - t_start) / 1e6
		var fms: float = float(now - last) * 0.001
		frame_ms.append(fms)
		if now - last > peak_us:
			peak_us = now - last
			longest = tail.boundaries(last, now)
			longest.frame = frame_ms.size()
			longest.end_us = now
			longest.unix_ms = Time.get_unix_time_from_system() * 1000.0 - (Time.get_ticks_usec() - now) * 0.001
			longest.people_ms = w.people.stat_update_ms
			longest.pump_ms = h.client.stat_pump_ms
			longest.apply_ms = w.stat_apply_ms
			longest.terrain_ms = w.terrain.stats_last_commit_ms
			longest.building_ms = w.buildings.stat_last_commit_ms
		tail.steps = 0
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
			pending_stalls.append([fms, o, now])
	hb.stop()
	var stalls := _resolve_stalls(pending_stalls, hb)
	if not longest.is_empty():
		longest.heartbeat_late_ms = hb.max_late_ms(longest.end_us - peak_us, longest.end_us)
		check(minf(longest.process_ms, longest.between_ms) >= 0.0 and longest.after_physics_ms >= 0.0, "flight boundaries stay in the frame")
		var sum_ms: float = longest.process_ms + longest.between_ms + longest.physics_ms + longest.after_physics_ms
		check_near(sum_ms, longest.frame_ms, 0.001, "flight phases cover the longest frame")
	var fs: Dictionary = FrameStats.summarize(frame_ms)
	check_near(longest.get("frame_ms", -1.0), fs.get("max_ms", 0.0), 0.001, "flight trace retains the actual maximum")
	var res: Dictionary = {
		"preset": "Low", "transport": transport, "duration_s": dur_s, "measured_s": (last - t_start) / 1e6, "speed_mps": speed, "frames": frame_ms.size(),
		"headless": DisplayServer.get_name() == "headless",
		"frame_ms": fs, "longest": longest, "pump_ms": FrameStats.summarize(pump), "apply_ms": FrameStats.summarize(apply),
		"terrain_commit_ms": FrameStats.summarize(tcommit), "building_commit_ms": FrameStats.summarize(bcommit),
		"people_ms": FrameStats.summarize(people_ms), "own_main_thread_ms": FrameStats.summarize(own), "stalls": stalls,
		"chunks_received": h.client.stat_chunks - chunks0, "mb_received": float(h.client.stat_bytes - bytes0) / 1048576.0,
		"decode_worker_ms_total": h.client.stat_decode_worker_ms, "load_avg": _load_avg(),
		"world": w.summary(),
	}
	print("FRAMETIME " + JSON.stringify(res))
	check(last >= deadline, "include the final flight frame")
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


## Walk through the neighbourhood at the High preset (people, props,
## vegetation, grass, interiors within the detail radius) along walkway
## routes from the core (GetRoute, [WalkRoute]), 5.5 m/s at eye height.
## Headless CI cannot measure FPS; it guards the main thread instead: every
## per-frame callback of the world is timed ([FrameProbe]) and the sum, the
## systems that used to stall, and the operation counts stay within budgets
## (locally ~10x below them; CI runners are slower and shared).
func test_ipc_frametime_walk_people() -> void:
	await _walk("ipc")


func test_native_frametime_walk_people() -> void:
	await _walk("native")


func test_native_frametime_walk_laptop() -> void:
	await _walk("native", "Laptop")


# A peak can arrive after the 128 detailed frames or below the slow-frame
# threshold. Attach completed heartbeat sleeps to the same dictionaries
# that will be printed, without changing the bounded list or stall gate.
static func _walk_samples(slow: Array[Dictionary], peaks: Array[Dictionary], hb: StallDetector) -> Array[Dictionary]:
	var recorded := slow.duplicate()
	for peak: Dictionary in peaks:
		if not peak.is_empty():
			recorded.append(peak)
	for sample: Dictionary in recorded:
		if sample.has("end_us") and not sample.has("heartbeat_late_ms"):
			var end_us: int = sample.end_us
			sample.heartbeat_late_ms = hb.max_late_ms(end_us - roundi(sample.frame_ms * 1000.0), end_us)
	return recorded


# The game may resume before the heartbeat. Join its thread first, then
# check each over-budget frame against the delay inside its own bounds.
static func _resolve_stalls(pending: Array, hb: StallDetector) -> Array:
	var stalls: Array = []
	for entry: Array in pending:
		var ms: float = entry[0]
		var end: int = entry[2]
		var overlap := hb.max_late_ms(end - roundi(ms * 1000.0), end, true)
		stalls.append([snappedf(ms, 0.1), snappedf(entry[1], 0.1), snappedf(overlap, 0.1)])
	return stalls


func test_walk_heartbeat_across_adjacent_stalls() -> void:
	var hb := StallDetector.new()
	var pending := [[300.0, 2.0, 400000], [300.0, 2.0, 700000]]
	# One late wake at 410 ms. The second frame lost only its first 10 ms.
	hb._late = PackedInt64Array([410000, 320000])
	var resolved := _resolve_stalls(pending, hb)
	check_eq(resolved, [[300.0, 2.0, 300.0], [300.0, 2.0, 10.0]], "clip the same delay to each frame")
	check(StallDetector.is_game_stall(300.0, 2.0, resolved[1][2]), "neighbour still fails")
	check(StallDetector.is_game_stall(300.0, 200.0, resolved[0][2]), "own work still fails despite a full overlap")


func test_walk_heartbeat_after_trace_limit() -> void:
	var hb := StallDetector.new()
	# The second delayed wake is after the end of the longest frame.
	hb._late = PackedInt64Array([70000, 26000, 5300000, 64000])
	var slow: Array[Dictionary] = []
	for i: int in 128:
		slow.append({"end_us": 40000 * (i + 1), "frame_ms": 40.0})
	var longest := {"end_us": 5280000, "frame_ms": 160.0}
	var quiet := {"end_us": 5350000, "frame_ms": 14.0}
	_walk_samples(slow, [longest, quiet, {}, slow[1]], hb)
	check_eq(slow.size(), 128, "separate peaks do not expand the bounded trace")
	check_eq(slow[1].get("heartbeat_late_ms"), 26.0, "shared sample sees its own delay")
	check_eq(longest.get("heartbeat_late_ms"), 64.0, "late wake overlapped the longest frame")
	check_eq(quiet.get("heartbeat_late_ms"), 0.0, "a separate peak has no overlapping delay")


## Budgets of the walk guard (ms, headless main thread).
const WALK_OWN_P99_MS: float = 40.0
const WALK_SYSTEM_P99_MS: Dictionary = {&"people_system.proc": 12.0, &"grass_field.proc": 6.0, &"vegetation_system.proc": 25.0, &"building_system.proc": 25.0}
## A single people step longer than this was a GPU readback or a sync build.
const WALK_PEOPLE_MAX_MS: float = 60.0


# Discover labels on first use. Nested people timings still get recorded
# when requested, but never contribute twice to the world total.
class WalkTimings:
	const WORLD := 1
	const HISTORY := 2
	var labels: Dictionary[StringName, int] = {}
	var per: Dictionary[StringName, PackedFloat32Array] = {}

	func record(fr: Dictionary) -> float:
		var total := 0.0
		for k: StringName in fr:
			var flags: int = labels.get(k, -1)
			if flags == -1:
				flags = 0 if String(k).begins_with("people.") else WORLD
				if WALK_SYSTEM_P99_MS.has(k) or k == &"traffic.proc" or k == &"people.near_watch":
					flags |= HISTORY
					per[k] = PackedFloat32Array()
				labels[k] = flags
			if flags == 0:
				continue
			var ms: float = float(fr[k]) * 0.001
			if flags & WORLD:
				total += ms
			if flags & HISTORY:
				per[k].append(ms)
		return total


func test_crowd_timing_within_walk_frame() -> void:
	var counts := {&"crowd_slow_ordinal": 8, &"crowd_slow_hidden": 1, &"crowd_slow_start_us": 3025,
		&"crowd_slow_query": 1, &"crowd_slow_indoor": 0, &"crowd_slow_snap_us": 470,
		&"crowd_slow_drive_us": 500, &"crowd_slow_pose_us": 72, &"crowd_slow_prep_us": 2, &"crowd_slow_write_us": 4}
	check_eq(PeopleSystem.crowd_timing(counts, 3000), {"ordinal": 8, "was_hidden": true,
		"floor_query": true, "indoors": false, "snap_us": 470,
		"start_us": 25, "drive_us": 500, "pose_us": 72, "prep_us": 2, "write_us": 4}, "relative start and phase split")
	check(PeopleSystem.crowd_timing(counts, 3030).is_empty(), "resident predates retained frame")
	check(PeopleSystem.crowd_timing({}, 4000).is_empty(), "no stale interval")
	var probes := {&"people.crowd_max_write": 40}
	counts[&"crowd_write_ordinal"] = 3
	counts[&"crowd_uploads"] = 2
	counts[&"crowd_write_start_us"] = 3000
	counts[&"crowd_write_flags"] = CrowdRenderer.WRITE_BASIS | CrowdRenderer.WRITE_TILT
	check_eq(PeopleSystem.crowd_write_timing(probes, counts, 2950), {"ordinal": 3, "start_us": 50,
		"duration_us": 40, "basis": true, "look": false, "tilt": true, "frame_uploads": 2, "full": false},
		"longest write has its own interval and renderer path")
	check(PeopleSystem.crowd_write_timing(probes, counts, 3010).is_empty(), "write predates retained frame")
	check(PeopleSystem.crowd_write_timing(probes, {}, 2950).is_empty(), "missing write interval")


func test_dispatch_peak_tracks_the_drained_message() -> void:
	# The transport can be idle while an earlier reply leaves the inbox.
	var client := SimClient.new()
	client.transport = SimTransport.new()
	var item := SimClient.InboxItem.new()
	item.msg = {"type": SimProto.NPC_BATCH, "req": 0}
	client._inbox.append(item)
	var probing := FrameProbe.enabled
	FrameProbe.set_enabled(true)
	client._pump(0.0, true)
	var counts := FrameProbe.take_counts()
	client._pump(0.0, true)
	var empty := FrameProbe.take_counts()
	FrameProbe.set_enabled(probing)
	client.free()
	check_eq(counts[&"client_frames"], 0, "no new messages arrived")
	check_eq(counts.get(&"client_dispatched"), 1, "one queued message drained")
	check_eq(counts.get(&"client_slowest_type"), SimProto.NPC_BATCH, "identify the dispatched reply")
	check_eq(counts.get(&"client_slowest_us"), counts[&"client_dispatch_us"], "single dispatch covers the interval")
	check(not empty.has(&"client_slowest_type"), "an idle frame cannot inherit the last message")


func test_individual_drive_interval_keeps_its_own_support_and_snap() -> void:
	var probing := FrameProbe.enabled
	FrameProbe.set_enabled(true)
	PeopleSystem._record_drive(3060, 15, 1, false, true)
	PeopleSystem._record_drive(3190, 126, 2, true, false)
	PeopleSystem._record_drive(3430, 28, 3, false, true)
	var totals := FrameProbe.take()
	var counts := FrameProbe.take_counts()
	FrameProbe.set_enabled(probing)
	check_eq(totals[&"people.near_drive"], 169, "retain all preparation time")
	check_eq(PeopleSystem.drive_timing(counts, 3000), {"ordinal": 2, "start_us": 190, "duration_us": 126,
		"was_hidden": true, "floor_query": false}, "keep the matching snap and support lookup")
	check(PeopleSystem.drive_timing(counts, 3300).is_empty(), "reject a stale preparation")
	check(PeopleSystem.drive_timing({}, 3000).is_empty(), "no preparation without a detailed resident")


func test_individual_rig_interval_excludes_neighbours() -> void:
	var probing := FrameProbe.enabled
	FrameProbe.set_enabled(true)
	PeopleSystem._record_rig(3060, 15, 1)
	PeopleSystem._record_rig(3190, 126, 2)
	PeopleSystem._record_rig(3430, 28, 3)
	var totals := FrameProbe.take()
	var counts := FrameProbe.take_counts()
	FrameProbe.set_enabled(probing)
	check_eq(totals[&"people.near_rig"], 169, "retain all rig time")
	check_eq(PeopleSystem.rig_timing(counts, 3000), {"ordinal": 2, "start_us": 190, "duration_us": 126},
		"keep the start and duration of the same rig")
	check(PeopleSystem.rig_timing(counts, 3300).is_empty(), "reject a stale rig")
	check(PeopleSystem.rig_timing({}, 3000).is_empty(), "no interval without a detailed rig")


static func _pose_windows(parts: Dictionary, counts: Dictionary, frame_start: int) -> void:
	var upper := int(counts.get(&"upper_start_us", -1))
	if upper >= frame_start:
		parts["upper"] = {"start_us": upper - frame_start, "duration_us": int(counts.upper_max_us)}
	var gaze := int(counts.get(&"gaze_start_us", -1))
	if gaze >= frame_start:
		var spine := int(counts.spine_start_us)
		var eyes := int(counts.eyes_start_us)
		parts["aim"] = {"start_us": gaze - frame_start, "duration_us": spine - gaze}
		parts["spine"] = {"start_us": spine - frame_start, "duration_us": eyes - spine}
		parts["eyes"] = {"start_us": eyes - frame_start, "duration_us": gaze + int(counts.gaze_max_us) - eyes}
	var gap := int(counts.get(&"upper_leg_gap_start_us", -1))
	if gap >= frame_start:
		parts["upper_leg_gap"] = {"start_us": gap - frame_start, "duration_us": int(counts.upper_leg_gap_max_us)}
	parts["webbing_calls"] = int(counts.get(&"webbing_calls", 0))
	var webbing := int(counts.get(&"webbing_start_us", -1))
	if webbing >= frame_start:
		parts["webbing"] = {"start_us": webbing - frame_start, "duration_us": int(counts.webbing_max_us),
				"called": bool(counts.webbing_peak_called)}
	parts["guide_calls"] = int(counts.get(&"guide_calls", 0))
	var guide := int(counts.get(&"guide_start_us", -1))
	if guide >= frame_start:
		parts["guide"] = {"start_us": guide - frame_start, "duration_us": int(counts.guide_max_us),
				"called": bool(counts.guide_peak_called)}
	# The slowest transform need not belong to the slowest overall rig.
	var transform := int(counts.get(&"rig_transform_start_us", -1))
	if transform >= frame_start:
		parts["rig_transform"] = {"start_us": transform - frame_start,
				"duration_us": int(counts.rig_transform_max_us)}


func test_individual_pose_windows() -> void:
	var probing := FrameProbe.enabled
	FrameProbe.set_enabled(true)
	var start := FrameProbe.begin()
	var finish := FrameProbe.end(&"people.pose_balance", start)
	for offset: int in [12, 80, 156]:
		var elapsed := 60 if offset == 80 else 5
		FrameProbe.record_peak(&"people.pose_upper", 3000 + offset, 64 if offset == 12 else 25,
				&"upper_start_us", &"upper_max_us")
		FrameProbe.record_peak(&"people.upper_leg_gap", 3000 + offset - 10, 8 if offset == 156 else 1,
				&"upper_leg_gap_start_us", &"upper_leg_gap_max_us")
		if FrameProbe.record_peak(&"people.pose_guide", 3000 + offset, elapsed, &"guide_start_us", &"guide_max_us"):
			FrameProbe.counts[&"guide_peak_called"] = int(offset != 80)
	FrameProbe.count(&"guide_calls", 2)
	FrameProbe.counts.merge({&"webbing_calls": 1, &"webbing_peak_called": 0, &"webbing_start_us": 3032, &"webbing_max_us": 41})
	FrameProbe.record_peak(&"people.rig_transform", 3200, 21, &"rig_transform_start_us", &"rig_transform_max_us")
	var totals := FrameProbe.take()
	var counts := FrameProbe.take_counts()
	FrameProbe.set_enabled(probing)
	var parts := {}
	_pose_windows(parts, counts, 3000)
	check_eq(totals[&"people.pose_balance"], finish - start, "phase ends at the returned tick")
	check_eq(totals[&"people.pose_upper"], 114, "all upper steps contribute once")
	check_eq(parts.upper, {"start_us": 12, "duration_us": 64}, "slowest upper step independent of gaze and gaps")
	check_eq(totals[&"people.upper_leg_gap"], 10, "sum includes each probe gap")
	check_eq(parts.upper_leg_gap, {"start_us": 146, "duration_us": 8}, "longest gap independent of reach")
	check_eq(totals[&"people.pose_guide"], 70, "sum includes all three intervals")
	check_eq(parts.guide_calls, 2, "two real reaches")
	check_eq(parts.guide, {"start_us": 80, "duration_us": 60, "called": false}, "slowest reach check skipped")
	check_eq(parts.webbing, {"start_us": 32, "duration_us": 41, "called": false}, "slowest bag check skipped")
	check_eq(parts.webbing_calls, 1, "a different step had a bag")
	check_eq(parts.rig_transform, {"start_us": 200, "duration_us": 21}, "independent transform timing")
	counts.merge({&"gaze_start_us": 3222, &"spine_start_us": 3230, &"eyes_start_us": 3260, &"gaze_max_us": 40})
	_pose_windows(parts, counts, 3000)
	check_eq(parts.aim, {"start_us": 222, "duration_us": 8}, "head target and blink")
	check_eq(parts.spine, {"start_us": 230, "duration_us": 30}, "rotations only")
	check_eq(parts.eyes, {"start_us": 260, "duration_us": 2}, "attention and cheek")
	parts.clear()
	_pose_windows(parts, counts, 3400)
	check(not parts.has("upper"), "reject stale upper step")
	check(not parts.has("upper_leg_gap"), "reject stale gap")
	check(not parts.has("webbing"), "reject stale bag interval")
	check(not parts.has("spine"), "reject a previous step")
	check(not parts.has("guide") and not parts.has("rig_transform"), "reject stale windows")


func test_walk_timing_series() -> void:
	var timings := WalkTimings.new()
	var total := timings.record({&"people_system.proc": 2400, &"people.near_watch": 90, &"people.rank": 400, &"sim_client.proc": 120})
	check_near(total, 2.52, 0.000001, "count world systems once, excluding nested phases")
	check_eq(timings.record({}), 0.0, "empty frame has no world work")
	total = timings.record({&"traffic.proc": 150, &"people_system.proc": 0, &"people.near_watch": 50})
	check_near(total, 0.15, 0.000001, "discover labels appearing later")
	check_eq(timings.per.size(), 3, "store only requested series")
	check_eq(timings.per[&"people_system.proc"], PackedFloat32Array([2.4, 0.0]), "keep measured zeros and omit absent frames")
	check_eq(timings.per[&"people.near_watch"], PackedFloat32Array([0.09, 0.05]), "keep nested samples in order")
	check_eq(timings.per[&"traffic.proc"], PackedFloat32Array([0.15]), "late system starts at its first sample")


# Only retained samples need the breakdown. The queue's sections are
# already included in pending, which is itself inside sim_world.proc.
static func _world_sample(sample: Dictionary, cnt: Dictionary, frame_start: int, total: int) -> void:
	var phases := {}
	for label: StringName in [&"world_rebase_us", &"world_viewer_us", &"world_pending_us",
			&"world_horizon_us", &"world_interior_us", &"world_stats_us"]:
		var duration := int(cnt.get(label, 0))
		phases[label] = duration
		total -= duration
	phases["other"] = total
	var sections := {}
	var pending := int(phases.world_pending_us)
	for kind: String in SimWorld.APPLY_COUNTERS:
		var duration := int(cnt.get(SimWorld.APPLY_COUNTERS[kind], 0))
		sections[kind] = duration
		pending -= duration
	sections["sort_and_other"] = pending
	sample["sim_world_us"] = phases
	sample["apply_us"] = sections
	sample["sim_world_start_us"] = int(cnt.get(&"world_start_us", 0)) - frame_start
	# A missing request is distinct from one that took zero microseconds.
	# This duration is already inside world_stats_us.
	sample["stats_request_us"] = cnt.get(&"world_stats_request_us")
	sample["viewer_sent"] = bool(cnt.get(&"world_viewer_sent", 0))
	sample["chunk_queue"] = {"before": cnt.get(&"world_queue_before", 0), "after": cnt.get(&"world_queue_after", 0),
		"applied": cnt.get(&"world_applied", 0)}


func test_world_stats_trace_distinguishes_a_skipped_request() -> void:
	var w := SimWorld.new()
	add(w)
	w.client = SimClient.new()
	add(w.client)
	w.client.state = SimClient.State.READY
	var probing := FrameProbe.enabled
	FrameProbe.set_enabled(true)
	var before := w.client._next_req
	w.stats_interval_ms = 0
	w._process(0.0)
	var sent := FrameProbe.take_counts()
	check_eq(w.client._next_req, before + 1, "request due")
	check(sent.has(&"world_stats_request_us") and sent.world_stats_request_us <= sent.world_stats_us, "call inside check")
	w.stats_interval_ms = 60000
	w._process(0.0)
	check(not FrameProbe.take_counts().has(&"world_stats_request_us"), "no stale duration between requests")
	w.stats_interval_ms = 0
	w.client.state = SimClient.State.IDLE
	w._process(0.0)
	check(not FrameProbe.take_counts().has(&"world_stats_request_us"), "client not ready")
	check_eq(w.client._next_req, before + 1, "skipped checks keep the sequence")
	FrameProbe.set_enabled(probing)
	var sample := {}
	var counts := {&"world_stats_us": 183245}
	_world_sample(sample, counts, 0, 183245)
	check_eq(sample.stats_request_us, null, "a slow check need not make a call")
	counts[&"world_stats_request_us"] = 0
	_world_sample(sample, counts, 0, 183245)
	check_eq(sample.stats_request_us, 0, "retain sub-microsecond calls")


func test_world_viewer_and_pending_trace() -> void:
	var w := SimWorld.new()
	add(w)
	w.client = SimClient.new()
	add(w.client)
	w.client.state = SimClient.State.READY
	w.viewer = Node3D.new()
	add(w.viewer)
	w.origin = Vector3(268435456, 0, -268435456)
	w.viewer.position = Vector3(0.125, 1.75, -3.25)
	w._t_interior = Time.get_ticks_msec()
	var ch := SimChunkData.new()
	ch.has_meshes = true
	w._on_chunk(ch)
	FrameProbe.set_enabled(true)
	# An application outside the frame loop (e.g. structural ordering)
	# must not contribute to this frame's pending queue timing.
	w._apply(ch)
	check(FrameProbe.take_counts().is_empty(), "exclude immediate applications")
	var start := Time.get_ticks_usec()
	w._process(0.0)
	var counts := FrameProbe.take_counts()
	var fr := FrameProbe.take()
	FrameProbe.set_enabled(false)
	var sample := {}
	_world_sample(sample, counts, start, fr[&"sim_world.proc"])
	check(sample.viewer_sent, "viewer sent on the first update")
	check_eq(w.client._viewer_last, PackedFloat64Array([268435456.125, 1.75, -268435459.25, w.load_radius, w.detail_radius]), "float64 viewer position")
	check_eq(w.terrain.focus, w.viewer.global_position, "terrain keeps local coordinates")
	check_eq(sample.chunk_queue, {"before": 1, "after": 0, "applied": 1}, "budgeted applications only")
	check(counts.has(&"apply_meshes_us"), "include the queued mesh section even when shorter than a microsecond")
	check(sample.apply_us.sort_and_other >= 0, "section fits in pending callback")


func _walk(transport: String, preset: String = "High") -> void:
	var why: String = SimHarness.unavailable(transport)
	if why != "" and skip(why):
		return
	var settings: Node = tree.root.get_node_or_null("Settings")
	var saved_preset: int = -1
	if settings != null:
		saved_preset = settings.get_i("preset")
		settings.apply_preset(settings.PRESET_NAMES.find(preset))
		check_eq(settings.PRESET_NAMES[settings.get_i("preset")], preset, "walk uses the requested graphics preset")
	var h := SimWorldHarness.new(self)
	# Use Laptop's 384 m load radius for both walks to bound CI time.
	if not await h.start(transport, SimProto.MODE_CREATE, "", SimHarness.config_json("suburb", "7"), 384.0):
		_restore(settings, saved_preset)
		return
	check(await h.settle(90000), "initial area streamed")
	var w: SimWorld = h.world
	var st: Variant = w.info.get("settlement")
	var town: Array = (st as Dictionary).get("center", [w.spawn_world[0], w.spawn_world[2]]) if st is Dictionary else [w.spawn_world[0], w.spawn_world[2]]
	var route: WalkRoute = await WalkRoute.fetch(h.client, w.spawn_world[0], w.spawn_world[2], float(town[0]), float(town[1]))
	if not check(route.size() > 10 and route.length_m > 300.0, "walk route from the core: %d points, %.0f m, %d failed legs" % [route.size(), route.length_m, route.failed_legs]):
		await h.stop()
		_restore(settings, saved_preset)
		return
	var dur_s: float = float(OS.get_environment("ULTRAREAL_WALK_S")) if OS.get_environment("ULTRAREAL_WALK_S") != "" else 25.0
	var speed: float = 5.5
	var frame_ms := PackedFloat32Array()
	var own := PackedFloat32Array()
	var timings := WalkTimings.new()
	var peak_people_us: int = 0
	var people_peak: Dictionary = {}
	var peak_end_us: int = 0
	var peak_start_us: int = 0
	var visible_max: int = 0
	var props_max: int = 0
	var uploads_max: int = 0
	var dropped_busy: int = 0
	var tail := _frame_tail(w.debris)
	# The heartbeat samples another thread. On Linux also measure how long
	# this thread was runnable but waiting for a CPU during the same frame.
	const SCHED := "/proc/thread-self/schedstat"
	var trace_cpu: bool = OS.get_name() == "Linux" and FileAccess.file_exists(SCHED)
	var last_cpu: int = 0
	var last_wait: int = 0
	# Optional correlation with an external scheduler trace. Limit storage
	# on long routes and always keep the peak separately.
	var trace_slow: bool = OS.get_environment("ULTRAREAL_WALK_TRACE") == "1"
	var slow_frames: Array[Dictionary] = []
	var slow_count: int = 0
	var longest: Dictionary = {}
	var receive_peak: Dictionary = {}
	var client_peak: Dictionary = {}
	var collision_peak: Dictionary = {}
	var peak_tick_us := -1
	var dispatch_peak: Dictionary = {}
	var peak_dispatch_us := -1
	var sim_world_peak: Dictionary = {}
	var peak_sim_world_us := -1
	var stats_check_peak: Dictionary = {}
	var stats_request_peak: Dictionary = {}
	var peak_check_us := -1
	var peak_request_us := -1
	var debris_peak: Dictionary = {}
	var peak_debris_us := -1
	var vegetation_peak: Dictionary = {}
	var peak_vegetation_us := -1
	var peak_client_us := -1
	var peak_receive_us := -1
	var peak_us: int = 0
	var pending_stalls: Array = []
	var hb := StallDetector.new()
	check_eq(hb.start(), OK, "heartbeat started")
	FrameProbe.set_enabled(true)
	var t_start: int = Time.get_ticks_usec()
	var last: int = t_start
	# The previous signal handler runs inside the interval starting at last.
	var bookkeeping_us := 0
	var capture_us := 0
	var schedstat_us := 0
	var walk_viewer_us := 0
	# A frame that starts before the deadline belongs to the trace even
	# when a stall delays the next signal until after the deadline.
	var deadline := t_start + roundi(dur_s * 1e6)
	while last < deadline:
		await tree.process_frame
		var now: int = Time.get_ticks_usec()
		var t: float = float(now - t_start) / 1e6
		var fms: float = float(now - last) * 0.001
		var fr: Dictionary = FrameProbe.take()
		var cnt: Dictionary = FrameProbe.take_counts()
		var received := int(cnt.get(&"client_receive_us", 0))
		var client_time := int(fr.get(&"sim_client.proc", 0))
		var is_client_peak := client_time > peak_client_us
		var tick_time := int(cnt.get(&"people_physics_max_us", -1))
		var dispatch_time := int(cnt.get(&"client_slowest_us", -1))
		var is_dispatch_peak := dispatch_time > peak_dispatch_us
		var sim_world_time := int(fr.get(&"sim_world.proc", 0))
		var is_sim_world_peak := sim_world_time > peak_sim_world_us
		var check_us := int(cnt.get(&"world_stats_us", -1))
		var request_us := int(cnt.get(&"world_stats_request_us", -1))
		var vegetation_time := int(fr.get(&"vegetation_system.proc", 0))
		var is_vegetation_peak := vegetation_time > peak_vegetation_us
		var debris_time := int(fr.get(&"debris_system.phys", -1))
		var is_debris_peak := debris_time > peak_debris_us
		var people_us: int = int(fr.get(&"people_system.proc", 0))
		var is_receive_peak := received > peak_receive_us
		var is_peak: bool = now - last > peak_us
		var slow: bool = trace_slow and fms >= 30.0
		var sample: Dictionary = {}
		if (is_peak or slow or is_receive_peak or is_client_peak or is_vegetation_peak or is_sim_world_peak
				or check_us > peak_check_us or request_us > peak_request_us
				or is_debris_peak or is_dispatch_peak or tick_time > peak_tick_us or people_us > peak_people_us) and tail.process_end >= last:
			peak_us = maxi(peak_us, now - last)
			sample = tail.boundaries(last, now)
			sample.frame = frame_ms.size() + 1
			sample.elapsed_s = t
			sample.walk_bookkeeping_us = bookkeeping_us
			sample.walk_steps_us = {"capture": capture_us, "schedstat": schedstat_us, "viewer": walk_viewer_us,
				"record": bookkeeping_us - capture_us - schedstat_us - walk_viewer_us}
			sample.physics_systems_us = tail.systems.duplicate() if sample.has_physics else []
			sample.physics_debris = tail.debris_ticks() if sample.has_physics else []
			# Keep the slowest capsule scan distinct from totals over all
			# catch-up ticks. No body writes can mean either reuse or no targets.
			if tick_time >= 0:
				sample["collision_tick"] = {
					"start_us": int(cnt.people_physics_start_us) - last,
					"duration_us": tick_time,
					"write_us": int(cnt.people_physics_write_us),
					"residents": int(cnt.people_physics_residents),
					"targets": int(cnt.people_physics_targets),
					"reused": int(cnt.people_physics_reused),
				}
				if tick_time > peak_tick_us:
					peak_tick_us = tick_time
					collision_peak = sample
			if is_peak:
				longest = sample
			if is_debris_peak:
				peak_debris_us = debris_time
				debris_peak = sample
			if is_vegetation_peak:
				peak_vegetation_us = vegetation_time
				vegetation_peak = sample
			if is_dispatch_peak:
				peak_dispatch_us = dispatch_time
				dispatch_peak = sample
			if is_client_peak:
				peak_client_us = client_time
				client_peak = sample
			if is_sim_world_peak:
				peak_sim_world_us = sim_world_time
				sim_world_peak = sample
			if check_us > peak_check_us:
				peak_check_us = check_us
				stats_check_peak = sample
			if request_us > peak_request_us:
				peak_request_us = request_us
				stats_request_peak = sample
			if is_receive_peak:
				peak_receive_us = received
				receive_peak = sample
			# Match the heartbeat to ordinary peaks too. This timestamp
			# already marks the end of the frame, before any probe work.
			sample["end_us"] = now
			# Let an external sampler bracket both peaks without enabling
			# the slow-frame history. Keep one timestamp for a shared frame.
			if trace_slow or is_peak or people_us > peak_people_us:
				sample["unix_ms"] = Time.get_unix_time_from_system() * 1000.0 - (Time.get_ticks_usec() - now) * 0.001
			if slow:
				slow_count += 1
				if slow_frames.size() < 128:
					slow_frames.append(sample)
		# Save these boundaries for the next frame. Read counters at the same
		# point as before, and leave every interval in the wall-clock limit.
		var captured := Time.get_ticks_usec()
		if trace_cpu:
			# Reopen to avoid reading the previous buffered procfs line.
			var sched := FileAccess.open(SCHED, FileAccess.READ)
			var counters: PackedStringArray = sched.get_line().split(" ", false) if sched else PackedStringArray()
			if counters.size() >= 2:
				var cpu: int = counters[0].to_int()
				var wait_ns: int = counters[1].to_int()
				if not sample.is_empty() and last_cpu > 0:
					sample["cpu_ms"] = (cpu - last_cpu) * 0.000001
					sample["runnable_wait_ms"] = (wait_ns - last_wait) * 0.000001
				last_cpu = cpu
				last_wait = wait_ns
		var sampled := Time.get_ticks_usec() if trace_cpu else captured
		tail.steps = 0
		tail.physics_start = 0
		var frame_start := last
		last = now
		frame_ms.append(fms)
		var e: PackedFloat64Array = route.at(t * speed)
		var ah: PackedFloat64Array = route.at(t * speed + 6.0)
		h.viewer.global_position = w.world_to_local(e[0], e[1] + 1.65, e[2])
		var look: Vector3 = w.world_to_local(ah[0], ah[1] + 1.55, ah[2])
		if look.distance_to(h.viewer.global_position) > 0.1:
			h.viewer.look_at(look)
		capture_us = captured - now
		schedstat_us = sampled - captured
		walk_viewer_us = Time.get_ticks_usec() - sampled
		# Keep all measurements from the same slow update. to_near is
		# included in near_ms. None of these substeps add to the world sum.
		var parts: Dictionary
		var resident: Dictionary
		var peak_write: Dictionary
		var peak_drive: Dictionary
		var peak_rig: Dictionary
		var batch: Dictionary
		var visibility: Dictionary
		if not sample.is_empty() or people_us > peak_people_us:
			visibility = PeopleSystem.visibility_timing(fr, cnt, frame_start)
			batch = {
				"setup": int(fr.get(&"people.batch_setup", 0)),
				"between": int(fr.get(&"people.batch_between", 0)),
				"tail": int(fr.get(&"people.batch_tail", 0)),
			}
			if not sample.is_empty():
				sample["batch_us"] = batch
				sample["visibility"] = visibility
			# Either record may survive frame de-duplication in the sampler.
			# Keep the resident and independent buffer write for a new
			# peak even when the full slow-frame trace is disabled.
			var keep_crowd := trace_slow or people_us > peak_people_us
			if keep_crowd and cnt.has(&"crowd_slow_start_us"):
				resident = PeopleSystem.crowd_timing(cnt, frame_start)
				if not sample.is_empty() and not resident.is_empty():
					sample["crowd_resident"] = resident
			if cnt.has(&"near_drive_start_us"):
				peak_drive = PeopleSystem.drive_timing(cnt, frame_start)
				if not sample.is_empty():
					sample["near_drive"] = peak_drive
			if cnt.has(&"near_rig_start_us"):
				peak_rig = PeopleSystem.rig_timing(cnt, frame_start)
				if not sample.is_empty():
					sample["near_rig"] = peak_rig
			if keep_crowd and cnt.has(&"crowd_write_start_us"):
				peak_write = PeopleSystem.crowd_write_timing(fr, cnt, frame_start)
				if not sample.is_empty() and not peak_write.is_empty():
					sample["crowd_write"] = peak_write
			# Keep substeps tied to this frame, including when the slowest
			# frame and the peak people update are different.
			parts = {"steps": int(cnt.get(&"near_steps", 0))}
			_pose_windows(parts, cnt, frame_start)
			var measured: int = 0
			for key: StringName in [&"people.pose_prepare", &"people.pose_gait", &"people.pose_balance", &"people.pose_upper", &"people.pose_legs", &"people.pose_validate"]:
				var us: int = int(fr.get(key, 0))
				parts[key] = us * 0.001
				measured += us
			var pose_us: int = int(fr.get(&"people.near_pose", 0))
			parts["other_ms"] = (pose_us - measured) * 0.001
			# Already in other_ms. Keep this separate from the solver totals.
			parts["upper_leg_gap_ms"] = int(fr.get(&"people.upper_leg_gap", 0)) * 0.001
			parts["total_ms"] = pose_us * 0.001
			# These overlap pose_upper and must stay out of the total.
			var upper_gap := int(fr.get(&"people.pose_upper", 0))
			for key: StringName in [&"people.upper_targets", &"people.upper_gaze_spine", &"people.upper_arms", &"people.upper_hair"]:
				var step_us := int(fr.get(key, 0))
				parts[key] = step_us * 0.001
				upper_gap -= step_us
			# This is a sum of gaps. Only the timed step has a single window.
			parts["upper_probe_gap_ms"] = upper_gap * 0.001
			# Nested in pose_legs, excluding satchel and lap adjustments.
			parts["leg_pairs_ms"] = int(cnt.get(&"leg_pair_us", 0)) * 0.001
			parts["slowest_leg_pair_ms"] = int(cnt.get(&"slowest_leg_pair_us", 0)) * 0.001
			var remainder: float = parts["people.pose_legs"] - parts.leg_pairs_ms
			for key: StringName in [&"people.pose_webbing", &"people.pose_lap", &"people.pose_guide"]:
				parts[key] = int(fr.get(key, 0)) * 0.001
				remainder -= parts[key]
			parts["leg_probe_gap_ms"] = remainder
			# Keep previously unmeasured near work separate from animation.
			var near: Dictionary = {}
			var accounted: int = 0
			for key: StringName in [&"people.near_drive", &"people.near_partner", &"people.near_watch", &"people.to_near", &"people.near_pose", &"people.near_rig", &"people.near_contacts", &"people.near_audio"]:
				var us: int = int(fr.get(key, 0))
				near[key] = us * 0.001
				accounted += us
			near["other_ms"] = w.people.stat_near_ms - accounted * 0.001
			parts["near_breakdown"] = near
			# These four phases share the near_rig interval with probe overhead.
			parts["rig_transform_ms"] = int(fr.get(&"people.rig_transform", 0)) * 0.001
			parts["rig_outdoors_ms"] = int(fr.get(&"people.rig_outdoors", 0)) * 0.001
			parts["rig_bones_ms"] = int(fr.get(&"people.rig_bones", 0)) * 0.001
			parts["rig_materials_ms"] = int(fr.get(&"people.rig_materials", 0)) * 0.001
			if not sample.is_empty():
				sample["pose"] = parts
		if people_us > peak_people_us:
			peak_people_us = people_us
			peak_start_us = frame_start
			peak_end_us = now
			people_peak = {
				"pose": parts,
				"physics_systems_us": sample.get("physics_systems_us", []),
				"physics_debris": sample.get("physics_debris", []),
				"frame": frame_ms.size(), "elapsed_s": t, "frame_ms": fms, "total_ms": people_us * 0.001,
				"near": w.people.stat_near, "crowd": w.people.stat_crowd,
				"visibility": visibility,
				"near_ms": w.people.stat_near_ms, "crowd_ms": w.people.stat_crowd_ms,
				"crowd_drive_ms": int(fr.get(&"people.crowd_drive", 0)) * 0.001,
				"crowd_pose_ms": int(fr.get(&"people.crowd_pose", 0)) * 0.001,
				"crowd_buffer_ms": int(fr.get(&"people.crowd_buffer", 0)) * 0.001,
				"crowd_max_write_ms": int(fr.get(&"people.crowd_max_write", 0)) * 0.001,
				"crowd_pack_ms": int(fr.get(&"people.crowd_pack", 0)) * 0.001,
				"crowd_slowest_ms": int(fr.get(&"people.crowd_slowest", 0)) * 0.001,
				"collect_ms": int(fr.get(&"people.collect", 0)) * 0.001,
				"visibility_release_ms": int(fr.get(&"people.visibility_release", 0)) * 0.001,
				"visibility_ms": int(fr.get(&"people.visibility", 0)) * 0.001,
				"rank_ms": int(fr.get(&"people.rank", 0)) * 0.001,
				"mesh_jobs": w.people._jobs.size(),
				"near_pose_ms": int(fr.get(&"people.near_pose", 0)) * 0.001,
				"near_rig_ms": int(fr.get(&"people.near_rig", 0)) * 0.001,
				"to_near_ms": int(fr.get(&"people.to_near", 0)) * 0.001,
				"batch_overhead_ms": int(cnt.get(&"people_batch_overhead_us", 0)) * 0.001,
				"batch_us": batch,
				"contact_finish_ms": int(fr.get(&"people.contact_finish", 0)) * 0.001,
				"crowd_commit_ms": int(fr.get(&"people.crowd_commit", 0)) * 0.001,
				"occupancy_ms": int(fr.get(&"people.occupancy", 0)) * 0.001,
			}
			var outside := people_us * 0.001
			for key: String in ["collect_ms", "visibility_ms", "rank_ms", "near_ms", "crowd_ms", "batch_overhead_ms", "contact_finish_ms", "crowd_commit_ms", "occupancy_ms"]:
				outside -= float(people_peak[key])
			people_peak["outside_ms"] = outside
			if not peak_drive.is_empty():
				people_peak["near_drive"] = peak_drive
			if not peak_rig.is_empty():
				people_peak["near_rig"] = peak_rig
			if not resident.is_empty():
				people_peak["crowd_resident"] = resident
			if not peak_write.is_empty():
				people_peak["crowd_write"] = peak_write
			if sample.has("cpu_ms"):
				people_peak["cpu_ms"] = sample.cpu_ms
				people_peak["runnable_wait_ms"] = sample.runnable_wait_ms
			if sample.has("unix_ms"):
				people_peak["unix_ms"] = sample.unix_ms
			else:
				# A people step can precede the first complete frame boundary.
				people_peak["unix_ms"] = Time.get_unix_time_from_system() * 1000.0 - (Time.get_ticks_usec() - now) * 0.001
			if trace_slow:
				people_peak["batch_setup"] = PeopleSystem.batch_setup_timing(cnt, frame_start)
		var o: float = timings.record(fr)
		own.append(o)
		if not sample.is_empty():
			# Preserve every contributor on this frame. Per-system maxima
			# can be from unrelated frames and omit infrequent callbacks.
			var world_us := {}
			for key: StringName in fr:
				if timings.labels[key] & WalkTimings.WORLD:
					world_us[key] = fr[key]
			sample["world_systems_us"] = world_us
			_world_sample(sample, cnt, frame_start, sim_world_time)
			var building := {}
			var building_other := int(fr.get(&"building_system.proc", 0))
			for label: StringName in [&"building_upload_us", &"building_spawn_us", &"building_pump_us", &"building_passages_us", &"building_lights_us"]:
				var us := int(cnt.get(label, 0))
				building[label] = us
				building_other -= us
			building["other"] = building_other
			sample["building_us"] = building
			var viewer_us := int(cnt.get(&"vegetation_viewer_us", 0))
			var collect_us := int(cnt.get(&"vegetation_collect_us", 0))
			sample["vegetation_us"] = {"viewer": viewer_us, "collect": collect_us,
				"other": int(fr.get(&"vegetation_system.proc", 0)) - viewer_us - collect_us}
			# Aggregate over the same physics ticks as people_system.phys.
			# Residual includes scanning, transform setup and probe overhead.
			var collision := {}
			var remaining := int(fr.get(&"people_system.phys", 0))
			for label: StringName in [&"people.body_acquire", &"people.body_release", &"people.body_write"]:
				var elapsed := int(fr.get(label, 0))
				collision[label] = elapsed
				remaining -= elapsed
			collision["scan_and_other"] = remaining
			sample["collision_us"] = collision
			var client := {}
			var other_us := int(fr.get(&"sim_client.proc", 0))
			for label: StringName in [&"client_update_us", &"client_receive_us", &"client_dispatch_us", &"client_inbox_us",
					&"client_tick_encode_us", &"client_tick_send_us"]:
				var duration := int(cnt.get(label, 0))
				client[label] = duration
				other_us -= duration
			client["other_us"] = other_us
			sample["client_us"] = client
			# Nested in the dispatch total. Never attach payloads to traces.
			sample["dispatch"] = {
				"count": int(cnt.get(&"client_dispatched", 0)),
				"slowest_us": maxi(0, dispatch_time),
				"type": SimProto.type_name(cnt[&"client_slowest_type"]) if dispatch_time >= 0 else "",
			}
			# Nested in receive. Keep these out of the process total.
			var poll_us := int(cnt.get(&"client_poll_us", 0))
			var native_us := int(cnt.get(&"client_native_us", 0))
			var submit_us := int(cnt.get(&"client_submit_us", 0))
			sample["received_frames"] = int(cnt.get(&"client_frames", 0))
			sample["receive_us"] = {
				"native_call": native_us, "poll_other": poll_us - native_us,
				"decode_submit": submit_us, "queue_other": int(client.client_receive_us) - poll_us - submit_us,
			}
			sample["world_ms"] = o
			if trace_slow:
				sample["batch_setup"] = PeopleSystem.batch_setup_timing(cnt, frame_start)
			sample["people_ms"] = people_us * 0.001
			sample["traffic_ms"] = int(fr.get(&"traffic.proc", 0)) * 0.001
		dropped_busy += int(cnt.get(&"building_dropped_busy", 0))
		uploads_max = maxi(uploads_max, int(cnt.get(&"building_group_uploads", 0)))
		visible_max = maxi(visible_max, w.people.stat_near + w.people.stat_crowd)
		props_max = maxi(props_max, w.props.count())
		if fms > STALL_MS:
			pending_stalls.append([fms, o, now])
		bookkeeping_us = Time.get_ticks_usec() - now
	FrameProbe.set_enabled(false)
	hb.stop()
	var stalls := _resolve_stalls(pending_stalls, hb)
	var recorded := _walk_samples(slow_frames, [longest, client_peak, dispatch_peak, collision_peak, vegetation_peak,
		receive_peak, sim_world_peak, stats_check_peak, stats_request_peak, debris_peak], hb)
	if not people_peak.is_empty():
		people_peak["heartbeat_late_ms"] = hb.max_late_ms(peak_start_us, peak_end_us)
	var sys: Dictionary = {}
	for k: StringName in timings.per:
		sys[str(k)] = FrameStats.summarize(timings.per[k])
	var res: Dictionary = {
		"preset": preset, "transport": transport, "duration_s": dur_s, "measured_s": (last - t_start) / 1e6, "frames": frame_ms.size(), "route_m": route.length_m,
		"pacing": {"max_fps": Engine.max_fps, "physics_hz": Engine.physics_ticks_per_second,
			"low_processor_mode": OS.low_processor_usage_mode, "low_processor_sleep_us": OS.low_processor_usage_mode_sleep_usec},
		"frame_ms": FrameStats.summarize(frame_ms), "own_main_thread_ms": FrameStats.summarize(own), "systems_ms": sys,
		"building_dropped_busy": dropped_busy,
		"slow_count": slow_count, "slow_frames": slow_frames, "longest": longest,
		"sim_world_peak": sim_world_peak, "debris_peak": debris_peak, "dispatch_peak": dispatch_peak,
		"stats_check_peak": stats_check_peak, "stats_request_peak": stats_request_peak,
		"collision_peak": collision_peak,
		"vegetation_peak": vegetation_peak, "client_peak": client_peak, "receive_peak": receive_peak, "people_peak": people_peak, "people_visible_max": visible_max, "props_max": props_max, "group_uploads_max_per_frame": uploads_max,
		"stalls": stalls, "load_avg": _load_avg(), "world": w.summary(),
	}
	print("WALK " + JSON.stringify(res))
	check(last >= deadline, "include the final walk frame")
	if not longest.is_empty():
		check(longest.has("unix_ms"), "external samples can bracket the longest walk frame")
		check_near(longest.frame_ms, res.frame_ms.max_ms, 0.001, "phase trace includes the actual maximum frame")
	if not people_peak.is_empty():
		check(people_peak.has("unix_ms"), "external samples can bracket the people peak")
		var rig_ms: float = people_peak.pose.rig_bones_ms + people_peak.pose.rig_materials_ms
		rig_ms += people_peak.pose.rig_transform_ms + people_peak.pose.rig_outdoors_ms
		check(rig_ms <= people_peak.near_rig_ms + 0.001, "transform, bone, material and outdoor timings fit inside rig update")
		check(people_peak.outside_ms >= -0.001 and people_peak.batch_overhead_ms >= 0, "people phases fit inside update")
		var batch: Dictionary = people_peak.batch_us
		check(mini(batch.setup, mini(batch.between, batch.tail)) >= 0, "batch intervals cannot overlap")
		check_eq(batch.setup + batch.between + batch.tail, roundi(people_peak.batch_overhead_ms * 1000.0), "batch overhead accounted for once")
		check(people_peak.visibility_release_ms <= people_peak.visibility_ms + 0.001, "rig release fits within visibility")
		var scan: Dictionary = people_peak.visibility
		if check(not scan.is_empty(), "people peak retains its visibility scan"):
			check_eq(scan.residents, scan.hidden + people_peak.near + people_peak.crowd, "every resident accounted for")
			check_eq(scan.duration_us, roundi(people_peak.visibility_ms * 1000.0), "same scan as the people peak")
			check(scan.start_us + scan.duration_us <= roundi(people_peak.frame_ms * 1000.0), "scan fits inside peak frame")
		if people_peak.crowd_slowest_ms > 0.0:
			var slowest: Dictionary = people_peak.get("crowd_resident", {})
			if check(not slowest.is_empty(), "retain the slowest shared resident on every walk"):
				check(slowest.snap_us >= 0 and slowest.snap_us <= slowest.drive_us, "snap fits inside drive")
				check(slowest.was_hidden or slowest.snap_us == 0, "no snap on a continuing walk")
				check_eq(slowest.drive_us + slowest.pose_us + slowest.prep_us + slowest.write_us,
					roundi(people_peak.crowd_slowest_ms * 1000.0), "count re-entry time once")
		check(people_peak.pose.upper_probe_gap_ms >= 0.0, "upper stages fit inside the upper pose")
		check(people_peak.pose.leg_probe_gap_ms >= -0.001, "all leg adjustments fit inside leg phase")
		check(people_peak.pose.near_breakdown.other_ms >= -0.001, "all near timings fit inside near update")
		check(people_peak.pose.other_ms >= 0.0 and people_peak.pose.steps >= people_peak.near, "solver substeps fit inside near poses")
		check(people_peak.pose.upper_leg_gap_ms <= people_peak.pose.other_ms, "probe gaps fit inside unassigned time")
		check(people_peak.near_pose_ms + people_peak.near_rig_ms + people_peak.to_near_ms <= people_peak.near_ms + 0.001, "near phases fit inside the measured update")
	check(not receive_peak.is_empty() and int(receive_peak.client_us.client_receive_us) == peak_receive_us, "preserve peak receive timing")
	check(not longest.is_empty(), "longest frame has phase timings")
	check(not collision_peak.is_empty() and collision_peak.collision_tick.duration_us == peak_tick_us, "preserve peak capsule tick")
	if peak_dispatch_us >= 0:
		check_eq(dispatch_peak.dispatch.slowest_us, peak_dispatch_us, "retain peak message callback")
	check(not client_peak.is_empty() and int(client_peak.world_systems_us.get(&"sim_client.proc", 0)) == peak_client_us, "preserve peak client timing")
	check(not sim_world_peak.is_empty() and int(sim_world_peak.world_systems_us.get(&"sim_world.proc", 0)) == peak_sim_world_us, "preserve peak world callback")
	check(not vegetation_peak.is_empty() and int(vegetation_peak.world_systems_us.get(&"vegetation_system.proc", 0)) == peak_vegetation_us, "preserve peak vegetation timing")
	check(not stats_check_peak.is_empty() and stats_check_peak.sim_world_us.world_stats_us == peak_check_us, "preserve longest statistics check")
	if peak_request_us >= 0:
		check_eq(stats_request_peak.stats_request_us, peak_request_us, "preserve slowest get_stats call")
	if peak_debris_us >= 0:
		check_eq(debris_peak.world_systems_us.get(&"debris_system.phys", -1), peak_debris_us, "preserve peak debris time")
	for sample: Dictionary in recorded:
		check(sample.has("heartbeat_late_ms"), "heartbeat covers all retained walk peaks")
		check(sample.walk_bookkeeping_us >= 0 and sample.walk_bookkeeping_us <= roundi(sample.process_ms * 1000.0), "walk bookkeeping fits inside process")
		var total_us := 0
		for duration: int in sample.world_systems_us.values():
			total_us += duration
		check_eq(total_us, roundi(sample.world_ms * 1000.0), "same-frame system timings cover the world total")
		if sample.stats_request_us != null:
			check(sample.stats_request_us >= 0 and sample.stats_request_us <= sample.sim_world_us.world_stats_us, "request fits in check")
		var sim_us := 0
		for duration: int in sample.sim_world_us.values():
			check(duration >= 0, "world callback phases do not overlap")
			sim_us += duration
		check_eq(sim_us, int(sample.world_systems_us.get(&"sim_world.proc", 0)), "world phases cover the callback once")
		check(sample.sim_world_start_us >= 0 and sample.sim_world_start_us + sim_us <= roundi(sample.process_ms * 1000.0), "world callback fits inside process")
		var applied_us := 0
		for duration: int in sample.apply_us.values():
			check(duration >= 0, "chunk sections fit in pending queue")
			applied_us += duration
		check_eq(applied_us, sample.sim_world_us.world_pending_us, "sections and overhead cover the queue")
		var walk_us := 0
		for duration: int in sample.walk_steps_us.values():
			check(duration >= 0, "walk phases fit inside previous signal handler")
			walk_us += duration
		check_eq(walk_us, sample.walk_bookkeeping_us, "walk phases cover bookkeeping")
		var building_us := 0
		for duration: int in sample.building_us.values():
			check(duration >= 0, "building phases fit inside process")
			building_us += duration
		check_eq(building_us, int(sample.world_systems_us.get(&"building_system.proc", 0)), "building phases cover process")
		check(sample.vegetation_us.other >= 0, "vegetation timings fit inside the callback")
		var client_us := 0
		for duration: int in sample.client_us.values():
			check(duration >= 0, "client phases fit inside process")
			client_us += duration
		check_eq(client_us, int(sample.world_systems_us.get(&"sim_client.proc", 0)), "client phases cover process")
		check(sample.dispatch.slowest_us <= sample.client_us.client_dispatch_us, "message fits in dispatch total")
		check_eq(sample.dispatch.count > 0, sample.dispatch.type != "", "only drained messages have a type")
		var receive_us := 0
		for duration: int in sample.receive_us.values():
			check(duration >= 0, "receive phases fit inside poll and queue")
			receive_us += duration
		check_eq(receive_us, int(sample.client_us.client_receive_us), "receive phases cover receive")
		var collision_us := 0
		for duration: int in sample.collision_us.values():
			check(duration >= 0, "collision phases fit inside people physics")
			collision_us += duration
		check_eq(collision_us, int(sample.world_systems_us.get(&"people_system.phys", 0)), "collision timings cover people physics")
		if sample.has("collision_tick"):
			var tick: Dictionary = sample.collision_tick
			check(tick.reused <= tick.targets and tick.targets <= tick.residents, "capsule counts fit inside one scan")
			check(tick.write_us <= tick.duration_us and tick.duration_us <= collision_us, "one tick fits inside all capsule scans")
			check(tick.start_us >= 0 and tick.start_us + tick.duration_us <= roundi(sample.frame_ms * 1000.0), "scan lies inside its frame")
		var steps: int = sample.physics_steps
		check_eq(sample.physics_systems_us.size(), steps, "one system breakdown per physics tick")
		check_eq(sample.physics_debris.size(), steps, "one initial debris population per physics tick")
		var debris_us := 0
		for i: int in steps:
			var counts: Dictionary = sample.physics_debris[i]
			check(counts.bodies >= counts.waiting and mini(counts.waiting, counts.fragments) >= 0, "waiting debris is part of the body count")
			debris_us += int(sample.physics_systems_us[i].get(&"debris_system.phys", 0))
			var measured_us: int = 0
			for duration: int in sample.physics_systems_us[i].values():
				check(duration >= 0, "physics system delta is nonnegative")
				measured_us += duration
			check(measured_us <= sample.physics_callbacks_us[i], "physics systems fit inside their own tick")
		check_eq(debris_us, sample.world_systems_us.get(&"debris_system.phys", 0), "ticks cover debris time exactly once")
		check_eq(sample.physics_callbacks_us.size(), steps, "one callback interval per physics tick")
		check_eq(sample.physics_gaps_us.size(), maxi(steps - 1, 0), "only gaps between ticks")
		var accounted: int = 0
		for span: int in sample.physics_callbacks_us:
			accounted += span
		for span: int in sample.physics_gaps_us:
			accounted += span
		check_eq(accounted, roundi(sample.physics_ms * 1000.0), "callbacks and gaps cover physics")
	if trace_slow:
		check_eq(slow_frames.size(), mini(128, slow_count), "bounded trace includes slow frames")
		for sample: Dictionary in slow_frames:
			var total: float = sample.process_ms + sample.between_ms + sample.physics_ms + sample.after_physics_ms
			check_near(total, sample.frame_ms, 0.01, "phase timings account for the frame")
	check(visible_max > 0, "residents rendered on the walk (near + crowd max %d)" % visible_max)
	check(props_max > 0, "props loaded on the walk (%d)" % props_max)
	var own_p99: float = float((res["own_main_thread_ms"] as Dictionary).get("p99_ms", 0.0))
	check(own_p99 < WALK_OWN_P99_MS, "the world's main-thread work p99 %.1f ms < %.0f ms" % [own_p99, WALK_OWN_P99_MS])
	for k: Variant in WALK_SYSTEM_P99_MS:
		if sys.has(str(k)):
			var p99: float = float((sys[str(k)] as Dictionary).get("p99_ms", 0.0))
			check(p99 < float(WALK_SYSTEM_P99_MS[k]), "%s p99 %.2f ms < %.0f ms" % [k, p99, float(WALK_SYSTEM_P99_MS[k])])
	if sys.has("people_system.proc"):
		var pmax: float = float((sys["people_system.proc"] as Dictionary).get("max_ms", 0.0))
		check(pmax < WALK_PEOPLE_MAX_MS, "people step never stalls: max %.1f ms < %.0f ms" % [pmax, WALK_PEOPLE_MAX_MS])
	check(uploads_max <= 64, "building instance changes batched per group: at most %d uploads in a frame" % uploads_max)
	var ours: Array = stalls.filter(func(sl: Array) -> bool: return StallDetector.is_game_stall(float(sl[0]), float(sl[1]), float(sl[2])))
	check(ours.is_empty(), "no frame over %.0f ms while the process was being scheduled: %s" % [STALL_MS, str(ours)])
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
