extends SceneTree
## Visual scoring harness (TASKS.md tier 1 #6): one tree species alone on a
## flat lawn under the game's own sky (EnvSystem), three fixed views, scored
## with LookMetrics. Writes <out_dir>/score.json and one JPG per view, and
## checks the scores against docs/references/look/thresholds.json.
##
## Fixed setup: Medium preset, 1600x900, FOV 60 (vertical), 11:00 on day 172,
## cloud cover 0.4, no wind, variant 0 drawn as the game draws trees (a
## MultiMesh with the instance custom data of VegetationSystem).
## Views: eye_12m (2 m eye height, 12 m from the trunk), deg35_25m (25 m from
## the crown centre, 35 degrees above it), canopy_up (1.7 m, 1.5 m from the
## trunk, looking straight up).
## The tree mask of a view is the difference between two frames against a flat
## background and fixed exposure (the game sky's clouds drift, auto exposure
## adapts): the tree drawn, and the tree drawn
## shadows-only (its shadow stays on the ground). Colours come from the frame
## under the game's sky.
## Reference metrics (iou, luma_emd) are scored only when
## docs/references/look/<species>/<view>.png and <view>_mask.png exist.
##
## Exit code: 0 scores within thresholds (or no thresholds recorded for the
## species), 1 a threshold failed, 2 a frame was not drawn (contended window:
## UNVERIFIED, never PASS) or the species is unknown.
## Usage (unattended, AGENTS.md; tools/look_score.sh wraps this):
##   Godot --path game --windowed --resolution 800x450 -s res://devtools/look_score.gd
##     -- <species> <out_dir> [record] </dev/null
## "record" writes the scores as the species' thresholds (with tolerances).

const VIEWS: PackedStringArray = ["eye_12m", "deg35_25m", "canopy_up"]
## Largest channel difference (0..1) that still counts as the same pixel
## between the with-tree and shadows-only frames (temporal AA noise).
const MASK_THRESHOLD: float = 0.04
## Recorded threshold bands around the current scores (regression gate).
const TOL_COVERAGE: float = 0.03
const TOL_LUMA: float = 0.03
const TOL_HUE_DEG: float = 6.0
const TOL_SAT: float = 0.05
const SETTLE_FRAMES: int = 60
## The scored frame waits longer: auto exposure converges after the mask frames.
const SETTLE_SCORED: int = 180

var species_name: String = "oak"
var out_dir: String = ""
var record: bool = false
var cam: Camera3D
var drv: EnvDriver
var tree_node: MultiMeshInstance3D
var species: VegetationSpecies
var mask_env: Environment
var mask_attr: CameraAttributesPractical


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		species_name = args[0]
	out_dir = args[1] if args.size() > 1 else OS.get_temp_dir().path_join("look_score")
	record = args.has("record")
	DirAccess.make_dir_recursive_absolute(out_dir.path_join(species_name))
	BenchUtil.keep_window_drawable()
	var settings: Node = root.get_node("Settings")
	settings.save_path = OS.get_temp_dir().path_join("look_score_settings_%d.cfg" % OS.get_process_id())
	settings.apply_preset(1, false)   # Medium
	settings.values["vsync"] = false
	settings.values["show_diagnostics"] = false
	settings.apply()
	settings.apply_to_viewport(root)
	_run.call_deferred()


func _run() -> void:
	var code: int = await _score()
	quit(code)


func _score() -> int:
	species = _find_species(species_name)
	if species == null:
		printerr("look_score: unknown species %s" % species_name)
		return 2
	_build_scene()
	var settings: Node = root.get_node("Settings")
	species.set_crown_keep(settings.get_f("veg_crown"))
	print("look_score: %s height %.1f m, crown radius %.1f m, trunk height %.1f m" % [species.name, species.height, species.crown_radius, species.trunk_height])
	var scores: Dictionary = {}
	var contended: bool = false
	for v: String in VIEWS:
		var r: Dictionary = await _view(v)
		if r.is_empty():
			contended = true
			continue
		scores[v] = r
		print("look_score: %s coverage %.3f sky %.3f luma %.3f hue %.1f sat %.3f px %d" % [v, r["coverage"], r["sky_share"], r["mean_luma"], r["mean_hue_deg"], r["mean_saturation"], r["pixels"]])
	var all: Dictionary = _load_thresholds()
	var th: Dictionary = all.get(species_name, {})
	var failures := PackedStringArray()
	var status: String = "PASS"
	if contended:
		status = "UNVERIFIED"
	elif record:
		all[species_name] = _bands(scores)
		var f := FileAccess.open(_ref_dir().path_join("thresholds.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify(all, "  ", true) + "\n")
		status = "RECORDED"
	elif th.is_empty():
		status = "NO_THRESHOLDS"
	else:
		failures = LookMetrics.check_thresholds(scores, th)
		if not failures.is_empty():
			status = "FAIL"
	var out: Dictionary = {
		"species": species_name, "status": status, "failures": Array(failures),
		"setup": {"preset": "Medium", "render": [1600, 900], "fov": 60, "time_h": 11.0, "day": 172,
			"cloud_cover": 0.4, "wind": 0.0, "variant": 0, "mask_threshold": MASK_THRESHOLD},
		"views": scores,
	}
	var path: String = out_dir.path_join(species_name).path_join("score.json")
	var sf := FileAccess.open(path, FileAccess.WRITE)
	sf.store_string(JSON.stringify(out, "  ", true) + "\n")
	for msg: String in failures:
		print("look_score: FAIL " + msg)
	print("look_score: %s %s -> %s" % [species_name, status, path])
	if status == "UNVERIFIED":
		return 2
	return 1 if status == "FAIL" else 0


func _find_species(n: String) -> VegetationSpecies:
	# By form name ("oak") or display name.
	var id: int = -1
	for sp: Array in VegetationLibrary.SPECS:
		if str(sp[2]) == n:
			id = int(sp[0])
	for s: VegetationSpecies in VegetationLibrary.create_default():
		if s.id == id or s.name == n:
			return s
	return null


func _build_scene() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var env := EnvSystem.new()
	world.add_child(env)
	drv = EnvDriver.new()
	world.add_child(drv)
	drv.state_changed.connect(env.apply_state)
	drv.weather_blend_s = 0.01
	drv.env_control({"paused": true, "set_day_of_year": 172.0, "set_time_of_day_h": 11.0,
		"weather": {"cloud_cover": 0.4, "rain": 0.0, "snow": 0.0, "fog": 0.0, "lightning": 0.0, "wind_speed": 0.0}})
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(4000, 4000)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.25, 0.3, 0.16)
	gm.roughness = 0.95
	ground.material_override = gm
	world.add_child(ground)
	# One tree, drawn like VegetationSystem draws LOD0 (variant 0, yaw 0, scale 1).
	var sizes: Dictionary = {species.id: [species.id, 1.0, species.variant_lods.size(), species.crowd_variants, species.collides, 0.0, 1.0, 1.0]}
	var sp := PackedInt32Array([species.id])
	var pos := PackedVector3Array([Vector3.ZERO])
	var var_of := PackedByteArray([0])
	var buf: PackedFloat32Array = VegetationSystem._fill(3, 4, PackedInt32Array([0]), sp, pos, PackedFloat32Array([0.0]), PackedFloat32Array([1.0]), sizes, var_of)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = (species.variant_lods[0] as Array)[0]
	mm.instance_count = 1
	mm.buffer = buf
	tree_node = MultiMeshInstance3D.new()
	tree_node.multimesh = mm
	world.add_child(tree_node)
	# Mask frames: flat magenta background, no fog or sky, linear tone map.
	mask_env = Environment.new()
	mask_env.background_mode = Environment.BG_COLOR
	mask_env.background_color = Color(1.0, 0.0, 1.0)
	mask_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	mask_env.ambient_light_color = Color(0.5, 0.5, 0.5)
	mask_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	# Fixed exposure: auto exposure would brighten the frame without the tree.
	mask_attr = CameraAttributesPractical.new()
	mask_attr.auto_exposure_enabled = false
	cam = Camera3D.new()
	cam.fov = 60.0
	cam.far = 5000.0
	world.add_child(cam)
	cam.make_current()


## [eye, target, crown bottom row or -1 for the whole frame] of a view.
func _camera(v: String) -> Array:
	var h: float = species.height
	var crown_c := Vector3(0.0, (species.trunk_height + h) * 0.5, 0.0)
	match v:
		"eye_12m":
			return [Vector3(12.0, 2.0, 0.0), Vector3(0.0, h * 0.5, 0.0), 0]
		"deg35_25m":
			var a: float = deg_to_rad(35.0)
			return [crown_c + Vector3(cos(a), sin(a), 0.0) * 25.0, crown_c, 0]
		_:
			return [Vector3(1.5, 1.7, 0.0), Vector3(1.5, 30.0, 0.0), -1]


func _view(v: String) -> Dictionary:
	var c: Array = _camera(v)
	cam.global_position = c[0]
	var up: Vector3 = Vector3.FORWARD if v == "canopy_up" else Vector3.UP
	cam.look_at(c[1], up)
	# The scored frame, under the game's sky.
	cam.environment = null
	tree_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	await _frames(SETTLE_SCORED)
	var with_tree: Image = await BenchUtil.capture(self)
	# The mask pair against a flat background (the sky's clouds drift between
	# frames): the tree drawn, then shadows-only.
	cam.environment = mask_env
	cam.attributes = mask_attr
	await _frames(SETTLE_FRAMES)
	var mask_on: Image = await BenchUtil.capture(self)
	tree_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	await _frames(SETTLE_FRAMES)
	var mask_off: Image = await BenchUtil.capture(self)
	tree_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	cam.environment = null
	cam.attributes = null
	if with_tree == null or mask_on == null or mask_off == null:
		printerr("look_score: %s not drawn (window covered?): contended" % v)
		return {}
	if OS.get_environment("LOOK_SCORE_DEBUG") == "1":
		BenchUtil.save_image(mask_on.duplicate(), out_dir.path_join(species_name).path_join("%s_dbg_on.jpg" % v), 800)
		BenchUtil.save_image(mask_off.duplicate(), out_dir.path_join(species_name).path_join("%s_dbg_off.jpg" % v), 800)
	var w: int = with_tree.get_width()
	var hgt: int = with_tree.get_height()
	var mask: PackedByteArray = LookMetrics.despeckle(LookMetrics.mask_from_pair(mask_on, mask_off, MASK_THRESHOLD), w, hgt)
	var bottom: int = hgt - 1
	if int(c[2]) >= 0:
		# Rows above the projected crown base (the trunk below it is not crown).
		var base: Vector2 = cam.unproject_position(Vector3(0.0, species.trunk_height, 0.0))
		base *= float(hgt) / root.get_visible_rect().size.y
		bottom = clampi(int(base.y), 0, hgt - 1)
	var s: Dictionary = LookMetrics.crown_stats(with_tree, mask, bottom)
	s["crown_bottom_row"] = bottom
	s["frame_clipped"] = _clipped(s["bbox"], w, hgt) if int(s["pixels"]) > 0 else false
	_add_reference(v, s, with_tree, mask, bottom)
	BenchUtil.save_image(with_tree, out_dir.path_join(species_name).path_join("%s.jpg" % v), 1280)
	BenchUtil.save_image(_mask_image(mask, w, hgt), out_dir.path_join(species_name).path_join("%s_mask.png" % v), 800)
	return s


## Reference metrics when a reference frame and its hand-drawn mask exist.
func _add_reference(v: String, s: Dictionary, frame: Image, mask: PackedByteArray, bottom: int) -> void:
	var dir: String = _ref_dir().path_join(species_name)
	var ref_path: String = dir.path_join("%s.png" % v)
	var mask_path: String = dir.path_join("%s_mask.png" % v)
	if not FileAccess.file_exists(ref_path) or not FileAccess.file_exists(mask_path):
		s["reference"] = "missing"
		return
	var ref := Image.load_from_file(ref_path)
	var refm := Image.load_from_file(mask_path)
	ref.resize(frame.get_width(), frame.get_height(), Image.INTERPOLATE_BILINEAR)
	refm.resize(frame.get_width(), frame.get_height(), Image.INTERPOLATE_NEAREST)
	var rmask: PackedByteArray = LookMetrics.mask_from_image(refm)
	var rs: Dictionary = LookMetrics.crown_stats(ref, rmask, frame.get_height() - 1)
	var crown := mask.duplicate()
	for i: int in range((bottom + 1) * frame.get_width(), crown.size()):
		crown[i] = 0
	s["reference"] = "docs/references/look/%s/%s.png" % [species_name, v]
	s["iou"] = LookMetrics.iou(crown, rmask)
	s["luma_emd"] = LookMetrics.emd(s["luma_hist"], rs["luma_hist"])
	s["ref_coverage"] = rs["coverage"]
	s["ref_mean_luma"] = rs["mean_luma"]


static func _clipped(bbox: Array, w: int, h: int) -> bool:
	return int(bbox[0]) <= 0 or int(bbox[1]) <= 0 or int(bbox[2]) >= w - 1 or int(bbox[3]) >= h - 1


static func _mask_image(mask: PackedByteArray, w: int, h: int) -> Image:
	var d := PackedByteArray()
	d.resize(mask.size())
	for i: int in mask.size():
		d[i] = 255 * mask[i]
	return Image.create_from_data(w, h, false, Image.FORMAT_L8, d)


## Threshold bands around [param scores]: coverage may not drop by more than
## TOL_COVERAGE; luma, hue and saturation stay within their tolerance (no
## reference yet says which direction is better). Reference metrics, when
## scored: IoU may not drop, luma EMD may not grow.
static func _bands(scores: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for v: String in scores:
		var s: Dictionary = scores[v]
		var b: Dictionary = {
			"coverage": {"min": snappedf(float(s["coverage"]) - TOL_COVERAGE, 0.001)},
			"mean_luma": {"min": snappedf(float(s["mean_luma"]) - TOL_LUMA, 0.001), "max": snappedf(float(s["mean_luma"]) + TOL_LUMA, 0.001)},
			"mean_hue_deg": {"min": snappedf(float(s["mean_hue_deg"]) - TOL_HUE_DEG, 0.1), "max": snappedf(float(s["mean_hue_deg"]) + TOL_HUE_DEG, 0.1)},
			"mean_saturation": {"min": snappedf(float(s["mean_saturation"]) - TOL_SAT, 0.001), "max": snappedf(float(s["mean_saturation"]) + TOL_SAT, 0.001)},
		}
		if s.has("iou"):
			b["iou"] = {"min": snappedf(float(s["iou"]) - 0.02, 0.001)}
			b["luma_emd"] = {"max": snappedf(float(s["luma_emd"]) + 0.01, 0.001)}
		out[v] = b
	return out


func _load_thresholds() -> Dictionary:
	var p: String = _ref_dir().path_join("thresholds.json")
	if not FileAccess.file_exists(p):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	return parsed if parsed is Dictionary else {}


## docs/references/look of the repository (absolute path).
static func _ref_dir() -> String:
	return ProjectSettings.globalize_path("res://").path_join("../docs/references/look").simplify_path()


func _frames(n: int) -> void:
	for i: int in n:
		await process_frame
