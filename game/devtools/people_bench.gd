extends SceneTree
## Benchmark: the real game scene (suburb on the core) with up to 128 active
## residents, a camera on a fixed street-level path, frame times per graphics
## preset, with and without the people system (to isolate its cost).
## (max_active_npcs: core default 128.)
## Usage: Godot --path game -s res://devtools/people_bench.gd -- <out.json> [preset 0..4] [seconds=30] [people=on|off] [time=17.5]
## Windowed (GPU time counts). Uses BenchUtil (game/bench) unchanged.

var game: GameWorldScene
var cam: Camera3D


func _initialize() -> void:
	_saves_dir = BenchUtil.isolate_saves()   # never the player's saves
	BenchUtil.keep_window_drawable()
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var preset: int = int(args[1]) if args.size() > 1 else 1
	var settings: Node = root.get_node("Settings")
	settings.save_path = "user://bench_settings.cfg"
	settings.apply_preset(preset)
	settings.set_value("vsync", false, false)
	settings.values["preset"] = preset
	settings.apply()
	var cfg := WorldConfig.from_preset("suburb", "7")
	cfg.data["persistence"] = 0
	GameSession.pending_config = cfg
	GameSession.pending_name = "people-bench"
	GameSession.pending_save = ""
	game = (load("res://scenes/game_world.tscn") as PackedScene).instantiate()
	root.add_child(game)
	_run.call_deferred(args)


func _run(args: PackedStringArray) -> void:
	await game.world_ready
	var out_path: String = args[0] if args.size() > 0 else "user://people_bench.json"
	var preset: int = int(args[1]) if args.size() > 1 else 1
	var seconds: float = float(args[2]) if args.size() > 2 else 30.0
	var people_on: bool = not (args.size() > 3 and args[3] == "off")
	var hour: float = float(args[4]) if args.size() > 4 else 17.5
	var w: SimWorld = game.world
	cam = Camera3D.new()
	cam.far = 6000.0
	cam.fov = 70.0
	game.add_child(cam)
	cam.make_current()
	game.player.set_physics_process(false)
	game.player.body.rig.visible = false
	game.ui.hud.visible = false
	w.viewer = cam
	# Everyone on the map is simulated individually (cap 128), and rendered
	# indoors too, so the people system carries its full load.
	w.detail_radius = 500.0
	w.people.interior_range = 200.0
	w.people.far_range = 260.0
	var variant: String = OS.get_environment("PEOPLE_BENCH_VARIANT")
	if variant.contains("noshadow"):
		w.people.crowd.set_shadows(false)
	if variant.contains("nosss"):
		HumanRig.material().set_shader_parameter(&"sss_scale", 0.0)
	if not people_on:
		w.people.process_mode = Node.PROCESS_MODE_DISABLED
		w.people.crowd.begin()
		w.people.crowd.commit()
	game.env_controller.env_control({"set_time_of_day_h": hour, "weather": "clear", "time_scale": 1.0})
	var sp: Vector3 = w.world_to_local(w.spawn_world[0], w.spawn_world[1], w.spawn_world[2])
	# Fixed path: a 120 m square around the spawn at eye height + 6 m, looking ahead.
	var corners: Array[Vector3] = [sp + Vector3(-60, 0, -60), sp + Vector3(60, 0, -60), sp + Vector3(60, 0, 60), sp + Vector3(-60, 0, 60)]
	# Warm-up: stream everything along the path, let people enter.
	for c: Vector3 in corners:
		cam.global_position = c + Vector3(0, 8, 0)
		for i: int in 90:
			await process_frame
	cam.global_position = sp + Vector3(0, 8, 0)
	for i: int in 240:
		await process_frame
	var ms := PackedFloat32Array()
	var people_ms := PackedFloat32Array()
	var near_ms := PackedFloat32Array()
	var crowd_ms := PackedFloat32Array()
	var visible := PackedInt32Array()
	var near := PackedInt32Array()
	var active := PackedInt32Array()
	var t0: int = Time.get_ticks_usec()
	var last: int = t0
	var dur: float = seconds
	while true:
		var now: int = Time.get_ticks_usec()
		var t: float = float(now - t0) * 1e-6
		if t >= dur:
			break
		var u: float = fposmod(t / dur * 4.0, 4.0)
		var k: int = int(u)
		var a: Vector3 = corners[k]
		var b: Vector3 = corners[(k + 1) % 4]
		var p: Vector3 = a.lerp(b, u - float(k))
		var h: float = w.terrain.height_at(p.x, p.z)
		p.y = (sp.y if is_nan(h) else h) + 6.0
		cam.global_position = p
		cam.look_at(p + (b - a).normalized() * 20.0 + Vector3(0, -4.0, 0))
		await process_frame
		var n2: int = Time.get_ticks_usec()
		ms.append(float(n2 - last) * 0.001)
		last = n2
		people_ms.append(w.people.stat_update_ms)
		near_ms.append(w.people.stat_near_ms)
		crowd_ms.append(w.people.stat_crowd_ms)
		visible.append(w.people.stat_near + w.people.stat_crowd)
		near.append(w.people.stat_near)
		active.append(w.people.count())
	var res: Dictionary = {"variant": OS.get_environment("PEOPLE_BENCH_VARIANT"), "preset": preset, "people": people_on, "hour": hour, "seconds": dur, "frames": ms.size(),
		"frame_ms": _stats(ms), "people_update_ms": _stats(people_ms), "near_ms": _stats(near_ms), "crowd_ms": _stats(crowd_ms), "visible_people": _istats(visible), "near_people": _istats(near), "active_people": _istats(active),
		"load_avg": _load_avg(), "renderer": RenderingServer.get_video_adapter_name(), "window": DisplayServer.window_get_size()}
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(res, "  "))
	f.close()
	print(JSON.stringify(res))
	await game._shutdown()
	quit()


static func _stats(a: PackedFloat32Array) -> Dictionary:
	var s: PackedFloat32Array = a.duplicate()
	s.sort()
	var sum: float = 0.0
	for x: float in s:
		sum += x
	var n: int = s.size()
	if n == 0:
		return {}
	return {"avg": sum / n, "p50": s[n / 2], "p95": s[int(n * 0.95)], "p99": s[int(n * 0.99)], "max": s[n - 1]}


static func _istats(a: PackedInt32Array) -> Dictionary:
	var lo: int = 1 << 30
	var hi: int = 0
	var sum: int = 0
	for x: int in a:
		lo = mini(lo, x)
		hi = maxi(hi, x)
		sum += x
	return {"min": lo, "max": hi, "avg": float(sum) / maxf(1.0, float(a.size()))}


static func _load_avg() -> String:
	var out: Array = []
	OS.execute("sysctl", PackedStringArray(["-n", "vm.loadavg"]), out)
	return str(out[0]).strip_edges() if not out.is_empty() else ""


## Temporary save root of this run (BenchUtil.isolate_saves), removed at exit.
var _saves_dir: String = ""


func _finalize() -> void:
	BenchUtil.cleanup_saves(_saves_dir)
