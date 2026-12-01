class_name EnvPanel
extends PanelContainer
## Time controls (pause, slow motion 0.1-1x, fast forward up to 100x, time of
## day, day of year) and weather controls. Every action is sent as a
## Dictionary shaped like the protocol's EnvControl JSON to [member controller]
## (anything with `env_control(Dictionary)` and `get_state() -> EnvState`:
## the local EnvDriver or SimEnvController). The controller may declare what
## it can do: `weather_presets() -> PackedStringArray` (buttons; "auto"
## releases the override) and `weather_overrides() -> PackedStringArray`
## (quantities it can set). Quantities it cannot set are shown read-only, as
## live readouts, with a note; no control is shown that does nothing.
##
## Weather changes blend in (the core: over 90 sim seconds, verification-2
## finding 8), so each settable slider holds the target the player asked for
## and a separate column shows the live value moving toward it; nothing
## overwrites a slider while it is dragged. "Auto" releases every target.
## Wind direction is shown and set as the meteorological bearing the wind
## blows FROM (as the HUD); the protocol's `wind_dir_deg` (toward) is
## converted on send.

var controller: Object
var _scale_label: Label
var _tod: HSlider
var _doy: HSlider
var _paused: CheckBox
var _syncing: bool = false
var _accum: float = 0.0
var _weather_sliders: Dictionary = {}
var _weather_buttons: Dictionary = {}   # preset name -> Button
var _readonly_note: Label
var _live_labels: Dictionary = {}       # quantity -> Label (live value column)
var _requested: Dictionary = {}         # quantity -> target the player set (panel units)
var _dragging: Dictionary = {}          # Slider -> true while the player drags it

## Every per-quantity weather control: [key, min, max, step].
const QUANTITIES: Array = [
	["cloud_cover", 0.0, 1.0, 0.01], ["rain", 0.0, 1.0, 0.01], ["snow", 0.0, 1.0, 0.01],
	["fog", 0.0, 1.0, 0.01], ["humidity", 0.0, 1.0, 0.01], ["lightning", 0.0, 1.0, 0.01],
	["wind_speed", 0.0, 30.0, 0.1], ["wind_dir_deg", 0.0, 360.0, 1.0], ["temperature_c", -30.0, 40.0, 0.5],
	["wetness", 0.0, 1.0, 0.01], ["snow_depth_m", 0.0, 0.5, 0.005],
]
## Row captions (units; wind direction in the meteorological convention).
const CAPTIONS: Dictionary = {
	"cloud_cover": "Cloud cover", "lightning": "Thunderstorm", "wind_speed": "Wind (m/s)",
	"wind_dir_deg": "Wind from (°)", "temperature_c": "Temp (°C)", "snow_depth_m": "Snow depth (m)",
}
const DEFAULT_PRESETS: PackedStringArray = ["clear", "cloudy", "overcast", "rain", "storm", "snow", "fog"]

const SCALES: Array[float] = [0.1, 0.25, 0.5, 1.0, 2.0, 10.0, 30.0, 100.0]


func _ready() -> void:
	theme = UIKit.theme()
	custom_minimum_size = Vector2(440, 0)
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
	_track_drag(UIKit.slider(v, -1.0, 2.0, 0.01, 0.0, func(x: float) -> void:
		if not _syncing:
			_send({"time_scale": pow(10.0, x)}), "%.2f", 240))
	UIKit.label(v, "Time of day (h)", 13, UIKit.TEXT_DIM)
	_tod = UIKit.slider(v, 0.0, 24.0, 0.05, 12.0, func(x: float) -> void:
		if not _syncing:
			_send({"set_time_of_day_h": x}), "%.2f", 240)
	_track_drag(_tod)
	UIKit.label(v, "Day of year", 13, UIKit.TEXT_DIM)
	_doy = UIKit.slider(v, 0.0, 364.0, 1.0, 172.0, func(x: float) -> void:
		if not _syncing:
			_send({"set_day_of_year": x}), "%d", 240)
	_track_drag(_doy)
	UIKit.label(v, "Weather presets", 13, UIKit.TEXT_DIM)
	var wr := HFlowContainer.new()
	v.add_child(wr)
	var presets: PackedStringArray = controller.call("weather_presets") if controller != null and controller.has_method("weather_presets") else DEFAULT_PRESETS
	for w: String in presets:
		var wn: String = w
		var b := UIKit.button(wr, "Auto" if w == "auto" else w.capitalize(), func() -> void: _on_preset(wn))
		if w == "auto":
			b.tooltip_text = "Release the weather override: the simulation's own weather again."
		_weather_buttons[w] = b
	var settable: PackedStringArray = controller.call("weather_overrides") if controller != null and controller.has_method("weather_overrides") else PackedStringArray(QUANTITIES.map(func(it: Array) -> String: return it[0]))
	var grid := GridContainer.new()
	grid.columns = 3
	v.add_child(grid)
	UIKit.label(grid, "", 12, UIKit.TEXT_DIM)
	UIKit.label(grid, "target", 12, UIKit.TEXT_DIM)
	UIKit.label(grid, "live", 12, UIKit.TEXT_DIM)
	var readonly: int = 0
	for it: Array in QUANTITIES:
		var key: String = it[0]
		var l := UIKit.label(grid, str(CAPTIONS.get(key, key.capitalize())), 13, UIKit.TEXT_DIM)
		_weather_sliders[key] = UIKit.slider(grid, it[1], it[2], it[3], it[1], func(x: float) -> void:
			if not _syncing:
				_set_quantity(key, x), "%.0f" if key == "wind_dir_deg" else "%.2f", 150)
		_track_drag(_weather_sliders[key])
		var live := UIKit.label(grid, "", 13, UIKit.TEXT_DIM)
		live.custom_minimum_size.x = 64
		_live_labels[key] = live
		if key == "wind_dir_deg":
			l.tooltip_text = "Compass bearing the wind blows from (meteorological): 270 = a west wind."
		if not settable.has(key):
			# A live readout of the simulation, not a control.
			var sl: HSlider = _weather_sliders[key]
			sl.editable = false
			sl.focus_mode = Control.FOCUS_NONE
			sl.modulate = Color(1, 1, 1, 0.6)
			sl.tooltip_text = "Read-only: current value from the simulation (this core cannot override it)."
			l.tooltip_text = sl.tooltip_text
			readonly += 1
	if readonly > 0:
		_readonly_note = UIKit.label(v, "Dimmed values are live readouts: this backend cannot override them.", 12, UIKit.TEXT_DIM)
		_readonly_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_readonly_note.custom_minimum_size.x = 340
	var note := UIKit.label(v, "Weather changes blend in gradually (on the simulation core over about 90 s of game time): each slider keeps your target, \"live\" shows the weather now (→ still blending). Auto releases all targets.", 12, UIKit.TEXT_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.x = 400


func _track_drag(sl: Slider) -> void:
	sl.drag_started.connect(func() -> void: _dragging[sl] = true)
	sl.drag_ended.connect(func(_changed: bool) -> void: _dragging.erase(sl))


## A weather slider moved by the player: remember the target and send it
## (wind direction: the panel's "from" bearing becomes the protocol's toward).
func _set_quantity(key: String, x: float) -> void:
	_requested[key] = x
	var v: float = EnvState.toward_deg_from(x) if key == "wind_dir_deg" else x
	_send({"weather": {key: v}})


func _on_preset(name: String) -> void:
	if name == "auto":
		_requested.clear()   # every override released: the sliders follow the live weather again
	_send({"weather": name})


## The live value of every weather quantity in panel units.
static func live_values(s: EnvState) -> Dictionary:
	return {"cloud_cover": s.cloud_cover, "rain": s.rain, "snow": s.snow, "fog": s.fog,
		"humidity": s.humidity, "lightning": s.lightning, "wetness": s.wetness, "snow_depth_m": s.snow_depth_m,
		"temperature_c": s.temperature_c, "wind_speed": Vector2(s.wind.x, s.wind.z).length(),
		"wind_dir_deg": EnvState.wind_from_deg(s.wind)}


## How close the live value must be to count as "reached": the reported
## wind includes gusts (speed +-35 %, direction turbulence).
static func _tolerance(key: String, target: float, step: float) -> float:
	match key:
		"wind_speed":
			return maxf(0.5, 0.4 * target)
		"wind_dir_deg":
			return 20.0
	return step * 1.5


## The target the player set for [param key] (NAN when the slider follows the live weather).
func requested(key: String) -> float:
	return float(_requested.get(key, NAN))


func _send(ctl: Dictionary) -> void:
	if controller != null and controller.has_method("env_control"):
		controller.call("env_control", ctl)


func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"env_panel.proc", t0)


func _process_body(delta: float) -> void:
	if not visible or controller == null:
		return
	_accum += delta
	if _accum < 0.25:
		return
	_accum = 0.0
	_syncing = true
	var s: EnvState = controller.call("get_state")
	if s != null:
		if not _dragging.has(_tod):
			_tod.value = s.time_of_day_h
		if not _dragging.has(_doy):
			_doy.value = s.day_of_year
		var ts: float = float(controller.get("time_scale")) if "time_scale" in controller else 1.0
		var paused: bool = bool(controller.get("paused")) if "paused" in controller else false
		_scale_label.text = "%.2fx%s" % [ts, "  (paused)" if paused else ""]
		_paused.set_pressed_no_signal(paused)
		var vals: Dictionary = live_values(s)
		for k: String in vals:
			var sl: HSlider = _weather_sliders[k]
			var live: float = vals[k]
			var lab: Label = _live_labels[k]
			lab.text = ("%.0f" if k == "wind_dir_deg" else "%.2f") % (posmod(roundi(live), 360) if k == "wind_dir_deg" else live)
			if _requested.has(k):
				# Hold the player's target; show whether the weather is still blending toward it.
				var d: float = absf(live - float(_requested[k]))
				if k == "wind_dir_deg":
					d = absf(wrapf(d, -180.0, 180.0))
				var blending: bool = d > _tolerance(k, float(_requested[k]), sl.step)
				lab.text = ("→ " if blending else "= ") + lab.text
				lab.modulate = UIKit.ACCENT if blending else Color.WHITE
			else:
				lab.modulate = Color.WHITE
				if sl.editable and not _dragging.has(sl):
					sl.value = live # _syncing suppresses the send; the value label updates
				elif not sl.editable:
					sl.value = live
					lab.text = ""
	_syncing = false
