class_name EnvDriver
extends Node
## Local stand-in for the core's environment simulation (core/env), used by the
## presentation test scene so the environment is testable without the Go core.
##
## It produces the exact [EnvState] struct the core pushes and accepts the same
## control dictionary as the protocol's EnvControl JSON ([method env_control]),
## so replacing it with the sim client is a one-line swap: connect the client's
## EnvState push to [method EnvSystem.apply_state] and route UI controls to the
## client's EnvControl sender instead of this node.
##
## The weather model here is deliberately simple (targets + exponential blends,
## wetness / snow accumulation rates); the authoritative model lives in the core.

signal state_changed(state: EnvState)

## Sim seconds per real second (0.1 .. 100). Values < 1 also slow the engine
## (slow motion); values > 1 only fast-forward environment time.
var time_scale: float = 1.0
var paused: bool = false
@export var latitude_deg: float = 45.0
## Real seconds for weather blends (kept short so the testbed is responsive).
@export var weather_blend_s: float = 4.0
## Emission rate of [signal state_changed]; 0 = every frame. The core pushes ~4 Hz.
@export var emit_hz: float = 0.0

var state: EnvState = EnvState.new()
var weather_target: Dictionary = {}
## Per-quantity overrides (EnvControl `weather` object): they stay on top of
## a preset chosen later, as on the core (docs/PROTOCOL.md).
var quantity_overrides: Dictionary = {}
var base_temperature_c: float = 14.0
var _emit_accum: float = 0.0

const WEATHER_PRESETS: Dictionary = {
	"clear": {"cloud_cover": 0.08, "rain": 0.0, "snow": 0.0, "fog": 0.0, "humidity": 0.45, "lightning": 0.0, "wind_speed": 2.0},
	"cloudy": {"cloud_cover": 0.5, "rain": 0.0, "snow": 0.0, "fog": 0.0, "humidity": 0.6, "lightning": 0.0, "wind_speed": 4.0},
	"overcast": {"cloud_cover": 0.95, "rain": 0.0, "snow": 0.0, "fog": 0.05, "humidity": 0.8, "lightning": 0.0, "wind_speed": 5.0},
	"rain": {"cloud_cover": 0.95, "rain": 0.6, "snow": 0.0, "fog": 0.08, "humidity": 0.95, "lightning": 0.0, "wind_speed": 6.0},
	"storm": {"cloud_cover": 1.0, "rain": 1.0, "snow": 0.0, "fog": 0.1, "humidity": 1.0, "lightning": 0.8, "wind_speed": 14.0},
	"snow": {"cloud_cover": 0.95, "rain": 0.0, "snow": 0.8, "fog": 0.15, "humidity": 0.85, "lightning": 0.0, "wind_speed": 3.0, "temperature_c": -4.0},
	"fog": {"cloud_cover": 0.6, "rain": 0.0, "snow": 0.0, "fog": 0.7, "humidity": 1.0, "lightning": 0.0, "wind_speed": 0.5},
}


func _init() -> void:
	state.time_of_day_h = 10.0
	state.day_of_year = 172.0
	state.cloud_cover = 0.25
	state.humidity = 0.5
	state.wind = Vector3(3.0, 0.0, 1.0)
	weather_target = WEATHER_PRESETS["clear"].duplicate()
	weather_target["wind_dir_deg"] = 70.0
	_recompute_sun()


func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"env_driver.proc", t0)


func _process_body(delta: float) -> void:
	advance(delta)
	if emit_hz <= 0.0:
		state_changed.emit(state)
	else:
		_emit_accum += delta
		if _emit_accum >= 1.0 / emit_hz:
			_emit_accum = 0.0
			state_changed.emit(state)


## Advances the local environment by [param real_dt] seconds of real time.
func advance(real_dt: float) -> void:
	var sim_dt: float = 0.0 if paused else real_dt * time_scale
	# Engine.time_scale already slows real_dt when time_scale < 1.
	if time_scale < 1.0 and not paused:
		sim_dt = real_dt
	state.sim_time_s += sim_dt
	state.time_of_day_h += sim_dt / 3600.0
	while state.time_of_day_h >= 24.0:
		state.time_of_day_h -= 24.0
		state.day_of_year = fposmod(state.day_of_year + 1.0, 365.0)
	_recompute_sun()
	_blend_weather(real_dt, sim_dt)


func _recompute_sun() -> void:
	state.sun_dir = Astro.sun_direction(state.time_of_day_h, state.day_of_year, latitude_deg)


func _blend_weather(real_dt: float, sim_dt: float) -> void:
	var k: float = 1.0 - exp(-real_dt / maxf(weather_blend_s, 0.001))
	var w: Dictionary = weather_target
	state.cloud_cover = lerpf(state.cloud_cover, float(w.get("cloud_cover", state.cloud_cover)), k)
	state.rain = lerpf(state.rain, float(w.get("rain", state.rain)), k)
	state.snow = lerpf(state.snow, float(w.get("snow", state.snow)), k)
	state.fog = lerpf(state.fog, float(w.get("fog", state.fog)), k)
	state.humidity = lerpf(state.humidity, float(w.get("humidity", state.humidity)), k)
	state.lightning = float(w.get("lightning", 0.0))
	var speed: float = float(w.get("wind_speed", state.wind.length()))
	var dir_rad: float = deg_to_rad(float(w.get("wind_dir_deg", 70.0)))
	# Gusts: slow pseudo-random modulation (+-35%).
	var gust: float = 1.0 + 0.35 * sin(state.sim_time_s * 0.21) * sin(state.sim_time_s * 0.077 + 1.3)
	var target_wind := Vector3(sin(dir_rad), 0.0, -cos(dir_rad)) * speed * gust # blowing towards dir (0 = north)
	state.wind = state.wind.lerp(target_wind, k)
	# Temperature: preset override or diurnal cycle around the base.
	var diurnal: float = -cos((state.time_of_day_h - 3.0) / 24.0 * TAU) * 5.0
	var t_target: float = float(w.get("temperature_c", base_temperature_c + diurnal))
	state.temperature_c = lerpf(state.temperature_c, t_target, k)
	# Surface wetness: rain wets within minutes, drying takes hours (faster when warm & dry).
	var hours: float = sim_dt / 3600.0
	if w.has("wetness"):
		state.wetness = lerpf(state.wetness, float(w["wetness"]), k)
	else:
		var dry_rate: float = 0.25 * (1.0 - state.humidity * 0.8) * clampf((state.temperature_c + 5.0) / 25.0, 0.05, 2.0)
		state.wetness = clampf(state.wetness + (state.rain * 6.0 - dry_rate) * hours + state.rain * real_dt * 0.05, 0.0, 1.0)
	# Snow depth: ~3 cm/h at full intensity when freezing; melts above 1 degC.
	if w.has("snow_depth_m"):
		state.snow_depth_m = lerpf(state.snow_depth_m, float(w["snow_depth_m"]), k)
	else:
		var accum: float = state.snow * 0.03 * hours if state.temperature_c < 1.0 else 0.0
		var melt: float = maxf(state.temperature_c - 1.0, 0.0) * 0.004 * hours + state.rain * 0.01 * hours
		# Testbed acceleration so falling snow visibly accumulates in real time.
		accum += state.snow * real_dt * 0.0015 if state.temperature_c < 1.0 else 0.0
		state.snow_depth_m = maxf(state.snow_depth_m + accum - melt, 0.0)


# --- EnvControl (same shape as the protocol's EnvControl JSON) -----------------

## Keys: time_scale, set_time_of_day_h, set_day_of_year, paused,
## weather (preset name String or Dictionary of overrides:
## cloud_cover, rain, snow, fog, humidity, lightning, wind_speed, wind_dir_deg,
## temperature_c, wetness, snow_depth_m).
func env_control(ctl: Dictionary) -> void:
	if ctl.has("time_scale"):
		set_time_scale(float(ctl["time_scale"]))
	if ctl.has("paused"):
		paused = bool(ctl["paused"])
	if ctl.has("set_time_of_day_h"):
		state.time_of_day_h = fposmod(float(ctl["set_time_of_day_h"]), 24.0)
	if ctl.has("set_day_of_year"):
		state.day_of_year = fposmod(float(ctl["set_day_of_year"]), 365.0)
	if ctl.has("weather"):
		var w: Variant = ctl["weather"]
		if w is String and WEATHER_PRESETS.has(w):
			var keep_dir: float = float(weather_target.get("wind_dir_deg", 70.0))
			weather_target = WEATHER_PRESETS[w].duplicate()
			weather_target["wind_dir_deg"] = keep_dir
			weather_target.merge(quantity_overrides, true)
		elif w is Dictionary:
			quantity_overrides.merge(w, true)
			weather_target.merge(w, true)
	_recompute_sun()
	state_changed.emit(state)


## Panel capabilities: every preset and every quantity can be set locally.
func weather_presets() -> PackedStringArray:
	return PackedStringArray(WEATHER_PRESETS.keys())


func weather_overrides() -> PackedStringArray:
	return PackedStringArray(["cloud_cover", "rain", "snow", "fog", "humidity", "lightning", "wind_speed", "wind_dir_deg", "temperature_c", "wetness", "snow_depth_m"])


func set_time_scale(s: float) -> void:
	time_scale = clampf(s, 0.1, 100.0)
	Engine.time_scale = minf(time_scale, 1.0)


func get_state() -> EnvState:
	return state
