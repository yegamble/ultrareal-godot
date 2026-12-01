extends TestCase
## Thread safety of the worker-thread paths (docs/reports/game-stability.md,
## item 1): the ThreadGuard rules, a source check that every worker job goes
## through ThreadGuard.task, and a streaming stress run on the native
## transport that fails on any thread-guard error the engine or the game
## reports. ULTRAREAL_STRESS_S sets the stress duration (default 20 s);
## tools/stress.sh repeats it as a soak.


## Collects engine and script errors from every thread (OS.add_logger).
class ErrorLog:
	extends Logger
	var mutex := Mutex.new()
	var lines: PackedStringArray = []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		mutex.lock()
		if lines.size() < 200:
			lines.append("%s (%s:%d %s)" % [rationale if rationale != "" else code, file.get_file(), line, function])
		mutex.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass

	func matching(words: PackedStringArray) -> PackedStringArray:
		var out: PackedStringArray = []
		mutex.lock()
		for l: String in lines:
			for w: String in words:
				if l.contains(w):
					out.append(l)
					break
		mutex.unlock()
		return out


const THREAD_ERRORS: PackedStringArray = ["Caller thread", "ThreadGuard", "thread", "Thread"]


## main() passes on the main thread and records a violation on a worker;
## task() flags a job bound to a Node.
func test_thread_guard_detects_off_main_calls() -> void:
	ThreadGuard.reset()
	check(ThreadGuard.main("probe on main"), "main thread passes")
	var res: Array = [true]
	var t: int = WorkerThreadPool.add_task(func() -> void: res[0] = ThreadGuard.main("probe on a worker"))
	WorkerThreadPool.wait_for_task_completion(t)
	check(res[0] == false, "a worker is refused")
	var v: PackedStringArray = ThreadGuard.violations()
	check(v.size() == 1 and v[0].begins_with("probe on a worker"), "violation recorded: %s" % str(v))
	var n := Node.new()
	add(n)
	var t2: int = ThreadGuard.task(n.get_class, "bound to a node")
	WorkerThreadPool.wait_for_task_completion(t2)
	check(ThreadGuard.violations().size() == 2, "a job bound to a Node is flagged: %s" % str(ThreadGuard.violations()))
	ThreadGuard.reset()


## Every WorkerThreadPool job of the game is started through ThreadGuard.task
## (static function or plain-data lambda; never a Node method).
func test_all_worker_jobs_go_through_thread_guard() -> void:
	var offenders: PackedStringArray = []
	var files: PackedStringArray = []
	_collect_gd("res://", files)
	for f: String in files:
		if f.begins_with("res://tests/") or f == "res://core_types/thread_guard.gd":
			continue
		var text: String = FileAccess.get_file_as_string(f)
		if text.contains("WorkerThreadPool.add_task(") or text.contains("WorkerThreadPool.add_group_task(") or text.contains("Thread.new("):
			offenders.append(f)
	check(files.size() > 50, "scanned %d scripts" % files.size())
	check(offenders.is_empty(), "worker jobs started outside ThreadGuard.task: %s" % str(offenders))


func _collect_gd(dir: String, out: PackedStringArray) -> void:
	for f: String in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d: String in DirAccess.get_directories_at(dir):
		if not d.begins_with("."):
			_collect_gd(dir.path_join(d), out)


## Streams hard on the native transport (every ChunkData decoded on a worker,
## fast flight across the suburb, buildings destroyed along the way so
## structural updates, debris, shelter and people rebuilds run too) and fails
## on any thread-guard violation or engine thread error.
func test_native_stream_stress_thread_safety() -> void:
	var why: String = SimHarness.unavailable("native")
	if why != "" and skip(why):
		return
	var dur_s: float = float(OS.get_environment("ULTRAREAL_STRESS_S")) if OS.get_environment("ULTRAREAL_STRESS_S") != "" else 20.0
	var log := ErrorLog.new()
	OS.add_logger(log)
	ThreadGuard.reset()
	var h := SimWorldHarness.new(self)
	if not await h.start("native", SimProto.MODE_CREATE, "", SimHarness.config_json("suburb", "7"), 384.0):
		OS.remove_logger(log)
		return
	h.client.worker_decode_bytes = 0   # every ChunkData on a worker
	h.client.max_inbox = 128
	var w: SimWorld = h.world
	check(await h.settle(90000), "initial area streamed")
	var c: Vector3 = h.local_spawn()
	var pts: Array[Vector3] = [c + Vector3(-450, 35, -450), c + Vector3(450, 35, -450), c + Vector3(450, 20, 450), c + Vector3(-450, 20, 450), c + Vector3(-450, 35, -450)]
	var total: float = 0.0
	for i: int in pts.size() - 1:
		total += pts[i].distance_to(pts[i + 1])
	var speed: float = 70.0
	var chunks0: int = h.client.stat_chunks
	var destroyed: int = 0
	var t0: int = Time.get_ticks_msec()
	var next_hit: float = 1.0
	while true:
		await tree.process_frame
		var t: float = (Time.get_ticks_msec() - t0) * 0.001
		if t > dur_s or not h.client.is_ready():
			break
		var d: float = fmod(t * speed, total)
		var seg: int = 0
		while seg < pts.size() - 2 and d > pts[seg].distance_to(pts[seg + 1]):
			d -= pts[seg].distance_to(pts[seg + 1])
			seg += 1
		var dir: Vector3 = (pts[seg + 1] - pts[seg]).normalized()
		h.viewer.global_position = pts[seg] + dir * minf(d, pts[seg].distance_to(pts[seg + 1]))
		if t > next_hit:
			next_hit = t + 1.5
			var b: SimBuilding = w.buildings.nearest_building(h.viewer.global_position)
			if b != null:
				for i: int in b.count():
					if b.states[i] == 0 and b.kind(i) == SimBuilding.KIND_WALL and b.pos(i).y < 2.8 and not b.is_interior(i):
						if w.buildings.destroy_component(b.id, i, Vector3(0, 0, -100)):
							destroyed += 1
						if destroyed % 6 == 0:
							break
	var chunks: int = h.client.stat_chunks - chunks0
	check(h.client.is_ready(), "core still running after %.0f s (%s)" % [dur_s, h.client.last_error])
	check(chunks > 50, "streamed hard: %d chunks" % chunks)
	check(ThreadGuard.tasks_started() > 50, "worker jobs ran: %d" % ThreadGuard.tasks_started())
	var v: PackedStringArray = ThreadGuard.violations()
	check(v.is_empty(), "no thread-guard violations: %s" % str(v))
	var errs: PackedStringArray = log.matching(THREAD_ERRORS)
	check(errs.is_empty(), "no thread errors logged: %s" % str(errs.slice(0, 5)))
	print("    stress %.0f s: %d chunks, %d worker jobs, %d components destroyed, %s" % [dur_s, chunks, ThreadGuard.tasks_started(), destroyed, w.summary()])
	await h.stop()
	OS.remove_logger(log)
