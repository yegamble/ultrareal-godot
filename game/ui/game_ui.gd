class_name GameUI
extends CanvasLayer
## In-game UI layer: HUD, pause menu, time & weather panel, map, diagnostics
## overlay and settings. Owns mouse capture and the UI toggles. Works while the
## tree is paused.

signal quit_to_menu
signal quit_to_desktop

var player: PlayerController
var env_controller: Object       # env_control(Dictionary) + get_state()
var session: GameSession
var scene_label: String = ""
## Set when something else feeds the map (SimMapFeed: world coordinates,
## people); otherwise the map follows the player in local coordinates.
var map_feed: Node

var hud: Hud
var pause_menu: PauseMenu
var env_panel: EnvPanel
var map_view: MapView
var diagnostics: DiagnosticsOverlay
var settings_screen: SettingsScreen
var _settings: Node
var _notice: Label
var _notice_until: int = 0


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_settings = get_node_or_null("/root/Settings")
	hud = Hud.new()
	hud.player = player
	hud.scene_label = scene_label
	if env_controller != null:
		hud.env_source = func() -> EnvState: return env_controller.call("get_state")
	add_child(hud)
	map_view = MapView.new()
	map_view.visible = false
	add_child(map_view)
	env_panel = EnvPanel.new()
	env_panel.controller = env_controller
	env_panel.visible = false
	env_panel.position = Vector2(16, 90)
	add_child(env_panel)
	diagnostics = DiagnosticsOverlay.new()
	diagnostics.visible = _settings != null and _settings.get_b("show_diagnostics")
	add_child(diagnostics)   # places itself top-right and fits the window
	pause_menu = PauseMenu.new()
	pause_menu.session = session
	pause_menu.visible = false
	pause_menu.resume_requested.connect(func() -> void: set_paused(false))
	pause_menu.settings_requested.connect(_open_settings)
	pause_menu.quit_to_menu_requested.connect(func() -> void:
		get_tree().paused = false
		quit_to_menu.emit())
	pause_menu.quit_to_desktop_requested.connect(func() -> void:
		get_tree().paused = false
		if quit_to_desktop.get_connections().is_empty():
			get_tree().quit()
		else:
			quit_to_desktop.emit())
	_notice = UIKit.label(self, "", 15, UIKit.ACCENT)
	_notice.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_notice.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_notice.offset_top = 48
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	_notice.add_theme_constant_override("shadow_offset_x", 1)
	_notice.add_theme_constant_override("shadow_offset_y", 1)
	add_child(pause_menu)
	_update_mouse()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if settings_screen != null:
			_close_settings()
		elif map_view.visible:
			map_view.visible = false
		else:
			set_paused(not pause_menu.visible)
		_update_mouse()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("toggle_map") and not pause_menu.visible:
		map_view.visible = not map_view.visible
		_update_mouse()
	elif event.is_action_pressed("toggle_diagnostics"):
		diagnostics.visible = not diagnostics.visible
		if _settings != null:
			_settings.values["show_diagnostics"] = diagnostics.visible
	elif event.is_action_pressed("toggle_env_panel") and not pause_menu.visible:
		env_panel.visible = not env_panel.visible
		_update_mouse()
	elif event.is_action_pressed("time_pause") and env_controller != null:
		env_controller.call("env_control", {"paused": not bool(env_controller.get("paused"))})
	elif event.is_action_pressed("time_faster") and env_controller != null:
		env_controller.call("env_control", {"time_scale": minf(float(env_controller.get("time_scale")) * 2.0, 100.0)})
	elif event.is_action_pressed("time_slower") and env_controller != null:
		env_controller.call("env_control", {"time_scale": maxf(float(env_controller.get("time_scale")) * 0.5, 0.1)})
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed and not Unattended.pointer_captured() and not _any_panel_open():
		Unattended.set_pointer_captured(true)   # never a real capture in unattended runs


func set_paused(p: bool) -> void:
	pause_menu.visible = p
	get_tree().paused = p
	_update_mouse()


func _any_panel_open() -> bool:
	return pause_menu.visible or map_view.visible or env_panel.visible or settings_screen != null


func _update_mouse() -> void:
	# Real capture only when a person launched the game; tests, benchmarks and
	# capture tools keep the user's cursor free (see Unattended).
	Unattended.set_pointer_captured(not _any_panel_open())
	if DisplayServer.get_name() == "headless":
		return
	if player != null:
		player.tools.input_enabled = not _any_panel_open()


func _open_settings() -> void:
	settings_screen = SettingsScreen.new()
	settings_screen.closed.connect(_close_settings)
	add_child(settings_screen)
	_update_mouse()


func _close_settings() -> void:
	if settings_screen != null:
		settings_screen.queue_free()
		settings_screen = null
	_update_mouse()


## Short on-screen message (autosave, world notices, errors).
func notify(text: String, seconds: float = 3.0) -> void:
	_notice.text = text
	_notice.visible = true
	_notice_until = Time.get_ticks_msec() + int(seconds * 1000.0)


func notice_text() -> String:
	return _notice.text if _notice.visible else ""


func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"game_ui.proc", t0)


func _process_body(_delta: float) -> void:
	if _notice.visible and Time.get_ticks_msec() > _notice_until:
		_notice.visible = false
	if map_view.visible and player != null and map_feed == null:
		var p: Vector3 = player.global_position
		map_view.set_player(Vector2(p.x, p.z), player.yaw)
