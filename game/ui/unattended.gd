class_name Unattended
extends RefCounted
## The one "unattended run" switch. Tests, benchmarks and capture tools run on
## the developer's own desktop while they work, so an unattended run must never
## capture, hide or move the mouse, take keyboard focus or raise its window.
## Only a person launching the game normally gets real mouse capture.
##
## A run is unattended when any of these holds (first match wins):
##   - $ULTRAREAL_UNATTENDED is "1" (forced on) or "0" (forced off);
##   - the user args (after `--`) contain `--unattended`;
##   - Godot was started with a script main loop (`-s` / `--script`): every
##     test runner, benchmark and capture tool is started that way;
##   - the display server is headless.
##
## In an unattended run, code that wants "mouse look" calls
## [method set_pointer_captured]: the request is recorded (so gameplay code that
## asks [method pointer_captured] behaves as if captured, and tests can inject
## InputEventMouseMotion) but the real cursor stays visible and free.

const ENV_VAR: String = "ULTRAREAL_UNATTENDED"
const USER_ARG: String = "--unattended"

## Test hook: -1 = detect, 0 = attended, 1 = unattended.
static var override: int = -1
## The mouse mode most recently applied through [method set_pointer_captured].
static var last_applied_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE
static var _logical_captured: bool = false
static var _detected: int = -1


static func active() -> bool:
	if override >= 0:
		return override == 1
	if _detected < 0:
		_detected = 1 if detect(OS.get_environment(ENV_VAR), OS.get_cmdline_args(), OS.get_cmdline_user_args(), DisplayServer.get_name()) else 0
	return _detected == 1


## Pure detection rule (see the class description); exposed for tests.
static func detect(env: String, args: PackedStringArray, user_args: PackedStringArray, display: String) -> bool:
	if env == "1":
		return true
	if env == "0":
		return false
	if user_args.has(USER_ARG):
		return true
	for a: String in args:
		if a == "--":
			break
		if a == "-s" or a == "--script":
			return true
	return display == "headless"


## Requests mouse look on or off. Attended: sets the real mouse mode.
## Unattended: the cursor stays visible; the request is only remembered.
static func set_pointer_captured(want: bool) -> void:
	_logical_captured = want and DisplayServer.get_name() != "headless"
	var mode: Input.MouseMode = Input.MOUSE_MODE_CAPTURED if want and not active() else Input.MOUSE_MODE_VISIBLE
	last_applied_mode = mode
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = mode


## True when mouse look is on: really captured, or logically in an unattended run.
static func pointer_captured() -> bool:
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		return true
	return active() and _logical_captured
