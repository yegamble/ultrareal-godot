class_name SettingsScreen
extends Control
## Settings editor generated from the Settings autoload values: quality preset
## plus every individual option (changing one switches the preset to Custom).

signal closed

const ENUMS: Dictionary = {
	"upscaler": "UPSCALER_NAMES",
	"gi_mode": "GI_NAMES",
}
## key -> [min, max, step] for numeric values.
const RANGES: Dictionary = {
	"render_scale": [0.5, 1.0, 0.05], "msaa": [0, 3, 1], "ssao_quality": [0, 4, 1], "ssr_steps": [8, 256, 8],
	"fog_volume_size": [32, 256, 16], "shadow_size": [1024, 16384, 1024], "shadow_filter": [0, 5, 1],
	"shadow_distance": [50.0, 1000.0, 10.0], "shadow_splits": [2, 4, 2], "view_distance": [500.0, 20000.0, 100.0],
	"terrain_radius": [128.0, 4096.0, 64.0], "lod_threshold": [0.25, 8.0, 0.25], "veg_density": [0.0, 1.0, 0.05], "veg_crown": [0.3, 1.0, 0.05],
	"veg_lod0": [10.0, 200.0, 5.0], "veg_lod1": [40.0, 600.0, 10.0], "veg_far": [100.0, 4000.0, 50.0],
	"grass_radius": [0.0, 150.0, 5.0], "cloud_steps": [0, 64, 2], "precip_particles": [0, 60000, 1000],
	"mesh_budget_ms": [0.5, 16.0, 0.5], "debris_cap": [8, 1024, 8], "physics_hz": [30, 240, 10], "fov": [50.0, 110.0, 1.0],
	"mouse_sensitivity": [0.0005, 0.01, 0.0005], "gamepad_look_speed": [0.5, 6.0, 0.1], "max_fps": [0, 360, 10],
	"master_volume": [0.0, 1.0, 0.05], "effects_volume": [0.0, 1.0, 0.05], "ambience_volume": [0.0, 1.0, 0.05],
}

var _settings: Node
var _grid: GridContainer
var _last_preset: int = 2
var _preset_opt: OptionButton
var _rebuilding: bool = false


func _ready() -> void:
	_settings = get_node_or_null("/root/Settings")
	UIKit.full_rect(self)
	theme = UIKit.theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.6)
	UIKit.full_rect(bg)
	add_child(bg)
	var center := CenterContainer.new()
	UIKit.full_rect(center)
	add_child(center)
	var p := UIKit.panel(center)
	p.custom_minimum_size = Vector2(760, 640)
	var v := UIKit.vbox(p, 10)
	UIKit.label(v, "Settings", 26, UIKit.ACCENT)
	var top := UIKit.hbox(v)
	UIKit.label(top, "Quality preset", 16)
	_preset_opt = UIKit.option(top, _settings.PRESET_NAMES if _settings != null else PackedStringArray(), 0, _on_preset)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = 480
	v.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 18)
	scroll.add_child(_grid)
	var buttons := UIKit.hbox(v)
	UIKit.button(buttons, "Save & close", _on_close, 160)
	UIKit.button(buttons, "Revert to preset", _revert_preset, 160)
	if _settings != null:
		if _settings.is_preset(_settings.get_i("preset")):
			_last_preset = _settings.get_i("preset")
		_settings.changed.connect(_sync_preset)
	_rebuild()


func _sync_preset() -> void:
	if _preset_opt != null and not _rebuilding:
		_preset_opt.select(_settings.get_i("preset"))


func _revert_preset() -> void:
	var i: int = _settings.get_i("preset")
	_on_preset(i if _settings.is_preset(i) else _last_preset)


func _on_preset(i: int) -> void:
	if not _settings.is_preset(i):
		_sync_preset()
		return
	_last_preset = i
	_settings.apply_preset(i)
	_rebuild()


func _rebuild() -> void:
	if _settings == null:
		return
	_rebuilding = true
	for c: Node in _grid.get_children():
		c.queue_free()
	_preset_opt.select(_settings.get_i("preset"))
	var keys: Array = _settings.values.keys()
	keys.sort()
	for key: String in keys:
		if key == "preset":
			continue
		var val: Variant = _settings.values[key]
		UIKit.label(_grid, key.capitalize(), 14, UIKit.TEXT_DIM)
		var k: String = key
		if key == "sim_transport":
			var opts: PackedStringArray = ["auto", "native", "ipc"]
			UIKit.option(_grid, opts, maxi(opts.find(str(val)), 0), func(idx: int) -> void: _settings.set_value(k, opts[idx]))
		elif ENUMS.has(key):
			var names: PackedStringArray = _settings.get(ENUMS[key])
			UIKit.option(_grid, names, int(val), func(idx: int) -> void: _settings.set_value(k, idx))
		elif typeof(val) == TYPE_BOOL:
			var cb := CheckBox.new()
			cb.button_pressed = val
			cb.toggled.connect(func(on: bool) -> void: _settings.set_value(k, on))
			_grid.add_child(cb)
		elif RANGES.has(key):
			var r: Array = RANGES[key]
			var is_int: bool = typeof(val) == TYPE_INT
			UIKit.slider(_grid, float(r[0]), float(r[1]), float(r[2]), float(val), func(x: float) -> void:
				if _rebuilding:
					return
				_settings.set_value(k, int(x) if is_int else x), "%d" if is_int else "%.4f")
		else:
			UIKit.label(_grid, str(val), 14)
	_rebuilding = false


func _on_close() -> void:
	if _settings != null:
		_settings.save_to_disk()
	closed.emit()
