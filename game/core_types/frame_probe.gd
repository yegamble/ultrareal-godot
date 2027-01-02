class_name FrameProbe
extends RefCounted
## Main-thread time per system and frame, for benchmarks and the frame-time
## guard. Off by default: [method begin] returns 0 and [method end] returns at
## once, so the hooks in the per-frame callbacks cost one static bool test.
##
##   var t: int = FrameProbe.begin()
##   ... work ...
##   FrameProbe.end(&"people", t)
##
## While enabled, [member frame] accumulates microseconds per label for the
## current frame and [member counts] accumulates operation counters
## ([method count]); the reader takes and clears them once per frame
## ([method take]). Only the main thread may call it (no locking).

static var enabled: bool = false
## label -> microseconds spent in the current frame.
static var frame: Dictionary = {}
## label -> operations counted in the current frame.
static var counts: Dictionary = {}


static func begin() -> int:
	return Time.get_ticks_usec() if enabled else 0


## Return the same tick used for the duration so adjoining probes can
## measure the time between them without another clock read.
static func end(label: StringName, t0: int) -> int:
	if not enabled or t0 == 0:
		return 0
	var previous := int(frame.get(label, 0))
	var finish := Time.get_ticks_usec()
	frame[label] = previous + (finish - t0)
	return finish


## A frame sum can combine disjoint calls. Keep one matched start and
## duration for scheduler sampling. Return true to attach that call's context.
static func record_peak(label: StringName, start: int, elapsed: int,
		start_key: StringName, duration_key: StringName) -> bool:
	if not enabled or start == 0:
		return false
	frame[label] = int(frame.get(label, 0)) + elapsed
	if elapsed <= int(counts.get(duration_key, -1)):
		return false
	counts[start_key] = start
	counts[duration_key] = elapsed
	return true


static func count(label: StringName, n: int = 1) -> void:
	if enabled:
		counts[label] = int(counts.get(label, 0)) + n


## Returns this frame's {label: usec} and starts a new frame.
static func take() -> Dictionary:
	var d: Dictionary = frame
	frame = {}
	return d


## Returns this frame's {label: count} and starts a new frame.
static func take_counts() -> Dictionary:
	var d: Dictionary = counts
	counts = {}
	return d


static func set_enabled(on: bool) -> void:
	enabled = on
	frame = {}
	counts = {}
