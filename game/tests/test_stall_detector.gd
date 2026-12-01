extends TestCase
## StallDetector (used by test_sim_frametime) tells a busy main thread from a
## process the OS did not schedule, so the frame-time check stays strict for
## the game and robust on a loaded machine.


## A main-thread stall (the game's code busy for 300 ms) is a game stall:
## the heartbeat thread kept ticking.
func test_busy_main_thread_is_a_game_stall() -> void:
	var hb := StallDetector.new()
	hb.start()
	await tree.process_frame
	var t0: int = Time.get_ticks_usec()
	OS.delay_msec(300)   # the main thread is busy (stands in for slow game code)
	var t1: int = Time.get_ticks_usec()
	hb.stop()
	var frame_ms: float = (t1 - t0) * 0.001
	var late: float = hb.max_late_ms(t0, t1)
	check(late < 50.0, "the heartbeat kept ticking (late %.1f ms)" % late)
	check(StallDetector.is_game_stall(frame_ms, 0.0, late), "counted against the game even when the game's own timers saw nothing")


## The whole process stopped by the OS for 400 ms (SIGSTOP / SIGCONT from
## another process, what an overloaded machine does in effect): not the
## game's stall. Also: a frame the game's own sections filled is the game's
## whatever the heartbeat saw.
func test_descheduled_process_is_not_a_game_stall() -> void:
	if OS.get_name() == "Windows" and skip("needs kill -STOP / -CONT"):
		return
	var hb := StallDetector.new()
	hb.start()
	await tree.process_frame
	var pid: int = OS.get_process_id()
	var t0: int = Time.get_ticks_usec()
	OS.create_process("/bin/sh", PackedStringArray(["-c", "kill -STOP %d; sleep 0.4; kill -CONT %d" % [pid, pid]]))
	# Wait (main thread idle) until the stop has happened and ended.
	var deadline: int = Time.get_ticks_msec() + 5000
	var longest: float = 0.0
	var last: int = Time.get_ticks_usec()
	while Time.get_ticks_msec() < deadline:
		OS.delay_msec(5)
		var now: int = Time.get_ticks_usec()
		longest = maxf(longest, (now - last) * 0.001)
		last = now
		if longest > 300.0:
			break
	var t1: int = Time.get_ticks_usec()
	hb.stop()
	check(longest > 300.0, "the process was stopped (longest gap %.0f ms)" % longest)
	var late: float = hb.max_late_ms(t0, t1)
	check(late > 300.0, "the heartbeat saw it (late %.0f ms)" % late)
	check(not StallDetector.is_game_stall(longest, 2.0, late), "not counted against the game")
	check(StallDetector.is_game_stall(longest, longest * 0.8, late), "but a frame the game's own sections filled still is")
