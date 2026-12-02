class_name Hud
extends Control
## In-game HUD: crosshair, tool hotbar + status, time/weather readout, camera
## mode, and a fixed label that this is the presentation test scene when so.

var player: PlayerController
var env_source: Callable        # () -> EnvState
var scene_label: String = ""

var _crosshair: Control
var _hotbar: HBoxContainer
var _slots: Array[PanelContainer] = []
var _status: Label
var _env_label: Label
var _mode_label: Label
var _scene_label: Label
## Inspect readout next to the crosshair (tools with a readout() method).
var inspect_panel: PanelContainer
var inspect_label: Label
var _accum: float = 0.0


func _ready() -> void:
	UIKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UIKit.theme()
	_crosshair = Control.new()
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.draw.connect(_draw_crosshair)
	add_child(_crosshair)
	var bottom := VBoxContainer.new()
	bottom.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	bottom.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.offset_bottom = -18
	bottom.alignment = BoxContainer.ALIGNMENT_END
	add_child(bottom)
	_status = UIKit.label(bottom, "", 14, UIKit.TEXT_DIM)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hotbar = UIKit.hbox(bottom, 6)
	_hotbar.alignment = BoxContainer.ALIGNMENT_CENTER
	var tl := VBoxContainer.new()
	tl.position = Vector2(16, 12)
	add_child(tl)
	_env_label = UIKit.label(tl, "", 15)
	_env_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_env_label.add_theme_constant_override("shadow_offset_x", 1)
	_env_label.add_theme_constant_override("shadow_offset_y", 1)
	_mode_label = UIKit.label(tl, "", 13, Color(0.9, 0.92, 0.95))
	_mode_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_mode_label.add_theme_constant_override("shadow_offset_x", 1)
	_mode_label.add_theme_constant_override("shadow_offset_y", 1)
	inspect_panel = UIKit.panel(self)
	inspect_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inspect_panel.set_anchors_preset(Control.PRESET_CENTER)
	inspect_panel.grow_horizontal = Control.GROW_DIRECTION_END
	inspect_panel.grow_vertical = Control.GROW_DIRECTION_END
	inspect_panel.offset_left = 36
	inspect_panel.offset_top = 24
	inspect_panel.offset_right = 36
	inspect_panel.offset_bottom = 24
	inspect_panel.visible = false
	inspect_label = UIKit.label(inspect_panel, "", 14, Color(0.93, 0.94, 0.95))
	inspect_label.custom_minimum_size.x = 280
	_scene_label = UIKit.label(self, "", 13, UIKit.ACCENT)
	_scene_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_scene_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_scene_label.offset_right = -16
	_scene_label.offset_top = 12
	_scene_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if player != null:
		bind_player(player)


func bind_player(p: PlayerController) -> void:
	player = p
	if not is_inside_tree():
		return
	for c: Node in _hotbar.get_children():
		c.queue_free()
	_slots.clear()
	for i: int in p.tools.tools.size():
		var t: PlayerTool = p.tools.tools[i]
		var slot := PanelContainer.new()
		slot.custom_minimum_size = Vector2(92, 40)
		var l := Label.new()
		l.text = "%d  %s" % [i + 1, t.tool_name]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		slot.add_child(l)
		_hotbar.add_child(slot)
		_slots.append(slot)
	p.tools.tool_selected.connect(func(_i: int, _t: PlayerTool) -> void: _refresh_slots())
	p.camera_mode_changed.connect(func(_m: int) -> void: _refresh_mode())
	_refresh_slots()
	_refresh_mode()


func _refresh_slots() -> void:
	for i: int in _slots.size():
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(4)
		sb.bg_color = Color(0.45, 0.36, 0.12, 0.9) if i == player.tools.selected else Color(0.05, 0.06, 0.07, 0.7)
		sb.set_content_margin_all(6)
		_slots[i].add_theme_stylebox_override("panel", sb)


func _refresh_mode() -> void:
	if player == null:
		return
	var txt: String = PlayerController.MODE_NAMES[player.mode] + "  [V] camera"
	if player.mode == PlayerController.CameraMode.FREE_FLIGHT or player.mode == PlayerController.CameraMode.SPECTATOR:
		txt += "   speed %.0f m/s [+/-]" % player.fly_speed
	if player.swimming:
		txt += "   SWIMMING"
	_mode_label.text = txt
	_crosshair.visible = player.mode != PlayerController.CameraMode.SPECTATOR


func _draw_crosshair() -> void:
	var c := Color(1, 1, 1, 0.85)
	var s: float = 7.0
	_crosshair.draw_line(Vector2(-s, 0), Vector2(-2, 0), c, 1.5)
	_crosshair.draw_line(Vector2(2, 0), Vector2(s, 0), c, 1.5)
	_crosshair.draw_line(Vector2(0, -s), Vector2(0, -2), c, 1.5)
	_crosshair.draw_line(Vector2(0, 2), Vector2(0, s), c, 1.5)


func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"hud.proc", t0)


func _process_body(delta: float) -> void:
	_accum += delta
	if _accum < 0.1:
		return
	_accum = 0.0
	_scene_label.text = scene_label
	if player != null and player.tools.current() != null:
		var t: PlayerTool = player.tools.current()
		_status.text = t.status()
		_refresh_mode()
		var ro: String = str(t.call("readout")) if t.has_method("readout") else ""
		inspect_panel.visible = ro != ""
		if ro != "" and inspect_label.text != ro:
			inspect_label.text = ro
			inspect_panel.reset_size()
	else:
		inspect_panel.visible = false
	if env_source.is_valid():
		var s: EnvState = env_source.call()
		if s != null:
			_env_label.text = env_text(s)


static func env_text(s: EnvState) -> String:
	var hh: int = int(s.time_of_day_h)
	var mm: int = int((s.time_of_day_h - hh) * 60.0)
	var wind_speed: float = Vector2(s.wind.x, s.wind.z).length()
	var wind_from: float = EnvState.wind_from_deg(s.wind) # meteorological "from" bearing, as the F2 panel
	var sky: String = "clear"
	if s.cloud_cover > 0.85:
		sky = "overcast"
	elif s.cloud_cover > 0.55:
		sky = "mostly cloudy"
	elif s.cloud_cover > 0.25:
		sky = "partly cloudy"
	var precip: String = ""
	if s.snow > 0.05:
		precip = ", snow"
	elif s.rain > 0.6:
		precip = ", heavy rain"
	elif s.rain > 0.05:
		precip = ", rain"
	if s.fog > 0.3:
		precip += ", fog"
	if s.lightning > 0.05:
		precip += ", thunderstorm"
	return "%02d:%02d  day %d   %.1f °C  RH %d%%\n%s%s   wind %.1f m/s from %03d°" % [hh, mm, int(s.day_of_year) + 1, s.temperature_c, int(s.humidity * 100.0), sky, precip, wind_speed, posmod(roundi(wind_from), 360)]
