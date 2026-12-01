extends Node3D
## PRESENTATION TEST SCENE (no Go core). Composes the sandbox world, the player
## rig with tools, and the in-game UI. Seeded from GameSession.pending_config
## (world creation) or a sandbox save (GameSession.pending_save).

const LABEL: String = "PRESENTATION TEST SCENE — local data, Go core not connected"

var world: SandboxWorld
var player: PlayerController
var ui: GameUI
var session: SandboxSession
var config: WorldConfig


func _ready() -> void:
	InputSetup.register()
	var pending_state: Dictionary = {}
	var save_name: String = GameSession.pending_save
	if save_name != "":
		var d: Dictionary = SaveStore.load_save(save_name)
		if not d.is_empty():
			config = d["config"]
			pending_state = d["state"]
	if config == null:
		config = GameSession.pending_config if GameSession.pending_config != null else WorldConfig.from_preset("small", "1")
	var world_name: String = save_name if save_name != "" else (GameSession.pending_name if GameSession.pending_name != "" else "sandbox")
	GameSession.pending_save = ""

	world = SandboxWorld.new()
	world.name = "SandboxWorld"
	# Local heightfield seed: low 31 bits of the uint64 config seed.
	world.world_seed = WorldConfig.u64_from_dec(str(config.data["seed"])) & 0x7FFFFFFF
	add_child(world)

	player = PlayerController.new()
	player.name = "Player"
	var interaction := SandboxInteraction.new(world)
	player.world = interaction
	add_child(player)
	WorldGravity.apply(get_world_3d(), float(config.data["gravity"]))
	player.gravity_vec = Vector3(0.0, -float(config.data["gravity"]), 0.0)
	player.teleport(world.spawn_position(), 0.0)

	session = SandboxSession.new(world, player, config, world_name)
	ui = GameUI.new()
	ui.player = player
	ui.env_controller = world.env_driver
	ui.session = session
	ui.scene_label = LABEL
	ui.quit_to_menu.connect(func() -> void: get_tree().change_scene_to_file("res://ui/main.tscn"))
	add_child(ui)
	ui.diagnostics.extra_lines = _diag_lines
	_build_map.call_deferred()
	if not pending_state.is_empty():
		session.apply_state.call_deferred(pending_state)


func _diag_lines() -> String:
	return "terrain chunks %d (pending %d)   veg instances %d   grass tiles %d" % [
		world.terrain.loaded_keys().size(), world.terrain.pending_count(), world.vegetation.instance_count(), world.grass.tile_count()]


func _process(_delta: float) -> void:
	# Keep the player from falling through before terrain collision streams in.
	var walking: bool = player.mode <= PlayerController.CameraMode.THIRD_PERSON
	var ground_ready: bool = not is_nan(world.terrain.height_at(player.global_position.x, player.global_position.z)) and world.terrain.get_body(floori(player.global_position.x / 64.0), floori(player.global_position.z / 64.0)).is_valid()
	player.set_physics_process(ground_ready or not walking)


## Map data: hillshaded heightmap of the local heightfield (worker thread),
## the road, the material wall footprints and the lake.
func _build_map() -> void:
	var hf := LocalHeightfield.new(world.world_seed)
	var rect := Rect2(-1024, -1024, 2048, 2048)
	var done: Callable = _set_map_image   # delivered with call_deferred (thread-safe)
	var task: int = ThreadGuard.task(func() -> void:
		var nz: Array[FastNoiseLite] = hf._noises()
		var img: Image = MapView.render_heightmap(func(x: float, z: float) -> float: return hf.height_at(x, z, nz), rect, 256, LocalHeightfield.SEA_LEVEL)
		done.call_deferred(img, rect), "sandbox map")
	var roads: Array[PackedVector2Array] = [PackedVector2Array([Vector2(-900, 0), Vector2(900, 0)])]
	ui.map_view.set_roads(roads, PackedFloat32Array([LocalHeightfield.ROAD_HALF_WIDTH * 2.0]))
	var b: Array[PackedVector2Array] = [PackedVector2Array([Vector2(-9, 5.8), Vector2(11.5, 5.8), Vector2(11.5, 6.2), Vector2(-9, 6.2)])]
	ui.map_view.set_buildings(b)
	ui.map_view.add_marker("physics test area", Vector2(0, 12), Color(1, 0.5, 0.2))
	ui.map_view.add_marker("lake", Vector2(210, 160), Color(0.4, 0.7, 1.0))
	set_meta("map_task", task)


func _set_map_image(img: Image, rect: Rect2) -> void:
	if has_meta("map_task"):
		WorkerThreadPool.wait_for_task_completion(int(get_meta("map_task")))
		remove_meta("map_task")
	ui.map_view.set_heightmap(img, rect)


func _exit_tree() -> void:
	WorldGravity.reset(get_world_3d())
	if has_meta("map_task"):
		WorkerThreadPool.wait_for_task_completion(int(get_meta("map_task")))
