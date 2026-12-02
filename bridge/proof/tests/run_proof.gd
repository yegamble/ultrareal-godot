## Headless integration proof for one transport. Exits non-zero on failure.
##
##   godot --headless --path bridge/proof --script res://tests/run_proof.gd -- --transport=native|ipc [--mode=test|bench|hold]
##
## test : Hello->HelloAck, echo, 8 x 300 KB blobs produced on a Go goroutine and
##        drained on the main thread across frames (bytes verified), stats, Shutdown->Bye.
## bench: prints "RESULT {json}" lines (latency, throughput, drain cost, conversion, GC hitches).
## hold : opens the transport, prints "HOLD child_pid=<pid>" and idles until killed
##        (used by run_tests.sh to verify that no orphan server survives Godot).
extends SceneTree

const Proto := preload("res://tests/proto.gd")
const NativeTransport := preload("res://tests/native_transport.gd")
const IpcTransport := preload("res://tests/ipc_transport.gd")
const Bench := preload("res://tests/bench.gd")

var _failures := 0


func _initialize() -> void:
	_main.call_deferred()


func _arg(key: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + key + "="):
			return a.substr(key.length() + 3)
	return def


func check(cond: bool, what: String) -> void:
	if cond:
		print("  PASS ", what)
	else:
		_failures += 1
		printerr("  FAIL ", what)


func _main() -> void:
	var which := _arg("transport", "native")
	var mode := _arg("mode", "test")
	var t: RefCounted = NativeTransport.new() if which == "native" else IpcTransport.new()
	print("== %s transport, mode %s, Godot %s" % [which, mode, Engine.get_version_info()["string"]])
	t.set("max_poll_bytes", int(_arg("max-poll", str(4 << 20))))
	var only := _arg("only", "")
	var err: String = t.open()
	if err != "":
		printerr("FAIL open: ", err)
		quit(2)
		return
	if mode == "hold":
		print("HOLD child_pid=%d" % (t.get("child_pid") if which == "ipc" else -1))
		while true:
			await process_frame
			var sink: Array[PackedByteArray] = []
			t.poll_frames(sink)
			OS.delay_msec(10)
	if mode == "bench":
		await Bench.new(self, t).run_all(only)
	else:
		await _test(t)
	t.close()
	if which == "ipc":
		print("CHILD_PID %d" % t.get("child_pid"))
	if _failures > 0:
		printerr("RESULT: FAIL (%d)" % _failures)
		quit(1)
	else:
		print("RESULT: PASS")
		quit(0)


## Polls until a frame of the wanted type arrives (other frames are kept in
## `stash`). Returns an empty array on timeout.
func wait_for(t: RefCounted, type: int, req: int, stash: Array[PackedByteArray], timeout_ms := 5000) -> PackedByteArray:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		for i in stash.size():
			var f := stash[i]
			if Proto.ftype(f) == type and Proto.freq(f) == req:
				stash.remove_at(i)
				return f
		if t.poll_frames(stash) == 0:
			await process_frame
	return PackedByteArray()


func _test(t: RefCounted) -> void:
	var stash: Array[PackedByteArray] = []
	# 1. Hello -> HelloAck
	t.send(Proto.hello(1))
	var ack := await wait_for(t, Proto.T_HELLO_ACK, 1, stash)
	check(ack.size() > 0, "HelloAck received")
	if ack.size() > 0:
		check(ack.decode_u32(12) == Proto.PROTO_VERSION, "HelloAck proto_version == %d" % Proto.PROTO_VERSION)
		check(ack.decode_u32(16) == Proto.GEN_VERSION, "HelloAck gen_version == %d" % Proto.GEN_VERSION)
		check(Proto.read_str(ack, 20).begins_with(Proto.CORE_VERSION_PREFIX), "HelloAck core_version '%s' (real engine)" % Proto.read_str(ack, 20))
		check(ack.size() == 4 + ack.decode_u32(0), "HelloAck length prefix consistent")

	# 2. Echo of arbitrary bytes, all 256 values.
	var payload := PackedByteArray()
	for i in 4096:
		payload.append((i * 7 + 3) & 0xFF)
	t.send(Proto.frame(Proto.T_ECHO, 2, payload))
	var echo := await wait_for(t, Proto.T_ECHO_REPLY, 2, stash)
	check(echo.slice(Proto.HEADER) == payload, "Echo of 4096 bytes is byte-identical")

	# 3. 8 x 300 KB chunk-like blobs generated on a Go goroutine, drained on the main thread.
	const COUNT := 8
	const NFLOATS := 76800  # 25600 Vector3 = 307200 bytes of float32
	const SEED := 4242
	var t0 := Time.get_ticks_usec()
	t.send(Proto.generate(7, COUNT, NFLOATS, SEED))
	var send_us := Time.get_ticks_usec() - t0
	check(send_us < 5000, "Generate request returns immediately (%d us), production is async" % send_us)
	var blobs: Array[PackedByteArray] = []
	var frames_waited := 0
	var polls_with_data := 0
	var deadline := Time.get_ticks_msec() + 10000
	while blobs.size() < COUNT and Time.get_ticks_msec() < deadline:
		var got: Array[PackedByteArray] = []
		if t.poll_frames(got) > 0:
			polls_with_data += 1
		for f in got:
			if Proto.ftype(f) == Proto.T_BLOB:
				blobs.append(f)
			else:
				stash.append(f)
		if blobs.size() < COUNT:
			await process_frame
			frames_waited += 1
	check(blobs.size() == COUNT, "received %d/%d blobs (over %d process frames, %d non-empty polls)" % [blobs.size(), COUNT, frames_waited, polls_with_data])
	var all_ok := true
	for i in blobs.size():
		var b := blobs[i]
		var p := b.slice(Proto.HEADER)
		var ok := b.size() == Proto.HEADER + 16 + NFLOATS * 4
		ok = ok and p.decode_u32(0) == 7 and p.decode_u32(4) == i and p.decode_u32(8) == SEED and p.decode_u32(12) == NFLOATS
		var floats := p.slice(16).to_float32_array()
		ok = ok and floats.size() == NFLOATS
		if ok:
			for k in NFLOATS:
				if floats[k] != Proto.blob_value(SEED, i, k):
					ok = false
					printerr("    blob %d float %d = %f, want %f" % [i, k, floats[k], Proto.blob_value(SEED, i, k)])
					break
		all_ok = all_ok and ok
	check(all_ok, "all blob headers in order and all %d floats exact" % (COUNT * NFLOATS))

	# 4. Stats (real GetStats/Stats message).
	t.send(Proto.frame(Proto.T_GET_STATS, 3))
	var stats := await wait_for(t, Proto.T_STATS, 3, stash)
	var parsed: Variant = JSON.parse_string(Proto.read_str(stats, 12)) if stats.size() > 0 else null
	check(parsed is Dictionary and parsed.has("goroutines"), "Stats JSON: %s" % str(parsed))

	# 5. A real world: open an in-memory suburb, stream chunks around the origin.
	t.send(Proto.open_world(5, '{"seed":"7","preset":"small"}'))
	var wi := await wait_for(t, Proto.T_WORLD_INFO, 5, stash, 30000)
	check(wi.size() > Proto.HEADER and wi[Proto.HEADER] == 1, "OpenWorld -> WorldInfo ok")
	t.send(Proto.set_viewer(0.0, 0.0, 96.0, 48.0))
	var chunks := 0
	var cdeadline := Time.get_ticks_msec() + 30000
	while chunks < 4 and Time.get_ticks_msec() < cdeadline:
		var got: Array[PackedByteArray] = []
		if t.poll_frames(got) == 0:
			await process_frame
		for f in got:
			if Proto.ftype(f) == Proto.T_CHUNK_DATA:
				chunks += 1
	check(chunks >= 4, "streamed %d ChunkData frames from the real engine" % chunks)

	# 6. Shutdown -> Bye
	t.send(Proto.frame(Proto.T_SHUTDOWN, 4))
	var bye := await wait_for(t, Proto.T_BYE, 4, stash, 15000)
	check(bye.size() == Proto.HEADER, "Bye received")
	var unexpected := 0
	for f in stash:
		if Proto.ftype(f) != Proto.T_CHUNK_DATA and Proto.ftype(f) != Proto.T_CHUNK_DROP:
			unexpected += 1
	check(unexpected == 0, "no unexpected frames (%d)" % unexpected)
