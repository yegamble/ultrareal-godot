extends SceneTree
## Benchmark: flies a camera along a fixed path through the presentation test
## world (non-headless) and writes frame-time statistics as JSON.
##
## Usage:
##   Godot --path game -s res://bench/benchmark.gd -- <out.json> [preset 0..4] [seconds] [disable=a,b,...] [upscaler=N] [scale=X]
## disable flags (for profiling): sky, clouds, grass, veg, volfog, ssr, ssao, ssil, shadows, terrain,
## terrainmat, halfres, glow, taa, fog, props. upscaler/scale override the preset (Settings.Upscaler ids).
## Streaming is completed before measuring (warm-up), so the numbers are
## steady-state rendering + simulation, not generation.

const PATH: Array = [
	[Vector3(-6, 10.5, 26), Vector3(0, 9, 8)],
	[Vector3(30, 10, -1), Vector3(80, 8, 0)],
	[Vector3(60, 14, 60), Vector3(120, 14, 120)],
	[Vector3(150, 8, 80), Vector3(210, 1, 160)],
	[Vector3(-40, 40, -40), Vector3(150, 5, 150)],
	[Vector3(-6, 10.5, 26), Vector3(0, 9, 8)],
]


func _initialize() -> void:
	BenchUtil.keep_window_drawable()
	_run.call_deferred()


func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var out_path: String = args[0] if args.size() > 0 else "user://benchmark.json"
	var preset: int = int(args[1]) if args.size() > 1 else 2
	var seconds: float = float(args[2]) if args.size() > 2 else 30.0
	var disable: PackedStringArray = []
	for a: String in args:
		if a.begins_with("disable="):
			disable = a.substr(8).split(",")
	var settings: Node = root.get_node("Settings")
	settings.save_path = "user://bench_settings.cfg" # never touch the player's settings
	settings.apply_preset(preset)
	settings.set_value("vsync", false, false)
	for a: String in args:
		if a.begins_with("upscaler="):
			settings.values["upscaler"] = int(a.substr(9))
		elif a.begins_with("scale="):
			settings.values["render_scale"] = float(a.substr(6))
	settings.values["preset"] = preset
	settings.apply()
	var world := SandboxWorld.new()
	world.spawn_props = not disable.has("props")
	root.add_child(world)
	var cam := Camera3D.new()
	cam.far = settings.get_f("view_distance")
	cam.fov = 75.0
	root.add_child(cam)
	cam.make_current()
	world.env_driver.env_control({"set_time_of_day_h": 10.0, "weather": "cloudy", "time_scale": 1.0})
	_apply_disable(world, disable)
	# Warm-up: stream everything in for the whole path.
	var t0: int = Time.get_ticks_msec()
	for p: Array in PATH:
		cam.position = p[0]
		cam.look_at(p[1])
		var f: int = 0
		while (not world.is_streaming_idle() or f < 30) and Time.get_ticks_msec() - t0 < 240000:
			await process_frame
			f += 1
	var warm_ms: int = Time.get_ticks_msec() - t0
	for i: int in 120:
		await process_frame
	# Measure.
	var times := PackedFloat32Array()
	var draw_calls := PackedFloat32Array()
	var proc := PackedFloat32Array()
	var phys := PackedFloat32Array()
	var prims := PackedFloat32Array()
	var start: int = Time.get_ticks_usec()
	var last: int = start
	var dur_us: float = seconds * 1.0e6
	while float(Time.get_ticks_usec() - start) < dur_us:
		var u: float = float(Time.get_ticks_usec() - start) / dur_us
		_place_camera(cam, u)
		await process_frame
		var now: int = Time.get_ticks_usec()
		times.append(float(now - last) / 1000.0)
		last = now
		draw_calls.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		prims.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		proc.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
		phys.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	var res: Dictionary = FrameStats.summarize(times)
	res["preset"] = settings.PRESET_NAMES[preset]
	res["disabled"] = disable
	res["seconds"] = seconds
	res["warmup_ms"] = warm_ms
	res["draw_calls_avg"] = _avg(draw_calls)
	res["draw_calls_max"] = _max(draw_calls)
	res["primitives_avg"] = _avg(prims)
	res["process_ms_avg"] = _avg(proc)
	res["physics_ms_avg"] = _avg(phys)
	res["vram_mb"] = Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0
	res["static_mem_mb"] = Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0
	res["nodes"] = Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	res["terrain_chunks"] = world.terrain.loaded_keys().size()
	res["vegetation_instances"] = world.vegetation.instance_count()
	res["resolution"] = [BenchUtil.render_resolution(root).x, BenchUtil.render_resolution(root).y]
	res["renderer"] = "%s / %s" % [RenderingServer.get_current_rendering_method(), RenderingServer.get_current_rendering_driver_name()]
	res["gpu"] = RenderingServer.get_video_adapter_name()
	res["upscaler"] = settings.UPSCALER_NAMES[settings.effective_upscaler()]
	res["render_scale"] = settings.get_f("render_scale")
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(res, "  "))
	f.close()
	print(JSON.stringify(res))
	quit()


func _place_camera(cam: Camera3D, u: float) -> void:
	var segs: int = PATH.size() - 1
	var x: float = clampf(u, 0.0, 0.9999) * segs
	var i: int = int(x)
	var t: float = smoothstep(0.0, 1.0, x - i)
	var a: Array = PATH[i]
	var b: Array = PATH[i + 1]
	var pos: Vector3 = (a[0] as Vector3).lerp(b[0], t)
	var look: Vector3 = (a[1] as Vector3).lerp(b[1], t)
	cam.position = pos
	cam.look_at(look)


func _apply_disable(world: SandboxWorld, d: PackedStringArray) -> void:
	var env: Environment = world.env.environment
	if d.has("sky"):
		var pm := ProceduralSkyMaterial.new()
		env.sky.sky_material = pm
	if d.has("clouds"):
		world.env.sky_material.set_shader_parameter("cloud_steps", 0)
	if d.has("grass"):
		world.grass.radius = 0.0
		world.grass.set_process(false)
		world.grass.clear()
	if d.has("veg"):
		world.vegetation.density = 0.0
		world.vegetation.rebuild_all()
	if d.has("volfog"):
		env.volumetric_fog_enabled = false
	if d.has("ssr"):
		env.ssr_enabled = false
	if d.has("ssao"):
		env.ssao_enabled = false
	if d.has("ssil"):
		env.ssil_enabled = false
	if d.has("shadows"):
		world.env.sun.shadow_enabled = false
	if d.has("terrain"):
		world.terrain.visible = false
	if d.has("terrainmat"):
		var sm := StandardMaterial3D.new()
		sm.vertex_color_use_as_albedo = true
		world.terrain.material = sm
	if d.has("halfres"):
		root.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
		root.scaling_3d_scale = 0.5
	if d.has("glow"):
		env.glow_enabled = false
	if d.has("taa"):
		root.use_taa = false
	if d.has("fog"):
		env.fog_enabled = false


static func _avg(a: PackedFloat32Array) -> float:
	var s: float = 0.0
	for v: float in a:
		s += v
	return s / maxf(a.size(), 1)


static func _max(a: PackedFloat32Array) -> float:
	var m: float = 0.0
	for v: float in a:
		m = maxf(m, v)
	return m
