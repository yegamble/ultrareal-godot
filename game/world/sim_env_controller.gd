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


func env_control(ctl: Dictionary) -> void:
	var out: Dictionary = {}
	for k: String in ctl:
		match k:
			"time_scale":
				time_scale = clampf(float(ctl[k]), 0.0, 1.0e6)
				out[k] = time_scale
				Engine.time_scale = clampf(time_scale, 0.05, 1.0) if time_scale < 1.0 else 1.0
			"paused":
				paused = bool(ctl[k])
				out[k] = paused
			"set_time_of_day_h", "set_day_of_year":
				out[k] = float(ctl[k])
			"weather":
				var w: Variant = ctl[k]
				# The core takes preset names (or "auto"); slider overrides from the
				# local driver's panel have no core equivalent and are not sent.
				if w is String or w == null:
					out[k] = "overcast" if w == "cloudy" else w
	if not out.is_empty() and world.client != null:
		world.client.env_control(out)


func get_state() -> EnvState:
	return world.last_env if world.last_env != null else EnvState.new()
