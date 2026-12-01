extends SceneTree
## Dev tool: runs the real game scene on the core (windowed) and saves
## screenshots of the residents: a street with walkers, a close-up of a
## walker, a person seated indoors, someone asleep, a street at dusk.
## Usage: Godot --path game -s res://devtools/people_world_preview.gd -- <out_dir> [preset:seed] [filter]

var out_dir: String = "user://people_world_preview"
var game: GameWorldScene
var cam: Camera3D
var follow_id: int = 0
var follow_off := Vector3.ZERO


func _initialize() -> void:
	_saves_dir = BenchUtil.isolate_saves()   # never the player's saves
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	var spec: String = args[1] if args.size() > 1 else "suburb:7"
	var filter: String = args[2] if args.size() > 2 else "all"
	DirAccess.make_dir_recursive_absolute(out_dir)
	BenchUtil.keep_window_drawable()
	var cfg := WorldConfig.from_preset(spec.get_slice(":", 0), spec.get_slice(":", 1))
	cfg.data["persistence"] = 0
	GameSession.pending_config = cfg
	GameSession.pending_name = "people-preview"
	GameSession.pending_save = ""
	game = (load("res://scenes/game_world.tscn") as PackedScene).instantiate()
	root.add_child(game)
	_run.call_deferred(filter)


func _env(ctl: Dictionary) -> void:
	game.env_controller.env_control(ctl)
	for i: int in 45:
		await process_frame


func _people() -> PeopleSystem:
	return game.world.people


## Waits until someone matching [param pred] is active (moving the viewer around the spawn).
func _find(pred: Callable, timeout_s: float = 40.0) -> int:
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(timeout_s * 1000.0):
		var best: int = 0
		var bd: float = INF
		for id: int in _people().people:
			var p: Person = _people().people[id]
			if p.n > 0 and p.params != null and pred.call(p):
				var d: float = p.pos.distance_to(cam.global_position)
				if d < bd:
					bd = d
					best = id
		if best != 0:
			return best
		await process_frame
	return 0


func _track(id: int, off: Vector3, look_h: float, frames: int) -> void:
	for i: int in frames:
		var p: Person = _people().people.get(id)
		if p == null:
			return
		var b := Basis(Vector3.UP, p.heading)
		cam.global_position = p.pos + b * off
		cam.look_at(p.pos + Vector3(0, look_h, 0))
		await process_frame


func _save(n: String, filter: String) -> void:
	if filter != "all" and not n.begins_with(filter):
		return
	var img: Image = await BenchUtil.capture(self)
	BenchUtil.save_image(img, out_dir.path_join("%s.png" % n))
	print("saved %s fps=%d  %s" % [n, Engine.get_frames_per_second(), game.world.summary()])


func _run(filter: String) -> void:
	await game.world_ready
	var w: SimWorld = game.world
	cam = Camera3D.new()
	cam.far = 6000.0
	cam.fov = 60.0
	game.add_child(cam)
	cam.make_current()
	game.player.set_physics_process(false)
	game.ui.hud.visible = false
	w.viewer = cam
	var sp: Vector3 = w.world_to_local(w.spawn_world[0], w.spawn_world[1], w.spawn_world[2])
	cam.global_position = sp + Vector3(0, 1.7, 0)
	# Morning rush: people walking outside.
	await _env({"set_time_of_day_h": 7.9, "weather": "clear", "time_scale": 1.0})
	for i: int in 120:
		await process_frame
	print("people active: %d" % _people().count())
	var walker: int = await _find(func(p: Person) -> bool: return p.activity == HumanPose.ACT_WALK and not p.indoors)
	if walker != 0:
		await _track(walker, Vector3(3.2, 1.5, 4.5), 1.0, 150)
		await _save("street_walkers", filter)
		await _track(walker, Vector3(1.6, 1.55, 2.0), 1.2, 90)
		await _save("walker_close", filter)
		await _track(walker, Vector3(2.6, 0.9, 0.2), 0.8, 90)
		await _save("walker_side", filter)
		await _track(walker, Vector3(-6.0, 6.0, -10.0), 0.9, 60)
		await _save("street_high", filter)
	# Evening at home: seated / working people indoors.
	await _env({"set_time_of_day_h": 19.2})
	for i: int in 200:
		await process_frame
	var sitter: int = await _find(func(p: Person) -> bool: return p.indoors and (p.activity == HumanPose.ACT_SIT or p.activity == HumanPose.ACT_WORK or p.activity == HumanPose.ACT_TALK))
	if sitter != 0:
		await _track(sitter, Vector3(0.4, 1.0, 1.9), 0.7, 120)
		await _save("interior_seated", filter)
	await _env({"set_time_of_day_h": 20.15})
	for i: int in 120:
		await process_frame
	cam.global_position = sp + Vector3(6, 2.0, 14)
	cam.look_at(sp + Vector3(0, 1.5, -20))
	for i: int in 90:
		await process_frame
	await _save("dusk_street", filter)
	await _env({"set_time_of_day_h": 2.0})
	for i: int in 200:
		await process_frame
	var sleeper: int = await _find(func(p: Person) -> bool: return p.activity == HumanPose.ACT_SLEEP, 20.0)
	if sleeper != 0:
		var p: Person = _people().people[sleeper]
		await _track(sleeper, Vector3(0.0, 1.9, 0.0) + Vector3(1.2, 0, 0), 0.4, 60)
		await _save("sleeping", filter)
	print("reactions %d meshes built %d max update %.2f ms" % [_people().stat_reactions, _people().stat_meshes_built, _people().stat_update_ms_max])
	print("done")
	await game._shutdown()
	quit()


## Temporary save root of this run (BenchUtil.isolate_saves), removed at exit.
var _saves_dir: String = ""


func _finalize() -> void:
	BenchUtil.cleanup_saves(_saves_dir)
