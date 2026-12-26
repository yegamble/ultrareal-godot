extends SceneTree
## Dev tool (windowed, unattended): one wall section per finish at 0, 25, 50
## and 80 % damage, with the same camera and light at every level. Saves the
## captures, a contact sheet and score.json, and scores each level against the
## intact wall (bench/damage_score.gd).
## Usage: Godot --path game --windowed --resolution 800x450 -s res://bench/damage_preview.gd -- <out_dir>
## Exit code: 0 pass, 1 a limit was missed, 3 unverified (window not drawn).

const LEVELS: PackedFloat32Array = [0.0, 0.25, 0.5, 0.8]
const PANEL := Vector3(3.6, 2.6, 0.2)
const MAX_PALE: float = 0.05
const MIN_CHANGED: float = 0.15
## Metal dents and solid wood chips: neither loses much of its surface.
const MIN_CHANGED_SOLID: float = 0.04
const SOLID: PackedStringArray = ["metal", "trim", "furniture"]
## Finish name -> [material, property seed (BuildingSystem.facade_finish)].
## The seeds pick a dark blue, a cream and an unpainted property.
const FINISHES: Dictionary = {
	"brick": [MaterialLibrary.Mat.BRICK_MASONRY, 0.05],
	"render_cream": [MaterialLibrary.Mat.PLASTER_PAINTED, 0.0546],
	"render_blue": [MaterialLibrary.Mat.PLASTER_PAINTED, 0.005],
	"timber_blue": [MaterialLibrary.Mat.TIMBER, 0.005],
	"timber_bare": [MaterialLibrary.Mat.TIMBER, 0.067],
	"concrete": [MaterialLibrary.Mat.CONCRETE, 0.05],
	"stone": [MaterialLibrary.Mat.STONE, 0.05],
	"plasterboard": [MaterialLibrary.Mat.GYPSUM_BOARD, 0.067],
	"siding": [MaterialLibrary.Mat.VINYL_SIDING, 0.0546],
	"metal": [MaterialLibrary.Mat.METAL_SHEET, 0.05],
	"trim": [MaterialLibrary.PAINTED_TRIM, 0.067],
	"furniture": [MaterialLibrary.FURNITURE_WOOD, 0.067],
}

var out_dir: String = "user://damage_preview"
var _saves_dir: String = ""


func _initialize() -> void:
	_saves_dir = BenchUtil.isolate_saves()
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	BenchUtil.keep_window_drawable()
	_run.call_deferred()


func _run() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.66, 0.8)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.8, 0.92)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	var we := WorldEnvironment.new()
	we.environment = env
	stage.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, 38.0, 0.0)
	sun.light_energy = 1.5
	stage.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 32.0
	cam.position = Vector3(0.0, 0.0, 3.4)   # the wall fills the frame
	stage.add_child(cam)
	cam.make_current()
	RenderingServer.global_shader_parameter_set(&"ur_cloud_cover", 0.0)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.use_colors = true
	mm.mesh = BoxMesh.new()
	mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D(Basis.from_scale(PANEL), Vector3.ZERO))
	mm.set_instance_color(0, Color.WHITE)
	var wall := MultiMeshInstance3D.new()
	wall.multimesh = mm
	stage.add_child(wall)

	var tile := Vector2i(400, 225)
	var sheet := Image.create(tile.x * LEVELS.size(), tile.y * FINISHES.size(), false, Image.FORMAT_RGB8)
	var report: Dictionary = {"step": DamageScore.STEP, "max_pale": MAX_PALE, "min_changed": MIN_CHANGED, "finishes": {}}
	var problems := PackedStringArray()
	var drawn: bool = true
	var row: int = 0
	for finish: String in FINISHES:
		wall.material_override = MaterialLibrary.render_material(FINISHES[finish][0])
		var intact: Image = null
		var levels: Array[Dictionary] = []
		for li: int in LEVELS.size():
			mm.set_instance_custom_data(0, Color(LEVELS[li], 1.0 + float(FINISHES[finish][1]), -41.5, 1.5))
			for i: int in 12:
				await process_frame
			var img: Image = await BenchUtil.capture(self)
			if img == null:
				drawn = false
				break
			if li == 0:
				intact = img
			else:
				var s: Dictionary = DamageScore.compare(intact, img)
				s["damage"] = snappedf(LEVELS[li], 0.01)
				levels.append(s)
				print("%-13s %2d %%  pale %5.1f %%  dark %5.1f %%" % [finish, roundi(LEVELS[li] * 100.0), s["pale"] * 100.0, s["dark"] * 100.0])
			BenchUtil.save_image(img, out_dir.path_join("%s-%02d.jpg" % [finish, roundi(LEVELS[li] * 100.0)]), 1280)
			var small: Image = img.duplicate()
			small.convert(Image.FORMAT_RGB8)
			small.resize(tile.x, tile.y, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(small, Rect2i(Vector2i.ZERO, tile), Vector2i(tile.x * li, tile.y * row))
		if not drawn:
			break
		report["finishes"][finish] = levels
		problems.append_array(DamageScore.problems(finish, levels, MAX_PALE, MIN_CHANGED_SOLID if SOLID.has(finish) else MIN_CHANGED))
		row += 1
	report["status"] = "UNVERIFIED" if not drawn else ("PASS" if problems.is_empty() else "FAIL")
	report["problems"] = problems
	sheet.save_jpg(out_dir.path_join("sheet.jpg"), 0.88)
	var f := FileAccess.open(out_dir.path_join("score.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "  ") + "\n")
	f.close()
	for p: String in problems:
		print("MISS  " + p)
	print("damage look: %s" % report["status"])
	stage.free()
	quit(3 if not drawn else (0 if problems.is_empty() else 1))


func _finalize() -> void:
	BenchUtil.cleanup_saves(_saves_dir)
