class_name SimClient
extends Node
## Client side of the core protocol (docs/PROTOCOL.md) behind one API, over
## either transport (IPC child process or native GDExtension).
##
## Large ChunkData and Overview frames decode on WorkerThreadPool threads
## (pure data, no scene access). The main thread dispatches replies.
## Received frames are kept in arrival order: a frame is dispatched (signal
## emitted) only after every earlier frame was, so a ChunkDrop can never
## overtake the ChunkData it follows. Draining has a per-frame time budget
## ([member drain_budget_ms]); when the inbox is full the client stops reading
## and the core's outbox applies backpressure. The main thread never waits on
## the core: requests are fire-and-forget, replies arrive as signals or via
## the [method wait_reply] coroutine.

signal connected(hello: Dictionary)
## Connecting or the handshake failed (no core, version mismatch, timeout).
signal connection_failed(reason: String)
## The core died or the connection broke while in use (crash detection).
signal core_failed(reason: String, details: String)
signal world_info(msg: Dictionary)
signal chunk_data(chunk: SimChunkData)
signal chunk_drop(cx: int, cz: int)
signal env_state(state: EnvState)
signal structural_update(building: int, components: PackedInt32Array, states: PackedByteArray)
signal save_result(msg: Dictionary)
signal stats_received(json_text: String)
## A background map request can finish after its caller stopped waiting.
## The reply is available via wait_reply just like any other response.
signal overview_available(req: int)
signal reset_result(msg: Dictionary)
signal snapshot_result(msg: Dictionary)
## Population (rendering is a follow-up; the client tolerates and exposes them):
## NpcBatch {ids, pos (f64 xyz), heading, speed, activity, flags}.
signal vehicle_batch(calendar: float, vehicles: PackedByteArray)
signal npc_batch(msg: Dictionary)
## NpcIdentity: people entering the active set ([{id, household, ..., name}]).
signal npc_identity(people: Array)
## NpcPlace: building / purpose / storey / room per person.
signal npc_place(places: Array)
signal bye_received
## Emitted right before the client asks the core to commit (Save, snapshot
## clone, Shutdown, the answer to a SaveRequest). Handlers append the state
## only the client knows to [member events] (SimWorld: debris in flight,
## DebrisMoving); the batch is flushed before the request, so the commit
## includes it (the core handles frames in order).
signal before_commit
## The core asked for the in-flight report before an autosave (SaveRequest);
## the client has answered (report + Save kind auto, req 0).
signal save_requested(kind: int)

enum State { IDLE, CONNECTING, HANDSHAKE, READY, CLOSING, CLOSED, FAILED }

## Transport preference when [method start] gets none: command line
## `--sim-transport=native|ipc|auto`, then $ULTRAREAL_TRANSPORT, then the
## Settings value `sim_transport`, then "auto" (native when the library is
## loaded, else IPC; native falls back to IPC if it cannot start).
static func preferred_transport() -> String:
	for a: String in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a.begins_with("--sim-transport="):
			return a.get_slice("=", 1)
	var env: String = OS.get_environment("ULTRAREAL_TRANSPORT")
	if env != "":
		return env
	var st: Node = Engine.get_main_loop().root.get_node_or_null("/root/Settings") if Engine.get_main_loop() is SceneTree else null
	if st != null:
		return str(st.call("get_value", "sim_transport", "auto"))
	return "auto"


var state: int = State.IDLE
var transport: SimTransport
var transport_name: String = ""
var hello: Dictionary = {}
var last_error: String = ""
## Fallback note when the preferred transport could not be used.
var transport_note: String = ""
## Set when Shutdown ended with a clean core exit but its Bye was not read.
var shutdown_clean_exit: bool = false

## Main-thread budget per frame for draining and dispatching frames (ms).
var drain_budget_ms: float = 2.0
## Bytes read from the transport per frame at most.
var max_poll_bytes: int = 4 << 20
## ChunkData and Overview frames at least this big decode on a worker.
var worker_decode_bytes: int = 16384
## Maximum frames received but not yet dispatched (backpressure beyond).
var max_inbox: int = 64
## Send Tick(dt) every frame while READY.
var tick_enabled: bool = true
## SetViewer throttle: at most every interval, and only after moving this far
## (or a radius change).
var viewer_min_interval_ms: int = 200
var viewer_min_move_m: float = 2.0
var connect_timeout_ms: int = 25000
## Extra flags for an IPC core (e.g. ["--autosave", "2s"]).
var ipc_extra_args: PackedStringArray = PackedStringArray()
var handshake_timeout_ms: int = 10000

## Events reported by gameplay; flushed as one ReportEvents per physics tick.
var events := SimProto.EventBatch.new()

# Statistics (diagnostics overlay, benchmarks).
var stat_frames: int = 0
var stat_bytes: int = 0
var stat_chunks: int = 0
var stat_events_sent: int = 0
var stat_report_frames: int = 0
var stat_save_requests: int = 0
var stat_pump_ms: float = 0.0          # main-thread drain+dispatch time, last frame
var stat_pump_ms_max: float = 0.0
var stat_decode_worker_ms: float = 0.0 # cumulative worker decode time
var stat_inbox: int = 0
## Longest single dispatch (signal handlers included) per message type name,
## ms, since the last reset (profiling main-thread spikes).
var stat_dispatch_max_ms: Dictionary = {}

class InboxItem:
	var frame: PackedByteArray
	var task: int = -1
	var msg: Dictionary = {}
	var decode_us: int = 0

var _inbox: Array[InboxItem] = []
var _raw: Array[PackedByteArray] = []
var _next_req: int = 1
var _replies: Dictionary = {}       # req -> msg (bounded)
var _t_state: int = 0
var _hello_req: int = 0
var _viewer_sent: bool = false
var _viewer_last := PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0])
var _viewer_t: int = 0
var _t_tick_us: int = 0
var _tick_frame := SimProto.encode_tick(0, 0.0)


func _ready() -> void:
	process_priority = -100   # drain before the world consumes the data
	process_physics_priority = 100   # flush events after gameplay reported them
	# Replies (SaveResult, ResetResult, SnapshotResult, Bye) must arrive while
	# the tree is paused (pause menu: save, snapshots, quit). Only the Tick
	# stops while paused, so the world's time does not advance.
	process_mode = Node.PROCESS_MODE_ALWAYS


## Starts connecting with [param pref] ("auto", "native", "ipc"); progress is
## driven by _process. Use [method connect_core] to await the result.
func start(pref: String = "") -> void:
	if state != State.IDLE and state != State.CLOSED and state != State.FAILED:
		return
	if pref == "":
		pref = preferred_transport()
	transport_note = ""
	var use_native: bool = pref == "native" or (pref == "auto" and SimNativeTransport.available())
	if use_native and not SimNativeTransport.available():
		transport_note = native_fallback_note()
		use_native = false
	transport = SimNativeTransport.new() if use_native else SimIpcTransport.new()
	if transport is SimIpcTransport:
		(transport as SimIpcTransport).extra_args = ipc_extra_args
	var err: String = transport.open()
	if err != "" and use_native:
		transport_note = "native transport failed (%s); using IPC" % err
		transport = SimIpcTransport.new()
		(transport as SimIpcTransport).extra_args = ipc_extra_args
		err = transport.open()
	transport_name = transport.name
	if transport_note != "":
		push_warning("SimClient: " + transport_note)
	if err != "":
		_set_failed(err, false)
		return
	state = State.CONNECTING
	_t_state = Time.get_ticks_msec()


## Shown when native was asked for but the library is not available.
static func native_fallback_note() -> String:
	var why: String = SimNativeTransport.load_note
	return "native core library not available%s; using IPC" % ((" (" + why + ")") if why != "" else "")


## Connects and completes the Hello handshake. Returns true when READY.
func connect_core(pref: String = "") -> bool:
	start(pref)
	while state == State.CONNECTING or state == State.HANDSHAKE:
		await get_tree().process_frame
	return state == State.READY


func is_ready() -> bool:
	return state == State.READY


func next_req() -> int:
	var r: int = _next_req
	_next_req = (_next_req % 0x7FFFFFFF) + 1
	return r


func send_frame(frame: PackedByteArray) -> void:
	if transport != null and (state == State.READY or state == State.HANDSHAKE or state == State.CLOSING):
		transport.send(frame)


# --- requests --------------------------------------------------------------------

func open_world(mode: int, save_dir: String, config_json: String) -> int:
	var req: int = next_req()
	_viewer_sent = false
	send_frame(SimProto.encode_open_world(req, mode, save_dir, config_json))
	return req


## Sends SetViewer (world float64 position) when due; returns true if sent.
func set_viewer(x: float, y: float, z: float, load_radius_m: float, detail_radius_m: float, force: bool = false) -> bool:
	if state != State.READY:
		return false
	var now: int = Time.get_ticks_msec()
	if not force and _viewer_sent:
		# The viewer is sampled every draw, but even a changed radius
		# waits for the next send window.
		if now - _viewer_t < viewer_min_interval_ms:
			return false
		var moved: float = Vector2(x - _viewer_last[0], z - _viewer_last[2]).length() + absf(y - _viewer_last[1])
		var radius_changed: bool = load_radius_m != _viewer_last[3] or detail_radius_m != _viewer_last[4]
		if moved < viewer_min_move_m and not radius_changed:
			return false
	_viewer_last[0] = x
	_viewer_last[1] = y
	_viewer_last[2] = z
	_viewer_last[3] = load_radius_m
	_viewer_last[4] = detail_radius_m
	_viewer_t = now
	_viewer_sent = true
	send_frame(SimProto.encode_set_viewer(0, x, y, z, load_radius_m, detail_radius_m))
	return true


## Save: the in-flight report (before_commit) and every pending event go
## first, so the SaveResult covers everything the client did until now.
func save(kind: int, save_name: String = "") -> int:
	var req: int = next_req()
	_prepare_commit()
	send_frame(SimProto.encode_save(req, kind, save_name))
	return req


## Reports what only the client knows (before_commit) and sends every
## pending event now, ahead of a request that commits.
func _prepare_commit() -> void:
	if state != State.READY:
		return
	before_commit.emit()
	flush_events()


func get_stats() -> int:
	var req: int = next_req()
	send_frame(SimProto.encode_get_stats(req))
	return req


## GetRoute: a walkable route on the settlement's walkways between two world
## positions; the reply (Route: ok, error, length_m, points, kinds) arrives
## through [method wait_reply].
func get_route(from_x: float, from_z: float, to_x: float, to_z: float) -> int:
	var req: int = next_req()
	send_frame(SimProto.encode_get_route(req, from_x, from_z, to_x, to_z))
	return req


func env_control(ctl: Dictionary) -> void:
	send_frame(SimProto.encode_env_control(0, JSON.stringify(ctl)))


func reset_chunks(chunks: PackedInt32Array) -> int:
	var req: int = next_req()
	send_frame(SimProto.encode_reset(req, SimProto.RESET_CHUNKS, chunks))
	return req


func reset_world() -> int:
	var req: int = next_req()
	send_frame(SimProto.encode_reset(req, SimProto.RESET_WORLD, PackedInt32Array()))
	return req


## Pending events go first (a restore discards them with the rest of the
## current state instead of applying them to the restored world); a clone
## commits, so it gets the in-flight report like Save.
func snapshot_op(op: int, name_or_dir: String) -> int:
	var req: int = next_req()
	if op == SimProto.SNAP_CLONE:
		_prepare_commit()
	else:
		flush_events()
	send_frame(SimProto.encode_snapshot_op(req, op, name_or_dir))
	return req


## Sends pending events now (normally done once per physics tick).
func flush_events() -> void:
	if events.is_empty() or state != State.READY:
		return
	send_frame(SimProto.encode_report_events(0, events))
	stat_events_sent += events.count
	stat_report_frames += 1
	events.clear()


## Waits for the reply to [param req] (any type). Returns {} on timeout or
## when the core fails meanwhile.
func wait_reply(req: int, timeout_ms: int = 10000) -> Dictionary:
	var deadline: int = Time.get_ticks_msec() + timeout_ms
	while not _replies.has(req):
		if Time.get_ticks_msec() > deadline or state == State.FAILED or state == State.CLOSED or state == State.IDLE:
			return {}
		await get_tree().process_frame
	var m: Dictionary = _replies[req]
	_replies.erase(req)
	return m


## Commits and stops the core: Shutdown, wait for Bye (bounded), close the
## transport. Returns true if Bye arrived.
func shutdown_and_close(timeout_ms: int = 15000) -> bool:
	if transport == null or state == State.CLOSED or state == State.IDLE:
		return false
	var got_bye: bool = false
	if state == State.READY:
		_prepare_commit()
		var req: int = next_req()
		state = State.CLOSING
		transport.send(SimProto.encode_shutdown(req))
		var deadline: int = Time.get_ticks_msec() + timeout_ms
		while Time.get_ticks_msec() < deadline:
			if _replies.has(req):
				got_bye = int((_replies[req] as Dictionary)["type"]) == SimProto.BYE
				break
			if transport.status == SimTransport.Status.FAILED:
				_pump(1e9)   # the Bye may already be buffered
				got_bye = _replies.has(req)
				if not got_bye and transport is SimIpcTransport:
					(transport as SimIpcTransport).wait_exit(3000)
				if not got_bye and transport is SimIpcTransport and (transport as SimIpcTransport).clean_exit:
					# The core answers Shutdown only after committing and then exits
					# with 0; a Bye lost with the closing socket is not a failure.
					push_warning("SimClient: core exited cleanly after Shutdown; Bye not read")
					shutdown_clean_exit = true
					got_bye = true
				break
			await get_tree().process_frame
	close()
	return got_bye


## Closes immediately (no commit handshake; the core still commits when its
## connection closes / on ur_shutdown).
func close() -> void:
	for it: InboxItem in _inbox:
		if it.task >= 0:
			WorkerThreadPool.wait_for_task_completion(it.task)
	_inbox.clear()
	if transport != null:
		transport.close()
	if state != State.FAILED:
		state = State.CLOSED


func _exit_tree() -> void:
	if transport != null and (state == State.READY or state == State.HANDSHAKE):
		flush_events()
		transport.send(SimProto.encode_shutdown(next_req()))
	close()


# --- frame loop ------------------------------------------------------------------

func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"sim_client.proc", t0)


func _process_body(delta: float) -> void:
	# IPC can retain FAILED after delivering Bye and seeing EOF together.
	# A scene waiting one more frame must not reopen a completed shutdown.
	if transport == null or state == State.CLOSED:
		return
	var update_start := FrameProbe.begin()
	transport.update()
	if update_start:
		FrameProbe.count(&"client_update_us", Time.get_ticks_usec() - update_start)
	match state:
		State.CONNECTING:
			if transport.status == SimTransport.Status.OPEN:
				state = State.HANDSHAKE
				_t_state = Time.get_ticks_msec()
				_hello_req = next_req()
				transport.send(SimProto.encode_hello(_hello_req))
			elif transport.status == SimTransport.Status.FAILED:
				_set_failed(transport.error, false)
				return
			elif Time.get_ticks_msec() - _t_state > connect_timeout_ms:
				transport.close()
				_set_failed("connecting to the core timed out", false)
				return
		State.HANDSHAKE:
			if Time.get_ticks_msec() - _t_state > handshake_timeout_ms:
				_set_failed("no HelloAck from the core", false)
				return
	if transport.status == SimTransport.Status.FAILED and state != State.FAILED and state != State.CLOSING:
		_pump(drain_budget_ms, FrameProbe.enabled)   # deliver what arrived before the failure
		_set_failed(transport.error, state == State.READY)
		return
	_pump(drain_budget_ms, FrameProbe.enabled)
	# Tick carries real elapsed time (the core applies time_scale itself);
	# `delta` would be scaled by Engine.time_scale during slow motion.
	var now_us: int = Time.get_ticks_usec()
	var real_dt: float = float(now_us - _t_tick_us) / 1e6 if _t_tick_us > 0 else delta
	_t_tick_us = now_us
	if state == State.READY and tick_enabled and not get_tree().paused:
		var tick_start := FrameProbe.begin()
		_encode_elapsed(real_dt)
		var send_start := FrameProbe.begin()
		send_frame(_tick_frame)
		if tick_start:
			FrameProbe.count(&"client_tick_send_us", Time.get_ticks_usec() - send_start)
			FrameProbe.count(&"client_tick_encode_us", send_start - tick_start)


# Tick request zero always has the same header. Both live transports
# consume bytes before send returns. Keep this buffer private per client.
func _encode_elapsed(real_dt: float) -> void:
	_tick_frame.encode_double(12, clampf(real_dt, 0.0, 1.0))


func _physics_process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_physics_process_body(delta)
	FrameProbe.end(&"sim_client.phys", t0)


func _physics_process_body(_delta: float) -> void:
	flush_events()


## Reads and dispatches frames within [param budget_ms]; returns frames dispatched.
func pump(budget_ms: float) -> int:
	return _pump(budget_ms)


func _pump(budget_ms: float, trace: bool = false) -> int:
	var t0: int = Time.get_ticks_usec()
	if _inbox.size() < max_inbox:
		_raw.clear()
		var poll_start := Time.get_ticks_usec() if trace else 0
		transport.poll(_raw, max_poll_bytes)
		if trace:
			FrameProbe.count(&"client_poll_us", Time.get_ticks_usec() - poll_start)
			FrameProbe.count(&"client_frames", _raw.size())
			if transport is SimNativeTransport:
				FrameProbe.count(&"client_native_us", (transport as SimNativeTransport).last_native_us)
		for f: PackedByteArray in _raw:
			var it := InboxItem.new()
			it.frame = f
			stat_frames += 1
			stat_bytes += f.size()
			if f.size() >= worker_decode_bytes:
				var kind: int = SimProto.frame_type(f)
				if kind == SimProto.CHUNK_DATA or kind == SimProto.OVERVIEW:
					var submit_start := Time.get_ticks_usec() if trace else 0
					it.task = ThreadGuard.task(SimClient._decode_task.bind(it), "map or chunk decode")
					if trace:
						FrameProbe.count(&"client_submit_us", Time.get_ticks_usec() - submit_start)
			_inbox.append(it)
	var received_at := Time.get_ticks_usec() if trace else 0
	var dispatch_us := 0
	var n: int = 0
	while not _inbox.is_empty():
		var it: InboxItem = _inbox[0]
		if it.task >= 0:
			if not WorkerThreadPool.is_task_completed(it.task):
				break
			WorkerThreadPool.wait_for_task_completion(it.task)
			it.task = -1
			stat_decode_worker_ms += it.decode_us * 0.001
		elif it.msg.is_empty():
			it.msg = SimProto.decode(it.frame)
		_inbox.pop_front()
		var td: int = Time.get_ticks_usec()
		_dispatch(it.msg)
		var duration := Time.get_ticks_usec() - td
		var kind := int(it.msg.get("type", -1))
		if trace:
			dispatch_us += duration
			# A worker may have decoded this reply several frames ago.
			# Keep the type with the slowest callback, even across pumps.
			if duration > int(FrameProbe.counts.get(&"client_slowest_us", -1)):
				FrameProbe.counts[&"client_slowest_us"] = duration
				FrameProbe.counts[&"client_slowest_type"] = kind
		var dms: float = float(duration) * 0.001
		var tn: String = SimProto.type_name(kind)
		if dms > float(stat_dispatch_max_ms.get(tn, 0.0)):
			stat_dispatch_max_ms[tn] = dms
		n += 1
		if float(Time.get_ticks_usec() - t0) * 0.001 >= budget_ms:
			break
	stat_inbox = _inbox.size()
	stat_pump_ms = float(Time.get_ticks_usec() - t0) * 0.001
	if trace:
		FrameProbe.count(&"client_receive_us", received_at - t0)
		FrameProbe.count(&"client_dispatch_us", dispatch_us)
		FrameProbe.count(&"client_dispatched", n)
		FrameProbe.count(&"client_inbox_us", roundi(stat_pump_ms * 1000.0) - (received_at - t0) - dispatch_us)
	stat_pump_ms_max = maxf(stat_pump_ms_max, stat_pump_ms)
	return n


static func _decode_task(it: InboxItem) -> void:
	var t: int = Time.get_ticks_usec()
	it.msg = SimProto.decode(it.frame)
	it.frame = PackedByteArray()
	it.decode_us = Time.get_ticks_usec() - t


func _dispatch(m: Dictionary) -> void:
	if not ThreadGuard.main("SimClient._dispatch"):
		return
	if m.has("decode_error"):
		push_warning("SimClient: dropped malformed %s frame: %s" % [SimProto.type_name(int(m["type"])), m["decode_error"]])
		return
	var t: int = int(m["type"])
	var req: int = int(m["req"])
	if req != 0 and t >= 0x80:
		_replies[req] = m
		if _replies.size() > 256:
			_replies.erase(_replies.keys()[0])
	match t:
		SimProto.HELLO_ACK:
			if req == _hello_req and state == State.HANDSHAKE:
				hello = m
				if int(m["proto_version"]) != SimProto.VERSION:
					_set_failed("core speaks protocol %d, this client %d (%s)" % [int(m["proto_version"]), SimProto.VERSION, m["core_version"]], false)
					return
				state = State.READY
				connected.emit(m)
		SimProto.WORLD_INFO:
			world_info.emit(m)
		SimProto.CHUNK_DATA:
			stat_chunks += 1
			chunk_data.emit(m["chunk"])
		SimProto.CHUNK_DROP:
			chunk_drop.emit(int(m["cx"]), int(m["cz"]))
		SimProto.ENV_STATE:
			env_state.emit(m["state"])
		SimProto.STRUCTURAL_UPDATE:
			structural_update.emit(int(m["building"]), m["components"], m["states"])
		SimProto.SAVE_RESULT:
			save_result.emit(m)
		SimProto.STATS:
			stats_received.emit(str(m["json"]))
		SimProto.OVERVIEW:
			overview_available.emit(req)
		SimProto.RESET_RESULT:
			reset_result.emit(m)
		SimProto.SNAPSHOT_RESULT:
			snapshot_result.emit(m)
		SimProto.VEHICLE_BATCH:
			vehicle_batch.emit(m["calendar"], m["vehicles"])
		SimProto.NPC_BATCH:
			npc_batch.emit(m)
		SimProto.NPC_IDENTITY:
			npc_identity.emit(m["people"])
		SimProto.NPC_PLACE:
			npc_place.emit(m["places"])
		SimProto.BYE:
			bye_received.emit()
		SimProto.SAVE_REQUEST:
			# Autosave with debris in flight: report it, then Save (req 0: the
			# result arrives like the core's own autosave result).
			if state == State.READY:
				stat_save_requests += 1
				_prepare_commit()
				send_frame(SimProto.encode_save(0, int(m["kind"]), ""))
				save_requested.emit(int(m["kind"]))


func _set_failed(reason: String, was_running: bool) -> void:
	last_error = reason
	var details: String = transport.diagnostics() if transport != null else ""
	if transport != null:
		transport.close()   # keeps FAILED; never leaves an orphan child behind
	state = State.FAILED
	if was_running:
		core_failed.emit(reason, details)
	else:
		connection_failed.emit(reason)
