class_name SimNativeTransport
extends SimTransport
## Native transport: the UltrarealNative GDExtension (bridge/) with the Go core
## linked in-process (tools/build_core.sh writes game/bin/ultrareal_native.gdextension
## next to the library). One core per process; a Go panic takes the whole
## process down, so there is nothing to detect at runtime (IPC is the
## crash-isolated transport).

const CLASS: StringName = &"UltrarealNative"

var _native: Object


func _init() -> void:
	name = "native"


static func available() -> bool:
	return ClassDB.class_exists(CLASS)


func open() -> String:
	if not available():
		_fail("native core library not loaded (run tools/build_core.sh)")
		return error
	_native = ClassDB.instantiate(CLASS)
	var rc: int = _native.call("init")
	if rc != 0:
		_native = null
		_fail("ur_init returned %d (core already running in this process?)" % rc)
		return error
	status = Status.OPEN
	return ""


func send(frame: PackedByteArray) -> void:
	if status != Status.OPEN:
		return
	_native.call("send", frame)
	bytes_sent += frame.size()


func poll(out: Array[PackedByteArray], max_bytes: int) -> int:
	if status != Status.OPEN:
		return 0
	var total: int = 0
	var n: int = 0
	while total < max_bytes:
		var data: PackedByteArray = _native.call("poll", max_bytes - total)
		if data.is_empty():
			break
		total += data.size()
		_asm.feed(data)
		n += _asm.drain(out)
	bytes_received += total
	frames_received += n
	if _asm.error != "":
		_fail("protocol error: " + _asm.error)
	return n


## Stops the in-process core; ur_shutdown returns after pending world changes
## are committed.
func close() -> void:
	if _native != null:
		_native.call("shutdown")
		_native = null
	if status != Status.FAILED:
		status = Status.CLOSED


func is_alive() -> bool:
	return status == Status.OPEN
