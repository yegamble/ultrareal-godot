class_name StallDetector
extends RefCounted
## Tells a main-thread stall from the process not being scheduled at all (a
## shared, overloaded machine). A heartbeat thread sleeps 2 ms in a loop and
## records gaps between wakes over 20 ms late. During a long frame:
## - the heartbeat kept ticking -> the main thread was busy: a real stall;
## - the heartbeat was late by about as much -> nothing of the process ran.
## Used by test_sim_frametime; checked by test_stall_detector.

## A long frame is the game's when its own measured sections are at least
## this share of it.
const OWN_SHARE: float = 0.5
const FRAME_MS: float = 16.7

var _thread := Thread.new()
var _mutex := Mutex.new()
var _ready := Semaphore.new()
var _running: bool = false
var _previous_us: int
var _late := PackedInt64Array()   # pairs: wake time us, lateness us


func start() -> Error:
	if _thread.is_started():
		return ERR_ALREADY_IN_USE
	_late.clear()
	_running = true
	var err := _thread.start(_run)
	if err == OK:
		# Thread.start can return before the worker reads its first clock.
		_ready.wait()
	else:
		_running = false
	return err


func stop() -> void:
	if not _thread.is_started():
		return
	_mutex.lock()
	_running = false
	_mutex.unlock()
	_thread.wait_to_finish()


func _run() -> void:
	_previous_us = Time.get_ticks_usec()
	_ready.post()
	while true:
		OS.delay_usec(2000)
		# Read the clock and stop flag under the same lock. A suspension
		# between them cannot pair an old timestamp with a later stop.
		_mutex.lock()
		var go := _record_wake(Time.get_ticks_usec())
		_mutex.unlock()
		if not go:
			return


# A suspension can start during bookkeeping, before the next delay.
# Close the interval even if the main thread has already called stop().
func _record_wake(now: int) -> bool:
	var late := now - _previous_us - 2000
	_previous_us = now
	if late > 20000:
		_late.append(now)
		_late.append(late)
	return _running


## Diagnostics keep the full late wake. Stall checks count only the part
## of that delay inside the frame, so it cannot excuse a neighbouring stall.
func max_late_ms(t0_us: int, t1_us: int, clip_to_frame: bool = false) -> float:
	var m: int = 0
	_mutex.lock()
	for i: int in range(0, _late.size(), 2):
		var begin := _late[i] - _late[i + 1]
		if clip_to_frame:
			m = maxi(m, mini(_late[i], t1_us) - maxi(begin, t0_us))
		elif _late[i] >= t0_us and begin <= t1_us:
			m = maxi(m, _late[i + 1])
	_mutex.unlock()
	return m * 0.001


## True when a frame of [param frame_ms] counts against the game: its own
## sections were most of it, or the process was being scheduled (the
## heartbeat was late by less than half of the frame's excess).
static func is_game_stall(frame_ms: float, own_ms: float, heartbeat_late_ms: float) -> bool:
	return own_ms >= OWN_SHARE * frame_ms or heartbeat_late_ms < 0.5 * (frame_ms - FRAME_MS)
