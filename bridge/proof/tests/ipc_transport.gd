## IPC transport: ultrareal-sim child process (the real engine) over loopback TCP.
extends RefCounted

const Proto := preload("res://tests/proto.gd")
const LISTEN_PREFIX := "ULTRAREAL_SIM_LISTEN "

var name := "ipc"
var max_poll_bytes := 4 << 20
var child_pid := -1
var _tcp := StreamPeerTCP.new()
var _pipe: FileAccess
var _asm := Proto.Assembler.new()


func _server_path() -> String:
	var exe := "ultrareal-sim.exe" if OS.get_name() == "Windows" else "ultrareal-sim"
	return ProjectSettings.globalize_path("res://bin/" + exe)


func open() -> String:
	var path := _server_path()
	if not FileAccess.file_exists(path):
		return "server binary missing: " + path
	var args := PackedStringArray(["--listen", "127.0.0.1:0", "--parent-pid", str(OS.get_process_id())])
	var info := OS.execute_with_pipe(path, args)
	if info.is_empty():
		return "failed to start " + path
	child_pid = info["pid"]
	_pipe = info["stdio"]
	var line := _pipe.get_line()  # blocking pipe: returns at newline or EOF
	if not line.begins_with(LISTEN_PREFIX):
		return "unexpected first line from server: '%s'" % line
	var addr := line.substr(LISTEN_PREFIX.length()).strip_edges()
	var colon := addr.rfind(":")
	var err := _tcp.connect_to_host(addr.substr(0, colon), int(addr.substr(colon + 1)))
	if err != OK:
		return "connect_to_host failed: %d" % err
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		_tcp.poll()
		var st := _tcp.get_status()
		if st == StreamPeerTCP.STATUS_CONNECTED:
			_tcp.set_no_delay(true)
			return ""
		if st == StreamPeerTCP.STATUS_ERROR or st == StreamPeerTCP.STATUS_NONE:
			return "connection failed (status %d)" % st
		OS.delay_usec(200)
	return "connect timeout"


func send(f: PackedByteArray) -> void:
	_tcp.put_data(f)


func poll_frames(out: Array[PackedByteArray]) -> int:
	_tcp.poll()
	var avail := _tcp.get_available_bytes()
	if avail <= 0:
		return 0
	var r := _tcp.get_partial_data(mini(avail, max_poll_bytes))
	if r[0] != OK:
		return 0
	_asm.feed(r[1])
	return _asm.drain(out)


func close() -> void:
	_tcp.disconnect_from_host()
