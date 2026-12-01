extends SceneTree
## Dev tool: walks the real UI flow (main menu -> world creation -> sandbox
## scene with HUD, panels, pause menu, map, camera modes, tools) and saves
## screenshots. Usage: Godot --path game -s res://bench/ui_preview.gd -- <out_dir>

var out_dir: String = "user://ui_preview"


func _initialize() -> void:
	_saves_dir = BenchUtil.isolate_saves()   # never the player's saves
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	BenchUtil.keep_window_drawable()
	_run.call_deferred()


func _shot(n: String) -> void:
	await _frames(20)
	var img: Image = await BenchUtil.capture(self)
	BenchUtil.save_image(img, out_dir.path_join(n + ".png"))
	print("saved ", n)


func _frames(n: int) -> void:
	for i: int in n:
		await process_frame


func _run() -> void:
	change_scene_to_file("res://ui/main.tscn")
	await _frames(10)
	await _shot("ui_main_menu")
	var menu: Node = current_scene
	menu.call("_show_create")
	await _frames(5)
	await _shot("ui_world_create")
	# Create a world through the screen's own signal.
	var screen: WorldCreateScreen = null
	for c: Node in menu.get_children():
		if c is WorldCreateScreen:
			screen = c
	screen.set_config(WorldConfig.from_preset("town", "424242"))
	screen.create_requested.emit(screen.get_config(), "ui_preview_world")
	await _frames(10)
	var sandbox: Node = current_scene
	var world: SandboxWorld = sandbox.get("world")
	var t0: int = Time.get_ticks_msec()
	while not world.is_streaming_idle() and Time.get_ticks_msec() - t0 < 90000:
		await process_frame
	await _frames(120)
	var ui: GameUI = sandbox.get("ui")
	var player: PlayerController = sandbox.get("player")
	player.yaw = deg_to_rad(180.0)
	player.pitch = -0.1
	ui.diagnostics.visible = true
	await _shot("ui_hud_first_person")
	ui.env_panel.visible = true
	await _shot("ui_env_panel")
	ui.env_panel.visible = false
	player.set_mode(PlayerController.CameraMode.THIRD_PERSON)
	await _shot("ui_third_person")
	player.set_mode(PlayerController.CameraMode.FREE_FLIGHT)
	player.teleport(player.global_position + Vector3(0, 25, 25))
	player.pitch = -0.45
	await _shot("ui_free_flight")
	player.set_mode(PlayerController.CameraMode.FIRST_PERSON)
	player.teleport(world.spawn_position(), deg_to_rad(180.0))
	player.tools.select(3)
	player.pitch = -0.5
	await _shot("ui_terrain_tool")
	ui.map_view.visible = true
	ui.map_view.meters_per_px = 1.2
	await _frames(30)
	await _shot("ui_map")
	ui.map_view.visible = false
	ui.set_paused(true)
	await _shot("ui_pause_menu")
	ui.set_paused(false)
	ui.call("_open_settings")
	await _shot("ui_settings")
	quit()


## Temporary save root of this run (BenchUtil.isolate_saves), removed at exit.
var _saves_dir: String = ""


func _finalize() -> void:
	BenchUtil.cleanup_saves(_saves_dir)
