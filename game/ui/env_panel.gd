class_name EnvPanel
extends PanelContainer
## Time controls (pause, slow motion 0.1-1x, fast forward up to 100x, time of
## day, day of year) and weather controls. Every action is sent as a
## Dictionary shaped like the protocol's EnvControl JSON to [member controller]
## (anything with `env_control(Dictionary)` and `get_state() -> EnvState`:
## the local EnvDriver now, the sim client next wave).

var controller: Object
var _scale_label: Label
var _tod: HSlider
var _doy: HSlider
var _paused: CheckBox
var _syncing: bool = false
var _accum: float = 0.0
var _weather_sliders: Dictionary = {}

const SCALES: Array[float] = [0.1, 0.25, 0.5, 1.0, 2.0, 10.0, 30.0, 100.0]


func _ready() -> void:
	theme = UIKit.theme()
	custom_minimum_size = Vector2(380, 0)
	var v := UIKit.vbox(self, 6)
	UIKit.label(v, "Time & weather  [F2]", 18, UIKit.ACCENT)
	var r := UIKit.hbox(v, 4)
	_paused = CheckBox.new()
	_paused.text = "Pause"
	_paused.toggled.connect(func(on: bool) -> void: _send({"paused": on}))
	r.add_child(_paused)
	_scale_label = UIKit.label(r, "1.0x", 14)
	var sr := UIKit.hbox(v, 3)
	for s: float in SCALES:
		var sc: float = s
		UIKit.button(sr, str(s) + "x", func() -> void: _send({"time_scale": sc}))
	UIKit.label(v, "Time scale (log)", 13, UIKit.TEXT_DIM)
	UIKit.slider(v, -1.0, 2.0, 0.01, 0.0, func(x: float) -> void:
		if not _syncing:
			_send({"time_scale": pow(10.0, x)}), "%.2f", 240)
	UIKit.label(v, "Time of day (h)", 13, UIKit.TEXT_DIM)
	_tod = UIKit.slider(v, 0.0, 24.0, 0.05, 12.0, func(x: float) -> void:
		if not _syncing:
			_send({"set_time_of_day_h": x}), "%.2f", 240)
	UIKit.label(v, "Day of year", 13, UIKit.TEXT_DIM)
	_doy = UIKit.slider(v, 0.0, 364.0, 1.0, 172.0, func(x: float) -> void:
		if not _syncing:
			_send({"set_day_of_year": x}), "%d", 240)
	UIKit.label(v, "Weather presets", 13, UIKit.TEXT_DIM)
	var wr := HFlowContainer.new()
	v.add_child(wr)
	for w: String in ["clear", "cloudy", "overcast", "rain", "storm", "snow", "fog"]:
		var wn: String = w
		UIKit.button(wr, w.capitalize(), func() -> void: _send({"weather": wn}))
	var grid := GridContainer.new()
	grid.columns = 2
	v.add_child(grid)
	var items: Array = [
		["cloud_cover", 0.0, 1.0, 0.01], ["rain", 0.0, 1.0, 0.01], ["snow", 0.0, 1.0, 0.01],
		["fog", 0.0, 1.0, 0.01], ["humidity", 0.0, 1.0, 0.01], ["lightning", 0.0, 1.0, 0.01],
		["wind_speed", 0.0, 30.0, 0.1], ["wind_dir_deg", 0.0, 360.0, 1.0], ["temperature_c", -30.0, 40.0, 0.5],
		["wetness", 0.0, 1.0, 0.01], ["snow_depth_m", 0.0, 0.5, 0.005],
	]
	for it: Array in items:
		UIKit.label(grid, (it[0] as String).capitalize(), 13, UIKit.TEXT_DIM)
		var key: String = it[0]
		_weather_sliders[key] = UIKit.slider(grid, it[1], it[2], it[3], it[1], func(x: float) -> void:
			if not _syncing:
				_send({"weather": {key: x}}), "%.2f", 160)


func _send(ctl: Dictionary) -> void:
	if controller != null and controller.has_method("env_control"):
		controller.call("env_control", ctl)


func _process(delta: float) -> void:
	if not visible or controller == null:
		return
	_accum += delta
	if _accum < 0.25:
		return
	_accum = 0.0
	_syncing = true
	var s: EnvState = controller.call("get_state")
	if s != null:
		_tod.value = s.time_of_day_h
		_doy.value = s.day_of_year
		var ts: float = float(controller.get("time_scale")) if "time_scale" in controller else 1.0
		var paused: bool = bool(controller.get("paused")) if "paused" in controller else false
		_scale_label.text = "%.2fx%s" % [ts, "  (paused)" if paused else ""]
		_paused.set_pressed_no_signal(paused)
		var vals: Dictionary = {"cloud_cover": s.cloud_cover, "rain": s.rain, "snow": s.snow, "fog": s.fog,
			"humidity": s.humidity, "lightning": s.lightning, "wetness": s.wetness, "snow_depth_m": s.snow_depth_m,
			"temperature_c": s.temperature_c, "wind_speed": Vector2(s.wind.x, s.wind.z).length()}
		for k: String in vals:
			var sl: HSlider = _weather_sliders[k]
			if not sl.has_focus():
				sl.value = vals[k] # _syncing suppresses the send; the value label updates
	_syncing = false
