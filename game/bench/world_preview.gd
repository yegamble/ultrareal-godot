extends SceneTree
## Dev tool: builds the sandbox world (no player/UI), waits for streaming, and
## saves screenshots from fixed viewpoints / times / weathers.
## Usage: Godot --path game -s res://bench/world_preview.gd -- <out_dir> [filter] [preset]

var out_dir: String = "user://world_preview"

## name, camera position, look-at, time of day, weather
const VIEWS: Array = [
	["plateau_day", Vector3(-6, 10.6, 24), Vector3(0, 9, 8), 10.5, "clear"],
	["materials_wall", Vector3(-2, 9.8, 0.5), Vector3(-2, 9.6, 6), 15.0, "cloudy"],
	["forest_edge", Vector3(60, 14, 60), Vector3(120, 14, 120), 9.0, "clear"],
	["vista", Vector3(-40, 40, -40), Vector3(150, 5, 150), 17.0, "cloudy"],
	["lake", Vector3(150, 8, 80), Vector3(210, 1, 160), 12.0, "clear"],
	["road_rain", Vector3(30, 10, -1), Vector3(80, 8, 0), 13.0, "rain"],
	["snow", Vector3(-6, 10.6, 24), Vector3(0, 9, 8), 12.0, "snow"],
	["sunset_vista", Vector3(-40, 40, -40), Vector3(150, 5, 150), 19.4, "clear"],
	["night", Vector3(-6, 10.6, 24), Vector3(0, 9, 8), 23.5, "clear"],
	["fog", Vector3(60, 14, 60), Vector3(120, 14, 120), 8.0, "fog"],
	["storm_close", Vector3(-30, 10.5, 30), Vector3(-60, 11, 60), 16.0, "storm"],
	["full_moon", Vector3(-6, 10.6, 24), Vector3(0, 12, 8), 23.0, "clear", 33.0],
	["snowfall_trees", Vector3(55, 13, 52), Vector3(90, 16, 90), 11.0, "snow"],
]


func _initialize() -> void:
	_saves_dir = BenchUtil.isolate_saves()   # never the player's saves
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	var filter: String = args[1] if args.size() > 1 else "all"
	var preset: int = int(args[2]) if args.size() > 2 else -1
	DirAccess.make_dir_recursive_absolute(out_dir)
	BenchUtil.keep_window_drawable()
	_run.call_deferred(filter, preset)


func _run(filter: String, preset: int) -> void:
	var settings: Node = root.get_node_or_null("Settings")
	if settings != null and preset >= 0:
		settings.apply_preset(preset)
	var world := SandboxWorld.new()
	root.add_child(world)
	var cam := Camera3D.new()
	cam.far = 20000.0
	cam.fov = 70.0
	root.add_child(cam)
	cam.make_current()
	world.env_driver.weather_blend_s = 0.05
	for v: Array in VIEWS:
		if filter != "all" and not (v[0] as String).begins_with(filter):
			continue
		cam.position = v[1]
		cam.look_at(v[2])
		world.env_driver.env_control({"set_time_of_day_h": v[3], "weather": v[4], "set_day_of_year": v[5] if v.size() > 5 else 172.0})
		if v[4] == "snow":
			world.env_driver.env_control({"weather": {"snow_depth_m": 0.12}})
		elif v[4] == "rain":
			world.env_driver.env_control({"weather": {"wetness": 1.0}})
		else:
			world.env_driver.env_control({"weather": {"snow_depth_m": 0.0, "wetness": 0.0}})
		var t0: int = Time.get_ticks_msec()
		var frames: int = 0
		while (not world.is_streaming_idle() or frames < 60) and Time.get_ticks_msec() - t0 < 60000:
			await process_frame
			frames += 1
		for i: int in 90:
			await process_frame
		if v[4] == "storm":
			world.env._flash_t = 0.0 # force a lightning stroke for the capture
			world.env._flash_strength = 1.0
			await process_frame
		var img: Image = await BenchUtil.capture(self)
		BenchUtil.save_image(img, out_dir.path_join("%s.png" % v[0]))
		print("saved %s after %d frames, %d ms, chunks=%d veg=%d fps=%d" % [v[0], frames, Time.get_ticks_msec() - t0, world.terrain.loaded_keys().size(), world.vegetation.instance_count(), Engine.get_frames_per_second()])
	quit()


## Temporary save root of this run (BenchUtil.isolate_saves), removed at exit.
var _saves_dir: String = ""


func _finalize() -> void:
	BenchUtil.cleanup_saves(_saves_dir)
