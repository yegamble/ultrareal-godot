class_name SimIpcTransport
extends SimTransport
## IPC transport: spawns `ultrareal-sim --listen 127.0.0.1:0 --parent-pid <pid>`
## as a child with non-blocking pipes, reads its listen line, connects one
## loopback TCP socket. Liveness: the child process is polled every
## [member check_interval_ms]; a dead child or a broken socket marks the
## transport FAILED (the client reports it in the UI instead of hanging).
## The child's stderr is drained continuously into a capped tail buffer.

const LISTEN_PREFIX: String = "ULTRAREAL_SIM_LISTEN "
const STDERR_TAIL_BYTES: int = 8192

var launch_timeout_ms: int = 20000
var connect_timeout_ms: int = 5000
var check_interval_ms: int = 250
## Extra command-line flags for the core (e.g. ["--autosave", "0"]).
var extra_args: PackedStringArray = PackedStringArray()
var child_pid: int = -1
var exit_code: int = -1
## The child exited by itself with code 0 (e.g. after Shutdown).
var clean_exit: bool = false
var server_path: String = ""

var _tcp := StreamPeerTCP.new()
var _stdout: FileAccess
var _stderr: FileAccess
var _line := PackedByteArray()
var _stderr_tail := PackedByteArray()
var _t_start: int = 0
var _t_check: int = 0
var _phase: int = 0   # 0 launching (waiting for listen line), 1 connecting, 2 open
var _child_alive: bool = false


func _init() -> void:
	name = "ipc"


## Path of the core binary: $ULTRAREAL_SIM, next to an exported executable,
## or res://bin/<os>-<arch>/ultrareal-sim (tools/build_core.sh).
static func find_server() -> String:
	var env: String = OS.get_environment("ULTRAREAL_SIM")
	if env != "" and FileAccess.file_exists(env):
		return env
	var exe: String = "ultrareal-sim.exe" if OS.get_name() == "Windows" else "ultrareal-sim"
	var os_name: String = {"macOS": "darwin", "Linux": "linux", "Windows": "windows"}.get(OS.get_name(), OS.get_name().to_lower())
	var arch: String = "arm64" if Engine.get_architecture_name().begins_with("arm") else "amd64"
	var candidates: PackedStringArray = [
		ProjectSettings.globalize_path("res://bin/%s-%s/%s" % [os_name, arch, exe]),
		OS.get_executable_path().get_base_dir().path_join(exe),
	]
	for c: String in candidates:
		if FileAccess.file_exists(c):
			return c
	return ""


static func available() -> bool:
	return find_server() != ""


func open() -> String:
	server_path = find_server() if server_path == "" else server_path
	if server_path == "" or not FileAccess.file_exists(server_path):
		_fail("core binary not found (run tools/build_core.sh): " + server_path)
		return error
	var args := PackedStringArray(["--listen", "127.0.0.1:0", "--parent-pid", str(OS.get_process_id())])
	args.append_array(extra_args)
	var info: Dictionary = OS.execute_with_pipe(server_path, args, false)
	if info.is_empty():
		_fail("could not start " + server_path)
		return error
	child_pid = int(info["pid"])
	_stdout = info["stdio"]
	_stderr = info.get("stderr")
	_child_alive = true
	status = Status.CONNECTING
	_phase = 0
	_t_start = Time.get_ticks_msec()
	_t_check = _t_start
	return ""


func update() -> void:
	if status != Status.CONNECTING and status != Status.OPEN:
		return
	_drain_stderr()
	var now: int = Time.get_ticks_msec()
	if now - _t_check >= check_interval_ms or _phase < 2:
		_t_check = now
		if _child_alive and not OS.is_process_running(child_pid):
			_child_alive = false
			exit_code = OS.get_process_exit_code(child_pid)
			_drain_stderr()
			_read_rest()   # frames the core sent before exiting (e.g. Bye) stay deliverable
			clean_exit = exit_code == 0
			_fail("core process exited (code %d)" % exit_code)
			return
	match _phase:
		0:
			var b: PackedByteArray = _stdout.get_buffer(256)
			if not b.is_empty():
				_line.append_array(b)
			var text: String = _line.get_string_from_utf8()
			var nl: int = text.find("\n")
			if nl >= 0:
				var line: String = text.substr(0, nl).strip_edges()
				if not line.begins_with(LISTEN_PREFIX):
					_fail("unexpected first line from core: '%s'" % line)
					return
				var addr: String = line.substr(LISTEN_PREFIX.length())
				var colon: int = addr.rfind(":")
				var err: Error = _tcp.connect_to_host(addr.substr(0, colon), int(addr.substr(colon + 1)))
				if err != OK:
					_fail("connect_to_host failed: %s" % error_string(err))
					return
				_phase = 1
				_t_start = now
			elif now - _t_start > launch_timeout_ms:
				_fail("core did not report its listen address within %d ms" % launch_timeout_ms)
		1:
			_tcp.poll()
			var st: int = _tcp.get_status()
			if st == StreamPeerTCP.STATUS_CONNECTED:
				_tcp.set_no_delay(true)
				_phase = 2
				status = Status.OPEN
			elif st == StreamPeerTCP.STATUS_ERROR or st == StreamPeerTCP.STATUS_NONE:
				_fail("connection to the core failed")
			elif now - _t_start > connect_timeout_ms:
				_fail("connection to the core timed out")
		2:
			_read_available()   # before poll(): a peer close must not strand received bytes
			_tcp.poll()
			var st2: int = _tcp.get_status()
			if st2 != StreamPeerTCP.STATUS_CONNECTED:
				_read_rest()
				_fail("connection to the core closed")


func send(frame: PackedByteArray) -> void:
	if status != Status.OPEN:
		return
	var err: Error = _tcp.put_data(frame)
	if err != OK:
		_fail("send failed: %s" % error_string(err))
		return
	bytes_sent += frame.size()


func poll(out: Array[PackedByteArray], max_bytes: int) -> int:
	if status == Status.OPEN:
		_tcp.poll()
		# The core can exit between update() and this poll, particularly
		# just after Bye. Never ask a closed socket for its byte count.
		if _tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_fail("connection to the core closed")
	if status != Status.OPEN:
		# After a failure, whole frames already received are still delivered.
		var k: int = _asm.drain(out) if status == Status.FAILED else 0
		frames_received += k
		return k
	var avail: int = _tcp.get_available_bytes()
	var n: int = 0
	if avail > 0:
		var r: Array = _tcp.get_partial_data(mini(avail, max_bytes))
		if int(r[0]) != OK:
			_fail("receive failed")
			return 0
		var data: PackedByteArray = r[1]
		bytes_received += data.size()
		_asm.feed(data)
	n = _asm.drain(out)
	if _asm.error != "":
		_fail("protocol error: " + _asm.error)
	frames_received += n
	return n


func _read_available() -> void:
	if _tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return
	var avail: int = _tcp.get_available_bytes()
	if avail > 0:
		var r: Array = _tcp.get_partial_data(avail)
		if int(r[0]) == OK:
			bytes_received += (r[1] as PackedByteArray).size()
			_asm.feed(r[1])


## Reads whatever is left in the socket into the assembler (no blocking).
func _read_rest() -> void:
	for i: int in 64:
		if _tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			return
		_tcp.poll()
		if _tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			return
		var avail: int = _tcp.get_available_bytes()
		if avail <= 0:
			return
		var r: Array = _tcp.get_partial_data(avail)
		if int(r[0]) != OK:
			return
		bytes_received += (r[1] as PackedByteArray).size()
		_asm.feed(r[1])


## Frames still buffered (partially received bytes are not counted).
func buffered_bytes() -> int:
	return _asm.buffered()


func close() -> void:
	if _tcp.get_status() != StreamPeerTCP.STATUS_NONE:
		_tcp.disconnect_from_host()
	if _child_alive and child_pid > 0:
		# The core exits by itself when the socket closes (and commits); give it
		# a moment, then make sure no orphan survives.
		var deadline: int = Time.get_ticks_msec() + 3000
		while Time.get_ticks_msec() < deadline and OS.is_process_running(child_pid):
			_drain_stderr()
			OS.delay_msec(10)
		if OS.is_process_running(child_pid):
			OS.kill(child_pid)
		else:
			exit_code = OS.get_process_exit_code(child_pid)
		_child_alive = false
	_stdout = null
	_stderr = null
	if status != Status.FAILED:
		status = Status.CLOSED


## Waits up to [param ms] for the child to exit by itself (after Shutdown);
## sets [member clean_exit]. Returns the exit code or -1.
func wait_exit(ms: int) -> int:
	var deadline: int = Time.get_ticks_msec() + ms
	while _child_alive and Time.get_ticks_msec() < deadline:
		if not OS.is_process_running(child_pid):
			_child_alive = false
			exit_code = OS.get_process_exit_code(child_pid)
			clean_exit = exit_code == 0
			return exit_code
		OS.delay_msec(5)
	return exit_code if not _child_alive else -1


## Kills the child without any shutdown (tests: simulated crash).
func kill_child() -> void:
	if _child_alive and child_pid > 0:
		OS.kill(child_pid)
		_child_alive = false
		exit_code = -9
		_fail("core process was killed")


func is_alive() -> bool:
	return _child_alive and (status == Status.OPEN or status == Status.CONNECTING)


func diagnostics() -> String:
	return _stderr_tail.get_string_from_utf8()


func _drain_stderr() -> void:
	if _stderr == null:
		return
	for i: int in 8:
		var b: PackedByteArray = _stderr.get_buffer(4096)
		if b.is_empty():
			return
		_stderr_tail.append_array(b)
		if _stderr_tail.size() > STDERR_TAIL_BYTES:
			_stderr_tail = _stderr_tail.slice(_stderr_tail.size() - STDERR_TAIL_BYTES)
