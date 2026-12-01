class_name SimTransport
extends RefCounted
## Interface of the two interchangeable frame transports (IPC child process,
## native GDExtension). Everything is non-blocking: [method open] starts the
## connection, [method update] advances it and checks liveness each frame,
## [method poll] appends whole received frames.

enum Status { IDLE, CONNECTING, OPEN, FAILED, CLOSED }

var name: String = "none"
var status: int = Status.IDLE
## Why the transport failed (FAILED), for the UI.
var error: String = ""
var bytes_sent: int = 0
var bytes_received: int = 0
var frames_received: int = 0
var _asm := SimProto.Assembler.new()


## Starts connecting. Returns "" or an immediate error (status FAILED).
func open() -> String:
	return "not implemented"


## Advances connection setup and liveness checks; call every frame.
func update() -> void:
	pass


func send(_frame: PackedByteArray) -> void:
	pass


## Appends complete frames to [param out], reading at most about
## [param max_bytes]; returns the number of frames appended.
func poll(_out: Array[PackedByteArray], _max_bytes: int) -> int:
	return 0


## Closes the connection; an IPC child still running is terminated.
func close() -> void:
	status = Status.CLOSED


## True while the core can still answer (process alive / library loaded).
func is_alive() -> bool:
	return status == Status.OPEN or status == Status.CONNECTING


## Last lines the core wrote to stderr (IPC only), for crash reports.
func diagnostics() -> String:
	return ""


func _fail(msg: String) -> void:
	if status == Status.FAILED or status == Status.CLOSED:
		return
	error = msg
	status = Status.FAILED
