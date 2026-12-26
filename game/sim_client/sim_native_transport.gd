class_name SimNativeTransport
extends SimTransport
## Native transport: the UltrarealNative GDExtension (bridge/) with the Go core
## linked in-process (tools/build_core.sh writes game/bin/ultrareal_native.gdextension
## next to the library). One core per process; a Go panic takes the whole
## process down, so there is nothing to detect at runtime (IPC is the
## crash-isolated transport).
##
## Loading. In the editor / development tree the .gdextension is loaded by
## Godot at startup. Exported packages instead ship a runtime config
## ([constant RUNTIME_CONFIG], tools/package.sh) that is NOT in Godot's
## startup extension list: Godot aborts the whole process at startup when a
## listed library is missing from the bundle, with no way for the game to
## recover. [method available] loads it on demand with
## GDExtensionManager.load_extension, and only after checking that the
## library file is really there; when it is missing or fails to load the
## reason is kept in [member load_note] and SimClient falls back to IPC.

const CLASS: StringName = &"UltrarealNative"
## Runtime-loaded extension config of exported packages (not a .gdextension,
## so the editor does not add it to the startup list).
const RUNTIME_CONFIG: String = "res://bin/ultrareal_native.gdext"

## Why the native library is not available (empty when it is, or when the
## package has no native library at all).
static var load_note: String = ""
static var _load_tried: bool = false

var _native: Object
var last_native_us := 0


func _init() -> void:
	name = "native"


static func available() -> bool:
	if ClassDB.class_exists(CLASS):
		return true
	_try_runtime_load()
	return ClassDB.class_exists(CLASS)


## Loads [constant RUNTIME_CONFIG] once, if present and its library exists.
static func _try_runtime_load() -> void:
	if _load_tried:
		return
	_load_tried = true
	if FileAccess.file_exists(RUNTIME_CONFIG):   # absent: IPC-only package or development tree
		load_note = load_runtime_extension(RUNTIME_CONFIG)


## Loads the extension described by [param config_path] unless its library
## for this platform is missing (never hands Godot a missing library).
## Returns "" on success, else why it was not loaded.
static func load_runtime_extension(config_path: String) -> String:
	var lib: String = library_for_platform(config_path)
	if lib == "":
		return "no native core library for this platform in %s" % config_path
	var found: String = find_library(lib)
	if found == "":
		return "native core library %s is missing from the package" % lib.get_file()
	var st: int = GDExtensionManager.load_extension(config_path)
	if st != GDExtensionManager.LOAD_STATUS_OK and st != GDExtensionManager.LOAD_STATUS_ALREADY_LOADED:
		return "native core library %s could not be loaded (status %d)" % [found, st]
	if not ClassDB.class_exists(CLASS):
		return "native core library %s loaded but does not register %s" % [found, CLASS]
	return ""


## The library path of the [libraries] entry whose feature tags this build
## has (most specific wins), "" if none.
static func library_for_platform(config_path: String) -> String:
	var cfg := ConfigFile.new()
	if cfg.load(config_path) != OK or not cfg.has_section("libraries"):
		return ""
	var best: String = ""
	var best_tags: int = -1
	for key: String in cfg.get_section_keys("libraries"):
		var tags: PackedStringArray = key.split(".")
		var ok: bool = true
		for t: String in tags:
			if not OS.has_feature(t):
				ok = false
				break
		if ok and tags.size() > best_tags:
			best = str(cfg.get_value("libraries", key))
			best_tags = tags.size()
	return best


## Where Godot will find [param lib] (OS.open_dynamic_library's search order:
## the path itself, next to the executable, the app bundle's Frameworks).
static func find_library(lib: String) -> String:
	var exe_dir: String = OS.get_executable_path().get_base_dir()
	for p: String in [ProjectSettings.globalize_path(lib), exe_dir.path_join(lib.get_file()), exe_dir.path_join("../Frameworks").path_join(lib.get_file()).simplify_path()]:
		if FileAccess.file_exists(p):
			return p
	return ""


func open() -> String:
	if not available():
		_fail("native core library not loaded (%s)" % (load_note if load_note != "" else "run tools/build_core.sh"))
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
	last_native_us = 0
	if status != Status.OPEN:
		return 0
	var total: int = 0
	var n: int = 0
	while total < max_bytes:
		var start := FrameProbe.begin()
		var data: PackedByteArray = _native.call("poll", max_bytes - total)
		if start != 0:
			last_native_us += Time.get_ticks_usec() - start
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
