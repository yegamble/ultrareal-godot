extends SceneTree
## Dev tool: renders the environment alone at several times/weathers and saves
## PNGs. Usage: Godot --path game -s res://bench/env_preview.gd -- <out_dir>

var out_dir: String = "user://env_preview"
var args: PackedStringArray


func _initialize() -> void:
	args = OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	BenchUtil.keep_window_drawable()
	_run.call_deferred()


func _run() -> void:
	var root3d := Node3D.new()
	root.add_child(root3d)
	var env := EnvSystem.new()
	root3d.add_child(env)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(400, 400)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.25, 0.3, 0.18)
	gm.roughness = 0.9
	ground.material_override = gm
	root3d.add_child(ground)
	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	box.position = Vector3(0, 0.5, -6)
	root3d.add_child(box)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.7, 0)
	cam.rotation_degrees = Vector3(8, 0, 0)
	cam.far = 20000.0
	root3d.add_child(cam)
	cam.make_current()
	var shots: Array = [
		["noon_clear", 12.0, "clear", 0.0],
		["morning_cloudy", 8.0, "cloudy", 90.0],
		["sunset", 19.6, "cloudy", -90.0],
		["dusk", 20.6, "clear", -90.0],
		["night", 1.0, "clear", 180.0],
		["overcast_rain", 14.0, "rain", 0.0],
		["storm", 15.0, "storm", 0.0],
		["fog", 9.0, "fog", 90.0],
	]
	var drv := EnvDriver.new()
	root3d.add_child(drv)
	drv.state_changed.connect(env.apply_state)
	var only: String = args[1] if args.size() > 1 else ""
	var novol: bool = args.size() > 2 and args[2] == "novol"
	for s: Array in shots:
		if only != "" and only != "all" and not (s[0] as String).begins_with(only):
			continue
		if novol:
			env.environment.volumetric_fog_enabled = false
		drv.env_control({"set_time_of_day_h": s[1], "weather": s[2]})
		cam.rotation_degrees = Vector3(12, s[3], 0)
		drv.weather_blend_s = 0.01
		for i: int in 90:
			await process_frame
		var img: Image = await BenchUtil.capture(self)
		BenchUtil.save_image(img, out_dir.path_join("%s.png" % s[0]))
		print("saved ", s[0], " sun=", env.current.sun_dir, " light=", env.light.get("sun_energy"))
	quit()
