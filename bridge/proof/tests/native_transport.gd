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


## Appends all currently available whole frames to out; returns how many.
func poll_frames(out: Array[PackedByteArray]) -> int:
	var data: PackedByteArray = _native.poll(max_poll_bytes)
	if data.is_empty():
		return 0
	_asm.feed(data)
	return _asm.drain(out)


func close() -> void:
	if _native != null:
		_native.shutdown()
		_native = null
