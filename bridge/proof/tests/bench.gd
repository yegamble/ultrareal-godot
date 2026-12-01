## Integration measurements for one transport. Each result is printed as one
## "RESULT {json}" line so scripts can collect it.
extends RefCounted

const Proto := preload("res://tests/proto.gd")

var _tree: SceneTree
var _t: RefCounted
var _req := 1000
var _stash: Array[PackedByteArray] = []


func _init(tree: SceneTree, transport: RefCounted) -> void:
	_tree = tree
	_t = transport


func _emit(kind: String, data: Dictionary) -> void:
	data["bench"] = kind
	data["transport"] = _t.get("name")
	print("RESULT ", JSON.stringify(data))


static func _pct(sorted: Array, p: float) -> float:
	if sorted.is_empty():
		return 0.0
	return float(sorted[mini(sorted.size() - 1, int(p * sorted.size()))])


## Busy-polls (no frame yield) for the reply; returns it or empty on timeout.
func _wait_busy(type: int, req: int, timeout_ms := 5000) -> PackedByteArray:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while true:
		for i in _stash.size():
			if Proto.ftype(_stash[i]) == type and Proto.freq(_stash[i]) == req:
				var f := _stash[i]
				_stash.remove_at(i)
				return f
		if _t.poll_frames(_stash) == 0:
			if Time.get_ticks_msec() > deadline:
				return PackedByteArray()
	return PackedByteArray()


func _echo_payload(size: int) -> PackedByteArray:
	var p := PackedByteArray()
	p.resize(size)
	for i in range(0, size, 4096):
		p[i] = i & 0xFF
	return p


func run_all(only: String) -> void:
	_t.send(Proto.hello(1))
	_wait_busy(Proto.T_HELLO_ACK, 1)
	if only == "" or only == "rtt":
		rtt_small()
	if only == "" or only == "echo":
		echo_throughput()
	if only == "" or only == "push":
		await push_throughput()
	if only == "" or only == "drain":
		await drain_cost()
	if only == "" or only == "conv":
		conversion()
	if only == "" or only == "gc":
		await gc_hitches()


## Round trip of a small frame (12-byte header + 32-byte payload), sequential.
func rtt_small() -> void:
	var payload := _echo_payload(32)
	var samples: Array[int] = []
	for i in 2100:
		_req += 1
		var t0 := Time.get_ticks_usec()
		_t.send(Proto.frame(Proto.T_ECHO, _req, payload))
		var r := _wait_busy(Proto.T_ECHO_REPLY, _req)
		var dt := Time.get_ticks_usec() - t0
		if r.is_empty():
			push_error("rtt timeout")
			return
		if i >= 100:  # warm-up
			samples.append(dt)
	samples.sort()
	_emit("rtt_small", {"n": samples.size(), "p50_us": _pct(samples, 0.5), "p99_us": _pct(samples, 0.99),
		"max_us": samples[-1], "frame_bytes": 44})


## Sequential echo round trips of large frames: payload MB/s one way
## (each byte crosses the boundary twice).
func echo_throughput() -> void:
	for size: int in [64 << 10, 256 << 10, 1 << 20]:
		var payload := _echo_payload(size)
		var iters: int = maxi(16, (32 << 20) / size)
		var t0 := Time.get_ticks_usec()
		for i in iters:
			_req += 1
			_t.send(Proto.frame(Proto.T_ECHO, _req, payload))
			var r := _wait_busy(Proto.T_ECHO_REPLY, _req)
			if r.size() != size + Proto.HEADER:
				push_error("echo size mismatch")
				return
		var sec := (Time.get_ticks_usec() - t0) / 1e6
		_emit("echo_throughput", {"frame_payload": size, "iters": iters,
			"mb_per_s": snappedf(size * iters / sec / 1e6, 0.1), "roundtrip_us": snappedf(sec * 1e6 / iters, 1)})


## Go goroutine pushes `count` frames; the main thread drains as fast as it
## can (busy loop, frames split). Measures core->Godot throughput.
func push_throughput() -> void:
	for size: int in [64 << 10, 256 << 10, 1 << 20]:
		var nfloats := size / 4
		var count: int = maxi(16, (64 << 20) / size)
		_req += 1
		var got := 0
		var t0 := Time.get_ticks_usec()
		_t.send(Proto.generate(_req, count, nfloats, 1))
		var deadline := Time.get_ticks_msec() + 20000
		while got < count and Time.get_ticks_msec() < deadline:
			var frames: Array[PackedByteArray] = []
			got += _t.poll_frames(frames)
		var sec := (Time.get_ticks_usec() - t0) / 1e6
		_emit("push_throughput", {"frame_payload": size + 16, "count": count, "received": got,
			"mb_per_s": snappedf((size + 16) * got / sec / 1e6, 0.1)})
		await _tree.process_frame


## Main-thread cost of draining N already-queued frames in one poll_frames
## call (poll + split into PackedByteArrays). For IPC, data larger than the
## socket buffers cannot be queued, so the cost is measured as the sum of the
## poll calls (excluding time waiting for bytes to arrive).
func drain_cost() -> void:
	for cfg: Array in [[1, 4096], [10, 4096], [100, 4096], [10, 65536], [100, 65536]]:
		var n: int = cfg[0]
		var size: int = cfg[1]
		var costs: Array[int] = []
		for rep in 7:
			_req += 1
			_t.send(Proto.generate(_req, n, size / 4, 2))
			OS.delay_msec(60)  # let the producer finish queuing
			var got := 0
			var busy := 0
			var calls := 0
			var deadline := Time.get_ticks_msec() + 5000
			while got < n and Time.get_ticks_msec() < deadline:
				var frames: Array[PackedByteArray] = []
				var t0 := Time.get_ticks_usec()
				var k: int = _t.poll_frames(frames)
				var dt := Time.get_ticks_usec() - t0
				if k > 0:
					busy += dt
					calls += 1
					got += k
			costs.append(busy)
		costs.sort()
		_emit("drain_cost", {"frames": n, "frame_payload": size + 16, "median_us": costs[3],
			"min_us": costs[0], "max_us": costs[-1], "per_frame_us": snappedf(float(costs[3]) / n, 0.01)})
		await _tree.process_frame


## Cost of turning a received frame slice into mesh arrays in GDScript.
func conversion() -> void:
	_req += 1
	const NFLOATS := 76800  # 25600 vertices, 300 KB
	_t.send(Proto.generate(_req, 1, NFLOATS, 3))
	var blob := PackedByteArray()
	var deadline := Time.get_ticks_msec() + 5000
	while blob.is_empty() and Time.get_ticks_msec() < deadline:
		var frames: Array[PackedByteArray] = []
		_t.poll_frames(frames)
		for f in frames:
			if Proto.ftype(f) == Proto.T_BLOB:
				blob = f
	var off := Proto.HEADER + 16
	var end := off + NFLOATS * 4
	var res := {}
	for variant: String in ["slice", "slice_to_float32", "slice_to_vector3", "decode_loop_vector3"]:
		var samples: Array[int] = []
		for rep in (5 if variant == "decode_loop_vector3" else 50):
			var t0 := Time.get_ticks_usec()
			match variant:
				"slice":
					var s := blob.slice(off, end)
				"slice_to_float32":
					var f32 := blob.slice(off, end).to_float32_array()
				"slice_to_vector3":
					var v3 := blob.slice(off, end).to_vector3_array()
					assert(v3.size() == NFLOATS / 3)
				"decode_loop_vector3":
					var v3 := PackedVector3Array()
					v3.resize(NFLOATS / 3)
					for i in NFLOATS / 3:
						var o := off + i * 12
						v3[i] = Vector3(blob.decode_float(o), blob.decode_float(o + 4), blob.decode_float(o + 8))
			samples.append(Time.get_ticks_usec() - t0)
		samples.sort()
		res[variant + "_us"] = _pct(samples, 0.5)
	res["bytes"] = NFLOATS * 4
	res["vertices"] = NFLOATS / 3
	_emit("conversion", res)


## Frame times while the Go side allocates heavily in the background. Each
## frame does a small echo round trip so the main thread calls into the core
## every frame. Phases: idle, stress (allocating), idle.
func gc_hitches() -> void:
	var stats0 := _stats()
	for phase: String in ["baseline", "stress", "after"]:
		if phase == "stress":
			_req += 1
			_t.send(Proto.stress(_req, true, 256, 1024))
			_wait_busy(Proto.T_STRESS_ACK, _req)
		elif phase == "after":
			_req += 1
			_t.send(Proto.stress(_req, false, 0, 0))
			_wait_busy(Proto.T_STRESS_ACK, _req)
		var frame_us: Array[int] = []
		var call_us: Array[int] = []
		var last := Time.get_ticks_usec()
		var end := Time.get_ticks_msec() + 3000
		var payload := _echo_payload(32)
		while Time.get_ticks_msec() < end:
			await _tree.process_frame
			var now := Time.get_ticks_usec()
			frame_us.append(now - last)
			_req += 1
			var t0 := Time.get_ticks_usec()
			_t.send(Proto.frame(Proto.T_ECHO, _req, payload))
			_wait_busy(Proto.T_ECHO_REPLY, _req)
			call_us.append(Time.get_ticks_usec() - t0)
			OS.delay_usec(2000)  # emulate ~2 ms of other frame work
			last = now
		frame_us.sort()
		call_us.sort()
		var s := _stats()
		_emit("gc_hitches", {"phase": phase, "frames": frame_us.size(),
			"frame_p50_us": _pct(frame_us, 0.5), "frame_p99_us": _pct(frame_us, 0.99), "frame_max_us": frame_us[-1],
			"rtt_p50_us": _pct(call_us, 0.5), "rtt_p99_us": _pct(call_us, 0.99), "rtt_max_us": call_us[-1],
			"go_num_gc": s.get("num_gc", 0) - stats0.get("num_gc", 0),
			"go_pause_total_us": snappedf((s.get("pause_total_ns", 0) - stats0.get("pause_total_ns", 0)) / 1000.0, 1),
			"go_pause_max_recent_ns": s.get("pause_max_recent_ns", 0), "go_heap_alloc": s.get("heap_alloc", 0)})
		stats0 = s


func _stats() -> Dictionary:
	_req += 1
	_t.send(Proto.frame(Proto.T_GET_STATS, _req))
	var f := _wait_busy(Proto.T_STATS, _req)
	if f.is_empty():
		return {}
	var d: Variant = JSON.parse_string(Proto.read_str(f, 12))
	return d if d is Dictionary else {}
