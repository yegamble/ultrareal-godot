extends Control
## Main menu (main scene). Routes to world creation and loading (both open
## the game scene on the real core), the presentation test scene (no core)
## and settings.

const SANDBOX_SCENE: String = "res://scenes/sandbox_local.tscn"
const GAME_SCENE: String = "res://scenes/game_world.tscn"

var _menu: Control
var _overlay: Control


func _ready() -> void:
	InputSetup.register()
	UIKit.full_rect(self)
	theme = UIKit.theme()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var bg := TextureRect.new()
	bg.texture = _gradient()
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	UIKit.full_rect(bg)
	add_child(bg)
	_menu = VBoxContainer.new()
	_menu.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	_menu.offset_left = 96
	_menu.add_theme_constant_override("separation", 12)
	add_child(_menu)
	UIKit.label(_menu, "ULTRAREAL", 54, Color(0.95, 0.93, 0.88))
	UIKit.label(_menu, "procedural world simulation", 18, UIKit.TEXT_DIM)
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 24
	_menu.add_child(spacer)
	UIKit.button(_menu, "Create world", _show_create, 300)
	UIKit.button(_menu, "Load world", _show_load, 300)
	UIKit.button(_menu, "Presentation test scene (no core)", _open_sandbox, 300)
	UIKit.button(_menu, "Settings", _show_settings, 300)
	UIKit.button(_menu, "Quit", func() -> void: get_tree().quit(), 300)
	var core: String = "native library" if SimNativeTransport.available() else ("ultrareal-sim (IPC)" if SimIpcTransport.available() else "NOT BUILT - run tools/build_core.sh")
	var note := UIKit.label(self, "Simulation core: %s" % core, 13, UIKit.TEXT_DIM)
	note.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	note.offset_left = 96
	note.offset_top = -40


static func _gradient() -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color(0.13, 0.2, 0.3))
	g.set_color(1, Color(0.02, 0.025, 0.03))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill_from = Vector2(0.5, 0.0)
	t.fill_to = Vector2(0.5, 1.0)
	return t


func _set_overlay(c: Control) -> void:
	if _overlay != null:
		_overlay.queue_free()
	_overlay = c
	_menu.visible = c == null
	if c != null:
		add_child(c)


func _show_create() -> void:
	var s := WorldCreateScreen.new()
	s.back_requested.connect(func() -> void: _set_overlay(null))
	s.create_requested.connect(func(cfg: WorldConfig, n: String) -> void:
		GameSession.pending_config = cfg
		GameSession.pending_name = n
		GameSession.pending_save = ""
		get_tree().change_scene_to_file(GAME_SCENE))
	_set_overlay(s)


func _show_load() -> void:
	var s := LoadWorldScreen.new()
	s.back_requested.connect(func() -> void: _set_overlay(null))
	s.load_requested.connect(func(n: String) -> void:
		GameSession.pending_save = n
		GameSession.pending_config = null
		get_tree().change_scene_to_file(GAME_SCENE))
	_set_overlay(s)


func _show_settings() -> void:
	var s := SettingsScreen.new()
	s.closed.connect(func() -> void: _set_overlay(null))
	_set_overlay(s)


func _open_sandbox() -> void:
	GameSession.pending_config = null
	GameSession.pending_save = ""
	GameSession.pending_name = "sandbox"
	get_tree().change_scene_to_file(SANDBOX_SCENE)
