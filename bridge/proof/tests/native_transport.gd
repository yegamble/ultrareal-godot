## Native transport: the UltrarealNative GDExtension class (Go core in-process).
extends RefCounted

const Proto := preload("res://tests/proto.gd")

var name := "native"
var max_poll_bytes := 4 << 20
var _native: Object
var _asm := Proto.Assembler.new()


func open() -> String:
	if not ClassDB.class_exists("UltrarealNative"):
		return "class UltrarealNative not registered (extension not loaded)"
	_native = ClassDB.instantiate("UltrarealNative")
	var rc: int = _native.init()
	if rc != 0:
		return "ur_init returned %d" % rc
	return ""


func send(f: PackedByteArray) -> void:
	_native.send(f)


## Appends currently available whole frames to out, up to about
## max_poll_bytes per call; returns how many.
func poll_frames(out: Array[PackedByteArray]) -> int:
	var count := 0
	var total := 0
	while total < max_poll_bytes:
		var data: PackedByteArray = _native.poll(max_poll_bytes - total)
		if data.is_empty():
			break
		total += data.size()
		_asm.feed(data)
		count += _asm.drain(out)
	return count


func close() -> void:
	if _native != null:
		_native.shutdown()
		_native = null
