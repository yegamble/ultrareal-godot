extends TestCase
## SimClient against the real core over both transports (same checks for
## each): handshake, OpenWorld, streaming, determinism, seams, shutdown;
## crash detection for IPC.


func test_viewer_interval_preserves_pending_movement_and_radius() -> void:
	var c := SimClient.new()
	add(c)
	c.state = SimClient.State.READY
	c.viewer_min_interval_ms = 60000
	c.viewer_min_move_m = 2.0
	check(c.set_viewer(0, 0, 0, 128, 48), "first send bypasses the interval")
	check(not c.set_viewer(2, 0, 0, 192, 48), "throttle movement and a radius change")
	c._viewer_t -= c.viewer_min_interval_ms
	check(c.set_viewer(2, 0, 0, 128, 48), "movement still measured from the last send")
	check(c.set_viewer(2, 0, 0, 192, 48, true), "force bypasses the interval")
	c._viewer_t -= c.viewer_min_interval_ms
	check(not c.set_viewer(2, 0, 0, 192, 48), "stationary viewer stays quiet after the interval")
	check(c.set_viewer(2, 0, 0, 192, 64), "changed detail radius alone is enough")


func _connect_open(transport: String) -> void:
	var why: String = SimHarness.unavailable(transport)
	if why != "" and skip(why):
		return
	var c: SimClient = await SimHarness.connect_client(self, transport)
	if c == null:
		return
	check_eq(int(c.hello["proto_version"]), SimProto.VERSION, "HelloAck proto_version")
	check(int(c.hello["gen_version"]) >= 1, "HelloAck gen_version")
	check(str(c.hello["core_version"]) != "", "core_version")
	var info: Dictionary = await SimHarness.open_world(self, c, SimProto.MODE_CREATE, "", SimHarness.config_json("small", "11"))
	check(info.has("spawn") and (info["spawn"] as Array).size() == 3, "spawn in WorldInfo")
	var bye: bool = await c.shutdown_and_close()
	check(bye, "Shutdown answered with Bye")
	check_eq(c.state, SimClient.State.CLOSED, "closed")
	if c.transport is SimIpcTransport:
		check_eq((c.transport as SimIpcTransport).exit_code, 0, "core exits with code 0 after Shutdown")


func test_ipc_connect_hello_open_world() -> void:
	await _connect_open("ipc")


func test_native_connect_hello_open_world() -> void:
	await _connect_open("native")


## Streams a seeded world twice and compares: chunk set, terrain bytes
## (determinism) and edge samples shared with neighbours (seams).
func _stream(transport: String) -> void:
	var why: String = SimHarness.unavailable(transport)
	if why != "" and skip(why):
		return
	var runs: Array[Dictionary] = []
	for run: int in 2:
		var c: SimClient = await SimHarness.connect_client(self, transport)
		if c == null:
			return
		var info: Dictionary = await SimHarness.open_world(self, c, SimProto.MODE_CREATE, "", SimHarness.config_json("suburb", "7"))
		if info.is_empty():
			return
		var got: Dictionary = {}   # Vector2i -> SimChunkData (latest)
		c.chunk_data.connect(func(ch: SimChunkData) -> void:
			if ch.has_terrain:
				got[ch.key()] = ch)
		var sp: Array = info["spawn"]
		c.set_viewer(float(sp[0]), float(sp[1]), float(sp[2]), 192.0, 64.0, true)
		# 192 m radius around the spawn: wait until the set stops growing.
		var last: int = -1
		var stable: int = 0
		var deadline: int = Time.get_ticks_msec() + 60000
		while Time.get_ticks_msec() < deadline and stable < 30:
			await tree.process_frame
			if got.size() == last and got.size() > 0:
				stable += 1
			else:
				stable = 0
				last = got.size()
		runs.append(got)
		await c.shutdown_and_close()
	if runs.size() < 2:
		return
	var a: Dictionary = runs[0]
	var b: Dictionary = runs[1]
	# 192 m radius: ~ pi*(3 chunks)^2 ~ 28+ chunks around the spawn.
	check(a.size() >= 25, "chunks streamed: %d" % a.size())
	check_eq(a.size(), b.size(), "same chunk count both runs")
	var identical: int = 0
	var seams: int = 0
	var seam_bad: int = 0
	for k: Vector2i in a:
		if not b.has(k):
			check(false, "chunk %s missing in run 2" % str(k))
			continue
		var ta: TerrainChunkData = (a[k] as SimChunkData).terrain
		var tb: TerrainChunkData = (b[k] as SimChunkData).terrain
		if ta.lod == tb.lod and ta.heights == tb.heights and ta.normals == tb.normals and ta.splat == tb.splat:
			identical += 1
		# Seam with the +X neighbour at equal LOD: our x = n-1 column == its x = 0 column.
		var nk := Vector2i(k.x + 1, k.y)
		if a.has(nk):
			var tn: TerrainChunkData = (a[nk] as SimChunkData).terrain
			if tn.lod == ta.lod:
				seams += 1
				for z: int in ta.n:
					if ta.height_at_index(ta.n - 1, z) != tn.height_at_index(0, z):
						seam_bad += 1
						break
		var nz := Vector2i(k.x, k.y + 1)
		if a.has(nz):
			var tz: TerrainChunkData = (a[nz] as SimChunkData).terrain
			if tz.lod == ta.lod:
				seams += 1
				for x: int in ta.n:
					if ta.height_at_index(x, ta.n - 1) != tz.height_at_index(x, 0):
						seam_bad += 1
						break
	check_eq(identical, a.size(), "byte-identical terrain in both runs (same seed)")
	check(seams >= 20, "seams compared: %d" % seams)
	check_eq(seam_bad, 0, "seams with mismatching edge heights")


func test_ipc_stream_determinism_and_seams() -> void:
	await _stream("ipc")


func test_native_stream_determinism_and_seams() -> void:
	await _stream("native")


## A crashed core (killed child) is detected and reported, not waited on.
## IPC only: the native core runs inside this process, so there is no child
## to kill and a Go panic ends the whole process (nothing left to detect).
func test_ipc_core_crash_detected() -> void:
	var why: String = SimHarness.unavailable("ipc")
	if why != "" and skip(why):
		return
	var c: SimClient = await SimHarness.connect_client(self, "ipc")
	if c == null:
		return
	await SimHarness.open_world(self, c, SimProto.MODE_CREATE, "", SimHarness.config_json("small", "3"))
	var failed: Array = []
	c.core_failed.connect(func(reason: String, _details: String) -> void: failed.append(reason))
	var t: SimIpcTransport = c.transport
	var pid: int = t.child_pid
	t.kill_child()
	var ok: bool = await SimHarness.wait_until(self, func() -> bool: return not failed.is_empty(), 3000)
	check(ok, "core_failed emitted within 3 s")
	check_eq(c.state, SimClient.State.FAILED, "client state FAILED")
	check(not SimHarness.pid_alive(pid), "no orphan core process")
	# Requests after the crash do not hang.
	var r: Dictionary = await c.wait_reply(c.get_stats(), 2000)
	check(r.is_empty(), "requests after a crash return immediately")


## A core that exits by itself (no kill, e.g. a panic) is detected too: we
## make it exit by closing its socket from the core side via Shutdown
## without the client expecting it. IPC only: the in-process native core has
## no process exit or socket to observe (see test_ipc_core_crash_detected).
func test_ipc_unexpected_exit_detected() -> void:
	var why: String = SimHarness.unavailable("ipc")
	if why != "" and skip(why):
		return
	var c: SimClient = await SimHarness.connect_client(self, "ipc")
	if c == null:
		return
	var failed: Array = []
	c.core_failed.connect(func(reason: String, _details: String) -> void: failed.append(reason))
	c.transport.send(SimProto.encode_shutdown(c.next_req()))   # behind the client's back
	var ok: bool = await SimHarness.wait_until(self, func() -> bool: return not failed.is_empty(), 5000)
	check(ok, "unexpected exit reported")



## Regression (CI flake): the core sends Bye and exits; the exit can be
## noticed before the Bye was read. Frames received before a failure must
## still be delivered so shutdown sees its Bye.
func test_frames_before_failure_are_delivered() -> void:
	var t := SimIpcTransport.new()
	t._asm.feed(SimProto.encode_shutdown(9).slice(0, 12))   # any whole frame
	t.status = SimTransport.Status.FAILED
	var out: Array[PackedByteArray] = []
	check_eq(t.poll(out, 1 << 20), 1, "buffered frame delivered after the failure")


# The last reply and EOF can arrive in the same frame. Keep the actual
# IPC buffering and close paths, with a deterministic peer response.
class ClosingPeer extends SimIpcTransport:
	func send(frame: PackedByteArray) -> void:
		if SimProto.frame_type(frame) == SimProto.SHUTDOWN:
			_asm.feed(SimProto._simple(SimProto.BYE, SimProto.frame_req(frame)))
			_fail("connection to the core closed")


func test_ipc_buffered_bye_stays_closed_on_later_frames() -> void:
	var c := SimClient.new()
	add(c)
	c.transport = ClosingPeer.new()
	c.transport.status = SimTransport.Status.OPEN
	c.state = SimClient.State.READY
	var events: Array[String] = []
	c.bye_received.connect(func() -> void: events.append("bye"))
	c.connection_failed.connect(func(reason: String) -> void: events.append(reason))
	check(await c.shutdown_and_close(), "delivered the buffered Bye")
	check_eq(c.state, SimClient.State.CLOSED, "completed shutdown")
	# GameWorld can yield once more for a pending overview request.
	await frames(2)
	check_eq(c.state, SimClient.State.CLOSED, "still closed after the extra frame")
	check_eq(events, ["bye"], "no spurious connection failure")


func test_ipc_socket_closed_between_update_and_poll() -> void:
	var t := SimIpcTransport.new()
	t._asm.feed(SimProto.encode_shutdown(9).slice(0, 12))
	t.status = SimTransport.Status.OPEN  # last known state, socket now disconnected
	var out: Array[PackedByteArray] = []
	check_eq(t.poll(out, 1 << 20), 1, "poll keeps the last complete frame")
	check_eq(t.status, SimTransport.Status.FAILED, "close detected immediately")
	check_eq(t.poll(out, 1 << 20), 0, "last frame delivered only once")


## Exported packages load the native library at runtime (not from Godot's
## startup extension list, where a missing library aborts the process). A
## runtime config whose library is missing is refused before Godot is asked
## to open it, with a message, so SimClient falls back to IPC.
func test_native_runtime_load_refuses_missing_library() -> void:
	var dir: String = SimHarness.temp_dir("gdext")
	var cfg_path: String = dir.path_join("probe.gdext")
	var lines: PackedStringArray = ["[configuration]", "entry_symbol = \"ultrareal_native_init\"", "compatibility_minimum = \"4.4\"", "reloadable = false", "", "[libraries]"]
	for k: String in ["macos", "linux.x86_64", "linux.arm64", "windows.x86_64", "windows.arm64"]:
		lines.append("%s = \"res://bin/libultrareal_native_missing.%s\"" % [k, k])
	var f := FileAccess.open(cfg_path, FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()
	var lib: String = SimNativeTransport.library_for_platform(cfg_path)
	check(lib.begins_with("res://bin/libultrareal_native_missing."), "library entry for this platform: %s" % lib)
	check_eq(SimNativeTransport.find_library(lib), "", "the library is not on disk")
	var note: String = SimNativeTransport.load_runtime_extension(cfg_path)
	check(note.contains("missing from the package"), "refused with a message: %s" % note)
	check(not GDExtensionManager.is_extension_loaded(cfg_path), "Godot was not asked to load it")
	var saved: String = SimNativeTransport.load_note
	SimNativeTransport.load_note = note
	var shown: String = SimClient.native_fallback_note()
	SimNativeTransport.load_note = saved
	check(shown.contains("missing from the package") and shown.ends_with("using IPC"), "fallback message: %s" % shown)
	SimHarness.remove_dir(dir)
