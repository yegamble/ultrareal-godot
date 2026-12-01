class_name StallDetector
extends RefCounted
## Tells a main-thread stall from the process not being scheduled at all (a
## shared, overloaded machine). A heartbeat thread sleeps 2 ms in a loop and
## records how late it woke whenever that is > 20 ms. During a long frame:
## - the heartbeat kept ticking -> the main thread was busy: a real stall;
## - the heartbeat was late by about as much -> nothing of the process ran.
## Used by test_sim_frametime; checked by test_stall_detector.

## A long frame is the game's when its own measured sections are at least
## this share of it.
const OWN_SHARE: float = 0.5
const FRAME_MS: float = 16.7

var _thread := Thread.new()
var _mutex := Mutex.new()
var _running: bool = false
var _late := PackedInt64Array()   # pairs: wake time us, lateness us


func start() -> void:
	_running = true
	_thread.start(_run)


func stop() -> void:
	_mutex.lock()
	_running = false
	_mutex.unlock()
	_thread.wait_to_finish()


func _run() -> void:
	while true:
		_mutex.lock()
		var go: bool = _running
		_mutex.unlock()
		if not go:
			return
		var t: int = Time.get_ticks_usec()
		OS.delay_usec(2000)
		var now: int = Time.get_ticks_usec()
		var l: int = now - t - 2000
		if l > 20000:
			_mutex.lock()
			_late.append(now)
			_late.append(l)
			_mutex.unlock()


## Longest heartbeat lateness (ms) of a sleep overlapping [t0_us, t1_us].
func max_late_ms(t0_us: int, t1_us: int) -> float:
	var m: int = 0
	_mutex.lock()
	for i: int in range(0, _late.size(), 2):
		if _late[i] >= t0_us and _late[i] - _late[i + 1] <= t1_us:
			m = maxi(m, _late[i + 1])
	_mutex.unlock()
	return m * 0.001


## True when a frame of [param frame_ms] counts against the game: its own
## sections were most of it, or the process was being scheduled (the
## heartbeat was late by less than half of the frame's excess).
static func is_game_stall(frame_ms: float, own_ms: float, heartbeat_late_ms: float) -> bool:
	return own_ms >= OWN_SHARE * frame_ms or heartbeat_late_ms < 0.5 * (frame_ms - FRAME_MS)
