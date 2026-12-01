extends SceneTree
## Dev tool: the real game scene in third person; walks / runs the player and
## saves screenshots of the player's procedural body.
## Usage: Godot --path game -s res://devtools/player_body_preview.gd -- <out_dir>

var game: GameWorldScene


func _initialize() -> void:
	_saves_dir = BenchUtil.isolate_saves()   # never the player's saves
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://player_body_preview"
	DirAccess.make_dir_recursive_absolute(out_dir)
	BenchUtil.keep_window_drawable()
	var cfg := WorldConfig.from_preset("suburb", "7")
	cfg.data["persistence"] = 0
	GameSession.pending_config = cfg
	GameSession.pending_name = "player-body-preview"
	GameSession.pending_save = ""
	game = (load("res://scenes/game_world.tscn") as PackedScene).instantiate()
	root.add_child(game)
	_run.call_deferred(out_dir)


func _shot(out_dir: String, n: String) -> void:
	var img: Image = await BenchUtil.capture(self)
	BenchUtil.save_image(img, out_dir.path_join(n + ".png"))
	print("saved ", n)


func _run(out_dir: String) -> void:
	await game.world_ready
	game.env_controller.env_control({"set_time_of_day_h": 10.0, "weather": "clear"})
	game.ui.hud.visible = false
	var p: PlayerController = game.player
	p.set_mode(PlayerController.CameraMode.THIRD_PERSON)
	p.third_person_distance = 2.6
	p.pitch = -0.18
	for i: int in 120:
		await process_frame
	Input.action_press("move_forward")
	for i: int in 70:
		await process_frame
	await _shot(out_dir, "player_walk")
	Input.action_press("sprint")
	for i: int in 70:
		await process_frame
	await _shot(out_dir, "player_run")
	Input.action_release("sprint")
	Input.action_release("move_forward")
	for i: int in 60:
		await process_frame
	p.yaw += PI * 0.75
	for i: int in 30:
		await process_frame
	await _shot(out_dir, "player_idle_front")
	await game._shutdown()
	quit()


## Temporary save root of this run (BenchUtil.isolate_saves), removed at exit.
var _saves_dir: String = ""


func _finalize() -> void:
	BenchUtil.cleanup_saves(_saves_dir)
