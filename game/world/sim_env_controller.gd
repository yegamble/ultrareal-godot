class_name SimEnvController
extends RefCounted
## The time & weather UI's controller on the real core: env_control() sends
## EnvControl (0x08) with the same JSON keys; get_state() returns the last
## EnvState pushed by the core. Slow motion (time_scale < 1) also slows local
## physics (Engine.time_scale), as with the local EnvDriver.

var world: SimWorld
var time_scale: float = 1.0
var paused: bool = false


func _init(w: SimWorld) -> void:
	world = w


## Weather presets the core understands (docs/PROTOCOL.md EnvControl);
## "auto" releases the override.
const CORE_WEATHER: PackedStringArray = ["auto", "clear", "overcast", "rain", "storm", "snow", "fog"]


func weather_presets() -> PackedStringArray:
	return CORE_WEATHER


## Per-quantity overrides the core accepts: none in protocol version 1.
func weather_overrides() -> PackedStringArray:
	return PackedStringArray()


func env_control(ctl: Dictionary) -> void:
	var out: Dictionary = to_core(ctl)
	if out.has("time_scale"):
		time_scale = float(out["time_scale"])
		Engine.time_scale = clampf(time_scale, 0.05, 1.0) if time_scale < 1.0 else 1.0
	if out.has("paused"):
		paused = bool(out["paused"])
	if not out.is_empty():
		_send(out)


func _send(out: Dictionary) -> void:
	if world != null and world.client != null:
		world.client.env_control(out)


## The EnvControl JSON fields for a panel action ({} when the core has no
## equivalent).
static func to_core(ctl: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k: String in ctl:
		match k:
			"time_scale":
				out[k] = clampf(float(ctl[k]), 0.0, 1.0e6)
			"paused":
				out[k] = bool(ctl[k])
			"set_time_of_day_h", "set_day_of_year":
				out[k] = float(ctl[k])
			"weather":
				var w: Variant = ctl[k]
				# The core takes preset names; "auto" / null release the override.
				# Per-quantity dictionaries have no core equivalent (see
				# weather_overrides()): the panel shows those as readouts.
				if w == null or (w is String and CORE_WEATHER.has(w)):
					out[k] = w
	return out


func get_state() -> EnvState:
	return world.last_env if world != null and world.last_env != null else EnvState.new()
